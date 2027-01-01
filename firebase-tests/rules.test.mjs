import { after, before, test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';
import { createMockUserToken } from '@firebase/util';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  collectionGroup,
  deleteDoc,
  doc,
  documentId,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  startAfter,
  Timestamp,
  updateDoc,
  writeBatch,
  where,
} from 'firebase/firestore';
import assert from 'node:assert/strict';

const projectId = 'demo-gymlog';
const first = 'a'.repeat(32);
const second = 'b'.repeat(32);
const users = ['A', 'B', 'unapproved', 'unverified', 'unsigned'];
let env;
const clients = {};

function workout(ownerUid, id, updates = {}) {
  return {
    ownerUid,
    id,
    schemaVersion: 1,
    startedAtMs: 1710000000000,
    completedAtMs: 1710000000020,
    isCompleted: true,
    exerciseIds: ['bench-press'],
    notes: null,
    exercises: [{
      exerciseId: 'bench-press',
      exerciseName: 'Bench press',
      notes: null,
      sets: [{
        id: 'a-synthetic-set',
        resistanceMode: null,
        weightKg: 60,
        repetitions: 12,
        assistanceKg: null,
        resistanceBand: null,
        durationSeconds: null,
        distanceMeters: null,
        speedKmh: null,
        averageHeartRateBpm: null,
        energyKcal: null,
      }],
    }],
    serverCreatedAt: serverTimestamp(),
    ...updates,
  };
}

function completed(db, uid = 'A', id = first) {
  return doc(db, 'users', uid, 'workouts', id);
}

function entries(db, uid = 'A') {
  return collection(db, 'users', uid, 'workouts');
}

async function setAdmission(uid, enabled, fractionalRepetitions, advancedMeasurements) {
  await env.withSecurityRulesDisabled(async (admin) => {
    const access = doc(admin.firestore(), 'syncAccess', uid);
    if (enabled === null) await deleteDoc(access);
    else await setDoc(access, { enabled, ...(fractionalRepetitions === undefined ? {} : { fractionalRepetitions }), ...(advancedMeasurements === undefined ? {} : { advancedMeasurements }) });
  });
}

before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Run the rules tests inside firebase emulators:exec');
  }
  env = await initializeTestEnvironment({
    projectId,
    firestore: { rules: await readFile(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
  await env.clearFirestore();
  for (const uid of users) {
    clients[uid] = uid === 'unsigned'
      ? env.unauthenticatedContext().firestore()
      : env.authenticatedContext(uid, {
        email: uid + '@example.test',
        email_verified: uid !== 'unverified',
      }).firestore();
  }
  for (const uid of ['A', 'B', 'unverified']) await setAdmission(uid, true);
});

after(async () => { await env?.cleanup(); });

test('verified, admitted A creates and retrieves an immutable workout', async () => {
  const target = completed(clients.A);
  await assertSucceeds(setDoc(target, workout('A', first)));
  const snapshot = await assertSucceeds(getDoc(target));
  assert.equal(snapshot.data().ownerUid, 'A');
  assert.equal(snapshot.data().exercises[0].sets[0].repetitions, 12);
  await assertFails(setDoc(target, workout('A', first)));
  await assertFails(updateDoc(target, { notes: 'changed' }));
  await assertFails(deleteDoc(target));
});

test('other accounts, unsigned, unverified and unapproved clients are denied', async () => {
  for (const uid of users.filter((uid) => uid !== 'A')) {
    const db = clients[uid];
    await assertFails(getDoc(completed(db)));
    await assertFails(getDocs(query(entries(db), limit(50))));
    await assertFails(setDoc(completed(db, 'A', second), workout('A', second)));
    await assertFails(updateDoc(completed(db), { notes: 'changed' }));
    await assertFails(deleteDoc(completed(db)));
    if (uid === 'B') continue;
    await assertFails(getDoc(completed(db, uid)));
    await assertFails(getDocs(query(entries(db, uid), limit(50))));
    await assertFails(setDoc(completed(db, uid), workout(uid, first)));
  }
});

test('admission is private to the verified owner and changes require administration', async () => {
  const a = doc(clients.A, 'syncAccess', 'A');
  const b = doc(clients.A, 'syncAccess', 'B');
  await assertSucceeds(getDoc(a));
  await assertFails(getDoc(b));
  await assertFails(getDoc(doc(clients.unverified, 'syncAccess', 'unverified')));
  await assertFails(getDocs(query(collection(clients.A, 'syncAccess'), limit(10))));
  await assertFails(updateDoc(a, { enabled: false }));
  await assertFails(deleteDoc(a));
  await assertFails(setDoc(b, { enabled: false }));
  await assertFails(setDoc(doc(clients.unapproved, 'syncAccess', 'unapproved'), { enabled: true }));
  for (const enabled of [false, null]) {
    await setAdmission('A', enabled);
    await assertFails(getDoc(completed(clients.A)));
    await assertFails(getDocs(query(entries(clients.A), limit(1))));
    await assertFails(setDoc(completed(clients.A, 'A', second), workout('A', second)));
  }
  await setAdmission('A', true);
});

test('top-level bounds, scalar types, path and server timestamp are enforced', async () => {
  const target = completed(clients.A, 'A', second);
  for (const patch of [
    { ownerUid: 'B' },
    { id: first },
    { schemaVersion: 2 },
    { schemaVersion: '1' },
    { isCompleted: false },
    { notes: 10 },
    { notes: 'n'.repeat(4097) },
    { startedAtMs: -1 },
    { startedAtMs: 1710000000000.5 },
    { completedAtMs: '1710000000020' },
    { completedAtMs: 1710000000000 - 1 },
    { completedAtMs: 8640000000000001 },
    { exerciseIds: [] },
    { exerciseIds: ['same', 'same'], exercises: [{}, {}] },
    { exercises: 'wrong' },
    { exercises: [] },
    { exerciseIds: Array.from({ length: 51 }, (_, i) => String(i)), exercises: Array(51).fill({}) },
    { serverCreatedAt: Timestamp.fromMillis(1) },
    { unexpected: null },
  ]) {
    await assertFails(setDoc(target, workout('A', second, patch)));
  }
  const missing = workout('A', second);
  delete missing.notes;
  await assertFails(setDoc(target, missing));
  await assertFails(setDoc(completed(clients.A, 'A', 'short'), workout('A', 'short')));
});

test('bounded owner query uses a stable descending tie-breaker across pages', async () => {
  await assertSucceeds(setDoc(completed(clients.A, 'A', second), workout('A', second)));
  const ordered = query(entries(clients.A), orderBy('completedAtMs', 'desc'), orderBy(documentId(), 'desc'));
  await assertFails(getDocs(ordered));
  await assertFails(getDocs(query(ordered, limit(51))));
  const page = await assertSucceeds(getDocs(query(ordered, limit(1))));
  assert.equal(page.docs[0].id, second);
  const next = await assertSucceeds(getDocs(query(ordered, startAfter(page.docs[0]), limit(1))));
  assert.equal(next.docs[0].id, first);
  await assertFails(getDocs(query(collectionGroup(clients.A, 'workouts'), limit(50))));
  await assertFails(getDoc(doc(clients.A, 'users', 'A')));
  await assertFails(setDoc(doc(clients.A, 'misc', 'A'), {}));
});

test('nested fields require application validation even after rules accept the envelope', async () => {
  const invalid = 'c'.repeat(32);
  const target = completed(clients.A, 'A', invalid);
  await assertSucceeds(setDoc(target, workout('A', invalid, {
    exercises: [{ exerciseId: 'bench-press', sets: [{ repetitions: -1 }] }],
  })));
  assert.equal((await assertSucceeds(getDoc(target))).data().exercises[0].sets[0].repetitions, -1);
});

test('fractional schema is opt-in, immutable, account-scoped and remains readable after pause', async () => {
  const id = 'd'.repeat(32);
  const next = 'e'.repeat(32);
  const v1 = 'f'.repeat(32);
  function fractional(uid, sessionId) {
    const data = workout(uid, sessionId, { schemaVersion: 2 });
    data.exercises[0].sets[0].repetitions = 4.5;
    return data;
  }
  const access = doc(clients.A, 'syncAccess', 'A');
  const target = completed(clients.A, 'A', id);
  await assertFails(setDoc(target, fractional('A', id)));
  await assertFails(updateDoc(access, { fractionalRepetitions: true }));
  await setAdmission('A', true, 'true');
  await assertFails(setDoc(target, fractional('A', id)));
  await setAdmission('A', true, true);
  try {
    await assertSucceeds(setDoc(target, fractional('A', id)));
    const stored = await assertSucceeds(getDoc(target));
    assert.equal(stored.data().schemaVersion, 2);
    assert.equal(stored.data().exercises[0].sets[0].repetitions, 4.5);
    await assertFails(setDoc(target, workout('A', id))); // old writer cannot replace it
    await assertFails(updateDoc(target, { schemaVersion: 1 }));
    await assertFails(deleteDoc(target));
    await assertFails(getDoc(completed(clients.B, 'A', id)));
    await assertFails(setDoc(completed(clients.B, 'A', next), fractional('A', next)));
    await assertFails(setDoc(completed(clients.B, 'B', next), fractional('B', next)));
    await setAdmission('unverified', true, true);
    await assertFails(setDoc(completed(clients.unverified, 'unverified', next),
      fractional('unverified', next)));
    const page = await assertSucceeds(getDocs(query(entries(clients.A), limit(50))));
    assert.equal(page.docs.find(row => row.id === id).data().exercises[0].sets[0].repetitions, 4.5);
    await setAdmission('A', true, false);
    await assertFails(setDoc(completed(clients.A, 'A', next), fractional('A', next)));
    assert.equal((await assertSucceeds(getDoc(target))).data().schemaVersion, 2);
    await assertSucceeds(setDoc(completed(clients.A, 'A', v1), workout('A', v1)));
    await setAdmission('A', false, true);
    await assertFails(setDoc(completed(clients.A, 'A', next), fractional('A', next)));
    await assertFails(getDoc(target));
  } finally {
    await setAdmission('A', true);
    await setAdmission('unverified', true);
  }
});

test('advanced schema requires both staged capabilities, is immutable and owner-scoped', async () => {
  const id = '1'.repeat(32);
  const next = '2'.repeat(32);
  const target = completed(clients.A, 'A', id);
  const access = doc(clients.A, 'syncAccess', 'A');
  function advanced(uid, sessionId) {
    const data = workout(uid, sessionId, { schemaVersion: 3 });
    data.exercises[0].sets[0].repetitions = 4.5;
    data.exercises[0].sets[0].restSeconds = 0;
    data.exercises[0].sets[0].cadenceRpm = 90.5;
    return data;
  }
  try {
    await assertFails(setDoc(target, advanced('A', id)));
    await assertFails(updateDoc(access, { advancedMeasurements: true }));
    await setAdmission('A', true, true, false);
    await assertFails(setDoc(target, advanced('A', id)));
    await setAdmission('A', true, false, true);
    await assertFails(setDoc(target, advanced('A', id)));
    await setAdmission('A', true, true, 'true');
    await assertFails(setDoc(target, advanced('A', id)));
    await setAdmission('A', true, true, true);
    await assertSucceeds(setDoc(target, advanced('A', id)));
    const stored = await assertSucceeds(getDoc(target));
    assert.equal(stored.data().schemaVersion, 3);
    assert.equal(stored.data().exercises[0].sets[0].restSeconds, 0);
    await assertFails(setDoc(target, workout('A', id)));
    await assertFails(updateDoc(target, { schemaVersion: 2 }));
    await assertFails(deleteDoc(target));
    await assertFails(getDoc(completed(clients.B, 'A', id)));
    await assertFails(setDoc(completed(clients.B, 'A', next), advanced('A', next)));
    await assertFails(setDoc(completed(clients.B, 'B', next), advanced('B', next)));
    await setAdmission('A', true, false, false);
    await assertFails(setDoc(completed(clients.A, 'A', next), advanced('A', next)));
    assert.equal((await assertSucceeds(getDoc(target))).data().schemaVersion, 3);
    await assertSucceeds(setDoc(completed(clients.A, 'A', next), workout('A', next)));
  } finally {
    await setAdmission('A', true);
  }
});

test('health records require separate admission capability and enforce body/fitness units and owner isolation', async () => {
  const health = (db,uid,id) => doc(db,'users',uid,'healthRecords',id);
  const scope = (db,uid) => collection(db,'users',uid,'healthRecords');
  const bodyId = 'c'.repeat(32);
  const fitnessId = 'd'.repeat(32);
  const body = (uid,id,changes={}) => ({
    schemaVersion:1,ownerUid:uid,id,kind:'body',date:'2025-01-03',notes:null,
    weightKg:82.5,bodyFatPercent:16.5,muscleMass:35.5,muscleUnit:'kg',
    visceralFat:7,visceralUnit:'synthetic scale',waistCm:null,
    serverCreatedAt:serverTimestamp(),...changes
  });
  const fitness = (uid,id,changes={}) => ({
    schemaVersion:1,ownerUid:uid,id,kind:'fitness',date:'2025-01-03',notes:null,
    testName:'KF1',maxSpeedKmh:12.5,vo2Max:42,vo2Unit:'ml/kg/min',vo2Source:'measured',durationSeconds:75,
    serverCreatedAt:serverTimestamp(),...changes
  });
  await setAdmission('A',true,true,true);
  await assertFails(setDoc(health(clients.A,'A',bodyId),body('A',bodyId)));
  await assertFails(getDocs(query(scope(clients.A,'A'),limit(50))));
  await env.withSecurityRulesDisabled(async (admin)=>{
    await setDoc(doc(admin.firestore(),'syncAccess','A'),{enabled:true,healthRecords:true});
    await setDoc(doc(admin.firestore(),'syncAccess','B'),{enabled:true,healthRecords:true});
  });
  await assertSucceeds(setDoc(health(clients.A,'A',bodyId),body('A',bodyId)));
  await assertSucceeds(setDoc(health(clients.A,'A',fitnessId),fitness('A',fitnessId)));
  await assertSucceeds(getDoc(health(clients.A,'A',bodyId)));
  const queried=await assertSucceeds(getDocs(query(scope(clients.A,'A'),orderBy('date','desc'),limit(50))));
  assert.equal(queried.size,2);
  await assertFails(getDocs(query(scope(clients.A,'A'),limit(51))));
  await assertFails(getDoc(health(clients.B,'A',bodyId)));
  await assertFails(getDocs(query(scope(clients.B,'A'),limit(50))));
  await assertFails(getDoc(health(clients.unverified,'A',bodyId)));
  await assertFails(setDoc(health(clients.B,'A',first),body('A',first)));
  await assertFails(setDoc(health(clients.A,'A',first),body('B',first)));
  await assertFails(updateDoc(health(clients.A,'A',bodyId),{weightKg:90}));
  await assertFails(deleteDoc(health(clients.A,'A',bodyId)));
  const invalid = [
    body('A',first,{bodyFatPercent:101}),
    body('A',first,{muscleUnit:null}),
    body('A',first,{muscleUnit:'percent',muscleMass:101}),
    body('A',first,{weightKg:-1}),
    body('A',first,{visceralFat:null}),
    body('A',first,{extra:'unexpected'}),
    fitness('A',first,{vo2Unit:'wrong'}),
    fitness('A',first,{durationSeconds:1.5}),
    fitness('A',first,{vo2Source:'guessed'}),
    fitness('A',first,{vo2Max:null}),
  ];
  for (const candidate of invalid) await assertFails(setDoc(health(clients.A,'A',first),candidate));
  await assertSucceeds(setDoc(health(clients.A,'A',first),body('A',first,{
    weightKg:null,bodyFatPercent:null,muscleMass:null,muscleUnit:null,visceralFat:null,visceralUnit:null,waistCm:null
  })));
  await assertFails(setDoc(completed(clients.A,'A',bodyId),body('A',bodyId)));
  await setAdmission('A',true,true,true);
  await assertFails(getDoc(health(clients.A,'A',bodyId)));
});

test('deletion opt-in replaces only an owned workout with a minimal immutable marker', async () => {
  const id = '3'.repeat(32);
  const absent = '4'.repeat(32);
  const target = completed(clients.A, 'A', id);
  const marker = (id, changes = {}) => ({schemaVersion: 4, ownerUid: 'A', id,
    completedAtMs: 1710000000020, serverDeletedAt: serverTimestamp(), ...changes});
  await setAdmission('A', true);
  await assertSucceeds(setDoc(target, workout('A', id)));
  await assertFails(setDoc(target, marker(id)));
  await assertFails(setDoc(completed(clients.A, 'A', absent), marker(absent)));
  await assertFails(updateDoc(doc(clients.A, 'syncAccess', 'A'), {workoutDeletion: true}));
  await env.withSecurityRulesDisabled(async (admin) => {
    await updateDoc(doc(admin.firestore(), 'syncAccess', 'A'), {workoutDeletion: true});
  });
  await assertFails(setDoc(completed(clients.B, 'A', id), marker(id)));
  await assertFails(setDoc(completed(clients.unsigned, 'A', id), marker(id)));
  await assertFails(setDoc(target, marker(id, {completedAtMs: 1710000000021})));
  await assertFails(setDoc(target, marker(id, {ownerUid: 'B'})));
  await assertFails(setDoc(target, marker(id, {notes: 'not minimal'})));
  await assertFails(setDoc(target, marker(id, {serverDeletedAt: Timestamp.fromMillis(10)})));
  await assertSucceeds(setDoc(target, marker(id)));
  const deleted = (await assertSucceeds(getDoc(target))).data();
  assert.deepEqual(Object.keys(deleted).sort(), ['completedAtMs','id','ownerUid','schemaVersion','serverDeletedAt'].sort());
  await assertSucceeds(setDoc(completed(clients.A, 'A', absent), marker(absent)));
  await assertFails(setDoc(target, workout('A', id)));
  await assertFails(setDoc(target, marker(id)));
  await assertFails(deleteDoc(target));
  await setAdmission('A', true); // pause deletion capability
  await assertSucceeds(getDoc(target));
  await assertSucceeds(getDocs(query(entries(clients.A), orderBy('completedAtMs', 'desc'), limit(50))));
  await assertFails(setDoc(completed(clients.A, 'A', absent), workout('A', absent)));
  await assertFails(getDoc(completed(clients.B, 'A', id)));
  await assertFails(deleteDoc(target));
});

test('completed workout editing is independently gated, monotonic, provenance-preserving and tombstone safe', async () => {
  const id = '5'.repeat(32);
  const absent = '6'.repeat(32);
  const target = completed(clients.A, 'A', id);
  await setAdmission('A', true);
  await assertSucceeds(setDoc(target, workout('A', id)));
  const {serverCreatedAt, ...original} = (await getDoc(target)).data();
  const edit = (revision, current = {...original, notes: 'Synthetic edit'}, prior = original) => ({
    schemaVersion: 5, ownerUid: 'A', id, completedAtMs: original.completedAtMs,
    revision, current, original: prior, serverCreatedAt, serverEditedAt: serverTimestamp(),
  });
  await assertFails(setDoc(target, edit(1)));
  await assertFails(updateDoc(doc(clients.A, 'syncAccess', 'A'), {workoutEditing: true}));
  await env.withSecurityRulesDisabled(async (admin) => {
    await updateDoc(doc(admin.firestore(), 'syncAccess', 'A'), {workoutEditing: true});
  });
  await assertFails(setDoc(completed(clients.B, 'A', id), edit(1)));
  await assertFails(setDoc(target, edit(2)));
  await assertFails(setDoc(target, edit(1, {...original, startedAtMs: original.startedAtMs - 1})));
  await assertFails(setDoc(target, edit(1, original, {...original, notes: 'tampered'})));
  await assertFails(setDoc(target, edit(1, {...original, schemaVersion: 2})));
  await assertSucceeds(setDoc(target, edit(1)));
  await assertFails(setDoc(target, edit(1)));
  await assertFails(setDoc(target, edit(2, original, {...original, notes: 'tampered'})));
  await assertSucceeds(setDoc(target, edit(2, {...original, notes: 'Synthetic edit two'})));
  await assertFails(setDoc(target, workout('A', id)));
  await assertFails(getDoc(completed(clients.B, 'A', id)));
  const pendingContent = {...original, id: absent};
  const pending = {...edit(1, {...pendingContent, notes: 'Pending edit'}, pendingContent), id: absent, serverCreatedAt: serverTimestamp()};
  await assertFails(setDoc(completed(clients.A, 'A', absent), {...pending, revision: 2}));
  await assertSucceeds(setDoc(completed(clients.A, 'A', absent), pending));
  await setAdmission('A', true);
  await assertSucceeds(getDoc(target));
  await assertFails(setDoc(target, edit(3)));
  await env.withSecurityRulesDisabled(async (admin) => {
    await updateDoc(doc(admin.firestore(), 'syncAccess', 'A'), {workoutEditing: true, workoutDeletion: true});
  });
  await assertSucceeds(setDoc(target, {schemaVersion: 4, ownerUid: 'A', id, completedAtMs: original.completedAtMs, serverDeletedAt: serverTimestamp()}));
  await assertFails(setDoc(target, edit(3)));
  await assertFails(deleteDoc(target));
  await setAdmission('A', true);
});

test('trainer self-selection and private client profile isolation, revision and rollout', async () => {
  const role = uid => ({schemaVersion: 1, ownerUid: uid, role: 'trainer', createdAt: serverTimestamp()});
  const roleDoc = (db, uid) => doc(db, 'trainerProfiles', uid);
  const clientDoc = (db, uid, id = first) => doc(db, 'trainerProfiles', uid, 'clients', id);
  const client = (uid, id = first, extra = {}) => ({
    schemaVersion: 1, trainerUid: uid, id, name: 'Synthetic client',
    contact: null, notes: null, archived: false, revision: 0,
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(), ...extra
  });
  const a = clients.A;
  const b = clients.B;
  const setGate = async (uid, enabled) => env.withSecurityRulesDisabled(async admin => {
    await setDoc(doc(admin.firestore(), 'syncAccess', uid), {enabled: true, trainerRoster: enabled}, {merge: true});
  });
  try {
    await assertFails(setDoc(roleDoc(a, 'A'), role('A')));
    await setGate('A', true);
    await setGate('B', true);
    await setGate('unverified', true);
    await assertFails(setDoc(roleDoc(clients.unverified, 'unverified'), role('unverified')));
    await assertFails(setDoc(roleDoc(a, 'B'), role('B')));
    await assertFails(setDoc(roleDoc(a, 'A'), role('B')));
    await assertFails(setDoc(roleDoc(a, 'A'), {...role('A'), admin: true}));
    await assertFails(setDoc(clientDoc(a, 'A'), client('A')));
    await assertSucceeds(setDoc(roleDoc(a, 'A'), role('A')));
    await assertSucceeds(setDoc(roleDoc(b, 'B'), role('B')));
    await assertFails(getDoc(roleDoc(b, 'A')));
    await assertFails(getDocs(collection(a, 'trainerProfiles')));
    await assertFails(updateDoc(roleDoc(a, 'A'), {role: 'administrator'}));
    await assertSucceeds(setDoc(clientDoc(a, 'A'), client('A')));
    await assertSucceeds(setDoc(clientDoc(b, 'B'), client('B')));
    await assertFails(setDoc(clientDoc(a, 'B', second), client('B', second)));
    await assertFails(setDoc(clientDoc(a, 'A', second), client('A', second, {linkedUid: 'B'})));
    await assertFails(setDoc(clientDoc(a, 'A', second), client('A', second, {name: ''})));
    await assertFails(setDoc(clientDoc(a, 'A', second), client('A', second, {name: '   '})));
    // Rules must never admit a row the strict Flutter decoder cannot read.
    for (const [field, values] of Object.entries({
      name: [' Synthetic client ', '\u00a0Name', 'Name\u3000', '\ud83d\ude00'.repeat(121)],
      contact: ['   ', '\u2003', 'Contact\t', '\ufeffContact'],
      notes: [' Example ', '\nNotes', 'Notes\u2028', '\u0085'],
    })) {
      for (const value of values) {
        await assertFails(setDoc(clientDoc(a, 'A', second), client('A', second, {[field]: value})));
      }
    }
    await assertSucceeds(setDoc(clientDoc(a, 'A', second), client('A', second, {
      name: 'Željko Čćđšž',
      contact: 'Kontakt 123',
      notes: 'Prvi red\nDrugi red',
    })));
    const valid = await assertSucceeds(getDoc(clientDoc(a, 'A', second)));
    assert.equal(valid.data().notes, 'Prvi red\nDrugi red');
    // Firestore string.size() counts UTF-16 units (supplementary characters
    // consume two), the same contract as the Dart model.
    await assertSucceeds(updateDoc(clientDoc(a, 'A', second), {
      name: '😀'.repeat(60), revision: 1, updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(clientDoc(a, 'A', second), {
      name: '😀'.repeat(61), revision: 2, updatedAt: serverTimestamp(),
    }));
    await assertFails(getDoc(clientDoc(b, 'A')));
    await assertFails(getDoc(clientDoc(clients.unsigned, 'A')));
    await assertFails(getDocs(query(collection(b, 'trainerProfiles', 'A', 'clients'), limit(50))));
    await assertFails(getDocs(collection(a, 'trainerProfiles', 'A', 'clients')));
    await assertFails(getDocs(query(collectionGroup(a, 'clients'), limit(50))));
    const list = await assertSucceeds(getDocs(query(collection(a, 'trainerProfiles', 'A', 'clients'), limit(50))));
    assert.equal(list.size, 2);
    await assertFails(updateDoc(clientDoc(a, 'A'), {name: 'Without revision', updatedAt: serverTimestamp()}));
    await assertSucceeds(updateDoc(clientDoc(a, 'A'), {name: 'Renamed', revision: 1, updatedAt: serverTimestamp()}));
    await assertFails(updateDoc(clientDoc(a, 'A'), {notes: 'Stale', revision: 1, updatedAt: serverTimestamp()}));
    await assertFails(updateDoc(clientDoc(a, 'A'), {trainerUid: 'B', revision: 2, updatedAt: serverTimestamp()}));
    await assertSucceeds(updateDoc(clientDoc(a, 'A'), {archived: true, revision: 2, updatedAt: serverTimestamp()}));
    await assertFails(deleteDoc(clientDoc(a, 'A')));
    await assertFails(deleteDoc(roleDoc(a, 'A')));
    await setGate('A', false);
    await assertFails(getDoc(clientDoc(a, 'A')));
    await assertFails(updateDoc(clientDoc(a, 'A'), {archived: false, revision: 3, updatedAt: serverTimestamp()}));
    await setGate('A', true);
    await assertSucceeds(updateDoc(clientDoc(a, 'A'), {archived: false, revision: 3, updatedAt: serverTimestamp()}));
    const workoutId = 'f0'.repeat(16);
    await assertSucceeds(setDoc(completed(a, 'A', workoutId), workout('A', workoutId)));
    await assertFails(getDoc(completed(b, 'A', workoutId)));
  } finally {
    await env.withSecurityRulesDisabled(async admin => {
      for (const uid of ['A', 'B']) {
        await deleteDoc(clientDoc(admin.firestore(), uid));
        await deleteDoc(clientDoc(admin.firestore(), uid, second));
        await deleteDoc(roleDoc(admin.firestore(), uid));
      }
      await deleteDoc(completed(admin.firestore(), 'A', 'f0'.repeat(16)));
    });
    for (const uid of ['A', 'B', 'unverified']) await setGate(uid, false);
  }
});

test('coaching subjects require owned active client and separate gate; workout/health paths never alias personal records', async () => {
  const a = clients.A;
  const b = clients.B;
  const ids = ['71'.repeat(16), '72'.repeat(16)];
  const workoutId = '73'.repeat(16);
  const healthId = '74'.repeat(16);
  const fitnessId = '75'.repeat(16);
  const role = uid => ({schemaVersion: 1, ownerUid: uid, role: 'trainer', createdAt: serverTimestamp()});
  const roleDoc = (db, uid) => doc(db, 'trainerProfiles', uid);
  const roster = (db, uid, id) => doc(roleDoc(db, uid), 'clients', id);
  const subject = (db, uid, id) => doc(roleDoc(db, uid), 'coachingSubjects', id);
  const session = (db, uid, id, sid = workoutId) => doc(subject(db, uid, id), 'workouts', sid);
  const health = (db, uid, id, sid = healthId) => doc(subject(db, uid, id), 'healthRecords', sid);
  const client = (uid, id) => ({schemaVersion: 1, trainerUid: uid, id, name: 'Synthetic client', contact: null,
    notes: null, archived: false, revision: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp()});
  const acl = (uid, id, extra = {}) => ({schemaVersion: 1, trainerUid: uid, clientId: id,
    state: 'unlinked', linkedUid: null, createdAt: serverTimestamp(), ...extra});
  const gate = async (uid, enabled) => env.withSecurityRulesDisabled(async admin => {
    await setDoc(doc(admin.firestore(), 'syncAccess', uid), {
      enabled: true, trainerRoster: true, coachingWorkspace: enabled,
      fractionalRepetitions: true, advancedMeasurements: true, healthRecords: true,
      workoutEditing: true, workoutDeletion: true,
    });
  });
  const body = uid => ({schemaVersion:1,ownerUid:uid,id:healthId,kind:'body',
    date:'2025-01-03',notes:null,weightKg:82.5,bodyFatPercent:16.5,muscleMass:null,
    muscleUnit:null,visceralFat:null,visceralUnit:null,waistCm:null,serverCreatedAt:serverTimestamp()});
  const fitness = uid => ({schemaVersion:1,ownerUid:uid,id:fitnessId,kind:'fitness',
    date:'2025-01-03',notes:null,testName:'KF1',maxSpeedKmh:12.5,vo2Max:42,
    vo2Unit:'ml/kg/min',vo2Source:'measured',durationSeconds:75,serverCreatedAt:serverTimestamp()});
  try {
    await gate('A', false);
    await gate('B', true);
    await assertSucceeds(setDoc(roleDoc(a,'A'), role('A')));
    await assertSucceeds(setDoc(roleDoc(b,'B'), role('B')));
    for (const id of ids) await assertSucceeds(setDoc(roster(a,'A',id),client('A',id)));
    await assertSucceeds(setDoc(roster(b,'B',ids[0]),client('B',ids[0])));
    await assertFails(getDoc(subject(a,'A',ids[0])));
    await assertFails(setDoc(subject(a,'A',ids[0]),acl('A',ids[0])));
    await gate('A', true);
    await assertSucceeds(getDoc(subject(a,'A',ids[0])));
    await assertFails(setDoc(session(a,'A',ids[0]),workout('A',workoutId)));
    await assertFails(setDoc(subject(a,'A','76'.repeat(16)),acl('A','76'.repeat(16))));
    await assertFails(setDoc(subject(b,'A',ids[0]),acl('A',ids[0])));
    await assertFails(setDoc(subject(a,'A',ids[0]),acl('A',ids[0],{linkedUid:'B'})));
    for (const id of ids) await assertSucceeds(setDoc(subject(a,'A',id),acl('A',id)));
    await assertSucceeds(setDoc(subject(b,'B',ids[0]),acl('B',ids[0])));
    const xa = workout('A',workoutId,{schemaVersion:2});
    xa.exercises[0].sets[0].repetitions=5.5;
    await assertSucceeds(setDoc(session(a,'A',ids[0]), xa));
    const xb = workout('A',workoutId,{schemaVersion:3});
    xb.exercises[0].sets[0].durationSeconds=75;
    await assertSucceeds(setDoc(session(a,'A',ids[1]), xb));
    await assertSucceeds(setDoc(session(b,'B',ids[0]), workout('B',workoutId)));
    assert.equal((await getDoc(session(a,'A',ids[0]))).data().exercises[0].sets[0].repetitions,5.5);
    assert.equal((await getDoc(session(a,'A',ids[1]))).data().exercises[0].sets[0].durationSeconds,75);
    assert.equal((await getDoc(completed(a,'A',workoutId))).exists(),false);
    await assertSucceeds(setDoc(completed(a,'A',workoutId),workout('A',workoutId)));
    await assertFails(getDoc(session(b,'A',ids[0])));
    await assertFails(setDoc(session(b,'A',ids[0],'77'.repeat(16)),workout('A','77'.repeat(16))));
    await assertFails(getDocs(query(collection(subject(b,'A',ids[0]),'workouts'),limit(50))));
    await assertFails(getDocs(query(collectionGroup(a,'workouts'),limit(50))));
    await assertFails(setDoc(session(a,'A',ids[0],'77'.repeat(16)),workout('B','77'.repeat(16))));
    const {serverCreatedAt,...original}=(await getDoc(session(a,'A',ids[0]))).data();
    const edit={schemaVersion:5,ownerUid:'A',id:workoutId,completedAtMs:original.completedAtMs,
      revision:1,current:{...original,notes:'Synthetic coaching edit'},original,serverCreatedAt,serverEditedAt:serverTimestamp()};
    await assertSucceeds(setDoc(session(a,'A',ids[0]),edit));
    const editedId='78'.repeat(16);
    const importedOriginal={...original,id:editedId};
    const importedEdit={...edit,id:editedId,original:importedOriginal,
      current:{...importedOriginal,notes:'Already-edited offline workout'},
      serverCreatedAt:serverTimestamp(),serverEditedAt:serverTimestamp()};
    await assertSucceeds(setDoc(session(a,'A',ids[0],editedId),importedEdit));
    const edit2={...edit,revision:2,current:{...edit.current,notes:'Second revision'},serverEditedAt:serverTimestamp()};
    await assertFails(setDoc(session(a,'A',ids[0]),{...edit2,original:{...original,notes:'Changed provenance'}}));
    await assertSucceeds(setDoc(session(a,'A',ids[0]),edit2));
    await assertFails(setDoc(session(a,'A',ids[0]),{...edit,serverEditedAt:serverTimestamp()}));
    await assertSucceeds(setDoc(session(a,'A',ids[0]),{schemaVersion:4,ownerUid:'A',id:workoutId,completedAtMs:original.completedAtMs,serverDeletedAt:serverTimestamp()}));
    assert.equal((await getDoc(completed(a,'A',workoutId))).data().schemaVersion,1);
    await assertFails(setDoc(session(a,'A',ids[0]),xa));
    await assertSucceeds(setDoc(health(a,'A',ids[0]),body('A')));
    await assertSucceeds(setDoc(health(a,'A',ids[0],fitnessId),fitness('A')));
    assert.equal((await getDoc(health(a,'A',ids[1]))).exists(),false);
    await assertFails(getDoc(health(b,'A',ids[0])));
    await assertFails(setDoc(health(a,'A',ids[1]),body('B')));
    await assertFails(updateDoc(subject(a,'A',ids[0]),{state:'linked',linkedUid:'B'}));
    await assertFails(deleteDoc(subject(a,'A',ids[0])));
    await assertSucceeds(updateDoc(roster(a,'A',ids[0]),{archived:true,revision:1,updatedAt:serverTimestamp()}));
    await assertFails(getDoc(session(a,'A',ids[0])));
    await assertFails(setDoc(session(a,'A',ids[0],'77'.repeat(16)),workout('A','77'.repeat(16))));
    await assertSucceeds(getDoc(session(a,'A',ids[1])));
    await assertSucceeds(updateDoc(roster(a,'A',ids[0]),{archived:false,revision:2,updatedAt:serverTimestamp()}));
    await assertSucceeds(getDoc(health(a,'A',ids[0])));
    await gate('A', false);
    await assertFails(getDoc(session(a,'A',ids[0])));
    await assertSucceeds(getDoc(completed(a,'A',workoutId)));
    await gate('A', true);
    // Future linked subjects are deliberately unreadable by the old trainer reader.
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(subject(admin.firestore(),'A',ids[0]),{state:'linked',linkedUid:'B'});
    });
    await assertFails(getDoc(subject(a,'A',ids[0])));
    await assertFails(getDoc(health(a,'A',ids[0])));
    await assertFails(getDoc(health(b,'A',ids[0])));
  } finally {
    await env.withSecurityRulesDisabled(async admin => {
      const db=admin.firestore();
      for (const uid of ['A','B']) {
        for (const id of ids) {
          await deleteDoc(session(db,uid,id));
          await deleteDoc(session(db,uid,id,'78'.repeat(16)));
          await deleteDoc(health(db,uid,id));
          await deleteDoc(health(db,uid,id,fitnessId));
          await deleteDoc(subject(db,uid,id));
          await deleteDoc(roster(db,uid,id));
        }
        await deleteDoc(roleDoc(db,uid));
      }
      await deleteDoc(completed(db,'A',workoutId));
    });
    await setAdmission('A',true);
    await setAdmission('B',true);
  }
});


test('explicit consent atomically links exact subject, isolates personal data, and revokes future trainer access', async () => {
  const a=clients.A, b=clients.B;
  const c=env.authenticatedContext('C',{email:'C@example.test',email_verified:true}).firestore();
  const id='81'.repeat(16), other='82'.repeat(16);
  const token='83'.repeat(16), alternate='84'.repeat(16), expired='85'.repeat(16), cancelled='86'.repeat(16);
  const sid='87'.repeat(16), additional='88'.repeat(16), editedId='8a'.repeat(16), healthId='8b'.repeat(16);

  const role=(db,uid)=>doc(db,'trainerProfiles',uid);
  const roster=(db,uid,cid)=>doc(role(db,uid),'clients',cid);
  const subject=(db,uid,cid)=>doc(role(db,uid),'coachingSubjects',cid);
  const invite=(db,t)=>doc(db,'coachingInvites',t);
  const member=(db,uid,t)=>doc(db,'users',uid,'coachingMemberships',t);
  const session=(db,uid,cid,wid=sid)=>doc(subject(db,uid,cid),'workouts',wid);
  const health=(db,uid,cid)=>doc(subject(db,uid,cid),'healthRecords',healthId);
  const body={schemaVersion:1,ownerUid:'A',id:healthId,kind:'body',
    date:'2025-01-03',notes:null,weightKg:82.5,bodyFatPercent:16.5,muscleMass:null,
    muscleUnit:null,visceralFat:null,visceralUnit:null,waistCm:null,serverCreatedAt:serverTimestamp()};

  const gate=async(uid,link)=>env.withSecurityRulesDisabled(async ctx=>{
    await setDoc(doc(ctx.firestore(),'syncAccess',uid),{enabled:true,trainerRoster:true,coachingWorkspace:true,
      coachingLink:link, fractionalRepetitions:true, advancedMeasurements:true,healthRecords:true,
      workoutEditing:true,workoutDeletion:true});
  });
  const start=(cid)=>({schemaVersion:1,trainerUid:'A',clientId:cid,state:'open',
    createdAt:serverTimestamp(),expiresAt:Timestamp.fromMillis(Date.now()+3600000),claimedUid:null,claimedAt:null});
  const claim=(db,uid,t,cid=id,opts={})=>{
    const batch=writeBatch(db);
    if(!opts.skipInvite) batch.update(invite(db,t),{state:'claimed',claimedUid:uid,claimedAt:serverTimestamp()});
    if(!opts.skipSubject) batch.update(subject(db,'A',cid),{schemaVersion:2,state:'linked',linkedUid:uid,
      inviteId:t,linkedAt:serverTimestamp(),revokedAt:null});
    if(!opts.skipMember) batch.set(member(db,uid,t),{schemaVersion:1,clientUid:uid,trainerUid:'A',
      clientId:cid,inviteId:t,linkedAt:serverTimestamp()});
    return batch.commit();
  };
  try {
    await gate('A',false); await gate('B',false); await gate('C',true);
    await assertSucceeds(setDoc(role(a,'A'),{schemaVersion:1,ownerUid:'A',role:'trainer',createdAt:serverTimestamp()}));
    for(const cid of [id,other]) {
      await assertSucceeds(setDoc(roster(a,'A',cid),{schemaVersion:1,trainerUid:'A',id:cid,name:'Synthetic only',contact:'PRIVATE',notes:'PRIVATE',archived:false,revision:0,createdAt:serverTimestamp(),updatedAt:serverTimestamp()}));
      await assertSucceeds(setDoc(subject(a,'A',cid),{schemaVersion:1,trainerUid:'A',clientId:cid,state:'unlinked',linkedUid:null,createdAt:serverTimestamp()}));
    }
    await assertSucceeds(setDoc(session(a,'A',id),workout('A',sid)));
    await assertSucceeds(setDoc(health(a,'A',id),body));
    await assertFails(getDoc(health(b,'A',id)));
    await assertSucceeds(setDoc(completed(b,'B',sid),workout('B',sid)));
    await assertFails(setDoc(invite(a,token),start(id)));
    await gate('A',true);
    for(const t of [token,alternate,cancelled]) await assertSucceeds(setDoc(invite(a,t),start(id)));
    await assertFails(getDoc(invite(b,token)));
    await gate('B',true);
    await assertSucceeds(getDoc(invite(b,token)));
    await assertFails(getDocs(query(collection(b,'coachingInvites'),limit(50))));
    await assertFails(getDoc(subject(b,'A',id)));
    await assertFails(getDoc(roster(b,'A',id)));
    await assertFails(getDoc(session(b,'A',id)));
    await assertFails(getDoc(completed(a,'B',sid)));
    await assertSucceeds(updateDoc(invite(a,cancelled),{state:'cancelled'}));
    await assertFails(getDoc(invite(b,cancelled)));
    await assertFails(claim(b,'B',cancelled));
    await env.withSecurityRulesDisabled(async ctx=>setDoc(invite(ctx.firestore(),expired),
      {...start(id),createdAt:Timestamp.fromMillis(Date.now()-7200000),expiresAt:Timestamp.fromMillis(Date.now()-3600000)}));
    await assertFails(getDoc(invite(b,expired)));
    await assertFails(claim(b,'B',expired));
    await assertFails(claim(b,'B',token,id,{skipInvite:true}));
    await assertFails(claim(b,'B',token,id,{skipSubject:true}));
    await assertFails(claim(b,'B',token,id,{skipMember:true}));
    await assertFails(claim(c,'B',token));
    await assertFails(claim(a,'A',token));
    await assertFails(claim(b,'B',token,other));
    await assertSucceeds(runTransaction(b,async tx=>{
      const existing=await tx.get(member(b,'B',token));
      assert.equal(existing.exists(),false);
      const inv=(await tx.get(invite(b,token))).data();
      assert.equal(inv.clientId,id);
      tx.update(invite(b,token),{state:'claimed',claimedUid:'B',claimedAt:serverTimestamp()});
      tx.update(subject(b,'A',id),{schemaVersion:2,state:'linked',linkedUid:'B',inviteId:token,
        linkedAt:serverTimestamp(),revokedAt:null});
      tx.set(member(b,'B',token),{schemaVersion:1,clientUid:'B',trainerUid:'A',clientId:id,inviteId:token,linkedAt:serverTimestamp()});
    }));
    await assertFails(getDoc(invite(c,alternate)));
    await assertSucceeds(getDoc(health(b,'A',id)));
    await assertFails(getDoc(health(c,'A',id)));
    await assertFails(setDoc(health(b,'A',other),body));
    await gate('B',false);
    await assertFails(getDoc(health(b,'A',id)));
    await assertFails(getDoc(session(b,'A',id)));
    await gate('B',true);
    await gate('A',false);
    await assertFails(getDoc(session(a,'A',id)));
    await assertSucceeds(getDoc(session(b,'A',id)));
    await gate('A',true);

    assert.equal((await getDoc(member(b,'B',token))).data().clientId,id);
    assert.equal((await getDoc(subject(b,'A',id))).data().linkedUid,'B');
    assert.equal((await getDoc(session(b,'A',id))).data().ownerUid,'A');
    assert.equal((await getDoc(completed(b,'B',sid))).data().ownerUid,'B');
    await assertFails(getDoc(member(c,'B',token)));
    await assertFails(getDoc(session(c,'A',id)));
    await assertFails(getDoc(session(b,'A',other)));
    await assertFails(getDoc(roster(b,'A',id)));
    await assertFails(getDocs(query(collectionGroup(b,'workouts'),limit(50))));
    await assertFails(claim(c,'C',alternate));
    await assertFails(claim(b,'B',token));
    await assertFails(setDoc(session(b,'A',id,additional),workout('A',additional)));
    await assertSucceeds(setDoc(session(a,'A',id,additional),workout('A',additional)));
    await assertSucceeds(getDoc(session(b,'A',id,additional)));
    const {serverCreatedAt,...original}=(await getDoc(session(a,'A',id,additional))).data();
    const edit={schemaVersion:5,ownerUid:'A',id:additional,completedAtMs:original.completedAtMs,
      revision:1,current:{...original,notes:'Linked edit'},original,serverCreatedAt,serverEditedAt:serverTimestamp()};
    await assertSucceeds(setDoc(session(a,'A',id,additional),edit));
    await assertSucceeds(setDoc(session(a,'A',id,additional),{...edit,revision:2,
      current:{...edit.current,notes:'Linked revision 2'},serverEditedAt:serverTimestamp()}));
    const editedOriginal={...original,id:editedId};
    await assertSucceeds(setDoc(session(a,'A',id,editedId),{...edit,id:editedId,original:editedOriginal,
      current:{...editedOriginal,notes:'Linked offline edit'},serverCreatedAt:serverTimestamp(),serverEditedAt:serverTimestamp()}));
    assert.equal((await getDoc(session(b,'A',id,additional))).data().revision,2);
    assert.equal((await getDoc(session(b,'A',id,editedId))).data().original.id,editedId);

    await assertSucceeds(updateDoc(subject(b,'A',id),{state:'revoked',revokedAt:serverTimestamp()}));
    await assertFails(getDoc(session(a,'A',id)));
    assert.equal((await getDoc(subject(a,'A',id))).data().state,'revoked');
    await assertFails(setDoc(session(a,'A',id,'89'.repeat(16)),workout('A','89'.repeat(16))));
    await assertSucceeds(getDoc(session(b,'A',id)));
    await assertSucceeds(getDoc(health(b,'A',id)));
    await assertFails(getDoc(health(a,'A',id)));
    assert.equal((await getDoc(subject(b,'A',id))).data().state,'revoked');
    await assertFails(updateDoc(subject(b,'A',id),{state:'linked',revokedAt:null}));
    await assertFails(claim(c,'C',alternate));
  } finally {
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      for(const cid of [id,other]) {
        for(const wid of [sid,additional,editedId,'89'.repeat(16)]) await deleteDoc(session(db,'A',cid,wid));
        await deleteDoc(health(db,'A',cid));
        await deleteDoc(subject(db,'A',cid)); await deleteDoc(roster(db,'A',cid));
      }
      for(const t of [token,alternate,expired,cancelled]) {
        await deleteDoc(invite(db,t)); for(const uid of ['A','B','C']) await deleteDoc(member(db,uid,t));
      }
      await deleteDoc(role(db,'A')); await deleteDoc(completed(db,'B',sid));
      await deleteDoc(doc(db,'syncAccess','C'));
    });
    await setAdmission('A',true); await setAdmission('B',true);
  }
});

test('custom catalog is owner-only, default-off, bounded and immutable', async () => {
  const nameKey = 'c'.repeat(32);
  const own = doc(clients.A, 'users', 'A', 'customExercises', nameKey);
  const data = {
    schemaVersion: 1, id: 'custom-v1:cardio:fullBody:' + nameKey,
    name: 'Synthetic interval', nameKey, profile: 'cardio', muscleGroup: 'fullBody',
    ownerUid: 'A', createdAt: serverTimestamp(),
  };
  await setAdmission('A', true);
  await assertFails(setDoc(own, data));
  await env.withSecurityRulesDisabled(async (admin) => {
    await updateDoc(doc(admin.firestore(), 'syncAccess', 'A'), {customExercises: true});
  });
  await assertFails(setDoc(own, {...data, id: 'wrong'}));
  await assertFails(setDoc(own, {...data, ownerUid: 'B'}));
  await assertFails(setDoc(own, {...data, name: '   '}));
  await assertSucceeds(setDoc(own, data));
  await assertSucceeds(getDoc(own));
  await assertSucceeds(getDocs(query(collection(clients.A, 'users','A','customExercises'), limit(50))));
  await assertFails(getDocs(collection(clients.A, 'users','A','customExercises')));
  await assertFails(getDocs(query(collection(clients.A, 'users','A','customExercises'), limit(51))));
  await assertFails(getDoc(doc(clients.B, 'users','A','customExercises',nameKey)));
  await assertFails(getDoc(doc(clients.unsigned, 'users','A','customExercises',nameKey)));
  await assertFails(setDoc(doc(clients.B,'users','A','customExercises','d'.repeat(32)), data));
  await assertFails(updateDoc(own, {name: 'changed'}));
  await assertFails(deleteDoc(own));
  await setAdmission('A', true);
  await assertFails(getDoc(own));
});

test('plan sync is default-off, owner-scoped, bounded CAS; assignments immutable and linked client access denied', async () => {
  const a = clients.A, b = clients.B;
  const pid = '91'.repeat(16), cid = '92'.repeat(16), aid = '93'.repeat(16);
  const template = (db, uid) => doc(db, 'users', uid, 'workoutTemplates', pid);
  const role = (db, uid) => doc(db, 'trainerProfiles', uid);
  const program = (db, uid) => doc(role(db, uid), 'trainingPrograms', pid);
  const roster = (db, uid) => doc(role(db, uid), 'clients', cid);
  const subject = (db, uid) => doc(role(db, uid), 'coachingSubjects', cid);
  const assignment = (db, uid) => doc(subject(db, uid), 'programAssignments', aid);
  const plan = (uid, kind, id = pid, revision = 1, payload = '{"synthetic":true}') =>
    ({schemaVersion:1,ownerUid:uid,kind,id,revision,payload,serverUpdatedAt:serverTimestamp()});
  const gate = async (enabled, planEnabled, coaching = true) => env.withSecurityRulesDisabled(async admin => {
    await setDoc(doc(admin.firestore(),'syncAccess','A'), {enabled, planSync:planEnabled,
      trainerRoster:true,coachingWorkspace:coaching,coachingLink:true});
  });
  try {
    await gate(true, false);
    await assertFails(setDoc(template(a,'A'), plan('A','template')));
    await assertFails(getDoc(template(a,'A')));
    await gate(true,true);
    await assertSucceeds(setDoc(template(a,'A'), plan('A','template')));
    await assertSucceeds(getDoc(template(a,'A')));
    await assertFails(getDoc(template(b,'A')));
    await assertFails(setDoc(template(b,'A'), plan('A','template',pid,2)));
    await assertFails(setDoc(template(a,'A'),plan('B','template',pid,2)));
    await assertFails(setDoc(template(a,'A'),plan('A','program',pid,2)));
    await assertFails(setDoc(template(a,'A'),plan('A','template',pid,3)));
    await assertFails(setDoc(template(a,'A'),plan('A','template',pid,2,'x'.repeat(180001))));
    await assertFails(setDoc(template(a,'A'),{...plan('A','template',pid,2),extra:true}));
    await assertSucceeds(setDoc(template(a,'A'),plan('A','template',pid,2,'{"archived":true}')));
    await assertFails(setDoc(template(a,'A'),plan('A','template',pid,2)));
    await assertFails(deleteDoc(template(a,'A')));
    await assertFails(getDocs(collection(a,'users','A','workoutTemplates')));
    await assertSucceeds(getDocs(query(collection(a,'users','A','workoutTemplates'),limit(50))));
    await assertFails(getDocs(query(collectionGroup(a,'workoutTemplates'),limit(50))));
    await assertFails(setDoc(program(a,'A'),plan('A','program')));
    await assertSucceeds(setDoc(role(a,'A'),{schemaVersion:1,ownerUid:'A',role:'trainer',createdAt:serverTimestamp()}));
    await assertSucceeds(setDoc(program(a,'A'),plan('A','program')));
    await assertSucceeds(setDoc(program(a,'A'),plan('A','program',pid,2)));
    await assertFails(getDoc(program(b,'A')));
    await assertFails(setDoc(assignment(a,'A'),plan('A','assignment',aid)));
    await assertSucceeds(setDoc(roster(a,'A'),{schemaVersion:1,trainerUid:'A',id:cid,name:'Synthetic plan client',contact:null,notes:null,archived:false,revision:0,createdAt:serverTimestamp(),updatedAt:serverTimestamp()}));
    await assertSucceeds(setDoc(subject(a,'A'),{schemaVersion:1,trainerUid:'A',clientId:cid,state:'unlinked',linkedUid:null,createdAt:serverTimestamp()}));
    await assertSucceeds(setDoc(assignment(a,'A'),plan('A','assignment',aid)));
    await assertSucceeds(getDoc(assignment(a,'A')));
    await assertFails(setDoc(assignment(a,'A'),plan('A','assignment',aid,2)));
    await assertFails(deleteDoc(assignment(a,'A')));
    await assertFails(getDoc(assignment(b,'A')));
    // Seed a legal linked ACL directly as synthetic admin fixture, never
    // grant linked client plan reads or writes until Phase 8C.
    await env.withSecurityRulesDisabled(async admin => {
      const adb = admin.firestore();
      await setDoc(doc(adb,'syncAccess','B'),{enabled:true,planSync:true,coachingLink:true});
      await setDoc(subject(adb,'A'),{schemaVersion:2,trainerUid:'A',clientId:cid,
        state:'linked',linkedUid:'B',inviteId:'94'.repeat(16),createdAt:serverTimestamp(),
        linkedAt:serverTimestamp(),revokedAt:null});
    });
    await assertSucceeds(getDoc(assignment(a,'A')));
    await assertFails(getDoc(assignment(b,'A')));
    await assertFails(setDoc(assignment(b,'A'),plan('B','assignment',aid,2)));
    await gate(true,true,false);
    await assertFails(getDoc(assignment(a,'A')));
    await assertSucceeds(getDoc(template(a,'A')));
    await gate(false,true);
    await assertFails(getDoc(template(a,'A')));
    await assertFails(getDoc(program(a,'A')));
  } finally { await env.clearFirestore(); }
});

test('linked execution requires current consent, reciprocal immutable bindings and one canonical v6 result', async () => {
  const a = clients.A, b = clients.B;
  const cid = 'a1'.repeat(16), aid = 'a2'.repeat(16), invite = 'a3'.repeat(16);
  const day = 'a4'.repeat(16), wid = 'a5'.repeat(16), day2 = 'a6'.repeat(16), wid2 = 'a7'.repeat(16);
  const day3='a8'.repeat(16),wid3='a9'.repeat(16),day4='aa'.repeat(16),wid4='ab'.repeat(16),day5='ac'.repeat(16),wid5='ad'.repeat(16);
  const role = db => doc(db,'trainerProfiles','A');
  const roster = db => doc(role(db),'clients',cid);
  const subject = db => doc(role(db),'coachingSubjects',cid);
  const assignment = (db,id = aid) => doc(subject(db),'programAssignments',id);
  const binding = (db,d = day,id = aid) => doc(assignment(db,id),'days',d);
  const grant = (db,w = wid) => doc(subject(db),'assignedDayGrants',w);
  const consent = (db,i = invite) => doc(subject(db),'executionConsents',i);
  const history = (db,w = wid) => doc(subject(db),'workouts',w);
  const now = serverTimestamp;
  const v6 = (d=day,w=wid,changes={},inner={}) => {
    const {serverCreatedAt,...actual}=workout('A',w,inner);
    return {schemaVersion:6,ownerUid:'A',clientId:cid,id:w,completedAtMs:actual.completedAtMs,recordedByUid:'B',recordedByRole:'client',assignmentId:aid,dayId:d,actual,serverCreatedAt:now(),...changes};
  };
  const proofRef = (db,w,id) => doc(db,'users','B','linkedProofWorkouts',w,'linkedProofs',id);
  const proofId = () => randomBytes(16).toString('hex');
  const textCost = v => v == null ? 0 : Buffer.byteLength(v,'utf8')*6;
  const advancedKeys=['restSeconds','carryKettlebellCount','cadenceRpm','jumpHeightCm','boxHeightCm','carryLaterality','carryPosition','notes'];
  const hasAdvanced = s => advancedKeys.some(k=>Object.hasOwn(s,k));
  const hasFraction = s => s.repetitions != null && !Number.isInteger(s.repetitions);
  const common = (version,node,values,setIds,exerciseIds,advanced,fraction,cost,left=null,right=null) =>
    ({actorUid:'B',version,node,values,setIds,exerciseIds,advanced,fraction,cost,left,right});
  const leaf = (version,s) => common(version,'sets',[s],[s.id],[],hasAdvanced(s),hasFraction(s),
    1024+textCost(s.id)+textCost(s.resistanceBand)+textCost(s.notes));
  async function prove(db,w,actual) {
    const write = async data => {const id=proofId();await setDoc(proofRef(db,w,id),data);return {id,data};};
    const join = async (l,r) => write(common(actual.schemaVersion,l.data.node,
      l.data.values.concat(r.data.values),l.data.setIds.concat(r.data.setIds),
      l.data.exerciseIds.concat(r.data.exerciseIds),l.data.advanced||r.data.advanced,
      l.data.fraction||r.data.fraction,l.data.cost+r.data.cost,l.id,r.id));
    const combine = async rows => {
      while(rows.length>1) {
        const next=[];
        for(let i=0;i<rows.length;i+=2) next.push(i+1<rows.length?await join(rows[i],rows[i+1]):rows[i]);
        rows=next;
      }
      return rows[0];
    };
    const all=[];
    for(const e of actual.exercises) {
      const sets=await combine(await Promise.all(e.sets.map(s=>write(leaf(actual.schemaVersion,s)))));
      all.push(await write(common(actual.schemaVersion,'exercises',[e],sets.data.setIds,[e.exerciseId],
        sets.data.advanced,sets.data.fraction,sets.data.cost+256+textCost(e.exerciseId)+textCost(e.exerciseName)+textCost(e.notes),sets.id)));
    }
    return (await combine(all)).id;
  }
  async function withProof(db,result) {
    return {...result,validationId:await prove(db,result.id,result.actual)};
  }
  // The JavaScript SDK serializes an integral JS Number as integerValue.
  // Exercise the real Firestore Rules with explicit REST doubleValue instead.
  // The test token and endpoint are strictly limited to the local emulator.
  const restValue = value => {
    if (value === null) return {nullValue:null};
    if (typeof value === 'string') return {stringValue:value};
    if (typeof value === 'boolean') return {booleanValue:value};
    if (typeof value === 'number') return Number.isInteger(value)
      ? {integerValue:String(value)} : {doubleValue:value};
    if (Array.isArray(value)) return {arrayValue:{values:value.map(restValue)}};
    return {mapValue:{fields:Object.fromEntries(Object.entries(value).map(([k,v])=>[k,restValue(v)]))}};
  };
  async function explicitTimestampWrite(result, outerTimestamp) {
    const host=process.env.FIRESTORE_EMULATOR_HOST;
    const endpoint=new URL('http://'+host);
    assert.ok(['127.0.0.1','localhost','[::1]'].includes(endpoint.hostname));
    assert.equal(projectId,'demo-gymlog');
    const {serverCreatedAt,...data}=result;
    const fields=restValue(data).mapValue.fields;
    fields.completedAtMs=outerTimestamp;
    const name='projects/'+projectId+'/databases/(default)/documents/'+history(b,result.id).path;
    const token=createMockUserToken({sub:'B',email:'B@example.test',email_verified:true},projectId);
    return fetch(endpoint.origin+'/v1/projects/'+projectId+'/databases/(default)/documents:commit',{
      method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},
      body:JSON.stringify({writes:[{update:{name,fields},updateTransforms:[{fieldPath:'serverCreatedAt',setToServerValue:'REQUEST_TIME'}]}]}),
    });
  }
  const gate = (db,owner) => doc(db,'syncAccess',owner);
  const record = (d = day,w = wid,id = aid) => ({schemaVersion:1,trainerUid:'A',clientId:cid,
    assignmentId:id,dayId:d,workoutId:w,serverCreatedAt:now()});
  const permission = () => ({schemaVersion:1,trainerUid:'A',clientId:cid,inviteId:invite,clientUid:'B',
    enabled:true,createdAt:now(),updatedAt:now()});
  const pair = (db,d = day,w = wid,id = aid,reverse = record(d,w,id)) => {
    const batch = writeBatch(db);
    batch.set(binding(db,d,id),record(d,w,id));
    batch.set(grant(db,w),reverse);
    return batch.commit();
  };
  try {
    await env.withSecurityRulesDisabled(async admin => {
      const db = admin.firestore();
      await setDoc(gate(db,'A'),{enabled:true,trainerRoster:true,coachingWorkspace:true,coachingLink:true,planSync:true});
      await setDoc(gate(db,'B'),{enabled:true,coachingLink:true});
      await setDoc(role(db),{schemaVersion:1,ownerUid:'A',role:'trainer',createdAt:now()});
      await setDoc(roster(db),{schemaVersion:1,trainerUid:'A',id:cid,name:'Synthetic',contact:null,notes:null,
        archived:false,revision:0,createdAt:now(),updatedAt:now()});
      await setDoc(subject(db),{schemaVersion:2,trainerUid:'A',clientId:cid,state:'linked',linkedUid:'B',
        inviteId:invite,createdAt:now(),linkedAt:now(),revokedAt:null});
      await setDoc(assignment(db),{schemaVersion:1,ownerUid:'A',kind:'assignment',id:aid,revision:1,
        payload:'{"synthetic":true}',serverUpdatedAt:now()});
      await setDoc(history(db,wid2),workout('A',wid2));
    });
    await assertFails(getDoc(assignment(b)));
    await assertFails(pair(a)); // default-off even for trainer
    await assertFails(setDoc(consent(b),permission()));
    await env.withSecurityRulesDisabled(async admin => {
      const db = admin.firestore();
      await updateDoc(gate(db,'A'),{linkedExecution:true});
      await updateDoc(gate(db,'B'),{linkedExecution:true});
    });
    await assertFails(setDoc(binding(a),record()));
    await assertFails(setDoc(grant(a),record()));
    await assertFails(pair(a,day,wid,day2)); // missing assignment
    await assertFails(pair(a,day,wid,aid,record(day2,wid)));
    await assertFails(pair(b)); // no client publication
    await assertSucceeds(pair(a));
    await assertSucceeds(getDoc(binding(a)));
    await assertSucceeds(getDoc(grant(a)));
    await assertFails(pair(a,day,wid2)); // same day, different reserved ID
    await assertFails(pair(a,day2,wid)); // same reserved ID, different day
    await assertFails(updateDoc(grant(a),{dayId:day2}));
    await assertFails(deleteDoc(binding(a)));
    await assertFails(getDoc(assignment(b)));
    await assertFails(getDoc(binding(b)));
    await assertFails(setDoc(consent(a),permission())); // coach cannot consent as client
    await assertFails(setDoc(consent(b,day2),{...permission(),inviteId:day2}));
    await assertFails(setDoc(consent(b),{...permission(),clientUid:'A'}));
    await assertFails(setDoc(consent(b),{...permission(),extra:true}));
    await assertSucceeds(setDoc(consent(b),permission()));
    await assertSucceeds(getDoc(assignment(b)));
    await assertSucceeds(getDocs(query(collection(subject(b),'programAssignments'),limit(50))));
    await assertFails(getDocs(collection(subject(b),'programAssignments')));
    await assertFails(getDoc(binding(b))); // compatibility rollout still off
    await assertFails(getDoc(grant(b)));
    await assertFails(setDoc(history(b),v6()));
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(gate(admin.firestore(),'A'),{linkedWorkoutWrite:true,workoutDeletion:true,workoutEditing:true,fractionalRepetitions:true,advancedMeasurements:true});
    });
    await assertFails(getDoc(grant(b)));
    await assertFails(setDoc(history(b),v6()));
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(gate(admin.firestore(),'B'),{linkedWorkoutWrite:true});
    });
    await assertSucceeds(getDoc(binding(b)));
    await assertSucceeds(getDoc(grant(b)));
    await assertFails(getDoc(assignment(clients.unverified)));
    await assertFails(getDoc(assignment(clients.unsigned)));
    await assertFails(setDoc(history(b),workout('A',wid))); // never legacy trainer impersonation
    await assertFails(setDoc(history(a),v6()));
    await assertFails(setDoc(history(b),v6(day,wid,{recordedByUid:'A'})));
    await assertFails(setDoc(history(b),v6(day,wid,{recordedByRole:'trainer'})));
    await assertFails(setDoc(history(b),v6(day,wid,{clientId:wid2})));
    await assertFails(setDoc(history(b),v6(day2,wid)));
    await assertFails(setDoc(history(b,wid3),v6(day3,wid3)));
    await assertFails(setDoc(completed(b,'B',wid),v6(day,wid,{ownerUid:'B'})));
    await assertFails(setDoc(history(b),v6(day,wid,{}, {schemaVersion:2})));
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(gate(admin.firestore(),'B'),{fractionalRepetitions:true,advancedMeasurements:true});
    });
    const fractional=workout('A',wid).exercises;
    fractional[0].sets[0].repetitions=7.5;
    // A forged root or nested malformed set cannot reserve the canonical ID.
    const malformed=v6(day,wid,{validationId:proofId()},{exercises:[{}]});
    await assertFails(setDoc(history(b),malformed));
    const bare=leaf(1,workout('A',wid).exercises[0].sets[0]);
    const badLeafId=proofId();
    await assertFails(setDoc(proofRef(a,wid,proofId()),bare));
    await assertFails(getDoc(proofRef(a,wid,badLeafId)));
    await assertFails(setDoc(proofRef(b,wid,badLeafId),{...bare,values:[{}]}));
    await assertFails(setDoc(proofRef(b,wid,proofId()),{...bare,values:[{...bare.values[0],repetitions:'7'}]}));
    await assertFails(setDoc(proofRef(b,wid,proofId()),{...bare,values:[{...bare.values[0],extra:true}]}));
    await assertFails(setDoc(proofRef(b,wid,proofId()),{...bare,values:[{...bare.values[0],weightKg:-1}]}));
    const valid=await withProof(b,v6(day,wid,{}, {schemaVersion:2,exercises:fractional}));
    await assertFails(setDoc(history(b),{...valid,actual:{...valid.actual,exercises:[{}]}}));
    await assertFails(setDoc(history(b),{...valid,actual:{...valid.actual,exerciseIds:['different']}}));
    await assertFails(updateDoc(proofRef(b,wid,valid.validationId),{values:[{}]}));
    await assertFails(getDocs(query(proofRef(a,wid,valid.validationId).parent,limit(50))));
    await assertFails(deleteDoc(proofRef(a,wid,valid.validationId)));
    await assertSucceeds(getDocs(query(proofRef(b,wid,valid.validationId).parent,limit(50))));

    const malformedTimestamp=await explicitTimestampWrite(valid,{doubleValue:valid.completedAtMs});
    assert.equal(malformedTimestamp.status,403,'outer integral-valued double MUST NOT reserve the ID');
    assert.equal((await malformedTimestamp.json()).error.status,'PERMISSION_DENIED');
    const acceptedTimestamp=await explicitTimestampWrite(valid,{integerValue:String(valid.completedAtMs)});
    assert.equal(acceptedTimestamp.status,200,'same authenticated proven integer result must succeed');
    await acceptedTimestamp.json();
    const confirmed=(await getDoc(history(a))).data();
    assert.equal(confirmed.schemaVersion,6);
    assert.equal(confirmed.recordedByUid,'B');
    assert.equal(confirmed.actual.exercises[0].sets[0].repetitions,7.5);
    await assertFails(setDoc(history(b),v6()));
    await assertFails(setDoc(history(a),workout('A',wid)));
    await assertFails(setDoc(history(a),{schemaVersion:4,ownerUid:'A',id:wid,completedAtMs:confirmed.completedAtMs,serverDeletedAt:now()}));
    await assertFails(updateDoc(history(b),{recordedByUid:'A'}));
    await assertFails(deleteDoc(history(a)));
    await assertSucceeds(pair(a,day2,wid2));
    await assertFails(setDoc(history(b,wid2),v6(day2,wid2))); // trainer already won
    await assertSucceeds(pair(a,day3,wid3));
    const raceResult=await withProof(b,v6(day3,wid3));
    const race=await Promise.allSettled([setDoc(history(a,wid3),workout('A',wid3)),setDoc(history(b,wid3),raceResult)]);
    assert.equal(race.filter(r=>r.status==='fulfilled').length,1);
    assert.ok([1,6].includes((await getDoc(history(b,wid3))).data().schemaVersion));
    await assertSucceeds(pair(a,day4,wid4));
    await assertSucceeds(setDoc(history(a,wid4),{schemaVersion:4,ownerUid:'A',id:wid4,completedAtMs:1710000000020,serverDeletedAt:now()}));
    await assertFails(setDoc(history(b,wid4),v6(day4,wid4))); // tombstone reserves ID
    await assertSucceeds(pair(a,day5,wid5));
    const intervals=Array.from({length:8},(_,i)=>({...workout('A',wid5).exercises[0].sets[0],
      id:'interval-'+i,weightKg:null,repetitions:null,durationSeconds:75,restSeconds:30,cadenceRpm:82.5}));
    const advancedResult=v6(day5,wid5,{}, {schemaVersion:3,exerciseIds:['air-bike'],
      exercises:[{exerciseId:'air-bike',exerciseName:'Air bike',notes:null,sets:intervals}]});
    const provenIntervals=await withProof(b,advancedResult);
    await assertFails(setDoc(history(b,wid5),{...provenIntervals,actual:{...advancedResult.actual,
      exercises:[{...advancedResult.actual.exercises[0],sets:[...intervals.slice(0,7),intervals[0]]}]}}));
    await assertSucceeds(setDoc(history(b,wid5),provenIntervals));
    assert.equal((await getDoc(history(a,wid5))).data().actual.exercises[0].sets.length,8);
    await assertSucceeds(deleteDoc(proofRef(b,wid5,provenIntervals.validationId)));
    assert.equal((await getDoc(history(a,wid5))).data().actual.exercises[0].sets.length,8);
    await assertFails(updateDoc(assignment(b),{payload:'changed'}));
    await assertFails(updateDoc(consent(a),{enabled:false,updatedAt:now()}));
    await assertSucceeds(updateDoc(consent(b),{enabled:false,updatedAt:now()}));
    await assertFails(getDoc(grant(b)));
    await assertFails(getDoc(assignment(b)));
    await assertSucceeds(getDoc(history(b,wid2))); // existing historical read contract
    await assertSucceeds(updateDoc(consent(b),{enabled:true,updatedAt:now()}));
    await assertSucceeds(getDoc(assignment(b)));
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(gate(admin.firestore(),'B'),{linkedExecution:false});
    });
    await assertFails(getDoc(assignment(b)));
    // The client may withdraw consent even while execution rollout is off.
    await assertSucceeds(updateDoc(consent(b),{enabled:false,updatedAt:now()}));
    await assertFails(updateDoc(consent(b),{enabled:true,updatedAt:now()}));
    await env.withSecurityRulesDisabled(async admin => {
      await updateDoc(gate(admin.firestore(),'B'),{linkedExecution:true});
    });
    await assertSucceeds(updateDoc(consent(b),{enabled:true,updatedAt:now()}));
    await assertSucceeds(updateDoc(subject(b),{state:'revoked',revokedAt:now()}));
    await assertFails(getDoc(assignment(b)));
    await assertFails(getDoc(assignment(a)));
    await assertFails(getDoc(grant(b)));
    await assertSucceeds(getDoc(history(b,wid2)));
    assert.equal((await getDoc(history(b))).data().recordedByUid,'B');
  } finally { await env.clearFirestore(); }
});

test('trainer feedback is separate, revisioned, exact exercise scoped and read-only for linked client', async () => {
  const a=clients.A,b=clients.B;
  const cid='c1'.repeat(16),invite='c2'.repeat(16),wid='c3'.repeat(16),edited='c4'.repeat(16),v6id='c5'.repeat(16),other='c6'.repeat(16);
  const role=db=>doc(db,'trainerProfiles','A'), roster=db=>doc(role(db),'clients',cid),
    subject=db=>doc(role(db),'coachingSubjects',cid), session=(db,id=wid)=>doc(subject(db),'workouts',id);
  const key=id=>id==null?'workout':'e-'+Buffer.from(id,'utf8').toString('base64url');
  const feedback=(db,id=null,w=wid)=>doc(session(db,w),'trainerFeedback',key(id));
  const now=serverTimestamp;
  const comment=(id=null,w=wid,text='Synthetic feedback',updates={})=>({
    schemaVersion:1,trainerUid:'A',clientId:cid,workoutId:w,exerciseId:id,
    comment:text,revision:1,createdAt:now(),updatedAt:now(),...updates
  });
  const special='custom/čučanj';
  try {
    await env.withSecurityRulesDisabled(async admin=>{
      const db=admin.firestore();
      await setDoc(doc(db,'syncAccess','A'),{enabled:true,trainerRoster:true,coachingWorkspace:true,coachingLink:true,workoutDeletion:true});
      await setDoc(doc(db,'syncAccess','B'),{enabled:true,coachingLink:true});
      await setDoc(role(db),{schemaVersion:1,ownerUid:'A',role:'trainer',createdAt:now()});
      await setDoc(roster(db),{schemaVersion:1,trainerUid:'A',id:cid,name:'Synthetic',contact:null,notes:null,
        archived:false,revision:0,createdAt:now(),updatedAt:now()});
      await setDoc(subject(db),{schemaVersion:2,trainerUid:'A',clientId:cid,state:'linked',linkedUid:'B',
        inviteId:invite,createdAt:now(),linkedAt:now(),revokedAt:null});
      const old=workout('A',wid);
      await setDoc(session(db),{...old,exerciseIds:['bench-press',special],
        exercises:[...old.exercises,{...old.exercises[0],exerciseId:special,exerciseName:'Čučanj'}]});
      const {serverCreatedAt,...actual}=workout('A',edited);
      await setDoc(session(db,edited),{schemaVersion:5,ownerUid:'A',id:edited,completedAtMs:actual.completedAtMs,
        revision:1,original:actual,current:{...actual,exerciseIds:[special],exercises:[{...actual.exercises[0],exerciseId:special}]},
        serverCreatedAt:now(),serverEditedAt:now()});
      const {serverCreatedAt:discard,...clientActual}=workout('A',v6id);
      await setDoc(session(db,v6id),{schemaVersion:6,ownerUid:'A',clientId:cid,id:v6id,completedAtMs:clientActual.completedAtMs,
        recordedByUid:'B',recordedByRole:'client',assignmentId:'d1'.repeat(16),dayId:'d2'.repeat(16),
        actual:clientActual,validationId:'d3'.repeat(16),serverCreatedAt:now()});
    });
    const before=(await getDoc(session(a))).data();
    await assertFails(setDoc(feedback(a),comment()));
    await assertFails(getDoc(feedback(a)));
    await env.withSecurityRulesDisabled(async admin=>updateDoc(doc(admin.firestore(),'syncAccess','A'),{trainerFeedback:true}));
    await assertFails(setDoc(feedback(a,'unknown'),comment('unknown')));
    await assertFails(setDoc(feedback(a,null,other),comment(null,other)));
    await assertFails(setDoc(feedback(a),comment(null,wid,'',{})));
    await assertFails(setDoc(feedback(a),comment(null,wid,'x'.repeat(2001))));
    await assertFails(setDoc(feedback(a),comment(null,wid,'Synthetic',{trainerUid:'B'})));
    await assertFails(setDoc(feedback(a),comment(null,wid,'Synthetic',{clientId:other})));
    await assertFails(setDoc(feedback(a),comment(null,wid,'Synthetic',{revision:2})));
    await assertFails(setDoc(feedback(a),comment(null,wid,'Synthetic',{exerciseId:special})));
    await assertSucceeds(setDoc(feedback(a),comment()));
    await assertSucceeds(setDoc(feedback(a,special),comment(special)));
    await assertFails(setDoc(feedback(a,'bench-press',edited),comment('bench-press',edited)));
    await assertSucceeds(setDoc(feedback(a,special,edited),comment(special,edited)));
    await assertSucceeds(setDoc(feedback(a,'bench-press',v6id),comment('bench-press',v6id)));
    await assertFails(getDoc(feedback(b)));
    await env.withSecurityRulesDisabled(async admin=>updateDoc(doc(admin.firestore(),'syncAccess','B'),{trainerFeedback:true}));
    await assertSucceeds(getDoc(feedback(b)));
    await assertSucceeds(getDocs(query(feedback(b).parent,limit(50))));
    await assertFails(getDocs(feedback(b).parent));
    await assertFails(getDoc(feedback(clients.unverified)));
    await assertFails(getDoc(feedback(clients.unsigned)));
    await assertFails(updateDoc(feedback(b),{comment:'Client write',revision:2,updatedAt:now()}));
    await assertFails(setDoc(feedback(b,'bench-press'),comment('bench-press')));
    await assertFails(deleteDoc(feedback(a)));
    await assertFails(updateDoc(feedback(a),{comment:'stale',revision:1,updatedAt:now()}));
    await assertFails(updateDoc(feedback(a),{comment:'skip',revision:3,updatedAt:now()}));
    await assertFails(updateDoc(feedback(a),{comment:'identity',workoutId:other,revision:2,updatedAt:now()}));
    await assertSucceeds(updateDoc(feedback(a),{comment:'Updated',revision:2,updatedAt:now()}));
    await assertSucceeds(updateDoc(feedback(a),{comment:'',revision:3,updatedAt:now()}));
    assert.deepEqual((await getDoc(session(a))).data(),before);
    await assertSucceeds(setDoc(session(a,edited),{schemaVersion:4,ownerUid:'A',id:edited,completedAtMs:1710000000020,serverDeletedAt:now()}));
    await assertFails(getDoc(feedback(a,special,edited)));
    await assertFails(getDoc(feedback(b,special,edited)));
    await assertFails(updateDoc(feedback(a,special,edited),{comment:'deleted',revision:2,updatedAt:now()}));
    await assertSucceeds(updateDoc(subject(b),{state:'revoked',revokedAt:now()}));
    await assertFails(getDoc(feedback(a)));
    await assertFails(updateDoc(feedback(a),{comment:'revoked',revision:4,updatedAt:now()}));
    await assertSucceeds(getDoc(feedback(b,special))); // history contract remains read-only after revoke
    await assertFails(updateDoc(feedback(b,special),{comment:'client',revision:2,updatedAt:now()}));
  } finally {await env.clearFirestore();}
});

test('personal workout opt-in sharing is paired, owner-controlled and revoked without deleting history', async () => {
  const a=clients.A, b=clients.B;
  const cid='f1'.repeat(16), other='f2'.repeat(16), token='f3'.repeat(16);
  const sid='f4'.repeat(16), privateId='f5'.repeat(16);
  const member=(db)=>doc(db,'users','B','coachingMemberships',token);
  const label=(db)=>doc(db,'users','B','personalShareLabels',token);
  const role=(db)=>doc(db,'trainerProfiles','A');
  const subject=(db,id=cid)=>doc(role(db),'coachingSubjects',id);
  const roster=(db,id=cid)=>doc(role(db),'clients',id);
  const gate=(db,uid)=>doc(db,'syncAccess',uid);
  const grant=(db,id=sid)=>doc(completed(db,'B',id),'trainerShares','A');
  const index=(db,id=sid,client=cid)=>doc(subject(db,client),'personalWorkoutShares',id);
  const fields=(id=sid,client=cid)=>({schemaVersion:1,ownerUid:'B',workoutId:id,trainerUid:'A',clientId:client,inviteId:token,createdAt:serverTimestamp()});
  const share=(db,id=sid,indexClient=cid,grantFields=fields(id,indexClient))=>{
    const batch=writeBatch(db);
    batch.set(grant(db,id),grantFields);
    batch.set(index(db,id,indexClient),fields(id,indexClient));
    return batch.commit();
  };
  const unshare=(db,id=sid)=>{
    const batch=writeBatch(db);batch.delete(grant(db,id));batch.delete(index(db,id));return batch.commit();
  };
  try {
    await env.withSecurityRulesDisabled(async admin=>{
      const db=admin.firestore();
      await setDoc(gate(db,'A'),{enabled:true,trainerRoster:true,coachingWorkspace:true,coachingLink:true});
      await setDoc(gate(db,'B'),{enabled:true,coachingLink:true,workoutDeletion:true,workoutEditing:true,fractionalRepetitions:true,advancedMeasurements:true});
      await setDoc(role(db),{schemaVersion:1,ownerUid:'A',role:'trainer',createdAt:serverTimestamp()});
      await setDoc(member(db),{schemaVersion:1,clientUid:'B',trainerUid:'A',clientId:cid,inviteId:token,linkedAt:serverTimestamp()});
      for(const id of [cid,other]) {
        await setDoc(roster(db,id),{schemaVersion:1,trainerUid:'A',id,name:'Synthetic',contact:null,notes:null,archived:false,revision:0,createdAt:serverTimestamp(),updatedAt:serverTimestamp()});
        await setDoc(subject(db,id),{schemaVersion:2,trainerUid:'A',clientId:id,state:'linked',linkedUid:'B',inviteId:id===cid?token:'f6'.repeat(16),createdAt:serverTimestamp(),linkedAt:serverTimestamp(),revokedAt:null});
      }
    });
    await assertSucceeds(setDoc(completed(b,'B',sid),workout('B',sid)));
    await assertSucceeds(setDoc(completed(b,'B',privateId),workout('B',privateId)));
    await assertFails(share(b));
    await env.withSecurityRulesDisabled(async admin=>{
      await updateDoc(gate(admin.firestore(),'A'),{personalWorkoutSharing:true});
      await updateDoc(gate(admin.firestore(),'B'),{personalWorkoutSharing:true});
    });
    await assertFails(getDoc(completed(a,'B',sid)));
    await assertSucceeds(setDoc(label(b),{schemaVersion:1,inviteId:token,label:'Synthetic trainer',updatedAt:serverTimestamp()}));
    await assertFails(getDoc(label(a)));
    await assertFails(setDoc(label(a),{schemaVersion:1,inviteId:token,label:'Forged',updatedAt:serverTimestamp()}));
    await assertFails(setDoc(grant(b),fields()));
    await assertFails(setDoc(index(b),fields()));
    await assertFails(share(a));
    await assertFails(share(b,sid,other));
    await assertFails(share(b,sid,cid,{...fields(),inviteId:'00'.repeat(16)}));
    await assertFails(share(b,'f7'.repeat(16))); // no original
    await assertSucceeds(share(b));
    const seen=await assertSucceeds(getDoc(completed(a,'B',sid)));
    assert.equal(seen.data().ownerUid,'B');
    assert.equal(seen.data().exercises[0].sets[0].repetitions,12);
    await assertFails(getDoc(completed(a,'B',privateId)));
    assert.equal((await assertSucceeds(getDocs(query(collection(subject(b),'personalWorkoutShares'),where('ownerUid','==','B'),orderBy(documentId()),limit(50))))).size,1);
    await assertFails(getDocs(query(collection(subject(b),'personalWorkoutShares'),limit(50))));
    await assertFails(getDocs(query(entries(a,'B'),limit(50))));
    assert.equal((await assertSucceeds(getDocs(query(collection(subject(a),'personalWorkoutShares'),limit(50))))).size,1);
    assert.equal((await assertSucceeds(getDocs(query(collection(subject(a,other),'personalWorkoutShares'),limit(50))))).size,0);
    await assertFails(updateDoc(completed(a,'B',sid),{notes:'forged'}));
    await assertFails(deleteDoc(index(a)));
    await assertFails(deleteDoc(grant(b)));
    await assertFails(deleteDoc(index(b)));
    await assertSucceeds(unshare(b));
    await assertFails(getDoc(completed(a,'B',sid)));
    await assertSucceeds(getDoc(completed(b,'B',sid)));
    await assertSucceeds(share(b));
    await env.withSecurityRulesDisabled(async admin=>updateDoc(gate(admin.firestore(),'B'),{personalWorkoutSharing:false}));
    await assertFails(getDoc(completed(a,'B',sid)));
    assert.equal((await assertSucceeds(getDocs(query(collection(subject(b),'personalWorkoutShares'),where('ownerUid','==','B'),orderBy(documentId()),limit(50))))).size,1);
    await assertSucceeds(unshare(b));
    await env.withSecurityRulesDisabled(async admin=>updateDoc(gate(admin.firestore(),'B'),{personalWorkoutSharing:true}));
    await assertFails(getDoc(completed(a,'B',sid)));
    await assertSucceeds(share(b));
    await assertSucceeds(updateDoc(subject(b),{state:'revoked',revokedAt:serverTimestamp()}));
    await env.withSecurityRulesDisabled(async admin=>updateDoc(gate(admin.firestore(),'B'),{coachingLink:false,personalWorkoutSharing:false}));
    await assertSucceeds(getDoc(member(b)));
    await assertSucceeds(getDoc(label(b)));
    assert.equal((await assertSucceeds(getDocs(query(collection(subject(b),'personalWorkoutShares'),where('ownerUid','==','B'),orderBy(documentId()),limit(50))))).size,1);
    await assertFails(getDoc(completed(a,'B',sid)));
    await assertFails(getDocs(query(collection(subject(a),'personalWorkoutShares'),limit(50))));
    await assertSucceeds(unshare(b));
    await assertSucceeds(getDoc(completed(b,'B',sid)));
  } finally { await env.clearFirestore(); for(const uid of ['A','B','unverified']) await setAdmission(uid,true); }
});
