// Phone mockups drawn in HTML/CSS (illustrations of the app, not screenshots). Photos are the demo sequences.
(function () {
  const t = (key) => (window.RAULS_I18N?.T[document.documentElement.lang] ?? window.RAULS_I18N?.T.en ?? {})[key] ?? key;
  const ico = {
    heart: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M12 21s-7.5-4.6-9.5-9.3C1.2 8.4 3 5 6.4 5c2 0 3.6 1.1 5.6 3.3C14 6.1 15.6 5 17.6 5 21 5 22.8 8.4 21.5 11.7 19.5 16.4 12 21 12 21z"/></svg>',
    chat: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M21 12a8 8 0 0 1-11.8 7L3 21l2-5.2A8 8 0 1 1 21 12z"/></svg>',
    save: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M6 3h12v18l-6-4-6 4z"/></svg>',
    share: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M12 3v12M7 8l5-5 5 5M5 13v7h14v-7"/></svg>',
    home: '<svg viewBox="0 0 24 24" fill="#fff"><path d="M12 3 3 10.5V21h6v-6h6v6h6V10.5z"/></svg>',
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></svg>',
    plus: '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="3" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    msg: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M3 5h18v12H9l-6 4z"/></svg>',
    user: '<svg viewBox="0 0 24 24" fill="#fff"><circle cx="12" cy="8" r="4.5"/><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7z"/></svg>',
    lock: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg>',
    send: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" width="13" height="13"><path d="M12 19V5M6 11l6-6 6 6"/></svg>',
    close: '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" width="16" height="16"><path d="M6 6l12 12M18 6 6 18"/></svg>',
  };
  const tabs = (on) => `<div class="tabbar">${[ico.home, ico.search, `<span class="plus">${ico.plus}</span>`, ico.msg, ico.user]
    .map((x, i) => (x.startsWith('<svg') ? x.replace('<svg', `<svg class="${i === on ? 'on' : ''}"`) : x)).join('')}</div>`;
  // iPhone Duo: no Dynamic Island. The system keeps the clock and network on the trailing edge, above the tab rail.
  const status = '<div class="sb"><b>9:41</b><span>5G</span><span class="bat"></span></div>';
  const img = (set, i) => `img/${set}${i}.jpg`;
  const labelsOf = () => ['−2', '−1', t('mock.main'), '+1', '+2'];
  const film = (set) => `<div class="film">${[0, 1, 2, 3, 4].map((i) => `<div class="f${i === 2 ? ' on' : ''}"><img src="${img(set, i)}" alt=""><i>${labelsOf()[i]}</i></div>`).join('')}</div>`;
  const side = `<div class="side"><div class="round">${ico.heart}</div><div class="count">128</div><div class="round">${ico.chat}</div><div class="count">12</div><div class="round">${ico.save}</div><div class="round">${ico.share}</div></div>`;

  const screens = {
    feed: (set = 'coast') => `${status}<div class="pills"><span class="pill on">${t('mock.foryou')}</span><span class="pill">${t('mock.friends')}</span></div>
      <div class="card"><div class="layer">${[0, 1, 2, 3, 4].map((i) => `<img src="${img(set, i)}" alt="" style="opacity:${i === 2 ? 1 : 0}">`).join('')}</div>
      <div class="who"><span class="av"></span>@ola</div><div class="cap">${t('mock.caption')}</div>${side}</div>${film(set)}${tabs(0)}`,
    camera: () => `${status}<div class="cam"><div class="layer"><img src="${img('ridge', 2)}" alt=""></div><div class="grid"></div>
      <div class="top"><span class="round">${ico.close}</span><span class="round" style="font-size:9px">1×</span></div>
      <div class="buf"><small>${t('mock.buffer')}</small><div class="slots">${labelsOf().map((l) => `<span>${l}</span>`).join('')}</div></div>
      <div class="shutter"><b></b></div><div class="flash"></div></div>`,
    swipe: () => `${status}<div class="pills"><span class="pill on">${t('mock.foryou')}</span><span class="pill">${t('mock.friends')}</span></div>
      <div class="swipe"><div class="track">${['coast', 'ridge', 'coast'].map((s, k) => `<div class="card"><img src="${img(s, 2)}" alt=""><div class="who"><span class="av ${['', 'b', 'c'][k]}"></span>@${['ola', 'michal', 'kasia'][k]}</div>${side}</div>`).join('')}</div></div>${tabs(0)}`,
    rauls: () => `${status}<div class="pills"><span class="pill on">RAULS</span></div>
      <div class="card"><div class="layer">${[0, 1, 2, 3, 4].map((i) => `<img src="${img('ridge', i)}" alt="" style="opacity:${i === 2 ? 1 : 0}">`).join('')}</div>
      <div class="who"><span class="av b"></span>@michal</div></div>${film('ridge')}${tabs(4)}`,
    comments: () => `${status}<div class="com"><div class="head"><img src="${img('coast', 2)}" alt=""><div><b>@ola</b><div style="opacity:.6;font-size:9px">${t('mock.caption')}</div></div></div>
      <h4>${t('mock.comments')} 2</h4>
      <div class="cm d1"><span class="av b"></span><div><b>@michal</b> <span>2 min</span><p>${t('mock.c1')}</p><span>${t('mock.reply')}</span></div></div>
      <div class="cm reply d2"><span class="av"></span><div><b>@ola</b> <span>1 min</span><p>${t('mock.c2').replace(/(@\w+)/, '<span class="at" style="font-size:10.5px;color:#3db0ff">$1</span>')}</p></div></div>
      <div class="cm d3"><span class="av c"></span><div><b>@kasia</b> <span>now</span><p><span class="at" style="font-size:10.5px;color:#3db0ff">@ola</span> ❤️</p></div></div></div>
      <div class="comp"><div>${t('mock.add')}</div><i>${ico.send}</i></div>${tabs(0)}`,
    privacy: () => `${status}<div class="priv"><div>
      <div class="who2"><span class="av b"></span>${t('mock.friend')}</div>
      <div class="pcard"><img src="${img('coast', 2)}" alt=""><div class="strip">${[0, 1, 2, 3, 4].map((i) => `<span><img src="${img('coast', i)}" alt=""></span>`).join('')}</div></div></div>
      <div><div class="who2"><span class="av c"></span>${t('mock.stranger')}</div>
      <div class="pcard"><img src="${img('coast', 2)}" alt=""><div class="lock">${ico.lock}<span>${t('mock.locked')}</span></div></div></div></div>${tabs(1)}`,
    // Unfolded Duo: feed on one side, the discussion of the same photo on the other.
    split: () => `<div class="pane l">${screens.feed('coast').replace(status, '').replace(tabs(0), '')}</div><div class="pane r">${screens.comments().replace(status, '').replace(tabs(0), '')}</div>${status}${tabs(0)}`,
  };

  // Real pictures of the app (taken by the UI tests on the iPhone Duo simulator, see tools/README of the site):
  // img/shots/<screen>-<pl|en>.png. A screen without a picture keeps its drawn illustration.
  const SHOT_OF = { camera: 'camera', feed: 'feed', swipe: 'feed', comments: 'comments' };
  function useRealShot(node, kind) {
    const name = SHOT_OF[kind];
    if (!name) return;
    const lang = document.documentElement.lang === 'pl' ? 'pl' : 'en';
    const probe = new Image();
    probe.onload = () => {
      node.style.aspectRatio = `${probe.naturalWidth} / ${probe.naturalHeight}`;
      node.classList.add('real');
      node.innerHTML = `<div class="screen"><img class="shot" src="${probe.src}" alt=""></div>`;
    };
    probe.src = `img/shots/${name}-${lang}.png`;
  }

  function mount(node) {
    const kind = node.dataset.screen;
    node.innerHTML = `<div class="screen"><div class="view">${screens[kind](node.dataset.set || undefined)}</div></div>`;
    // The status column and the tab rail belong to the system strip, so they sit outside the app's own view.
    const screen = node.querySelector('.screen');
    node.querySelectorAll('.view .sb, .view .tabbar').forEach((el) => screen.appendChild(el));
    if (!node.classList.contains('open')) screen.insertAdjacentHTML('beforeend', '<i class="punch"></i>');
    node.classList.add('duo');
    useRealShot(node, kind);
    const layers = node.querySelectorAll('.layer img'), thumbs = node.querySelectorAll('.film .f');
    clearInterval(node._timer);
    if (layers.length === 5 && thumbs.length === 5) {
      // Scrubs through the five frames and back, like the viewer in the app.
      const order = [2, 1, 0, 1, 2, 3, 4, 3];
      let step = 0;
      node._timer = setInterval(() => {
        if (document.hidden) return;
        const i = order[step++ % order.length];
        layers.forEach((l, k) => { l.style.opacity = k === i ? 1 : 0; });
        thumbs.forEach((f, k) => f.classList.toggle('on', k === i));
      }, 900);
    }
  }

  function init() {
    document.querySelectorAll('.phone[data-screen]').forEach(mount);
    const io = new IntersectionObserver((entries) => entries.forEach((e) => {
      if (e.isIntersecting) { e.target.classList.add('in'); e.target.querySelectorAll('.phone').forEach((p) => p.classList.add('live')); }
    }), { threshold: 0.25 });
    document.querySelectorAll('.reveal').forEach((n) => io.observe(n));
  }
  document.addEventListener('DOMContentLoaded', () => setTimeout(init, 0));
  document.addEventListener('rauls-lang', () => document.querySelectorAll('.phone[data-screen]').forEach(mount));
})();
