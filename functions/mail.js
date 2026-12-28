// Mail in the look of Trendy. Every message to somebody with an account carries their own sign, a rhythm of strokes and
// dots with one of them in orange, which the app shows in Settings → Security: a message without it, or with another one, is not from us.
// It goes out through the mailbox in SMTP_USER and SMTP_PASSWORD (functions/.env, written when deploying). Without them
// nothing is sent and the app falls back on the plain messages of Firebase.
const { randomInt } = require('crypto');
const { FieldValue } = require('firebase-admin/firestore');

let post;
/** The tests put a mailbox of their own here. */
const use = (box) => { post = box; };
const on = () => Boolean(post || (process.env.SMTP_USER && process.env.SMTP_PASSWORD));
// A sign is kept as nine letters and the place of the orange one, as in "LDMWSLDMS4": a dot, a short, a middle and a long
// stroke, and a long one with a gap (W). The app reads the same (MailSign.swift).
const STROKES = { D: [12], S: [24], M: [38], L: [56], W: [22, 22] };
const SIGN = /^[DSMLW]{9}[1-9]$/;
function fresh() {
  let made = '';
  // No two alike side by side, so that every place can be told from the next.
  while (made.length < 9) { const next = 'DSMLW'[randomInt(5)]; if (next !== made.at(-1)) made += next; }
  return made + (randomInt(9) + 1);
}

const WORDS = {
  pl: { strokes: {"D": "kropka", "S": "krótka", "M": "średnia", "L": "długa", "W": "przerwana", "orange": "pomarańczowa"}, code: 'Twój znak', same: 'Te same kreski i kropki widzisz w apce: Ustawienia → Bezpieczeństwo. Jeśli są inne albo ich nie ma, mail nie jest od nas. Niczego w nim nie klikaj.', never: 'Nigdy nie prosimy o hasło.',
    reset: ['Nowe hasło do Trendy', 'Ktoś poprosił o nowe hasło do Twojego konta. Jeśli to Ty, ustaw je teraz. Jeśli nie, nic nie rób, obecne hasło dalej działa.', 'Ustaw nowe hasło'],
    change: ['Potwierdź nowy adres e-mail', 'Potwierdź, że to Twój nowy adres do logowania w Trendy. Do tego czasu działa stary. Nie ma tu Twojego znaku z apki, bo ten adres nie jest jeszcze potwierdzony.', 'Potwierdź adres'],
    login: ['Nowe logowanie na Twoje konto', 'Ktoś zalogował się na Twoje konto z nowego urządzenia. Jeśli to Ty, wszystko w porządku. Jeśli nie, otwórz Trendy → Ustawienia → Bezpieczeństwo, wyloguj inne urządzenia i zmień hasło.'],
    passkey: ['Dodano klucz dostępu', 'Do Twojego konta dodano nowy klucz dostępu. Jeśli to nie Ty, usuń go w Trendy → Ustawienia → Bezpieczeństwo i zmień hasło.'],
    reply: ['Odpowiedź od Trendy'], device: 'Urządzenie', place: 'Kraj (w przybliżeniu)', time: 'Czas', unknown: 'nieznany', asked: 'Twoja wiadomość' },
  en: { strokes: {"D": "dot", "S": "short", "M": "middle", "L": "long", "W": "broken", "orange": "orange"}, code: 'Your sign', same: 'You see the same strokes and dots in the app: Settings → Security. If they are different or missing, the message is not from us. Do not tap anything in it.', never: 'We never ask for your password.',
    reset: ['New password for Trendy', 'Someone asked for a new password for your account. If it was you, set it now. If not, do nothing: your current password still works.', 'Set a new password'],
    change: ['Confirm your new e-mail', 'Confirm that this is your new address for signing in to Trendy. Until then the old one works. Your sign from the app is not here, because this address is not confirmed yet.', 'Confirm address'],
    login: ['New sign-in to your account', 'Someone signed in to your account on a new device. If it was you, all is well. If not, open Trendy → Settings → Security, sign out other devices and change your password.'],
    passkey: ['A passkey was added', 'A new passkey was added to your account. If it was not you, remove it in Trendy → Settings → Security and change your password.'],
    reply: ['A reply from Trendy'], device: 'Device', place: 'Country (approximate)', time: 'Time', unknown: 'unknown', asked: 'Your message' },
  de: { strokes: {"D": "Punkt", "S": "kurz", "M": "mittel", "L": "lang", "W": "unterbrochen", "orange": "orange"}, code: 'Dein Zeichen', same: 'Dieselben Striche und Punkte siehst du in der App: Einstellungen → Sicherheit. Sind sie anders oder fehlen sie, ist die Nachricht nicht von uns. Tippe darin nichts an.', never: 'Wir fragen nie nach deinem Passwort.',
    reset: ['Neues Passwort für Trendy', 'Jemand hat ein neues Passwort für dein Konto angefordert. Warst du es, lege es jetzt fest. Wenn nicht, tu nichts: Dein Passwort gilt weiter.', 'Neues Passwort festlegen'],
    change: ['Bestätige deine neue E-Mail', 'Bestätige, dass dies deine neue Adresse für Trendy ist. Bis dahin gilt die alte. Dein Zeichen aus der App fehlt hier, weil diese Adresse noch nicht bestätigt ist.', 'Adresse bestätigen'],
    login: ['Neue Anmeldung bei deinem Konto', 'Jemand hat sich mit einem neuen Gerät bei deinem Konto angemeldet. Warst du es, ist alles gut. Wenn nicht, öffne Trendy → Einstellungen → Sicherheit, melde andere Geräte ab und ändere dein Passwort.'],
    passkey: ['Ein Passkey wurde hinzugefügt', 'Zu deinem Konto wurde ein neuer Passkey hinzugefügt. Warst du es nicht, entferne ihn in Trendy → Einstellungen → Sicherheit und ändere dein Passwort.'],
    reply: ['Antwort von Trendy'], device: 'Gerät', place: 'Land (ungefähr)', time: 'Zeit', unknown: 'unbekannt', asked: 'Deine Nachricht' },
  fr: { strokes: {"D": "point", "S": "court", "M": "moyen", "L": "long", "W": "coupé", "orange": "orange"}, code: 'Ton signe', same: 'Tu vois les mêmes traits et points dans l’app : Réglages → Sécurité. S’ils sont différents ou absents, le message ne vient pas de nous. N’y touche à rien.', never: 'Nous ne demandons jamais ton mot de passe.',
    reset: ['Nouveau mot de passe Trendy', 'Quelqu’un a demandé un nouveau mot de passe pour ton compte. Si c’est toi, choisis-le maintenant. Sinon, ne fais rien : le mot de passe actuel reste valable.', 'Choisir un mot de passe'],
    change: ['Confirme ta nouvelle adresse', 'Confirme que c’est ta nouvelle adresse pour te connecter à Trendy. D’ici là, l’ancienne fonctionne. Ton signe de l’app n’est pas ici, car cette adresse n’est pas encore confirmée.', 'Confirmer l’adresse'],
    login: ['Nouvelle connexion à ton compte', 'Quelqu’un s’est connecté à ton compte sur un nouvel appareil. Si c’est toi, tout va bien. Sinon, ouvre Trendy → Réglages → Sécurité, déconnecte les autres appareils et change ton mot de passe.'],
    passkey: ['Clé d’accès ajoutée', 'Une nouvelle clé d’accès a été ajoutée à ton compte. Si ce n’est pas toi, supprime-la dans Trendy → Réglages → Sécurité et change ton mot de passe.'],
    reply: ['Réponse de Trendy'], device: 'Appareil', place: 'Pays (approximatif)', time: 'Heure', unknown: 'inconnu', asked: 'Ton message' },
  es: { strokes: {"D": "punto", "S": "corta", "M": "media", "L": "larga", "W": "partida", "orange": "naranja"}, code: 'Tu señal', same: 'Ves las mismas rayas y puntos en la app: Ajustes → Seguridad. Si son distintas o no están, el mensaje no es nuestro. No toques nada en él.', never: 'Nunca pedimos tu contraseña.',
    reset: ['Nueva contraseña de Trendy', 'Alguien ha pedido una nueva contraseña para tu cuenta. Si has sido tú, elígela ahora. Si no, no hagas nada: la actual sigue funcionando.', 'Elegir contraseña'],
    change: ['Confirma tu nuevo correo', 'Confirma que esta es tu nueva dirección para entrar en Trendy. Hasta entonces funciona la anterior. Tu señal de la app no está aquí porque esta dirección aún no está confirmada.', 'Confirmar dirección'],
    login: ['Nuevo inicio de sesión en tu cuenta', 'Alguien ha entrado en tu cuenta desde un dispositivo nuevo. Si has sido tú, todo está bien. Si no, abre Trendy → Ajustes → Seguridad, cierra la sesión en otros dispositivos y cambia la contraseña.'],
    passkey: ['Clave de acceso añadida', 'Se ha añadido una nueva clave de acceso a tu cuenta. Si no has sido tú, elimínala en Trendy → Ajustes → Seguridad y cambia la contraseña.'],
    reply: ['Respuesta de Trendy'], device: 'Dispositivo', place: 'País (aproximado)', time: 'Hora', unknown: 'desconocido', asked: 'Tu mensaje' },
  it: { strokes: {"D": "punto", "S": "corto", "M": "medio", "L": "lungo", "W": "spezzato", "orange": "arancione"}, code: 'Il tuo segno', same: 'Vedi le stesse linee e gli stessi punti nell’app: Impostazioni → Sicurezza. Se sono diversi o mancano, il messaggio non è nostro. Non toccare nulla.', never: 'Non chiediamo mai la password.',
    reset: ['Nuova password per Trendy', 'Qualcuno ha chiesto una nuova password per il tuo account. Se sei stato tu, impostala ora. Altrimenti non fare nulla: quella attuale funziona ancora.', 'Imposta la password'],
    change: ['Conferma la nuova e-mail', 'Conferma che questo è il tuo nuovo indirizzo per accedere a Trendy. Fino ad allora vale quello vecchio. Il tuo segno dell’app non è qui perché questo indirizzo non è ancora confermato.', 'Conferma indirizzo'],
    login: ['Nuovo accesso al tuo account', 'Qualcuno ha effettuato l’accesso al tuo account da un nuovo dispositivo. Se sei stato tu, tutto a posto. Altrimenti apri Trendy → Impostazioni → Sicurezza, esci dagli altri dispositivi e cambia la password.'],
    passkey: ['Passkey aggiunta', 'Al tuo account è stata aggiunta una nuova passkey. Se non sei stato tu, rimuovila in Trendy → Impostazioni → Sicurezza e cambia la password.'],
    reply: ['Risposta da Trendy'], device: 'Dispositivo', place: 'Paese (approssimativo)', time: 'Ora', unknown: 'sconosciuto', asked: 'Il tuo messaggio' },
};
const known = (lang) => (Object.hasOwn(WORDS, lang ?? '') ? lang : 'en');
const words = (lang) => WORDS[known(lang)];

const safe = (text) => String(text).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const lines = (text) => safe(text).replace(/\r?\n/g, '<br>');

/** The sign in words, for mail without a look and for whoever has it read out. */
const said = (code, w) => [...code.slice(0, 9)].map((c, i) => w.strokes[c] + (i + 1 === Number(code[9]) ? ` (${w.strokes.orange})` : '')).join(', ');
// Cells of a table, not a picture: mail programs hold pictures back until they are asked for.
const drawn = (code) => [...code.slice(0, 9)].map((c, i) => {
  const ink = i + 1 === Number(code[9]) ? '#f24613' : '#111111';
  const parts = STROKES[c].map((height) => `<table role="presentation" cellpadding="0" cellspacing="0"><tr><td width="12" height="${height}" bgcolor="${ink}" style="width:12px;height:${height}px;border-radius:6px;background:${ink};font-size:0;line-height:0">&nbsp;</td></tr></table>`);
  return `<td valign="middle" height="56" style="height:56px;padding-right:11px;vertical-align:middle">${parts.join('<div style="height:12px;font-size:0;line-height:12px">&nbsp;</div>')}</td>`;
}).join('');

/** The message as text and as a page. `facts` are pairs of a name and a value, `quote` is what somebody wrote to us. */
function compose(lang, { title, body, button, link, facts = [], quote, code }) {
  const w = words(lang);
  const font = "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  const rows = facts.map(([name, value]) => `<tr><td style="padding:6px 18px 6px 0;color:#77777c;${font};font-size:15px;vertical-align:top">${safe(name)}</td><td style="padding:6px 0;color:#111;${font};font-size:15px;font-weight:600">${safe(value)}</td></tr>`).join('');
  const html = `<!DOCTYPE html><html lang="${known(lang)}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>${safe(title)}</title></head>
<body style="margin:0;background:#f2f2f3"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f2f2f3"><tr><td align="center" style="padding:28px 14px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#fff;border-radius:18px;overflow:hidden">
<tr><td style="background:#000;padding:24px 28px"><img src="https://whostrendy.com/wordmark.png" alt="TRENDY" height="26" style="display:block;height:26px;border:0;color:#fff;${font};font-weight:800"></td></tr>
<tr><td style="padding:30px 28px 26px"><h1 style="margin:0 0 14px;color:#111;${font};font-size:25px;line-height:1.2;font-weight:800">${safe(title)}</h1>
<p style="margin:0;color:#333;${font};font-size:16px;line-height:1.55">${lines(body)}</p>
${rows && `<table role="presentation" cellpadding="0" cellspacing="0" style="margin:20px 0 0">${rows}</table>`}
${link ? `<p style="margin:26px 0 0"><a href="${safe(link)}" style="display:inline-block;background:#f24613;color:#fff;text-decoration:none;padding:14px 22px;border-radius:12px;${font};font-size:16px;font-weight:700">${safe(button)}</a></p>` : ''}
${quote ? `<p style="margin:26px 0 6px;color:#77777c;${font};font-size:14px">${safe(w.asked)}</p><p style="margin:0;padding-left:14px;border-left:3px solid #ddd;color:#555;${font};font-size:15px;line-height:1.5">${lines(quote)}</p>` : ''}
</td></tr>
${code ? `<tr><td style="padding:0 28px 26px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f6f6f7;border-radius:14px"><tr><td style="padding:18px 20px">
<p style="margin:0;color:#77777c;${font};font-size:14px">${safe(w.code)}</p><table role="presentation" cellpadding="0" cellspacing="0" style="margin:14px 0 16px"><tr>${drawn(code)}</tr></table>
<p style="margin:0;color:#555;${font};font-size:14px;line-height:1.5">${safe(w.same)}</p></td></tr></table></td></tr>` : ''}
<tr><td style="padding:0 28px 30px;color:#77777c;${font};font-size:13px;line-height:1.5">${safe(w.never)}<br>whostrendy.com</td></tr></table></td></tr></table></body></html>`;
  const text = [title, body, facts.map(([name, value]) => `${name}: ${value}`).join('\n'), link, quote && `${w.asked}:\n${quote}`,
    code && `${w.code}: ${said(code, w)}\n${w.same}`, w.never, 'whostrendy.com'].filter(Boolean).join('\n\n');
  return { subject: title, html, text };
}

async function send(to, message) {
  post ??= require('nodemailer').createTransport({
    host: 'smtp.gmail.com', port: 465, secure: true, auth: { user: process.env.SMTP_USER, pass: process.env.SMTP_PASSWORD.replace(/\s/g, '') },
  });
  await post.sendMail({ from: { name: 'Trendy', address: process.env.SMTP_USER }, to, ...message });
}

/** The sign of an account, made when it is asked for the first time. */
async function codeOf(db, uid, { lang, renew = false } = {}) {
  const ref = db.doc(`users/${uid}/settings/mail`);
  return db.runTransaction(async (tx) => {
    const old = await tx.get(ref);
    const code = !renew && SIGN.test(old.get('code') ?? '') ? old.get('code') : fresh();
    const speaks = lang ? known(lang) : old.get('lang') ?? 'en';
    if (code !== old.get('code') || speaks !== old.get('lang')) tx.set(ref, { code, lang: speaks, changed: FieldValue.serverTimestamp() }, { merge: true });
    return { code, lang: speaks };
  });
}

/** One of the messages above to somebody with an account. Never throws: what it goes with has happened already. */
async function tell(db, uid, to, kind, more = {}) {
  if (!on() || !to) return false;
  try {
    const { code, lang } = await codeOf(db, uid);
    const [title, body, button] = words(lang)[kind];
    const facts = typeof more.facts === 'function' ? more.facts(words(lang), lang) : [];
    await send(to, compose(lang, { title, body, button, code, ...more, link: more.link && more.link.replace(/([?&]lang=)[a-z-]+/i, `$1${lang}`), facts }));
    return true;
  } catch (error) { console.error('mail not sent', kind, error.message); return false; }
}

module.exports = { on, use, compose, codeOf, tell, send, WORDS };
