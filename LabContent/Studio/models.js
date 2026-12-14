// Declarative scalar models. There is no eval, user script or network API.
globalThis.Models = (() => {
  const functions={sin:Math.sin,cos:Math.cos,tan:Math.tan,log:Math.log10,ln:Math.log,
                   exp:Math.exp,sqrt:Math.sqrt,abs:Math.abs};
  function valid(ok,msg='请检查插件格式'){ if(!ok) throw Error(msg); }
  function bound(x,min,max){valid(typeof x==='number' && Number.isFinite(x) && x>=min && x<=max,'数值超出范围');return x;}
  function label(s,n=48){valid(typeof s==='string' && s.trim() && s.length<=n && !/[<>\u0000-\u001f]/.test(s),'名称或说明无效');return s.trim()}
  function dict(o,allowed){
    valid(o && Object.getPrototypeOf(o)===Object.prototype && Object.keys(o).every(k=>allowed.includes(k)),'插件字段不受支持');
  }
  function compile(source,keys){
    valid(typeof source==='string' && source.length<=240,'表达式最多 240 个字符');
    const t=source.match(/\d*\.?\d+(?:[eE][+-]?\d+)?|[a-zA-Z][a-zA-Z0-9_]*|\S/g)||[];
    valid(t.length>0 && t.length<=120,'表达式为空或过长');
    let i=0;
    function expr(min=0){
      const atom=t[i++];
      let left;
      if(atom==='('){left=expr();valid(t[i++]===')','缺少右括号')}
      else if(atom==='-' || atom==='+'){const e=expr(3);left=p=>atom==='-'?-e(p):e(p)}
      else if(Object.hasOwn(functions,atom)){
        valid(t[i++]==='(','函数缺少左括号');const e=expr();valid(t[i++]===')','函数缺少右括号');
        left=p=>functions[atom](e(p));
      } else if(atom==='pi') left=()=>Math.PI;
      else if(keys.includes(atom)) left=p=>p[atom];
      else {const number=Number(atom);valid(Number.isFinite(number),'未知变量或函数 '+String(atom).slice(0,32));left=()=>number}
      while(i<t.length){
        const op=t[i],prec=op==='^'?3:op==='*'||op==='/'?2:op==='+'||op==='-'?1:-1;
        if(prec<min)break;
        i++;const a=left,b=expr(prec+(op==='^'?0:1));
        left=p=>{const x=a(p),y=b(p);return op==='+'?x+y:op==='-'?x-y:op==='*'?x*y:op==='/'?x/y:x**y;};
      }
      return left;
    }
    const fn=expr();valid(i===t.length,'无法识别表达式');
    return p=>{const v=fn(p);valid(Number.isFinite(v)&&Math.abs(v)<1e100,'表达式在该范围内无有限实数解');return v;};
  }
  const param=(id,name,unit,min,max,value)=>({id,name,unit,min,max,value});
  const model=(name,note,formula,output,unit,parameters)=>({schema:1,kind:'model',name,note,formula,output,unit,parameters});
  const presets=[
    model('单摆周期','固定悬点、小振幅、无阻尼。','2*pi*sqrt(L/g)','周期','s',
      [param('L','摆长','m',0.01,5,1),param('g','重力加速度','m/s²',0.1,30,9.8)]),
    model('理想气体压强','理想气体，容积和物质的量为正。','n*8.314462618*T/V','压强','kPa',
      [param('T','温度','K',200,600,298.15),param('V','体积','L',0.01,30,22.4),param('n','物质的量','mol',0.001,3,1)]),
    model('电阻发热功率','恒定电阻，忽略温升导致的阻值变化。','U^2/R','功率','W',
      [param('U','电压','V',0,12,4.5),param('R','电阻','Ω',1,2000,500)]),
    model('阻尼振动','欠阻尼简谐振动，w 为阻尼角频率。','A*exp(-b*t)*cos(w*t)','位移','m',
      [param('t','时间','s',0,20,0),param('A','初振幅','m',0,5,1),param('b','衰减系数','1/s',0,1,0.15),param('w','角频率','rad/s',0.1,6,2)])
  ];
  function validate(obj){
    dict(obj,['schema','kind','name','note','formula','output','unit','parameters']);
    valid(obj.schema===1 && obj.kind==='model' && Array.isArray(obj.parameters) &&
      obj.parameters.length>0 && obj.parameters.length<=8,'模型须有 1 至 8 个参数');
    const keys=[];
    const params=obj.parameters.map(p=>{
      dict(p,['id','name','unit','min','max','value']);
      valid(typeof p.id==='string' && /^[a-zA-Z][a-zA-Z0-9_]{0,11}$/.test(p.id) && !keys.includes(p.id) &&
        !Object.hasOwn(functions,p.id) && p.id!=='pi' && !(p.id in Object.prototype),'变量名无效、保留或重复');
      keys.push(p.id);
      bound(p.min,-1e12,1e12);bound(p.max,-1e12,1e12);valid(p.max>p.min,'最大值应大于最小值');
      return param(p.id,label(p.name),label(p.unit,16),p.min,p.max,bound(p.value,p.min,p.max));
    });
    const m=model(label(obj.name),label(obj.note,250),obj.formula,label(obj.output),label(obj.unit,16),params);
    calculate(m,0);
    return m;
  }
  function calculate(m,axis){
    const p=m.parameters[axis],values=Object.fromEntries(m.parameters.map(q=>[q.id,q.value]));
    const fn=compile(m.formula,Object.keys(values)), value=fn(values), curve=[];
    for(let i=0;i<=200;i++){
      const x=p.min+(p.max-p.min)*i/200;
      values[p.id]=x;curve.push([x,fn(values)]);
    }
    return {value,curve};
  }
  // Dimensions are carried explicitly. Unmatched units never bind.
  function convert(x,from,to) {
    if(!Number.isFinite(x))return null;
    if(from===to)return x;
    const u={'K':['temp',1,0],'°C':['temp',1,273.15],'mL':['vol',0.001,0],'L':['vol',1,0],
      'm':['len',1,0],'cm':['len',.01,0],'Å':['len',1e-10,0],'A':['amp',1,0],'mA':['amp',.001,0],
      'mol':['mol',1,0],'mmol':['mol',.001,0],'Pa':['pressure',1,0],'kPa':['pressure',1000,0]};
    if(!Object.hasOwn(u,from)||!Object.hasOwn(u,to)||u[from][0]!==u[to][0])return null;
    return (x*u[from][1]+u[from][2]-u[to][2])/u[to][1];
  }
  function recipe(input){
    dict(input,['schema','kind','name','steps']);
    valid(input.schema===1 && input.kind==='chemistry' && Array.isArray(input.steps) &&
      input.steps.length>0 && input.steps.length<=180,'需要 1 至 180 个实验步骤');
    label(input.name);
    let state=Chemistry.fresh();
    const fields={add:['reagent','c','ml','temp'],transfer:['from','ml','clear'],bath:['temp','seconds'],
      new:['type'],replace:['type'],drain:[],refill:['reagent']};
    for(const a of input.steps){
      valid(typeof a?.op==='string' && Object.hasOwn(fields,a.op),'未知操作');
      dict(a,['op','to',...fields[a.op]]);
      for(const k of ['reagent','type']) if(k in a) label(a[k],16);
      if('clear' in a)valid(typeof a.clear==='boolean');
      if('c' in a)bound(a.c,0,0.2);
      state=Chemistry.act(state,a);
    }
    return state;
  }
  return {validate,calculate,compile,presets,recipe,convert,valid,label,dict,bound};
})();
