import Redis from "ioredis";
import {getRedisConfig, hasRedisConfig} from "../config";

let client: Redis | null = null;

/**
 * Lazy singleton Redis client using a standard Redis TCP connection.
 * Supports REDIS_URL or REDIS_HOST/REDIS_PORT/REDIS_PASSWORD.
 * Does not depend on Upstash Redis.
 */
export function getRedisClient(): Redis {
  if (client) {
    return client;
  }

  const config = getRedisConfig();
  if (!hasRedisConfig(config)) {
    throw new Error(
      "Redis is not configured. Set REDIS_URL (preferred) or REDIS_HOST/REDIS_PORT/REDIS_PASSWORD.",
    );
  }

  if (config.url) {
    client = new Redis(config.url, {
      maxRetriesPerRequest: 2,
      enableReadyCheck: true,
      lazyConnect: true,
      connectTimeout: 10_000,
    });
  } else {
    // VPS / self-hosted Redis is usually plain TCP.
    // Prefer this path when password has special chars (@, #, /) — no URL encoding needed.
    // Set REDIS_TLS=true only when the server requires TLS.
    const useTls =
      (process.env.REDIS_TLS ?? "").trim().toLowerCase() === "true" ||
      (process.env.REDIS_TLS ?? "").trim() === "1";
    client = new Redis({
      host: config.host,
      port: config.port,
      password: config.password,
      ...(useTls ? {tls: {rejectUnauthorized: true}} : {}),
      maxRetriesPerRequest: 2,
      enableReadyCheck: true,
      lazyConnect: true,
      connectTimeout: 10_000,
    });
  }

  client.on("error", (err) => {
    console.error("[redis] client error:", err.message);
  });

  return client;
}

/** Ensure connected before commands (lazyConnect: true). */
export async function ensureRedisConnected(): Promise<Redis> {
  const redis = getRedisClient();
  if (redis.status === "wait" || redis.status === "end") {
    await redis.connect();
  }
  return redis;
}

/** Used by tests/health — does not throw if misconfigured until connect. */
export async function pingRedis(): Promise<{ok: true; latencyMs: number} | {ok: false; error: string}> {
  const started = Date.now();
  try {
    if (!hasRedisConfig()) {
      return {ok: false, error: "Redis environment variables are not set"};
    }
    const redis = getRedisClient();
    if (redis.status !== "ready" && redis.status !== "connecting") {
      await redis.connect();
    }
    const pong = await redis.ping();
    if (pong !== "PONG") {
      return {ok: false, error: `Unexpected PING response: ${pong}`};
    }
    return {ok: true, latencyMs: Date.now() - started};
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return {ok: false, error: message};
  }
}

/** Reset singleton (emulator / tests). */
export async function closeRedisClient(): Promise<void> {
  if (client) {
    await client.quit().catch(() => undefined);
    client = null;
  }
}
