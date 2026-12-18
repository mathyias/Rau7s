// The CLI loads both local rule files before starting this script.
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  arrayRemove, arrayUnion, collection, deleteDoc, doc, getDocFromServer, getDocsFromServer,
  serverTimestamp, setDoc, setLogLevel, Timestamp, updateDoc, writeBatch,
} from 'firebase/firestore';
import { deleteObject, getBytes, ref, uploadBytes } from 'firebase/storage';

setLogLevel('silent'); // Expected permission denials would otherwise look like test failures.
const env = await initializeTestEnvironment({
  projectId: 'demo-rau7s',
  firestore: { host: '127.0.0.1', port: 8180 },
  storage: { host: '127.0.0.1', port: 9199 },
});

function client(uid) {
  const context = uid ? env.authenticatedContext(uid) : env.unauthenticatedContext();
  const db = context.firestore();
  const storage = context.storage();
  return { uid, db, storage };
}

const alice = client('alice');
const bob = client('bob');
const charlie = client('charlie');
const guest = client(null);
const id = 'F63C554B-3961-4D47-9043-206954AB334D';
const revision = 'B4280B69-A45A-445B-A0AC-C1FD5A7AD5C2';
const comment = 'F343A66A-CDFF-4F86-9502-D7EE9C302F43';
const post = (who) => doc(who.db, 'posts', id);
const profile = (who) => doc(who.db, 'users', who.uid);
const edge = (actor, from, to) => doc(actor.db, 'users', from.uid, 'edges', to.uid);
const path = (who, name) => ref(who.storage, `media/alice/${id}/${name}.jpg`);
const main = 'public_' + revision;
const read = (who, name) => getBytes(path(who, name));
const upload = (who, name, contentType = 'image/jpeg') =>
  uploadBytes(path(who, name), new Uint8Array([0xff, 0xd8, 0xff, 0xd9]), { contentType });

function register(who, handle = who.uid) {
  const batch = writeBatch(who.db);
  batch.set(doc(who.db, 'handles', handle), { uid: who.uid });
  batch.set(profile(who), { name: who.uid, bio: '', handle, avatarPostID: '' });
  return batch.commit();
}

function pair(actor, left, right) {
  const batch = writeBatch(actor.db);
  for (const [from, to, status] of [[alice, bob, left], [bob, alice, right]]) {
    const target = edge(actor, from, to);
    if (status) batch.set(target, { status });
    else batch.delete(target);
  }
  return batch.commit();
}

try {
  await assertSucceeds(register(alice));
  await assertFails(register(bob, 'alice'));
  await assertSucceeds(register(bob));
  await assertSucceeds(register(charlie));
  await assertFails(getDocFromServer(doc(guest.db, 'users/alice')));
  await assertFails(updateDoc(doc(bob.db, 'users/alice'), { name: 'Bob' }));
  await assertFails(updateDoc(profile(alice), { handle: 'new-name' }));
  await assertFails(updateDoc(profile(alice), { email: 'not-public@example.org' }));
  const rename = writeBatch(alice.db);
  rename.delete(doc(alice.db, 'handles/alice'));
  rename.set(doc(alice.db, 'handles/alice2'), { uid: 'alice' });
  rename.update(profile(alice), { handle: 'alice2' });
  await assertSucceeds(rename.commit());

  await assertFails(upload(bob, main));
  await assertFails(upload(alice, 'frame2', 'text/plain'));
  await assertFails(upload(alice, 'frame5'));
  for (const name of [main, 'frame0', 'frame1', 'frame2', 'frame3', 'frame4']) {
    await assertSucceeds(upload(alice, name));
  }
  await assertFails(read(bob, main)); // The shutter has fired, but there is no publication yet.
  const data = {
    author: 'alice', caption: 'Hello', published: serverTimestamp(), revision,
    likedBy: [],
  };
  await assertFails(setDoc(post(bob), data));
  await assertSucceeds(setDoc(post(alice), data));
  await assertFails(getDocFromServer(post(guest)));
  await assertSucceeds(getDocFromServer(post(bob)));
  await assertSucceeds(updateDoc(profile(alice), { avatarPostID: id }));
  await assertFails(updateDoc(profile(bob), { avatarPostID: id }));
  await assertFails(read(guest, main));
  await assertSucceeds(read(bob, main));
  await assertSucceeds(read(alice, 'frame2'));
  await assertFails(read(bob, 'frame0'));

  await assertFails(setDoc(edge(alice, alice, bob), { status: 'sent' }));
  await assertFails(pair(alice, 'friend', 'friend'));
  await assertFails(pair(alice, 'incoming', 'sent'));
  await assertSucceeds(pair(alice, 'sent', 'incoming'));
  await assertFails(pair(alice, 'friend', 'friend')); // sender cannot accept
  await assertFails(pair(charlie, 'friend', 'friend'));
  await assertFails(read(bob, 'frame1'));
  await assertSucceeds(pair(bob, 'friend', 'friend'));
  await assertSucceeds(getDocFromServer(edge(bob, alice, bob)));
  await assertFails(getDocFromServer(edge(charlie, alice, bob)));
  await assertFails(getDocsFromServer(collection(bob.db, 'users/alice/edges')));
  await assertSucceeds(getDocsFromServer(collection(alice.db, 'users/alice/edges')));

  for (const name of ['frame0', 'frame1', 'frame3', 'frame4']) {
    await assertSucceeds(read(bob, name));
  }
  await assertFails(read(bob, 'frame2'));
  await assertFails(read(charlie, 'frame0'));
  // There is no per-friend or per-post switch: neither side can hide or add flags.
  await assertFails(updateDoc(edge(alice, alice, bob), { share: false }));
  await assertFails(updateDoc(edge(alice, alice, bob), { status: 'friend', share: false }));
  await assertFails(updateDoc(post(alice), { privateFilm: true }));
  await assertSucceeds(read(bob, 'frame3'));
  await assertSucceeds(read(bob, 'frame4'));
  await assertSucceeds(read(bob, main));
  await assertFails(read(bob, 'frame2'));
  await assertFails(deleteDoc(edge(bob, bob, alice)));
  await assertSucceeds(pair(bob, null, null));
  await assertFails(read(bob, 'frame0'));

  await assertFails(updateDoc(post(bob), { caption: 'Changed' }));
  await assertFails(updateDoc(post(bob), { likedBy: ['charlie'] }));
  await assertSucceeds(updateDoc(post(bob), { likedBy: arrayUnion('bob') }));
  await assertFails(updateDoc(post(charlie), { likedBy: arrayRemove('bob') }));
  await assertSucceeds(updateDoc(post(bob), { likedBy: arrayRemove('bob') }));
  const item = (actor) => doc(actor.db, 'posts', id, 'comments', comment);
  const body = { author: 'bob', text: 'Hej', created: serverTimestamp() };
  await assertFails(setDoc(item(charlie), body));
  await assertSucceeds(setDoc(item(bob), body));
  const reply = 'A343A66A-CDFF-4F86-9502-D7EE9C302F44';
  const nested = 'B343A66A-CDFF-4F86-9502-D7EE9C302F45';
  const replyDoc = (actor, key) => doc(actor.db, 'posts', id, 'comments', key);
  const replyBody = (author, parent) => ({ author, text: 'Odp', created: serverTimestamp(), parent });
  await assertSucceeds(setDoc(replyDoc(alice, reply), replyBody('alice', comment)));
  await assertFails(setDoc(replyDoc(alice, nested), replyBody('alice', reply)));
  await assertFails(setDoc(replyDoc(alice, nested), replyBody('alice', 'C343A66A-CDFF-4F86-9502-D7EE9C302F46')));
  await assertFails(setDoc(replyDoc(alice, nested), replyBody('alice', 'not-a-uuid')));
  await assertFails(setDoc(replyDoc(charlie, nested), replyBody('bob', comment)));
  await assertFails(deleteDoc(replyDoc(charlie, reply)));
  await assertSucceeds(deleteDoc(replyDoc(bob, reply)));
  await assertSucceeds(setDoc(replyDoc(alice, reply), replyBody('alice', comment)));
  await assertFails(deleteDoc(item(charlie)));
  await assertSucceeds(deleteDoc(item(alice)));
  await assertSucceeds(setDoc(doc(bob.db, 'users/bob/saved', id), { postID: id }));
  await assertFails(getDocFromServer(doc(alice.db, 'users/bob/saved', id)));

  // Settings: one name change per 30 days; invitations can be switched off by the recipient.
  await assertSucceeds(updateDoc(profile(alice), { name: 'Alicja', nameChanged: serverTimestamp() }));
  await assertFails(updateDoc(profile(alice), { name: 'Alicja Nowak', nameChanged: serverTimestamp() }));
  await assertFails(updateDoc(profile(alice), { name: 'Alicja Nowak' }));
  await assertFails(updateDoc(profile(bob), { name: 'Bobby' })); // the first change stamps the time too
  await assertSucceeds(updateDoc(profile(bob), { name: 'Bobby', nameChanged: serverTimestamp() }));
  await assertFails(updateDoc(profile(charlie), { name: 'Karol', nameChanged: Timestamp.fromDate(new Date(0)) }));
  await assertSucceeds(updateDoc(profile(alice), { bio: 'Nowy opis' })); // other edits stay free
  await assertFails(updateDoc(profile(alice), { nameChanged: serverTimestamp() })); // the clock cannot be reset
  await assertSucceeds(updateDoc(profile(alice), { invites: 'nobody' }));
  await assertFails(updateDoc(profile(alice), { invites: 'friends' }));
  const invitation = (actor) => {
    const batch = writeBatch(actor.db);
    batch.set(doc(actor.db, 'users/charlie/edges/alice'), { status: 'sent' });
    batch.set(doc(actor.db, 'users/alice/edges/charlie'), { status: 'incoming' });
    return batch.commit();
  };
  await assertFails(invitation(charlie));
  await assertSucceeds(updateDoc(profile(alice), { invites: 'everyone' }));
  await assertSucceeds(invitation(charlie));

  await assertFails(deleteObject(path(bob, main)));
  await assertFails(deleteDoc(post(bob)));
  await assertSucceeds(deleteDoc(post(alice)));
  await assertFails(read(bob, main));
  await assertSucceeds(deleteObject(path(alice, main)));
  console.log('Firebase rules tests passed');
} finally {
  await env.cleanup();
}
