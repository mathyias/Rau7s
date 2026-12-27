// Sounds that people add themselves: sounds/{id} in Firestore (see firestore.rules), the recording in Storage under
// sounds/{owner}/{id}.m4a. The app only adds and deletes the document; the rest is kept in order here.
const { FieldValue } = require('firebase-admin/firestore');
const { share } = require('./tally');

// How many different people have to report a sound before it is hidden until a moderator has listened to it.
const REPORTS_TO_HIDE = 3;

const NOT_FOUND = 5;

// How many posts use a sound. Those of its own author do not count, so nobody pushes a sound up alone.
async function countUse(db, post, delta) {
  const music = post?.music;
  if (!music?.owner || !music.song || music.owner === post.author) return;
  const ref = db.doc(`sounds/${music.song}`);
  const count = share((await ref.get()).get('uses') ?? 0);
  if (count) await ref.update({ uses: FieldValue.increment(delta * count) }).catch((error) => {
    if (error.code !== NOT_FOUND) throw error; // The sound can be gone while posts still name it.
  });
}

async function weighReports(db, report) {
  if (!report?.sound) return;
  const all = await db.collection('reports').where('sound', '==', report.sound).get();
  const people = new Set(all.docs.filter((row) => row.get('status') !== 'dismissed').map((row) => row.get('reporter')));
  if (people.size < REPORTS_TO_HIDE) return;
  await db.doc(`sounds/${report.sound}`).update({ hidden: true }).catch((error) => {
    if (error.code !== NOT_FOUND) throw error;
  });
}

const file = (owner, id) => `sounds/${owner}/${id}.m4a`;

module.exports = { countUse, weighReports, file };
