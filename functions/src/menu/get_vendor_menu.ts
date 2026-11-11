import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, MENU_FUNCTION_SECRETS, hasRedisConfig} from "../config";
import {getVendorMenuCached} from "./menu_cache";

/**
 * Shared menu API for customers.
 *
 * Flow: Redis hit → return | miss → lock → Firestore → Redis SET (TTL) → return
 * Published products only. Auth optional (menus are public browse data).
 */
export const getVendorMenu = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...MENU_FUNCTION_SECRETS],
    // Menus can be large; keep a bit of headroom for cold starts + Redis.
    timeoutSeconds: 30,
    memory: "512MiB",
  },
  async (request) => {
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

    const forceRefresh = data.forceRefresh === true;

    try {
      const menu = await getVendorMenuCached(vendorId, {forceRefresh});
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
      console.error("[getVendorMenu] failed:", message);
      throw new HttpsError("unavailable", "Failed to load vendor menu.");
    }
  },
);
