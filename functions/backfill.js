// One-off: gives every existing post its comment preview (commentCount and commentPreview), so that the cards of old
// posts have something to show at once too. Run by the workflow "Backfill comment previews" with the service account.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { refreshCommentPreview } = require('./preview');
const { tagsIn } = require('./tags');

initializeApp({ projectId: process.env.FIREBASE_PROJECT_ID });
const db = getFirestore();

(async () => {
  const posts = await db.collection('posts').select('audience', 'caption', 'tags').get();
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
    if (await refreshCommentPreview(db, post.id)) done += 1;
  }
  console.log(`Comment previews written for ${done} of ${posts.size} posts. Marked as public: ${opened}.`);
})().catch((error) => { console.error(error.message); process.exit(1); });
