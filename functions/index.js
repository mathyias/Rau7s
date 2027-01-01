// Trendy Cloud Functions (2nd gen). They turn activity into notification documents under
// users/{uid}/notifications, which the app lists, and send a push message to every device
// stored under users/{uid}/devices (none until the app registers for push).
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { onDocumentCreated, onDocumentDeleted, onDocumentUpdated, onDocumentWritten } = require('firebase-functions/v2/firestore');

const { refreshCommentPreview } = require('./preview');
const { countCommentHearts, heartsMoved, total } = require('./commenthearts');
const { friendsOf, deliver, recall, introduce, pick, part } = require('./home');
const { due, refreshHearts } = require('./hearts');
const { refreshLeader } = require('./trends');
const { push } = require('./tally');
const sounds = require('./sounds');
const choices = require('./push');
const passkeys = require('./passkeys');

initializeApp();
const db = getFirestore();
const region = 'europe-west1';

// Push texts by device language (the app stores it on users/{uid}/devices/{token}). A language the app does not have
// gets English. Devices without one get Polish,
// because the devices registered before the language was stored belong to Polish-speaking accounts.
const TEXT = {
  pl: { verified: "Masz znaczek weryfikacji", verifiedBody: "Sprawdziliśmy Twoje konto. Znaczek widać już w całej apce.", verifyno: "Weryfikacja nie przeszła", verifynoBody: "Zobacz dlaczego w Ustawienia → Weryfikacja. Możesz poprosić jeszcze raz.", verifyend: "Znaczek jest wyłączony", verifyendBody: "Jest częścią Trendy+. Wróci, gdy odnowisz subskrypcję.", sign: "Twój znak się zmienił", signBody: "Zrobiło to wsparcie. Nowy zobaczysz w Ustawienia → Bezpieczeństwo.", login: "Nowe logowanie", loginBody: "Ktoś wszedł na Twoje konto z nowego urządzenia. To nie Ty? Otwórz Bezpieczeństwo.", held: "Twój post jest ukryty", heldBody: "Sprawdzamy zgłoszenie. Damy znać najpóźniej za 30 dni.", restored: "Twój post wrócił", restoredBody: "Sprawdziliśmy zgłoszenie. Post znów jest widoczny.", removed: "Usunęliśmy Twój post", removedBody: "Post łamał zasady Trendy. Odwołasz się w Ustawieniach → Pomoc.", reportheld: "Twoje zgłoszenie", reportheldBody: "Sprawa jest trudniejsza. Odpowiemy najpóźniej za 30 dni.", reportdoneBody: "Sprawdziliśmy Twoje zgłoszenie. Dziękujemy.", reportdone: "Twoje zgłoszenie",
    friendpost: 'Nowy post', friendpostBody: '{who} dodaje nowy post', hidden: 'Otwórz Trendy, aby zobaczyć', challenge: 'Twój post trenduje', challengeBody: '{who} trenduje Twój post. Zobacz odpowiedź.', takeover: 'Tracisz 1. miejsce', takeoverBody: '{who} prowadzi teraz w trendzie.',
    joint: 'Wspólny moment', jointBody: '{who} czeka na Twoje zdjęcie. Masz 15 minut.', joinedBody: '{who} dodaje zdjęcie do wspólnego momentu',
    someone: 'Ktoś', request: 'Prośba o rozmowę od {who}', invite: 'Nowe zaproszenie', inviteBody: '{who} zaprasza Cię do znajomych',
    accepted: 'Zaproszenie przyjęte', acceptedBody: '{who} jest już Twoim znajomym', reply: '{who} odpowiedział(a)',
    comment: '{who} skomentował(a)', mention: '{who} oznaczył(a) Cię', like: 'Nowe polubienie', likeBody: '{who} polubił(a) Twój post',
    stamp: 'Reakcja na klatkę', stampBody: '{who} zareagował(a) na Twoją klatkę' },
  en: { verified: "You are verified", verifiedBody: "We checked your account. The badge now shows everywhere in the app.", verifyno: "Verification did not go through", verifynoBody: "See why in Settings → Verification. You can ask again.", verifyend: "Your badge is off", verifyendBody: "It is part of Trendy+. It returns when you renew the subscription.", sign: "Your sign has changed", signBody: "Support did it. See the new one in Settings → Security.", login: "New sign-in", loginBody: "Someone entered your account on a new device. Not you? Open Security.", held: "Your post is hidden", heldBody: "We are looking into a report. You will hear from us within 30 days.", restored: "Your post is back", restoredBody: "We have looked into the report. The post can be seen again.", removed: "We removed your post", removedBody: "The post broke the rules of Trendy. You can appeal in Settings → Help.", reportheld: "Your report", reportheldBody: "This case is harder. We will answer within 30 days.", reportdoneBody: "We have looked into your report. Thank you.", reportdone: "Your report",
    friendpost: 'New post', friendpostBody: '{who} shared a new post', hidden: 'Open Trendy to see it', challenge: 'Your post is trending', challengeBody: '{who} trended your post. See the answer.', takeover: 'You lost 1st place', takeoverBody: '{who} now leads the trend. Take it back.',
    joint: 'Shared moment', jointBody: '{who} is waiting for your photo. You have 15 minutes.', joinedBody: '{who} added a photo to your shared moment',
    someone: 'Someone', request: 'Chat request from {who}', invite: 'New invitation', inviteBody: '{who} invited you to be friends',
    accepted: 'Invitation accepted', acceptedBody: '{who} is now your friend', reply: '{who} replied',
    comment: '{who} commented', mention: '{who} tagged you', like: 'New like', likeBody: '{who} liked your post',
    stamp: 'Frame reaction', stampBody: '{who} reacted to your frame' },
  de: { verified: "Du bist verifiziert", verifiedBody: "Wir haben dein Konto geprüft. Das Abzeichen ist jetzt überall in der App zu sehen.", verifyno: "Verifizierung nicht bestanden", verifynoBody: "Den Grund siehst du unter Einstellungen → Verifizierung. Du kannst es noch einmal versuchen.", verifyend: "Dein Abzeichen ist aus", verifyendBody: "Es gehört zu Trendy+. Es kommt zurück, wenn du das Abo verlängerst.", sign: "Dein Zeichen hat sich geändert", signBody: "Das war der Support. Das neue siehst du unter Einstellungen → Sicherheit.", login: "Neue Anmeldung", loginBody: "Jemand hat dein Konto auf einem neuen Gerät geöffnet. Nicht du? Öffne Sicherheit.", held: "Dein Beitrag ist verborgen", heldBody: "Wir prüfen eine Meldung. Du hörst spätestens in 30 Tagen von uns.", restored: "Dein Beitrag ist zurück", restoredBody: "Wir haben die Meldung geprüft. Der Beitrag ist wieder sichtbar.", removed: "Wir haben deinen Beitrag entfernt", removedBody: "Der Beitrag verstieß gegen die Regeln von Trendy. Einspruch: Einstellungen → Hilfe.", reportheld: "Deine Meldung", reportheldBody: "Dieser Fall ist schwieriger. Wir antworten spätestens in 30 Tagen.", reportdoneBody: "Wir haben deine Meldung geprüft. Danke.", reportdone: "Deine Meldung",
    friendpost: 'Neuer Beitrag', friendpostBody: '{who} hat etwas Neues gepostet', hidden: 'Öffne Trendy, um es zu sehen', challenge: 'Dein Beitrag trendet', challengeBody: '{who} trendet deinen Beitrag mit. Sieh dir die Antwort an.', takeover: 'Platz 1 verloren', takeoverBody: '{who} führt jetzt im Trend. Hol ihn dir zurück.',
    joint: 'Gemeinsamer Moment', jointBody: '{who} wartet auf dein Foto. Du hast 15 Minuten.', joinedBody: '{who} hat ein Foto zu eurem Moment hinzugefügt',
    someone: 'Jemand', request: 'Chat-Anfrage von {who}', invite: 'Neue Einladung', inviteBody: '{who} lädt dich zur Freundschaft ein',
    accepted: 'Einladung angenommen', acceptedBody: '{who} ist jetzt dein Freund', reply: '{who} hat geantwortet',
    comment: '{who} hat kommentiert', mention: '{who} hat dich markiert', like: 'Neues Like', likeBody: '{who} gefällt dein Beitrag',
    stamp: 'Reaktion auf ein Bild', stampBody: '{who} hat auf dein Bild reagiert' },
  fr: { verified: "Ton compte est vérifié", verifiedBody: "Nous avons vérifié ton compte. Le badge s’affiche maintenant partout dans l’app.", verifyno: "Vérification refusée", verifynoBody: "La raison est dans Réglages → Vérification. Tu peux refaire une demande.", verifyend: "Ton badge est désactivé", verifyendBody: "Il fait partie de Trendy+. Il revient quand tu renouvelles l’abonnement.", sign: "Ton signe a changé", signBody: "C’est l’assistance qui l’a fait. Le nouveau est dans Réglages → Sécurité.", login: "Nouvelle connexion", loginBody: "Quelqu’un est entré dans ton compte sur un nouvel appareil. Pas toi ? Ouvre Sécurité.", held: "Ton post est masqué", heldBody: "Nous examinons un signalement. Réponse sous 30 jours au plus.", restored: "Ton post est de retour", restoredBody: "Nous avons examiné le signalement. Le post est de nouveau visible.", removed: "Nous avons supprimé ton post", removedBody: "Le post enfreignait les règles de Trendy. Pour contester : Réglages → Aide.", reportheld: "Ton signalement", reportheldBody: "Ce cas est plus complexe. Réponse sous 30 jours au plus.", reportdoneBody: "Nous avons examiné ton signalement. Merci.", reportdone: "Ton signalement",
    friendpost: 'Nouveau post', friendpostBody: '{who} a publié un nouveau post', hidden: 'Ouvre Trendy pour le voir', challenge: 'Ton post fait tendance', challengeBody: '{who} trende ta publication. Regarde sa réponse.', takeover: 'Tu perds la 1re place', takeoverBody: '{who} mène maintenant la tendance. Reprends-la.',
    joint: 'Moment partagé', jointBody: '{who} attend ta photo. Tu as 15 minutes.', joinedBody: '{who} a ajouté une photo à votre moment',
    someone: "Quelqu'un", request: 'Demande de conversation de {who}', invite: 'Nouvelle invitation', inviteBody: "{who} t'invite à devenir ami",
    accepted: 'Invitation acceptée', acceptedBody: '{who} est maintenant ton ami', reply: '{who} a répondu',
    comment: '{who} a commenté', mention: "{who} t'a identifié(e)", like: "Nouveau J'aime", likeBody: '{who} a aimé ta publication',
    stamp: 'Réaction à une image', stampBody: '{who} a réagi à ton image' },
  es: { verified: "Tu cuenta está verificada", verifiedBody: "Hemos comprobado tu cuenta. La insignia ya se ve en toda la app.", verifyno: "Verificación no aprobada", verifynoBody: "Mira el motivo en Ajustes → Verificación. Puedes volver a pedirla.", verifyend: "Tu insignia está desactivada", verifyendBody: "Forma parte de Trendy+. Volverá cuando renueves la suscripción.", sign: "Tu señal ha cambiado", signBody: "Lo ha hecho el soporte. Verás la nueva en Ajustes → Seguridad.", login: "Nuevo inicio de sesión", loginBody: "Alguien ha entrado en tu cuenta desde un dispositivo nuevo. ¿No eres tú? Abre Seguridad.", held: "Tu publicación está oculta", heldBody: "Estamos revisando una denuncia. Te diremos algo en 30 días como máximo.", restored: "Tu publicación ha vuelto", restoredBody: "Hemos revisado la denuncia. La publicación vuelve a verse.", removed: "Hemos eliminado tu publicación", removedBody: "Incumplía las normas de Trendy. Puedes reclamar en Ajustes → Ayuda.", reportheld: "Tu denuncia", reportheldBody: "El caso es más difícil. Responderemos en 30 días como máximo.", reportdoneBody: "Hemos revisado tu denuncia. Gracias.", reportdone: "Tu denuncia",
    friendpost: 'Nueva publicación', friendpostBody: '{who} ha publicado algo nuevo', hidden: 'Abre Trendy para verlo', challenge: 'Tu publicación es tendencia', challengeBody: '{who} trendea tu publicación. Mira su respuesta.', takeover: 'Pierdes el 1.er puesto', takeoverBody: '{who} lidera ahora la tendencia. Recupéralo.',
    joint: 'Momento compartido', jointBody: '{who} espera tu foto. Tienes 15 minutos.', joinedBody: '{who} añadió una foto a vuestro momento',
    someone: 'Alguien', request: 'Solicitud de conversación de {who}', invite: 'Nueva invitación', inviteBody: '{who} te invita a ser amigos',
    accepted: 'Invitación aceptada', acceptedBody: '{who} ya es tu amigo', reply: '{who} respondió',
    comment: '{who} comentó', mention: '{who} te etiquetó', like: 'Nuevo me gusta', likeBody: 'A {who} le gustó tu publicación',
    stamp: 'Reacción a un fotograma', stampBody: '{who} reaccionó a tu fotograma' },
  it: { verified: "Il tuo account è verificato", verifiedBody: "Abbiamo controllato il tuo account. Il badge ora si vede in tutta l’app.", verifyno: "Verifica non superata", verifynoBody: "Trovi il motivo in Impostazioni → Verifica. Puoi chiedere di nuovo.", verifyend: "Il tuo badge è disattivato", verifyendBody: "Fa parte di Trendy+. Tornerà quando rinnovi l’abbonamento.", sign: "Il tuo segno è cambiato", signBody: "Lo ha fatto l’assistenza. Il nuovo è in Impostazioni → Sicurezza.", login: "Nuovo accesso", loginBody: "Qualcuno è entrato nel tuo account da un nuovo dispositivo. Non sei tu? Apri Sicurezza.", held: "Il tuo post è nascosto", heldBody: "Stiamo esaminando una segnalazione. Ti diremo qualcosa entro 30 giorni.", restored: "Il tuo post è tornato", restoredBody: "Abbiamo esaminato la segnalazione. Il post è di nuovo visibile.", removed: "Abbiamo rimosso il tuo post", removedBody: "Il post violava le regole di Trendy. Puoi fare ricorso in Impostazioni → Aiuto.", reportheld: "La tua segnalazione", reportheldBody: "Il caso è più difficile. Risponderemo entro 30 giorni.", reportdoneBody: "Abbiamo esaminato la tua segnalazione. Grazie.", reportdone: "La tua segnalazione",
    friendpost: 'Nuovo post', friendpostBody: '{who} ha pubblicato un nuovo post', hidden: 'Apri Trendy per vederlo', challenge: 'Il tuo post fa tendenza', challengeBody: '{who} trenda il tuo post. Guarda la risposta.', takeover: 'Perdi il 1° posto', takeoverBody: '{who} ora guida la tendenza. Riprendilo.',
    joint: 'Momento condiviso', jointBody: '{who} aspetta la tua foto. Hai 15 minuti.', joinedBody: '{who} ha aggiunto una foto al vostro momento',
    someone: 'Qualcuno', request: 'Richiesta di conversazione da {who}', invite: 'Nuovo invito', inviteBody: '{who} ti invita a diventare amici',
    accepted: 'Invito accettato', acceptedBody: '{who} ora è tuo amico', reply: '{who} ha risposto',
    comment: '{who} ha commentato', mention: '{who} ti ha taggato', like: 'Nuovo mi piace', likeBody: '{who} ha messo mi piace al tuo post',
    stamp: 'Reazione a un fotogramma', stampBody: '{who} ha reagito al tuo fotogramma' },
};
const translator = (lang) => {
  const table = TEXT[lang] ?? TEXT.pl;
  return (key, who = '') => table[key].replace('{who}', who || table.someone);
};

// push is a function of the translator, so every device gets its own language.
// `not` is the token of a device that need not hear of it.
async function notify(uid, id, fields, push, not) {
  const ref = db.doc(`users/${uid}/notifications/${id}`);
  await ref.set({ ...fields, read: false, created: FieldValue.serverTimestamp() });
  if (push) await send(uid, fields, push, not);
}

async function isFriend(uid, other) {
  return (await db.doc(`users/${uid}/edges/${other}`).get()).get('status') === 'friend';
}

// The push message alone, if the person wants it.
async function send(uid, fields, push, not) {
  const devices = await db.collection(`users/${uid}/devices`).get();
  if (!devices.size) return;
  const wanted = (await db.doc(`users/${uid}/settings/push`).get()).data();
  if (!await choices.allows(wanted, fields.type, () => isFriend(uid, fields.from))) return;
  const data = Object.fromEntries(['type', 'from', 'thread', 'post']
    .filter((key) => fields[key]).map((key) => [key, String(fields[key])]));
  const apns = { payload: { aps: { ...(wanted?.sound === false ? {} : { sound: 'default' }), 'thread-id': String(fields.thread || fields.post || fields.type) } } };
  const byLanguage = new Map();
  for (const d of devices.docs) {
    if (d.id === not) continue;
    const stored = d.get('lang');
    const lang = !stored ? 'pl' : TEXT[stored] ? stored : 'en';
    byLanguage.set(lang, [...(byLanguage.get(lang) ?? []), d.id]);
  }
  for (const [lang, tokens] of byLanguage) {
    const t = translator(lang);
    const words = push(t);
    // The words somebody wrote stay off the lock screen for those who want that.
    const { title, body } = wanted?.preview === false && fields.text && words.body === fields.text ? { ...words, body: t('hidden') } : words;
    const result = await getMessaging().sendEachForMulticast({ tokens, notification: { title, body }, data, apns });
    // Forget tokens that are no longer valid.
    await Promise.all(result.responses.map((r, i) =>
      !r.success && /registration-token-not-registered|invalid-registration-token/.test(r.error?.code ?? '')
        ? db.doc(`users/${uid}/devices/${tokens[i]}`).delete() : null));
  }
}

async function handleOf(uid) {
  const snap = await db.doc(`users/${uid}`).get();
  return snap.exists ? snap.get('handle') : '';
}

// Whether a person may see a post: one for friends stays among the friends of its author.
async function maySee(post, uid) {
  if (uid === post.author) return true;
  // One that is held back while it is looked into (see admin.js) is only its author's.
  return post.audience !== 'held' && (post.audience !== 'friends' || isFriend(post.author, uid));
}

const clip = (text, n = 120) => (text.length > n ? `${text.slice(0, n - 1)}…` : text);

// @handle mentions in a caption or comment: resolves the handles to people (at most 5 per text).
async function mentioned(text) {
  // A full stop that ends the sentence is not part of the name ("Dzięki @ola.").
  const names = [...new Set((text.match(/@[A-Za-z0-9._]{1,30}/g) ?? [])
    .map((m) => m.slice(1).toLowerCase().replace(/\.+$/, '')).filter(Boolean))].slice(0, 5);
  const found = await Promise.all(names.map((name) => db.doc(`handles/${name}`).get()));
  return found.filter((d) => d.exists).map((d) => d.get('uid'));
}

// New message: one notification per conversation that keeps the latest text.
exports.onMessage = onDocumentCreated({ document: 'threads/{thread}/messages/{id}', region }, async (event) => {
  const message = event.data.data();
  const thread = (await db.doc(`threads/${event.params.thread}`).get()).data();
  if (!thread) return;
  const to = thread.members.find((m) => m !== message.from);
  if (!to) return;
  const who = await handleOf(message.from);
  const request = thread.status === 'request';
  await notify(to, `message_${event.params.thread}`, {
    type: request ? 'request' : 'message', from: message.from, thread: event.params.thread,
    text: clip(message.text),
  }, (t) => ({ title: request ? t('request', who) : who || t('someone'), body: clip(message.text) }));
});

// An invitation arrives as an "incoming" edge on the recipient.
exports.onInvite = onDocumentCreated({ document: 'users/{uid}/edges/{other}', region }, async (event) => {
  if (event.data.get('status') !== 'incoming') return;
  const { uid, other } = event.params;
  const who = await handleOf(other);
  await notify(uid, `invite_${other}`, { type: 'invite', from: other, text: '' },
    (t) => ({ title: t('invite'), body: t('inviteBody', who) }));
});

// The inviter's edge goes from "sent" to "friend" when the recipient accepts.
exports.onAccept = onDocumentUpdated({ document: 'users/{uid}/edges/{other}', region }, async (event) => {
  const before = event.data.before.get('status');
  const after = event.data.after.get('status');
  if (before !== 'sent' || after !== 'friend') return;
  const { uid, other } = event.params;
  await Promise.all([introduce(db, uid, other), introduce(db, other, uid)]);
  const who = await handleOf(other);
  await notify(uid, `accepted_${other}`, { type: 'accepted', from: other, text: '' },
    (t) => ({ title: t('accepted'), body: t('acceptedBody', who) }));
});

// The end of a friendship takes both edges away; each takes along what the other one had put up.
exports.onPart = onDocumentDeleted({ document: 'users/{uid}/edges/{other}', region }, async (event) => {
  if (event.data.get('status') === 'friend') await part(db, event.params.uid, event.params.other);
});

exports.onFavourite = onDocumentWritten({ document: 'users/{uid}/close/{other}', region }, async (event) => {
  const { uid, other } = event.params, on = event.data.after.exists;
  if (on !== event.data.before.exists) await pick(db, other, uid, on);
});

// Comments tell the post's author; replies also tell the author of the comment above.
exports.onComment = onDocumentCreated({ document: 'posts/{post}/comments/{id}', region }, async (event) => {
  const comment = event.data.data();
  const post = (await db.doc(`posts/${event.params.post}`).get()).data();
  if (!post) return;
  const who = await handleOf(comment.author);
  const targets = new Map();
  if (post.author !== comment.author) targets.set(post.author, comment.parent ? 'reply' : 'comment');
  if (comment.parent) {
    const parent = (await db.doc(`posts/${event.params.post}/comments/${comment.parent}`).get()).data();
    if (parent && parent.author !== comment.author) targets.set(parent.author, 'reply');
  }
  for (const [uid, type] of targets) {
    if (!await maySee(post, uid)) continue;
    await notify(uid, `${type}_${event.params.id}`, {
      type, from: comment.author, post: event.params.post, text: clip(comment.text),
    }, (t) => ({ title: t(type === 'reply' ? 'reply' : 'comment', who), body: clip(comment.text) }));
  }
  // Tagged people who were not already told above.
  for (const uid of await mentioned(comment.text ?? '')) {
    if (uid === comment.author || targets.has(uid) || !await maySee(post, uid)) continue;
    await notify(uid, `mention_${event.params.id}`, {
      type: 'mention', from: comment.author, post: event.params.post, text: clip(comment.text),
    }, (t) => ({ title: t('mention', who), body: clip(comment.text) }));
  }
});

// Tags in a new post's caption.
exports.onPostMention = onDocumentCreated({ document: 'posts/{post}', region }, async (event) => {
  const post = event.data.data();
  const who = await handleOf(post.author);
  for (const uid of await mentioned(post.caption ?? '')) {
    if (uid === post.author || !await maySee(post, uid)) continue;
    await notify(uid, `mention_${event.params.post}`, {
      type: 'mention', from: post.author, post: event.params.post, text: clip(post.caption),
    }, (t) => ({ title: t('mention', who), body: clip(post.caption) }));
  }
});

// A shared moment: the friend who is asked hears of it at once, because there are only fifteen minutes to answer, and
// the one who asked hears of the answer.
exports.onJointPost = onDocumentCreated({ document: 'posts/{post}', region }, async (event) => {
  const post = event.data.data();
  if (!post.partner && !post.joint) return;
  const who = await handleOf(post.author);
  if (post.partner) {
    await notify(post.partner, `joint_${event.params.post}`, {
      type: 'joint', from: post.author, post: event.params.post, text: '',
    }, (t) => ({ title: t('joint'), body: t('jointBody', who) }));
    return;
  }
  const root = (await db.doc(`posts/${post.joint}`).get()).data();
  if (!root || root.partner !== post.author) return;
  await notify(root.author, `joined_${event.params.post}`, {
    type: 'joined', from: post.author, post: post.joint, text: '',
  }, (t) => ({ title: t('joint'), body: t('joinedBody', who) }));
});

// Somebody answers a post with one of their own: that is how a trend begins, or how one goes on.
exports.onChallenge = onDocumentCreated({ document: 'posts/{post}', region }, async (event) => {
  const post = event.data.data();
  if (!post.challenge) return;
  // From now on it has a place, even without a single heart.
  if (post.score === undefined) await event.data.ref.update({ score: 0 });
  await refreshLeader(db, post.challenge);
  const root = (await db.doc(`posts/${post.challenge}`).get()).data();
  if (!root || root.author === post.author) return;
  const who = await handleOf(post.author);
  await notify(root.author, `challenge_${event.params.post}`, {
    type: 'challenge', from: post.author, post: event.params.post, text: clip(root.caption ?? ''),
  }, (t) => ({ title: t('challenge'), body: t('challengeBody', who) }));
});

// A friend has posted something. It stands in the feed anyway, so there is only the push message.
// Somebody can have thousands of friends, so there is time for all of them.
exports.onFriendPost = onDocumentCreated({ document: 'posts/{post}', region, timeoutSeconds: 300 }, async (event) => {
  const post = event.data.data();
  const friends = await friendsOf(db, post.author);
  if (!friends.length) return;
  await deliver(db, 'post', event.params.post, post, friends);
  const who = await handleOf(post.author);
  // Whoever is answered or tagged hears of the post for that reason.
  const told = new Set(await mentioned(post.caption ?? ''));
  if (post.challenge) told.add((await db.doc(`posts/${post.challenge}`).get()).get('author'));
  const rest = friends.filter((uid) => !told.has(uid));
  for (let i = 0; i < rest.length; i += 100) {
    await Promise.all(rest.slice(i, i + 100).map((uid) => send(uid, { type: 'friendpost', from: post.author, post: event.params.post, text: '' },
      (t) => ({ title: t('friendpost'), body: t('friendpostBody', who) }))
      .catch((error) => console.error('friend post push failed', error.message))));
  }
});

// Hearts and comments move the places of a trend. Whoever loses the first one is told, once per trend until it is read.
exports.onTrendScore = onDocumentUpdated({ document: 'posts/{post}', region }, async (event) => {
  const { before, after } = event.data;
  const same = before.get('score') === after.get('score')
    && before.get('audience') === after.get('audience');
  // backfill.js is at work on this post: it ranks the trends itself at the end, and nobody is to hear of it.
  if (same || after.get('moving')) return;
  const root = after.get('challenge') ?? event.params.post;
  // An ordinary post that nobody has answered.
  if (root === event.params.post && !after.get('trendCount')) return;
  const change = await refreshLeader(db, root);
  // Who lost the place because the post is being looked into is told that instead.
  if (!change?.before || change.before.author === change.leader.author || after.get('audience') === 'held') return;
  const who = await handleOf(change.leader.author);
  await notify(change.before.author, `takeover_${root}`, {
    type: 'takeover', from: change.leader.author, post: change.leader.id, text: clip(change.leader.caption ?? ''),
  }, (t) => ({ title: t('takeover'), body: t('takeoverBody', who) }));
});

// A heart is given or taken back (see hearts.js). One notification per person and post; of a post with very many hearts the
// author hears now and then, not every time.
exports.onHeart = onDocumentWritten({ document: 'posts/{post}/likes/{uid}', region }, async (event) => {
  const { post, uid } = event.params;
  // An old heart moved here by backfill.js, which also counts it. Its author was told long ago.
  if (event.data.after.get('moved') && !event.data.before.exists) return;
  await refreshHearts(db, post);
  if (event.data.before.exists || !event.data.after.exists) return;
  const about = await db.doc(`posts/${post}`).get();
  if (!about.exists || about.get('author') === uid || !due(about.get('likeCount') ?? 0)) return;
  const who = await handleOf(uid);
  await notify(about.get('author'), `like_${post}_${uid}`, { type: 'like', from: uid, post, text: '' },
    (t) => ({ title: t('like'), body: t('likeBody', who) }));
});

// A post that is deleted takes its hearts and comments along, and its trend is worked out anew.
exports.onPostGone = onDocumentDeleted({ document: 'posts/{post}', region }, async (event) => {
  await db.recursiveDelete(event.data.ref);
  await recall(db, event.params.post, event.data.get('author'));
  const root = event.data.get('challenge');
  if (root) await refreshLeader(db, root);
});

// Tag counters: tags/{tag} = { name, count } is the number of captions and comments that use the tag (once each).
// A tag is an invisible mark (U+2063; the earlier visible raised seven U+2077 still counts) followed by letters, digits
// or "_" (the app puts the mark in by a button, so an ordinary "7" never makes one). Same rule as Tags.swift.
const { tagsIn } = require('./tags');
async function bumpTags(tags, delta) {
  await Promise.all(tags.map((tag) => push(db.doc(`tags/${tag}`), 'count', delta, { name: tag })));
}
// The list of tags is public: what is written under a post for friends does not get onto it.
const publicTags = (post) => (['friends', 'held'].includes(post.get('audience')) ? [] : tagsIn(post.get('caption')));
async function commentTags(event) {
  const tags = tagsIn(event.data.get('text'));
  if (!tags.length) return tags;
  const post = await db.doc(`posts/${event.params.post}`).get();
  return post.exists && !['friends', 'held'].includes(post.get('audience')) ? tags : [];
}
exports.onTagPost = onDocumentCreated({ document: 'posts/{post}', region }, async (event) => {
  const tags = publicTags(event.data);
  // The page of a tag asks for the posts by this field.
  if (tags.length) await event.data.ref.update({ tags });
  await bumpTags(tags, 1);
});
exports.onTagPostEdit = onDocumentUpdated({ document: 'posts/{post}', region }, async (event) => {
  const before = publicTags(event.data.before);
  const after = publicTags(event.data.after);
  if (before.length !== after.length || after.some((tag) => !before.includes(tag))) await event.data.after.ref.update({ tags: after });
  await bumpTags(after.filter((tag) => !before.includes(tag)), 1);
  await bumpTags(before.filter((tag) => !after.includes(tag)), -1);
});
exports.onTagPostDelete = onDocumentDeleted({ document: 'posts/{post}', region }, async (event) => {
  await bumpTags(publicTags(event.data), -1);
});
exports.onTagComment = onDocumentCreated({ document: 'posts/{post}/comments/{id}', region }, async (event) => {
  await bumpTags(await commentTags(event), 1);
});
exports.onTagCommentDelete = onDocumentDeleted({ document: 'posts/{post}/comments/{id}', region }, async (event) => {
  await bumpTags(await commentTags(event), -1);
});

// The talk of a post is written onto the post itself (see preview.js), so a card of the feed shows a few comments at
// once. A new or deleted comment brings it up to date; a heart only changes a number, which costs far less.
exports.onCommentPreview = onDocumentWritten({ document: 'posts/{post}/comments/{id}', region }, async (event) => {
  const { before, after } = event.data;
  if (!before.exists || !after.exists) return refreshCommentPreview(db, event.params.post, !after.exists);
  if (total(before.data()) !== total(after.data())) await heartsMoved(db, event.params.post, event.params.id, after.data());
});
exports.onCommentHeart = onDocumentWritten({ document: 'posts/{post}/commentLikes/{uid}', region }, async (event) => {
  await countCommentHearts(db, event.params.post, event.data.before.data(), event.data.after.data());
});

// Sounds people add: how often each is used, hiding those that several people report, and the file of a deleted one.
exports.onSoundUsed = onDocumentCreated({ document: 'posts/{post}', region }, (event) => sounds.countUse(db, event.data.data(), 1));
exports.onSoundUnused = onDocumentDeleted({ document: 'posts/{post}', region }, (event) => sounds.countUse(db, event.data.data(), -1));
exports.onSoundReport = onDocumentCreated({ document: 'reports/{id}', region }, (event) => sounds.weighReports(db, event.data.data()));
exports.onSoundDelete = onDocumentDeleted({ document: 'sounds/{id}', region }, async (event) => {
  await getStorage().bucket().file(sounds.file(event.data.get('author'), event.params.id)).delete({ ignoreNotFound: true });
});

// A stamp on a neighbouring frame (only friends can leave one): the author of the post is told once per stamp.
const SYMBOLS = { eyes: '👀', laugh: '😂', really: '🤨', fire: '🔥', heart: '❤️' };
const FRAMES = { m2: '−2', m1: '−1', p1: '+1', p2: '+2' };
exports.onFrameStamp = onDocumentCreated({ document: 'posts/{post}/frameReactions/{id}', region }, async (event) => {
  const stamp = event.data.data();
  const post = (await db.doc(`posts/${event.params.post}`).get()).data();
  if (!post || post.author === stamp.author) return;
  const who = await handleOf(stamp.author);
  const text = `${SYMBOLS[stamp.stamp] ?? ''} ${FRAMES[stamp.frame] ?? ''}`.trim();
  await notify(post.author, `stamp_${event.params.id}`, {
    type: 'stamp', from: stamp.author, post: event.params.post, text,
  }, (t) => ({ title: t('stamp'), body: `${t('stampBody', who)} ${text}` }));
});

// Account deletion, called by the app. It removes everything the person owns and then the sign-in itself,
// so no recent-login step is needed on the device.
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getAuth } = require('firebase-admin/auth');
const { getStorage } = require('firebase-admin/storage');

// Drops last a day. The rules close them to the minute; this takes them away for good, together with their files,
// whenever anybody drops or posts something.
async function sweepDrops() {
  const old = await db.collection('drops').where('published', '<=', Timestamp.fromMillis(Date.now() - 24 * 3600 * 1000)).limit(100).get();
  for (const drop of old.docs) await drop.ref.delete();
}
exports.onDropCreated = onDocumentCreated({ document: 'drops/{drop}', region }, async (event) => {
  await deliver(db, 'drop', event.params.drop, event.data.data());
  await sweepDrops();
});
exports.onDropSweep = onDocumentCreated({ document: 'posts/{post}', region }, sweepDrops);

// The badge of a verified account. See verify.js.
const verify = require('./verify');
const live = verify.photo(() => getStorage().bucket());
exports.onVerifySweep = onDocumentCreated({ document: 'posts/{post}', region }, () => verify.sweep(db, notify));
exports.onProfile = onDocumentCreated({ document: 'users/{uid}', region }, (event) => verify.born(db, event.params.uid));
exports.onProfileGone = onDocumentDeleted({ document: 'users/{uid}', region }, (event) => verify.gone(db, event.params.uid, live));
exports.onDropDeleted = onDocumentDeleted({ document: 'drops/{drop}', region }, async (event) => {
  await db.recursiveDelete(event.data.ref);
  await recall(db, event.params.drop, event.data.get('author'));
  await getStorage().bucket().deleteFiles({ prefix: `drops/${event.data.get('author')}/${event.params.drop}/` });
});

exports.deleteAccount = onCall({ region }, async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Zaloguj się, aby usunąć konto.');
  const profile = db.doc(`users/${uid}`);
  const handle = (await profile.get()).get('handle');

  // Posts with their comments, and the photo files.
  const posts = await db.collection('posts').where('author', '==', uid).get();
  for (const post of posts.docs) await db.recursiveDelete(post.ref);
  const drops = await db.collection('drops').where('author', '==', uid).get();
  for (const drop of drops.docs) await db.recursiveDelete(drop.ref);
  const own = await db.collection('sounds').where('author', '==', uid).get();
  for (const sound of own.docs) await sound.ref.delete();
  await db.doc(`soundQuota/${uid}`).delete();
  // Best effort, but never silent: files left behind have to be visible in the logs.
  for (const prefix of [`media/${uid}/`, `drops/${uid}/`, `avatars/${uid}/`, `sounds/${uid}/`]) {
    await getStorage().bucket().deleteFiles({ prefix }).catch((error) => console.error('file cleanup failed', prefix, error.message));
  }

  // Comments left under other people's posts (needs the collection group index on "author").
  try {
    const comments = await db.collectionGroup('comments').where('author', '==', uid).get();
    for (const comment of comments.docs) await comment.ref.delete();
  } catch (error) { console.warn('comment cleanup skipped', error.code); }

  // Stamps left on frames of other people's posts (same collection group index note as above).
  try {
    const stamps = await db.collectionGroup('frameReactions').where('author', '==', uid).get();
    for (const stamp of stamps.docs) await stamp.ref.delete();
  } catch (error) { console.warn('stamp cleanup skipped', error.code); }

  // Likes on other posts.
  const liked = await db.collectionGroup('likes').where('uid', '==', uid).get();
  for (const like of liked.docs) await like.ref.delete();
  const lists = await db.collectionGroup('commentLikes').where('uid', '==', uid).get();
  for (const list of lists.docs) await list.ref.delete();

  // Mirrored edges, conversations, then the profile with its sub-collections and the handle.
  const edges = await profile.collection('edges').get();
  for (const edge of edges.docs) await db.doc(`users/${edge.id}/edges/${uid}`).delete();
  const threads = await db.collection('threads').where('members', 'array-contains', uid).get();
  for (const thread of threads.docs) await db.recursiveDelete(thread.ref);
  await db.recursiveDelete(profile);
  if (handle) await db.doc(`handles/${handle}`).delete();
  await getAuth().deleteUser(uid);
  await passkeys.forget(db, uid);
  return { deleted: true };
});

// Passkeys, see passkeys.js. The account it runs as is the one that may sign tokens ("Service Account Token Creator").
let passkey;
exports.passkey = onCall({ region, maxInstances: 20, serviceAccount: 'firebase-adminsdk-fbsvc@' }, (request) => {
  passkey ??= passkeys.make({ db, auth: getAuth(), told: (uid, to) => require('./mail').tell(db, uid, to, 'passkey') });
  return passkey(request.auth, request.data);
});

// Back office for whostrendy.com/admin (reports, support requests, accounts). See admin.js.
const { onRequest } = require('firebase-functions/v2/https');
exports.admin = onRequest({ region }, (req, res) => require('./admin').handle(req, res, { notify }));

// The sign in our mail, new passwords, word of sign-ins and the contact form. See account.js.
let account;
exports.account = onCall({ region, maxInstances: 20, serviceAccount: 'firebase-adminsdk-fbsvc@' }, (request) => {
  account ??= require('./account').make({ db, auth: getAuth(), notify, live });
  return account(request.auth, request.data, request.rawRequest);
});
