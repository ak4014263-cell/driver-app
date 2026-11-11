/**
 * Runtime configuration for Cloud Functions.
 * Secrets must come from environment / Firebase secrets — never hardcode.
 */

export type RedisConfig = {
  url?: string;
  host?: string;
  port?: number;
  password?: string;
};

function trimOrUndefined(value: string | undefined): string | undefined {
  // Strip optional surrounding quotes from .env values like REDIS_URL="rediss://..."
  const v = value?.trim().replace(/^['"]|['"]$/g, "");
  return v ? v : undefined;
}

/**
 * True when REDIS_URL looks parseable by Node/ioredis.
 * Passwords containing raw `@`, `#`, `/` without percent-encoding break URL parsing
 * ("Invalid URL") — prefer REDIS_HOST/PORT/PASSWORD or encode the password.
 */
export function isValidRedisUrl(url: string): boolean {
  try {
    const parsed = new URL(url);
    return parsed.protocol === "redis:" || parsed.protocol === "rediss:";
  } catch {
    return false;
  }
}

/**
 * Resolve Redis connection settings.
 * Prefer REDIS_URL when valid; otherwise REDIS_HOST/PORT/PASSWORD
 * (avoids "Invalid URL" when password contains @ etc.).
 */
export function getRedisConfig(): RedisConfig {
  const url = trimOrUndefined(process.env.REDIS_URL);
  if (url && isValidRedisUrl(url)) {
    return {url};
  }
  if (url && !isValidRedisUrl(url)) {
    console.error(
      "[redis] REDIS_URL is invalid (often an unencoded @ in the password). " +
        "Falling back to REDIS_HOST/REDIS_PORT/REDIS_PASSWORD if set.",
    );
  }

  const host = trimOrUndefined(process.env.REDIS_HOST);
  const password = trimOrUndefined(process.env.REDIS_PASSWORD);
  const portRaw = trimOrUndefined(process.env.REDIS_PORT);
  const port = portRaw ? Number(portRaw) : undefined;

  return {
    host,
    port: Number.isFinite(port) ? port : undefined,
    password,
  };
}

export function hasRedisConfig(config: RedisConfig = getRedisConfig()): boolean {
  if (config.url) {
    return true;
  }
  return Boolean(config.host && config.port && config.password);
}

/** Optional allow-list for redisHealth (comma-separated UIDs). */
export function getHealthAdminUids(): Set<string> {
  const raw = trimOrUndefined(process.env.REDIS_HEALTH_ADMIN_UIDS) ?? "";
  return new Set(
    raw
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean),
  );
}

/**
 * Schema prefix for NEW Redis key families only.
 * Never rewrite legacy production keys (driver:*, otp:*, rl:otp:*, menu:*).
 */
export const CACHE_SCHEMA_VERSION = "v1";

/** Default TTLs used by redis_service and cache modules (seconds). */
export const REDIS_TTL = {
  driverLocationSeconds: 90,
  driverPresenceSeconds: 90,
  otpSeconds: 300,
  otpRateLimitSeconds: 900,
  /** Shared restaurant menu cache (15–30 min window). */
  menuSeconds: 20 * 60,
  /** Stampede lock while one request fills Firestore → Redis. */
  menuLockSeconds: 10,
  /** Settings docs / app boot bundles. */
  settingsSeconds: 10 * 60,
  /** Categories, zones, banners, attributes, tax. */
  catalogSeconds: 15 * 60,
  /** Order track authz {authorID, driverID} for getDriverLocation. */
  trackAuthzSeconds: 45,
  /** Admin dashboard aggregation counts. */
  dashboardStatsSeconds: 60,
  /** Unknown / empty vendor menu miss (anti-stampede). */
  negativeCacheSeconds: 30,
  /** Generic stampede lock for v1 cache fills. */
  cacheLockSeconds: 10,
} as const;

/** Secrets bound to menu / cache callables / triggers. */
export const MENU_FUNCTION_SECRETS = ["REDIS_URL"] as const;
export const CACHE_FUNCTION_SECRETS = ["REDIS_URL"] as const;

export const OTP_RATE_LIMIT = {
  maxSendPerWindow: 5,
  maxVerifyPerWindow: 10,
} as const;

export const FUNCTIONS_REGION = "us-central1";

/** Secrets bound to OTP callables (must exist in Secret Manager). */
export const OTP_FUNCTION_SECRETS = [
  "REDIS_URL",
  "MSG91_AUTH_KEY",
  "MSG91_INTEGRATED_NUMBER",
  "MSG91_TEMPLATE_NAME",
  "OTP_PEPPER",
] as const;

export function getMsg91Config(): {
  authKey: string;
  integratedNumber: string;
  templateName: string;
} {
  const authKey = trimOrUndefined(process.env.MSG91_AUTH_KEY);
  const integratedNumber = trimOrUndefined(process.env.MSG91_INTEGRATED_NUMBER);
  const templateName = trimOrUndefined(process.env.MSG91_TEMPLATE_NAME) ?? "authentication";
  if (!authKey || !integratedNumber) {
    throw new Error("MSG91_AUTH_KEY and MSG91_INTEGRATED_NUMBER must be configured.");
  }
  return {authKey, integratedNumber, templateName};
}

export function getOtpPepper(): string {
  const pepper = trimOrUndefined(process.env.OTP_PEPPER);
  if (!pepper) {
    throw new Error("OTP_PEPPER must be configured.");
  }
  return pepper;
}
