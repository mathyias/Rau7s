import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js';
import { initializeAuth, browserSessionPersistence, signInWithEmailAndPassword, signInWithCustomToken, sendPasswordResetEmail, signOut, onAuthStateChanged }
  from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-auth.js';

const app = document.getElementById('app');
// Whatever people wrote goes in as text only, never as HTML.
const el = (tag, props = {}, ...kids) => {
  const node = Object.assign(document.createElement(tag), props);
  for (const kid of kids.flat()) if (kid != null && kid !== false) node.append(kid);
  return node;
};
const text = (value, className = 'muted') => el('p', { className, textContent: value, style: 'margin:4px 0' });
const button = (label, kind, action) => {
  const b = el('button', { type: 'button', className: 'act ' + kind, textContent: label });
  b.onclick = async () => { b.disabled = true; try { await action(b); } catch (e) { toast(e.message); } finally { b.disabled = false; } };
  return b;
};
const icons = {
  overview: 'M4 13h6V4H4zM14 20h6V11h-6zM4 20h6v-3H4zM14 7h6V4h-6z',
  reports: 'M5 21V4M5 4h12l-2.5 4L17 12H5',
  support: 'M4 5h16v11H9l-5 4z',
  users: 'M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7M2.5 20c.4-3.6 3-5.5 6.5-5.5s6.100 1.900 6.500 5.500M16 4.500a3.500 3.500 0 0 1 0 6.500M18.500 15c1.800.9 2.800 2.600 3 5',
  badges: 'M4 4h16v16H4zM8 12.200l2.800 2.800L16 9.500',
  ads: 'M4 10v4h3l9 4V6l-9 4zM19 9.5v5M8 14.500l1 5h2.500',
  music: 'M9 18V5l11-2v13M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0M20 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0',
};
const icon = (name) => {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('aria-hidden', 'true');
  const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
  path.setAttribute('d', icons[name]);
  svg.append(path);
  return svg;
};
const when = (iso) => {
  if (!iso) return '';
  const minutes = Math.round((Date.now() - new Date(iso)) / 60000);
  if (minutes < 1) return 'przed chwilą';
  if (minutes < 60) return `${minutes} min temu`;
  if (minutes < 1440) return `${Math.floor(minutes / 60)} godz. temu`;
  return new Date(iso).toLocaleDateString('pl-PL', { day: 'numeric', month: 'long', year: 'numeric' });
};
const reasons = { spam: 'Spam', inappropriate: 'Nieodpowiednie treści', harassment: 'Nękanie', rights: 'Cudza muzyka lub treść', other: 'Inny powód' };
const names = { overview: 'Przegląd', reports: 'Zgłoszenia', support: 'Wsparcie', users: 'Osoby', badges: 'Weryfikacja', ads: 'Reklamy', music: 'Muzyka' };

let auth, me = null, tab = 'overview', numbers = null, query = '', turn = 0;
const handled = { reports: false, support: false, badges: false };

function toast(message) {
  document.querySelector('.toast')?.remove();
  const note = el('div', { className: 'toast', role: 'status', textContent: message });
  document.body.append(note);
  setTimeout(() => note.remove(), 4000);
}

function ask(title, detail, label) {
  return new Promise((done) => {
    const box = el('dialog');
    const no = el('button', { type: 'button', className: 'act', textContent: 'Anuluj', onclick: () => box.close() });
    const yes = el('button', { type: 'button', className: 'act bad', textContent: label, onclick: () => box.close('yes') });
    box.append(el('h2', { textContent: title }), el('p', { textContent: detail }), el('div', { className: 'row' }, no, yes));
    box.onclose = () => { box.remove(); done(box.returnValue === 'yes'); };
    document.body.append(box);
    box.showModal();
    no.focus();
  });
}

async function api(path, body) {
  const token = await auth.currentUser.getIdToken();
  const res = await fetch('/api' + path, {
    method: body ? 'POST' : 'GET',
    headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || 'Błąd ' + res.status);
  return data;
}

// Passkeys: the browser works with bytes, the server with base64url.
const bytes = (value) => Uint8Array.from(atob(value.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const plain = (buffer) => btoa(String.fromCharCode(...new Uint8Array(buffer))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

async function passkey(action, more = {}) {
  const token = await auth.currentUser?.getIdToken();
  const res = await fetch('/passkey', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    body: JSON.stringify({ data: { action, ...more } }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.result) throw new Error('Nie udało się sprawdzić klucza. Spróbuj ponownie.');
  // What the server leaves out comes as null, which the browser refuses.
  return JSON.parse(JSON.stringify(data.result), (_, value) => value ?? undefined);
}

async function useKey() {
  const { id, options } = await passkey('loginOptions');
  const key = await navigator.credentials.get({ publicKey: { ...options, challenge: bytes(options.challenge), allowCredentials: [] } });
  const { token } = await passkey('login', { id, response: { id: key.id, rawId: key.id, type: key.type, clientExtensionResults: {}, response: {
    clientDataJSON: plain(key.response.clientDataJSON), authenticatorData: plain(key.response.authenticatorData),
    signature: plain(key.response.signature), userHandle: key.response.userHandle ? plain(key.response.userHandle) : undefined } } });
  await signInWithCustomToken(auth, token);
}

async function makeKey() {
  const { id, options } = await passkey('registerOptions');
  const key = await navigator.credentials.create({ publicKey: { ...options, challenge: bytes(options.challenge),
    user: { ...options.user, id: bytes(options.user.id) }, excludeCredentials: options.excludeCredentials.map((k) => ({ ...k, id: bytes(k.id) })) } });
  const { token } = await passkey('register', { id, name: 'Panel', response: { id: key.id, rawId: key.id, type: key.type, clientExtensionResults: {}, response: {
    clientDataJSON: plain(key.response.clientDataJSON), attestationObject: plain(key.response.attestationObject) } } });
  await signInWithCustomToken(auth, token);
}

// The second step, after the password: the passkey, or making the first one.
function gate(first) {
  const err = el('p', { className: 'err', role: 'alert' });
  const act = el('button', { type: 'button', className: 'act main', textContent: first ? 'Dodaj klucz dostępu' : 'Użyj klucza dostępu' });
  act.onclick = async () => {
    act.disabled = true;
    err.textContent = '';
    try { await (first ? makeKey : useKey)(); await enter(); }
    catch (e) { err.textContent = e.name === 'NotAllowedError' ? 'Przerwano. Spróbuj ponownie.' : e.message; }
    act.disabled = false;
  };
  app.replaceChildren(el('div', { className: 'login' }, el('img', { src: '/wordmark.png', alt: 'Trendy' }),
    el('h1', { textContent: first ? 'Zabezpiecz panel' : 'Potwierdź, że to Ty' }),
    text(first ? 'Panel otwiera się tylko kluczem dostępu: Face ID albo Touch ID. Samo hasło nie wystarczy.' : 'Potwierdź logowanie kluczem dostępu: Face ID albo Touch ID.'),
    el('div', { style: 'margin-top:16px' }, act), err, el('button', { type: 'button', className: 'link', textContent: 'Wyloguj', onclick: () => signOut(auth) })));
}

async function enter() {
  // A new token knows about the passkey.
  await auth.currentUser.getIdToken(true);
  try { me = await api('/me'); } catch { await signOut(auth); return login('To konto nie ma dostępu do panelu.'); }
  if (me.gate !== 'open') return gate(me.gate === 'setup');
  return shell();
}

function login(error = '') {
  const email = el('input', { type: 'email', placeholder: 'E-mail', ariaLabel: 'E-mail', autocomplete: 'username', required: true });
  const password = el('input', { type: 'password', placeholder: 'Hasło', ariaLabel: 'Hasło', autocomplete: 'current-password', required: true });
  const err = el('p', { className: 'err', role: 'alert', textContent: error });
  const go = el('button', { type: 'submit', className: 'act main', textContent: 'Zaloguj' });
  const form = el('form', {}, email, password, go);
  form.onsubmit = async (event) => {
    event.preventDefault();
    err.textContent = '';
    go.disabled = true;
    try { await signInWithEmailAndPassword(auth, email.value.trim(), password.value); }
    catch { err.textContent = 'Nie udało się zalogować. Sprawdź e-mail i hasło.'; }
    go.disabled = false;
  };
  app.replaceChildren(el('div', { className: 'login' }, el('img', { src: '/wordmark.png', alt: 'Trendy' }), el('h1', { textContent: 'Panel' }), form,
    el('button', { type: 'button', className: 'link', style: 'margin-right:22px', textContent: 'Nie pamiętam hasła', onclick: async () => {
      const to = email.value.trim();
      if (!to) { err.textContent = 'Najpierw wpisz e-mail.'; email.focus(); return; }
      // The same answer whether there is such an account or not.
      try {
        const answer = await fetch('/account', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ data: { action: 'reset', email: to } }) });
        // Until the mailbox is connected the plain message of Firebase goes out.
        if (!answer.ok || !(await answer.json()).result.sent) await sendPasswordResetEmail(auth, to);
      } catch (e) { if (e.code !== 'auth/user-not-found') { err.textContent = 'Nie udało się wysłać. Sprawdź adres.'; return; } }
      toast('Jeśli jest takie konto, wysłaliśmy link do nowego hasła.');
    } }),
    el('button', { type: 'button', className: 'link', textContent: 'Zaloguj kluczem dostępu', onclick: async () => {
      err.textContent = '';
      try { await useKey(); } catch (e) { err.textContent = e.name === 'NotAllowedError' ? 'Przerwano. Spróbuj ponownie.' : e.message; }
    } }), err));
}

function go(next) { tab = next; shell(); window.scrollTo(0, 0); }

async function shell() {
  const mine = ++turn;
  const nav = el('nav', { ariaLabel: 'Panel' });
  const drawNav = () => nav.replaceChildren(...Object.keys(names).map((id) => {
    const open = { reports: numbers?.reportsOpen, support: numbers?.supportOpen, badges: numbers?.badgesOpen }[id];
    const b = el('button', { type: 'button', className: id === tab ? 'on' : '', onclick: () => go(id) }, icon(id),
      el('span', { textContent: names[id] }), open > 0 && el('span', { className: 'n', textContent: open }));
    if (id === tab) b.setAttribute('aria-current', 'page');
    return b;
  }));
  drawNav();
  const body = el('div', {}, text('Wczytuję…'));
  app.replaceChildren(el('div', { className: 'shell' },
    el('header', { className: 'side' }, el('img', { src: '/wordmark.png', alt: 'Trendy' }), nav,
      el('div', { className: 'who' }, el('div', { className: 'mail', textContent: me.email }),
        el('div', { textContent: me.role === 'admin' ? 'Administrator' : 'Wsparcie' }),
        el('button', { type: 'button', className: 'link', textContent: 'Wyloguj', onclick: () => signOut(auth) }))),
    el('main', {}, el('div', { className: 'head' }, el('h1', { textContent: names[tab] }), button('Odśwież', '', shell)), body)));
  const counted = api('/stats').then((s) => { numbers = s; if (mine === turn) drawNav(); });
  try {
    const page = await ({ overview: () => counted.then(overview), reports, support, users, badges, ads, music })[tab]();
    if (mine === turn) body.replaceChildren(page);
  } catch (e) {
    if (mine === turn) body.replaceChildren(el('p', { className: 'err', textContent: e.message }), button('Spróbuj ponownie', '', shell));
  }
  await counted.catch(() => {});
}

function overview() {
  const cell = (value, label, target) => el(target ? 'button' : 'div', { className: target && value > 0 ? 'hot' : '', onclick: target ? () => go(target) : null },
    el('b', { textContent: value.toLocaleString('pl-PL') }), label);
  const log = el('div');
  if (me.role === 'admin') api('/log').then(({ items }) => { if (items.length) log.replaceChildren(el('h2', { textContent: 'Ostatnie zmiany w panelu', style: 'margin:34px 0 10px;font-size:22px' }),
    ...items.map((i) => text(`${when(i.at)} · ${i.who} · ${i.what}`))); }).catch(() => {});
  return el('div', {}, el('div', { className: 'nums' }, cell(numbers.reportsOpen, 'Zgłoszenia do sprawdzenia', 'reports'), cell(numbers.supportOpen, 'Wiadomości bez odpowiedzi', 'support'), cell(numbers.badgesOpen ?? 0, 'Prośby o weryfikację', 'badges'),
    cell(numbers.users, 'Osoby'), cell(numbers.posts, 'Posty'), cell(numbers.postsWeek, 'Posty z ostatnich 7 dni')), log);
}

// Two lists: what waits and what is done.
function list(id, items, draw, nothing) {
  const waiting = (i) => i.status === 'open' || i.status === 'held';
  const waits = items.filter(waiting), done = items.filter((i) => !waiting(i));
  const shown = handled[id] ? done : waits;
  const choice = (label, value) => el('button', { type: 'button', className: handled[id] === value ? 'on' : '', textContent: label,
    ariaPressed: String(handled[id] === value), onclick: () => { handled[id] = value; page.replaceWith(list(id, items, draw, nothing)); } });
  const page = el('div', {}, el('div', { className: 'seg' }, choice(`Do sprawdzenia (${waits.length})`, false), choice(`Załatwione (${done.length})`, true)),
    shown.length ? shown.map(draw) : el('div', { className: 'empty', textContent: handled[id] ? 'Jeszcze nic tu nie ma.' : nothing }));
  return page;
}

const person = (p) => p.handle
  ? el('button', { type: 'button', className: 'person', textContent: '@' + p.handle, onclick: () => { query = p.handle; go('users'); } })
  : el('span', { textContent: 'usunięte konto' });

async function reports() {
  const { items } = await api('/reports');
  return list('reports', items, (r) => {
    const held = r.status === 'held', open = r.status === 'open' || held;
    const act = async (action, done) => { await api('/reports/' + r.id, { action }); toast(done); await shell(); };
    const media = r.sound || !open ? null : el('div', { className: 'media' },
      r.image ? el('img', { src: r.image, alt: 'Zgłoszony post' }) : el('div', { className: 'none', textContent: r.postExists ? 'Brak podglądu' : 'Post już nie istnieje' }),
      r.film && button('Obejrzyj', '', async (b) => {
        const { film } = await api(`/reports/${r.id}/film`);
        const video = el('video', { src: film, controls: true, playsInline: true, autoplay: true });
        b.previousSibling.replaceWith(video);
        b.remove();
      }));
    return el('article', { className: 'item' + (media ? '' : ' flat') }, media, el('div', {},
      el('div', { className: 'row' }, el('h3', { textContent: reasons[r.reason] ?? r.reason }),
        !open && el('span', { className: 'state ' + (r.status === 'removed' ? 'bad' : 'good'), textContent: r.status === 'removed' ? (r.sound ? 'Dźwięk usunięty' : 'Post usunięty') : 'Zostawione' }),
        held && el('span', { className: 'state warn', textContent: `Ukryte, odpowiedz do ${new Date(r.due).toLocaleDateString('pl-PL', { day: 'numeric', month: 'long' })}` }),
        r.hidden && !held && el('span', { className: 'state warn', textContent: 'Ukryty po zgłoszeniach' })),
      el('p', { className: 'muted', style: 'margin:4px 0' }, r.sound ? 'Dźwięk dodał(a) ' : 'Post dodał(a) ', person(r.author), ' · zgłasza ', person(r.reporter), ' · ' + when(r.created)),
      r.postExists ? el('p', { className: 'msg', textContent: r.caption || 'Bez opisu' }) : text(r.sound ? 'Dźwięk już nie istnieje.' : 'Post już nie istnieje.'),
      r.audio && el('audio', { controls: true, src: r.audio }),
      r.sound && r.postExists && text(`Posty z tym dźwiękiem: ${r.uses}`),
      open ? el('div', { className: 'row acts' }, button(!r.postExists ? 'Zamknij zgłoszenie' : held ? 'Przywróć' : 'Zostaw', '', () => act('dismiss', held ? 'Znów widoczne' : 'Zgłoszenie zamknięte')),
        r.postExists && !held && button('Ukryj na czas sprawy', '', async () => {
          if (await ask('Ukryć na czas sprawy?', 'Zobaczy to tylko autor. Autor i osoba zgłaszająca dowiedzą się, że odpowiemy najpóźniej za 30 dni od zgłoszenia.', 'Ukryj')) await act('hold', 'Ukryte');
        }),
        r.postExists && me.role === 'admin' && button(r.sound ? 'Usuń dźwięk' : 'Usuń post', 'bad', async () => {
          const sure = await ask(r.sound ? 'Usunąć dźwięk?' : 'Usunąć post?', r.sound ? 'Posty zostaną, ale bez tego dźwięku. Tego nie można cofnąć.' : 'Zniknie razem ze zdjęciami, filmem i komentarzami. Tego nie można cofnąć.', 'Usuń');
          if (sure) await act('remove', r.sound ? 'Dźwięk usunięty' : 'Post usunięty');
        })) : r.handledBy && text('Sprawdził(a): ' + r.handledBy)));
  }, 'Nie ma nic do sprawdzenia.');
}

async function support() {
  const { items, mail } = await api('/support');
  return list('support', items, (t) => {
    const note = el('textarea', { placeholder: 'Notatka tylko dla zespołu', ariaLabel: 'Notatka', value: t.note });
    const reply = mail && t.email && el('textarea', { placeholder: 'Odpowiedź, wyślemy ją mailem', ariaLabel: 'Odpowiedź' });
    const save = (status, done) => async () => { await api('/support/' + t.id, { status, note: note.value }); t.note = note.value; toast(done); if (status !== t.status) await shell(); };
    return el('article', { className: 'item flat' }, el('div', {}, el('h3', { textContent: t.subject }),
      el('p', { className: 'muted', style: 'margin:4px 0' }, t.user ? person(t.user) : 'Formularz na stronie', ` · ${t.email || 'brak e-maila'} · ${when(t.created)}`),
      el('p', { className: 'msg', textContent: t.message }),
      ...t.replies.map((r) => el('p', { className: 'msg', textContent: `${r.by}, ${when(r.at)}: ${r.text}` })), reply, note,
      el('div', { className: 'row acts' },
        reply && button('Wyślij odpowiedź', 'main', async () => { await api(`/support/${t.id}/reply`, { reply: reply.value }); toast('Odpowiedź wysłana'); await shell(); }),
        !reply && t.email && el('a', { className: 'act main', style: 'display:inline-flex;align-items:center', href: 'mailto:' + encodeURIComponent(t.email) + '?subject=' + encodeURIComponent('Re: ' + t.subject), textContent: 'Odpowiedz' }),
        t.status === 'done' ? button('Otwórz ponownie', '', save('open', 'Otwarte ponownie')) : button('Załatwione', '', save('done', 'Oznaczone jako załatwione')),
        button('Zapisz notatkę', '', save(t.status, 'Notatka zapisana'))),
      t.handledBy && text('Ostatnio: ' + t.handledBy)));
  }, 'Nikt nie czeka na odpowiedź.');
}

function users() {
  const field = el('input', { type: 'search', placeholder: 'Nazwa użytkownika, np. ola', ariaLabel: 'Nazwa użytkownika', autocapitalize: 'none', autocomplete: 'off', value: query });
  const result = el('div');
  let asked = 0;
  const find = async () => {
    const mine = ++asked;
    query = field.value.trim();
    if (!query) return result.replaceChildren(el('div', { className: 'empty', textContent: 'Wpisz początek nazwy użytkownika.' }));
    result.replaceChildren(text('Szukam…'));
    let rows;
    try {
      const { items } = await api('/users?q=' + encodeURIComponent(query));
      rows = items.length ? items.map(card) : [el('div', { className: 'empty', textContent: 'Nie ma takiej osoby.' })];
    } catch (e) { rows = [el('p', { className: 'err', textContent: e.message })]; }
    if (mine === asked) result.replaceChildren(...rows);
  };
  const card = (u) => el('article', { className: 'item flat' }, el('div', {},
    el('div', { className: 'row' }, el('h3', { textContent: u.name || u.handle }), u.badge && el('span', { className: 'state good', textContent: u.badge === 'official' ? 'Konto Trendy' : 'Zweryfikowane' }), u.disabled && el('span', { className: 'state bad', textContent: 'Zablokowane' })),
    text(`@${u.handle} · ${u.email || 'brak e-maila'} · od ${when(u.created) || 'nie wiadomo kiedy'}`),
    text(`Posty: ${u.posts} · zgłoszenia na tę osobę: ${u.reportsAgainst}`),
    el('div', { className: 'row acts' }, button('Zmień znak w mailach', '', async () => {
      if (!await ask('Zmienić znak?', `Zrób to tylko na prośbę tej osoby, wysłaną z jej konta. @${u.handle} dostanie powiadomienie i zobaczy nowy znak w Ustawieniach → Bezpieczeństwo.`, 'Zmień')) return;
      await api(`/users/${u.uid}/sign`, {});
      toast('Znak zmieniony');
    }), me.role === 'admin' && u.badge !== 'official' && button(u.badge ? 'Zabierz znaczek' : 'Daj znaczek', '', async () => {
      if (!await ask(u.badge ? 'Zabrać znaczek?' : 'Dać znaczek za darmo?', u.badge ? `Zniknie przy @${u.handle} od razu i nie wróci sam, nawet z Trendy+.` : `@${u.handle} dostanie znaczek bez prośby i bez Trendy+. Zrób to tylko, gdy wiesz, kto to jest.`, u.badge ? 'Zabierz' : 'Daj')) return;
      await api(`/users/${u.uid}/badge`, { on: !u.badge });
      toast(u.badge ? 'Znaczek zabrany' : 'Znaczek dany');
      await find();
    }), me.role === 'admin' && u.uid !== me.uid && button(u.disabled ? 'Odblokuj konto' : 'Zablokuj konto', u.disabled ? '' : 'bad', async () => {
      if (!u.disabled && !await ask('Zablokować konto?', `@${u.handle} nie zaloguje się do aplikacji. Posty zostaną, a blokadę można zdjąć.`, 'Zablokuj')) return;
      await api('/users/' + u.uid, { disabled: !u.disabled });
      toast(u.disabled ? 'Konto odblokowane' : 'Konto zablokowane');
      await find();
    }))));
  const form = el('form', { className: 'search' }, field, el('button', { type: 'submit', className: 'act main', textContent: 'Szukaj' }));
  form.onsubmit = (event) => { event.preventDefault(); find(); };
  find();
  return el('div', {}, form, result);
}

// The picture is cut to the shape of a post and made light before it is sent.
async function posterOf(file) {
  const image = await createImageBitmap(file).catch(() => { throw new Error('Nie udało się otworzyć zdjęcia. Wybierz JPG albo PNG.'); });
  const box = el('canvas', { width: 1080, height: 1350 });
  const scale = Math.max(1080 / image.width, 1350 / image.height), w = image.width * scale, h = image.height * scale;
  box.getContext('2d').drawImage(image, (1080 - w) / 2, (1350 - h) / 2, w, h);
  return box.toDataURL('image/jpeg', 0.85);
}

async function ads() {
  const { on, every, items } = await api('/ads');
  const boss = me.role === 'admin';
  const often = el('input', { type: 'number', min: 4, max: 50, value: every, ariaLabel: 'Co ile postów', style: 'max-width:110px' });
  const live = items.filter((a) => a.active).length;
  const save = (next, done) => async () => {
    if (next && !on && !await ask('Włączyć reklamy?', live ? `W feedzie u wszystkich pojawią się włączone reklamy: ${live}.` : 'Żadna reklama nie jest jeszcze włączona, więc na razie nic się nie pokaże.', 'Włącz')) return;
    await api('/ads/settings', { on: next, every: Number(often.value) });
    toast(done);
    await shell();
  };
  const switchCard = el('article', { className: 'item flat' }, el('div', {},
    el('div', { className: 'row' }, el('h3', { textContent: 'Reklamy w feedzie' }), el('span', { className: 'state ' + (on ? 'good' : 'warn'), textContent: on ? 'Włączone' : 'Wyłączone' })),
    el('p', { className: 'msg', style: 'max-width:38em', textContent: 'Reklama zajmuje jedną stronę feedu i ma podpis „Reklama”. Co ile postów ma się pokazywać (od 4 do 50)?' }),
    boss ? el('div', { className: 'row acts' }, often, button('Zapisz częstość', '', save(on, 'Zapisane')),
      button(on ? 'Wyłącz reklamy' : 'Włącz reklamy', on ? 'bad' : 'main', save(!on, on ? 'Reklamy wyłączone' : 'Reklamy włączone')))
      : text(`Co ${every} postów. Zmienić to może tylko administrator.`)));

  const field = (label, props) => el('input', { placeholder: label, ariaLabel: label, ...props });
  const title = field('Nazwa reklamodawcy', { maxLength: 60 }), words = field('Tekst reklamy', { maxLength: 160 }),
    label = field('Napis na przycisku, np. Zobacz ofertę', { maxLength: 24 }), link = field('Link, np. https://…', { type: 'url', maxLength: 500 }),
    file = field('Zdjęcie', { type: 'file', accept: 'image/*' });
  const add = el('article', { className: 'item flat' }, el('div', { style: 'display:grid;gap:12px;max-width:560px' }, el('h3', { textContent: 'Nowa reklama' }),
    title, words, label, link, file, text('Zdjęcie zostanie przycięte do proporcji 4:5, tak jak posty. Link do posta z whostrendy.com otworzy trend w aplikacji.'),
    el('div', {}, button('Dodaj reklamę', 'main', async () => {
      if (!file.files[0]) throw new Error('Dodaj zdjęcie reklamy.');
      await api('/ads', { title: title.value, text: words.value, button: label.value, link: link.value.trim(), image: await posterOf(file.files[0]) });
      toast('Reklama dodana. Włącz ją na liście.');
      await shell();
    }))));

  const card = (a) => {
    const act = (action, done) => async () => { await api('/ads/' + a.id, { action }); toast(done); await shell(); };
    return el('article', { className: 'item flat' }, el('div', {},
      el('div', { className: 'row' }, el('h3', { textContent: a.title }), el('span', { className: 'state ' + (a.active ? 'good' : 'warn'), textContent: a.active ? 'Włączona' : 'Wyłączona' })),
      a.text && el('p', { className: 'msg', textContent: a.text }), text(a.link),
      text(`Zobaczyło osób: ${a.views} · otworzyło: ${a.taps} · dodana ${when(a.created)}`),
      boss && el('div', { className: 'row acts' }, button(a.active ? 'Wyłącz' : 'Włącz', a.active ? '' : 'main', act(a.active ? 'off' : 'on', a.active ? 'Reklama wyłączona' : 'Reklama włączona')),
        button('Usuń', 'bad', async () => { if (await ask('Usunąć reklamę?', 'Zniknie razem z licznikami. Tego nie można cofnąć.', 'Usuń')) await act('remove', 'Reklama usunięta')(); }))));
  };
  return el('div', {}, switchCard, items.map(card), boss && add);
}

async function badges() {
  const { open, paid, items } = await api('/verifications');
  const change = (next, done) => async () => { await api('/verifications/settings', { open, paid, ...next }); toast(done); await shell(); };
  const rules = el('article', { className: 'item flat' }, el('div', {},
    el('div', { className: 'row' }, el('h3', { textContent: 'Prośby o znaczek' }), el('span', { className: 'state ' + (open ? 'good' : 'bad'), textContent: open ? 'Przyjmujemy' : 'Zamknięte' }),
      el('span', { className: 'state ' + (paid ? 'good' : 'warn'), textContent: paid ? 'Tylko z Trendy+' : 'Dla wszystkich, za darmo' })),
    el('p', { className: 'msg', style: 'max-width:38em', textContent: 'Znaczek jest częścią Trendy+. Trendy+ działa od razu, a o znaczku decydujesz Ty. Po odmowie reszta Trendy+ zostaje.' }),
    me.role === 'admin' && el('div', { className: 'row acts' }, button(open ? 'Zamknij' : 'Zacznij przyjmować', open ? '' : 'main', change({ open: !open }, open ? 'Zamknięte' : 'Przyjmujemy prośby')),
      button(paid ? 'Pozwól prosić bez Trendy+' : 'Wymagaj Trendy+', '', change({ paid: !paid }, 'Zapisane')))));
  const states = { approved: ['good', 'Zatwierdzone'], refused: ['bad', 'Odmowa'] };
  return el('div', {}, rules, list('badges', items, (v) => {
    const why = el('textarea', { placeholder: 'Powód odmowy, ta osoba go zobaczy', ariaLabel: 'Powód odmowy' });
    const act = async (action, done) => { await api('/verifications/' + v.id, { action, note: why.value }); toast(done); await shell(); };
    const waits = v.status === 'open';
    const checks = [`Kod ${v.proof} stoi na jednej z podanych stron`, 'Obie strony są prawdziwe, nie założone niedawno i mówią o tej samej osobie lub marce',
      v.live && 'Na zdjęciu ta sama osoba trzyma kartkę z tym kodem', 'Nazwa, nick i zdjęcie profilowe zgadzają się z tym, co widać na stronach'].filter(Boolean).map((label) => {
      const box = el('input', { type: 'checkbox', style: 'width:20px;height:20px;flex:none;margin:2px 0 0;accent-color:var(--brand)' });
      return { box, row: el('label', { style: 'display:flex;gap:10px;margin:8px 0;cursor:pointer' }, box, label) };
    });
    return el('article', { className: 'item flat' }, el('div', {},
      el('div', { className: 'row' }, el('h3', { textContent: v.user.name || 'Konto' }), !waits && el('span', { className: 'state ' + states[v.status][0], textContent: states[v.status][1] })),
      el('p', { className: 'muted', style: 'margin:4px 0' }, person(v.user), ` · ${v.kind} · ${v.email || 'brak e-maila'} · ${when(v.asked)}`),
      el('p', { className: 'msg', textContent: v.about }),
      [v.link, v.second].filter(Boolean).map((href) => el('p', { className: 'msg' }, el('a', { href, target: '_blank', rel: 'noopener noreferrer', textContent: href }))),
      waits ? [text('Zaznacz tylko to, co naprawdę widzisz. Jeśli czegoś brakuje, odmów.'),
        ...checks.map((c) => c.row), v.live && button('Pokaż zdjęcie z kodem', '', async (b) => {
          const { image } = await api(`/verifications/${v.id}/live`);
          b.replaceWith(el('img', { src: image, alt: 'Zdjęcie osoby z kodem', style: 'display:block;max-width:min(100%,340px);border-radius:12px;margin:10px 0' }));
        }), why,
        el('div', { className: 'row acts' }, button('Zatwierdź', 'main', async () => {
          if (checks.some((c) => !c.box.checked)) { toast('Najpierw zaznacz wszystkie punkty.'); return; }
          if (await ask('Zatwierdzić?', `Znaczek przy @${v.user.handle} pojawi się od razu, a zdjęcie z kodem zniknie na zawsze.`, 'Zatwierdź')) await act('approve', 'Zatwierdzone');
        }), button('Odmów', 'bad', () => act('refuse', 'Odmowa wysłana')))] : v.note && text('Powód: ' + v.note)));
  }, 'Nikt nie czeka na weryfikację.'));
}

async function music() {
  const { apple } = await api('/music');
  return el('article', { className: 'item flat' }, el('div', {},
    el('div', { className: 'row' }, el('h3', { textContent: 'Muzyka Apple' }), el('span', { className: 'state ' + (apple ? 'good' : 'bad'), textContent: apple ? 'Włączona' : 'Wyłączona' })),
    el('p', { className: 'msg', style: 'max-width:38em', textContent: 'Po wyłączeniu piosenki Apple i ich teksty znikają z postów i z wyboru muzyki u wszystkich. Utwory z aplikacji i własne dźwięki grają dalej. Po włączeniu wszystko wraca.' }),
    me.role === 'admin' ? button(apple ? 'Wyłącz' : 'Włącz', apple ? 'bad' : 'main', async () => {
      if (apple && !await ask('Wyłączyć muzykę Apple?', 'Zniknie u wszystkich od razu. Możesz ją później włączyć.', 'Wyłącz')) return;
      await api('/music', { apple: !apple });
      toast(apple ? 'Muzyka Apple wyłączona' : 'Muzyka Apple włączona');
      await shell();
    }) : text('Zmienić to może tylko administrator.')));
}

async function start() {
  try {
    const config = await (await fetch('/__/firebase/init.json')).json();
    if (!config.apiKey) throw new Error('config');
    // Closing the window signs out.
    auth = initializeAuth(initializeApp(config), { persistence: browserSessionPersistence });
  } catch {
    app.replaceChildren(el('div', { className: 'login' }, el('h1', { textContent: 'Brak konfiguracji' }),
      text('Dodaj aplikację internetową w konsoli Firebase (Ustawienia projektu → Dodaj aplikację → Web), a potem odśwież tę stronę.')));
    return;
  }
  onAuthStateChanged(auth, async (user) => {
    if (!user) { me = null; numbers = null; turn++; return login(); }
    return enter();
  });
}
start();
