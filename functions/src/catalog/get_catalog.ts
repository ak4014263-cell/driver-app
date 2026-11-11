import {onCall, HttpsError} from "firebase-functions/v2/https";
import {CACHE_FUNCTION_SECRETS, FUNCTIONS_REGION, hasRedisConfig} from "../config";
import {getCatalogCached, isCatalogFamily} from "./catalog_cache";

/**
 * Shared catalog lists for Flutter home / filters (Redis-backed).
 */
export const getCatalog = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...CACHE_FUNCTION_SECRETS],
  },
  async (request) => {
    const data = (request.data ?? {}) as {
      family?: unknown;
      forceRefresh?: unknown;
    };

    if (!isCatalogFamily(data.family)) {
      throw new HttpsError(
        "invalid-argument",
        "family must be a known catalog family.",
      );
    }

    try {
      if (!hasRedisConfig()) {
        const payload = await getCatalogCached(data.family, {forceRefresh: true});
        return {ok: true, ...payload, source: "firestore", redis: false};
      }
      const payload = await getCatalogCached(data.family, {
        forceRefresh: data.forceRefresh === true,
      });
      return {ok: true, ...payload, redis: true};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getCatalog]", message);
      throw new HttpsError("unavailable", "Failed to load catalog.");
    }
  },
);
