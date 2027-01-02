// The CLI loads both local rule files before starting this script.
import { randomUUID } from 'node:crypto';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  arrayRemove, arrayUnion, collection, collectionGroup, deleteDoc, deleteField, doc, documentId, getDocFromServer, getDocsFromServer, limit, orderBy, query, where,
  serverTimestamp, setDoc, setLogLevel, Timestamp, updateDoc, writeBatch,
} from 'firebase/firestore';
import { deleteObject, getBytes, ref, uploadBytes } from 'firebase/storage';

setLogLevel('silent'); // Expected permission denials would otherwise look like test failures.
const env = await initializeTestEnvironment({
  projectId: 'demo-trendy',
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
const thumb = 'thumb_' + revision;
const read = (who, name) => getBytes(path(who, name));
const film = (who) => ref(who.storage, `media/alice/${id}/live.mp4`);
const record = (who, contentType = 'video/mp4') => uploadBytes(film(who), new Uint8Array([0, 0, 0, 24]), { contentType });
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
  rename.update(profile(alice), { handle: 'alice2', handleChanged: serverTimestamp() });
  await assertSucceeds(rename.commit());

  // The badge comes from the server only, and the name beside it stays as it was checked.
  await assertFails(updateDoc(profile(alice), { verified: 'yes' }));
  await assertFails(setDoc(profile(bob), { name: 'bob', bio: '', handle: 'bob', avatarPostID: '', verified: 'official' }));
  const badge = (value) => env.withSecurityRulesDisabled((c) => updateDoc(doc(c.firestore(), 'users/alice'), { verified: value }));
  await badge('yes');
  await assertFails(updateDoc(profile(alice), { name: 'Somebody famous' }));
  await assertFails(updateDoc(profile(alice), { verified: 'official' }));
  await assertFails(updateDoc(profile(alice), { verified: deleteField() }));
  await assertSucceeds(updateDoc(profile(alice), { bio: 'Hi', name: 'alice' }));
  await badge('official');
  await assertSucceeds(updateDoc(profile(alice), { name: 'Trendy' }));
  await badge(deleteField());
  await assertFails(getDocFromServer(doc(alice.db, 'verifications/alice')));
  const live = (who, owner = who.uid) => ref(who.storage, `verify/${owner}/live.jpg`);
  const snap = (who, owner, contentType = 'image/jpeg') => uploadBytes(live(who, owner), new Uint8Array([0xff, 0xd8]), { contentType });
  await assertSucceeds(snap(alice));
  await assertFails(snap(bob, 'alice'));
  await assertFails(snap(alice, 'alice', 'text/html'));
  await assertFails(getBytes(live(alice)));
  await assertFails(getBytes(live(bob, 'alice')));
  // Nicks that would pass for ours are for our own account.
  const dora = client('dora');
  for (const nick of ['trendy', 'support', 'trendy.help', 'the_trendy']) await assertFails(register(dora, nick));
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'admins/dora'), { role: 'admin' }));
  await assertSucceeds(register(dora, 'trendy'));

  await assertFails(upload(bob, main));
  await assertFails(upload(alice, 'frame2', 'text/plain'));
  await assertFails(upload(alice, 'frame5'));
  for (const name of [main, thumb, 'frame0', 'frame1', 'frame2', 'frame3', 'frame4']) {
    await assertSucceeds(upload(alice, name));
  }
  await assertFails(record(bob));
  await assertFails(record(alice, 'image/jpeg'));
  await assertFails(upload(alice, 'frame0', 'video/mp4'));
  await assertSucceeds(record(alice));
  // A film is for everybody who sees the post, but only the one the post names.
  const reelFile = (who, name = revision) => ref(who.storage, `media/alice/${id}/film_${name}.mp4`);
  const reelUpload = (who, name, contentType = 'video/mp4', size = 8) =>
    uploadBytes(reelFile(who, name), new Uint8Array(size), { contentType });
  await assertFails(reelUpload(bob));
  await assertFails(reelUpload(alice, revision, 'image/jpeg'));
  await assertFails(reelUpload(alice, 'other'));
  await assertFails(reelUpload(alice, revision, 'video/mp4', 20 * 1024 * 1024 + 1));
  await assertSucceeds(reelUpload(alice, revision, 'video/mp4', 13 * 1024 * 1024));
  await assertSucceeds(reelUpload(alice, comment));
  await assertFails(getBytes(reelFile(bob)));
  await assertFails(getBytes(film(bob)));
  await assertFails(read(bob, main)); // The shutter has fired, but there is no publication yet.
  const data = {
    author: 'alice', caption: 'Hello', published: serverTimestamp(), revision,
    likedBy: [], thumb: true, audience: 'all',
  };
  await assertFails(setDoc(post(bob), data));
  await assertFails(setDoc(post(alice), { ...data, thumb: 'yes' }));
  await assertSucceeds(setDoc(post(alice), data));
  await assertFails(getDocFromServer(post(guest)));
  await assertSucceeds(getDocFromServer(post(bob)));
  await assertSucceeds(getBytes(reelFile(bob)));
  await assertFails(getBytes(reelFile(bob, comment)));
  await assertFails(getBytes(reelFile(guest)));
  await assertSucceeds(updateDoc(profile(alice), { avatarPostID: id }));
  await assertFails(updateDoc(profile(bob), { avatarPostID: id }));
  // A profile picture from the gallery: a file id of its own, nobody else's.
  await assertSucceeds(updateDoc(profile(alice), { avatarFile: revision }));
  await assertSucceeds(updateDoc(profile(alice), { avatarFile: '' }));
  await assertFails(updateDoc(profile(alice), { avatarFile: 'photo.jpg' }));
  await assertFails(updateDoc(doc(bob.db, 'users/alice'), { avatarFile: revision }));
  const face = (who, owner, name = revision, contentType = 'image/jpeg') =>
    uploadBytes(ref(who.storage, `avatars/${owner}/${name}.jpg`), new Uint8Array([0xff, 0xd8, 0xff, 0xd9]), { contentType });
  await assertSucceeds(face(alice, 'alice'));
  await assertFails(face(bob, 'alice', comment));
  await assertFails(face(alice, 'alice', 'not-a-uuid'));
  await assertFails(face(alice, 'alice', comment, 'image/png'));
  await assertSucceeds(getBytes(ref(bob.storage, `avatars/alice/${revision}.jpg`)));
  await assertFails(getBytes(ref(guest.storage, `avatars/alice/${revision}.jpg`)));
  await assertFails(deleteObject(ref(bob.storage, `avatars/alice/${revision}.jpg`)));
  await assertSucceeds(deleteObject(ref(alice.storage, `avatars/alice/${revision}.jpg`)));
  const report = (who, extra = {}) => setDoc(doc(who.db, 'reports/' + randomUUID()), {
    post: id, author: 'alice', reporter: who === bob ? 'bob' : 'alice', reason: 'spam', created: serverTimestamp(), ...extra });
  await assertSucceeds(report(bob));
  await assertFails(report(bob, { reporter: 'alice' }));
  await assertFails(report(bob, { reason: 'because' }));
  await assertFails(report(bob, { extra: 1 }));
  await assertFails(report(guest));
  const ticket = (who, extra = {}) => setDoc(doc(who.db, 'support/' + randomUUID()), {
    uid: who === bob ? 'bob' : 'alice', subject: 'Pomoc', message: 'Nie działa aparat.', status: 'open', created: serverTimestamp(), ...extra });
  await assertSucceeds(ticket(bob));
  await assertFails(ticket(bob, { uid: 'alice' }));
  await assertFails(ticket(bob, { status: 'closed' }));
  await assertFails(ticket(bob, { subject: '' }));
  await assertFails(ticket(bob, { message: 'x'.repeat(2001) }));
  await assertFails(ticket(bob, { extra: 1 }));
  await assertFails(ticket(guest));
  await assertFails(getDocFromServer(doc(bob.db, 'support/' + randomUUID())));
  for (const path of ['admins/bob', 'passkeys/bob', 'passkeyChallenges/bob', 'adminLog/bob', 'limits/bob', 'users/bob/logins/x', 'users/bob/settings/mail']) {
    await assertFails(getDocFromServer(doc(bob.db, path)));
    await assertFails(setDoc(doc(bob.db, path), { uid: bob.uid ?? 'bob', role: 'admin' }));
  }
  await assertFails(setDoc(doc(bob.db, 'admins/bob'), { role: 'admin' }));
  await assertFails(getDocFromServer(doc(bob.db, 'reports/' + randomUUID())));
  await assertFails(read(guest, main));
  await assertSucceeds(read(bob, main));
  await assertFails(read(guest, thumb));
  await assertSucceeds(read(bob, thumb));
  await assertSucceeds(read(alice, 'frame2'));
  await assertFails(read(bob, 'frame0'));

  await assertFails(setDoc(edge(alice, alice, bob), { status: 'sent' }));
  await assertFails(pair(alice, 'friend', 'friend'));
  await assertFails(pair(alice, 'incoming', 'sent'));
  await assertSucceeds(pair(alice, 'sent', 'incoming'));
  await assertFails(pair(alice, 'friend', 'friend')); // sender cannot accept
  await assertFails(pair(charlie, 'friend', 'friend'));
  await assertFails(read(bob, 'frame1'));
  await assertFails(getBytes(film(bob)));
  await assertSucceeds(pair(bob, 'friend', 'friend'));
  await assertSucceeds(getBytes(film(bob))); // the recording opens with the friendship
  await assertSucceeds(getBytes(film(alice)));
  await assertFails(getBytes(film(charlie)));
  await assertFails(getBytes(film(guest)));
  await assertSucceeds(getDocFromServer(edge(bob, alice, bob)));
  await assertFails(getDocFromServer(edge(charlie, alice, bob)));
  await assertFails(getDocsFromServer(collection(bob.db, 'users/alice/edges')));
  await assertSucceeds(getDocsFromServer(collection(alice.db, 'users/alice/edges')));

  for (const name of ['frame0', 'frame1', 'frame3', 'frame4']) {
    await assertSucceeds(read(bob, name));
  }
  await assertFails(read(bob, 'frame2'));
  await assertFails(read(charlie, 'frame0'));
  // Stamps on the neighbouring frames: the author and friends only, one per person and frame.
  const stampDoc = (actor, key) => doc(actor.db, 'posts', id, 'frameReactions', key);
  const stamp = (author, frame, name = 'eyes') => ({ author, frame, stamp: name, created: serverTimestamp() });
  await assertSucceeds(setDoc(stampDoc(bob, 'bob_m1'), stamp('bob', 'm1')));
  await assertSucceeds(setDoc(stampDoc(bob, 'bob_m1'), stamp('bob', 'm1', 'laugh'))); // a changed stamp
  await assertSucceeds(setDoc(stampDoc(alice, 'alice_p2'), stamp('alice', 'p2', 'fire')));
  await assertFails(setDoc(stampDoc(bob, 'bob_p1'), stamp('bob', 'm1'))); // the id must match the frame
  await assertFails(setDoc(stampDoc(bob, 'bob_p1'), stamp('alice', 'p1'))); // not in someone else's name
  await assertFails(setDoc(stampDoc(bob, 'alice_p1'), stamp('alice', 'p1'))); // not into someone else's slot
  await assertFails(setDoc(stampDoc(bob, 'bob_main'), stamp('bob', 'main'))); // the main photo has no frame stamps
  await assertFails(setDoc(stampDoc(bob, 'bob_p1'), stamp('bob', 'p1', 'thumbs'))); // only the fixed stamps
  await assertFails(setDoc(stampDoc(bob, 'bob_p1'), { ...stamp('bob', 'p1'), extra: 1 }));
  await assertFails(setDoc(stampDoc(bob, 'bob_p1'), { ...stamp('bob', 'p1'), created: Timestamp.now() }));
  await assertFails(setDoc(stampDoc(charlie, 'charlie_p1'), stamp('charlie', 'p1'))); // a stranger sees no frames
  await assertFails(setDoc(stampDoc(guest, 'x_p1'), stamp('x', 'p1')));
  await assertSucceeds(getDocFromServer(stampDoc(alice, 'bob_m1')));
  await assertSucceeds(getDocFromServer(stampDoc(bob, 'alice_p2')));
  await assertSucceeds(getDocsFromServer(collection(bob.db, 'posts', id, 'frameReactions')));
  await assertFails(getDocFromServer(stampDoc(charlie, 'bob_m1')));
  await assertFails(getDocsFromServer(collection(charlie.db, 'posts', id, 'frameReactions')));
  await assertFails(getDocsFromServer(collection(guest.db, 'posts', id, 'frameReactions')));
  await assertFails(deleteDoc(stampDoc(charlie, 'bob_m1')));
  await assertSucceeds(deleteDoc(stampDoc(alice, 'alice_p2')));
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
  await assertFails(getBytes(film(bob)));
  // Removing the friendship takes the stamps away from view and stops new ones.
  await assertFails(getDocFromServer(stampDoc(bob, 'bob_m1')));
  await assertFails(setDoc(stampDoc(bob, 'bob_p2'), stamp('bob', 'p2')));
  await assertSucceeds(getDocFromServer(stampDoc(alice, 'bob_m1')));
  await assertSucceeds(deleteDoc(stampDoc(bob, 'bob_m1')));

  await assertFails(updateDoc(post(bob), { caption: 'Changed' }));
  // The Cloud Functions add the comment count and preview to the post; the caption can still be edited afterwards.
  await env.withSecurityRulesDisabled((admin) =>
    updateDoc(doc(admin.firestore(), 'posts', id), { commentCount: 1, commentPreview: [{ id: comment }] }));
  await assertSucceeds(updateDoc(post(alice), { caption: 'Nowy opis' }));
  await assertFails(updateDoc(post(alice), { caption: 'x', commentCount: 5 }));
  await assertFails(updateDoc(post(alice), { partner: 'bob' }));

  // A shared moment: a friend is named, only that friend answers, and only for a short while.
  const newPost = (who, key, extra) => setDoc(doc(who.db, 'posts', key), {
    author: who.uid, caption: '', revision, likedBy: [], published: serverTimestamp(), audience: 'all', ...extra });
  // The name of a place: short words, and the author can take it off again.
  const placed = randomUUID().toUpperCase();
  for (const place of ['', 'x'.repeat(81), 7, { lat: 50, lng: 20 }]) await assertFails(newPost(alice, placed, { place }));
  await assertSucceeds(newPost(alice, placed, { place: 'Kraków' }));
  await assertFails(updateDoc(doc(bob.db, 'posts', placed), { place: 'Paris' }));
  await assertSucceeds(updateDoc(doc(alice.db, 'posts', placed), { place: deleteField() }));
  await assertSucceeds(deleteDoc(doc(alice.db, 'posts', placed)));
  const shared = randomUUID().toUpperCase();
  await assertFails(newPost(alice, shared, { partner: 'bob' })); // not friends any more
  await assertSucceeds(pair(alice, 'sent', 'incoming'));
  await assertFails(newPost(alice, shared, { partner: 'bob' })); // only invited
  await assertSucceeds(pair(bob, 'friend', 'friend'));
  await assertFails(newPost(alice, shared, { partner: 'alice' }));
  await assertFails(newPost(alice, shared, { partner: 'charlie' }));
  await assertSucceeds(newPost(alice, shared, { partner: 'bob' }));
  await assertFails(newPost(charlie, randomUUID().toUpperCase(), { joint: shared }));
  await assertFails(newPost(bob, randomUUID().toUpperCase(), { joint: id })); // nobody was asked there
  await assertFails(newPost(bob, randomUUID().toUpperCase(), { joint: randomUUID().toUpperCase() }));
  await assertFails(newPost(bob, randomUUID().toUpperCase(), { joint: shared, partner: 'alice' }));
  await assertSucceeds(newPost(bob, randomUUID().toUpperCase(), { joint: shared }));
  await env.withSecurityRulesDisabled((admin) =>
    updateDoc(doc(admin.firestore(), 'posts', shared), { published: Timestamp.fromMillis(Date.now() - 21 * 60000) }));
  await assertFails(newPost(bob, randomUUID().toUpperCase(), { joint: shared })); // too late
  await assertSucceeds(pair(bob, null, null));
  // A challenge: anybody answers any first post, but not an answer, not itself and not something that is not there.
  const duel = randomUUID().toUpperCase();
  await assertSucceeds(newPost(bob, duel, { challenge: shared }));
  await assertSucceeds(newPost(charlie, randomUUID().toUpperCase(), { challenge: shared, live: false }));
  await assertFails(newPost(charlie, randomUUID().toUpperCase(), { challenge: duel }));
  await assertFails(newPost(charlie, randomUUID().toUpperCase(), { challenge: randomUUID().toUpperCase() }));
  await assertFails(newPost(charlie, randomUUID().toUpperCase(), { challenge: 5 }));
  await assertFails(newPost(bob, randomUUID().toUpperCase(), { challenge: shared, joint: shared }));
  await assertFails(updateDoc(doc(bob.db, 'posts', duel), { challenge: id }));
  await assertFails(updateDoc(doc(bob.db, 'posts', duel), { talkers: 99 }));
  // The moment of the day: today's date only.
  const now = new Date();
  const today = now.getUTCFullYear() * 10000 + (now.getUTCMonth() + 1) * 100 + now.getUTCDate();
  await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { moment: today }));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), { moment: today - 1 }));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), { moment: String(today) }));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), { anything: 1 }));
  await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { live: true }));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), { live: 'yes' }));
  // A film: its length and whether it has a sound; it cannot be changed later.
  const reel = randomUUID().toUpperCase();
  await assertSucceeds(newPost(alice, reel, { live: true, film: { length: 29.9, sound: true } }));
  await assertSucceeds(updateDoc(doc(alice.db, 'posts', reel), { caption: 'Film' }));
  await assertFails(updateDoc(doc(alice.db, 'posts', reel), { film: { length: 3, sound: true } }));
  for (const bad of [true, { length: 5 }, { length: 31, sound: true }, { length: 0, sound: true },
    { length: '5', sound: true }, { length: 5, sound: 1 }, { length: 5, sound: true, more: 1 }])
    await assertFails(newPost(alice, randomUUID().toUpperCase(), { film: bad }));
  // The song of a post.
  const music = { song: 'crazyglue', start: 34.2, words: true };
  const tuned = randomUUID().toUpperCase();
  await assertSucceeds(newPost(alice, tuned, { music }));
  await assertSucceeds(updateDoc(doc(alice.db, 'posts', tuned), { caption: 'Z muzyką' }));
  await assertFails(updateDoc(doc(alice.db, 'posts', tuned), { music: { ...music, start: 1 } }));
  for (const bad of ['crazyglue', { song: 'crazyglue' }, { ...music, song: '../x' }, { ...music, start: -1 },
    { ...music, start: '3' }, { ...music, words: 1 }, { ...music, more: 1 }])
    await assertFails(newPost(alice, randomUUID().toUpperCase(), { music: bad }));
  // A song of Audius carries its name and its page there.
  const track = { song: 'Y5XAmJm', start: 64, words: false, title: 'Paper Planes', artist: 'Someone',
    link: '/someone/paper-planes', length: 213 };
  await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { music: track }));
  for (const bad of [{ ...track, link: 'https://example.com' }, { ...track, link: '//example.com' }, { ...track, link: '/a b' },
    { ...track, length: 5000 }, { ...track, title: '' }, { ...track, title: 'x'.repeat(300) }, { ...track, song: '../x' },
    { ...track, more: 1 }, { song: 'Y5XAmJm', start: 1, words: false }, { ...music, title: 'x' }])
    await assertFails(newPost(alice, randomUUID().toUpperCase(), { music: bad }));
  // A song of Apple: its preview, and the words with their place.
  const apple = { song: '1499378607', start: 3.5, words: true, title: 'Tytuł', artist: 'Ktoś', x: 0.5, y: 0.6, style: 1, span: 30,
    preview: 'https://audio-ssl.itunes.apple.com/itunes-assets/a.plus.aac.p.m4a', lyrics: '3.50 raz\n', shift: 45,
    cover: 'https://is1-ssl.mzstatic.com/image/thumb/a.jpg/200x200bb.jpg' };
  const { shift, lyrics, cover, ...bare } = apple;
  for (const good of [apple, bare, { ...music, x: 0.4, y: 0.4, style: 6, span: 5 },
    { ...apple, font: 2, size: 1.4 }, { ...apple, spots: '0.00 0.50 0.20 0.85 0.86\n3.10 0.26 0.40 0.70 0.44' }])
    await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { music: good }));
  for (const bad of [{ ...apple, preview: 'https://example.com/a.m4a' }, { ...apple, preview: apple.preview + ' x' },
    { ...apple, preview: 'https://audio-ssl.itunes.apple.com.example.com/a.m4a' }, { ...apple, lyrics: 'x'.repeat(2001) },
    { ...apple, cover: 'https://example.com/a.jpg' }, { ...apple, x: 2 }, { ...apple, style: 9 }, { ...apple, font: 'x' }, { ...apple, font: 12 }, { ...apple, size: 3 }, { ...apple, span: 31 }, { ...apple, span: 4 }, { ...music, span: 'x' }, { ...apple, shift: -1 }, { ...apple, start: 40 }, { ...apple, song: 'abc' },
    { ...apple, more: 1 }, { ...music, y: 'x' }, { ...music, spots: 1 }, { ...music, spots: 'x' }, { ...music, spots: '1'.repeat(2001) }])
    await assertFails(newPost(alice, randomUUID().toUpperCase(), { music: bad }));
  // Turned off for everybody: no new post takes such a song, the others go on.
  const switches = (who) => doc(who.db, 'config', 'music');
  await assertFails(setDoc(switches(alice), { apple: false }));
  await env.withSecurityRulesDisabled((admin) => setDoc(doc(admin.firestore(), 'config/music'), { apple: false }));
  await assertSucceeds(getDocFromServer(switches(alice)));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), { music: apple }));
  await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { music }));
  await env.withSecurityRulesDisabled((admin) => setDoc(doc(admin.firestore(), 'config/music'), { apple: true }));
  await assertSucceeds(newPost(alice, randomUUID().toUpperCase(), { music: apple }));
  // Advertisements: only those turned on can be read, nobody writes them, and each person marks one once.
  await env.withSecurityRulesDisabled(async (admin) => {
    await setDoc(doc(admin.firestore(), 'ads/shown'), { title: 'A', active: true });
    await setDoc(doc(admin.firestore(), 'ads/waiting'), { title: 'B', active: false });
  });
  const shownAds = (who) => getDocsFromServer(query(collection(who.db, 'ads'), where('active', '==', true), limit(20)));
  const mark = (who, ad, kind, uid = who.uid, more = {}) => setDoc(doc(who.db, 'ads', ad, kind, uid), { at: serverTimestamp(), ...more });
  await assertSucceeds(shownAds(alice));
  await assertFails(shownAds(guest));
  await assertFails(getDocsFromServer(collection(alice.db, 'ads')));
  await assertFails(getDocFromServer(doc(alice.db, 'ads/waiting')));
  await assertFails(setDoc(doc(alice.db, 'ads/mine'), { title: 'C', active: true }));
  await assertSucceeds(mark(alice, 'shown', 'views'));
  await assertFails(mark(alice, 'shown', 'views'));
  await assertSucceeds(mark(alice, 'shown', 'taps'));
  await assertFails(mark(alice, 'shown', 'taps', 'bob'));
  await assertFails(mark(bob, 'shown', 'views', 'bob', { x: 1 }));
  await assertFails(mark(bob, 'shown', 'others'));
  await assertFails(mark(bob, 'waiting', 'views'));
  await assertFails(getDocFromServer(doc(alice.db, 'ads/shown/views/alice')));
  await assertFails(uploadBytes(ref(alice.storage, 'ads/x.jpg'), new Uint8Array(200), { contentType: 'image/jpeg' }));
  const kept = (who, id = '1499378607') => doc(who.db, 'songs', id);
  await assertSucceeds(setDoc(kept(alice), { shift: 45, by: 'alice', at: serverTimestamp() }));
  await assertSucceeds(setDoc(kept(bob), { shift: 44.6, by: 'bob', at: serverTimestamp() }));
  await assertSucceeds(getDocFromServer(kept(alice)));
  await assertFails(setDoc(kept(bob), { shift: 44, by: 'alice', at: serverTimestamp() }));
  await assertFails(setDoc(kept(bob), { shift: -4, by: 'bob', at: serverTimestamp() }));
  await assertFails(setDoc(kept(bob, 'abc'), { shift: 4, by: 'bob', at: serverTimestamp() }));
  const heart = (actor, uid = actor.uid) => doc(actor.db, 'posts', id, 'likes', uid);
  const give = (actor, uid = actor.uid) => setDoc(heart(actor, uid), { uid, at: serverTimestamp() });
  await assertFails(updateDoc(post(bob), { likedBy: arrayUnion('bob') }));
  await assertFails(updateDoc(post(alice), { likeCount: 99 }));
  await assertFails(updateDoc(post(alice), { score: 99 }));
  await assertSucceeds(give(bob));
  await assertFails(give(charlie, 'bob'));
  await assertFails(setDoc(heart(charlie), { uid: 'charlie', at: Timestamp.fromMillis(0) }));
  await assertFails(give(guest, 'guest'));
  await assertSucceeds(getDocFromServer(heart(bob)));
  await assertFails(getDocFromServer(heart(charlie, 'bob')));
  await assertFails(deleteDoc(heart(charlie, 'bob')));
  await assertSucceeds(deleteDoc(heart(bob)));
  // Hearts under comments: a list of one's own.
  const list = (actor, uid = actor.uid) => doc(actor.db, 'posts', id, 'commentLikes', uid);
  await assertSucceeds(setDoc(list(bob), { uid: 'bob', ids: arrayUnion(comment) }, { merge: true }));
  await assertSucceeds(getDocFromServer(list(bob)));
  await assertFails(getDocFromServer(list(charlie, 'bob')));
  await assertFails(setDoc(list(charlie, 'bob'), { uid: 'bob', ids: [] }));
  await assertFails(setDoc(list(charlie), { uid: 'bob', ids: [] }));
  await assertFails(setDoc(list(charlie), { uid: 'charlie', ids: 'x' }));
  await assertFails(setDoc(list(charlie), { uid: 'charlie', ids: Array(1001).fill('x') }));
  await assertFails(setDoc(list(guest, 'guest'), { uid: 'guest', ids: [] }));
  const item = (actor) => doc(actor.db, 'posts', id, 'comments', comment);
  const body = { author: 'bob', text: 'Hej', created: serverTimestamp() };
  await assertFails(setDoc(item(charlie), body));
  await assertSucceeds(setDoc(item(bob), body));
  // What somebody has done under all posts is theirs to list, and nobody else's.
  const deeds = (who, group, field, uid = who.uid) =>
    getDocsFromServer(query(collectionGroup(who.db, group), where(field, '==', uid), orderBy(group === 'likes' ? 'at' : 'created', 'desc'), limit(30)));
  await assertSucceeds(deeds(bob, 'comments', 'author'));
  await assertSucceeds(deeds(bob, 'likes', 'uid'));
  await assertFails(deeds(charlie, 'comments', 'author', 'bob'));
  await assertFails(deeds(charlie, 'likes', 'uid', 'bob'));
  await assertFails(getDocsFromServer(query(collectionGroup(charlie.db, 'likes'), limit(5))));
  // The author closes the conversation and opens it again; nobody else can.
  const written = (who) => setDoc(doc(who.db, 'posts', id, 'comments', randomUUID().toUpperCase()), { author: who.uid, text: 'Hej', created: serverTimestamp() });
  await assertFails(updateDoc(post(bob), { closed: true }));
  await assertFails(updateDoc(post(alice), { closed: 'yes' }));
  await assertSucceeds(updateDoc(post(alice), { closed: true }));
  await assertFails(written(bob));
  await assertFails(written(alice));
  await assertSucceeds(getDocFromServer(item(bob)));
  await assertSucceeds(updateDoc(post(alice), { closed: false }));
  await assertSucceeds(written(bob));
  // Likes on a comment: one's own uid in or out of the list, nothing else.
  await assertSucceeds(updateDoc(item(alice), { likedBy: arrayUnion('alice') }));
  await assertFails(updateDoc(item(alice), { likedBy: arrayUnion('alice') })); // twice
  await assertFails(updateDoc(item(charlie), { likedBy: arrayUnion('bob') })); // in someone else's name
  await assertFails(updateDoc(item(alice), { text: 'Zmieniony' }));
  await assertFails(updateDoc(item(alice), { likedBy: arrayUnion('alice'), text: 'x' }));
  await assertFails(updateDoc(item(guest), { likedBy: arrayUnion('guest') }));
  await assertSucceeds(updateDoc(item(alice), { likedBy: arrayRemove('alice') }));
  await assertSucceeds(updateDoc(item(bob), { likedBy: arrayUnion('bob') }));
  await assertFails(updateDoc(item(charlie), { likedBy: arrayRemove('bob') })); // not someone else's like
  await assertSucceeds(updateDoc(item(bob), { likedBy: arrayRemove('bob') }));
  const reply = 'A343A66A-CDFF-4F86-9502-D7EE9C302F44';
  const nested = 'B343A66A-CDFF-4F86-9502-D7EE9C302F45';
  const gif = (url) => ({ author: 'bob', text: 'GIF', created: serverTimestamp(), gif: { slug: 'cat', url, w: 200, h: 100 } });
  const gifDoc = () => doc(bob.db, 'posts', id, 'comments', randomUUID().toUpperCase());
  await assertSucceeds(setDoc(gifDoc(), gif('https://static.klipy.com/ii/cat.gif')));
  await assertFails(setDoc(gifDoc(), gif('https://static.klipy.com.evil.com/cat.gif')));
  await assertFails(setDoc(gifDoc(), gif('https://evil.com/?https://static.klipy.com/cat.gif')));
  await assertFails(setDoc(gifDoc(), { ...gif('https://static.klipy.com/a.gif'), gif: 'https://static.klipy.com/a.gif' }));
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

  // Settings: the name changes freely, the nickname once per 30 days; invitations can be switched off by the recipient.
  const move = (who, from, to, extra = {}) => {
    const batch = writeBatch(who.db);
    batch.delete(doc(who.db, 'handles', from));
    batch.set(doc(who.db, 'handles', to), { uid: who.uid });
    batch.update(profile(who), { handle: to, ...extra });
    return batch.commit();
  };
  await assertSucceeds(updateDoc(profile(alice), { name: 'Alicja' }));
  await assertSucceeds(updateDoc(profile(alice), { name: 'Alicja Nowak' }));
  await assertFails(move(alice, 'alice2', 'alice3', { handleChanged: serverTimestamp() })); // within 30 days
  await assertFails(move(bob, 'bob', 'bobby')); // the first change stamps the time too
  await assertSucceeds(move(bob, 'bob', 'bobby', { handleChanged: serverTimestamp() }));
  await assertFails(move(charlie, 'charlie', 'karol', { handleChanged: Timestamp.fromDate(new Date(0)) }));
  await assertSucceeds(updateDoc(profile(alice), { bio: 'Nowy opis' })); // other edits stay free
  await assertFails(updateDoc(profile(alice), { handleChanged: serverTimestamp() })); // the clock cannot be reset
  await assertFails(updateDoc(profile(alice), { nameChanged: serverTimestamp() })); // nor can the old stamp be set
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

  // Private messages: friends talk at once, others send a request the recipient accepts.
  const thread = (actor, a, b) => doc(actor.db, 'threads', [a.uid, b.uid].sort().join('_'));
  const line = (actor, a, b, id) => doc(actor.db, 'threads', [a.uid, b.uid].sort().join('_'), 'messages', id);
  const start = (actor, other, status, text = 'Cześć') => {
    const batch = writeBatch(actor.db);
    batch.set(thread(actor, actor, other), {
      members: [actor.uid, other.uid].sort(), starter: actor.uid, status, last: text, lastFrom: actor.uid,
      updated: serverTimestamp(), seen: { [actor.uid]: serverTimestamp() },
    });
    batch.set(line(actor, actor, other, 'm1'), { from: actor.uid, text, created: serverTimestamp() });
    return batch.commit();
  };
  const answer = (actor, other, id, text = 'Odp') => {
    const batch = writeBatch(actor.db);
    batch.update(thread(actor, actor, other), { last: text, lastFrom: actor.uid, updated: serverTimestamp() });
    batch.set(line(actor, actor, other, id), { from: actor.uid, text, created: serverTimestamp() });
    return batch.commit();
  };
  await assertSucceeds(pair(alice, 'sent', 'incoming'));
  await assertSucceeds(pair(bob, 'friend', 'friend'));
  await assertFails(start(alice, bob, 'request')); // friends cannot skip into a request
  await assertFails(start(guest, bob, 'open'));
  await assertSucceeds(start(alice, bob, 'open'));
  await assertSucceeds(answer(bob, alice, 'm2'));
  await assertFails(getDocFromServer(thread(charlie, alice, bob)));
  await assertFails(getDocFromServer(line(charlie, alice, bob, 'm1')));
  await assertSucceeds(getDocFromServer(line(bob, alice, bob, 'm1')));
  await assertFails(setDoc(line(bob, alice, bob, 'mg'), { from: 'bob', text: 'GIF', created: serverTimestamp(), gif: { slug: 'x', url: 'http://static.klipy.com/a.gif', w: 1, h: 1 } }));
  await assertFails(setDoc(line(charlie, alice, bob, 'm3'), { from: 'charlie', text: 'x', created: serverTimestamp() }));
  await assertFails(setDoc(line(bob, alice, bob, 'm4'), { from: 'alice', text: 'x', created: serverTimestamp() }));
  await assertSucceeds(updateDoc(thread(alice, alice, bob), { 'seen.alice': serverTimestamp() }));
  await assertFails(updateDoc(thread(alice, alice, bob), { 'seen.bob': serverTimestamp() }));
  await assertFails(updateDoc(thread(alice, alice, bob), { status: 'declined' }));
  // Hiding and deleting a conversation is one's own: a stamp under one's own id, never someone else's.
  await assertSucceeds(updateDoc(thread(alice, alice, bob), { 'hidden.alice': serverTimestamp() }));
  await assertSucceeds(updateDoc(thread(alice, alice, bob), { 'cleared.alice': serverTimestamp(), 'hidden.alice': serverTimestamp() }));
  await assertFails(updateDoc(thread(alice, alice, bob), { 'hidden.bob': serverTimestamp() }));
  await assertFails(updateDoc(thread(alice, alice, bob), { 'hidden.alice': Timestamp.fromDate(new Date(0)) }));
  await assertSucceeds(updateDoc(thread(alice, alice, bob), { 'hidden.alice': deleteField() })); // brought back
  await assertFails(updateDoc(thread(charlie, alice, bob), { 'hidden.charlie': serverTimestamp() }));
  await assertSucceeds(deleteDoc(line(bob, alice, bob, 'm2')));
  await assertFails(deleteDoc(line(alice, alice, bob, 'm2')));
  // A stranger writes a request; the recipient's settings decide.
  await assertSucceeds(updateDoc(profile(bob), { messages: 'friends' }));
  await assertFails(start(charlie, bob, 'request'));
  await assertSucceeds(updateDoc(profile(bob), { messages: 'everyone' }));
  await assertFails(start(charlie, bob, 'open'));
  await assertSucceeds(start(charlie, bob, 'request', 'Hej, znamy się?'));
  await assertFails(updateDoc(thread(charlie, charlie, bob), { status: 'open' })); // the sender cannot accept
  await assertSucceeds(updateDoc(thread(bob, charlie, bob), { status: 'open' }));
  await assertSucceeds(answer(charlie, bob, 'm5'));
  await assertSucceeds(updateDoc(profile(bob), { messages: 'nobody' }));
  await assertFails(answer(charlie, bob, 'm6')); // switched off: nothing more arrives
  await assertFails(answer(alice, bob, 'm7'));
  await assertFails(updateDoc(profile(bob), { messages: 'anyone' }));
  await assertSucceeds(updateDoc(profile(bob), { messages: 'everyone' }));
  await assertSucceeds(pair(bob, null, null));

  // Blocking: one-sided, stops invitations and messages in both directions.
  const blockDoc = (actor, target) => doc(actor.db, 'users', actor.uid, 'blocks', target.uid);
  await assertFails(setDoc(blockDoc(alice, alice), { created: serverTimestamp() }));
  await assertFails(setDoc(blockDoc(bob, alice), { created: Timestamp.fromDate(new Date(0)) }));
  await assertSucceeds(setDoc(blockDoc(alice, bob), { created: serverTimestamp() }));
  await assertFails(getDocFromServer(doc(bob.db, 'users', 'alice', 'blocks', 'bob')));
  await assertFails(answer(bob, alice, 'm8'));
  await assertFails(answer(alice, bob, 'm9'));
  await assertFails(pair(bob, 'incoming', 'sent'));
  await assertFails(start(bob, alice, 'request'));
  await assertSucceeds(deleteDoc(blockDoc(alice, bob)));
  await assertSucceeds(answer(bob, alice, 'm8'));
  await assertSucceeds(pair(bob, 'incoming', 'sent'));
  await assertSucceeds(pair(bob, null, null));

  // Notifications come from Cloud Functions (admin); the owner may only mark them read or delete them.
  const note = (actor) => doc(actor.db, 'users', 'alice', 'notifications', 'n1');
  await env.withSecurityRulesDisabled(async (admin) => {
    await setDoc(doc(admin.firestore(), 'users/alice/notifications/n1'),
      { type: 'like', from: 'bob', read: false, created: Timestamp.now(), text: '' });
  });
  await assertFails(setDoc(doc(alice.db, 'users/alice/notifications/n2'), { type: 'like', read: false }));
  await assertFails(getDocFromServer(note(bob)));
  await assertSucceeds(getDocFromServer(note(alice)));
  await assertFails(updateDoc(note(bob), { read: true }));
  await assertFails(updateDoc(note(alice), { text: 'edited' }));
  await assertSucceeds(updateDoc(note(alice), { read: true }));
  await assertSucceeds(deleteDoc(note(alice)));
  await assertSucceeds(setDoc(doc(alice.db, 'users/alice/devices/token-1'), { created: serverTimestamp() }));
  await assertFails(getDocFromServer(doc(bob.db, 'users/alice/devices/token-1')));
  await assertFails(setDoc(doc(bob.db, 'users/alice/devices/token-2'), { created: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(alice.db, 'users/alice/devices/token-1'), { lang: 'de' }));
  await assertFails(updateDoc(doc(alice.db, 'users/alice/devices/token-1'), { lang: 'x'.repeat(20) }));
  await assertFails(updateDoc(doc(alice.db, 'users/alice/devices/token-1'), { created: serverTimestamp(), lang: 'de' }));
  await assertFails(updateDoc(doc(bob.db, 'users/alice/devices/token-1'), { lang: 'fr' }));

  // Push choices: the owner's alone, and only what the functions understand.
  const wishes = (actor) => doc(actor.db, 'users/alice/settings/push');
  const all = { off: ['likes'], friendsOnly: false, preview: true, sound: true, quiet: true, from: 1320, to: 480, zone: 'Europe/Warsaw' };
  await assertSucceeds(setDoc(wishes(alice), all));
  await assertSucceeds(setDoc(wishes(alice), { ...all, off: [], paused: new Date() }));
  await assertSucceeds(getDocFromServer(wishes(alice)));
  await assertFails(getDocFromServer(wishes(bob)));
  await assertFails(setDoc(wishes(bob), all));
  await assertFails(setDoc(wishes(alice), { ...all, off: ['everything'] }));
  await assertFails(setDoc(wishes(alice), { ...all, from: 1440 }));
  await assertFails(setDoc(wishes(alice), { ...all, extra: 1 }));

  // Tag counters: readable when signed in, written only by the Cloud Functions.
  const tagDoc = (actor) => doc(actor.db, 'tags', 'wakacje');
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'tags', 'wakacje'), { name: 'wakacje', count: 3 });
  });
  await assertSucceeds(getDocFromServer(tagDoc(bob)));
  await assertFails(getDocFromServer(tagDoc(guest)));
  await assertFails(setDoc(tagDoc(bob), { name: 'wakacje', count: 1000000 }));
  await assertFails(updateDoc(tagDoc(alice), { count: 0 }));
  await assertFails(deleteDoc(tagDoc(alice)));

  // Sounds of one's own: the document with its count for the day first, then the recording.
  const soundID = () => randomUUID().toUpperCase();
  const addSound = (who, key, count, since, extra = {}) => {
    const batch = writeBatch(who.db);
    batch.set(doc(who.db, 'soundQuota', who.uid), { last: key, count, since });
    batch.set(doc(who.db, 'sounds', key), {
      author: who.uid, name: 'Śmiech', length: 4.2, created: serverTimestamp(), uses: 0, hidden: false, ...extra });
    return batch.commit();
  };
  const recording = (who, key, size = 1000, contentType = 'audio/mp4') =>
    uploadBytes(ref(who.storage, `sounds/bob/${key}.m4a`), new Uint8Array(size), { contentType });
  const laugh = soundID();
  await assertFails(setDoc(doc(bob.db, 'sounds', laugh), {
    author: 'bob', name: 'Śmiech', length: 4.2, created: serverTimestamp(), uses: 0, hidden: false })); // not counted
  await assertFails(recording(bob, laugh)); // no document yet
  for (const bad of [{ uses: 5 }, { length: 16 }, { length: 0.2 }, { name: '' }, { name: 'x'.repeat(41) },
    { author: 'alice' }, { hidden: true }, { more: 1 }])
    await assertFails(addSound(bob, laugh, 1, serverTimestamp(), bad));
  await assertFails(addSound(bob, laugh, 0, serverTimestamp()));
  await assertSucceeds(addSound(bob, laugh, 1, serverTimestamp()));
  await assertFails(recording(alice, laugh));
  await assertFails(recording(bob, laugh, 1024 * 1024 + 1));
  await assertFails(recording(bob, laugh, 1000, 'video/mp4'));
  await assertSucceeds(recording(bob, laugh));
  await assertFails(recording(bob, laugh)); // never replaced
  const listen = (who) => getBytes(ref(who.storage, `sounds/bob/${laugh}.m4a`));
  await assertSucceeds(listen(alice));
  await assertFails(listen(guest));
  await assertFails(updateDoc(doc(bob.db, 'sounds', laugh), { uses: 100 }));
  await assertFails(deleteDoc(doc(alice.db, 'sounds', laugh)));
  // Five a day.
  const quota = doc(bob.db, 'soundQuota/bob');
  const { since } = (await getDocFromServer(quota)).data();
  await assertFails(addSound(bob, soundID(), 1, serverTimestamp())); // the day cannot be begun anew
  await assertFails(setDoc(quota, { last: laugh, count: 2, since }));
  await assertFails(deleteDoc(quota));
  for (const count of [2, 3, 4, 5]) await assertSucceeds(addSound(bob, soundID(), count, since));
  await assertFails(addSound(bob, soundID(), 6, since));
  await env.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), 'soundQuota/bob'), { since: Timestamp.fromMillis(Date.now() - 25 * 3600 * 1000) });
  });
  await assertSucceeds(addSound(bob, soundID(), 1, serverTimestamp()));
  // On a post.
  const own = { song: laugh, start: 0, words: false, title: 'Śmiech', artist: 'bob', owner: 'bob', length: 4.2 };
  const loud = soundID();
  await assertSucceeds(newPost(alice, loud, { music: own }));
  for (const bad of [{ ...own, owner: 'alice' }, { ...own, title: 'Cudze' }, { ...own, length: 5 }, { ...own, start: 1 },
    { ...own, song: soundID() }, { ...own, link: '/x' }])
    await assertFails(newPost(alice, soundID(), { music: bad }));
  // A report, and what happens to a hidden or a deleted sound.
  const complaint = { sound: laugh, author: 'bob', reporter: 'alice', reason: 'rights', created: serverTimestamp() };
  await assertSucceeds(setDoc(doc(alice.db, 'reports', soundID()), complaint));
  await assertFails(setDoc(doc(alice.db, 'reports', soundID()), { ...complaint, post: id }));
  await assertFails(setDoc(doc(alice.db, 'reports', soundID()), { ...complaint, sound: 'x' }));
  await env.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), 'sounds', laugh), { hidden: true });
  });
  await assertFails(listen(alice));
  await assertFails(newPost(alice, soundID(), { music: own }));
  await assertSucceeds(deleteDoc(doc(bob.db, 'sounds', laugh)));
  await assertSucceeds(updateDoc(doc(alice.db, 'posts', loud), { caption: 'Bez dźwięku' }));

  // Private accounts. Alice has friends only for Bob; Charlie is a stranger.
  await env.withSecurityRulesDisabled(async (admin) => {
    const db = admin.firestore();
    await setDoc(doc(db, 'users/alice/edges/bob'), { status: 'friend' });
    await setDoc(doc(db, 'users/bob/edges/alice'), { status: 'friend' });
    await deleteDoc(doc(db, 'users/alice/edges/charlie'));
    await deleteDoc(doc(db, 'users/charlie/edges/alice'));
  });
  const everybodys = (who) => getDocsFromServer(query(collection(who.db, 'posts'), where('audience', '==', 'all')));
  // How the app really asks: a page at a time, by person, by trend and by tag. People come by their ids or a nick's start.
  const page = [orderBy('published', 'desc'), limit(60)];
  const ask = (who, ...parts) => getDocsFromServer(query(collection(who.db, 'posts'), ...parts, ...page));
  await assertSucceeds(ask(bob, where('audience', '==', 'all')));
  await assertSucceeds(getDocsFromServer(query(collection(bob.db, 'posts'), where('audience', '==', 'all'), orderBy('trendHeat', 'desc'), limit(5))));
  await assertSucceeds(ask(bob, where('author', '==', 'alice'), where('audience', '==', 'all')));
  await assertSucceeds(ask(alice, where('author', '==', 'alice')));
  await assertSucceeds(ask(bob, where('challenge', '==', id), where('audience', '==', 'all')));
  await assertSucceeds(ask(bob, where('audience', '==', 'all'), where('tags', 'array-contains', 'kot')));
  await assertFails(ask(charlie, where('author', '==', 'alice')));
  await assertSucceeds(getDocsFromServer(query(collection(bob.db, 'users'), where(documentId(), 'in', ['alice', 'charlie']))));
  await assertSucceeds(getDocsFromServer(query(collection(bob.db, 'users'), where('handle', '>=', 'al'), where('handle', '<=', 'al\uf8ff'), limit(30))));
  await assertFails(getDocsFromServer(query(collection(guest.db, 'users'), where(documentId(), 'in', ['alice']))));
  const circle = (who) => getDocsFromServer(query(collection(who.db, 'posts'), where('author', '==', 'alice'), where('audience', '==', 'friends')));
  await assertSucceeds(everybodys(charlie));
  await assertFails(getDocsFromServer(collection(charlie.db, 'posts')));
  await assertSucceeds(getDocsFromServer(query(collection(alice.db, 'posts'), where('author', '==', 'alice'))));
  await assertSucceeds(read(charlie, main));
  // Alice closes her account: everything she has posted in the same write as the profile.
  const posted = (await getDocsFromServer(query(collection(alice.db, 'posts'), where('author', '==', 'alice')))).docs;
  const many = [];
  for (let i = 0; i < 25; i++) { many.push(randomUUID().toUpperCase()); await newPost(alice, many[i], {}); }
  const turn = (audience, value) => {
    const batch = writeBatch(alice.db);
    batch.update(profile(alice), { private: value });
    for (const key of [...posted.map((d) => d.id), ...many]) batch.update(doc(alice.db, 'posts', key), { audience });
    return batch.commit();
  };
  await assertFails(turn('friends', 'yes'));
  await assertFails(turn('nobody', true));
  await assertSucceeds(turn('friends', true));
  await assertFails(updateDoc(post(alice), { audience: 'all' }));
  await assertFails(newPost(alice, randomUUID().toUpperCase(), {}));
  await assertFails(setDoc(doc(alice.db, 'posts', randomUUID().toUpperCase()), {
    author: 'alice', caption: '', revision, likedBy: [], published: serverTimestamp() }));
  const quiet = randomUUID().toUpperCase();
  await assertSucceeds(newPost(alice, quiet, { audience: 'friends' }));
  await assertSucceeds(getDocFromServer(post(bob)));
  await assertSucceeds(read(bob, main));
  await assertSucceeds(circle(bob));
  // Held back by the back office: only the author sees it, and cannot open it again.
  const from = (audience) => env.withSecurityRulesDisabled((admin) => updateDoc(doc(admin.firestore(), 'posts', id), { audience }));
  await from('held');
  await assertFails(getDocFromServer(post(bob)));
  await assertFails(read(bob, main));
  await assertSucceeds(getDocFromServer(post(alice)));
  await assertSucceeds(read(alice, main));
  for (const change of [{ audience: 'friends' }, { audience: 'all' }, { caption: 'x' }]) await assertFails(updateDoc(post(alice), change));
  await from('friends');
  await assertSucceeds(setDoc(doc(bob.db, 'posts', id, 'likes', 'bob'), { uid: 'bob', at: serverTimestamp() }));
  await assertSucceeds(getDocsFromServer(collection(bob.db, 'posts', id, 'comments')));
  for (const refused of [
    () => getDocFromServer(post(charlie)), () => read(charlie, main), () => read(charlie, thumb), () => circle(charlie),
    () => getBytes(reelFile(charlie)),
    () => setDoc(doc(charlie.db, 'posts', id, 'likes', 'charlie'), { uid: 'charlie', at: serverTimestamp() }),
    () => getDocsFromServer(collection(charlie.db, 'posts', id, 'comments')),
    () => setDoc(doc(charlie.db, 'posts', id, 'comments', randomUUID().toUpperCase()), { author: 'charlie', text: 'Hej', created: serverTimestamp() }),
    () => updateDoc(doc(bob.db, 'posts', id), { audience: 'all' }),
    () => newPost(bob, randomUUID().toUpperCase(), { challenge: quiet }),
    () => newPost(alice, randomUUID().toUpperCase(), { audience: 'friends', challenge: duel }),
  ]) await assertFails(refused());
  if ((await everybodys(charlie)).docs.some((d) => d.get('author') === 'alice')) throw new Error('a closed post is listed');
  // Who sees the list of friends.
  const friendList = (who) => getDocsFromServer(query(collection(who.db, 'users/alice/edges'), where('status', '==', 'friend')));
  await assertSucceeds(friendList(alice));
  await assertSucceeds(friendList(bob));
  await assertFails(friendList(charlie));
  await assertFails(getDocsFromServer(collection(bob.db, 'users/alice/edges')));
  await assertFails(updateDoc(profile(alice), { friends: 'all' }));
  await assertSucceeds(updateDoc(profile(alice), { friends: 'everyone' }));
  await assertFails(friendList(charlie)); // a private account
  // Bob is no friend any more.
  await assertSucceeds(pair(alice, null, null));
  await assertFails(circle(bob));
  await assertFails(read(bob, main));
  await assertFails(friendList(bob));
  await assertSucceeds(turn('all', false));
  await assertSucceeds(read(charlie, main));
  await assertSucceeds(friendList(charlie));
  await assertSucceeds(updateDoc(profile(alice), { friends: 'nobody' }));
  await assertFails(friendList(charlie));

  // Drops. Alice and Bob are friends again, Charlie is a stranger.
  await env.withSecurityRulesDisabled(async (admin) => {
    await setDoc(doc(admin.firestore(), 'users/alice/edges/bob'), { status: 'friend' });
    await setDoc(doc(admin.firestore(), 'users/bob/edges/alice'), { status: 'friend' });
  });
  const near = randomUUID().toUpperCase(), wide = randomUUID().toUpperCase();
  const dropDoc = (who, key) => doc(who.db, 'drops', key);
  const drop = (who, key, extra = {}) => setDoc(dropDoc(who, key), {
    author: who.uid, caption: '', published: serverTimestamp(), revision, thumb: true, audience: 'close', ...extra });
  const dropFile = (who, key, name = main + '.jpg') => ref(who.storage, `drops/alice/${key}/${name}`);
  const place = (who, key, name = main + '.jpg', contentType = 'image/jpeg') =>
    uploadBytes(dropFile(who, key, name), new Uint8Array([0xff, 0xd8]), { contentType });
  for (const key of [near, wide]) await assertSucceeds(place(alice, key));
  await assertFails(place(bob, near, thumb + '.jpg'));
  await assertFails(place(alice, near, 'live.mp4', 'video/mp4'));
  await assertFails(getBytes(dropFile(bob, wide)));
  await assertSucceeds(drop(alice, near, { audience: 'friends', film: { length: 9, sound: true } }));
  await assertSucceeds(drop(alice, wide, { music: { song: 'song1', start: 3, words: false } }));
  for (const extra of [{ audience: 'x' }, { audience: 'all' }, { likedBy: [] }, { published: Timestamp.fromMillis(Date.now() + 86400000) },
    { film: { length: 90, sound: true } }, { challenge: id }]) await assertFails(drop(alice, randomUUID().toUpperCase(), extra));
  await assertFails(setDoc(dropDoc(bob, randomUUID().toUpperCase()), { author: 'alice', caption: '', published: serverTimestamp(), revision, audience: 'all' }));
  // `near` is for friends, `wide` for favourites: Bob is a friend, and becomes a favourite.
  const nearDrops = (who) => getDocsFromServer(query(collection(who.db, 'drops'), where('author', '==', 'alice'), where('audience', '==', 'friends')));
  await assertSucceeds(nearDrops(bob));
  await assertFails(nearDrops(charlie));
  await assertFails(getDocsFromServer(collection(charlie.db, 'drops')));
  const favourite = (who, other, uid = who.uid) => setDoc(doc(who.db, 'users', uid, 'close', other), { created: serverTimestamp() });
  const see = (who, key) => getDocFromServer(dropDoc(who, key));
  await assertSucceeds(see(bob, near));
  await assertFails(see(bob, wide));
  await assertFails(getBytes(dropFile(bob, wide)));
  await assertFails(favourite(alice, 'charlie'));
  await assertFails(favourite(bob, 'bob', 'alice'));
  await assertSucceeds(favourite(alice, 'bob'));
  await assertFails(getDocsFromServer(collection(bob.db, 'users/alice/close')));
  await assertSucceeds(getDocsFromServer(collection(alice.db, 'users/alice/close')));
  await assertSucceeds(see(bob, wide));
  await assertSucceeds(getBytes(dropFile(bob, wide)));
  await assertSucceeds(getBytes(dropFile(bob, near)));
  for (const key of [near, wide]) {
    await assertFails(getBytes(dropFile(charlie, key)));
    await assertFails(see(charlie, key));
  }
  const look = (who, key, uid = who.uid) => setDoc(doc(who.db, 'drops', key, 'seen', uid), { at: serverTimestamp() });
  await assertSucceeds(look(bob, near));
  await assertSucceeds(look(bob, wide));
  await assertFails(look(charlie, wide));
  await assertFails(look(charlie, wide, 'bob'));
  await assertFails(look(alice, wide));
  await assertSucceeds(getDocsFromServer(collection(alice.db, 'drops', wide, 'seen')));
  await assertFails(getDocsFromServer(collection(charlie.db, 'drops', wide, 'seen')));
  await assertFails(updateDoc(dropDoc(alice, wide), { audience: 'friends' }));
  await assertFails(updateDoc(dropDoc(alice, wide), { published: serverTimestamp() }));
  await assertFails(updateDoc(dropDoc(bob, wide), { audience: 'all' }));
  // A day later it is closed to everybody but its author.
  await env.withSecurityRulesDisabled((admin) => Promise.all([near, wide].map((key) =>
    updateDoc(doc(admin.firestore(), 'drops', key), { published: Timestamp.fromMillis(Date.now() - 24 * 3600000 - 5000) }))));
  await assertFails(getBytes(dropFile(bob, near)));
  await assertFails(getBytes(dropFile(bob, wide)));
  await assertFails(look(bob, wide));
  await assertSucceeds(getBytes(dropFile(alice, wide)));
  await assertFails(deleteDoc(dropDoc(bob, wide)));
  await assertSucceeds(deleteDoc(dropDoc(alice, wide)));

  await assertFails(deleteObject(path(bob, main)));
  await assertFails(deleteDoc(post(bob)));
  await assertSucceeds(deleteDoc(post(alice)));
  await assertFails(read(bob, main));
  await assertSucceeds(deleteObject(path(alice, main)));
  console.log('Firebase rules tests passed');
} finally {
  await env.cleanup();
}
