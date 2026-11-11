import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, hasRedisConfig} from "../config";
import {requireAuth, requireDriver} from "../auth/verify_token";
import {redisService} from "../redis/redis_service";

function requireFiniteNumber(value: unknown, field: string): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(n)) {
    throw new HttpsError("invalid-argument", `${field} must be a finite number.`);
  }
  return n;
}

/**
 * Driver publishes live GPS to Redis (not Firestore).
 * Auth: Firebase ID token. AuthZ: caller must be role=driver; can only update own location.
 */
export const updateDriverLocation = onCall(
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

    const data = (request.data ?? {}) as {
      latitude?: unknown;
      longitude?: unknown;
      heading?: unknown;
    };

    const latitude = requireFiniteNumber(data.latitude, "latitude");
    const longitude = requireFiniteNumber(data.longitude, "longitude");
    const heading =
      data.heading === undefined || data.heading === null
        ? 0
        : requireFiniteNumber(data.heading, "heading");

    if (latitude < -90 || latitude > 90) {
      throw new HttpsError("invalid-argument", "latitude out of range.");
    }
    if (longitude < -180 || longitude > 180) {
      throw new HttpsError("invalid-argument", "longitude out of range.");
    }

    try {
      // Phase 3: location publish also refreshes presence TTL (~90s).
      const location = await redisService.heartbeatLocationAndPresence(uid, {
        latitude,
        longitude,
        heading,
      });
      return {ok: true, location, presenceRefreshed: true};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[updateDriverLocation] Redis error:", message);
      throw new HttpsError("unavailable", "Failed to store driver location.");
    }
  },
);
