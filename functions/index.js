// RAU7S Cloud Functions (2nd gen). They turn activity into notification documents under
// users/{uid}/notifications, which the app lists, and send a push message to every device
// stored under users/{uid}/devices (none until the app registers for push).
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { onDocumentCreated, onDocumentUpdated } = require('firebase-functions/v2/firestore');

initializeApp();
const db = getFirestore();
const region = 'europe-west1';

async function notify(uid, id, fields, push) {
  const ref = db.doc(`users/${uid}/notifications/${id}`);
  await ref.set({ ...fields, read: false, created: FieldValue.serverTimestamp() });
  if (!push) return;
  const devices = await db.collection(`users/${uid}/devices`).get();
  const tokens = devices.docs.map((d) => d.id);
  if (!tokens.length) return;
  const result = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title: push.title, body: push.body },
    data: { type: fields.type },
  });
  // Forget tokens that are no longer valid.
  await Promise.all(result.responses.map((r, i) =>
    !r.success && /registration-token-not-registered|invalid-registration-token/.test(r.error?.code ?? '')
      ? db.doc(`users/${uid}/devices/${tokens[i]}`).delete() : null));
}

async function handleOf(uid) {
  const snap = await db.doc(`users/${uid}`).get();
  return snap.exists ? `@${snap.get('handle')}` : 'Ktoś';
}

const clip = (text, n = 120) => (text.length > n ? `${text.slice(0, n - 1)}…` : text);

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
  }, { title: request ? `Prośba o rozmowę od ${who}` : who, body: clip(message.text) });
});

// An invitation arrives as an "incoming" edge on the recipient.
exports.onInvite = onDocumentCreated({ document: 'users/{uid}/edges/{other}', region }, async (event) => {
  if (event.data.get('status') !== 'incoming') return;
  const { uid, other } = event.params;
  const who = await handleOf(other);
  await notify(uid, `invite_${other}`, { type: 'invite', from: other, text: '' },
    { title: 'Nowe zaproszenie', body: `${who} zaprasza Cię do znajomych` });
});

// The inviter's edge goes from "sent" to "friend" when the recipient accepts.
exports.onAccept = onDocumentUpdated({ document: 'users/{uid}/edges/{other}', region }, async (event) => {
  const before = event.data.before.get('status');
  const after = event.data.after.get('status');
  if (before !== 'sent' || after !== 'friend') return;
  const { uid, other } = event.params;
  const who = await handleOf(other);
  await notify(uid, `accepted_${other}`, { type: 'accepted', from: other, text: '' },
    { title: 'Zaproszenie przyjęte', body: `${who} jest już Twoim znajomym` });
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
    await notify(uid, `${type}_${event.params.id}`, {
      type, from: comment.author, post: event.params.post, text: clip(comment.text),
    }, { title: type === 'reply' ? `${who} odpowiedział(a)` : `${who} skomentował(a)`, body: clip(comment.text) });
  }
});

// New likes: one notification per person and post.
exports.onLike = onDocumentUpdated({ document: 'posts/{post}', region }, async (event) => {
  const before = new Set(event.data.before.get('likedBy') ?? []);
  const author = event.data.after.get('author');
  for (const uid of event.data.after.get('likedBy') ?? []) {
    if (before.has(uid) || uid === author) continue;
    const who = await handleOf(uid);
    await notify(author, `like_${event.params.post}_${uid}`, {
      type: 'like', from: uid, post: event.params.post, text: '',
    }, { title: 'Nowe polubienie', body: `${who} polubił(a) Twoje zdjęcie` });
  }
});
