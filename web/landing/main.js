// Progressive enhancements: language preference persistence, scroll-progress fallback,
// accessible <dialog> tablist/panel switcher, and native dialog command/closedby fallbacks.

const langLinks = document.querySelectorAll('.lang-switch[data-lang-choice]');
for (const link of langLinks) {
  link.addEventListener('click', () => {
    try {
      localStorage.setItem('folog_lang', link.dataset.langChoice);
    } catch {}
  });
}

// 1. Scroll-progress fallback only when CSS animation-timeline: scroll() is unsupported
const progressBar = document.querySelector('.scroll-progress-bar');
if (
  progressBar &&
  !CSS.supports('animation-timeline', 'scroll()') &&
  matchMedia('(prefers-reduced-motion: no-preference)').matches
) {
  let ticking = false;
  const syncProgress = () => {
    ticking = false;
    const max = document.documentElement.scrollHeight - window.innerHeight;
    const ratio = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
    progressBar.style.transform = `scaleX(${ratio})`;
  };
  addEventListener('scroll', () => {
    if (!ticking) {
      ticking = true;
      requestAnimationFrame(syncProgress);
    }
  }, { passive: true });
  addEventListener('resize', syncProgress, { passive: true });
  syncProgress();
}

// 2. Native <dialog> Screen Gallery (ARIA tablist + progressive fallbacks)
const dialog = document.getElementById('gallery-dialog');
if (dialog) {
  const tabs = [...dialog.querySelectorAll('[role="tab"][data-screen-key]')];
  const panels = [...dialog.querySelectorAll('[role="tabpanel"][data-screen-panel]')];

  const selectScreen = (key, moveFocus = false) => {
    const target = tabs.find(t => t.dataset.screenKey === key) || tabs[0];
    if (!target) return;
    const activeKey = target.dataset.screenKey;
    for (const tab of tabs) {
      const selected = tab === target;
      tab.setAttribute('aria-selected', String(selected));
      tab.tabIndex = selected ? 0 : -1;
    }
    for (const panel of panels) {
      panel.hidden = panel.dataset.screenPanel !== activeKey;
    }
    if (moveFocus) target.focus();
  };

  for (const [index, tab] of tabs.entries()) {
    tab.addEventListener('click', () => selectScreen(tab.dataset.screenKey));
    tab.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowRight') {
        event.preventDefault();
        selectScreen(tabs[(index + 1) % tabs.length].dataset.screenKey, true);
      } else if (event.key === 'ArrowLeft') {
        event.preventDefault();
        selectScreen(tabs[(index - 1 + tabs.length) % tabs.length].dataset.screenKey, true);
      } else if (event.key === 'Home') {
        event.preventDefault();
        selectScreen(tabs[0].dataset.screenKey, true);
      } else if (event.key === 'End') {
        event.preventDefault();
        selectScreen(tabs[tabs.length - 1].dataset.screenKey, true);
      }
    });
  }

  for (const trigger of document.querySelectorAll('[data-open-screen]')) {
    trigger.addEventListener('click', () => {
      selectScreen(trigger.dataset.openScreen);
    });
  }

  // Invoker Commands fallback (command="show-modal" / commandfor)
  if (!('commandForElement' in HTMLButtonElement.prototype)) {
    for (const btn of document.querySelectorAll('button[command="show-modal"][commandfor]')) {
      btn.addEventListener('click', () => {
        const target = document.getElementById(btn.getAttribute('commandfor'));
        if (target instanceof HTMLDialogElement && !target.open) target.showModal();
      });
    }
  }

  // Light-dismiss fallback when <dialog closedby="any"> is unsupported (e.g. Safari)
  if (!('closedBy' in HTMLDialogElement.prototype)) {
    const isOutside = (event, el) => {
      const r = el.getBoundingClientRect();
      return event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom;
    };
    let pressedOutside = false;
    dialog.addEventListener('pointerdown', (event) => {
      pressedOutside = event.target === dialog && isOutside(event, dialog);
    });
    dialog.addEventListener('pointerup', (event) => {
      if (pressedOutside && event.target === dialog && isOutside(event, dialog)) dialog.close();
      pressedOutside = false;
    });
  }

  dialog.addEventListener('close', () => {
    dialog.returnValue = '';
  });
}
