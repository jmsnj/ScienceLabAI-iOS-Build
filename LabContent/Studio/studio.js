'use strict';
const $=id=>document.getElementById(id);
const esc=v=>String(v).replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';');
const num=v=>!Number.isFinite(v)?'—':String(Number(v.toPrecision(5)));
const option=(id,title,selected=false)=>`<option value="${esc(id)}" ${selected?'selected':''}>${esc(title)}</option>`;
const meter=(name,value)=>`<div><small>${esc(name)}</small><b>${esc(value)}</b></div>`;
const number=(id,title,value,min,max,step='any')=>`<label>${esc(title)}<input id="${id}" type="number" min="${min}" max="${max}" step="${step}" value="${value}"></label>`;
const val=id=>$(id).valueAsNumber;
const point=(quantity,value,unit)=>({quantity,value,unit});
const copy=o=>JSON.parse(JSON.stringify(o));
const set=(id,html)=>$(id).innerHTML=html;
let mode,config,shelf=[],frame,toastTimer,chem,axis=0,choice=0,tab='add',reagent='HCl',ml=10,conc=.1,temp=25;
let selected=[],spin=false,space=false,scene,gas,running=false,history=[],lastImport='';
const defaults={model:Models.presets[0],molecule:Micro.examples[0],
  argon:{schema:1,kind:'argon',name:'氩气 · 周期盒',temperature:298,density:.2,seed:128},
  chemistry:{schema:1,kind:'chemistry',name:'自由混合',steps:[]}};
function notice(message){
  if($('modal').open){$('message').textContent=String(message);return}
  clearTimeout(toastTimer);$('toast').textContent=message;$('toast').hidden=false;
  toastTimer=setTimeout(()=>$('toast').hidden=true,3200);
}
function on(id,fn,event='click'){
  $(id).addEventListener(event,async e=>{
    try {await fn(e)}catch(err){notice(err.message)}
  });
}
function modal(title,body){
  $('heading').textContent=title;set('dialogBody',`<div class="stack">${body}<p id="message"></p></div>`);
  if(!$('modal').open)$('modal').showModal();
}
on('close',()=>$('modal').close());
function persist(){
  const data=JSON.stringify({config,shelf});
  if(new TextEncoder().encode(JSON.stringify(config)).length>32000)throw Error('插件过大，请缩减到 32 KB 内');
  if(data.length>416000)throw Error('工作台已满，请先导出并移除一些插件');
  window.webkit?.messageHandlers?.studioSave?.postMessage(data);
}
function validate(x){
  Models.valid(x && x.kind===mode,'插件类型不匹配，请在对应工作台打开');
  if(mode==='chemistry')return ChemistryState(x);
  if(mode==='model')return Models.validate(x);
  if(mode==='molecule')return Micro.validate(x);
  return Argon.validate(x);
}
function ChemistryState(x){return {state:Models.recipe(x),recipe:x}}
function activate(x,save=true){
  if(mode==='chemistry'){
    const result=x===defaults.chemistry?{state:Chemistry.fresh(),recipe:x}:validate(x);
    chem=result.state;config=copy(result.recipe);choice=0;tab='add';
  }else config=copy(validate(x));
  axis=0;selected=[];spin=false;space=false;running=false;lastImport='';
  if(save)persist();
  render();
}
function render(){
  cancelAnimationFrame(frame);
  $('title').textContent=config.name;
  if(mode==='chemistry')renderChem();
  if(mode==='model')renderModel();
  if(mode==='molecule'||mode==='argon')renderScene();
}
function preview(text){
  Models.valid(typeof text==='string'&&new TextEncoder().encode(text).length<=32000,'插件限 32 KB');
  const raw=text.trim().replace(/^```(?:json)?\s*/i,'').replace(/\s*```$/,'');
  let obj;
  try{obj=JSON.parse(raw)}catch{throw Error('无法解析，请只提供一个 JSON 对象')}
  const validated=validate(obj);
  let details=mode==='chemistry'?validated.state.events.map((e,i)=>i+1+'. '+e.label).join('\n'):
    mode==='model'?obj.formula+'\n'+obj.note:mode==='molecule'?obj.atoms.length+' 个原子 · '+obj.bonds.length+' 条连接':
    obj.temperature+' K · 约化密度 '+obj.density;
  modal('检查实验草案',`<h2>${esc(obj.name)}</h2><p class="note accent">${esc(details)}</p>
    <p class="note">确认后替换当前工作台。未收藏的内容会被替换。外部公式和 AI 生成的假设需独立核实。</p>
    <details><summary>检查完整数据</summary><pre>${esc(JSON.stringify(obj,null,2))}</pre></details>
    <div class="row"><button id="revise">修改</button><button class="on" id="apply">确认载入</button></div>`);
  on('revise',()=>editor(obj));
  on('apply',()=>{activate(obj);$('modal').close();window.scrollTo(0,0);notice('实验已载入')});
  return true;
}
function editor(obj=config){
  modal('编辑实验插件',`<p class="note">仅接受声明式 JSON，不执行外部脚本。${mode==='model'?'可用 + − * / ^、pi、sin、cos、tan、log、ln、exp、sqrt、abs，使用英文半角符号。':''}</p>
    <textarea id="json" spellcheck="false" autocapitalize="none" autocorrect="off">${esc(JSON.stringify(obj,null,2))}</textarea>
    <button class="fill" id="check">验证并预览</button>`);
  on('check',()=>preview($('json').value));
}
function library(){
  const items=shelf.map((x,i)=>`<div class="row"><button class="choice" id="slot${i}">${esc(x.name)}</button><button style="min-width:58px" class="remove" id="remove${i}">移除</button></div>`).join('');
  modal('我的插件',`<p class="note">收藏可复用的参数和操作。通过原生工具菜单可交换 JSON 文件，也可在 AI 助手里生成草案。</p>
    <label>保存为<input id="saveName" maxlength="48" value="${esc(config.name)}"></label>
    <div class="fields"><button id="store" class="on">保存副本</button><button id="create">编辑 JSON</button></div>
    <small>本机 · ${shelf.length} / 12</small>${items}`);
  on('store',()=>{
    Models.valid(shelf.length<12,'最多保存 12 份，请先移除旧版本');
    Models.valid(mode!=='chemistry'||config.steps.length,'请先进行实验');
    const x=copy(config);x.name=Models.label($('saveName').value);
    shelf.push(x);try{persist()}catch(e){shelf.pop();throw e}library();
  });
  on('create',()=>editor());
  shelf.forEach((x,i)=>{
    on('slot'+i,()=>preview(JSON.stringify(x)));
    on('remove'+i,()=>{
      modal('移除 '+x.name+'？','<button id="yes" class="remove">确认移除本地副本</button>');
      on('yes',()=>{shelf.splice(i,1);persist();library()});
    });
  });
}
on('library',library);

function plot(canvas,data,at,labels){
  const w=canvas.clientWidth,h=canvas.clientHeight;
  if(!w||!h)return;
  const ratio=Math.min(devicePixelRatio||1,2);
  canvas.width=Math.round(w*ratio);canvas.height=Math.round(h*ratio);
  const ctx=canvas.getContext('2d');ctx.scale(ratio,ratio);
  ctx.font='11px -apple-system,sans-serif';ctx.fillStyle='#587085';
  if(data.length<1){ctx.fillText('记录操作后显示曲线',12,45);return}
  let x0=Math.min(...data.map(a=>a[0])),x1=Math.max(...data.map(a=>a[0]));
  let y0=Math.min(...data.map(a=>a[1])),y1=Math.max(...data.map(a=>a[1]));
  if(x0===x1)x1+=1;
  if(y0===y1){const d=Math.max(1,Math.abs(y1)*.2);y1+=d;y0-=d}
  const X=x=>57+(x-x0)/(x1-x0)*(w-76),Y=y=>10+(y1-y)/(y1-y0)*(h-41);
  for(let i=0;i<4;i++){
    const y=y0+(y1-y0)*i/3;
    ctx.fillText(num(y),0,Y(y)+4,54);ctx.beginPath();ctx.moveTo(57,Y(y));ctx.lineTo(w-18,Y(y));ctx.strokeStyle='#dbe5ea';ctx.stroke();
  }
  ctx.fillText(num(x0),55,h-9,52);ctx.textAlign='right';ctx.fillText(num(x1),w-12,h-9,54);
  ctx.beginPath();data.forEach(([x,y],i)=>i?ctx.lineTo(X(x),Y(y)):ctx.moveTo(X(x),Y(y)));
  ctx.lineWidth=2.5;ctx.strokeStyle='#0d877d';ctx.stroke();
  if(at){
    ctx.beginPath();ctx.arc(X(at[0]),Y(at[1]),4.5,0,2*Math.PI);ctx.fillStyle='#f48741';ctx.fill();
  }
  canvas.setAttribute('aria-label',labels+' · '+num(y0)+' – '+num(y1));
}
function vesselSVG(v,i){
  const [name,max]=Chemistry.glass[v.type];
  const path={beaker:'M16 12L16 85Q16 91 23 91H77Q84 91 84 85V12Z',
    tube:'M36 9V76A14 14 0 0 0 64 76V9Z',burette:'M42 6V74H48V93H52V74H58V6Z',
    cylinder:'M31 8V87H69V8Z',flask:'M38 8V39L10 82Q8 91 18 91H82Q92 91 90 82L62 39V8Z'}[v.type];
  const fill=v.ml?Math.max(7,78*v.ml/max):0;
  const tick={tube:64,cylinder:69,burette:58,flask:65,beaker:84}[v.type];
  return `<button id="v${i}" class="${choice===i?'chosen':''}">${String.fromCharCode(65+i)} · ${name}
    <svg viewBox="0 0 100 100"><defs><clipPath id="crop${i}"><path d="${path}"/></clipPath></defs>
    <g clip-path="url(#crop${i})"><rect width="100" height="100" fill="#ffffff0d"/>
    <rect y="${91-fill}" width="100" height="${fill}" fill="#40ccce" opacity=".7"/>
    <path d="M0 ${91-fill}h100" stroke="#9bfff0" stroke-width="2"/>
    ${Array.from({length:7},(_,n)=>`<path d="M${tick} ${20+n*9}h-${n%2?6:10}" stroke="#d5fbff" stroke-width="1.4"/>`).join('')}
    </g><path d="${path}" fill="none" stroke="#bbe0ed" stroke-width="2.2" stroke-linejoin="round"/></svg>
    ${num(v.ml)} / ${max} mL</button>`;
}
function change(a){
  const next=Chemistry.act(chem,a);
  chem=next;config.steps=next.steps;
  if(a.op==='new')choice=chem.vessels.length-1;
  persist();renderChem();
}
function renderChem(){
  const v=chem.vessels[choice],r=Chemistry.solve(v),events=chem.events.filter(e=>e.to===choice&&Number.isFinite(e.pH));
  const ions=r?Object.entries(r.ions).filter(([,x])=>x>0).map(([k,x])=>`<div class="line row"><span>${esc(k)}</span><b>${num(x)}</b></div>`).join(''):'';
  const tabs={add:'加液',transfer:'移取',bath:'水浴',gear:'器材'};
  const types=Object.entries(Chemistry.glass).map(([k,[n,c]])=>option(k,n+' · '+c+' mL')).join('');
  const controls={
    add:`<label>试剂 · 可用量<select id="reagent">${Object.entries(Chemistry.salts).map(([k,[n,f]])=>option(k,n+'  '+f+' · '+num(chem.stock[k])+' mL',k===reagent)).join('')}</select></label>
      <div class="fields">${number('ml','体积 / mL',ml,.01,250)}${number('temp','初温 / °C',temp,1,85)}
      ${reagent==='H2O'?'':number('conc','浓度 / mol·L⁻¹',conc,.000001,.2)}
      <label>定量工具<select id="pipette">${option(0,'自定体积')+option(.05,'滴管 · 0.05 mL')+option(.5,'滴定管 · 0.5 mL')+option(5,'移液管 · 5 mL')}</select></label></div>
      <button class="fill" id="dose">加入 ${String.fromCharCode(65+choice)} 容器</button><button id="refill">补充本瓶至 500 mL</button>`,
    transfer:`<label>来源<select id="from">${chem.vessels.map((x,i)=>i===choice?'':option(i,String.fromCharCode(65+i)+' · '+Chemistry.glass[x.type][0]+' · '+num(x.ml)+' mL')).join('')}</select></label>
      ${number('take','体积 / mL',5,.01,250)}
      <select aria-label="取样方式" id="how"><option>混匀后等比例转移</option><option>只取上清液</option></select>
      <button class="fill" id="pour">转入 ${String.fromCharCode(65+choice)} 容器</button>`,
    bath:`<div class="fields">${number('bath','浴温 / °C',45,1,85)}${number('seconds','持续时间 / s',120,1,3600)}</div>
      <button class="fill" id="warm">恒温水浴</button><p class="note">牛顿换热模型，热导 1.5 W/K。按换热后温度重新计算溶液平衡。</p>`,
    gear:`<select id="glass" aria-label="器材">${types}</select><div class="fields"><button id="new">添加容器</button><button id="replace">更换空容器</button></div>
      <button class="remove" id="empty">倒空 ${String.fromCharCode(65+choice)}</button>`
  };
  set('main',`<div class="stack"><section class="stack dark">
    <div class="row"><strong>实验台 · 选中容器</strong><button id="presets">实验方案</button></div>
    <div class="bench">${chem.vessels.map(vesselSVG).join('')}</div>
    <div class="numbers">${meter('pH',r?r.pH.toFixed(3):'—')+meter('温度 / °C',v.ml?v.temp.toFixed(2):'—')+meter('电导率 / μS·cm⁻¹',num(r?.conductance))}</div>
    <small>液面为示意，蓝色用于标记液体。</small>
    </section><section class="stack"><div class="wrap">${Object.entries(tabs).map(([k,t])=>`<button id="tab${k}" class="${tab===k?'on':''}">${t}</button>`).join('')}</div>
      ${controls[tab]}</section></div>
    <div class="stack"><section class="stack">
      <div class="row"><strong>平衡与热量</strong><small>PHREEQC 3.8.6</small></div>
      <div class="numbers">${meter('方解石 / mmol',num(r?.calcite))+meter('石膏 / mmol',num(r?.gypsum))+meter('末次热量 / J',num(chem.heat))}</div>
      <p class="note accent">末次操作 · ${esc(chem.reaction)}</p>
      <details><summary>离子分布 · mol/kg 水</summary>${ions}<small>离子强度 ${num(r?.I)} mol/kg · 电荷误差 ${num(r?.chargeError)} %</small></details>
      <details><summary>模型边界与许可</summary><p class="note">封闭稀水溶液，1 mL 近似 1 g 水，体积可加。pH 按电荷平衡求解，只平衡方解石、石膏两种固相；不模拟气体逸出及结晶时间。只估算无碳酸盐或硫酸盐参与的强酸碱中和放热 57.3 kJ/mol，忽略其他反应热。比热 4.184 J/(g·K)。不作为实际操作依据。</p><button id="rights">查看 USGS 声明</button></details>
    </section><section><h2>pH 随操作次序变化 · ${String.fromCharCode(65+choice)}</h2><canvas id="plot"></canvas>
      <div class="row"><small>操作记录 · ${chem.steps.length}/180</small><button id="undo" ${chem.steps.length?'':'disabled'}>撤销一步</button></div>
      ${chem.events.slice(-8).reverse().map(e=>`<div class="line">${esc(e.label)}<small>${num(e.ml)} mL · pH ${num(e.pH)} · ${num(e.temp)} °C</small></div>`).join('')}
      <button id="restart" class="remove spacer">重新开始</button></section></div>`);
  const data=events.map((e,i)=>[i+1,e.pH]);plot($('plot'),data,data.at(-1),'pH');
  chem.vessels.forEach((_,i)=>on('v'+i,()=>{choice=i;renderChem()}));
  Object.keys(tabs).forEach(k=>on('tab'+k,()=>{tab=k;renderChem()}));
  if(tab==='add'){
    on('reagent',()=>{reagent=$('reagent').value;renderChem()},'change');
    on('pipette',()=>{if(+$('pipette').value)$('ml').value=$('pipette').value},'change');
    on('dose',()=>{
      const args={op:'add',to:choice,reagent,c:$('conc')?val('conc'):0,ml:val('ml'),temp:val('temp')};
      const next=Chemistry.act(chem,args);
      ml=args.ml;temp=args.temp;if(args.c)conc=args.c;
      chem=next;config.steps=next.steps;persist();renderChem();
    });
    on('refill',()=>change({op:'refill',to:choice,reagent}));
  }
  if(tab==='transfer')on('pour',()=>change({op:'transfer',to:choice,from:+$('from').value,ml:val('take'),clear:$('how').selectedIndex===1}));
  if(tab==='bath')on('warm',()=>change({op:'bath',to:choice,temp:val('bath'),seconds:val('seconds')}));
  if(tab==='gear'){
    for(const op of ['new','replace'])on(op,()=>change({op,to:choice,type:$('glass').value}));
    on('empty',()=>change({op:'drain',to:choice}));
  }
  on('undo',()=>{
    const steps=config.steps.slice(0,-1),old=choice;
    const next=steps.length?Models.recipe({...config,steps}):Chemistry.fresh();
    config.steps=steps;chem=next;choice=Math.min(old,chem.vessels.length-1);persist();renderChem();
  });
  on('restart',()=>{modal('清空整张实验台？','<button class="remove" id="yes">清空并恢复初始库存</button>');on('yes',()=>{activate(defaults.chemistry);$('modal').close()})});
  on('presets',()=>{
    const examples=[['酸碱滴定','HCl','NaOH'],['方解石沉淀','CaCl2','Na2CO3'],['石膏析出','CaCl2','Na2SO4']];
    modal('实验方案',examples.map(([title],i)=>`<button id="preset${i}">${title}</button>`).join(''));
    examples.forEach(([name,a,b],i)=>on('preset'+i,()=>{
      const add=(reagent,ml)=>({op:'add',reagent,ml,to:0,c:.1,temp:25});
      preview(JSON.stringify({schema:1,kind:'chemistry',name,steps:i?[add(a,20),add(b,20)]:[add(a,10),...[4,4,1,.5,.5,.5,.5,1].map(x=>add(b,x))]}));
    }));
  });
  on('rights',()=>modal('软件许可',`<pre>${esc(globalThis.pqRights)}</pre>`));
}

function renderModel(){
  const m=config,x=m.parameters[axis];
  set('main',`<div class="stack"><section class="stack">
    <div class="row"><strong>模型输出</strong><button id="templates">切换模型</button></div>
    <div class="formula">${esc(m.output)} = ${esc(m.formula)}</div>
    <div class="value" id="result"></div>
    <label>扫描变量<select id="axis">${m.parameters.map((p,i)=>option(i,p.name+' / '+p.unit,i===axis)).join('')}</select></label>
    <canvas id="curve"></canvas>
    <p class="note">横轴 · ${esc(x.name)} (${esc(x.unit)})　纵轴 · ${esc(m.output)} (${esc(m.unit)})</p>
    <p class="note accent">${esc(m.note)}</p>
    </section></div>
    <section class="stack"><div class="row"><strong>调节参数</strong><button id="extend">编辑模型</button></div>
    ${m.parameters.map((p,i)=>`<div class="param"><div class="row"><label for="n${i}">${esc(p.name)} · ${esc(p.id)}<br>${esc(p.unit)}</label>
    <input id="n${i}" type="number" step="any" value="${p.value}"></div>
    <input aria-label="${esc(p.name)}" type="range" min="${p.min}" max="${p.max}" step="${(p.max-p.min)/400}" id="r${i}" value="${p.value}"></div>`).join('')}
    <p class="note" id="origin">${esc(lastImport||'可通过工具菜单从其他实验导入测量值，系统会核对单位。')}</p>
    <button class="fill" id="edit">创建自定义实验</button></section>`);
  on('axis',()=>{const next=+$('axis').value;try{Models.calculate(m,next);axis=next;renderModel()}catch(e){$('axis').value=axis;throw e}},'change');
  on('extend',()=>editor());
  on('edit',()=>editor({...m,name:'我的模型'}));
  on('templates',()=>{
    modal('模型库',Models.presets.map((p,i)=>`<button class="choice" id="select${i}">${esc(p.name)}<br><small>${esc(p.formula)}</small></button>`).join(''));
    Models.presets.forEach((p,i)=>on('select'+i,()=>preview(JSON.stringify(p))));
  });
  function repaint(){
    const r=Models.calculate(m,axis);
    $('result').textContent=num(r.value)+' '+m.unit;
    plot($('curve'),r.curve,[x.value,r.value],m.output);
  }
  m.parameters.forEach((p,i)=>{
    function changeValue(v){
      const old=p.value;
      try{p.value=Models.bound(v,p.min,p.max);Models.calculate(m,0);repaint();persist()}
      catch(e){p.value=old;notice(e.message)}
      $('r'+i).value=p.value;$('n'+i).value=num(p.value);
    }
    on('n'+i,()=>changeValue(val('n'+i)),'change');
    on('r'+i,()=>changeValue(val('r'+i)),'input');
  });
  repaint();
}

function renderScene(){
  const md=mode==='argon';
  const m=config;
  if(md){gas=Argon.create(m);history=[[0,gas.stats().T]]}
  set('main',`<div class="stack"><section class="scene">
    <canvas id="space" aria-label="三维结构，拖动可旋转"></canvas>
    <div class="tools"><button id="zoomOut" aria-label="缩小">−</button><button id="zoomIn" aria-label="放大">＋</button><button id="spin">旋转</button></div>
    <p class="note">拖动旋转 · ${md?'立方框为周期边界':'依次轻点 2 个原子测距离、3 个测夹角'}</p></section>
    ${md?`<section class="stack"><div class="row"><button class="on" id="run">开始模拟</button><button id="step">前进 50 步</button><button id="reset">复位</button></div>
      <div class="numbers" id="stats"></div><small id="energy"></small></section>`:
    `<section class="stack"><div class="row"><strong>几何测量</strong><button id="clear">清除选择</button></div><div class="value" id="measure"></div>
      <div class="wrap">${m.atoms.slice(0,40).map(([el],i)=>`<button id="atom${i}">${el} · ${i+1}</button>`).join('')}</div></section>`}
    </div>
    <section class="stack">
    ${md?`<h2>氩原子 · NVE</h2>
    <div class="fields">${number('t0','初温 / K',m.temperature,40,600)}${number('rho','约化密度 ρ*',m.density,.04,.6)}</div>
    <button id="restartMD" class="fill">应用参数并重新初始化</button>
    <p id="origin" class="note">${esc(lastImport||'可从化学实验的温度记录导入初温。')}</p>
    <strong>瞬时温度 / K · 时间 / ps</strong><canvas id="tempCurve"></canvas>
    <p class="note accent">27 个粒子 · 周期边界 · 力平移 Lennard-Jones 势 · 速度 Verlet。能量单位 ε，漂移为每粒子能量相对初值的差。</p>
    <details><summary>数值参数与假设</summary><p class="note">σ = 3.405 Å，ε/kB = 119.8 K，步长 0.004312 ps。最小镜像，截断半径 ${num(gas.stats().cut)} σ。初速度去除质心运动，无恒温器。体系小且尚未充分弛豫，不能推断宏观相变。仅保存初始条件，恢复时从第 0 步开始。</p></details>`:
    `<h2>结构库</h2><div class="row"><button id="style">${space?'球棍模式':'放大原子'}</button><button id="custom">编辑坐标</button></div>
    ${Micro.examples.map((x,i)=>`<button class="choice" id="mol${i}">${esc(x.name)}<small>${x.atoms.length} 个原子</small></button>`).join('')}
    <p class="note">坐标单位为 Å。球半径与连接线仅作示意，不表示真实电子密度或化学键级。晶格图为局部截取。</p>`}
    </section>`);
  function pick(i){
    if(md)return;
    if(selected.includes(i))selected=selected.filter(k=>k!==i);
    else selected=selected.length===3?[i]:[...selected,i];
    updateSelection();
  }
  function updateSelection(){
    const v=Micro.measure(m,selected);
    $('measure').textContent=v?v.label+'   '+(typeof v.value==='number'?num(v.value):v.value)+' '+v.unit:'请选择原子';
    m.atoms.slice(0,40).forEach((_,i)=>$('atom'+i).classList.toggle('on',selected.includes(i)));
  }
  scene=Micro.viewer($('space'),pick);
  on('zoomIn',()=>scene.zoom(1.2));on('zoomOut',()=>scene.zoom(1/1.2));
  on('spin',()=>{spin=!spin;$('spin').textContent=spin?'停转':'旋转'});
  function refresh(){
    const s=gas.stats();
    set('stats',meter('步数',s.steps)+meter('时间 / ps',num(s.ps))+meter('温度 / K',num(s.T)));
    $('energy').textContent='动能 '+num(s.kinetic)+' · 势能 '+num(s.potential)+' · 总能 '+num(s.total)+' · 漂移 '+num(s.drift);
    plot($('tempCurve'),history,history.at(-1),'T / K');
  }
  function advance(n){
    gas.step(n);const s=gas.stats();
    history.push([s.ps,s.T]);if(history.length>250)history.shift();
    if(s.steps>=100000){running=false;$('run').disabled=true;$('step').disabled=true;$('run').textContent='已到上限'}
    refresh();
  }
  if(md){
    refresh();
    on('restartMD',()=>activate({...m,temperature:val('t0'),density:val('rho')}));
    on('reset',()=>activate(m));
    on('step',()=>advance(50));
    on('run',()=>{running=!running;$('step').disabled=running;$('run').textContent=running?'暂停':'继续模拟'});
  }else{
    updateSelection();
    on('style',()=>{space=!space;$('style').textContent=space?'球棍模式':'放大原子'});
    on('clear',()=>{selected=[];updateSelection()});
    on('custom',()=>editor());
    Micro.examples.forEach((x,i)=>on('mol'+i,()=>activate(x)));
    m.atoms.slice(0,40).forEach((_,i)=>on('atom'+i,()=>pick(i)));
  }
  let last=0;
  scene.draw(md?gas.snapshot():m,selected,space,false,md?gas.box:0);
  function animate(t){
    if(t-last>32){
      last=t;
      if(md&&running&&!$('modal').open)advance(8);
      scene.draw(md?gas.snapshot():m,selected,space,spin,md?gas.box:0);
    }
    frame=requestAnimationFrame(animate);
  }
  frame=requestAnimationFrame(animate);
}
function readState(){
  let measurements=[],details={};
  if(mode==='chemistry'){
    const v=chem.vessels[choice],r=Chemistry.solve(v);
    details={engine:'IPhreeqc 3.8.6 / phreeqc.dat',vessel:String.fromCharCode(choice+65),inventory_mmol:v.atoms,
      equilibrium:r,units:'ions mol/kgw, solids mmol, conductance µS/cm',recent:chem.events.slice(-5),reaction:chem.reaction};
    if(r)measurements=[point('pH',r.pH,'1'),point('温度',v.temp,'°C'),point('体积',v.ml,'mL'),
      point('方解石',r.calcite,'mmol'),point('石膏',r.gypsum,'mmol'),point('电导率',r.conductance,'µS/cm')];
  }else if(mode==='model'){
    const r=Models.calculate(config,axis);details={...config,axis:config.parameters[axis].id,import:lastImport};
    measurements=[point(config.output,r.value,config.unit),...config.parameters.map(p=>point(p.name,p.value,p.unit))];
  }else if(mode==='molecule'){
    const metric=Micro.measure(config,selected);
    details={atoms:config.atoms.slice(0,40),count:config.atoms.length,selected: selected.map(i=>config.atoms[i]),unit:'Å'};
    if(typeof metric?.value==='number')measurements=[point(metric.label,metric.value,metric.unit)];
  }else{
    const s=gas.stats();details={...config,...s,import:lastImport};
    measurements=[point('瞬时温度',s.T,'K'),point('时间',s.ps,'ps'),point('总能量',s.total,'ε'),point('每粒子能量漂移',s.drift,'ε')];
  }
  return JSON.stringify({source:'ScienceLab',mode,name:config.name,details,measurements});
}
function receive(values){
  if(!Array.isArray(values)||!values.length)throw Error('请先在其他实验的记录页添加测量点。');
  const target=mode==='argon'?[{name:'初温',unit:'K',min:40,max:600}]:
    mode==='chemistry'?[{name:'试剂初温',unit:'°C',min:1,max:85},{name:'加液量',unit:'mL',min:.01,max:250}]:
    mode==='model'?config.parameters:[];
  let choices=[];
  for(const p of target)for(const entry of values){
    const v=Models.convert(entry.value,entry.unit,p.unit);
    if(v!==null&&v>=p.min&&v<=p.max) choices.push({p,entry,v});
  }
  if(!choices.length)throw Error('没有单位和范围都匹配的外部测量值。请检查参数和原记录。');
  modal('导入其他实验的读数',`<small>选择一行确认映射。请核对物理意义，单位相同不一定代表同一种量。</small>`+choices.slice(0,80).map(({p,entry:e,v},i)=>
    `<button class="choice" id="link${i}"><small>${esc(e.origin)} · ${esc(e.quantity)} · ${num(e.value)} ${esc(e.unit)}</small>${esc(p.name)} ← ${num(v)} ${esc(p.unit)}</button>`).join(''));
  choices.slice(0,80).forEach(({p,v,entry:e},i)=>on('link'+i,()=>{
    const origin=e.origin+' · '+e.quantity+' → '+p.name+' '+num(v)+' '+p.unit;
    if(mode==='model'){
      const next=copy(config);next.parameters[config.parameters.indexOf(p)].value=v;activate(next);
    }else if(mode==='argon')activate({...config,temperature:v});
    else{tab='add';if(p.unit==='°C')temp=v;else ml=v;renderChem()}
    lastImport=origin;if($('origin'))$('origin').textContent=origin;
    $('modal').close();notice(origin);
  }));
  return true;
}
async function launch(type,saved){
  mode=type;
  Models.valid(Object.hasOwn(defaults,mode),'工作台不存在');
  $('kicker').textContent=({chemistry:'01   /   AQUEOUS LAB',model:'02   /   MODEL STUDIO',molecule:'03   /   MOLECULES',argon:'04   /   MOLECULAR DYNAMICS'})[type];
  if(type==='chemistry'){
    await new Promise((ok,fail)=>{
      const s=document.createElement('script');s.src='Vendor/engine.js';s.onload=ok;s.onerror=()=>fail(Error('缺少 PHREEQC 文件'));document.head.appendChild(s);
    });
    await Chemistry.init();
  }
  $('library').hidden=false;
  try{
    const stored=JSON.parse(saved||'{}');
    shelf=Array.isArray(stored.shelf)?stored.shelf.slice(0,12):[];
    const current=stored.config;
    activate(current && (mode!=='chemistry'||current.steps.length)?current:defaults[type],false);
  }catch(e){activate(defaults[type],false);notice('未能恢复上次状态。'+e.message)}
  return true;
}
window.studio={launch,readState,preview,receive,
  exportData(snapshot=false){
    const obj=snapshot&&mode==='argon'?gas.snapshot():config;
    if(mode==='chemistry'&&!obj.steps.length)throw Error('请先进行实验');
    return JSON.stringify(obj);
  }
};
