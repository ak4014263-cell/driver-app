import * as admin from "firebase-admin";
import {CallableRequest, HttpsError} from "firebase-functions/v2/https";

if (!admin.apps.length) {
  admin.initializeApp();
}

export type AuthContext = {
  uid: string;
  token: admin.auth.DecodedIdToken;
};

/**
 * Require a verified Firebase Auth user on a callable request.
 */
export function requireAuth(request: CallableRequest): AuthContext {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return {
    uid: request.auth.uid,
    token: request.auth.token as admin.auth.DecodedIdToken,
  };
}

/**
 * Load role from Firestore users/{uid}. Never trust client-supplied role.
 */
export async function getUserRole(uid: string): Promise<string | null> {
  const snap = await admin.firestore().collection("users").doc(uid).get();
  if (!snap.exists) {
    return null;
  }
  const role = snap.data()?.role;
  return typeof role === "string" ? role : null;
}

export async function requireDriver(uid: string): Promise<void> {
  const role = await getUserRole(uid);
  // Existing apps use values like "driver" (Constant.userRoleDriver).
  if (role !== "driver") {
    throw new HttpsError("permission-denied", "Driver role required.");
  }
}

export {admin};
