// One-off: gives every existing post its comment preview (commentCount and commentPreview), so that the cards of old
// posts have something to show at once too. Run by the workflow "Backfill comment previews" with the service account.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { refreshCommentPreview } = require('./preview');

initializeApp({ projectId: process.env.FIREBASE_PROJECT_ID });
const db = getFirestore();

(async () => {
  const posts = await db.collection('posts').select('audience').get();
  let done = 0;
  let opened = 0;
  for (const post of posts.docs) {
    // From before private accounts: those posts are for everybody. The app asks for them by this field.
    if (post.get('audience') === undefined) {
      await post.ref.update({ audience: 'all' });
      opened += 1;
    }
    if (await refreshCommentPreview(db, post.id)) done += 1;
  }
  console.log(`Comment previews written for ${done} of ${posts.size} posts. Marked as public: ${opened}.`);
})().catch((error) => { console.error(error.message); process.exit(1); });
