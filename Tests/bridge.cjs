const {chromium} = require('playwright');
const fs = require('node:fs'), assert = require('node:assert/strict'), crypto = require('node:crypto');
(async()=>{
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM_PATH || undefined});
  try {
    const items = fs.readdirSync('LabContent/Manifests').map(f=>JSON.parse(fs.readFileSync('LabContent/Manifests/'+f)));
    const queue = items.filter(x=>x.provider==='PhET' && (x.bundled || (process.argv[2] && x.offline)));
    async function run() {
      while (queue.length) {
        const lab = queue.shift();
        const file = lab.bundled ? 'LabContent/Simulations/'+lab.id+'/index.html' : process.argv[2]+'/'+lab.id+'.html';
        const data = fs.readFileSync(file);
        assert.equal(crypto.createHash('sha256').update(data).digest('hex'),lab.sha256);
        const p = await browser.newPage({offline:true,viewport:{width:900,height:600}});
        const errors = [];
        p.on('pageerror',e=>errors.push(e.message));
        await p.route('**/*', r=>r.request().url()==='http://localhost/simulation' ?
          r.fulfill({body:data,contentType:'text/html'}) : r.abort());
        await p.addInitScript({path:'LabContent/Bridge.js'});
        await p.goto('http://localhost/simulation');
        await p.waitForFunction(()=>document.querySelectorAll('svg,canvas').length>=2,null,{timeout:30000});
        await p.waitForTimeout(1200);
        const read = () => p.evaluate(()=>JSON.parse(window.labRead('pdom')));
        const state = await read();
        assert.ok(['DOM','visual'].includes(state.source));
        if (lab.id === 'ohms-law') {
          const slider = p.locator('input[type=range]').first();
          assert.deepEqual(state.controls.map(t=>t.value),['4.5 Volts','500 Ohms']);
          await slider.press('ArrowUp');
          await p.waitForTimeout(300);
          const updated = await read();
          assert.notEqual(updated.controls[0].value,state.controls[0].value);
          console.log('Voltage change',state.controls[0].value,updated.controls[0].value);
        }
        assert.deepEqual(errors,[]);
        console.log('PASS',lab.id,state.source);
        await p.close();
      }
    }
    await Promise.all([run(),run()]);
  } finally { await browser.close(); }
})().catch(e=>{console.error(e); process.exitCode=1;});
