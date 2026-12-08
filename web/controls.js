/* Build from the original kit's markup. No custom pointer or animation handlers. */
(() => {
  function create(kind, {key, label = '', value, options, min, max, step, disabled = false} = {}) {
    const template = document.getElementById('prism-control-' + kind);
    if (!(template instanceof HTMLTemplateElement)) throw new TypeError('Unknown control: ' + kind);
    const root = template.content.firstElementChild.cloneNode(true);
    const input = root.matches('input,button,textarea,select') ? root :
      root.querySelector('input,button,textarea,select');
    if (key) root.dataset.key = key;
    if (input?.matches('button')) input.type = 'button';
    if (label && input) input.setAttribute('aria-label', label);
    if (kind === 'button') {
      root.textContent = label;
      root.removeAttribute('data-toast');
    } else if (kind === 'switch') {
      root.querySelector('.setting-title').textContent = label;
      input.setAttribute('aria-checked', String(value === true));
      input.dataset.prismDefaultChecked = String(value === true);
    } else if (kind === 'checkbox' || kind === 'radio') {
      root.replaceChildren(input, document.createTextNode(label));
      input.defaultChecked = input.checked = value === true;
      if (kind === 'radio') input.name = options?.[0] || key || 'prism-radio';
    } else if (kind === 'slider') {
      root.querySelector('.range-label span').textContent = label;
      input.removeAttribute('data-suffix');
      input.min = min ?? 0; input.max = max ?? 100; input.step = step ?? 1;
      input.value = value ?? input.min;
      input.defaultValue = input.value;
    } else if (kind === 'tabs') {
      const labels = options || [];
      if (!labels.length) throw new TypeError('tabs requires options');
      root.setAttribute('aria-label', label);
      root.dataset.prismDefaultTab = String(Math.max(0, labels.indexOf(value)));
      for (const b of root.querySelectorAll('button')) b.remove();
      labels.forEach((text, index) => {
        const b = document.createElement('button');
        b.textContent = text; b.type = 'button'; b.disabled = disabled;
        const active = index === Math.max(0, labels.indexOf(value));
        b.setAttribute('role','tab'); b.setAttribute('aria-selected', String(active));
        b.tabIndex = active ? 0 : -1; root.append(b);
      });
    } else if (kind === 'select' || kind === 'text' || kind === 'textarea') {
      root.querySelector('.lg-label').textContent = label;
      if (kind === 'select') {
        input.replaceChildren(...(options || []).map(text => new Option(text,text)));
      } else { input.placeholder = ''; }
      if (value != null) input.value = value;
      if (kind === 'select') {
        for (const option of input.options) option.defaultSelected = option.selected;
      } else {
        input.defaultValue = input.value;
      }
    } else if (kind === 'progress') {
      root.setAttribute('aria-label', label);
      if (value == null) { root.removeAttribute('aria-valuenow'); root.classList.add('is-indeterminate'); }
      else { root.classList.remove('is-indeterminate'); root.setAttribute('aria-valuenow', String(Math.min(100,Math.max(0,Number(value))))); }
    } else if (kind === 'spinner') { root.setAttribute('role','status'); root.setAttribute('aria-label',label); root.removeAttribute('aria-hidden'); }
    if (input && kind !== 'tabs') input.disabled = disabled;
    return root;
  }
  window.PrismControls = Object.freeze({create});
  for (const spec of document.querySelectorAll('script[type="application/json"][data-prism-controls]')) {
    const controls = JSON.parse(spec.textContent);
    spec.replaceWith(...controls.map(({kind, ...config}) => create(kind, config)));
  }
})();
