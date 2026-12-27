// One-off: gives every existing post its comment preview (commentCount and commentPreview), so that the cards of old
// posts have something to show at once too. Run by the workflow "Backfill comment previews" with the service account.
const { initializeApp } = require('firebase-admin/app');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');
const { refreshCommentPreview } = require('./preview');
const { refreshHearts } = require('./hearts');
const { refreshLeader } = require('./trends');
const { tagsIn } = require('./tags');
const { introduce } = require('./home');

initializeApp({ projectId: process.env.FIREBASE_PROJECT_ID });
const db = getFirestore();

(async () => {
  const posts = await db.collection('posts').select('audience', 'caption', 'tags', 'likedBy', 'published', 'challenge').get();
  let done = 0;
  let opened = 0;
  for (const post of posts.docs) {
    // From before private accounts: those posts are for everybody. The app asks for them by this field.
    if (post.get('audience') === undefined) {
      await post.ref.update({ audience: 'all' });
      opened += 1;
    }
    const tags = post.get('audience') === 'friends' ? [] : tagsIn(post.get('caption'));
    if (tags.length && post.get('tags') === undefined) await post.ref.update({ tags });
    // Hearts used to be a list on the post itself. The marks keep the functions from telling anybody about the move.
    await post.ref.update({ moving: true });
    const hearts = [...new Set(post.get('likedBy') ?? [])];
    for (let i = 0; i < hearts.length; i += 400) {
      const batch = db.batch();
      for (const uid of hearts.slice(i, i + 400)) {
        batch.set(post.ref.collection('likes').doc(uid), { uid, at: post.get('published'), moved: true });
      }
      await batch.commit();
    }
    if ((post.get('likedBy') ?? []).length) await post.ref.update({ likedBy: [] });
    await refreshHearts(db, post.id, true);
    if (await refreshCommentPreview(db, post.id, true)) done += 1;
  }
  for (const post of posts.docs) await post.ref.update({ moving: FieldValue.delete() });
  for (const root of new Set(posts.docs.map((post) => post.get('challenge')).filter(Boolean))) await refreshLeader(db, root);
  // What friends have put up, for friendships from before functions/home.js.
  for (const person of (await db.collection('users').select().get()).docs) {
    const friends = await person.ref.collection('edges').where('status', '==', 'friend').select().get();
    await Promise.all(friends.docs.map((edge) => introduce(db, person.id, edge.id)));
  }
  console.log(`Comment previews written for ${done} of ${posts.size} posts. Marked as public: ${opened}.`);
})().catch((error) => { console.error(error.message); process.exit(1); });
