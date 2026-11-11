import {CACHE_SCHEMA_VERSION} from "../config";

const V = CACHE_SCHEMA_VERSION;

/** Prefix helper for new key families only. */
export function vKey(...parts: string[]): string {
  return [V, ...parts].join(":");
}

// --- Legacy production keys (DO NOT rename) ---

export function menuKey(vendorId: string): string {
  return `menu:${vendorId}`;
}

export function menuLockKey(vendorId: string): string {
  return `menu:${vendorId}:lock`;
}

export function ownerMenuKey(vendorId: string): string {
  return `menu:${vendorId}:owner`;
}

export function ownerMenuLockKey(vendorId: string): string {
  return `menu:${vendorId}:owner:lock`;
}

export function menuNegativeKey(vendorId: string): string {
  return vKey("menu", "negative", vendorId);
}

export function driverLocationKey(driverId: string): string {
  return `driver:${driverId}:location`;
}

export function driverOnlineKey(driverId: string): string {
  return `driver:${driverId}:online`;
}

export const DRIVERS_GEO_KEY = "drivers:geo";

export function otpKey(phone: string): string {
  return `otp:${phone}`;
}

export function otpSendRlKey(phone: string): string {
  return `rl:otp:send:${phone}`;
}

export function otpVerifyRlKey(phone: string): string {
  return `rl:otp:verify:${phone}`;
}

// --- New v1 key families ---

export function settingsDocKey(docId: string): string {
  return vKey("settings", docId);
}

export function settingsBundleKey(app: string): string {
  return vKey("settings", "bundle", app);
}

export function settingsLockKey(id: string): string {
  return vKey("settings", id, "lock");
}

export type CatalogFamily =
  | "categories"
  | "categories_home"
  | "attributes"
  | "zones"
  | "tax"
  | "banners_top"
  | "banners_middle"
  | "currencies";

export function catalogKey(family: CatalogFamily): string {
  return vKey("catalog", family);
}

export function catalogLockKey(family: CatalogFamily): string {
  return vKey("catalog", family, "lock");
}

export function trackAuthzKey(orderId: string): string {
  return vKey("order", orderId, "track");
}

export function dashboardStatsKey(): string {
  return vKey("stats", "dashboard");
}

export function dashboardStatsLockKey(): string {
  return vKey("stats", "dashboard", "lock");
}

/** Map family name → concrete key(s) for invalidateCache. */
export function keysForFamily(family: string): string[] {
  switch (family) {
  case "settings":
    return []; // use scan/delete by prefix in invalidate
  case "settings_bundles":
    return [
      settingsBundleKey("customer"),
      settingsBundleKey("driver"),
      settingsBundleKey("restaurant"),
    ];
  case "catalog":
    return [
      catalogKey("categories"),
      catalogKey("categories_home"),
      catalogKey("attributes"),
      catalogKey("zones"),
      catalogKey("tax"),
      catalogKey("banners_top"),
      catalogKey("banners_middle"),
      catalogKey("currencies"),
    ];
  case "dashboard":
    return [dashboardStatsKey(), dashboardStatsLockKey()];
  case "menu":
    return []; // per-vendor; pass explicit keys
  default:
    return [];
  }
}

export function familyFromKey(key: string): string {
  if (key.startsWith("menu:") || key.startsWith(`${V}:menu`)) return "menu";
  if (key.startsWith("driver:")) return "driver";
  if (key.startsWith("otp:") || key.startsWith("rl:otp:")) return "otp";
  if (key.startsWith(`${V}:settings`)) return "settings";
  if (key.startsWith(`${V}:catalog`)) return "catalog";
  if (key.startsWith(`${V}:order`) && key.endsWith(":track")) return "track_authz";
  if (key.startsWith(`${V}:stats`)) return "dashboard";
  return "other";
}
