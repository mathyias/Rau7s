// 3D showcase: a book-style iPhone Duo that folds open, turns on its side and stands up as you scroll,
// plus the five RAULS frames pulled apart in depth. Plain CSS 3D transforms, no libraries.
(function () {
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = (t) => t * t * (3 - 2 * t);
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const hover = matchMedia('(hover: hover)').matches;

  // ---------- the Duo ----------
  const root = document.getElementById('duo3d');
  if (root) {
    const dev = document.getElementById('dev'), leafL = document.getElementById('leafL'), leafR = document.getElementById('leafR');
    const scene = document.getElementById('scene'), floor = root.querySelector('.floor');
    const caps = [...root.querySelectorAll('.cap3')], dots = [...root.querySelectorAll('.dots i')];
    // key poses: ry/rx/rz = rotation of the whole device, h = hinge angle (180 folded, 0 flat), sh = slide to centre
    // the folded stack, w/hh = footprint used to fit the device to the screen.
    const K = [
      { p: 0.00, ry: -38, rx: 12, rz: 0, h: 180, sh: 150, w: 300, hh: 420 },
      { p: 0.17, ry: 0, rx: 3, rz: 0, h: 180, sh: 150, w: 300, hh: 420 },
      { p: 0.24, ry: 0, rx: 3, rz: 0, h: 180, sh: 150, w: 300, hh: 420 },
      { p: 0.44, ry: 0, rx: 0, rz: 0, h: 0, sh: 0, w: 600, hh: 420 },
      { p: 0.54, ry: 0, rx: 0, rz: 0, h: 0, sh: 0, w: 600, hh: 420 },
      { p: 0.70, ry: 0, rx: 0, rz: 90, h: 0, sh: 0, w: 420, hh: 600 },
      { p: 0.78, ry: 0, rx: 0, rz: 90, h: 0, sh: 0, w: 420, hh: 600 },
      { p: 0.94, ry: -28, rx: 12, rz: 0, h: 98, sh: 0, w: 520, hh: 540 },
      { p: 1.00, ry: -28, rx: 12, rz: 0, h: 98, sh: 0, w: 520, hh: 540 },
    ];
    const pose = (p) => {
      let i = 0;
      while (i < K.length - 2 && p > K[i + 1].p) i++;
      const a = K[i], b = K[i + 1], t = smooth(clamp((p - a.p) / (b.p - a.p)));
      const o = {};
      for (const k of ['ry', 'rx', 'rz', 'h', 'sh', 'w', 'hh']) o[k] = lerp(a[k], b[k], t);
      return o;
    };

    let target = 0, shown = -1, px = 0, py = 0, dragX = 0, dragY = 0, dx = 0, dy = 0, dragging = false, last = null, active = -1;
    const progress = () => {
      if (root.classList.contains('static')) return 0.5;
      const r = root.getBoundingClientRect();
      return clamp(-r.top / Math.max(1, r.height - innerHeight));
    };
    if (reduce) { root.classList.add('static'); caps.forEach((c, i) => c.classList.toggle('on', i === 1)); }

    function frame() {
      requestAnimationFrame(frame);
      const r = root.getBoundingClientRect();
      if (r.bottom < -200 || r.top > innerHeight + 200) return;
      target = progress();
      // ease the scroll a little so the motion stays smooth on coarse wheels
      shown = shown < 0 ? target : lerp(shown, target, 0.16);
      px = lerp(px, dx, 0.1); py = lerp(py, dy, 0.1);
      if (!dragging) { dragX *= 0.92; dragY *= 0.92; }
      const s = pose(shown);
      const ry = s.ry + px * 12 + dragX, rx = s.rx - py * 7 + dragY;
      const fit = Math.min((scene.clientWidth * 0.9) / s.w, (scene.clientHeight * 0.86) / s.hh, 1.35);
      dev.style.transform = `scale(${fit}) rotateZ(${s.rz}deg) rotateX(${rx}deg) rotateY(${ry}deg) translateX(${s.sh}px)`;
      leafR.style.transform = `rotateY(${-s.h}deg)`;
      leafL.style.transform = `translateZ(${-6 * clamp(s.h / 180)}px)`;
      dev.style.setProperty('--sh', clamp(0.5 + ry / 120));
      floor.style.opacity = 0.85 - clamp(Math.abs(s.rz) / 90) * 0.6;
      floor.style.transform = `scaleX(${s.w / 600 + 0.35})`;
      const idx = shown < 0.2 ? 0 : shown < 0.5 ? 1 : shown < 0.76 ? 2 : 3;
      if (idx !== active && !reduce) {
        active = idx;
        caps.forEach((c, i) => c.classList.toggle('on', i === idx));
        // the inner display shows the feed while it opens, Odkrywaj when turned, comments when it stands
        const shot = Math.max(0, idx - 1);
        root.querySelectorAll('.shots.l i, .shots.r i').forEach((el, k) => el.classList.toggle('on', k % 3 === shot));
        dots.forEach((d, i) => d.classList.toggle('on', i === idx));
      }
    }
    requestAnimationFrame(frame);

    scene.addEventListener('pointerdown', (e) => { dragging = true; last = [e.clientX, e.clientY]; scene.setPointerCapture(e.pointerId); });
    scene.addEventListener('pointermove', (e) => {
      if (dragging && last) {
        dragX = clamp(dragX + (e.clientX - last[0]) * 0.35, -70, 70);
        dragY = clamp(dragY - (e.clientY - last[1]) * 0.2, -30, 30);
        last = [e.clientX, e.clientY];
      } else if (hover && e.pointerType === 'mouse') {
        const r = scene.getBoundingClientRect();
        dx = (e.clientX - r.left) / r.width - 0.5; dy = (e.clientY - r.top) / r.height - 0.5;
      }
    });
    const end = () => { dragging = false; last = null; };
    scene.addEventListener('pointerup', end); scene.addEventListener('pointercancel', end);
    scene.addEventListener('pointerleave', () => { dx = 0; dy = 0; });
  }

  // ---------- five frames in depth ----------
  const stack = document.getElementById('lstack'), ls = document.getElementById('lscene');
  if (stack && ls) {
    const t = (key) => (window.RAULS_I18N?.T[document.documentElement.lang] ?? window.RAULS_I18N?.T.en ?? {})[key] ?? key;
    const build = () => {
      const names = ['−1,5 s', '−0,7 s', t('mock.main'), '+0,7 s', '+1,5 s'];
      stack.replaceChildren(...names.map((n, i) => {
        const f = document.createElement('figure');
        f.style.setProperty('--i', i);
        if (i === 2) f.className = 'main';
        const img = new Image(); img.src = `img/coast${i}.jpg`; img.alt = '';
        const c = document.createElement('figcaption'); c.textContent = n;
        f.append(img, c);
        return f;
      }));
    };
    build();
    document.addEventListener('rauls-lang', build);
    let ry = -30, rx = 8, tRy = -30, tRx = 8, sp = 0.2, drag = false, lx = 0, ly = 0;
    ls.addEventListener('pointerdown', (e) => { drag = true; lx = e.clientX; ly = e.clientY; ls.setPointerCapture(e.pointerId); });
    ls.addEventListener('pointermove', (e) => {
      if (drag) {
        tRy = clamp(tRy + (e.clientX - lx) * 0.4, -75, 40); tRx = clamp(tRx - (e.clientY - ly) * 0.25, -20, 35);
        lx = e.clientX; ly = e.clientY;
      } else if (hover && e.pointerType === 'mouse') {
        const r = ls.getBoundingClientRect();
        tRy = -55 + ((e.clientX - r.left) / r.width) * 50; tRx = 22 - ((e.clientY - r.top) / r.height) * 28;
      }
    });
    const stop = () => { drag = false; };
    ls.addEventListener('pointerup', stop); ls.addEventListener('pointercancel', stop);
    function loop() {
      requestAnimationFrame(loop);
      const r = ls.getBoundingClientRect();
      if (r.bottom < 0 || r.top > innerHeight) return;
      // the layers open up as the section scrolls into view
      const want = reduce ? 1 : 0.15 + 0.85 * clamp((innerHeight - r.top) / (innerHeight * 0.75));
      sp = lerp(sp, want, 0.12); ry = lerp(ry, tRy, 0.12); rx = lerp(rx, tRx, 0.12);
      stack.style.setProperty('--ry', ry + 'deg'); stack.style.setProperty('--rx', rx + 'deg'); stack.style.setProperty('--sp', sp);
    }
    requestAnimationFrame(loop);
  }
})();
