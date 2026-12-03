// Phoenix System – Landingpage. Kein Framework, keine Fremdskripte.
(() => {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Navigation bekommt einen Grund, sobald gescrollt wird
  const nav = $('#nav');
  const onScroll = () => nav.classList.toggle('scrolled', scrollY > 24);
  addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  // Inhalte gleiten beim ersten Erscheinen herein, Geschwister leicht versetzt
  const reveals = $$('.reveal');
  if (calm || !('IntersectionObserver' in window)) {
    reveals.forEach(el => el.classList.add('in'));
  } else {
    const io = new IntersectionObserver(entries => {
      entries.filter(e => e.isIntersecting).forEach((e, i) => {
        e.target.style.setProperty('--d', `${i * 70}ms`);
        e.target.classList.add('in');
        io.unobserve(e.target);
        // Verzögerung danach entfernen, sonst hängt der Hover nach
        setTimeout(() => e.target.style.removeProperty('--d'), 900 + i * 70);
      });
    }, { threshold: 0.12, rootMargin: '0px 0px -6% 0px' });
    reveals.forEach(el => io.observe(el));
  }

  // Lichtfleck der Karten folgt dem Zeiger
  $$('.card').forEach(card => card.addEventListener('pointermove', e => {
    const r = card.getBoundingClientRect();
    card.style.setProperty('--mx', `${e.clientX - r.left}px`);
    card.style.setProperty('--my', `${e.clientY - r.top}px`);
  }));

  // ---- Nachbau der Startseite ----
  const ICON = {
    store: '<svg viewBox="0 0 24 24"><path d="M4 8h16l-1.2 11H5.2z"/><path d="M8.5 8a3.5 3.5 0 0 1 7 0"/></svg>',
    lib: '<svg viewBox="0 0 24 24"><rect x="4" y="4" width="6.5" height="6.5" rx="1.2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.2"/></svg>',
  };
  const TILES = [
    { t: 'Store', k: 'Phoenix', i: 'Spiele aus dem Heimnetz laden', act: 'Öffnen', icon: 'store', a: '#f55704', b: '#a81c04', g1: '#a8240a', g2: '#f55704' },
    { t: 'Rayman Origins', k: 'Spiel', i: 'Spielbar · flüssig mit Ton', s: 'R', a: '#3d7a3a', b: '#173318', g1: '#1f5a2c', g2: '#c98a12' },
    { t: 'osu!octave', k: 'Homebrew', i: 'Spielbar · 60 fps', s: 'o!', a: '#c2417f', b: '#4a1436', g1: '#7a1c52', g2: '#e0559a' },
    { t: 'Pingo', k: 'Homebrew', i: 'Spielbar', s: 'P', a: '#2f7fa8', b: '#10303f', g1: '#124a66', g2: '#39a7c9' },
    { t: 'Final Fantasy X-2 HD', k: 'Spiel', i: 'Startet · läuft bis ins Intro-Video', s: 'X-2', a: '#5b54b8', b: '#1d1a45', g1: '#2c2780', g2: '#b0569a' },
    { t: 'Need for Speed Most Wanted', k: 'Spiel', i: 'In Arbeit · 10–15 fps im Rennen', s: 'MW', a: '#8a8f99', b: '#22252b', g1: '#3a3f4a', g2: '#d98a1a' },
    { t: 'Bibliothek', k: 'Phoenix', i: 'Alle Spiele und Anwendungen', act: 'Öffnen', icon: 'lib', a: '#2e2622', b: '#191412', g1: '#a8240a', g2: '#fd860c' },
  ];
  const screen = $('#screen'), row = $('#scrRow'), hero = $('.scr-hero');
  let cur = 1, touched = false, auto = null;

  TILES.forEach((d, n) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'tile';
    b.tabIndex = -1;
    b.setAttribute('aria-label', d.t);
    b.style.setProperty('--a', d.a);
    b.style.setProperty('--b', d.b);
    b.innerHTML = d.icon ? ICON[d.icon] : `<span>${d.s}</span>`;
    b.addEventListener('click', () => { touched = true; select(n); });
    row.append(b);
  });

  function select(n, instant) {
    cur = (n + TILES.length) % TILES.length;
    const d = TILES[cur];
    [...row.children].forEach((el, i) => el.classList.toggle('on', i === cur));
    screen.style.setProperty('--g1', d.g1);
    screen.style.setProperty('--g2', d.g2);
    const fill = () => {
      $('#scrKicker').textContent = d.k;
      $('#scrTitle').textContent = d.t;
      $('#scrInfo').textContent = d.i;
      $('#scrPlay').textContent = d.act || 'Spielen';
    };
    if (instant || calm) return fill();
    hero.classList.add('swap');
    fill();
    void hero.offsetWidth;          // Ausgangslage festschreiben, dann hereingleiten
    hero.classList.remove('swap');
  }
  select(cur, true);

  screen.addEventListener('keydown', e => {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    touched = true;
    select(cur + step);
  });

  // Solange niemand eingreift, wandert der Fokus von selbst – nur wenn das Gerät sichtbar ist
  if (!calm && 'IntersectionObserver' in window) {
    new IntersectionObserver(([e]) => {
      clearInterval(auto);
      if (e.isIntersecting) auto = setInterval(() => { if (!touched && !document.hidden) select(cur + 1); }, 3200);
    }, { threshold: 0.4 }).observe(screen);
  }

  const clock = $('#scrClock');
  const tick = () => { clock.textContent = new Date().toLocaleTimeString('de-DE', { hour: '2-digit', minute: '2-digit' }); };
  tick();
  setInterval(tick, 20000);

  // Leistungsanzeige des Entwicklermodus: Werte schwanken leicht
  if (!calm) {
    const hud = { hudFps: [58, 60], hudCpu: [24, 41], hudGpu: [66, 83] };
    setInterval(() => {
      if (document.hidden) return;
      for (const [id, [lo, hi]] of Object.entries(hud)) $('#' + id).textContent = Math.round(lo + Math.random() * (hi - lo));
    }, 900);
  }

  // Befehle kopieren
  const copy = $('#copy');
  copy.addEventListener('click', async () => {
    const text = $('#code').innerText.split('\n').filter(l => l.trim() && !l.startsWith('#')).join('\n');
    try {
      await navigator.clipboard.writeText(text);
      copy.textContent = 'Kopiert';
    } catch {
      copy.textContent = 'Nicht möglich';
    }
    setTimeout(() => { copy.textContent = 'Kopieren'; }, 1800);
  });

  $('#year').textContent = new Date().getFullYear();

  // ---- Glut: Funken steigen im Auftakt auf ----
  const cv = $('#embers');
  if (calm || !cv.getContext) return;
  const ctx = cv.getContext('2d');
  const COLORS = ['255,200,87', '253,134,12', '245,87,4', '222,38,1'];
  let w = 0, h = 0, sparks = [], running = false, last = 0;

  const spawn = (anywhere) => ({
    x: Math.random() * w,
    y: anywhere ? Math.random() * h : h + 10,
    r: 0.6 + Math.random() * 1.9,
    vy: 14 + Math.random() * 40,
    sway: 8 + Math.random() * 22,
    phase: Math.random() * 6.28,
    life: 0.35 + Math.random() * 0.65,
    c: COLORS[(Math.random() * COLORS.length) | 0],
  });

  function resize() {
    const dpr = Math.min(devicePixelRatio || 1, 2);
    w = cv.clientWidth; h = cv.clientHeight;
    cv.width = w * dpr; cv.height = h * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const count = Math.round(Math.min(110, w * h / 13000));
    sparks = Array.from({ length: count }, () => spawn(true));
  }

  function frame(now) {
    if (!running) return;
    const dt = Math.min((now - last) / 1000, 0.05);
    last = now;
    ctx.clearRect(0, 0, w, h);
    ctx.globalCompositeOperation = 'lighter';
    for (let i = 0; i < sparks.length; i++) {
      const s = sparks[i];
      s.y -= s.vy * dt;
      s.phase += dt * 0.9;
      const x = s.x + Math.sin(s.phase) * s.sway;
      // unten hell, nach oben verglühend
      const alpha = Math.max(0, Math.min(1, s.y / h * 1.25 - 0.12)) * s.life;
      if (s.y < -10 || alpha <= 0.004) { sparks[i] = spawn(false); continue; }
      ctx.fillStyle = `rgba(${s.c},${alpha * 0.16})`;
      ctx.beginPath(); ctx.arc(x, s.y, s.r * 4, 0, 6.2832); ctx.fill();
      ctx.fillStyle = `rgba(${s.c},${alpha})`;
      ctx.beginPath(); ctx.arc(x, s.y, s.r, 0, 6.2832); ctx.fill();
    }
    requestAnimationFrame(frame);
  }

  const setRunning = on => {
    if (on === running) return;
    running = on;
    if (on) { last = performance.now(); requestAnimationFrame(frame); }
  };
  let visible = true;
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; setRunning(visible && !document.hidden); }).observe(cv);
  document.addEventListener('visibilitychange', () => setRunning(visible && !document.hidden));
  addEventListener('resize', resize);
  resize();
  setRunning(true);
})();
