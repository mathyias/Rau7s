// Runs in the emulator: what the Cloud Functions work out about hearts, comments and trends.
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { refreshHearts } = require('./functions/hearts');
const { refreshCommentPreview } = require('./functions/preview');
const { refreshLeader } = require('./functions/trends');
const { deliver, recall, introduce, pick, part } = require('./functions/home');

initializeApp({ projectId: 'demo-server' });
const db = getFirestore();
const post = (id, author, at, extra = {}) => db.doc(`posts/${id}`).set({ author, audience: 'all', published: Timestamp.fromMillis(at), score: 0, ...extra });
const like = (id, uid) => db.doc(`posts/${id}/likes/${uid}`).set({ uid, at: Timestamp.now() });

(async () => {
  // Numbers that everybody pushes at once: few writes when they are high, and still right on average.
  const tally = require('./functions/tally');
  let number = 0, writes = 0;
  for (let i = 0; i < 100000; i += 1) { const more = tally.share(number); number += more; writes += more ? 1 : 0; }
  assert.ok(Math.abs(number - 100000) < 40000 && writes < 4000, `${number} ${writes}`);
  for (let i = 0; i < 3; i += 1) await tally.push(db.doc('tags/sun'), 'count', 1, { name: 'sun' });
  await tally.push(db.doc('tags/sun'), 'count', -1, { name: 'sun' });
  assert.deepEqual((await db.doc('tags/sun').get()).data(), { name: 'sun', count: 2 });

  // A post that takes off, and somebody with a thousand friends.
  const { due } = require('./functions/hearts');
  assert.ok(due(199, 0.99) && !due(20000, 0.5) && due(20000, 0.001));
  await post('viral', 'zoe', 5);
  const crowd = Array.from({ length: 1000 }, (_, i) => `fan${i}`);
  const timed = async (name, work) => { const from = Date.now(); await work(); console.log(`${name}: ${Date.now() - from} ms`); };
  for (let i = 0; i < crowd.length; i += 250) {
    const batch = db.batch();
    for (const uid of crowd.slice(i, i + 250)) {
      batch.set(db.doc(`posts/viral/likes/${uid}`), { uid, at: Timestamp.now() });
      batch.set(db.doc(`users/zoe/edges/${uid}`), { status: 'friend' });
    }
    await batch.commit();
  }
  await timed('40 counts of 1000 hearts at once', () => Promise.all(Array.from({ length: 40 }, () => refreshHearts(db, 'viral', true))));
  assert.equal((await db.doc('posts/viral').get()).get('likeCount'), 1000);
  await timed('a post laid out for 1000 friends', () => deliver(db, 'post', 'viral', { author: 'zoe', published: Timestamp.now() }));
  assert.equal((await db.collectionGroup('home').where('author', '==', 'zoe').count().get()).data().count, 1000);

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
  // Hearts under comments.
  const { countCommentHearts, heartsMoved } = require('./functions/commenthearts');
  await post('talk', 'gus', 1);
  const key = (n) => `A343A66A-CDFF-4F86-9502-D7EE9C302F0${n}`;
  const said = (n) => db.doc(`posts/talk/comments/${key(n)}`);
  for (let n = 1; n <= 5; n += 1) await said(n).set({ author: 'bob', text: `${n}`, created: Timestamp.fromMillis(n), likedBy: n === 2 ? ['old'] : [] });
  await countCommentHearts(db, 'talk', undefined, { ids: [key(1), key(2), key(9), '../x'] });
  await countCommentHearts(db, 'talk', undefined, { ids: [key(1)] });
  await countCommentHearts(db, 'talk', { ids: [key(1), key(2)] }, { ids: [key(2)] });
  assert.deepEqual(await Promise.all([1, 2, 9].map(async (n) => (await said(n).get()).data()?.likeCount)), [1, 1, undefined]);
  await refreshCommentPreview(db, 'talk');
  const preview = async () => (await db.doc('posts/talk').get()).get('commentPreview').map((row) => `${row.text}:${row.likes}`).sort();
  assert.deepEqual(await preview(), ['1:1', '2:2', '4:0', '5:0']);
  await said(5).update({ likeCount: 3 });
  await heartsMoved(db, 'talk', key(5), (await said(5).get()).data());
  assert.deepEqual(await preview(), ['1:1', '2:2', '4:0', '5:3']);
  await said(3).update({ likeCount: 9 });
  await heartsMoved(db, 'talk', key(3), (await said(3).get()).data());
  assert.deepEqual(await preview(), ['3:9', '4:0', '5:3']);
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
  // A Drop for favourites reaches only them, and goes again with the choice.
  await db.doc('drops/near').set({ author: 'ann', published: now, audience: 'close' });
  await deliver(db, 'drop', 'near', (await db.doc('drops/near').get()).data());
  assert.deepEqual(await home('bob'), ['drop fresh', 'post root']);
  await db.doc('users/ann/close/bob').set({ created: now });
  await pick(db, 'bob', 'ann', true);
  assert.deepEqual(await home('bob'), ['drop fresh', 'drop near', 'post root']);
  await pick(db, 'bob', 'ann', false);
  assert.deepEqual(await home('bob'), ['drop fresh', 'post root']);
  await deliver(db, 'drop', 'near', (await db.doc('drops/near').get()).data());
  assert.deepEqual(await home('bob'), ['drop fresh', 'drop near', 'post root']);
  const { hold, letGo } = require('./functions/hold');
  await hold(db, 'near');
  await letGo(db, 'near', 'none');
  assert.equal((await db.doc('drops/near').get()).get('audience'), 'close');
  await db.doc('users/bob/close/ann').set({ created: now });
  await part(db, 'bob', 'ann');
  assert.deepEqual(await home('bob'), []);
  assert.equal((await db.doc('users/bob/close/ann').get()).exists, false);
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
