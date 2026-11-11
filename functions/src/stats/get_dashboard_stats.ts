import {onCall, HttpsError} from "firebase-functions/v2/https";
import {
  CACHE_FUNCTION_SECRETS,
  FUNCTIONS_REGION,
  hasRedisConfig,
} from "../config";
import {requireAuth} from "../auth/verify_token";
import {getDashboardStatsCached} from "./dashboard_stats";

/**
 * Admin dashboard counts — aggregation queries + short Redis TTL.
 * Any authenticated caller (admin panel session) may read aggregate stats.
 */
export const getDashboardStats = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...CACHE_FUNCTION_SECRETS],
  },
  async (request) => {
    requireAuth(request);

    const forceRefresh =
      (request.data as {forceRefresh?: boolean} | undefined)?.forceRefresh === true;

    try {
      if (!hasRedisConfig()) {
        const stats = await getDashboardStatsCached({forceRefresh: true});
        return {ok: true, ...stats, source: "firestore", redis: false};
      }
      const stats = await getDashboardStatsCached({forceRefresh});
      return {ok: true, ...stats, redis: true};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getDashboardStats]", message);
      throw new HttpsError("unavailable", "Failed to load dashboard stats.");
    }
  },
);
