import test from 'node:test';
import assert from 'node:assert/strict';
import { createDecipheriv, createECDH, hkdfSync, randomBytes } from 'node:crypto';
import { InMemoryStore } from '../../.test-dist/server/lib/repository.js';
import { handleApiRequest } from '../../.test-dist/server/lib/router.js';
import {
  b64urlDecode,
  encryptWebPushPayload,
} from '../../.test-dist/server/lib/webpush.js';

process.env.JWT_SECRET = 'test_jwt_secret_for_lifecheckpoint_unit_tests_2026';
process.env.ADMIN_INVITE_CODE = 'DRRM-TEST-ADMIN';

async function callApi(
  store,
  path,
  {
    method = 'GET',
    token = null,
    headers = {},
    body = null,
    sendResetEmail = undefined,
    sendWebPush = undefined,
  } = {},
) {
  const reqHeaders = { ...headers };
  if (token) reqHeaders.authorization = `Bearer ${token}`;
  if (body !== null) reqHeaders['content-type'] = 'application/json';

  const req = new Request(`https://lifecheckpoint.vercel.app/api${path}`, {
    method,
    headers: reqHeaders,
    body: body !== null ? JSON.stringify(body) : undefined,
  });

  const opts = {};
  if (sendResetEmail) opts.sendResetEmail = sendResetEmail;
  if (sendWebPush) opts.sendWebPush = sendWebPush;
  const res = await handleApiRequest(
    req,
    store,
    Object.keys(opts).length > 0 ? opts : undefined,
  );
  const text = await res.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    json = null;
  }
  return { status: res.status, headers: res.headers, json, text };
}

test('health endpoint returns ok (direct /api/health and Vercel /api?__route=health)', async () => {
  const store = new InMemoryStore();
  const res = await callApi(store, '/health');
  assert.equal(res.status, 200);
  assert.equal(res.json.ok, true);
  assert.equal(res.json.database, 'connected');

  const vercelRes = await callApi(store, '?__route=health');
  assert.equal(vercelRes.status, 200);
  assert.equal(vercelRes.json.ok, true);
});

test('auth, household invite sync, kit timestamp conflict resolution, and plan/checkins', async () => {
  const store = new InMemoryStore();

  // 1. Register user 1
  const reg1 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'juan@lifecheckpoint.ph',
      password: 'password123',
      fullName: 'Juan Dela Cruz',
      householdName: 'Dela Cruz Family',
    },
  });
  assert.equal(reg1.status, 201);
  assert.ok(reg1.json.token);
  assert.equal(reg1.json.user.role, 'household');
  const inviteCode = reg1.json.household.inviteCode;
  assert.equal(inviteCode.length, 6);

  // 2. Register user 2 joining same household
  const reg2 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'maria@lifecheckpoint.ph',
      password: 'password123',
      fullName: 'Maria Dela Cruz',
      inviteCode,
    },
  });
  assert.equal(reg2.status, 201);
  assert.equal(reg2.json.household.id, reg1.json.household.id);

  // 3. Upsert kit item newer timestamp then stale timestamp
  const newerTs = '2026-11-18T12:00:00.000Z';
  const staleTs = '2026-11-18T10:00:00.000Z';

  const putNew = await callApi(store, '/kit', {
    method: 'PUT',
    token: reg1.json.token,
    body: {
      expiryAlertDays: 14,
      items: [
        {
          id: 'water_bottles',
          name: 'Drinking Water',
          category: 0,
          quantity: 6,
          targetQuantity: 6,
          unit: 'gallons',
          expirationDate: '2027-05-01T00:00:00.000Z',
          isPacked: true,
          notes: 'City of Manila supply',
          lastUpdated: newerTs,
        },
      ],
    },
  });
  assert.equal(putNew.status, 200);
  assert.equal(putNew.json.items[0].quantity, 6);

  const putStale = await callApi(store, '/kit', {
    method: 'PUT',
    token: reg2.json.token,
    body: {
      items: [
        {
          id: 'water_bottles',
          name: 'Drinking Water',
          category: 0,
          quantity: 1,
          targetQuantity: 6,
          unit: 'gallons',
          expirationDate: null,
          isPacked: false,
          notes: 'Stale offline edit',
          lastUpdated: staleTs,
        },
      ],
    },
  });
  assert.equal(putStale.status, 200);
  assert.equal(putStale.json.items[0].quantity, 6);

  // 4. Plan + Checkin visible to member 2 via /sync/bundle
  const planPut = await callApi(store, '/plan', {
    method: 'PUT',
    token: reg1.json.token,
    body: {
      householdName: 'Dela Cruz City of Manila Household',
      primaryMeetingPoint: 'Rizal Memorial Sports Complex',
    },
  });
  assert.equal(planPut.status, 200);

  const checkinPost = await callApi(store, '/checkins', {
    method: 'POST',
    token: reg1.json.token,
    body: {
      status: 'SAFE',
      note: 'All family members safe at home',
      latitude: 14.5822,
      longitude: 120.9882,
    },
  });
  assert.equal(checkinPost.status, 201);

  const bundle = await callApi(store, '/sync/bundle', { token: reg2.json.token });
  assert.equal(bundle.status, 200);
  assert.equal(bundle.json.household.expiryAlertDays, 14);
  assert.equal(bundle.json.household.plan.primaryMeetingPoint, 'Rizal Memorial Sports Complex');
  assert.equal(bundle.json.checkins.length, 1);
  assert.equal(bundle.json.checkins[0].authorName, 'Juan Dela Cruz');
});

test('shelter RBAC and ISO 25010 evaluations summary & CSV export', async () => {
  const store = new InMemoryStore();

  const hhUser = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'resident@manila.ph',
      password: 'password123',
      fullName: 'Manila Resident',
    },
  });

  const adminUser = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'admin@lifecheckpoint.ph',
      password: 'password123',
      fullName: 'DRRM Admin',
      adminCode: 'DRRM-TEST-ADMIN',
    },
  });
  assert.equal(adminUser.status, 201);
  assert.equal(adminUser.json.user.role, 'admin');

  // Household user cannot update official shelter status
  const forbiddenPatch = await callApi(store, '/shelters/manila_paco_arena', {
    method: 'PATCH',
    token: hhUser.json.token,
    body: { isOpen: false },
  });
  assert.equal(forbiddenPatch.status, 403);

  // Household user can save and delete their own custom shelter, but cannot delete official shelters
  const customShelter = await callApi(store, '/shelters', {
    method: 'POST',
    token: hhUser.json.token,
    body: {
      name: 'Brgy 672 Covered Court',
      address: 'Paco, Manila',
      city: 'Manila',
      latitude: 14.5815,
      longitude: 120.9901,
    },
  });
  assert.equal(customShelter.status, 201);
  assert.equal(customShelter.json.shelter.isOfficial, false);

  const cantDeleteOfficial = await callApi(
    store,
    '/shelters/manila_paco_arena',
    { method: 'DELETE', token: hhUser.json.token },
  );
  assert.equal(cantDeleteOfficial.status, 404);

  const canDeleteOwn = await callApi(
    store,
    `/shelters/${encodeURIComponent(customShelter.json.shelter.id)}`,
    { method: 'DELETE', token: hhUser.json.token },
  );
  assert.equal(canDeleteOwn.status, 200);
  assert.equal(canDeleteOwn.json.deleted, true);

  // Admin can update shelter status
  const okPatch = await callApi(store, '/shelters/manila_paco_arena', {
    method: 'PATCH',
    token: adminUser.json.token,
    body: { isOpen: false, capacityPeople: 950 },
  });
  assert.equal(okPatch.status, 200);
  assert.equal(okPatch.json.shelter.isOpen, false);
  assert.equal(okPatch.json.shelter.capacityPeople, 950);

  // Submit evaluation (including CSV formula attempt in comment)
  const eval1 = await callApi(store, '/evaluations', {
    method: 'POST',
    body: {
      respondentLabel: 'Paco Household #1',
      platform: 'android',
      functionalityScore: 5,
      usabilityScore: 4,
      reliabilityScore: 5,
      effectivenessScore: 5,
      readinessPercentage: 88.5,
      rawCompletionPercentage: 80.0,
      comments: '=HYPERLINK("http://evil.example")',
    },
  });
  assert.equal(eval1.status, 201);

  // Household user blocked from summary
  const blockedSummary = await callApi(store, '/evaluations/summary', {
    token: hhUser.json.token,
  });
  assert.equal(blockedSummary.status, 403);

  // Admin can view summary & CSV export
  const summary = await callApi(store, '/evaluations/summary', {
    token: adminUser.json.token,
  });
  assert.equal(summary.status, 200);
  assert.equal(summary.json.totalRespondents, 1);
  assert.equal(summary.json.means.overallMean, 4.75);

  const csvRes = await callApi(store, '/evaluations/export', {
    token: adminUser.json.token,
  });
  assert.equal(csvRes.status, 200);
  assert.ok(csvRes.headers.get('content-type').includes('text/csv'));
  assert.ok(csvRes.text.includes("'=HYPERLINK"));
});

test('admin overview, official shelter publish/delete, and strict RBAC', async () => {
  const store = new InMemoryStore();

  const hhUser = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'family@manila.ph',
      password: 'password123',
      fullName: 'Santos Family',
      householdName: 'Santos Household',
    },
  });

  await callApi(store, '/plan', {
    method: 'PUT',
    token: hhUser.json.token,
    body: {
      householdName: 'Santos Household',
      homeAddress: 'Brgy 672, Paco, Manila',
      primaryMeetingPoint: 'Paco Arena',
      members: [
        {
          id: 'm1',
          name: 'Lola Rosa',
          roleOrAge: 'Grandmother, 74',
          bloodType: 'O+',
          medicalConditions: 'Hypertension',
        },
      ],
      personalContacts: [
        {
          id: 'c1',
          name: 'Pedro Santos',
          agencyOrRelationship: 'Father',
          phoneNumber: '0917-555-1234',
        },
      ],
    },
  });

  await callApi(store, '/checkins', {
    method: 'POST',
    token: hhUser.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Floodwater rising near gate',
      latitude: 14.58,
      longitude: 120.98,
    },
  });

  // Regular household user blocked from admin overview
  const blocked = await callApi(store, '/admin/overview', {
    token: hhUser.json.token,
  });
  assert.equal(blocked.status, 403);

  // Valid x-admin-code unlocks admin overview
  const okOverview = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(okOverview.status, 200);
  assert.equal(okOverview.json.counts.households, 1);
  assert.equal(okOverview.json.counts.checkinsNeedingHelp, 1);
  assert.equal(okOverview.json.recentCheckins.length, 1);
  assert.equal(okOverview.json.households[0].homeAddress, 'Brgy 672, Paco, Manila');
  assert.equal(okOverview.json.households[0].accounts[0].fullName, 'Santos Family');
  assert.equal(okOverview.json.households[0].accounts[0].email, 'family@manila.ph');
  assert.equal(okOverview.json.households[0].familyMembers[0].name, 'Lola Rosa');
  assert.equal(okOverview.json.households[0].emergencyContacts[0].phoneNumber, '0917-555-1234');
  assert.equal(okOverview.json.recentCheckins[0].authorEmail, 'family@manila.ph');
  assert.equal(okOverview.json.recentCheckins[0].homeAddress, 'Brgy 672, Paco, Manila');
  assert.equal(okOverview.json.recentCheckins[0].contactPhone, '0917-555-1234');

  // Admin can publish, edit, and delete official shelter
  const created = await callApi(store, '/admin/shelters', {
    method: 'POST',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: {
      name: 'Paco Barangay Gym',
      address: 'Paco, Manila',
      city: 'Manila',
      capacityPeople: 600,
    },
  });
  assert.equal(created.status, 201);
  assert.equal(created.json.shelter.isOfficial, true);

  const edited = await callApi(
    store,
    `/shelters/${encodeURIComponent(created.json.shelter.id)}`,
    {
      method: 'PATCH',
      headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
      body: {
        name: 'Paco Covered Court & DRRM Hub',
        capacityPeople: 750,
        contactNumber: '(02) 8527-5174',
        isOpen: false,
      },
    },
  );
  assert.equal(edited.status, 200);
  assert.equal(edited.json.shelter.name, 'Paco Covered Court & DRRM Hub');
  assert.equal(edited.json.shelter.capacityPeople, 750);
  assert.equal(edited.json.shelter.isOpen, false);

  // Admin can acknowledge SOS check-in -> drops active Need Help count to 0
  const checkinId = okOverview.json.recentCheckins[0].id;
  const acked = await callApi(
    store,
    `/admin/checkins/${encodeURIComponent(checkinId)}`,
    {
      method: 'PATCH',
      headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
      body: { acknowledged: true },
    },
  );
  assert.equal(acked.status, 200);
  assert.ok(acked.json.checkin.acknowledgedAt);

  const overviewAfterAck = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overviewAfterAck.status, 200);
  assert.equal(overviewAfterAck.json.counts.checkinsNeedingHelp, 0);
  assert.ok(overviewAfterAck.json.households[0].profile);

  // Admin can broadcast, toggle, and delete DRRM advisory (household blocked)
  const blockedAdv = await callApi(store, '/admin/advisories', {
    method: 'POST',
    token: hhUser.json.token,
    body: { title: 'Test', message: 'Unauthorized' },
  });
  assert.equal(blockedAdv.status, 403);

  const createdAdv = await callApi(store, '/admin/advisories', {
    method: 'POST',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: {
      title: 'Paco Flood Watch',
      message: 'Rizal Memorial Sports Complex is open for evacuees.',
      severity: 'critical',
      area: 'Manila',
    },
  });
  assert.equal(createdAdv.status, 201);
  assert.equal(createdAdv.json.advisory.severity, 'critical');

  const publicAdvs = await callApi(store, '/advisories');
  assert.equal(publicAdvs.status, 200);
  assert.equal(publicAdvs.json.advisories.length, 1);

  const resolvedAdv = await callApi(
    store,
    `/admin/advisories/${encodeURIComponent(createdAdv.json.advisory.id)}`,
    {
      method: 'PATCH',
      headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
      body: { isActive: false },
    },
  );
  assert.equal(resolvedAdv.status, 200);
  assert.equal(resolvedAdv.json.advisory.isActive, false);

  const publicAdvsAfterResolve = await callApi(store, '/advisories');
  assert.equal(publicAdvsAfterResolve.json.advisories.length, 0);

  const deletedAdv = await callApi(
    store,
    `/admin/advisories/${encodeURIComponent(createdAdv.json.advisory.id)}`,
    {
      method: 'DELETE',
      headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    },
  );
  assert.equal(deletedAdv.status, 200);
  assert.equal(deletedAdv.json.deleted, true);

  const deleted = await callApi(
    store,
    `/admin/shelters/${encodeURIComponent(created.json.shelter.id)}`,
    {
      method: 'DELETE',
      headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    },
  );
  assert.equal(deleted.status, 200);
  assert.equal(deleted.json.deleted, true);
});

test('BOLA shelter protection, RA 10173 cloud account deletion, and weighted admin readiness', async () => {
  const store = new InMemoryStore();

  const user = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'privacy.test@manila.ph',
      password: 'password123',
      fullName: 'Manila Household',
      householdName: 'Sampaloc Family',
    },
  });
  assert.equal(user.status, 201);

  // 1. Regular user trying to overwrite an official shelter ID cannot alter the official record
  const hijackAttempt = await callApi(store, '/shelters', {
    method: 'POST',
    token: user.json.token,
    body: {
      id: 'manila_rizal_memorial',
      name: 'Fake Overwrite Attempt',
      isOfficial: true,
      isOpen: false,
    },
  });
  assert.equal(hijackAttempt.status, 201);
  assert.notEqual(hijackAttempt.json.shelter.id, 'manila_rizal_memorial');
  assert.equal(hijackAttempt.json.shelter.isOfficial, false);

  const sheltersAfter = await callApi(store, '/shelters');
  const officialRizal = sheltersAfter.json.shelters.find(
    (s) => s.id === 'manila_rizal_memorial',
  );
  assert.ok(officialRizal);
  assert.equal(officialRizal.isOpen, true);
  assert.ok(officialRizal.name.includes('Rizal Memorial'));

  // 2. Weighted readiness in Admin Overview matches Flutter formula (Water 3x vs Clothing 1x)
  await callApi(store, '/kit', {
    method: 'PUT',
    token: user.json.token,
    body: {
      items: [
        {
          id: 'water_bottles',
          name: 'Drinking Water',
          category: 0, // weight 3
          quantity: 6,
          targetQuantity: 6,
          unit: 'gallons',
          expirationDate: null,
          isPacked: true,
          notes: '',
          lastUpdated: new Date().toISOString(),
        },
        {
          id: 'extra_clothes',
          name: 'Extra Clothes',
          category: 5, // weight 1
          quantity: 0,
          targetQuantity: 2,
          unit: 'sets',
          expirationDate: null,
          isPacked: false,
          notes: '',
          lastUpdated: new Date().toISOString(),
        },
      ],
    },
  });

  const overview = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overview.status, 200);
  // 3 / (3 + 1) = 75.0% weighted (not 50% unweighted)
  assert.equal(overview.json.households[0].readinessPct, 75);

  // 3. RA 10173 Right to Erasure: DELETE /auth/me removes user + orphaned household
  const delRes = await callApi(store, '/auth/me', {
    method: 'DELETE',
    token: user.json.token,
  });
  assert.equal(delRes.status, 200);
  assert.equal(delRes.json.deleted, true);
  assert.equal(delRes.json.householdDeleted, true);

  const meAfterDelete = await callApi(store, '/auth/me', {
    token: user.json.token,
  });
  assert.equal(meAfterDelete.status, 401);
});

test('forgot password via Gmail 6-digit email OTP and authenticated change password', async () => {
  const store = new InMemoryStore();
  const sentEmails = [];
  const mockSendEmail = async (payload) => {
    sentEmails.push(payload);
  };

  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'forgot.user@gmail.com',
      password: 'OldPassword1!',
      fullName: 'Manila Resident',
      householdName: 'Paco Family',
    },
  });
  assert.equal(reg.status, 201);

  // 1. Requesting a reset code for an unknown email still returns 200 (no account enumeration)
  const unknownReq = await callApi(store, '/auth/forgot-password', {
    method: 'POST',
    body: { email: 'nobody@gmail.com' },
    sendResetEmail: mockSendEmail,
  });
  assert.equal(unknownReq.status, 200);
  assert.equal(sentEmails.length, 0);

  // 2. Requesting a reset code for a registered email sends a 6-digit numeric OTP
  const forgotRes = await callApi(store, '/auth/forgot-password', {
    method: 'POST',
    body: { email: 'forgot.user@gmail.com' },
    sendResetEmail: mockSendEmail,
  });
  assert.equal(forgotRes.status, 200);
  assert.equal(sentEmails.length, 1);
  const otpCode = sentEmails[0].code;
  assert.match(otpCode, /^\d{6}$/);

  // 3. Wrong code fails
  const badReset = await callApi(store, '/auth/reset-password', {
    method: 'POST',
    body: {
      email: 'forgot.user@gmail.com',
      code: '000000',
      newPassword: 'NewPassword2!',
    },
  });
  assert.equal(badReset.status, 400);

  // 4. Valid 6-digit emailed OTP resets password cleanly & revokes old JWTs immediately
  const okReset = await callApi(store, '/auth/reset-password', {
    method: 'POST',
    body: {
      email: 'forgot.user@gmail.com',
      code: otpCode,
      newPassword: 'NewPassword2!',
    },
  });
  assert.equal(okReset.status, 200);

  const staleAfterReset = await callApi(store, '/auth/me', {
    token: reg.json.token,
  });
  assert.equal(staleAfterReset.status, 401);

  // 5. Reusing the same 6-digit OTP fails (single-use)
  const reuseAttempt = await callApi(store, '/auth/reset-password', {
    method: 'POST',
    body: {
      email: 'forgot.user@gmail.com',
      code: otpCode,
      newPassword: 'AnotherPass3!',
    },
  });
  assert.equal(reuseAttempt.status, 400);

  const oldLogin = await callApi(store, '/auth/login', {
    method: 'POST',
    body: { email: 'forgot.user@gmail.com', password: 'OldPassword1!' },
  });
  assert.equal(oldLogin.status, 401);

  const newLogin = await callApi(store, '/auth/login', {
    method: 'POST',
    body: { email: 'forgot.user@gmail.com', password: 'NewPassword2!' },
  });
  assert.equal(newLogin.status, 200);

  // 6. Authenticated Change Password (rejects wrong current, accepts right current, revokes old JWT, issues fresh JWT)
  const badChange = await callApi(store, '/auth/password', {
    method: 'PATCH',
    token: newLogin.json.token,
    body: { currentPassword: 'WrongCurrent', newPassword: 'ChangedPass3!' },
  });
  assert.equal(badChange.status, 401);

  const okChange = await callApi(store, '/auth/password', {
    method: 'PATCH',
    token: newLogin.json.token,
    body: { currentPassword: 'NewPassword2!', newPassword: 'ChangedPass3!' },
  });
  assert.equal(okChange.status, 200);
  assert.ok(okChange.json.token);

  const revokedOldToken = await callApi(store, '/auth/me', {
    token: newLogin.json.token,
  });
  assert.equal(revokedOldToken.status, 401);

  const validFreshToken = await callApi(store, '/auth/me', {
    token: okChange.json.token,
  });
  assert.equal(validFreshToken.status, 200);

  const finalLogin = await callApi(store, '/auth/login', {
    method: 'POST',
    body: { email: 'forgot.user@gmail.com', password: 'ChangedPass3!' },
  });
  assert.equal(finalLogin.status, 200);
});

test('OTP brute-force lockout after 5 wrong guesses, 60s resend cooldown, and strict email validation', async () => {
  const store = new InMemoryStore();
  const sentEmails = [];
  const mockSendEmail = async (payload) => {
    sentEmails.push(payload);
  };

  // Reject CRLF / SMTP header-injection email on registration
  const badEmailReg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'attacker@example.com\r\nBcc: victim@example.com',
      password: 'Password123!',
      fullName: 'Bad Input',
    },
  });
  assert.equal(badEmailReg.status, 400);

  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'lockout.user@manila.ph',
      password: 'InitialPass1!',
      fullName: 'Ermita Resident',
      householdName: 'Ermita Family',
    },
  });
  assert.equal(reg.status, 201);

  // First reset request sends email; immediate second request within 60s is cooldown-throttled silently (still 200)
  const req1 = await callApi(store, '/auth/forgot-password', {
    method: 'POST',
    body: { email: 'lockout.user@manila.ph' },
    sendResetEmail: mockSendEmail,
  });
  assert.equal(req1.status, 200);
  assert.equal(sentEmails.length, 1);
  const realOtp = sentEmails[0].code;

  const req2 = await callApi(store, '/auth/forgot-password', {
    method: 'POST',
    body: { email: 'lockout.user@manila.ph' },
    sendResetEmail: mockSendEmail,
  });
  assert.equal(req2.status, 200);
  assert.equal(sentEmails.length, 1);

  // 4 wrong guesses return 400; 5th wrong guess returns 429 and permanently invalidates the OTP
  const wrongOtp = realOtp === '111111' ? '222222' : '111111';
  for (let i = 0; i < 4; i++) {
    const failRes = await callApi(store, '/auth/reset-password', {
      method: 'POST',
      body: {
        email: 'lockout.user@manila.ph',
        code: wrongOtp,
        newPassword: 'NewPassword9!',
      },
    });
    assert.equal(failRes.status, 400);
  }

  const lockRes = await callApi(store, '/auth/reset-password', {
    method: 'POST',
    body: {
      email: 'lockout.user@manila.ph',
      code: wrongOtp,
      newPassword: 'NewPassword9!',
    },
  });
  assert.equal(lockRes.status, 429);

  // Even the previously valid OTP is now invalidated after lockout
  const afterLock = await callApi(store, '/auth/reset-password', {
    method: 'POST',
    body: {
      email: 'lockout.user@manila.ph',
      code: realOtp,
      newPassword: 'NewPassword9!',
    },
  });
  assert.equal(afterLock.status, 400);
});

test('W3C Web Push VAPID keypair, SSRF rejection, RFC 8291 aes128gcm round-trip, and advisory fanout cleanup', async () => {
  const store = new InMemoryStore();

  // 1. Public VAPID key is auto-generated and stable across calls (65-byte uncompressed P-256 = 87 base64url chars)
  const key1 = await callApi(store, '/push/public-key');
  assert.equal(key1.status, 200);
  assert.equal(typeof key1.json.publicKey, 'string');
  assert.equal(b64urlDecode(key1.json.publicKey).length, 65);
  assert.equal(b64urlDecode(key1.json.publicKey)[0], 0x04);

  const key2 = await callApi(store, '/push/public-key');
  assert.equal(key2.json.publicKey, key1.json.publicKey);

  // Generate a realistic browser P-256 subscriber keypair + 16-byte auth secret
  const uaEcdh = createECDH('prime256v1');
  uaEcdh.generateKeys();
  const uaPubB64 = uaEcdh
    .getPublicKey()
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  const authSecret = randomBytes(16);
  const authB64 = authSecret
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

  // 2. SSRF protection blocks non-HTTPS and localhost/private endpoints
  const badHttp = await callApi(store, '/push/subscribe', {
    method: 'POST',
    body: {
      endpoint: 'http://fcm.googleapis.com/fcm/send/test',
      keys: { p256dh: uaPubB64, auth: authB64 },
    },
  });
  assert.equal(badHttp.status, 400);

  const badLocal = await callApi(store, '/push/subscribe', {
    method: 'POST',
    body: {
      endpoint: 'https://localhost:8443/internal',
      keys: { p256dh: uaPubB64, auth: authB64 },
    },
  });
  assert.equal(badLocal.status, 400);

  // 3. Valid HTTPS subscriptions are stored
  const activeEndpoint = 'https://fcm.googleapis.com/fcm/send/manila-device-active';
  const expiredEndpoint = 'https://fcm.googleapis.com/fcm/send/manila-device-gone';

  const sub1 = await callApi(store, '/push/subscribe', {
    method: 'POST',
    body: { endpoint: activeEndpoint, keys: { p256dh: uaPubB64, auth: authB64 } },
  });
  assert.equal(sub1.status, 201);

  const sub2 = await callApi(store, '/push/subscribe', {
    method: 'POST',
    body: { endpoint: expiredEndpoint, keys: { p256dh: uaPubB64, auth: authB64 } },
  });
  assert.equal(sub2.status, 201);

  // 4. Verify RFC 8291 aes128gcm encryption round-trips cleanly with the UA private key
  const samplePlaintext = JSON.stringify({
    title: 'EMERGENCY ALERT: Manila Flood Warning',
    body: 'Taft Ave — Evacuate to Rizal Memorial.',
  });
  const encrypted = encryptWebPushPayload(
    Buffer.from(samplePlaintext, 'utf8'),
    uaPubB64,
    authB64,
  );
  const salt = encrypted.subarray(0, 16);
  const keyIdLen = encrypted.readUInt8(20);
  const asPublic = encrypted.subarray(21, 21 + keyIdLen);
  const ciphertextWithTag = encrypted.subarray(21 + keyIdLen);
  const ciphertext = ciphertextWithTag.subarray(0, ciphertextWithTag.length - 16);
  const authTag = ciphertextWithTag.subarray(ciphertextWithTag.length - 16);

  const sharedSecret = uaEcdh.computeSecret(asPublic);
  const keyInfo = Buffer.concat([
    Buffer.from('WebPush: info\x00', 'ascii'),
    uaEcdh.getPublicKey(),
    asPublic,
  ]);
  const ikm = Buffer.from(hkdfSync('sha256', sharedSecret, authSecret, keyInfo, 32));
  const cek = Buffer.from(
    hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: aes128gcm\x00', 'ascii'), 16),
  );
  const nonce = Buffer.from(
    hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: nonce\x00', 'ascii'), 12),
  );
  const decipher = createDecipheriv('aes-128-gcm', cek, nonce);
  decipher.setAuthTag(authTag);
  const decryptedPadded = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  assert.equal(decryptedPadded[decryptedPadded.length - 1], 0x02);
  assert.equal(
    decryptedPadded.subarray(0, decryptedPadded.length - 1).toString('utf8'),
    samplePlaintext,
  );

  // 5. Publishing a DRRM advisory fans out Web Push and auto-deletes expired (410) endpoints
  const dispatched = [];
  const advRes = await callApi(store, '/admin/advisories', {
    method: 'POST',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: {
      title: 'Taft Avenue Flash Flood',
      message: 'Proceed to Rizal Memorial Sports Complex immediately.',
      severity: 'critical',
      area: 'Ermita / Malate, Manila',
    },
    sendWebPush: async (sub, payload) => {
      dispatched.push({ endpoint: sub.endpoint, payload });
      if (sub.endpoint === expiredEndpoint) {
        return { ok: false, status: 410, expired: true };
      }
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(advRes.status, 201);
  assert.equal(advRes.json.pushSent, 1);
  assert.equal(dispatched.length, 2);
  assert.ok(dispatched[0].payload.title.includes('EMERGENCY ALERT'));

  // Expired subscription should have been automatically pruned
  const remaining = await store.getPushSubscriptions();
  assert.equal(remaining.length, 1);
  assert.equal(remaining[0].endpoint, activeEndpoint);

  // Explicit unsubscribe removes the active subscription
  const unsub = await callApi(store, '/push/unsubscribe', {
    method: 'POST',
    body: { endpoint: activeEndpoint },
  });
  assert.equal(unsub.status, 200);
  assert.equal((await store.getPushSubscriptions()).length, 0);
});

test('API rate limiting enforces 429 with Retry-After on login and evaluations', async () => {
  const store = new InMemoryStore();
  const ipHeaders = { 'x-forwarded-for': '203.177.10.5' };

  // 1. Evaluations limited to 60/hr per IP (classroom/CGNAT-friendly ceiling)
  for (let i = 0; i < 60; i++) {
    const res = await callApi(store, '/evaluations', {
      method: 'POST',
      headers: ipHeaders,
      body: {
        functionalityScore: 4,
        usabilityScore: 4,
        reliabilityScore: 4,
        effectivenessScore: 4,
      },
    });
    assert.equal(res.status, 201);
  }
  const blockedEval = await callApi(store, '/evaluations', {
    method: 'POST',
    headers: ipHeaders,
    body: {
      functionalityScore: 4,
      usabilityScore: 4,
      reliabilityScore: 4,
      effectivenessScore: 4,
    },
  });
  assert.equal(blockedEval.status, 429);
  assert.ok(Number(blockedEval.headers.get('retry-after')) >= 1);

  // 1b. Oversized JSON payload (>128 KB) is rejected with 413 Payload Too Large
  const oversized = await callApi(store, '/auth/login', {
    method: 'POST',
    headers: { 'x-forwarded-for': '203.177.10.12' },
    body: { email: 'test@manila.ph', password: 'x'.repeat(140_000) },
  });
  assert.equal(oversized.status, 413);

  // 2. Login brute-force protection triggers 429 after 15 failed attempts for same IP+email
  for (let i = 0; i < 15; i++) {
    const res = await callApi(store, '/auth/login', {
      method: 'POST',
      headers: { 'x-forwarded-for': '203.177.10.9' },
      body: { email: 'victim@manila.ph', password: 'wrongpassword' },
    });
    assert.equal(res.status, 401);
  }
  const lockedLogin = await callApi(store, '/auth/login', {
    method: 'POST',
    headers: { 'x-forwarded-for': '203.177.10.9' },
    body: { email: 'victim@manila.ph', password: 'wrongpassword' },
  });
  assert.equal(lockedLogin.status, 429);
  assert.ok(Number(lockedLogin.headers.get('retry-after')) >= 1);
});

test('Family SOS check-in triggers Web Push to household relatives & DRRM admins (excluding sender)', async () => {
  const store = new InMemoryStore();

  const makeKeys = () => {
    const ecdh = createECDH('prime256v1');
    ecdh.generateKeys();
    const p256dh = ecdh
      .getPublicKey()
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
    const auth = randomBytes(16)
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
    return { p256dh, auth };
  };

  const member1 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'ana@manila.ph',
      password: 'password123',
      fullName: 'Ana Reyes',
      householdName: 'Reyes Family',
    },
  });
  const member2 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'ben@manila.ph',
      password: 'password123',
      fullName: 'Ben Reyes',
      inviteCode: member1.json.household.inviteCode,
    },
  });
  const admin = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'drrm.ops@manila.ph',
      password: 'password123',
      fullName: 'Manila DRRM Ops',
      adminCode: 'DRRM-TEST-ADMIN',
    },
  });

  // Subscribe sender, household relative, and admin
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: member1.json.token,
    body: { endpoint: 'https://fcm.googleapis.com/fcm/send/ana-self', keys: makeKeys() },
  });
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: member2.json.token,
    body: { endpoint: 'https://fcm.googleapis.com/fcm/send/ben-relative', keys: makeKeys() },
  });
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: admin.json.token,
    body: { endpoint: 'https://fcm.googleapis.com/fcm/send/drrm-admin', keys: makeKeys() },
  });

  // SAFE check-in does NOT trigger SOS push
  const safeDispatched = [];
  const safeRes = await callApi(store, '/checkins', {
    method: 'POST',
    token: member1.json.token,
    body: { status: 'SAFE', note: 'Safe at home' },
    sendWebPush: async (sub, payload) => {
      safeDispatched.push({ endpoint: sub.endpoint, payload });
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(safeRes.status, 201);
  assert.equal(safeRes.json.pushSent, 0);
  assert.equal(safeDispatched.length, 0);

  // NEED ASSISTANCE check-in pushes to relative + admin, NOT sender
  const sosDispatched = [];
  const sosRes = await callApi(store, '/checkins', {
    method: 'POST',
    token: member1.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Waist-deep flood on ground floor',
      latitude: 14.5794,
      longitude: 120.9936,
    },
    sendWebPush: async (sub, payload) => {
      sosDispatched.push({ endpoint: sub.endpoint, payload });
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(sosRes.status, 201);
  assert.equal(sosRes.json.pushSent, 2);
  const endpoints = sosDispatched.map((d) => d.endpoint).sort();
  assert.deepEqual(endpoints, [
    'https://fcm.googleapis.com/fcm/send/ben-relative',
    'https://fcm.googleapis.com/fcm/send/drrm-admin',
  ]);
  assert.ok(sosDispatched[0].payload.title.includes('FAMILY SOS'));
  assert.ok(sosDispatched[0].payload.body.includes('14.5794'));
});

test('Paginated Web Push advisory fanout delivers to > 250 subscribers without dropping any', async () => {
  const store = new InMemoryStore();
  const ecdh = createECDH('prime256v1');
  ecdh.generateKeys();
  const p256dh = ecdh
    .getPublicKey()
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  const auth = randomBytes(16)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

  for (let i = 0; i < 265; i++) {
    await store.upsertPushSubscription({
      endpoint: `https://fcm.googleapis.com/fcm/send/device-${i}`,
      p256dh,
      auth,
      userId: null,
    });
  }

  const seen = new Set();
  const res = await callApi(store, '/admin/advisories', {
    method: 'POST',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: {
      title: 'City-wide Typhoon Signal #3',
      message: 'Move to nearest evacuation shelter immediately.',
      severity: 'critical',
      area: 'City of Manila',
    },
    sendWebPush: async (sub) => {
      seen.add(sub.endpoint);
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(res.status, 201);
  assert.equal(res.json.pushSent, 265);
  assert.equal(seen.size, 265);
});

test('Shelter live occupancy, dynamic Manila flood corridors, and household member management', async () => {
  const store = new InMemoryStore();

  // 1. Public flood corridors & shelter occupancy
  const floodGet = await callApi(store, '/flood-status');
  assert.equal(floodGet.status, 200);
  assert.equal(floodGet.json.corridors.length, 5);
  assert.equal(floodGet.json.corridors[0].status, 'passable');

  const floodPatch = await callApi(store, '/admin/flood-status/manila_espana_dapitan', {
    method: 'PATCH',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: { status: 'knee_deep', notes: 'Not passable to light vehicles' },
  });
  assert.equal(floodPatch.status, 200);
  assert.equal(floodPatch.json.corridor.status, 'knee_deep');
  assert.equal(floodPatch.json.corridor.notes, 'Not passable to light vehicles');

  const shelterOcc = await callApi(store, '/shelters/manila_rizal_memorial', {
    method: 'PATCH',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: { currentOccupancy: 2450 },
  });
  assert.equal(shelterOcc.status, 200);
  assert.equal(shelterOcc.json.shelter.currentOccupancy, 2450);

  // Guest GET /shelters sees updated live occupancy
  const publicShelters = await callApi(store, '/shelters');
  assert.equal(publicShelters.status, 200);
  const rizal = publicShelters.json.shelters.find((s) => s.id === 'manila_rizal_memorial');
  assert.equal(rizal.currentOccupancy, 2450);

  // 2. Household member list, invite code rotation, and leaving multi-member household
  const u1 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'p1@manila.ph',
      password: 'password123',
      fullName: 'Pedro Santos',
      householdName: 'Santos Household',
    },
  });
  const oldCode = u1.json.household.inviteCode;

  // Solo member cannot leave
  const soloLeave = await callApi(store, '/households/leave', {
    method: 'POST',
    token: u1.json.token,
  });
  assert.equal(soloLeave.status, 400);

  // Member 2 joins
  const u2 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'p2@manila.ph',
      password: 'password123',
      fullName: 'Clara Santos',
      inviteCode: oldCode,
    },
  });
  assert.equal(u2.status, 201);

  const membersRes = await callApi(store, '/households/members', {
    token: u1.json.token,
  });
  assert.equal(membersRes.status, 200);
  assert.equal(membersRes.json.members.length, 2);

  // Rotate invite code invalidates old code
  const rotateRes = await callApi(store, '/households/invite-code/regenerate', {
    method: 'POST',
    token: u1.json.token,
  });
  assert.equal(rotateRes.status, 200);
  assert.notEqual(rotateRes.json.inviteCode, oldCode);
  assert.equal(rotateRes.json.inviteCode.length, 6);

  // Member 2 leaves into their own fresh household
  const leaveRes = await callApi(store, '/households/leave', {
    method: 'POST',
    token: u2.json.token,
  });
  assert.equal(leaveRes.status, 200);
  assert.ok(leaveRes.json.token);
  assert.notEqual(leaveRes.json.household.id, u1.json.household.id);

  // Original household now has only 1 member
  const membersAfter = await callApi(store, '/households/members', {
    token: u1.json.token,
  });
  assert.equal(membersAfter.json.members.length, 1);
});

test('OWASP password policy, RA 10173 JSON export, Admin Audit Trail + systemHealth, and ISO 25010 SD/role statistics', async () => {
  const store = new InMemoryStore();

  // 1. OWASP password complexity blocks weak passwords
  for (const weak of ['123456', 'abcdefgh', '12345678', 'abc123']) {
    const res = await callApi(store, '/auth/register', {
      method: 'POST',
      body: {
        email: `weak.${weak}@manila.ph`,
        password: weak,
        fullName: 'Weak Test',
      },
    });
    assert.equal(res.status, 400);
  }

  // Strong password (8+ chars, letter + number) succeeds
  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'resident.export@manila.ph',
      password: 'Manila2026',
      fullName: 'Maria Cruz',
      householdName: 'Cruz Family Manila',
    },
  });
  assert.equal(reg.status, 201);

  // 2. RA 10173 Section 18 portable JSON export
  const exportRes = await callApi(store, '/households/export', {
    token: reg.json.token,
  });
  assert.equal(exportRes.status, 200);
  assert.equal(exportRes.json.schemaVersion, 1);
  assert.ok(exportRes.json.complianceNotice.includes('10173'));
  assert.equal(exportRes.json.household.name, 'Cruz Family Manila');
  assert.equal(exportRes.json.account.email, 'resident.export@manila.ph');

  // 3. Admin mutations create immutable audit logs & export CSV
  const occRes = await callApi(store, '/shelters/manila_rizal_memorial', {
    method: 'PATCH',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: { currentOccupancy: 350 },
  });
  assert.equal(occRes.status, 200);

  const floodRes = await callApi(store, '/admin/flood-status/manila_taft_un_quirino', {
    method: 'PATCH',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: { status: 'gutter_deep', notes: 'Slow moving traffic near PGH' },
  });
  assert.equal(floodRes.status, 200);

  // 4. ISO/IEC 25010 evaluations with roles -> verify SD, verbal interpretation, distributions & CSV
  const e1 = await callApi(store, '/evaluations', {
    method: 'POST',
    body: {
      respondentLabel: 'Resident A',
      respondentRole: 'resident',
      functionalityScore: 5,
      usabilityScore: 4,
      reliabilityScore: 5,
      effectivenessScore: 5,
      readinessPercentage: 85,
    },
  });
  assert.equal(e1.status, 201);
  assert.equal(e1.json.evaluation.respondentRole, 'resident');

  const e2 = await callApi(store, '/evaluations', {
    method: 'POST',
    body: {
      respondentLabel: 'DRRM Officer B',
      respondentRole: 'drrm',
      functionalityScore: 4,
      usabilityScore: 5,
      reliabilityScore: 4,
      effectivenessScore: 4,
      readinessPercentage: 92,
    },
  });
  assert.equal(e2.status, 201);
  assert.equal(e2.json.evaluation.respondentRole, 'drrm');

  const e3 = await callApi(store, '/evaluations', {
    method: 'POST',
    body: {
      respondentLabel: 'Panelist C',
      respondentRole: 'it_expert',
      functionalityScore: 5,
      usabilityScore: 5,
      reliabilityScore: 5,
      effectivenessScore: 4,
      readinessPercentage: 90,
    },
  });
  assert.equal(e3.status, 201);

  const overview = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overview.status, 200);
  assert.equal(overview.json.systemHealth.databaseConnected, true);
  assert.equal(overview.json.systemHealth.rateLimitActive, true);
  assert.equal(overview.json.systemHealth.rlsEnabledTables, 15);
  assert.equal(overview.json.systemHealth.totalTables, 15);
  assert.ok(overview.json.systemHealth.pgVersion);
  assert.ok(overview.json.auditLogs.length >= 2);
  assert.equal(overview.json.auditLogs[0].action, 'UPDATE_FLOOD_CORRIDOR');
  assert.equal(overview.json.auditLogs[1].action, 'UPDATE_SHELTER');

  const evalSum = overview.json.evaluationSummary;
  assert.equal(evalSum.totalRespondents, 3);
  assert.equal(evalSum.byRole.resident, 1);
  assert.equal(evalSum.byRole.drrm, 1);
  assert.equal(evalSum.byRole.it_expert, 1);
  assert.ok(evalSum.standardDeviations.functionality > 0);
  assert.equal(evalSum.interpretations.overall, 'Highly Acceptable');
  assert.equal(evalSum.scoreDistributions.functionality[4], 2); // two '5' scores

  const auditCsv = await callApi(store, '/admin/audit-logs/export', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(auditCsv.status, 200);
  assert.ok(auditCsv.text.includes('UPDATE_FLOOD_CORRIDOR'));
  assert.ok(auditCsv.text.includes('UPDATE_SHELTER'));

  const evalCsv = await callApi(store, '/evaluations/export', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(evalCsv.status, 200);
  assert.ok(evalCsv.text.includes('respondent_role'));
  assert.ok(evalCsv.text.includes('verbal_interpretation'));
  assert.ok(evalCsv.text.includes('it_expert'));
});

test('admin access code brute-force rate limit lockout and SitRep CSV exports', async () => {
  const store = new InMemoryStore();

  // Seed a Manila resident with Family Plan + SOS check-in
  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'sitrep.resident@manila.ph',
      password: 'Password123',
      fullName: 'Juan Dela Cruz',
      householdName: 'Dela Cruz Household',
    },
  });
  assert.equal(reg.status, 201);

  await callApi(store, '/plan', {
    method: 'PUT',
    token: reg.json.token,
    body: {
      homeAddress: '123 España Blvd, Sampaloc, Manila',
      primaryMeetingPoint: 'Dapitan Sports Complex',
      personalContacts: [
        { name: 'Ana Cruz', agencyOrRelationship: 'Spouse', phoneNumber: '09171234567' },
      ],
    },
  });

  await callApi(store, '/checkins', {
    method: 'POST',
    token: reg.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Floodwater rising — stranded on 2nd floor.',
      latitude: 14.611,
      longitude: 120.992,
    },
  });

  // 1. Non-admin cannot export SitRep CSVs
  const unauthHhCsv = await callApi(store, '/admin/households/export', {
    token: reg.json.token,
  });
  assert.equal(unauthHhCsv.status, 403);
  const unauthCiCsv = await callApi(store, '/admin/checkins/export', {
    token: reg.json.token,
  });
  assert.equal(unauthCiCsv.status, 403);

  // 2. Authorized admin exports Households & SOS Check-Ins SitRep CSVs cleanly
  const hhCsv = await callApi(store, '/admin/households/export', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN', 'x-forwarded-for': '10.0.0.50' },
  });
  assert.equal(hhCsv.status, 200);
  assert.ok(hhCsv.text.includes('household_name,invite_code,primary_resident_name'));
  assert.ok(hhCsv.text.includes('Dela Cruz Household'));
  assert.ok(hhCsv.text.includes('Juan Dela Cruz'));
  assert.ok(hhCsv.text.includes('123 España Blvd, Sampaloc, Manila'));
  assert.ok(hhCsv.text.includes('09171234567'));

  const ciCsv = await callApi(store, '/admin/checkins/export', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN', 'x-forwarded-for': '10.0.0.50' },
  });
  assert.equal(ciCsv.status, 200);
  assert.ok(ciCsv.text.includes('timestamp_utc,status,acknowledged'));
  assert.ok(ciCsv.text.includes('NEED ASSISTANCE'));
  assert.ok(ciCsv.text.includes('sitrep.resident@manila.ph'));
  assert.ok(ciCsv.text.includes('09171234567'));

  // 3. Brute-forcing wrong x-admin-code locks out attacker IP on 10th failure (HTTP 429)
  const attackerIp = '203.0.113.99';
  for (let i = 0; i < 9; i++) {
    const fail = await callApi(store, '/admin/overview', {
      headers: { 'x-admin-code': `WRONG-CODE-${i}`, 'x-forwarded-for': attackerIp },
    });
    assert.equal(fail.status, 403);
  }

  const tenthFail = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'WRONG-CODE-9', 'x-forwarded-for': attackerIp },
  });
  assert.equal(tenthFail.status, 429);

  // Even a valid code from the locked-out attacker IP is blocked during lockout
  const blockedValid = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN', 'x-forwarded-for': attackerIp },
  });
  assert.equal(blockedValid.status, 429);

  // Legitimate admin from a different IP still succeeds & sees audit logs
  const legitOverview = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN', 'x-forwarded-for': '10.0.0.50' },
  });
  assert.equal(legitOverview.status, 200);
  const actions = legitOverview.json.auditLogs.map((l) => l.action);
  assert.ok(actions.includes('EXPORT_HOUSEHOLDS_CSV'));
  assert.ok(actions.includes('EXPORT_CHECKINS_CSV'));
  assert.ok(actions.includes('FAILED_ADMIN_CODE'));
});

test('SOS callback phone capture and targeted DRRM Rescue Update Web Push + in-app reply flow', async () => {
  const store = new InMemoryStore();

  const makeKeys = () => {
    const ecdh = createECDH('prime256v1');
    ecdh.generateKeys();
    const p256dh = ecdh
      .getPublicKey()
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
    const auth = randomBytes(16)
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
    return { p256dh, auth };
  };

  const distressed = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'rescue.target@manila.ph',
      password: 'Password123',
      fullName: 'Marco Santos',
      householdName: 'Santos Manila Household',
    },
  });
  const otherHousehold = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'other.neighbor@manila.ph',
      password: 'Password123',
      fullName: 'Liza Neighbor',
      householdName: 'Neighbor Household',
    },
  });
  const admin = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'ops.dispatcher@manila.ph',
      password: 'Password123',
      fullName: 'DRRMO Dispatcher',
      adminCode: 'DRRM-TEST-ADMIN',
    },
  });

  // Subscribe target household, unrelated household, and admin
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: distressed.json.token,
    body: {
      endpoint: 'https://fcm.googleapis.com/fcm/send/marco-phone',
      keys: makeKeys(),
    },
  });
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: otherHousehold.json.token,
    body: {
      endpoint: 'https://fcm.googleapis.com/fcm/send/other-phone',
      keys: makeKeys(),
    },
  });
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: admin.json.token,
    body: {
      endpoint: 'https://fcm.googleapis.com/fcm/send/admin-desk',
      keys: makeKeys(),
    },
  });

  // 1. Resident sends SOS with an on-the-spot callback number (without ever filling Family Plan)
  const sosPush = [];
  const sos = await callApi(store, '/checkins', {
    method: 'POST',
    token: distressed.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Floodwater rising — on 2nd floor.',
      contactPhone: '09178889900',
      latitude: 14.611,
      longitude: 120.992,
    },
    sendWebPush: async (sub, payload) => {
      sosPush.push({ endpoint: sub.endpoint, payload });
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(sos.status, 201);
  assert.equal(sos.json.checkin.contactPhone, '09178889900');
  assert.ok(sosPush[0].payload.body.includes('09178889900'));

  const overviewBefore = await callApi(store, '/admin/overview', {
    token: admin.json.token,
  });
  assert.equal(overviewBefore.status, 200);
  assert.equal(overviewBefore.json.recentCheckins[0].contactPhone, '09178889900');

  // 2. Admin sends live Rescue Update WITHOUT closing the SOS yet -> pushes ONLY to target household
  const replyPushes = [];
  const replyRes = await callApi(
    store,
    `/admin/checkins/${encodeURIComponent(sos.json.checkin.id)}`,
    {
      method: 'PATCH',
      token: admin.json.token,
      body: {
        dispatchReply:
          'Rescue boat en route to Sampaloc. Stay on 2nd floor and keep your phone reachable.',
      },
      sendWebPush: async (sub, payload) => {
        replyPushes.push({ endpoint: sub.endpoint, payload });
        return { ok: true, status: 201, expired: false };
      },
    },
  );
  assert.equal(replyRes.status, 200);
  assert.equal(replyRes.json.pushSent, 1);
  assert.equal(replyPushes.length, 1);
  assert.equal(
    replyPushes[0].endpoint,
    'https://fcm.googleapis.com/fcm/send/marco-phone',
  );
  assert.equal(replyPushes[0].payload.title, 'MANILA DRRMO RESCUE UPDATE');
  assert.equal(replyRes.json.checkin.acknowledgedAt, null);
  assert.ok(replyRes.json.checkin.dispatchReply.includes('Rescue boat en route'));
  assert.equal(replyRes.json.checkin.dispatchRepliedBy, 'DRRMO Dispatcher');

  // Resident GET /checkins immediately sees the live DRRM Rescue Update
  const residentCheckins = await callApi(store, '/checkins', {
    token: distressed.json.token,
  });
  assert.equal(residentCheckins.status, 200);
  assert.ok(
    residentCheckins.json.checkins[0].dispatchReply.includes('Rescue boat en route'),
  );

  // 3. Admin sends final update AND marks Assisted -> clears pending SOS & appears in CSV
  const assistRes = await callApi(
    store,
    `/admin/checkins/${encodeURIComponent(sos.json.checkin.id)}`,
    {
      method: 'PATCH',
      token: admin.json.token,
      body: {
        acknowledged: true,
        dispatchReply: 'Family safely assisted and transported to Dapitan Sports Complex.',
      },
      sendWebPush: async () => ({ ok: true, status: 201, expired: false }),
    },
  );
  assert.equal(assistRes.status, 200);
  assert.ok(assistRes.json.checkin.acknowledgedAt);

  const csvRes = await callApi(store, '/admin/checkins/export', {
    token: admin.json.token,
  });
  assert.equal(csvRes.status, 200);
  assert.ok(csvRes.text.includes('dispatch_reply'));
  assert.ok(csvRes.text.includes('Dapitan Sports Complex'));
  assert.ok(csvRes.text.includes('09178889900'));
});

test('Resident registration captures mobile number, auto-populates Admin Households/Check-Ins, and supports PATCH /auth/profile', async () => {
  const store = new InMemoryStore();

  // 1. Non-11-digit, non-numeric, or non-09-prefix phone numbers on registration are rejected
  for (const invalidPhone of [
    'not-a-phone',
    '0917555123',
    '091755512345',
    '0917-555-1234',
    '12345678901',
    '08175551234',
  ]) {
    const badPhone = await callApi(store, '/auth/register', {
      method: 'POST',
      body: {
        email: `bad.${invalidPhone.replace(/[^a-z0-9]/gi, '')}@manila.ph`,
        password: 'Password123',
        fullName: 'Bad Phone User',
        phoneNumber: invalidPhone,
      },
    });
    assert.equal(badPhone.status, 400);
  }

  // 2. Valid exact 11-digit mobile number persists to user + household plan + Admin overview
  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'mobile.resident@manila.ph',
      password: 'Password123',
      fullName: 'Elena Bautista',
      phoneNumber: '09175551234',
      householdName: 'Bautista Family',
    },
  });
  assert.equal(reg.status, 201);
  assert.equal(reg.json.user.phoneNumber, '09175551234');

  const me = await callApi(store, '/auth/me', { token: reg.json.token });
  assert.equal(me.status, 200);
  assert.equal(me.json.user.phoneNumber, '09175551234');

  // Resident sends SOS without re-typing phone -> Admin still resolves registered account phone
  const sos = await callApi(store, '/checkins', {
    method: 'POST',
    token: reg.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Trapped by floodwater in Paco.',
      latitude: 14.581,
      longitude: 120.994,
    },
  });
  assert.equal(sos.status, 201);

  const overview = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overview.status, 200);
  assert.equal(overview.json.households[0].accounts[0].phoneNumber, '09175551234');
  assert.equal(overview.json.households[0].emergencyContacts[0].phoneNumber, '09175551234');
  assert.equal(overview.json.recentCheckins[0].contactPhone, '09175551234');

  // 3. Resident can update their mobile number via PATCH /auth/profile (strict 11 digits only)
  const badPatch = await callApi(store, '/auth/profile', {
    method: 'PATCH',
    token: reg.json.token,
    body: { phoneNumber: '0918-777-4321' },
  });
  assert.equal(badPatch.status, 400);

  const okPatch = await callApi(store, '/auth/profile', {
    method: 'PATCH',
    token: reg.json.token,
    body: { phoneNumber: '09187774321' },
  });
  assert.equal(okPatch.status, 200);
  assert.equal(okPatch.json.user.phoneNumber, '09187774321');

  const overviewAfter = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overviewAfter.json.households[0].accounts[0].phoneNumber, '09187774321');
  assert.equal(overviewAfter.json.recentCheckins[0].contactPhone, '09187774321');
});

test('Duplicate SOS burst guard (429 within 15s) and auto-resolve active SOS when resident confirms SAFE', async () => {
  const store = new InMemoryStore();

  const reg = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'safe.resolve@manila.ph',
      password: 'Password123',
      fullName: 'Carlos Mendoza',
      phoneNumber: '09172223344',
      householdName: 'Mendoza Family',
    },
  });
  assert.equal(reg.status, 201);

  // 1. First NEED ASSISTANCE succeeds
  const sos1 = await callApi(store, '/checkins', {
    method: 'POST',
    token: reg.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Knee-deep flood entering house.',
      latitude: 14.59,
      longitude: 120.98,
    },
  });
  assert.equal(sos1.status, 201);

  // 2. Immediate duplicate NEED ASSISTANCE within 15s is blocked with 429 + Retry-After
  const sosDup = await callApi(store, '/checkins', {
    method: 'POST',
    token: reg.json.token,
    body: {
      status: 'NEED ASSISTANCE',
      note: 'Accidental double-tap SOS.',
    },
  });
  assert.equal(sosDup.status, 429);
  assert.ok(Number(sosDup.headers.get('retry-after')) >= 1);

  const overviewPending = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overviewPending.json.counts.checkinsNeedingHelp, 1);

  // 3. Switching immediately to SAFE is NOT blocked and auto-resolves the prior pending SOS
  const safeRes = await callApi(store, '/checkins', {
    method: 'POST',
    token: reg.json.token,
    body: {
      status: 'SAFE',
      note: 'Moved to 2nd floor / rescued and safe now.',
    },
  });
  assert.equal(safeRes.status, 201);
  assert.equal(safeRes.json.resolvedPendingCount, 1);

  const overviewResolved = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overviewResolved.json.counts.checkinsNeedingHelp, 0);
  const resolvedSos = overviewResolved.json.recentCheckins.find(
    (c) => c.id === sos1.json.checkin.id,
  );
  assert.ok(resolvedSos?.acknowledgedAt);
  assert.ok(resolvedSos?.acknowledgedBy?.includes('Confirmed Safe'));
});

test('In-app WebRTC voice call signaling enforces RBAC/household isolation, exchanges SDP + ICE, and notifies via push', async () => {
  const store = new InMemoryStore();

  const hh1 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'voice.hh1@manila.ph',
      password: 'Password123',
      fullName: 'Maria Santos',
      phoneNumber: '09175550101',
      householdName: 'Santos Household',
    },
  });
  assert.equal(hh1.status, 201);

  const hh2 = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'voice.hh2@manila.ph',
      password: 'Password123',
      fullName: 'Pedro Cruz',
      phoneNumber: '09175550202',
      householdName: 'Cruz Household',
    },
  });
  assert.equal(hh2.status, 201);

  const admin = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'voice.admin@manila.ph',
      password: 'Password123',
      fullName: 'Manila DRRMO Dispatcher',
      adminCode: 'DRRM-TEST-ADMIN',
    },
  });
  assert.equal(admin.status, 201);

  // Resident cannot initiate /admin/calls
  const nonAdminCall = await callApi(store, '/admin/calls', {
    method: 'POST',
    token: hh1.json.token,
    body: {
      householdId: hh1.json.household.id,
      offer: { type: 'offer', sdp: 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\n' },
    },
  });
  assert.equal(nonAdminCall.status, 403);

  // Subscribe hh1 to web push and verify incoming call sends high-urgency push
  const ecdh = createECDH('prime256v1');
  ecdh.generateKeys();
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: hh1.json.token,
    body: {
      endpoint: 'https://fcm.googleapis.com/fcm/send/voice-hh1-device',
      keys: {
        p256dh: ecdh.getPublicKey().toString('base64url'),
        auth: randomBytes(16).toString('base64url'),
      },
    },
  });

  const pushed = [];
  const startRes = await callApi(store, '/admin/calls', {
    method: 'POST',
    token: admin.json.token,
    body: {
      householdId: hh1.json.household.id,
      offer: { type: 'offer', sdp: 'v=0\r\no=- 123 1 IN IP4 127.0.0.1\r\ns=Offer\r\n' },
      candidates: [
        { candidate: 'candidate:1 1 UDP 2122252543 192.168.1.5 54321 typ host', sdpMid: '0', sdpMLineIndex: 0 },
      ],
    },
    sendWebPush: async (sub, payload) => {
      pushed.push({ endpoint: sub.endpoint, payload });
      return { ok: true, status: 201, expired: false };
    },
  });
  assert.equal(startRes.status, 201);
  assert.equal(startRes.json.call.status, 'ringing');
  assert.ok(startRes.json.call.offer.sdp.endsWith('\r\n'));
  assert.equal(startRes.json.call.callerCandidates.length, 1);
  assert.equal(startRes.json.pushSent, 1);
  assert.ok(pushed[0].payload.title.includes('Incoming Manila DRRMO Voice Call'));

  const callId = startRes.json.call.id;

  // Target household sees the incoming ringing call; unrelated household sees null & 403 on direct access
  const incoming1 = await callApi(store, '/calls/incoming', { token: hh1.json.token });
  assert.equal(incoming1.status, 200);
  assert.equal(incoming1.json.call?.id, callId);

  const incoming2 = await callApi(store, '/calls/incoming', { token: hh2.json.token });
  assert.equal(incoming2.status, 200);
  assert.equal(incoming2.json.call, null);

  const forbiddenGet = await callApi(store, `/calls/${callId}`, { token: hh2.json.token });
  assert.equal(forbiddenGet.status, 403);

  const forbiddenAnswer = await callApi(store, `/calls/${callId}/answer`, {
    method: 'POST',
    token: hh2.json.token,
    body: { answer: { type: 'answer', sdp: 'v=0\r\ns=Hijack\r\n' } },
  });
  assert.equal(forbiddenAnswer.status, 403);

  // Target household answers call + adds ICE candidate
  const answerRes = await callApi(store, `/calls/${callId}/answer`, {
    method: 'POST',
    token: hh1.json.token,
    body: {
      answer: { type: 'answer', sdp: 'v=0\r\no=- 456 1 IN IP4 127.0.0.1\r\ns=Answer\r\n' },
      candidates: [
        { candidate: 'candidate:2 1 UDP 2122252543 192.168.1.9 55555 typ host', sdpMid: '0', sdpMLineIndex: 0 },
      ],
    },
  });
  assert.equal(answerRes.status, 200);
  assert.equal(answerRes.json.call.status, 'connected');
  assert.equal(answerRes.json.call.answeredBy, 'Maria Santos');
  assert.equal(answerRes.json.call.calleeCandidates.length, 1);

  // Double-answering a connected call returns 409 Conflict
  const doubleAnswer = await callApi(store, `/calls/${callId}/answer`, {
    method: 'POST',
    token: hh1.json.token,
    body: { answer: { type: 'answer', sdp: 'v=0\r\ns=Dup\r\n' } },
  });
  assert.equal(doubleAnswer.status, 409);

  // Admin polls call & sees answer + callee ICE, then appends another caller ICE candidate
  const adminPoll = await callApi(store, `/calls/${callId}`, { token: admin.json.token });
  assert.equal(adminPoll.status, 200);
  assert.equal(adminPoll.json.call.answer?.type, 'answer');
  assert.equal(adminPoll.json.call.calleeCandidates.length, 1);

  const addIce = await callApi(store, `/calls/${callId}/ice`, {
    method: 'POST',
    token: admin.json.token,
    body: {
      candidates: [
        { candidate: 'candidate:3 1 UDP 1686052607 203.177.1.2 60000 typ srflx', sdpMid: '0', sdpMLineIndex: 0 },
      ],
    },
  });
  assert.equal(addIce.status, 200);
  assert.equal(addIce.json.call.callerCandidates.length, 2);

  // Admin ends the call
  const endRes = await callApi(store, `/calls/${callId}/end`, {
    method: 'POST',
    token: admin.json.token,
    body: { reason: 'ended' },
  });
  assert.equal(endRes.status, 200);
  assert.equal(endRes.json.call.status, 'ended');
  assert.ok(endRes.json.call.endedAt);

  // Incoming queue is now empty for hh1
  const incomingAfter = await callApi(store, '/calls/incoming', { token: hh1.json.token });
  assert.equal(incomingAfter.json.call, null);

  // ICE config returns STUN + TURN servers for authenticated callers and rejects unauthenticated requests
  const unauthIce = await callApi(store, '/calls/ice-config');
  assert.equal(unauthIce.status, 401);

  const authIce = await callApi(store, '/calls/ice-config', { token: hh1.json.token });
  assert.equal(authIce.status, 200);
  assert.ok(Array.isArray(authIce.json.iceServers));
  assert.ok(authIce.json.iceServers.some((s) => String(s.urls).startsWith('stun:')));
  assert.equal(typeof authIce.json.hasTurn, 'boolean');
});

test('Simultaneous multi-resident registrations on shared Wi-Fi handle concurrency, duplicate email races, and shared invite codes cleanly', async () => {
  const store = new InMemoryStore();
  const sharedWifi = { 'x-forwarded-for': '198.51.100.77' };

  // 1. 20 distinct residents registering at the exact same time from the same school Wi-Fi IP
  const burstResults = await Promise.all(
    Array.from({ length: 20 }, (_, i) =>
      callApi(store, '/auth/register', {
        method: 'POST',
        headers: sharedWifi,
        body: {
          email: `resident.burst.${i}@manila.ph`,
          password: 'Password123',
          fullName: `Resident ${i + 1}`,
          phoneNumber: `0917555${String(1000 + i)}`,
          householdName: `Manila Family ${i + 1}`,
        },
      }),
    ),
  );

  for (const res of burstResults) {
    assert.equal(res.status, 201);
    assert.ok(res.json.token);
  }
  const uniqueUserIds = new Set(burstResults.map((r) => r.json.user.id));
  const uniqueHouseholdIds = new Set(burstResults.map((r) => r.json.household.id));
  const uniqueInviteCodes = new Set(burstResults.map((r) => r.json.household.inviteCode));
  assert.equal(uniqueUserIds.size, 20);
  assert.equal(uniqueHouseholdIds.size, 20);
  assert.equal(uniqueInviteCodes.size, 20);

  // 2. 5 simultaneous duplicate-email requests race cleanly: exactly 1 succeeds (201), 4 return 409 (zero 500s)
  const dupRace = await Promise.all(
    Array.from({ length: 5 }, () =>
      callApi(store, '/auth/register', {
        method: 'POST',
        headers: sharedWifi,
        body: {
          email: 'race.doubletap@manila.ph',
          password: 'Password123',
          fullName: 'Double Tap Resident',
          phoneNumber: '09179998877',
          householdName: 'Double Tap Household',
        },
      }),
    ),
  );
  const createdCount = dupRace.filter((r) => r.status === 201).length;
  const conflictCount = dupRace.filter((r) => r.status === 409).length;
  const serverErrCount = dupRace.filter((r) => r.status >= 500).length;
  assert.equal(createdCount, 1);
  assert.equal(conflictCount, 4);
  assert.equal(serverErrCount, 0);

  // Verify no orphaned empty households were left behind by the 4 aborted race attempts
  const overviewAfterRace = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(overviewAfterRace.json.counts.households, 21);

  // 3. 5 family relatives joining the same invite code at the exact same millisecond
  const targetCode = burstResults[0].json.household.inviteCode;
  const targetHouseholdId = burstResults[0].json.household.id;
  const joinBurst = await Promise.all(
    Array.from({ length: 5 }, (_, i) =>
      callApi(store, '/auth/register', {
        method: 'POST',
        headers: sharedWifi,
        body: {
          email: `relative.${i}@manila.ph`,
          password: 'Password123',
          fullName: `Relative ${i + 1}`,
          phoneNumber: `0918444${String(2000 + i)}`,
          inviteCode: targetCode,
        },
      }),
    ),
  );
  for (const r of joinBurst) {
    assert.equal(r.status, 201);
    assert.equal(r.json.household.id, targetHouseholdId);
  }
  const membersRes = await callApi(store, '/households/members', {
    token: burstResults[0].json.token,
  });
  assert.equal(membersRes.status, 200);
  assert.equal(membersRes.json.members.length, 6);
});

test('v79 hardening: shared-Wi-Fi 50-user login burst, per-account brute-force lockout, coordinate bounds, and join rate-limit', async () => {
  const store = new InMemoryStore();
  const schoolIp = { 'x-forwarded-for': '203.0.113.55' };

  // Register 50 distinct visitors behind one school Wi-Fi IP and sign all 50 in concurrently
  const creds = [];
  for (let i = 0; i < 50; i++) {
    const email = `launch.visitor.${i}@manila.ph`;
    const password = 'Password123';
    const reg = await callApi(store, '/auth/register', {
      method: 'POST',
      headers: schoolIp,
      body: {
        email,
        password,
        fullName: `Visitor ${i + 1}`,
        phoneNumber: `0917666${String(1000 + i)}`,
      },
    });
    assert.equal(reg.status, 201);
    creds.push({ email, password, token: reg.json.token });
  }

  const loginBurst = await Promise.all(
    creds.map((c) =>
      callApi(store, '/auth/login', {
        method: 'POST',
        headers: schoolIp,
        body: { email: c.email, password: c.password },
      }),
    ),
  );
  for (const r of loginBurst) {
    assert.equal(r.status, 200);
  }

  // Per-account brute-force protection still triggers 429 on 16th attempt for a single email
  let got429 = false;
  for (let i = 0; i < 16; i++) {
    const bad = await callApi(store, '/auth/login', {
      method: 'POST',
      headers: { 'x-forwarded-for': '203.0.113.99' },
      body: { email: creds[0].email, password: 'WrongPassword9' },
    });
    if (bad.status === 429) got429 = true;
  }
  assert.equal(got429, true);

  // Check-in rejects invalid contactPhone script/letters (400) and nulls out-of-range lat/lng
  const badPhoneCheckin = await callApi(store, '/checkins', {
    method: 'POST',
    token: creds[0].token,
    body: { status: 'NEED ASSISTANCE', note: 'Test', contactPhone: '<script>alert(1)</script>' },
  });
  assert.equal(badPhoneCheckin.status, 400);

  const badCoordCheckin = await callApi(store, '/checkins', {
    method: 'POST',
    token: creds[0].token,
    body: { status: 'SAFE', note: 'Safe', latitude: 9999, longitude: -500 },
  });
  assert.equal(badCoordCheckin.status, 201);
  assert.equal(badCoordCheckin.json.checkin.latitude, null);
  assert.equal(badCoordCheckin.json.checkin.longitude, null);

  // /households/join enforces 20/15m rate limit per user
  let joinRateLimited = false;
  for (let i = 0; i < 22; i++) {
    const j = await callApi(store, '/households/join', {
      method: 'POST',
      token: creds[1].token,
      body: { inviteCode: 'ZZZZZZ' },
    });
    if (j.status === 429) joinRateLimited = true;
  }
  assert.equal(joinRateLimited, true);
});

test('v80 Manila LGU / Barangay Kit Assistance flow: submit, BOLA isolation, admin RBAC, pickup reply, audit log, and Web Push', async () => {
  const store = new InMemoryStore();
  const pushLog = [];
  const fakeSendPush = async (sub, payload) => {
    pushLog.push({ endpoint: sub.endpoint, payload });
    return { ok: true, status: 201 };
  };

  // Register Resident A & Resident B (two separate households) + Admin
  const resA = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'resident.a@manila.ph',
      password: 'Password123',
      fullName: 'Aling Nena',
      phoneNumber: '09171234501',
      householdName: 'Nena Household',
    },
  });
  assert.equal(resA.status, 201);

  const resB = await callApi(store, '/auth/register', {
    method: 'POST',
    body: {
      email: 'resident.b@manila.ph',
      password: 'Password123',
      fullName: 'Mang Kanor',
      phoneNumber: '09181234502',
      householdName: 'Kanor Household',
    },
  });
  assert.equal(resB.status, 201);

  // Subscribe Resident A to Web Push so we verify LGU pickup notification delivery
  await callApi(store, '/push/subscribe', {
    method: 'POST',
    token: resA.json.token,
    body: {
      endpoint: 'https://fcm.googleapis.com/fcm/send/resident-a-kit-sub',
      keys: {
        p256dh: 'B'.repeat(87),
        auth: 'A'.repeat(22),
      },
    },
  });

  // Validation rejects empty barangay or empty items
  const invalidReq = await callApi(store, '/kit-assistance', {
    method: 'POST',
    token: resA.json.token,
    body: { district: 'Tondo', barangay: '', requestedItems: ['Water'] },
  });
  assert.equal(invalidReq.status, 400);

  // Resident A submits a Barangay Go-Bag refill request (Budget-Saver tier)
  const created = await callApi(store, '/kit-assistance', {
    method: 'POST',
    token: resA.json.token,
    body: {
      district: 'Tondo',
      barangay: 'Barangay 105 (Baseco / Tondo)',
      contactPhone: '09171234501',
      budgetTier: 'budget',
      requestedItems: ['Drinking Water (1L)', 'Canned Goods', 'Paracetamol 500mg'],
      notes: 'Expired canned food and low-income household with 1 senior.',
    },
    sendWebPush: fakeSendPush,
  });
  assert.equal(created.status, 201);
  assert.equal(created.json.request.status, 'pending');
  assert.equal(created.json.request.budgetTier, 'budget');
  const reqId = created.json.request.id;

  // BOLA isolation: Resident A sees their request; Resident B sees 0
  const listA = await callApi(store, '/kit-assistance', { token: resA.json.token });
  assert.equal(listA.status, 200);
  assert.equal(listA.json.requests.length, 1);
  assert.equal(listA.json.requests[0].id, reqId);

  const listB = await callApi(store, '/kit-assistance', { token: resB.json.token });
  assert.equal(listB.status, 200);
  assert.equal(listB.json.requests.length, 0);

  // RBAC: Resident cannot approve their own request
  const residentApprove = await callApi(store, `/admin/kit-assistance/${reqId}`, {
    method: 'PATCH',
    token: resA.json.token,
    body: { status: 'approved', lguReply: 'Self approved' },
  });
  assert.equal(residentApprove.status, 403);

  // Admin Overview lists the pending request
  const ovBefore = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.equal(ovBefore.status, 200);
  assert.equal(ovBefore.json.counts.pendingKitAssistance, 1);
  assert.equal(ovBefore.json.kitAssistanceRequests.length, 1);
  assert.equal(ovBefore.json.kitAssistanceRequests[0].householdName, 'Nena Household');

  // Admin marks request Ready for Pickup with Barangay Hall reply -> pushes to Resident A + logs audit
  const adminPatch = await callApi(store, `/admin/kit-assistance/${reqId}`, {
    method: 'PATCH',
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
    body: {
      status: 'ready_for_pickup',
      lguReply: 'Approved! Claim your Vital Care Kit refill at Brgy. 105 Hall (9AM–4PM) with Manila ID.',
    },
    sendWebPush: fakeSendPush,
  });
  assert.equal(adminPatch.status, 200);
  assert.equal(adminPatch.json.request.status, 'ready_for_pickup');
  assert.equal(adminPatch.json.pushSent, 1);
  assert.ok(pushLog.some((p) => p.payload.title.includes('READY FOR PICKUP')));

  // Resident A fetches updated status & LGU pickup message
  const listAAfter = await callApi(store, '/kit-assistance', { token: resA.json.token });
  assert.equal(listAAfter.json.requests[0].status, 'ready_for_pickup');
  assert.ok(listAAfter.json.requests[0].lguReply.includes('Brgy. 105 Hall'));

  // Audit log includes UPDATE_KIT_ASSISTANCE
  const ovAfter = await callApi(store, '/admin/overview', {
    headers: { 'x-admin-code': 'DRRM-TEST-ADMIN' },
  });
  assert.ok(
    ovAfter.json.auditLogs.some((l) => l.action === 'UPDATE_KIT_ASSISTANCE'),
  );

  // Barcode proxy rejects non-numeric/short codes safely (400)
  const badBarcode = await callApi(store, '/barcode/not-a-barcode');
  assert.equal(badBarcode.status, 400);
});
