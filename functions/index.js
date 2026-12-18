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
    // The app opens the matching place from these ids when the notification is tapped.
    data: Object.fromEntries(['type', 'from', 'thread', 'post']
      .filter((key) => fields[key]).map((key) => [key, String(fields[key])])),
    apns: { payload: { aps: { sound: 'default', 'thread-id': String(fields.thread || fields.post || fields.type) } } },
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

// @handle mentions in a caption or comment: resolves the handles to people (at most 5 per text).
async function mentioned(text) {
  const names = [...new Set((text.match(/@[A-Za-z0-9._]{1,30}/g) ?? []).map((m) => m.slice(1).toLowerCase()))].slice(0, 5);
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
  // Tagged people who were not already told above.
  for (const uid of await mentioned(comment.text ?? '')) {
    if (uid === comment.author || targets.has(uid)) continue;
    await notify(uid, `mention_${event.params.id}`, {
      type: 'mention', from: comment.author, post: event.params.post, text: clip(comment.text),
    }, { title: `${who} oznaczył(a) Cię`, body: clip(comment.text) });
  }
});

// Tags in a new post's caption.
exports.onPostMention = onDocumentCreated({ document: 'posts/{post}', region }, async (event) => {
  const post = event.data.data();
  const who = await handleOf(post.author);
  for (const uid of await mentioned(post.caption ?? '')) {
    if (uid === post.author) continue;
    await notify(uid, `mention_${event.params.post}`, {
      type: 'mention', from: post.author, post: event.params.post, text: clip(post.caption),
    }, { title: `${who} oznaczył(a) Cię`, body: clip(post.caption) });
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

// Account deletion, called by the app. It removes everything the person owns and then the sign-in itself,
// so no recent-login step is needed on the device.
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getAuth } = require('firebase-admin/auth');
const { getStorage } = require('firebase-admin/storage');

exports.deleteAccount = onCall({ region }, async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Zaloguj się, aby usunąć konto.');
  const profile = db.doc(`users/${uid}`);
  const handle = (await profile.get()).get('handle');

  // Posts with their comments, and the photo files.
  const posts = await db.collection('posts').where('author', '==', uid).get();
  for (const post of posts.docs) await db.recursiveDelete(post.ref);
  await getStorage().bucket().deleteFiles({ prefix: `media/${uid}/` }).catch(() => {});

  // Comments left under other people's posts (needs the collection group index on "author").
  try {
    const comments = await db.collectionGroup('comments').where('author', '==', uid).get();
    for (const comment of comments.docs) await comment.ref.delete();
  } catch (error) { console.warn('comment cleanup skipped', error.code); }

  // Likes on other posts.
  const liked = await db.collection('posts').where('likedBy', 'array-contains', uid).get();
  for (const post of liked.docs) await post.ref.update({ likedBy: FieldValue.arrayRemove(uid) });

  // Mirrored edges, conversations, then the profile with its sub-collections and the handle.
  const edges = await profile.collection('edges').get();
  for (const edge of edges.docs) await db.doc(`users/${edge.id}/edges/${uid}`).delete();
  const threads = await db.collection('threads').where('members', 'array-contains', uid).get();
  for (const thread of threads.docs) await db.recursiveDelete(thread.ref);
  await db.recursiveDelete(profile);
  if (handle) await db.doc(`handles/${handle}`).delete();
  await getAuth().deleteUser(uid);
  return { deleted: true };
});

// Back office for rau7s.com/admin (reports, support requests, accounts). See admin.js.
const { onRequest } = require('firebase-functions/v2/https');
exports.admin = onRequest({ region }, (req, res) => require('./admin').handle(req, res));
