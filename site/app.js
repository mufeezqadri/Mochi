(() => {
  const html = document.documentElement;
  const notchHousing = document.getElementById('notch-housing');
  const toggleBtn = document.getElementById('toggle-notch-btn');
  const notchWings = document.getElementById('notch-wings');
  const themeButtons = document.querySelectorAll('[data-set-theme]');
  const tabButtons = document.querySelectorAll('[data-page]');
  const tabPanels = document.querySelectorAll('[data-page-panel]');
  const playBtn = document.getElementById('sim-play-btn');
  const eqBars = document.querySelectorAll('.wing-bars');
  const timerReadout = document.getElementById('sim-timer-readout');
  const presetBtns = document.querySelectorAll('[data-timer]');
  const desktopCanvas = document.getElementById('desktop-canvas');
  const mochiBall = document.getElementById('mochi-ball');
  const ballFace = document.getElementById('ball-face');
  const miniPill = document.getElementById('mini-pill');
  const minimizePillBtn = document.getElementById('minimize-pill-btn');
  const ballCaption = document.getElementById('ball-caption');

  const gsap = window.gsap;
  const ScrollTrigger = window.ScrollTrigger;
  const SplitText = window.SplitText;
  const Flip = window.Flip;

  if (gsap) {
    const plugins = [ScrollTrigger, SplitText, Flip].filter(Boolean);
    if (plugins.length) gsap.registerPlugin(...plugins);
  }

  const prefersReduced = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // --- Interactive Notch Expand / Collapse with GSAP Flip ---
  const syncToggleLabel = () => {
    const open = notchHousing.classList.contains('is-open');
    toggleBtn.innerHTML = open
      ? 'Collapse notch (<kbd>⌥⌘N</kbd>)'
      : 'Open notch (<kbd>⌥⌘N</kbd>)';
  };

  const setNotchOpen = (open) => {
    if (Flip && !prefersReduced()) {
      const state = Flip.getState(notchHousing);
      notchHousing.classList.toggle('is-open', open);
      syncToggleLabel();
      Flip.from(state, {
        duration: 0.45,
        ease: 'back.out(1.25)',
        scale: true,
        clearProps: 'transform',
      });
    } else {
      notchHousing.classList.toggle('is-open', open);
      syncToggleLabel();
    }
  };

  toggleBtn?.addEventListener('click', () => {
    setNotchOpen(!notchHousing.classList.contains('is-open'));
  });

  notchWings?.addEventListener('click', () => setNotchOpen(true));

  // --- Interactive AI Ball <-> Pill Morph with GSAP Flip ---
  const setPillExpanded = (expanded) => {
    const toggle = () => {
      if (expanded) {
        mochiBall.hidden = true;
        miniPill.hidden = false;
        ballCaption.textContent = 'Click − to curl back into the blinking ball';
      } else {
        miniPill.hidden = true;
        mochiBall.hidden = false;
        ballCaption.textContent = 'Click the ball to expand the AI pill, or move your cursor nearby';
      }
    };

    if (gsap && !prefersReduced()) {
      toggle();
      const target = expanded ? miniPill : mochiBall;
      gsap.fromTo(
        target,
        { autoAlpha: 0, scale: expanded ? 0.88 : 1.12, y: expanded ? -8 : 8 },
        { autoAlpha: 1, scale: 1, y: 0, duration: 0.34, ease: 'back.out(1.5)', clearProps: 'transform,opacity,visibility' }
      );
    } else {
      toggle();
    }
  };

  mochiBall?.addEventListener('click', () => setPillExpanded(true));
  minimizePillBtn?.addEventListener('click', () => setPillExpanded(false));

  // --- Theme Switcher ---
  themeButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      html.setAttribute('data-theme', btn.getAttribute('data-set-theme'));
      themeButtons.forEach((b) => b.classList.remove('is-active'));
      btn.classList.add('is-active');
    });
  });

  // --- Page Switcher inside Notch ---
  tabButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      const page = btn.getAttribute('data-page');
      tabButtons.forEach((b) => {
        const active = b === btn;
        b.classList.toggle('is-active', active);
        b.setAttribute('aria-selected', String(active));
      });
      tabPanels.forEach((panel) => {
        const isTarget = panel.getAttribute('data-page-panel') === page;
        panel.classList.toggle('is-active', isTarget);
        if (isTarget && gsap && !prefersReduced()) {
          gsap.fromTo(
            panel,
            { autoAlpha: 0, x: 12 },
            { autoAlpha: 1, x: 0, duration: 0.28, ease: 'power2.out', clearProps: 'transform,opacity,visibility' }
          );
        }
      });
    });
  });

  // --- Music Play / Pause & Timer Presets ---
  let playing = true;
  playBtn?.addEventListener('click', () => {
    playing = !playing;
    playBtn.textContent = playing ? '⏸' : '▶';
    eqBars.forEach((el) => el.classList.toggle('is-paused', !playing));
  });

  const formatSeconds = (secs) => {
    const m = Math.floor(secs / 60);
    const s = secs % 60;
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  };

  presetBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const seconds = Number(btn.getAttribute('data-timer') || 1500);
      presetBtns.forEach((b) => b.classList.remove('is-selected'));
      btn.classList.add('is-selected');
      if (timerReadout) timerReadout.textContent = formatSeconds(seconds);
    });
  });

  // --- Motion Choreography (gsap.matchMedia + Lenis + ScrollTrigger) ---
  if (!gsap) return;

  const captions = [
    'Home workspace with Now Playing and Glance',
    'Drag, swap, and resize live in Edit Mode',
    'Tap to type or hold ⌥Space to talk',
    'Curls into an interactive ball when minimized',
  ];

  const steps = gsap.utils.toArray('.story-step');
  const frames = gsap.utils.toArray('.story-frame');
  const captionBar = document.getElementById('story-caption-bar');
  let activeStep = 0;

  const setStoryStep = (index) => {
    if (index === activeStep) return;
    const prev = frames[activeStep];
    const next = frames[index];
    activeStep = index;
    steps.forEach((el, i) => el.classList.toggle('is-active', i === index));
    if (captionBar) captionBar.textContent = captions[index] || '';

    if (!prefersReduced()) {
      if (prev) gsap.to(prev, { autoAlpha: 0, scale: 0.98, duration: 0.28, ease: 'power2.in' });
      if (next) gsap.fromTo(next, { autoAlpha: 0, scale: 1.03 }, { autoAlpha: 1, scale: 1, duration: 0.4, ease: 'power3.out' });
    } else {
      frames.forEach((f, i) => f.classList.toggle('is-visible', i === index));
    }
  };

  // Master Hero Timeline + ?t=N seek harness (per motion-skills / gsap-web)
  const buildHeroTimeline = () => {
    const titleEl = document.querySelector('.hero-title');
    let split = null;
    if (SplitText && titleEl) {
      split = SplitText.create(titleEl, { type: 'lines', linesClass: 'line' });
    }

    const tl = gsap.timeline({ defaults: { ease: 'power3.out' } });
    if (split) {
      tl.from(split.lines, { yPercent: 110, stagger: 0.1, duration: 0.85, ease: 'power4.out' }, 0);
    } else {
      tl.from('.hero-title', { autoAlpha: 0, y: 18, duration: 0.65 }, 0);
    }
    tl.from('.hero-sub', { autoAlpha: 0, y: 14, duration: 0.55 }, 0.25)
      .from('.hero-actions a', { autoAlpha: 0, y: 12, stagger: 0.08, duration: 0.45 }, 0.4)
      .from('.hero-footnote', { autoAlpha: 0, duration: 0.4 }, 0.52)
      .from('#stage-frame', { autoAlpha: 0, y: 24, scale: 0.97, duration: 0.8, ease: 'back.out(1.2)', clearProps: 'transform,opacity,visibility' }, 0.35);
    return tl;
  };

  const mm = gsap.matchMedia();

  mm.add('(prefers-reduced-motion: no-preference)', () => {
    // Sync Lenis smooth scroll with GSAP ticker (one loop, no lag jitter)
    let lenis = null;
    if (typeof window.Lenis !== 'undefined' && ScrollTrigger) {
      lenis = new window.Lenis({ duration: 1.1, smoothWheel: true });
      lenis.on('scroll', ScrollTrigger.update);
      const tick = (t) => lenis.raf(t * 1000);
      gsap.ticker.add(tick);
      gsap.ticker.lagSmoothing(0);
    }

    const runIntro = () => {
      const heroTl = buildHeroTimeline();
      const tParam = new URLSearchParams(window.location.search).get('t');
      if (tParam !== null) {
        heroTl.pause();
        heroTl.seek(parseFloat(tParam));
      }
      window.__ready = true;
    };

    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(runIntro);
    } else {
      runIntro();
    }

    // Cursor-tracking Mochi ball via gsap.quickTo
    if (desktopCanvas && mochiBall && ballFace) {
      const faceX = gsap.quickTo(ballFace, 'x', { duration: 0.32, ease: 'power3.out' });
      const faceY = gsap.quickTo(ballFace, 'y', { duration: 0.32, ease: 'power3.out' });
      const ballY = gsap.quickTo(mochiBall, 'y', { duration: 0.35, ease: 'power2.out' });

      desktopCanvas.addEventListener('pointermove', (e) => {
        if (mochiBall.hidden) return;
        const rect = mochiBall.getBoundingClientRect();
        const cx = rect.left + rect.width / 2;
        const cy = rect.top + rect.height / 2;
        faceX(Math.max(-5, Math.min(5, (e.clientX - cx) / 34)));
        faceY(Math.max(-3.5, Math.min(3.5, (e.clientY - cy) / 34)));
      });
      desktopCanvas.addEventListener('pointerleave', () => {
        faceX(0);
        faceY(0);
        ballY(0);
      });
      mochiBall.addEventListener('pointerenter', () => ballY(-5));
      mochiBall.addEventListener('pointerleave', () => ballY(0));
    }

    if (ScrollTrigger) {
      // Top scroll progress rule
      gsap.to('#scroll-progress', {
        scaleX: 1,
        ease: 'none',
        scrollTrigger: {
          trigger: document.body,
          start: 'top top',
          end: 'bottom bottom',
          scrub: true,
        },
      });

      // Scrollytelling step triggers alongside sticky monitor
      steps.forEach((step, idx) => {
        ScrollTrigger.create({
          trigger: step,
          start: 'top 58%',
          end: 'bottom 42%',
          onEnter: () => setStoryStep(idx),
          onEnterBack: () => setStoryStep(idx),
        });
      });

      // Cinema frame subtle scrubbed expansion
      gsap.from('#cinema-frame', {
        scale: 0.94,
        autoAlpha: 0.65,
        ease: 'none',
        scrollTrigger: {
          trigger: '#cinema-frame',
          start: 'top 90%',
          end: 'top 35%',
          scrub: 1,
        },
      });

      // Performant ScrollTrigger.batch for spec rows & table rows
      gsap.set('.spec-row', { autoAlpha: 0, y: 14 });
      ScrollTrigger.batch('.spec-row', {
        start: 'top 90%',
        once: true,
        onEnter: (batch) => gsap.to(batch, { autoAlpha: 1, y: 0, stagger: 0.04, duration: 0.45, ease: 'power2.out', clearProps: 'transform,opacity,visibility' }),
      });

      window.addEventListener('load', () => ScrollTrigger.refresh());
    }

    return () => {
      if (lenis) lenis.destroy();
    };
  });

  // Reduced motion: click or scroll steps still switch frames cleanly
  mm.add('(prefers-reduced-motion: reduce)', () => {
    window.__ready = true;
    steps.forEach((step, idx) => {
      if (ScrollTrigger) {
        ScrollTrigger.create({
          trigger: step,
          start: 'top 58%',
          end: 'bottom 42%',
          onEnter: () => setStoryStep(idx),
          onEnterBack: () => setStoryStep(idx),
        });
      }
    });
  });
})();
