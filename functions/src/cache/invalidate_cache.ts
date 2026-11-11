import {onCall, HttpsError} from "firebase-functions/v2/https";
import {
  CACHE_FUNCTION_SECRETS,
  FUNCTIONS_REGION,
  getHealthAdminUids,
  hasRedisConfig,
} from "../config";
import {requireAuth} from "../auth/verify_token";
import {invalidateCacheKeys} from "./invalidate";

/**
 * Emergency / Blade / Laravel invalidation hook.
 * Auth + same admin allow-list as redisHealth.
 */
export const invalidateCache = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...CACHE_FUNCTION_SECRETS],
  },
  async (request) => {
    const {uid} = requireAuth(request);
    const adminUids = getHealthAdminUids();
    if (adminUids.size > 0 && !adminUids.has(uid)) {
      throw new HttpsError("permission-denied", "Not allowed to call invalidateCache.");
    }

    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    const data = (request.data ?? {}) as {
      keys?: unknown;
      families?: unknown;
      vendorId?: unknown;
      settingsDocIds?: unknown;
    };

    const keys = Array.isArray(data.keys)
      ? data.keys.filter((k): k is string => typeof k === "string" && k.length > 0)
      : [];
    const families = Array.isArray(data.families)
      ? data.families.filter((k): k is string => typeof k === "string" && k.length > 0)
      : [];
    const vendorId =
      typeof data.vendorId === "string" && data.vendorId.trim()
        ? data.vendorId.trim()
        : undefined;
    const settingsDocIds = Array.isArray(data.settingsDocIds)
      ? data.settingsDocIds.filter(
        (k): k is string => typeof k === "string" && k.length > 0,
      )
      : [];

    if (
      keys.length === 0 &&
      families.length === 0 &&
      settingsDocIds.length === 0 &&
      !vendorId
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide keys, families, settingsDocIds, and/or vendorId.",
      );
    }

    // Refuse dangerous legacy key patterns that would wipe live GPS/OTP.
    for (const key of keys) {
      if (
        key === "drivers:geo" ||
        key.startsWith("otp:") ||
        key.startsWith("rl:otp:") ||
        (key.startsWith("driver:") && !vendorId)
      ) {
        throw new HttpsError(
          "invalid-argument",
          `Refusing to delete protected key pattern: ${key.split(":")[0]}`,
        );
      }
    }

    const result = await invalidateCacheKeys({
      keys,
      families,
      vendorId,
      settingsDocIds,
    });

    return {ok: true, ...result};
  },
);
