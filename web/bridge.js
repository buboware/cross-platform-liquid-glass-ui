// Shared host contract. Native code receives semantic events after the DOM handler.
(() => {
  const semantic = ['prism:change', 'prism:dialog-result', 'prism:record-select',
    'prism:record-change', 'prism:accountview', 'prism:accountchange',
    'prism:file-ready', 'prism-spatial-action', 'prism-spatial-fallback'];
  function publish(detail) {
    window.dispatchEvent(new CustomEvent('prism-host', {detail}));
    window.webkit?.messageHandlers?.prism?.postMessage(detail);
  }
  for (const type of ['change', 'click', ...semantic]) {
    document.addEventListener(type, event => {
      const target = event.target.closest?.('button,input,select,textarea,[data-key],[data-component]');
      if (!target || (type === 'click' && !target.matches('button'))) return;
      const component = target.closest('[data-component]')?.dataset.component || '';
      const key = target.closest('[data-key]')?.dataset.key || target.name || target.id || '';
      const value = type === 'prism:change' ? (event.detail?.checked ?? event.detail?.value ?? null) :
        target.matches('[type=checkbox],[type=radio]') ? target.checked :
        target.matches('input:not([type=password],[type=file],[data-account-digit]),textarea,select') ? target.value : null;
      // MouseEvent.detail is a click count. Only Prism custom events carry payloads.
      publish({type, component, key, value, detail: semantic.includes(type) ? event.detail : null});
    });
  }
  window.addEventListener('prism:ready', () => publish({type:'ready', component:'',key:'',value:null,detail:null}));
})();
