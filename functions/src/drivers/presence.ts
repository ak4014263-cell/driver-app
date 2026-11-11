import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, hasRedisConfig, REDIS_TTL} from "../config";
import {requireAuth, requireDriver} from "../auth/verify_token";
import {redisService} from "../redis/redis_service";

/**
 * Explicit online presence (TTL ~90s).
 * Refreshed by location publishes; expires if the driver app stops heartbeating.
 */
export const setDriverPresence = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: ["REDIS_URL"],
  },
  async (request) => {
    const {uid} = requireAuth(request);
    await requireDriver(uid);

    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    try {
      await redisService.setDriverPresence(uid, REDIS_TTL.driverPresenceSeconds);
      return {
        ok: true,
        online: true,
        ttlSeconds: REDIS_TTL.driverPresenceSeconds,
      };
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[setDriverPresence] Redis error:", message);
      throw new HttpsError("unavailable", "Failed to set driver presence.");
    }
  },
);

/**
 * Go offline in Redis immediately (also clears live location + geo member).
 * Firestore users.isActive remains the durable audit flag (written by the app).
 */
export const clearDriverPresence = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: ["REDIS_URL"],
  },
  async (request) => {
    const {uid} = requireAuth(request);
    await requireDriver(uid);

    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    try {
      await redisService.removeDriverPresence(uid);
      await redisService.removeDriverLocation(uid);
      return {ok: true, online: false};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[clearDriverPresence] Redis error:", message);
      throw new HttpsError("unavailable", "Failed to clear driver presence.");
    }
  },
);

/**
 * Read Redis presence for a driver (self only in Phase 3).
 */
export const getDriverPresence = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: ["REDIS_URL"],
  },
  async (request) => {
    const {uid} = requireAuth(request);
    await requireDriver(uid);

    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    const data = (request.data ?? {}) as {driverId?: unknown};
    const driverId =
      typeof data.driverId === "string" && data.driverId.trim()
        ? data.driverId.trim()
        : uid;

    if (driverId !== uid) {
      throw new HttpsError("permission-denied", "Drivers may only read their own presence.");
    }

    try {
      const online = await redisService.getDriverPresence(driverId);
      return {ok: true, online};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getDriverPresence] Redis error:", message);
      throw new HttpsError("unavailable", "Failed to read driver presence.");
    }
  },
);
