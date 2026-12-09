// Shellet: the crab walks in and types on its own screen; scrolling dives into that
// screen, where the Mac is, and the screen changes channel through what the app does.
(() => {
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = t => t * t * (3 - 2 * t);
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');

  const stage = $('#stage');
  const dive = $('.dive');
  const crab = $('#crab');
  const claw = $('#claw');
  const typed = $('#typed');
  const heroCopy = $('#hero-copy');
  const hint = $('#scroll-hint');
  const screen = $('#screen');
  const inner = $('#screen-inner');
  const desk = $('#desk');
  const pointer = $('#pointer');
  const header = $('.top');

  // Scroll budget, in viewport heights: a beat on the hero, the dive, four channels, a linger.
  const HOLD = 0.25, DIVE = 1.0, CH = 1.0, CHAPTERS = 4, END = 0.35;
  // The crab's glass, traced from the art (fractions of the crab's box): its middle, the
  // box around it, and the part of it that's fully clear of the bezel.
  const SCREEN = { x: 0.4679, y: 0.2317, boxW: 0.462, boxH: 0.32, clearW: 0.40, clearH: 0.27 };

  let vw = 0, vh = 0, m = null;

  function measure() {
    vw = stage.clientWidth; vh = stage.clientHeight;
    dive.style.setProperty('--dive-h', `${(HOLD + DIVE + CH * CHAPTERS + END + 1) * 100}vh`);
    const w = crab.offsetWidth, h = crab.offsetHeight, left = crab.offsetLeft, top = crab.offsetTop;
    const sx = left + w * SCREEN.x, sy = top + h * SCREEN.y;
    // The Mac's desktop, shrunk to fill the crab's screen (cropping, never leaving a gap).
    const c0 = Math.max(w * SCREEN.boxW / vw, h * SCREEN.boxH / vh);
    // The zoom at which that desktop reaches full size, and the zoom at which the
    // glass alone covers the stage (then the mask can go).
    const zFull = 1 / c0;
    const zCover = Math.max(vw / (w * SCREEN.clearW), vh / (h * SCREEN.clearH)) * 1.08;
    m = { w, h, left, top, sx, sy, c0, zFull, zCover, S: zCover * 1.35 };
    sizeGlare();
    sizePad();
    pointerTo(ptr.x, ptr.y);
  }

  // ---------- Intro: walk in, land, type ----------

  const tap = () => { claw.classList.remove('claw-tap', 'claw-wave'); void claw.offsetWidth; claw.classList.add('claw-tap'); };
  const wave = () => { claw.classList.remove('claw-tap', 'claw-wave'); void claw.offsetWidth; claw.classList.add('claw-wave'); };

  async function intro() {
    const word = 'shellet';
    if (reduce.matches) { crab.classList.add('on'); typed.textContent = word; return; }
    const wait = ms => new Promise(r => setTimeout(r, ms));
    crab.classList.add('crab-walk');
    await wait(640);
    crab.classList.remove('crab-walk');
    crab.classList.add('land');
    // The landing squashes from its feet; the dive needs the origin back on its screen.
    setTimeout(() => crab.classList.remove('land'), 440);
    await wait(260);
    crab.classList.add('on');
    await wait(280);
    for (const ch of word) { typed.textContent += ch; tap(); await wait(85); }
    await wait(420);
    wave();
  }
  crab.addEventListener('click', wave);
  crab.addEventListener('pointerenter', e => { if (e.pointerType === 'mouse') wave(); });

  // ---------- The dive ----------

  let chapter = -1, lastD = -1;

  function frame() {
    const top = dive.offsetTop;
    const s = (window.scrollY - top) / vh;           // viewport heights into the section
    const inSection = window.scrollY < top + dive.offsetHeight - vh * 0.5;

    // Hero copy leaves as the dive begins.
    const leave = clamp((s - 0.02) / 0.4);
    heroCopy.style.opacity = 1 - leave;
    heroCopy.style.translate = `0 ${-50 * leave}px`;
    heroCopy.style.visibility = leave >= 1 ? 'hidden' : '';
    hint.style.opacity = 1 - clamp(s / 0.15);

    const d = clamp((s - HOLD) / DIVE);
    if (d !== lastD) { renderDive(d); lastD = d; }

    const ch = d < 1 ? 0 : clamp(Math.floor((s - HOLD - DIVE) / CH), 0, CHAPTERS - 1);
    if (ch !== chapter) setChapter(ch, chapter >= 0 && d >= 1);

    // Inside the Mac the page's header steps aside for the Mac's own menu bar.
    header.classList.toggle('away', inSection && d > 0.6);
    header.classList.toggle('solid', !inSection || (s > 0.05 && d <= 0.6));
  }

  const glare = $('#glare');
  const overlays = $$('#phone, #captions, #chapters');

  function renderDive(d) {
    if (!m) return;
    if (reduce.matches) {
      // No zoom: the screen fades in over the crab.
      const o = clamp(d / 0.3);
      screen.style.visibility = o > 0 ? 'visible' : 'hidden';
      screen.style.opacity = o;
      screen.classList.remove('masked');
      crab.style.opacity = 1 - o;
      return;
    }
    if (d <= 0) {
      screen.style.visibility = 'hidden'; screen.style.opacity = 0;
      crab.style.transform = ''; crab.style.opacity = ''; crab.style.visibility = '';
      crab.style.willChange = '';
      return;
    }
    // A steady push in: equal scroll, equal zoom ratio.
    const zoom = Math.pow(m.S, Math.pow(d, 1.35));
    // Until the desktop reaches full size it rides on the crab's screen, and the screen
    // drifts to the middle of the stage; after that the desktop holds still and the
    // crab's bezel flies past.
    const lock = clamp(Math.log(zoom) / Math.log(m.zFull));
    const k = smooth(lock);
    const cx = lerp(m.sx, vw / 2, k), cy = lerp(m.sy, vh / 2, k);

    crab.style.willChange = 'transform';
    crab.style.transform = `translate3d(${cx - m.sx}px, ${cy - m.sy}px, 0) scale(${zoom})`;
    crab.style.opacity = 1 - clamp((d - 0.86) / 0.14);
    crab.style.visibility = d >= 1 ? 'hidden' : '';

    screen.style.visibility = 'visible';
    screen.style.opacity = clamp(d / 0.06);

    const cs = Math.min(1, m.c0 * zoom);
    inner.style.transform = cs >= 1 ? '' : `translate3d(${cx - vw / 2}px, ${cy - vh / 2}px, 0) scale(${cs})`;
    // The phone and the words arrive once we're inside.
    const ui = clamp((lock - 0.8) / 0.2);
    overlays.forEach(el => { el.style.opacity = ui; });

    // The crab's own glass shape, moving and growing with the crab, so the Mac only
    // ever shows inside its bezel; and its highlight on top, as if behind glass.
    const bw = m.w * zoom, bh = m.h * zoom;
    const bx = cx - (m.sx - m.left) * zoom, by = cy - (m.sy - m.top) * zoom;
    if (zoom < m.zCover && d < 1) {
      screen.classList.add('masked');
      screen.style.maskSize = screen.style.webkitMaskSize = `${bw}px ${bh}px`;
      screen.style.maskPosition = screen.style.webkitMaskPosition = `${bx}px ${by}px`;
    } else {
      screen.classList.remove('masked');
    }
    const g = 1 - clamp((lock - 0.55) / 0.4);
    glare.style.opacity = (g * 0.55).toFixed(3);
    glare.style.visibility = g > 0 ? '' : 'hidden';
    if (g > 0) glare.style.transform = `translate3d(${bx}px, ${by}px, 0) scale(${bw / m.w}, ${bh / m.h})`;
  }

  function sizeGlare() {
    if (!m) return;
    glare.style.width = `${m.w}px`;
    glare.style.height = `${m.h}px`;
  }

  const caps = $$('.cap');
  const dots = $$('#chapters li');
  let chapterStart = performance.now();

  function setChapter(i, blip) {
    chapter = i;
    chapterStart = performance.now();
    screen.dataset.ch = i;
    caps.forEach(c => c.classList.toggle('on', +c.dataset.i === i));
    dots.forEach((li, n) => li.classList.toggle('on', n === i));
    if (blip && !reduce.matches) { inner.classList.remove('blip'); void inner.offsetWidth; inner.classList.add('blip'); }
    enterChapter(i);
  }

  // ---------- The Mac's pointer and the phone's trackpad ----------

  const pad = $('#pad');
  const canvas = $('#pad-dots');
  const ctx = canvas.getContext('2d');
  const finger = $('#finger');
  const ptr = { x: 0, y: 0 };
  let padW = 0, padH = 0, dpr = 1, touched = false, trail = [];

  function pointerTo(x, y) {
    ptr.x = clamp(x, 0, Math.max(0, vw - 8));
    ptr.y = clamp(y, 30, Math.max(30, vh - 10));
    pointer.style.transform = `translate3d(${ptr.x}px, ${ptr.y}px, 0)`;
  }

  function sizePad() {
    const r = pad.getBoundingClientRect();
    padW = r.width || pad.offsetWidth; padH = r.height || pad.offsetHeight;
    dpr = Math.min(2, window.devicePixelRatio || 1);
    canvas.width = Math.max(1, padW * dpr); canvas.height = Math.max(1, padH * dpr);
    drawDots(performance.now());
  }

  // The app's reactive grid: dots light up green where the finger has been, then fade.
  function drawDots(now) {
    if (!padW) return false;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, padW, padH);
    trail = trail.filter(p => now - p.t < 700);
    const gap = 16, R = 34;
    let lit = false;
    for (let y = gap / 2; y < padH; y += gap) {
      for (let x = gap / 2; x < padW; x += gap) {
        let v = 0;
        for (const p of trail) {
          const dx = x - p.x, dy = y - p.y, age = (now - p.t) / 700;
          v = Math.max(v, Math.exp(-(dx * dx + dy * dy) / (2 * R * R)) * (1 - age));
        }
        if (v > 0.02) lit = true;
        ctx.fillStyle = v > 0.02 ? `rgba(124,227,107,${0.25 + v * 0.75})` : 'rgba(255,255,255,0.13)';
        const r = 1.1 + v * 1.4;
        ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
      }
    }
    return lit;
  }

  let drag = null;
  pad.addEventListener('pointerdown', e => {
    pad.setPointerCapture(e.pointerId);
    if (!touched) { touched = true; pad.classList.add('touched'); finger.style.opacity = 0; }
    const r = pad.getBoundingClientRect();
    drag = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), t0: performance.now(), moved: 0, r };
    trail.push({ x: e.clientX - r.left, y: e.clientY - r.top, t: performance.now() });
    wake();
  });
  pad.addEventListener('pointermove', e => {
    if (!drag || e.pointerId !== drag.id) return;
    const now = performance.now();
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y, dt = Math.max(1, now - drag.t);
    // Pointer acceleration: slow moves are precise, quick flicks cross the screen.
    const speed = Math.hypot(dx, dy) / dt;
    const gain = (vw / Math.max(1, padW)) * (0.32 + Math.min(speed, 2.2) * 0.38);
    pointerTo(ptr.x + dx * gain, ptr.y + dy * gain);
    drag.moved += Math.hypot(dx, dy);
    drag.x = e.clientX; drag.y = e.clientY; drag.t = now;
    trail.push({ x: e.clientX - drag.r.left, y: e.clientY - drag.r.top, t: now });
    if (trail.length > 24) trail.shift();
    wake();
  });
  const end = e => {
    if (!drag || e.pointerId !== drag.id) return;
    if (drag.moved < 6 && performance.now() - drag.t0 < 260) clickAtPointer();
    drag = null;
  };
  pad.addEventListener('pointerup', end);
  pad.addEventListener('pointercancel', end);

  function clickAtPointer() {
    pointer.classList.remove('click'); void pointer.offsetWidth; pointer.classList.add('click');
    const r = desk.getBoundingClientRect();
    const hit = document.elementsFromPoint(r.left + ptr.x + 3, r.top + ptr.y + 3).find(el => el.classList.contains('ic'));
    $$('.ic').forEach(ic => ic.classList.toggle('sel', ic === hit));
  }

  // ---------- Chapter demos ----------

  const noteWin = $('#note-win'), noteText = $('#note-text'), finder = $('#finder');
  const hud = $('#hud'), hudFill = $('#hud-fill'), dim = $('#dim');
  const vol = $('#vol'), bri = $('#bri');
  const fn = $('#fn'), flip = $('#flip'), kb = $('#kb'), term = $('#term');

  // A small phone keyboard, so typed letters can light up.
  const rows = ['qwertyuiop', 'asdfghjkl\'', 'zxcvbnm,.?'];
  rows.forEach(r => [...r].forEach(ch => { const k = document.createElement('span'); k.className = 'k'; k.dataset.ch = ch; k.textContent = ch; kb.append(k); }));
  [['123', 'half'], [' ', 'wide'], ['return', 'half']].forEach(([t, c]) => { const k = document.createElement('span'); k.className = `k ${c}`; k.dataset.ch = t === ' ' ? ' ' : ''; k.textContent = t === ' ' ? 'space' : t; kb.append(k); });

  const NOTE = 'hello from the couch. this was typed on a phone.';
  const SCRIPT = [
    ['uptime', '17:41  up 3 days,  4:12, 2 users, load averages: 1.21 1.34 1.40'],
    ['ls', 'Applications  Desktop  Documents  Downloads  render.sh'],
    ['say "hello from the couch"', ''],
  ];
  const esc = s => s.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));

  function enterChapter(i) {
    finder.style.opacity = i === 1 ? 0 : 1;
    noteWin.style.opacity = i === 1 ? 1 : 0;
    noteWin.style.transform = i === 1 ? 'none' : '';
    hud.classList.toggle('show', i === 2);
    dim.style.opacity = i === 3 ? 0.45 : 0;
    if (i !== 1) { flip.classList.remove('over'); fn.classList.remove('lit'); }
    if (reduce.matches) {
      // Still, finished states instead of loops.
      noteText.textContent = NOTE;
      vol.style.width = '70%'; bri.style.width = '80%'; hudFill.style.width = '70%';
      term.innerHTML = SCRIPT.map(([c, o]) => `<span class="p">studio:~$</span> ${esc(c)}\n${o ? esc(o) + '\n' : ''}`).join('') + '<span class="p">studio:~$</span> <span class="cur"></span>';
    }
  }

  let downKey = null;
  function press(ch) {
    if (downKey) downKey.classList.remove('down');
    downKey = $$('.k', kb).find(k => k.dataset.ch === ch) || null;
    if (downKey) downKey.classList.add('down');
  }

  function runChapter(i, t) {
    if (reduce.matches) return;
    if (i === 0 && !touched) {
      // A ghost finger shows what to do until someone tries it.
      const a = t / 1000;
      const gx = padW * (0.5 + 0.3 * Math.sin(a * 0.9)), gy = padH * (0.5 + 0.28 * Math.sin(a * 1.4 + 0.6));
      finger.style.opacity = 0.9;
      finger.style.transform = `translate(${gx - 17}px, ${gy - 17}px)`;
      trail.push({ x: gx, y: gy, t: performance.now() });
      if (trail.length > 24) trail.shift();
      const r = desk.getBoundingClientRect();
      const tx = finder.offsetLeft + finder.offsetWidth * (0.42 + 0.28 * Math.sin(a * 0.9));
      const ty = finder.offsetTop + finder.offsetHeight * (0.45 + 0.25 * Math.sin(a * 1.4 + 0.6));
      pointerTo(lerp(ptr.x, tx, 0.08), lerp(ptr.y, ty, 0.08));
      void r;
    }
    if (i === 1) {
      const cycle = NOTE.length * 90 + 1200 + 2200;
      const tt = t % cycle;
      const n = Math.min(NOTE.length, Math.floor(tt / 90));
      if (noteText.textContent.length !== n) { noteText.textContent = NOTE.slice(0, n); press(NOTE[n - 1]); }
      if (tt > NOTE.length * 90 + 150 && downKey) { downKey.classList.remove('down'); downKey = null; }
      const flipOn = tt > NOTE.length * 90 + 900 && tt < NOTE.length * 90 + 2600;
      flip.classList.toggle('over', flipOn);
      fn.classList.toggle('lit', flipOn);
    }
    if (i === 2) {
      const a = t / 1000;
      const v = 0.5 + 0.32 * Math.sin(a * 1.2), b = 0.68 + 0.3 * Math.sin(a * 0.8 + 2);
      vol.style.width = `${v * 100}%`; hudFill.style.width = `${v * 100}%`;
      bri.style.width = `${b * 100}%`;
      dim.style.opacity = ((1 - b) * 0.75).toFixed(3);
    }
    if (i === 3) {
      let html = '', clock = t % 9000, out = 0;
      for (const [cmd, res] of SCRIPT) {
        const typing = clock - out;
        if (typing <= 0) break;
        const n = Math.min(cmd.length, Math.floor(typing / 55));
        html += `<span class="p">studio:~$</span> ${esc(cmd.slice(0, n))}`;
        if (n < cmd.length) { html += '<span class="cur"></span>'; out = Infinity; break; }
        out += cmd.length * 55 + 320;
        if (clock < out) { html += '<span class="cur"></span>'; out = Infinity; break; }
        html += '\n' + (res ? esc(res) + '\n' : '');
        out += 500;
      }
      if (out !== Infinity) html += '<span class="p">studio:~$</span> <span class="cur"></span>';
      if (term.innerHTML !== html) term.innerHTML = html;
    }
  }

  // ---------- One loop, only while the stage is on screen ----------

  let visible = true, raf = 0, dotsLit = false;
  function loop(now) {
    raf = 0;
    frame();
    if (chapter >= 0 && lastD > 0.02) runChapter(chapter, now - chapterStart);
    if (chapter === 0) dotsLit = drawDots(now);
    if (visible) raf = requestAnimationFrame(loop);
  }
  function wake() { if (!raf) raf = requestAnimationFrame(loop); }
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; if (visible) wake(); }).observe(dive);
  // Scroll draws right away; the loop keeps the demos moving between scrolls.
  addEventListener('scroll', () => { frame(); wake(); }, { passive: true });
  addEventListener('resize', () => { measure(); lastD = -1; frame(); });

  // ---------- Below the stage ----------

  const reveal = new IntersectionObserver(entries => {
    for (const e of entries) {
      if (!e.isIntersecting) continue;
      e.target.classList.add('in');
      reveal.unobserve(e.target);
      if (e.target.id === 'settings') {
        $$('.toggle[data-auto]', e.target).forEach((t, n) => setTimeout(() => { t.checked = true; }, reduce.matches ? 0 : 450 + n * 380));
      }
    }
  }, { threshold: 0.25 });
  $$('.reveal').forEach(el => reveal.observe(el));

  const clock = $('#clock');
  const tick = () => { clock.textContent = new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); };
  tick(); setInterval(tick, 30000);

  // ---------- Start ----------

  measure();
  pointerTo(vw * 0.32, vh * 0.42);
  setChapter(0, false);
  frame();
  wake();
  intro();
  reduce.addEventListener('change', () => { lastD = -1; enterChapter(chapter); frame(); });
})();
