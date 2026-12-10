#!/usr/bin/env node
/**
 * Grants or removes the `admin` custom claim on ONE Firebase Auth account.
 *
 * Why: admin rights in firestore.rules (isAdmin()), functions/rippleModeration.js
 * (isAdminToken) and the client (src/lib/adminAccess.ts) come only from the owner's
 * fixed UID or this claim. The e-mail address no longer counts, so any admin account
 * other than the owner's needs the claim once.
 *
 * Who runs it: the owner, by hand, with his own Google credentials
 * (`gcloud auth application-default login` as an owner of the project). Nothing in
 * CI or deploy runs it. It prints no token and no e-mail address.
 *
 * Usage (look the UID up in Firebase console → Authentication, never by e-mail here):
 *   node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID>            # dry run
 *   node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID> --apply    # grant
 *   node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID> --revoke --apply
 *
 * The user must sign out and in again (or the admin screen's «تحديث الصلاحيات»
 * button refreshes the token) before the claim takes effect.
 */
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const args = process.argv.slice(2);
const value = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? String(args[i + 1] || '') : '';
};
const project = value('--project');
const uid = value('--uid');
const revoke = args.includes('--revoke');
const apply = args.includes('--apply');

if (!/^[a-z0-9-]{4,40}$/.test(project) || !/^[A-Za-z0-9_-]{6,128}$/.test(uid)) {
  console.error('Usage: node scripts/set-admin-claim.mjs --project <id> --uid <uid> [--revoke] [--apply]');
  process.exit(2);
}

initializeApp({ credential: applicationDefault(), projectId: project });
const auth = getAuth();

const user = await auth.getUser(uid);
const current = { ...(user.customClaims || {}) };
const next = { ...current };
if (revoke) delete next.admin;
else next.admin = true;

console.log(`project: ${project}`);
console.log(`uid: ${uid}`);
console.log(`disabled: ${user.disabled}`);
console.log(`admin claim now: ${current.admin === true}`);
console.log(`admin claim after: ${next.admin === true}`);

if (!apply) {
  console.log('Dry run. Add --apply to write the claim.');
  process.exit(0);
}

await auth.setCustomUserClaims(uid, next);
console.log('Done. The account must refresh its ID token (sign out and in) to see the change.');
