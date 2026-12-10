/**
 * Single source of truth for the owner/admin identity on the client.
 * Same rule as isAdmin() in firestore.rules and isAdminToken() in
 * functions/rippleModeration.js: the owner's fixed UID, or the `admin` custom
 * claim that only firebase-admin can set (scripts/set-admin-claim.mjs).
 *
 * The e-mail address is never an admin signal: whoever controls that mailbox,
 * or a Google/Apple account carrying it, would otherwise become admin.
 * (The client check is only UX; Firestore rules and the server are the real gate.)
 */
export const OWNER_UID = 'VfYbpLBoYFQGoVyBVOlMfVCESdm1';

export function isAdminIdentity(user: { uid?: string | null } | null | undefined): boolean {
  if (!user) return false;
  return user.uid === OWNER_UID;
}

/** True when the verified ID token carries the `admin` custom claim. */
export function hasAdminClaim(claims: Record<string, unknown> | null | undefined): boolean {
  return !!claims && claims.admin === true;
}
