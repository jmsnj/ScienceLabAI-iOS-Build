// Read-only sampling, performed when a user asks or explicitly records a point.
(() => {
  const clean = value => String(value || '').replace(/[\u202a-\u202e\u2066-\u2069]/g, '').trim().slice(0, 120);
  const shown = el => !el.closest('[hidden],[aria-hidden="true"],[inert]') && el.getClientRects().length;
  const label = el => clean(el.getAttribute('aria-label') ||
    (el.getAttribute('aria-labelledby') || '').split(' ').map(id => document.getElementById(id)?.textContent).join(' ') ||
    el.labels?.[0]?.textContent || el.title);
  window.labRead = adapter => {
    const result = {source:'visual', controls:[]};
    try {
      if (adapter === 'circuit' && window.CircuitJS1?.exportCircuit) {
        const circuit = window.CircuitJS1.exportCircuit();
        if (typeof circuit === 'string' && circuit.length <= 12000) {
          return JSON.stringify({source:'CircuitJS1.exportCircuit',circuit,time_s:window.CircuitJS1.getTime?.()});
        }
      }
      if (adapter === 'pendulum') {
        const sim = window.app?.sim, vars = sim?.getVarsList?.();
        if (!vars) return JSON.stringify(result);
        const values = {};
        vars.getValues(true).forEach((v,i) => {
          if (Number.isFinite(v)) values[clean(vars.getVariable(i).getName())] = v;
        });
        return JSON.stringify({source:'myPhysicsLab',values, length_m:sim.getLength(),
          gravity_m_s2:sim.getGravity(),mass_kg:sim.getMass(),damping:sim.getDamping(),
          driveAmplitude:sim.getDriveAmplitude(), driveFrequency:sim.getDriveFrequency()});
      }
      if (adapter === 'ray') {
        const scene = window.editor?.scene?.toJSON?.() || window.scene?.toJSON?.();
        if (typeof scene === 'string' && scene.length < 12000 && Array.isArray(JSON.parse(scene).objs))
          return JSON.stringify({source:'scene JSON',scene:JSON.parse(scene)});
      }
      if (adapter !== 'visual') {
        for (const el of document.querySelectorAll('input[type=range],[aria-valuetext],[aria-valuenow],select,input[type=number],[role=radio][aria-checked=true]')) {
          if (!shown(el) || el.disabled || el.type === 'password') continue;
          const value = clean(el.getAttribute('aria-valuetext') || el.getAttribute('aria-valuenow') || el.value || el.getAttribute('aria-checked'));
          if (value) result.controls.push({label:label(el),value});
          if (result.controls.length >= 32) break;
        }
        if (result.controls.length) result.source = 'DOM';
      }
    } catch (_) { /* Treat inaccessible state as unavailable. */ }
    return JSON.stringify(result);
  };
  let last = 0;
  document.addEventListener('pointerup', e => {
    if (!e.isTrusted || Date.now() - last < 300) return;
    last = Date.now();
    const el = e.target.closest('button,[role=button],select,input[type=range]');
    const action = el ? label(el) || clean(el.innerText) : '';
    window.webkit?.messageHandlers?.observation?.postMessage(action || '画面交互');
  }, true);
})();
