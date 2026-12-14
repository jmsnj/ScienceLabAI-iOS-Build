// Molecular coordinates in Å. Reference geometries are schematic, not optimized.
globalThis.Micro=(()=>{
  const {bound,label,dict,valid}=Models;
  const elements={H:['#e0eafa',0.25],C:['#647693',0.4],N:['#4782ff',0.38],O:['#f05f65',0.36],
    Na:['#b19cf7',0.5],Cl:['#56d187',0.52],Ca:['#ffac53',0.56],S:['#f9cc64',0.43],Ar:['#61d9cf',0.4]};
  const molecule=(name,atoms,bonds)=>({schema:1,kind:'molecule',name,atoms,bonds});
  const tetra=1.089/Math.sqrt(3);
  const examples=[
    molecule('水 · H₂O',[['O',0,0,0],['H',.757,.586,0],['H',-.757,.586,0]],[[0,1],[0,2]]),
    molecule('二氧化碳 · CO₂',[['C',0,0,0],['O',1.16,0,0],['O',-1.16,0,0]],[[0,1],[0,2]]),
    molecule('甲烷 · CH₄',[['C',0,0,0],...[[-1,-1,1],[1,-1,-1],[-1,1,-1],[1,1,1]].map(a=>['H',...a.map(x=>x*tetra)])],
      [[0,1],[0,2],[0,3],[0,4]]),
    molecule('氨 · NH₃',[['N',0,0,.38],['H',.94,0,0],['H',-.47,.814,0],['H',-.47,-.814,0]],[[0,1],[0,2],[0,3]]),
    molecule('碳酸根 · CO₃²⁻',[['C',0,0,0],['O',1.28,0,0],['O',-.64,1.109,0],['O',-.64,-1.109,0]],[[0,1],[0,2],[0,3]]),
    molecule('氯化钠 · 晶格片段',Array.from({length:27},(_,i)=>{
      const xyz=[i%3,Math.floor(i/3)%3,Math.floor(i/9)];
      return [i%2?'Cl':'Na',...xyz.map(x=>(x-1)*2.82)];
    }),[])
  ];
  function validate(x){
    dict(x,['schema','kind','name','atoms','bonds']);
    valid(x.schema===1&&x.kind==='molecule' && Array.isArray(x.atoms)&&x.atoms.length>0&&x.atoms.length<=120 &&
      Array.isArray(x.bonds)&&x.bonds.length<=200,'请提供 1–120 个原子及最多 200 条连接');
    for(const a of x.atoms){
      valid(Array.isArray(a)&&a.length===4&&typeof a[0]==='string'&&Object.hasOwn(elements,a[0]),'不支持的原子');
      a.slice(1).forEach(n=>bound(n,-500,500));
    }
    for(const b of x.bonds)valid(Array.isArray(b)&&b.length===2&&b[0]!==b[1]&&b.every(i=>Number.isInteger(i)&&x.atoms[i]),'连接编号无效');
    return molecule(label(x.name),x.atoms,x.bonds);
  }
  const diff=(a,b)=>a.slice(1).map((x,i)=>x-b[i+1]);
  function measure(m,indices){
    const [a,b,c]=indices.map(i=>m.atoms[i]);
    if(!a)return null;
    if(!b)return {label:'原子 '+(indices[0]+1)+' · '+a[0],value:a.slice(1).map(x=>x.toFixed(3)).join(', '),unit:'Å'};
    const u=diff(a,b),d=Math.hypot(...u);
    if(!c)return {label:'原子间距',value:d,unit:'Å'};
    const v=diff(c,b),len=d*Math.hypot(...v);
    if(!len)return null;
    const cos=u.reduce((sum,x,i)=>sum+x*v[i],0)/len;
    return {label:'夹角 · 以第二点为顶点',value:Math.acos(Math.min(1,Math.max(-1,cos)))*180/Math.PI,unit:'°'};
  }

  // Rotations in world coordinates, perspective projection, depth ordering and sphere shading.
  function viewer(canvas,select){
    let yaw=-.38,pitch=.3,zoom=1,pressed,projected=[];
    canvas.addEventListener('pointerdown',e=>{
      canvas.setPointerCapture(e.pointerId);
      pressed={x:e.clientX,y:e.clientY,yaw,pitch};
    });
    canvas.addEventListener('pointermove',e=>{
      if(!pressed)return;
      yaw=pressed.yaw+(e.clientX-pressed.x)*.013;
      pitch=pressed.pitch+(e.clientY-pressed.y)*.013;
    });
    canvas.addEventListener('pointercancel',()=>{pressed=null});
    canvas.addEventListener('pointerup',e=>{
      if(pressed && Math.hypot(pressed.x-e.clientX,pressed.y-e.clientY)<5){
        const rect=canvas.getBoundingClientRect();
        const hit=projected.slice().reverse().find(p=>Math.hypot(e.clientX-rect.left-p.x,e.clientY-rect.top-p.y)<Math.max(12,p.r));
        if(hit)select(hit.id);
      }
      pressed=null;
    });
    function draw(m,selected=[],space=false,spin=false,box=0){
      const width=canvas.clientWidth,height=canvas.clientHeight,ratio=Math.min(devicePixelRatio||1,2);
      if(!width||!height)return;
      if(canvas.width!==Math.round(width*ratio)||canvas.height!==Math.round(height*ratio)){
        canvas.width=Math.round(width*ratio);canvas.height=Math.round(height*ratio);
      }
      const ctx=canvas.getContext('2d');
      ctx.setTransform(ratio,0,0,ratio,0,0);ctx.clearRect(0,0,width,height);
      if(spin&&!pressed)yaw+=.005;
      const center=box?[0,0,0]:[1,2,3].map(i=>m.atoms.reduce((s,a)=>s+a[i],0)/m.atoms.length);
      const radius=box?box*.87:Math.max(...m.atoms.map(a=>Math.hypot(...a.slice(1).map((x,i)=>x-center[i]))+elements[a[0]][1]));
      const scale=Math.min(width,height)*.4/radius*zoom;
      const project=([x,y,z])=>{
        const u=x*Math.cos(yaw)+z*Math.sin(yaw),w=z*Math.cos(yaw)-x*Math.sin(yaw);
        const v=y*Math.cos(pitch)-w*Math.sin(pitch),d=w*Math.cos(pitch)+y*Math.sin(pitch);
        const s=scale/(1-d/(radius*4));
        return {x:width/2+u*s,y:height/2-v*s,z:d,s};
      };
      const line=(a,b,w,col)=>{
        ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);ctx.strokeStyle=col;ctx.lineWidth=w;ctx.stroke();
      };
      if(box){
        const corners=Array.from({length:8},(_,i)=>project([1,2,4].map(k=>(i&k?1:-1)*box/2)));
        corners.forEach((p,i)=>[1,2,4].forEach(k=>{if(!(i&k))line(p,corners[i+k],1,'#789bb77a')}));
      }
      const atoms=m.atoms.map((a,id)=>{
        const p=project(a.slice(1).map((n,i)=>n-center[i]));
        const [color,r]=elements[a[0]];
        return {...p,id,symbol:a[0],color,r:Math.max(3,r*p.s*(space?1.75:1))};
      });
      const shapes=atoms.slice();
      if(!space)for(const [i,j] of m.bonds){
        const a=atoms[i],b=atoms[j];
        shapes.push({a,b,z:Math.min(a.z,b.z)-.001});
      }
      projected=atoms.sort((a,b)=>a.z-b.z);
      for(const p of shapes.sort((a,b)=>a.z-b.z)){
        if(p.a){line(p.a,p.b,Math.max(2,p.a.s*.12),'#9cb2c7');continue}
        const {x,y,r}=p;
        const fill=ctx.createRadialGradient(x-r*.35,y-r*.42,.01,x,y,r);
        fill.addColorStop(0,'#fff');fill.addColorStop(.36,p.color);fill.addColorStop(1,shade(p.color));
        ctx.fillStyle=fill;ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fill();
        if(selected.includes(p.id)){
          ctx.strokeStyle='#ffdb6e';ctx.lineWidth=3;ctx.stroke();
          ctx.fillStyle='white';ctx.font='bold 13px sans-serif';ctx.fillText(String(selected.indexOf(p.id)+1),x+r,y-r);
        }
        if(r>14&&!box){ctx.fillStyle='#0b1a30';ctx.font='bold 14px sans-serif';ctx.textAlign='center';ctx.fillText(p.symbol,x,y+5)}
      }
    }
    function shade(color){return 'rgb('+color.match(/[a-f0-9]{2}/gi).map(v=>Math.floor(parseInt(v,16)*.43)).join(',')+')'}
    return {draw,zoom:x=>zoom=Math.min(2.4,Math.max(.55,zoom*x))};
  }
  return {validate,examples,viewer,measure};
})();

// Argon Lennard-Jones 12–6. Reduced units. Periodic cube, minimum image,
// force-shifted cutoff. Velocity Verlet with fixed step in the NVE ensemble.
globalThis.Argon=(()=>{
  const N=27,dt=.002,sigma=3.405,epsilon=119.8,tau=2.156;
  function validate(o){
    Models.dict(o,['schema','kind','name','temperature','density','seed']);
    Models.valid(o.schema===1&&o.kind==='argon'&&Number.isInteger(o.seed),'氩模型参数无效');
    Models.label(o.name);Models.bound(o.temperature,40,600);Models.bound(o.density,.04,.6);Models.bound(o.seed,1,2147483646);
    return o;
  }
  function create(options){
    const o=validate(options);
    let seed=o.seed;
    function rand(){seed=(seed*16807)%2147483647;return seed/2147483647}
    const L=Math.cbrt(N/o.density),cut=Math.min(2.5,L/2),u6=cut**-6;
    const vc=4*u6*(u6-1),fc=24*u6*(2*u6-1)/cut;
    const p=new Float64Array(3*N),v=p.slice(),a=p.slice();
    for(let k=0;k<p.length;k++){
      p[k]=(Math.floor(k/3/3**(k%3))%3-1)*L/3;
      v[k]=Math.sqrt(-2*Math.log(rand()))*Math.cos(2*Math.PI*rand());
    }
    for(let j=0;j<3;j++){
      let sum=0;for(let i=j;i<v.length;i+=3)sum+=v[i];
      for(let i=j;i<v.length;i+=3)v[i]-=sum/N;
    }
    const kinetic=()=>v.reduce((s,x)=>s+x*x/2,0);
    const factor=Math.sqrt((3*N-3)*o.temperature/(2*epsilon*kinetic()));
    for(let k=0;k<v.length;k++)v[k]*=factor;
    function forces(){
      a.fill(0);
      let U=0;
      const image=d=>d-L*Math.round(d/L);
      for(let i=0;i<p.length;i+=3)for(let j=0;j<i;j+=3){
        const x=image(p[i]-p[j]),y=image(p[i+1]-p[j+1]),z=image(p[i+2]-p[j+2]);
        const r2=x*x+y*y+z*z;
        if(r2>=cut*cut)continue;
        const r=Math.sqrt(r2),q=r2**-3,g=(24*q*(2*q-1)/r-fc)/r;
        U+=4*q*(q-1)-vc+(r-cut)*fc;
        a[i]+=g*x;a[j]-=g*x;a[i+1]+=g*y;a[j+1]-=g*y;a[i+2]+=g*z;a[j+2]-=g*z;
      }
      return U;
    }
    let U=forces(),steps=0;
    const initial=U+kinetic();
    function step(n){
      for(let i=0;i<n;i++){
        for(let k=0;k<p.length;k++){
          v[k]+=a[k]*dt*.5;p[k]+=v[k]*dt;p[k]-=L*Math.round(p[k]/L);
        }
        U=forces();
        for(let k=0;k<p.length;k++)v[k]+=a[k]*dt*.5;
        steps++;
      }
    }
    function stats(){
      const K=kinetic();
      return {steps,ps:steps*dt*tau,T:2*K*epsilon/(3*N-3),potential:U,kinetic:K,total:U+K,drift:(K+U-initial)/N,cut};
    }
    const snapshot=()=>({schema:1,kind:'molecule',name:'Ar · '+steps+' 步',
      atoms:Array.from({length:N},(_,i)=>['Ar',...p.slice(3*i,3*i+3).map(x=>x*sigma)]),bonds:[]});
    return {stats,step,snapshot,box:L*sigma};
  }
  return {validate,create};
})();
