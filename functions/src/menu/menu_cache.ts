import {FieldValue, Timestamp} from "firebase-admin/firestore";
import {admin} from "../auth/verify_token";
import {REDIS_TTL} from "../config";
import {ensureRedisConnected} from "../redis/redis_client";
import {cacheGetJson, cacheSetJson} from "../cache/cache_get_set";
import {cacheLog} from "../cache/cache_log";
import {
  menuKey,
  menuLockKey,
  menuNegativeKey,
  ownerMenuKey,
  ownerMenuLockKey,
} from "../cache/cache_keys";

export type CachedMenuPayload = {
  vendorId: string;
  menuVersion: number | null;
  cachedAt: number;
  products: Record<string, unknown>[];
};

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Convert Firestore values into JSON-safe shapes the Flutter client already understands
 * (`__type: timestamp` matching MenuCacheRepository disk serialization).
 */
function serializeValue(value: unknown): unknown {
  if (value === null || value === undefined) {
    return value;
  }
  if (value instanceof Timestamp) {
    return {
      __type: "timestamp",
      seconds: value.seconds,
      nanoseconds: value.nanoseconds,
    };
  }
  if (value instanceof Date) {
    return {
      __type: "datetime",
      iso: value.toISOString(),
    };
  }
  if (Array.isArray(value)) {
    return value.map(serializeValue);
  }
  if (typeof value === "object") {
    // Admin SDK GeoPoint / DocumentReference — stringify safely.
    const proto = Object.prototype.toString.call(value);
    if (proto === "[object Object]") {
      const out: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
        out[k] = serializeValue(v);
      }
      return out;
    }
    return String(value);
  }
  return value;
}

async function readMenuVersion(
  vendorId: string,
): Promise<number | null> {
  const vendorSnap = await admin.firestore().collection("vendors").doc(vendorId).get();
  const rawVersion = vendorSnap.exists ? vendorSnap.data()?.menuVersion : null;
  if (typeof rawVersion === "number") {
    return rawVersion;
  }
  if (typeof rawVersion === "string") {
    return Number.parseInt(rawVersion, 10) || null;
  }
  return null;
}

function mapProductDocs(
  docs: Array<{id: string; data: () => Record<string, unknown>}>,
): Record<string, unknown>[] {
  return docs.map((doc) => {
    const data = doc.data() ?? {};
    return serializeValue({...data, id: data.id ?? doc.id}) as Record<
      string,
      unknown
    >;
  });
}

async function fetchPublishedMenuFromFirestore(
  vendorId: string,
): Promise<{products: Record<string, unknown>[]; menuVersion: number | null}> {
  const db = admin.firestore();
  const [productsSnap, menuVersion] = await Promise.all([
    db
      .collection("vendor_products")
      .where("vendorID", "==", vendorId)
      .where("publish", "==", true)
      .orderBy("createdAt", "asc")
      .get(),
    readMenuVersion(vendorId),
  ]);

  return {
    products: mapProductDocs(
      productsSnap.docs as Array<{id: string; data: () => Record<string, unknown>}>,
    ),
    menuVersion,
  };
}

/** All products for a vendor (published + drafts) — restaurant app. */
async function fetchOwnerMenuFromFirestore(
  vendorId: string,
): Promise<{products: Record<string, unknown>[]; menuVersion: number | null}> {
  const db = admin.firestore();
  const [productsSnap, menuVersion] = await Promise.all([
    db
      .collection("vendor_products")
      .where("vendorID", "==", vendorId)
      .orderBy("createdAt", "asc")
      .get(),
    readMenuVersion(vendorId),
  ]);

  return {
    products: mapProductDocs(
      productsSnap.docs as Array<{id: string; data: () => Record<string, unknown>}>,
    ),
    menuVersion,
  };
}

async function readCachedPayload(key: string): Promise<CachedMenuPayload | null> {
  const redis = await ensureRedisConnected();
  const raw = await redis.get(key);
  if (!raw) {
    return null;
  }
  try {
    const parsed = JSON.parse(raw) as CachedMenuPayload;
    if (!parsed || !Array.isArray(parsed.products)) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

async function writeCachedPayload(
  key: string,
  payload: CachedMenuPayload,
  ttlSeconds: number = REDIS_TTL.menuSeconds,
): Promise<void> {
  const redis = await ensureRedisConnected();
  await redis.set(key, JSON.stringify(payload), "EX", ttlSeconds);
}

async function getMenuWithCache(options: {
  vendorId: string;
  cacheKey: string;
  lockKey: string;
  forceRefresh: boolean;
  /** Negative cache only for public published menu (never owner drafts). */
  useNegativeCache?: boolean;
  loader: () => Promise<{products: Record<string, unknown>[]; menuVersion: number | null}>;
}): Promise<CachedMenuPayload & {source: "redis" | "firestore"}> {
  const {
    vendorId,
    cacheKey,
    lockKey,
    forceRefresh,
    useNegativeCache = false,
    loader,
  } = options;

  if (!forceRefresh) {
    if (useNegativeCache) {
      const negative = await cacheGetJson<{empty: true}>(menuNegativeKey(vendorId));
      if (negative?.empty) {
        cacheLog("cache_negative", "menu");
        return {
          vendorId,
          menuVersion: null,
          cachedAt: Date.now(),
          products: [],
          source: "redis",
        };
      }
    }
    const hit = await readCachedPayload(cacheKey);
    if (hit) {
      return {...hit, source: "redis"};
    }
  }

  const redis = await ensureRedisConnected();
  const acquired = await redis.set(
    lockKey,
    "1",
    "EX",
    REDIS_TTL.menuLockSeconds,
    "NX",
  );

  if (!acquired && !forceRefresh) {
    for (let i = 0; i < 8; i++) {
      await sleep(75);
      const waited = await readCachedPayload(cacheKey);
      if (waited) {
        return {...waited, source: "redis"};
      }
    }
  }

  try {
    if (!forceRefresh) {
      const again = await readCachedPayload(cacheKey);
      if (again) {
        return {...again, source: "redis"};
      }
    }

    const {products, menuVersion} = await loader();
    const payload: CachedMenuPayload = {
      vendorId,
      menuVersion,
      cachedAt: Date.now(),
      products,
    };
    if (useNegativeCache && products.length === 0) {
      // Short negative cache to reduce miss storms for unknown/empty vendors.
      await cacheSetJson(
        menuNegativeKey(vendorId),
        {empty: true},
        REDIS_TTL.negativeCacheSeconds,
      );
    }
    await writeCachedPayload(cacheKey, payload);
    return {...payload, source: "firestore"};
  } finally {
    if (acquired) {
      await redis.del(lockKey).catch(() => undefined);
    }
  }
}

/**
 * Customer-facing published menu (shared across all customers).
 */
export async function getVendorMenuCached(
  vendorId: string,
  options?: {forceRefresh?: boolean},
): Promise<CachedMenuPayload & {source: "redis" | "firestore"}> {
  return getMenuWithCache({
    vendorId,
    cacheKey: menuKey(vendorId),
    lockKey: menuLockKey(vendorId),
    forceRefresh: options?.forceRefresh === true,
    useNegativeCache: true,
    loader: () => fetchPublishedMenuFromFirestore(vendorId),
  });
}

/**
 * Restaurant owner/employee catalog — includes unpublished drafts.
 * Cached separately from the public menu key.
 */
export async function getVendorOwnerMenuCached(
  vendorId: string,
  options?: {forceRefresh?: boolean},
): Promise<CachedMenuPayload & {source: "redis" | "firestore"}> {
  return getMenuWithCache({
    vendorId,
    cacheKey: ownerMenuKey(vendorId),
    lockKey: ownerMenuLockKey(vendorId),
    forceRefresh: options?.forceRefresh === true,
    loader: () => fetchOwnerMenuFromFirestore(vendorId),
  });
}

/** Drop public + owner menu caches so the next request refills from Firestore. */
export async function invalidateVendorMenuCache(vendorId: string): Promise<void> {
  if (!vendorId) {
    return;
  }
  const redis = await ensureRedisConnected();
  await redis.del(
    menuKey(vendorId),
    menuLockKey(vendorId),
    ownerMenuKey(vendorId),
    ownerMenuLockKey(vendorId),
    menuNegativeKey(vendorId),
  );
}

/**
 * Bump vendors.menuVersion so Flutter local disk/memory caches also go stale.
 * Safe no-op if the vendor doc is missing.
 */
export async function bumpVendorMenuVersion(vendorId: string): Promise<void> {
  if (!vendorId) {
    return;
  }
  const ref = admin.firestore().collection("vendors").doc(vendorId);
  await ref.set(
    {
      menuVersion: FieldValue.increment(1),
      menuUpdatedAt: FieldValue.serverTimestamp(),
    },
    {merge: true},
  );
}
