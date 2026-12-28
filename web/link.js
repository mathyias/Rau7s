// What the links in our mail open (functions/account.js): a new password, or a new address for signing in.
(() => {
  const find = (id) => document.getElementById(id), T = window.SITE_I18N.T;
  const asked = new URLSearchParams(location.search), code = asked.get('oobCode'), mode = asked.get('mode');
  // The link opens the account, so it does not stay in the address bar and in the history.
  history.replaceState(null, '', location.pathname);
  const lang = T[asked.get('lang')] ? asked.get('lang') : [...navigator.languages, 'en'].map((l) => l.slice(0, 2)).find((l) => T[l]);
  document.documentElement.lang = lang;
  const say = (key) => T[lang]['link.' + key];
  const iphone = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  let key;

  const show = (title, text) => { find('title').textContent = say(title); find('text').textContent = text ? say(text) : ''; };
  const done = (title, text) => {
    show(title, text);
    find('new').hidden = true;
    const open = find('open');
    open.hidden = false;
    open.textContent = say(iphone ? 'app' : 'site');
    open.href = iphone ? 'trendy://' : '/';
  };
  const over = () => { show('over', 'overText'); find('new').hidden = true; };

  async function ask(what, body) {
    key ??= (await (await fetch('/__/firebase/init.json')).json()).apiKey;
    const answer = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:${what}?key=${key}`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
    const said = await answer.json();
    if (!answer.ok) throw Object.assign(new Error(said.error?.message ?? ''), { refused: true });
    return said;
  }
  const failed = (error) => {
    if (error.refused && /OOB_CODE|USER_|EMAIL_/.test(error.message)) return over();
    find('wrong').textContent = say(/PASSWORD/.test(error.message) ? 'short' : 'failed');
    if (find('new').hidden) show('failedTitle', 'failed');
  };

  find('save').textContent = say('save');
  find('help').textContent = say('help');
  find('password').placeholder = say('new');
  find('password').setAttribute('aria-label', say('new'));
  const eye = find('eye');
  const look = (seen) => { find('password').type = seen ? 'text' : 'password'; eye.setAttribute('aria-pressed', seen); eye.setAttribute('aria-label', say(seen ? 'hide' : 'show')); };
  look(false);
  eye.onclick = () => look(find('password').type === 'password');

  find('new').onsubmit = async (event) => {
    event.preventDefault();
    find('wrong').textContent = '';
    const password = find('password').value;
    if (password.length < 8) { find('wrong').textContent = say('short'); return; }
    find('save').disabled = true;
    try { await ask('resetPassword', { oobCode: code, newPassword: password }); done('saved', 'savedText'); }
    catch (error) { failed(error); }
    find('save').disabled = false;
  };

  (async () => {
    if (!code) return over();
    try {
      if (mode === 'resetPassword') {
        const { email } = await ask('resetPassword', { oobCode: code });
        show('reset', 'resetText');
        find('who').value = email;
        find('new').hidden = false;
        find('password').focus();
      } else if (mode === 'verifyAndChangeEmail' || mode === 'verifyEmail') {
        await ask('update', { oobCode: code });
        done('email', 'emailText');
      } else over();
    } catch (error) { failed(error); }
  })();
})();
