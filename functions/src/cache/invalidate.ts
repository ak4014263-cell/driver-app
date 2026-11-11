import {CACHE_SCHEMA_VERSION} from "../config";
import {ensureRedisConnected} from "../redis/redis_client";
import {cacheDel} from "./cache_get_set";
import {cacheLog} from "./cache_log";
import {
  catalogKey,
  dashboardStatsKey,
  dashboardStatsLockKey,
  keysForFamily,
  menuKey,
  menuLockKey,
  ownerMenuKey,
  ownerMenuLockKey,
  settingsBundleKey,
  settingsDocKey,
} from "./cache_keys";

/**
 * Delete explicit keys and/or known families.
 * For prefix families (settings docs), scans `v1:settings:*` carefully.
 */
export async function invalidateCacheKeys(options: {
  keys?: string[];
  families?: string[];
  vendorId?: string;
  settingsDocIds?: string[];
}): Promise<{deleted: number; families: string[]}> {
  const toDelete: string[] = [...(options.keys ?? [])];
  const families = options.families ?? [];

  for (const family of families) {
    toDelete.push(...keysForFamily(family));
    if (family === "settings") {
      toDelete.push(
        settingsBundleKey("customer"),
        settingsBundleKey("driver"),
        settingsBundleKey("restaurant"),
      );
      toDelete.push(...(await scanKeys(`${CACHE_SCHEMA_VERSION}:settings:*`)));
    }
    if (family === "menu" && options.vendorId) {
      toDelete.push(
        menuKey(options.vendorId),
        menuLockKey(options.vendorId),
        ownerMenuKey(options.vendorId),
        ownerMenuLockKey(options.vendorId),
      );
    }
    if (family === "dashboard") {
      toDelete.push(dashboardStatsKey(), dashboardStatsLockKey());
    }
    if (family === "catalog") {
      toDelete.push(
        catalogKey("categories"),
        catalogKey("categories_home"),
        catalogKey("attributes"),
        catalogKey("zones"),
        catalogKey("tax"),
        catalogKey("banners_top"),
        catalogKey("banners_middle"),
        catalogKey("currencies"),
      );
    }
  }

  for (const docId of options.settingsDocIds ?? []) {
    toDelete.push(settingsDocKey(docId));
  }

  const deleted = await cacheDel(...toDelete);
  return {deleted, families};
}

async function scanKeys(match: string, limit = 200): Promise<string[]> {
  try {
    const redis = await ensureRedisConnected();
    const found: string[] = [];
    let cursor = "0";
    do {
      const [next, keys] = await redis.scan(cursor, "MATCH", match, "COUNT", 50);
      cursor = next;
      for (const k of keys) {
        found.push(k);
        if (found.length >= limit) {
          return found;
        }
      }
    } while (cursor !== "0");
    return found;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("[scanKeys]", message);
    return [];
  }
}

export async function invalidateSettings(docId?: string): Promise<void> {
  const keys = [
    settingsBundleKey("customer"),
    settingsBundleKey("driver"),
    settingsBundleKey("restaurant"),
  ];
  if (docId) {
    keys.push(settingsDocKey(docId));
  } else {
    keys.push(...(await scanKeys(`${CACHE_SCHEMA_VERSION}:settings:*`)));
  }
  await cacheDel(...keys);
  cacheLog("cache_invalidate", "settings", {docId: docId ?? "all"});
}

export async function invalidateCatalogFamily(
  ...families: Array<
    | "categories"
    | "categories_home"
    | "attributes"
    | "zones"
    | "tax"
    | "banners_top"
    | "banners_middle"
    | "currencies"
  >
): Promise<void> {
  await cacheDel(...families.map((f) => catalogKey(f)));
}

export async function invalidateDashboardStats(): Promise<void> {
  await cacheDel(dashboardStatsKey(), dashboardStatsLockKey());
}
