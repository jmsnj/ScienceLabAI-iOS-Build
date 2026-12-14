// Closed aqueous systems. Inventory uses mL, mmol and degrees Celsius.
globalThis.Chemistry = (() => {
  const salts = {
    H2O:['纯水','H₂O',{}], HCl:['盐酸','HCl',{Cl:1}], NaOH:['氢氧化钠','NaOH',{Na:1}],
    NaCl:['氯化钠','NaCl',{Na:1,Cl:1}], CaCl2:['氯化钙','CaCl₂',{Ca:1,Cl:2}],
    Na2CO3:['碳酸钠','Na₂CO₃',{Na:2,C:1}], NaHCO3:['碳酸氢钠','NaHCO₃',{Na:1,C:1}],
    Na2SO4:['硫酸钠','Na₂SO₄',{Na:2,S:1}]
  };
  const glass = {beaker:['烧杯',250],flask:['锥形瓶',150],tube:['试管',20],cylinder:['量筒',100],burette:['滴定管',50]};
  const names = ['Na','Ca','Cl','C','S'];
  const empty = type => ({type,ml:0,temp:25,acid:0,atoms:{Na:0,Ca:0,Cl:0,C:0,S:0}});
  function range(x,min,max) {
    if (!Number.isFinite(x) || x < min || x > max) throw Error('数值应在 '+min+' 至 '+max+' 之间');
    return x;
  }
  let solver;
  async function init(){
    if (solver) return;
    const mod = await WebAssembly.compile(Uint8Array.from(atob(pqBinary), x=>x.charCodeAt(0)));
    const m = await createPhreeqc({instantiateWasm(imports,ok){ok(new WebAssembly.Instance(mod,imports))}});
    const id=m._CreateIPhreeqc();
    function command(fn,str) {
      const n = str.length*4+1, p = m._malloc(n);
      try {
        m.stringToUTF8(str,p,n);
        if (fn(id,p)!==0) throw Error('PHREEQC 求解失败，操作未生效。'+m.UTF8ToString(m._GetErrorString(id)).slice(0,160));
      } finally { m._free(p); }
    }
    command(m._LoadDatabaseString,pqDatabase);
    m._SetSelectedOutputStringOn(id,1);
    solver = input=>{
      command(m._RunString,input);
      const lines=m.UTF8ToString(m._GetSelectedOutputString(id)).trim().split(/\r?\n/);
      // DELETE may emit the previous table header before the new one.
      const keys=lines.filter(x=>x.trim().startsWith('pH')).pop().trim().split(/\s+/), values=lines[lines.length-1].trim().split(/\s+/).map(Number);
      if (lines.length<2 || values.length!==keys.length || values.some(x=>!Number.isFinite(x))) throw Error('平衡解无效');
      const data=Object.fromEntries(keys.map((key,i)=>[key,values[i]]));
      if (!Number.isFinite(data.pH) || Math.abs(data.pct_err)>0.001) throw Error('电荷不平衡，操作已取消');
      return data;
    };
  }

  function solve(v){
    if (!v.ml) return null;
    if (!solver) throw Error('请等待离线求解器启动');
    const totals=names.filter(k=>v.atoms[k]>1e-12).map(k=>{
      const label=({C:'C(4)', S:'S(6)'})[k]||k;
      return label+' '+(v.atoms[k]/v.ml).toExponential(12);
    });
    const phases=[];
    if (v.atoms.Ca>1e-12 && v.atoms.C>1e-12) phases.push('Calcite');
    if (v.atoms.Ca>1e-12 && v.atoms.S>1e-12) phases.push('Gypsum');
    const input=['DELETE','-all','END','SOLUTION 1','units mol/kgw','temp '+v.temp,
      'pH 7 charge',...totals,'-water '+v.ml/1000,
      ...(phases.length ? ['EQUILIBRIUM_PHASES 1',...phases.map(p=>p+' 0 0')] : []),
      'SELECTED_OUTPUT 1','-reset false','-high_precision true','-pH true','-ionic_strength true',
      '-percent_error true','-molalities H+ OH- Ca+2 Na+ Cl- HCO3- CO3-2 SO4-2',
      ...(phases.length ? ['-equilibrium_phases '+phases.join(' '),'-saturation_indices '+phases.join(' ')] : []),
      'USER_PUNCH 1','-headings conductance','10 PUNCH SC','END',''].join('\n');
    const r=solver(input);
    return {pH:r.pH,I:r.mu,conductance:r.conductance,chargeError:r.pct_err,
      calcite:(r.Calcite||0)*1000,gypsum:(r.Gypsum||0)*1000,
      ions:Object.fromEntries(Object.keys(r).filter(k=>k.startsWith('m_')).map(k=>[k.slice(2),r[k]]))};
  }

  function fresh(){
    return {vessels:['beaker','flask','tube'].map(empty),stock:Object.fromEntries(Object.keys(salts).map(k=>[k,500])),
      heat:0,reaction:'选择试剂，向容器加入溶液。',events:[],steps:[]};
  }
  function vessel(s,i){
    if (!Number.isInteger(i) || !s.vessels[i]) throw Error('未找到容器');
    return s.vessels[i];
  }
  function combine(dest,part){
    const ml=dest.ml+part.ml;
    if (ml>glass[dest.type][1]+1e-8) throw Error('超出容器容量，请减少用量');
    const neutral=!(dest.atoms.C || part.atoms.C || dest.atoms.S || part.atoms.S) && dest.acid*part.acid<0 ? Math.min(Math.abs(dest.acid),Math.abs(part.acid)) : 0;
    const heat=57.3*neutral; // J per mmol, strong acid/base approximation
    dest.temp=range((dest.temp*dest.ml+part.temp*part.ml+heat/4.184)/ml,0,90);
    dest.ml=ml;
    dest.acid=(dest.atoms.C || part.atoms.C || dest.atoms.S || part.atoms.S)?0:dest.acid+part.acid;
    for(const k of names) dest.atoms[k]+=part.atoms[k];
    return heat;
  }
  function act(state,step) {
    if (state.steps.length>=180) throw Error('已到 180 步，请导出后新建实验');
    const s=JSON.parse(JSON.stringify(state)), a=step;
    const v=vessel(s,a.to), before=solve(v);
    let label='',heat=0,calcite=before?.calcite||0,gypsum=before?.gypsum||0;
    const letter=i=>String.fromCharCode(65+i);
    switch(a.op){
      case 'add': {
        if(!Object.hasOwn(salts,a.reagent)) throw Error('不支持该试剂');
        const [name,,formula]=salts[a.reagent],p=empty('beaker');
        p.ml=range(a.ml,0.01,250);
        if(p.ml>s.stock[a.reagent]+1e-8) throw Error('试剂余量不足，请补充');
        const c=a.reagent==='H2O'?0:range(a.c,0.000001,0.2);
        p.temp=range(a.temp,1,85);
        for(const k of names) p.atoms[k]=(formula[k]||0)*c*p.ml;
        p.acid=p.atoms.Cl+2*p.atoms.S-p.atoms.Na-2*p.atoms.Ca;
        // Carbonate alkalinity is not a strong-base neutralization equivalent.
        if(a.reagent!=='NaOH' && a.reagent!=='HCl') p.acid=0;
        heat=combine(v,p);
        s.stock[a.reagent]-=p.ml;
        label=name+' '+p.ml+' mL'+(c?' · '+c+' mol/L':'');
        break;
      }
      case 'transfer': {
        const from=vessel(s,a.from);
        if(from===v || !from.ml) throw Error('请从另一个有液体的容器移取');
        const ml=range(a.ml,0.01,from.ml),f=ml/from.ml,r=solve(from);
        const p=empty('beaker');
        p.ml=ml;p.temp=from.temp;p.acid=f*from.acid;
        if(a.clear && ml>=from.ml) throw Error('取上清液时请留出底液');
        const solids={Ca:r.calcite+r.gypsum,C:r.calcite,S:r.gypsum};
        if(!a.clear){calcite+=f*r.calcite;gypsum+=f*r.gypsum;}
        for(const k of names){
          p.atoms[k]=Math.max(0,(from.atoms[k]-(a.clear?(solids[k]||0):0))*f);
          from.atoms[k]=Math.max(0,from.atoms[k]-p.atoms[k]);
        }
        from.acid-=p.acid;from.ml-=ml;
        if(from.ml<1e-8) s.vessels[a.from]=empty(from.type);
        else solve(from);
        heat=combine(v,p); label=letter(a.from)+(a.clear?' 取上清液 ':' 混匀转移 ')+ml+' mL'; break;
      }
      case 'bath': {
        if(!v.ml) throw Error('请先加入溶液');
        const bath=range(a.temp,1,85), seconds=range(a.seconds,1,3600);
        const original=v.temp;
        v.temp=bath+(v.temp-bath)*Math.exp(-seconds*1.5/(4.184*v.ml));
        heat=(v.temp-original)*v.ml*4.184;
        label=bath+' °C 水浴 '+seconds+' s';break;
      }
      case 'replace':
        if(!Object.hasOwn(glass,a.type) || v.ml) throw Error('仅可更换空容器');
        s.vessels[a.to]=empty(a.type);label='换为'+glass[a.type][0];break;
      case 'new':
        if(!Object.hasOwn(glass,a.type) || s.vessels.length>=6) throw Error('最多摆放六件器材');
        s.vessels.push(empty(a.type));label='添加'+glass[a.type][0];break;
      case 'refill':
        if(!Object.hasOwn(salts,a.reagent)) throw Error('试剂无效');
        s.stock[a.reagent]=500;label='补充'+salts[a.reagent][0];break;
      case 'drain':
        s.vessels[a.to]=empty(v.type);label='清空容器';break;
      default: throw Error('无法识别实验操作');
    }
    const target=s.vessels[a.to], result=solve(target), changes=[];
    if(heat>0 && a.op!=='bath') changes.push('H⁺ + OH⁻ → H₂O（强酸碱近似）');
    if(result){
      for(const [delta,eq] of [[result.calcite-calcite,'Ca²⁺ + CO₃²⁻ ⇌ CaCO₃(s)'],[result.gypsum-gypsum,'Ca²⁺ + SO₄²⁻ + 2H₂O ⇌ CaSO₄·2H₂O(s)']]){
        if(Math.abs(delta)>1e-7) changes.push(eq+' · '+(delta>0?'析出 ':'溶解 ')+Math.abs(delta).toPrecision(4)+' mmol');
      }
    }
    s.reaction=changes.join('\n') || '未检测到明显的固相变化或强酸碱中和。';
    s.heat=heat;
    s.steps.push(step);
    s.events.push({label:letter(a.to)+' · '+label,to:a.to,pH:result?.pH,temp:target.temp,ml:target.ml,heat});
    return s;
  }
  return {fresh,init,solve,act,salts,glass};
})();
