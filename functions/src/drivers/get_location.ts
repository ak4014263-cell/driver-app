import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, hasRedisConfig, REDIS_TTL} from "../config";
import {admin, getUserRole, requireAuth} from "../auth/verify_token";
import {redisService} from "../redis/redis_service";
import {cacheGetJson, cacheSetJson} from "../cache/cache_get_set";
import {trackAuthzKey} from "../cache/cache_keys";

type TrackAuthz = {
  authorID: string;
  driverID: string;
};

/**
 * Read live driver location from Redis.
 *
 * Authorization:
 * - Driver may read their own location
 * - Customer may read location only if they own an active order assigned to that driver
 *   (order authz cached in Redis ~45s to avoid Firestore read every poll)
 *
 * Returns location: null when TTL expired / missing (do not invent coords).
 */
export const getDriverLocation = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: ["REDIS_URL"],
  },
  async (request) => {
    const {uid} = requireAuth(request);

    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    const data = (request.data ?? {}) as {
      driverId?: unknown;
      orderId?: unknown;
    };

    const driverId =
      typeof data.driverId === "string" && data.driverId.trim()
        ? data.driverId.trim()
        : uid;

    if (driverId === uid) {
      const role = await getUserRole(uid);
      if (role !== "driver") {
        throw new HttpsError("permission-denied", "Only drivers can read their own live location key.");
      }
    } else {
      const orderId =
        typeof data.orderId === "string" && data.orderId.trim()
          ? data.orderId.trim()
          : null;
      if (!orderId) {
        throw new HttpsError(
          "permission-denied",
          "orderId is required to read another driver's location.",
        );
      }

      let authz = await cacheGetJson<TrackAuthz>(trackAuthzKey(orderId));
      if (!authz) {
        const orderSnap = await admin.firestore().collection("restaurant_orders").doc(orderId).get();
        if (!orderSnap.exists) {
          throw new HttpsError("not-found", "Order not found.");
        }
        const order = orderSnap.data() ?? {};
        const authorId = String(order.authorID ?? order.author?.id ?? "");
        const orderDriverId = String(order.driverID ?? order.driver?.id ?? "");
        authz = {authorID: authorId, driverID: orderDriverId};
        if (authz.authorID && authz.driverID) {
          await cacheSetJson(
            trackAuthzKey(orderId),
            authz,
            REDIS_TTL.trackAuthzSeconds,
          );
        }
      }

      if (authz.authorID !== uid) {
        throw new HttpsError("permission-denied", "Not allowed to track this order.");
      }
      if (!authz.driverID || authz.driverID !== driverId) {
        throw new HttpsError("permission-denied", "Driver is not assigned to this order.");
      }
    }

    try {
      const location = await redisService.getDriverLocation(driverId);
      return {ok: true, location};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getDriverLocation] Redis error:", message);
      throw new HttpsError("unavailable", "Failed to read driver location.");
    }
  },
);
