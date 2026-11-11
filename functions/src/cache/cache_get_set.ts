import {REDIS_TTL} from "../config";
import {ensureRedisConnected} from "../redis/redis_client";
import {cacheLog} from "./cache_log";
import {familyFromKey} from "./cache_keys";

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export async function cacheGetJson<T>(key: string): Promise<T | null> {
  try {
    const redis = await ensureRedisConnected();
    const raw = await redis.get(key);
    if (!raw) {
      cacheLog("cache_miss", familyFromKey(key));
      return null;
    }
    cacheLog("cache_hit", familyFromKey(key));
    return JSON.parse(raw) as T;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("[cacheGetJson]", familyFromKey(key), message);
    return null;
  }
}

export async function cacheSetJson(
  key: string,
  value: unknown,
  ttlSeconds: number,
): Promise<boolean> {
  try {
    const redis = await ensureRedisConnected();
    await redis.set(key, JSON.stringify(value), "EX", ttlSeconds);
    cacheLog("cache_fill", familyFromKey(key), {ttlSeconds});
    return true;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("[cacheSetJson]", familyFromKey(key), message);
    return false;
  }
}

export async function cacheDel(...keys: string[]): Promise<number> {
  const unique = [...new Set(keys.filter(Boolean))];
  if (unique.length === 0) {
    return 0;
  }
  try {
    const redis = await ensureRedisConnected();
    const n = await redis.del(...unique);
    for (const key of unique) {
      cacheLog("cache_invalidate", familyFromKey(key));
    }
    return n;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("[cacheDel]", message);
    return 0;
  }
}

/**
 * Stampede-safe get-or-fill using NX lock (same pattern as menu_cache).
 * On Redis failure, loader still runs (Firestore fallback).
 */
export async function getOrFillJson<T>(options: {
  key: string;
  lockKey: string;
  ttlSeconds: number;
  forceRefresh?: boolean;
  loader: () => Promise<T>;
  lockTtlSeconds?: number;
  waitAttempts?: number;
  waitMs?: number;
}): Promise<{value: T; source: "redis" | "firestore"}> {
  const {
    key,
    lockKey,
    ttlSeconds,
    forceRefresh = false,
    loader,
    lockTtlSeconds = REDIS_TTL.cacheLockSeconds,
    waitAttempts = 8,
    waitMs = 75,
  } = options;

  if (!forceRefresh) {
    const hit = await cacheGetJson<T>(key);
    if (hit !== null) {
      return {value: hit, source: "redis"};
    }
  }

  let acquired: string | null = null;
  try {
    const redis = await ensureRedisConnected();
    acquired = await redis.set(lockKey, "1", "EX", lockTtlSeconds, "NX");
  } catch {
    // Redis down — fall through to Firestore fill without lock.
  }

  if (!acquired && !forceRefresh) {
    cacheLog("cache_lock_wait", familyFromKey(key));
    for (let i = 0; i < waitAttempts; i++) {
      await sleep(waitMs);
      const waited = await cacheGetJson<T>(key);
      if (waited !== null) {
        return {value: waited, source: "redis"};
      }
    }
  }

  try {
    if (!forceRefresh) {
      const again = await cacheGetJson<T>(key);
      if (again !== null) {
        return {value: again, source: "redis"};
      }
    }

    const value = await loader();
    await cacheSetJson(key, value, ttlSeconds);
    return {value, source: "firestore"};
  } finally {
    if (acquired) {
      try {
        const redis = await ensureRedisConnected();
        await redis.del(lockKey);
      } catch {
        // ignore
      }
    }
  }
}
