import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';

const projectId = 'demo-gymlog';
const phase7 = process.argv.includes('--phase7') || process.argv.includes('--linked-execution') || process.argv.includes('--feedback') || process.argv.includes('--personal-sharing');
const personalSharing = process.argv.includes('--personal-sharing');
const feedback = process.argv.includes('--feedback');
const linkedExecution = process.argv.includes('--linked-execution');
const auth = 'http://127.0.0.1:9099';
const firestore = { host: '127.0.0.1', port: 8080 };
const api = auth + '/identitytoolkit.googleapis.com/v1/accounts:';
const emulator = auth + '/emulator/v1/projects/' + projectId;

async function json(url, body) {
  const response = await fetch(url, body === undefined ? undefined : {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.error?.message ?? 'Emulator request failed');
  return result;
}

const env = await initializeTestEnvironment({ projectId, firestore });
try {
  for (const [email, admitted, verified] of [
    ['pilot-a@example.test', true, true],
    ['pilot-b@example.test', true, true],
    ['unapproved@example.test', false, true],
    ['unverified@example.test', true, false],
  ]) {
    const password = 'Synthetic-demo-123';
    const credentials = { email, password, returnSecureToken: true };
    const call = (operation, payload) => json(api + operation + '?key=fake-api-key', payload);
    let account;
    try {
      account = await call('signUp', credentials);
    } catch (error) {
      if (error.message !== 'EMAIL_EXISTS') throw error;
      account = await call('signInWithPassword', credentials);
    }
    if (verified) {
      await call('sendOobCode', { requestType: 'VERIFY_EMAIL', idToken: account.idToken });
      const { oobCodes } = await json(emulator + '/oobCodes');
      const code = oobCodes.findLast((code) => code.email === email && code.requestType === 'VERIFY_EMAIL');
      if (!code) throw new Error('Emulator did not issue a verification code');
      await call('update', { oobCode: code.oobCode });
    }
    await env.withSecurityRulesDisabled(async (admin) => {
      await setDoc(doc(admin.firestore(), 'syncAccess', account.localId), { enabled: admitted, ...(phase7 && admitted && verified ? { fractionalRepetitions: true, advancedMeasurements: true, healthRecords: true, trainerRoster: true, coachingWorkspace: true, customExercises: true, planSync: true } : {}), ...(linkedExecution && admitted && verified ? { coachingLink: true, linkedExecution: true, linkedWorkoutWrite: true } : {}), ...(feedback && admitted && verified ? { coachingLink: true, trainerFeedback: true } : {}), ...(personalSharing && admitted && verified ? { coachingLink: true, personalWorkoutSharing: true } : {}) });
    });
    console.log(email + ' · ' + account.localId);
  }
} finally {
  await env.cleanup();
}
