import {onCall, HttpsError} from "firebase-functions/v2/https";
import {
  CACHE_SCHEMA_VERSION,
  FUNCTIONS_REGION,
  getHealthAdminUids,
  hasRedisConfig,
  REDIS_TTL,
} from "../config";
import {requireAuth} from "../auth/verify_token";
import {ensureRedisConnected, pingRedis} from "../redis/redis_client";
import {redisService} from "../redis/redis_service";

/**
 * Authenticated Redis health check.
 *
 * - Verifies Firebase Auth
 * - Optionally restricts to REDIS_HEALTH_ADMIN_UIDS
 * - PINGs Upstash Redis
 * - Reports schema version + sample key-family latency (no secrets / payloads)
 * - Optionally runs a short write/read/delete smoke test when {smoke: true}
 */
export const redisHealth = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: ["REDIS_URL"],
  },
  async (request) => {
    const {uid} = requireAuth(request);

    const adminUids = getHealthAdminUids();
    if (adminUids.size > 0 && !adminUids.has(uid)) {
      throw new HttpsError("permission-denied", "Not allowed to call redisHealth.");
    }

    if (!hasRedisConfig()) {
      throw new HttpsError(
        "failed-precondition",
        "REDIS_URL is not configured on this Functions environment.",
      );
    }

    const ping = await pingRedis();
    if (!ping.ok) {
      throw new HttpsError("unavailable", `Redis PING failed: ${ping.error}`);
    }

    const smoke = Boolean((request.data as {smoke?: boolean} | undefined)?.smoke);
    let smokeResult: {ok: true} | {ok: false; error: string} | undefined;

    if (smoke) {
      const testDriverId = `__health_${uid}`;
      try {
        await redisService.setDriverLocation(testDriverId, {
          latitude: 0,
          longitude: 0,
          heading: 0,
        });
        await redisService.setDriverPresence(testDriverId);
        const loc = await redisService.getDriverLocation(testDriverId);
        const online = await redisService.getDriverPresence(testDriverId);
        await redisService.removeDriverLocation(testDriverId);
        await redisService.removeDriverPresence(testDriverId);

        if (!loc || !online) {
          smokeResult = {ok: false, error: "Smoke read returned empty after write"};
        } else {
          smokeResult = {ok: true};
        }
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        smokeResult = {ok: false, error: message};
      }
    }

    const families: Record<string, {sampleExists: boolean; latencyMs: number}> = {};
    try {
      const redis = await ensureRedisConnected();
      const samples: Array<{family: string; key: string}> = [
        {family: "drivers_geo", key: "drivers:geo"},
        {family: "settings_bundle", key: `${CACHE_SCHEMA_VERSION}:settings:bundle:customer`},
        {family: "catalog_categories", key: `${CACHE_SCHEMA_VERSION}:catalog:categories`},
        {family: "dashboard_stats", key: `${CACHE_SCHEMA_VERSION}:stats:dashboard`},
      ];
      for (const sample of samples) {
        const started = Date.now();
        const n = await redis.exists(sample.key);
        families[sample.family] = {
          sampleExists: n > 0,
          latencyMs: Date.now() - started,
        };
      }
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[redisHealth] family sample failed:", message);
    }

    return {
      ok: true,
      redis: {
        ping: "PONG",
        latencyMs: ping.latencyMs,
        provider: "upstash",
        cacheSchemaVersion: CACHE_SCHEMA_VERSION,
        ttlSeconds: {
          location: REDIS_TTL.driverLocationSeconds,
          presence: REDIS_TTL.driverPresenceSeconds,
          otp: REDIS_TTL.otpSeconds,
          menu: REDIS_TTL.menuSeconds,
          settings: REDIS_TTL.settingsSeconds,
          catalog: REDIS_TTL.catalogSeconds,
          trackAuthz: REDIS_TTL.trackAuthzSeconds,
          dashboardStats: REDIS_TTL.dashboardStatsSeconds,
        },
        families,
      },
      smoke: smokeResult,
      // Never return credentials / URL
    };
  },
);
