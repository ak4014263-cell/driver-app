import {ensureRedisConnected} from "./redis_client";
import {REDIS_TTL} from "../config";

export type DriverLocation = {
  latitude: number;
  longitude: number;
  heading: number;
  timestamp: number;
};

function locationKey(driverId: string): string {
  return `driver:${driverId}:location`;
}

function presenceKey(driverId: string): string {
  return `driver:${driverId}:online`;
}

const GEO_KEY = "drivers:geo";

/**
 * Server-side Redis abstraction.
 * Flutter clients must never call Redis directly — only via Cloud Functions.
 */
export const redisService = {
  async setDriverLocation(
    driverId: string,
    location: Omit<DriverLocation, "timestamp"> & {timestamp?: number},
    ttlSeconds: number = REDIS_TTL.driverLocationSeconds,
  ): Promise<DriverLocation> {
    const redis = await ensureRedisConnected();
    const payload: DriverLocation = {
      latitude: location.latitude,
      longitude: location.longitude,
      heading: location.heading ?? 0,
      timestamp: location.timestamp ?? Date.now(),
    };

    const key = locationKey(driverId);
    const multi = redis.multi();
    multi.hset(key, {
      latitude: String(payload.latitude),
      longitude: String(payload.longitude),
      heading: String(payload.heading),
      timestamp: String(payload.timestamp),
    });
    multi.expire(key, ttlSeconds);
    // GEO index for future nearby-driver lookup (Phase 6+). Member = driverId.
    multi.geoadd(GEO_KEY, payload.longitude, payload.latitude, driverId);
    await multi.exec();

    return payload;
  },

  async getDriverLocation(driverId: string): Promise<DriverLocation | null> {
    const redis = await ensureRedisConnected();
    const data = await redis.hgetall(locationKey(driverId));
    if (!data || Object.keys(data).length === 0) {
      return null;
    }

    const latitude = Number(data.latitude);
    const longitude = Number(data.longitude);
    const heading = Number(data.heading ?? 0);
    const timestamp = Number(data.timestamp ?? 0);

    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
      return null;
    }

    return {latitude, longitude, heading, timestamp};
  },

  async removeDriverLocation(driverId: string): Promise<void> {
    const redis = await ensureRedisConnected();
    const multi = redis.multi();
    multi.del(locationKey(driverId));
    multi.zrem(GEO_KEY, driverId);
    await multi.exec();
  },

  async setDriverPresence(
    driverId: string,
    ttlSeconds: number = REDIS_TTL.driverPresenceSeconds,
  ): Promise<void> {
    const redis = await ensureRedisConnected();
    await redis.set(presenceKey(driverId), "1", "EX", ttlSeconds);
  },

  async getDriverPresence(driverId: string): Promise<boolean> {
    const redis = await ensureRedisConnected();
    const value = await redis.get(presenceKey(driverId));
    return value === "1";
  },

  async removeDriverPresence(driverId: string): Promise<void> {
    const redis = await ensureRedisConnected();
    await redis.del(presenceKey(driverId));
  },

  /**
   * Refresh presence + location TTL together (used by location heartbeat).
   * Available now for Phase 2/3; not exposed as a public HTTP API in Phase 1.
   */
  async heartbeatLocationAndPresence(
    driverId: string,
    location: Omit<DriverLocation, "timestamp"> & {timestamp?: number},
  ): Promise<DriverLocation> {
    const stored = await this.setDriverLocation(driverId, location);
    await this.setDriverPresence(driverId);
    return stored;
  },
};
