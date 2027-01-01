// A post or a Drop is held back while a hard case is looked into: only its author sees it, and cannot open it to others
// until it is let go. Then it is again for whom it was, unless the account has been closed meanwhile.
const { FieldValue } = require('firebase-admin/firestore');
const { deliver, recall } = require('./home');

async function hold(db, id) {
  for (const name of ['posts', 'drops']) {
    const ref = db.doc(`${name}/${id}`), doc = await ref.get();
    if (!doc.exists) continue;
    if (doc.get('audience') !== 'held') {
      await ref.update({ audience: 'held', heldFrom: doc.get('audience') ?? 'all' });
      await recall(db, id, doc.get('author'));
    }
    return doc.get('author');
  }
  return null;
}

/** Lets it go unless another report still holds it. Returns the author when it can be seen again. */
async function letGo(db, id, report) {
  const others = await db.collection('reports').where('post', '==', id).get();
  if (others.docs.some((r) => r.id !== report && r.get('status') === 'held')) return null;
  for (const name of ['posts', 'drops']) {
    const ref = db.doc(`${name}/${id}`), doc = await ref.get();
    if (!doc.exists || doc.get('audience') !== 'held') continue;
    const closed = (await db.doc(`users/${doc.get('author')}`).get()).get('private') === true;
    const from = doc.get('heldFrom') ?? 'all';
    // One for favourites must not come back open to more people.
    const audience = from !== 'close' && (closed || name === 'drops') ? 'friends' : from;
    await ref.update({ audience, heldFrom: FieldValue.delete() });
    await deliver(db, name === 'posts' ? 'post' : 'drop', id, { ...doc.data(), audience });
    return doc.get('author');
  }
  return null;
}

module.exports = { hold, letGo };
