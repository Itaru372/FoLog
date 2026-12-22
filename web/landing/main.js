// FoLog Web — Kinetic Scroll Choreography + Modal Gallery + Live Support Form

const STORAGE_KEY = 'folog_lang_choice';
const SUPPORT_ENDPOINT = 'https://ddqlwppzooxegasphucm.supabase.co/functions/v1/submit-support';

// Remember explicit language choice without forcing redirects
document.querySelectorAll('a[data-lang-choice]').forEach((link) => {
  link.addEventListener('click', () => {
    try {
      localStorage.setItem(STORAGE_KEY, link.dataset.langChoice);
    } catch {
      // Ignore storage errors in private browsing
    }
  });
});

// Fallback top scroll progress bar for browsers without scroll-driven CSS animations
const progressBar = document.querySelector('.scroll-progress-bar');
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
const supportsScrollTimeline =
  typeof CSS !== 'undefined' &&
  typeof CSS.supports === 'function' &&
  CSS.supports('animation-timeline', 'scroll()');

function updateProgressFallback() {
  if (!progressBar || supportsScrollTimeline || reducedMotion.matches) return;
  const max = document.documentElement.scrollHeight - window.innerHeight;
  const ratio = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
  progressBar.style.transform = `scaleX(${ratio})`;
}

// Kinetic 5-act scroll engine (landing page only)
const tour = document.getElementById('tour');
const film = document.getElementById('cinema-section');
const review = document.getElementById('review-section');
const together = document.getElementById('friends-section');

if (tour && film && review && together) {
  const stage = tour.querySelector('.stage');
  const beats = [...tour.querySelectorAll('.beat')];
  const scrollCue = tour.querySelector('.scroll-cue');
  const clockReadout = film.querySelector('.clock-readout');
  const cinemaPayoff = film.querySelector('.cinema-payoff');
  const recVideo = tour.querySelector('.live-rec-video');
  const clipVideo = tour.querySelector('.live-clip-video');
  const portrait = window.matchMedia('(max-width: 760px) and (orientation: portrait)');

  const clamp01 = (v) => Math.max(0, Math.min(1, v));
  const smoothstep = (v, start, end) => {
    const x = clamp01((v - start) / (end - start));
    return x * x * (3 - 2 * x);
  };
  const formatClock = (seconds) => {
    const m = Math.floor(seconds / 60);
    const s = seconds % 60;
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  };

  function syncAmbientVideo(video, active) {
    if (!video) return;
    if (reducedMotion.matches || !active) {
      if (!video.paused) video.pause();
      return;
    }
    if (video.paused) {
      video.play().catch(() => {});
    }
  }

  function renderTour(progress) {
    const t = progress; // 0..2
    const fold = smoothstep(t, 0.0, 0.82);
    const cross = smoothstep(t, 1.02, 1.92);
    const blueIn = smoothstep(t, 1.12, 1.74);
    const index = t < 0.5 ? 0 : t < 1.5 ? 1 : 2;

    const s1 = smoothstep(t, 0.44, 0.72) * (1 - smoothstep(t, 1.32, 1.62));
    const s2 = smoothstep(t, 1.32, 1.62);
    const s0 = clamp01(1 - s1 - s2);

    const isPortrait = portrait.matches;
    const travelPct = isPortrait ? 0 : -106 * cross;
    const yawDeg = -10 * (1 - fold) + (isPortrait ? 0 : 22 * Math.sin(cross * Math.PI));
    const rollDeg = 5 * (1 - fold) - 4 * cross;
    const sizeVal = 1 + fold * 0.07 + Math.sin(cross * Math.PI) * (isPortrait ? 0.04 : 0.18);

    tour.style.setProperty('--p', (t / 2).toFixed(4));
    tour.style.setProperty('--fold', fold.toFixed(4));
    tour.style.setProperty('--sides', (1 - fold).toFixed(4));
    tour.style.setProperty('--travel', `${travelPct.toFixed(2)}%`);
    tour.style.setProperty('--yaw', `${yawDeg.toFixed(2)}deg`);
    tour.style.setProperty('--roll', `${rollDeg.toFixed(2)}deg`);
    tour.style.setProperty('--size', sizeVal.toFixed(4));
    tour.style.setProperty('--blue-in', blueIn.toFixed(4));
    tour.style.setProperty('--s0', s0.toFixed(4));
    tour.style.setProperty('--s1', s1.toFixed(4));
    tour.style.setProperty('--s2', s2.toFixed(4));

    syncAmbientVideo(recVideo, s1 > 0.15);
    syncAmbientVideo(clipVideo, s2 > 0.15);

    if (scrollCue) scrollCue.inert = index !== 0;

    beats.forEach((beat, i) => {
      const active = index === i;
      beat.inert = !active;
      if (!active) return;
      const dist = t - i;
      const fadeStart = i === 1 && dist > 0 ? 0.1 : 0.2;
      const opacity = 1 - smoothstep(Math.abs(dist), fadeStart, 0.48);
      beat.style.opacity = opacity.toFixed(4);
      beat.style.translate = `0 ${(-dist * 11).toFixed(2)}svh`;
    });
  }

  function renderFilm(t) {
    const elapsed = smoothstep(t, 0.04, 0.56);
    const expand = smoothstep(t, 0.0, 0.28);
    const payoff = smoothstep(t, 0.54, 0.8);

    film.style.setProperty('--elapsed', elapsed.toFixed(4));
    film.style.setProperty('--curve', `${((1 - expand) * 3.5).toFixed(3)}vw`);
    film.style.setProperty('--zoom', (0.9 + 0.1 * expand).toFixed(4));
    film.style.setProperty('--payoff', payoff.toFixed(4));

    if (clockReadout) {
      clockReadout.textContent = formatClock(Math.round(elapsed * 1500));
    }
    if (cinemaPayoff) {
      cinemaPayoff.inert = payoff < 0.25;
    }
  }

  function renderReview(t) {
    const spread = smoothstep(t, 0.06, 0.62);
    review.style.setProperty('--spread', spread.toFixed(4));
  }

  function renderTogether(rectTop, viewportHeight) {
    const lift = smoothstep(viewportHeight - rectTop, 0, viewportHeight * 0.9);
    together.style.setProperty('--lift', lift.toFixed(4));
  }

  function setReducedStaticState() {
    beats.forEach((beat) => {
      beat.inert = false;
      beat.style.opacity = '';
      beat.style.translate = '';
    });
    if (cinemaPayoff) cinemaPayoff.inert = false;
    if (clockReadout) clockReadout.textContent = '25:00';
    syncAmbientVideo(recVideo, false);
    syncAmbientVideo(clipVideo, false);
  }

  let rafQueued = false;
  function updateAll() {
    rafQueued = false;
    updateProgressFallback();

    if (reducedMotion.matches) {
      setReducedStaticState();
      return;
    }

    const vh = stage ? stage.offsetHeight : window.innerHeight;
    if (vh <= 0) return;

    const tourRect = tour.getBoundingClientRect();
    const tourSpan = Math.max(1, tour.offsetHeight - vh);
    renderTour(2 * clamp01(-tourRect.top / tourSpan));

    const filmRect = film.getBoundingClientRect();
    const filmSpan = Math.max(1, film.offsetHeight - vh);
    renderFilm(clamp01(-filmRect.top / filmSpan));

    const reviewRect = review.getBoundingClientRect();
    const reviewSpan = Math.max(1, review.offsetHeight - vh);
    renderReview(clamp01(-reviewRect.top / reviewSpan));

    const togetherRect = together.getBoundingClientRect();
    renderTogether(togetherRect.top, vh);
  }

  function schedule() {
    if (!rafQueued) {
      rafQueued = true;
      window.requestAnimationFrame(updateAll);
    }
  }

  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('resize', schedule, { passive: true });
  reducedMotion.addEventListener('change', schedule);
  portrait.addEventListener('change', schedule);
  updateAll();
} else if (progressBar && !supportsScrollTimeline && !reducedMotion.matches) {
  let ticking = false;
  window.addEventListener(
    'scroll',
    () => {
      if (!ticking) {
        ticking = true;
        window.requestAnimationFrame(() => {
          updateProgressFallback();
          ticking = false;
        });
      }
    },
    { passive: true }
  );
  updateProgressFallback();
}

// Native modal dialog: interactive app screen gallery
const galleryDialog = document.getElementById('screen-gallery');

if (galleryDialog) {
  const tabs = [...galleryDialog.querySelectorAll('[role="tab"]')];
  const panels = [...galleryDialog.querySelectorAll('[role="tabpanel"]')];
  const closeBtn = galleryDialog.querySelector('[data-dialog-close]');

  function activateTab(key, focusTab = false) {
    const targetTab = tabs.find((t) => t.dataset.screen === key) || tabs[0];
    if (!targetTab) return;
    const activeKey = targetTab.dataset.screen;

    tabs.forEach((tab) => {
      const selected = tab.dataset.screen === activeKey;
      tab.setAttribute('aria-selected', selected ? 'true' : 'false');
      tab.tabIndex = selected ? 0 : -1;
    });

    panels.forEach((panel) => {
      panel.hidden = panel.dataset.screenPanel !== activeKey;
    });

    if (focusTab) targetTab.focus();
  }

  tabs.forEach((tab, index) => {
    tab.addEventListener('click', () => activateTab(tab.dataset.screen));
    tab.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowRight') {
        event.preventDefault();
        activateTab(tabs[(index + 1) % tabs.length].dataset.screen, true);
      } else if (event.key === 'ArrowLeft') {
        event.preventDefault();
        activateTab(tabs[(index - 1 + tabs.length) % tabs.length].dataset.screen, true);
      } else if (event.key === 'Home') {
        event.preventDefault();
        activateTab(tabs[0].dataset.screen, true);
      } else if (event.key === 'End') {
        event.preventDefault();
        activateTab(tabs[tabs.length - 1].dataset.screen, true);
      }
    });
  });

  document.querySelectorAll('[data-open-gallery]').forEach((trigger) => {
    trigger.addEventListener('click', () => {
      activateTab(trigger.dataset.openGallery || 'clip');
      galleryDialog.showModal();
    });
  });

  if (closeBtn) {
    closeBtn.addEventListener('click', () => galleryDialog.close());
  }

  galleryDialog.addEventListener('click', (event) => {
    if (event.target === galleryDialog) {
      galleryDialog.close();
    }
  });
}

// Live Support Form (posts to Supabase submit-support Edge Function)
const supportForm = document.getElementById('support-form');

if (supportForm) {
  const statusEl = document.getElementById('support-status');
  const submitBtn = supportForm.querySelector('button[type="submit"]');
  const isJa = document.documentElement.lang === 'ja';

  const copy = isJa
    ? {
        sending: '送信しています…',
        send: 'お問い合わせを送信',
        invalidEmail: '返信先のメールアドレスを正しく入力してください。',
        invalidMessage: 'お問い合わせ内容は10文字以上で入力してください。',
        rateLimited: '短時間に送信が集中しています。少し時間をおいてから再度お試しください。',
        genericError: '送信できませんでした。通信環境をご確認のうえ、もう一度お試しください。',
        successTitle: 'お問い合わせを受け付けました。内容を確認のうえ、ご入力のメールアドレスへご連絡します。',
        refLabel: '受付番号：',
      }
    : {
        sending: 'Sending…',
        send: 'Send message',
        invalidEmail: 'Please enter a valid email address so we can reply.',
        invalidMessage: 'Please write at least 10 characters describing your question or issue.',
        rateLimited: 'Too many requests in a short time. Please wait a few minutes and try again.',
        genericError: 'Could not send your message. Please check your connection and try again.',
        successTitle: 'Message received. We will review it and reply to your email address.',
        refLabel: 'Reference: ',
      };

  function showStatus(kind, text, refCode = '') {
    if (!statusEl) return;
    statusEl.hidden = false;
    statusEl.className = `form-status ${kind === 'success' ? 'is-success' : 'is-error'}`;
    statusEl.textContent = '';
    const msg = document.createElement('div');
    msg.textContent = text;
    statusEl.appendChild(msg);
    if (refCode) {
      const ref = document.createElement('span');
      ref.className = 'form-ref';
      ref.textContent = `${copy.refLabel}${refCode}`;
      statusEl.appendChild(ref);
    }
  }

  supportForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const formData = new FormData(supportForm);
    const category = String(formData.get('category') || '').trim();
    const email = String(formData.get('email') || '').trim();
    const message = String(formData.get('message') || '').trim();
    const deviceInfo = String(formData.get('deviceInfo') || '').trim();
    const website = String(formData.get('website') || '').trim();

    if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) {
      showStatus('error', copy.invalidEmail);
      supportForm.querySelector('[name="email"]')?.focus();
      return;
    }
    if (message.length < 10) {
      showStatus('error', copy.invalidMessage);
      supportForm.querySelector('[name="message"]')?.focus();
      return;
    }

    if (submitBtn) {
      submitBtn.disabled = true;
      submitBtn.textContent = copy.sending;
    }

    try {
      const response = await fetch(SUPPORT_ENDPOINT, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          category,
          email,
          message,
          deviceInfo,
          website,
          locale: isJa ? 'ja' : 'en',
        }),
      });
      const result = await response.json().catch(() => ({}));
      if (response.ok && result.ok) {
        showStatus('success', copy.successTitle, result.referenceCode || '');
        supportForm.reset();
      } else if (response.status === 429 || result.error === 'rate_limited') {
        showStatus('error', copy.rateLimited);
      } else if (result.error === 'invalid_email') {
        showStatus('error', copy.invalidEmail);
      } else if (result.error === 'invalid_message') {
        showStatus('error', copy.invalidMessage);
      } else {
        showStatus('error', copy.genericError);
      }
    } catch {
      showStatus('error', copy.genericError);
    } finally {
      if (submitBtn) {
        submitBtn.disabled = false;
        submitBtn.textContent = copy.send;
      }
    }
  });
}
