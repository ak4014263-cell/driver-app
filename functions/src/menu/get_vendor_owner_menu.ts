import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, MENU_FUNCTION_SECRETS, hasRedisConfig} from "../config";
import {admin, requireAuth} from "../auth/verify_token";
import {getVendorOwnerMenuCached} from "./menu_cache";

/**
 * Restaurant app menu API (includes unpublished products).
 * Requires Firebase Auth; caller must own the vendor (role vendor|employee).
 */
export const getVendorOwnerMenu = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...MENU_FUNCTION_SECRETS],
    timeoutSeconds: 30,
    memory: "512MiB",
  },
  async (request) => {
    const {uid} = requireAuth(request);

    if (!hasRedisConfig()) {
      throw new HttpsError(
        "failed-precondition",
        "Redis is not configured (REDIS_URL or HOST/PORT/PASSWORD).",
      );
    }

    const data = (request.data ?? {}) as {
      vendorId?: unknown;
      forceRefresh?: unknown;
    };

    const vendorId =
      typeof data.vendorId === "string" ? data.vendorId.trim() : "";
    if (!vendorId) {
      throw new HttpsError("invalid-argument", "vendorId is required.");
    }

    const userSnap = await admin.firestore().collection("users").doc(uid).get();
    if (!userSnap.exists) {
      throw new HttpsError("permission-denied", "User profile not found.");
    }
    const user = userSnap.data() ?? {};
    const role = typeof user.role === "string" ? user.role : "";
    const userVendorId =
      typeof user.vendorID === "string" ? user.vendorID.trim() : "";

    if (role !== "vendor" && role !== "employee") {
      throw new HttpsError(
        "permission-denied",
        "Only restaurant owners/employees can load the owner menu.",
      );
    }
    if (!userVendorId || userVendorId !== vendorId) {
      throw new HttpsError(
        "permission-denied",
        "Not allowed to load another restaurant's full menu.",
      );
    }

    const forceRefresh = data.forceRefresh === true;

    try {
      const menu = await getVendorOwnerMenuCached(vendorId, {forceRefresh});
      return {
        ok: true,
        vendorId: menu.vendorId,
        menuVersion: menu.menuVersion,
        cachedAt: menu.cachedAt,
        source: menu.source,
        products: menu.products,
      };
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getVendorOwnerMenu] failed:", message);
      throw new HttpsError("unavailable", "Failed to load owner menu.");
    }
  },
);
