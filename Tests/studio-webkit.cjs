'use strict';
// npm install --no-save playwright && npx playwright install webkit
const {webkit}=require('playwright'), {pathToFileURL}=require('node:url'),assert=require('node:assert/strict');
(async()=>{
  const b=await webkit.launch({executablePath:webkit.executablePath()});
  let snapshot,temp;
  try{
    for(const id of ['chemistry','model','argon','molecule']){
      const p=await b.newPage({viewport:{width:359,height:660}});
      p.setDefaultTimeout(8000);
      const errors=[],requests=[];
      p.on('pageerror',e=>errors.push(e.message));
      p.on('request',r=>{if(!r.url().startsWith('file:'))requests.push(r.url())});
      await p.route(/^https?:/,r=>r.abort());
      await p.addInitScript({path:'LabContent/Bridge.js'});
      await p.addInitScript(()=>{
        window.webkit={messageHandlers:{studioSave:{postMessage:s=>{window.saved=s}}}};
      });
      const open=async saved=>{
        await p.goto(pathToFileURL(process.cwd()+'/LabContent/Studio/index.html').href);
        await p.evaluate(([kind,s])=>studio.launch(kind,s),[id,saved]);
      };
      const state=()=>p.evaluate(()=>JSON.parse(studio.readState()));
      const tap=async selector=>p.locator('#'+selector).click();
      const preview=obj=>p.evaluate(text=>studio.preview(text),obj);
      const receive=data=>p.evaluate(items=>studio.receive(items),data);
      const exported=()=>p.evaluate(()=>studio.exportData());
      await open('');
      assert.equal((await state()).mode,id);
      assert.equal(await p.evaluate(()=>document.documentElement.scrollWidth),359);
      if(id==='chemistry'){
        await tap('dose');
        assert.ok((await state()).measurements[0].value<1.1);
        await p.selectOption('#reagent','NaOH');await tap('dose');
        const s=await state();
        temp=s.measurements[1];
        assert.ok(temp.value>25.6&&temp.value<25.8);
        await tap('undo');assert.ok((await state()).measurements[0].value<1.1);
        await tap('presets');await tap('preset1');
        assert.equal((await state()).measurements[3].value,0);
        await tap('apply');assert.ok((await state()).measurements[3].value>1.9);
        await tap('v1');await tap('tabtransfer');await tap('pour');
        assert.equal((await state()).measurements[2].value,5);
        await tap('tabbath');await tap('warm');assert.ok((await state()).measurements[1].value>40);
      }
      if(id==='model'){
        await tap('templates');await tap('select2');await tap('apply');
        const before=await exported();
        await assert.rejects(preview(JSON.stringify({...JSON.parse(before),formula:'eval(42)'})));
        await assert.rejects(receive([{origin:'其他',quantity:'体积',value:5,unit:'mL'}]));
        await receive([{origin:'欧姆定律',quantity:'电压',value:6,unit:'V'}]);
        assert.equal(await exported(),before);
        await tap('link0');assert.equal((await state()).measurements[0].value,.072);
      }
      if(id==='molecule'||id==='argon'){
        const painted=()=>p.evaluate(()=>{
          const c=document.getElementById('space');
          return Array.from(c.getContext('2d').getImageData(0,0,c.width,c.height).data).filter((n,i)=>i%4===3&&n>100).length;
        });
        assert.ok(await painted()>1500);
        await tap('spin');await tap('zoomIn');await tap('spin');
        if(id==='argon'){
          await receive([{origin:'化学',...temp}]);await tap('link0');
          assert.ok(Math.abs((await state()).details.T-temp.value-273.15)<.001);
          await tap('step');assert.equal((await state()).details.steps,50);
          snapshot=await p.evaluate(()=>studio.exportData(true));
        }else{
          for(const atom of [1,0,2])await tap('atom'+atom);
          assert.ok(Math.abs((await state()).measurements[0].value-104.51)<.01);
          await preview(snapshot);assert.equal((await state()).details.count,3);
          await tap('apply');assert.equal((await state()).details.count,27);
        }
      }
      await tap('library');await tap('store');await tap('close');
      const saved=await p.evaluate(()=>window.saved),before=await exported();
      assert.equal(JSON.parse(saved).shelf.length,1);
      await p.setViewportSize({width:980,height:685});
      await open(saved);
      assert.equal(await exported(),before);
      assert.equal(await p.evaluate(()=>document.documentElement.scrollWidth),980);
      await preview(String.fromCharCode(96).repeat(3)+'json\n'+before+'\n'+String.fromCharCode(96).repeat(3));
      await tap('close');
      assert.equal(await exported(),before);
      assert.deepEqual(errors,[]);assert.deepEqual(requests,[]);
      console.log('PASS · WebKit offline, phone and tablet widths, preview, round trip ·',id);
      await p.close();
    }
  }finally{await b.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
