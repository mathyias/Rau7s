// The place in a trend. The app works it out in the same way (Post.score and Post.ranks in Library.swift): every other
// person counts once for a heart and once for writing something; of two equal posts the older one stands first.
const score = (post) => new Set((post.likedBy ?? []).filter((uid) => uid !== post.author)).size + (post.talkers ?? 0);
const age = (post) => post.published?.toMillis?.() ?? Number.MAX_SAFE_INTEGER;
const rank = (posts) => [...posts].sort((a, b) => score(b) - score(a) || age(a) - age(b) || (a.id < b.id ? -1 : 1));

// Writes the leader onto the first post of the trend. Returns the leader before and the one now when they differ.
async function refreshLeader(db, rootId) {
  const root = db.doc(`posts/${rootId}`);
  return db.runTransaction(async (tx) => {
    const first = await tx.get(root);
    // What only friends may see takes no part in a public trend.
    if (!first.exists || first.get('audience') === 'friends') return null;
    const answers = await tx.get(db.collection('posts').where('challenge', '==', rootId));
    if (!answers.size) return null;
    const posts = [first, ...answers.docs.filter((doc) => doc.get('audience') !== 'friends')].map((doc) => ({ id: doc.id, ...doc.data() }));
    const [leader] = rank(posts);
    const before = first.get('trendLeader') ?? rootId;
    if (leader.id === before) return null;
    tx.update(root, { trendLeader: leader.id });
    return { leader, before: posts.find((post) => post.id === before) ?? null };
  });
}

module.exports = { score, rank, refreshLeader };
