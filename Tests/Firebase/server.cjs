// Runs in the emulator: what the Cloud Functions work out about hearts, comments and trends.
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { refreshHearts } = require('./functions/hearts');
const { refreshCommentPreview } = require('./functions/preview');
const { refreshLeader } = require('./functions/trends');
const { deliver, recall, introduce, part } = require('./functions/home');

initializeApp({ projectId: 'demo-server' });
const db = getFirestore();
const post = (id, author, at, extra = {}) => db.doc(`posts/${id}`).set({ author, audience: 'all', published: Timestamp.fromMillis(at), score: 0, ...extra });
const like = (id, uid) => db.doc(`posts/${id}/likes/${uid}`).set({ uid, at: Timestamp.now() });

(async () => {
  await post('root', 'ann', 1);
  await post('second', 'bob', 2, { challenge: 'root' });
  await post('third', 'cat', 3, { challenge: 'root' });
  await post('closed', 'dan', 4, { challenge: 'root', audience: 'friends', score: 99 });
  assert.equal(await refreshLeader(db, 'root'), null);
  assert.equal((await db.doc('posts/root').get()).get('trendCount'), 3);

  // The author's own heart shows, but does not count for the place.
  await Promise.all([like('third', 'cat'), like('third', 'ann'), like('third', 'bob')]);
  await refreshHearts(db, 'third');
  let third = await db.doc('posts/third').get();
  assert.deepEqual([third.get('likeCount'), third.get('selfLiked'), third.get('score')], [3, true, 2]);
  for (const author of ['ann', 'ann', 'cat']) await third.ref.collection('comments').add({ author, text: 'x', created: Timestamp.now() });
  await refreshCommentPreview(db, 'third');
  third = await third.ref.get();
  assert.deepEqual([third.get('commentCount'), third.get('talkers'), third.get('score')], [3, 1, 3]);

  const change = await refreshLeader(db, 'root');
  assert.equal(change.leader.id, 'third');
  assert.equal(change.before.id, 'root');
  assert.equal((await db.doc('posts/root').get()).get('trendLeader'), 'third');

  await third.ref.delete();
  assert.equal((await refreshLeader(db, 'root')).leader.id, 'root');
  await db.doc('posts/second').delete();
  await refreshLeader(db, 'root');
  assert.equal((await db.doc('posts/root').get()).get('trendCount'), 0);
  // What friends have put up.
  const now = Timestamp.now();
  const home = async (uid) => (await db.collection(`users/${uid}/home`).orderBy('at', 'desc').get()).docs.map((row) => `${row.get('kind')} ${row.id}`).sort();
  for (const [a, b, status] of [['ann', 'bob', 'friend'], ['bob', 'ann', 'friend'], ['ann', 'cat', 'sent']]) await db.doc(`users/${a}/edges/${b}`).set({ status });
  await deliver(db, 'post', 'new', { author: 'ann', published: now });
  assert.deepEqual(await home('bob'), ['post new']);
  assert.deepEqual(await home('cat'), []);
  await recall(db, 'new', 'ann');
  assert.deepEqual(await home('bob'), []);
  await db.doc('drops/fresh').set({ author: 'ann', published: now });
  await db.doc('drops/stale').set({ author: 'ann', published: Timestamp.fromMillis(Date.now() - 25 * 3600 * 1000) });
  await introduce(db, 'bob', 'ann');
  assert.deepEqual(await home('bob'), ['drop fresh', 'post root']);
  assert.ok((await db.doc('users/bob/home/fresh').get()).get('gone').toMillis() - now.toMillis() <= 24 * 3600 * 1000);
  await part(db, 'bob', 'ann');
  assert.deepEqual(await home('bob'), []);
  // Advertisements.
  const ads = require('./functions/ads');
  assert.deepEqual(await ads.settings(db), { on: false, every: 10 });
  assert.deepEqual(await ads.set(db, { on: true, every: 1 }, 'admin'), { on: true, every: 4 });
  assert.deepEqual(await ads.settings(db), { on: true, every: 4 });
  for (const link of ['http://a.b', 'javascript:alert(1)', 'https://me:pw@a.b', '']) assert.equal(typeof ads.read({ title: 'A', link }), 'string');
  assert.equal(ads.read({ title: ' A  b ', link: 'https://a.b/c' }).title, 'A b');
  assert.equal(ads.picture('data:image/jpeg;base64,AAAA'), null);
  await db.doc('ads/one').set({ title: 'A', text: '', link: 'https://a.b', button: '', active: true, created: Timestamp.now() });
  await Promise.all(['ann', 'bob'].map((uid) => db.doc(`ads/one/views/${uid}`).set({ at: Timestamp.now() })));
  const [one] = await ads.list(db);
  assert.deepEqual([one.views, one.taps, one.active], [2, 0, true]);
  console.log('server numbers passed');
  process.exit(0);
})().catch((error) => { console.error(error); process.exit(1); });
