import {GeoPoint, Timestamp} from "firebase-admin/firestore";
import {admin} from "../auth/verify_token";
import {REDIS_TTL} from "../config";
import {getOrFillJson} from "../cache/cache_get_set";
import {
  CatalogFamily,
  catalogKey,
  catalogLockKey,
} from "../cache/cache_keys";
import {invalidateCatalogFamily} from "../cache/invalidate";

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
  if (value instanceof GeoPoint) {
    return {
      __type: "geopoint",
      latitude: value.latitude,
      longitude: value.longitude,
    };
  }
  if (value instanceof Date) {
    return {__type: "datetime", iso: value.toISOString()};
  }
  if (Array.isArray(value)) {
    return value.map(serializeValue);
  }
  if (typeof value === "object") {
    // Admin GeoPoint sometimes appears as a plain object with lat/lng fields.
    const maybe = value as {latitude?: unknown; longitude?: unknown};
    if (
      typeof maybe.latitude === "number" &&
      typeof maybe.longitude === "number" &&
      Object.keys(value as object).every((k) =>
        ["latitude", "longitude"].includes(k)
      )
    ) {
      return {
        __type: "geopoint",
        latitude: maybe.latitude,
        longitude: maybe.longitude,
      };
    }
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

function mapDocs(
  docs: FirebaseFirestore.QueryDocumentSnapshot[],
): Record<string, unknown>[] {
  return docs.map((doc) => {
    const data = doc.data() ?? {};
    return serializeValue({...data, id: data.id ?? doc.id}) as Record<
      string,
      unknown
    >;
  });
}

async function loadFamily(
  family: CatalogFamily,
): Promise<{family: CatalogFamily; cachedAt: number; items: Record<string, unknown>[]}> {
  const db = admin.firestore();
  let snap: FirebaseFirestore.QuerySnapshot;

  switch (family) {
  case "categories":
    snap = await db
      .collection("vendor_categories")
      .where("publish", "==", true)
      .get();
    break;
  case "categories_home":
    snap = await db
      .collection("vendor_categories")
      .where("publish", "==", true)
      .where("show_in_homepage", "==", true)
      .get();
    break;
  case "attributes":
    snap = await db.collection("vendor_attributes").get();
    break;
  case "zones":
    snap = await db.collection("zone").where("publish", "==", true).get();
    break;
  case "tax":
    snap = await db.collection("tax").where("enable", "==", true).get();
    break;
  case "banners_top":
    snap = await db
      .collection("menu_items")
      .where("is_publish", "==", true)
      .where("position", "==", "top")
      .orderBy("set_order", "asc")
      .get();
    break;
  case "banners_middle":
    snap = await db
      .collection("menu_items")
      .where("is_publish", "==", true)
      .where("position", "==", "middle")
      .orderBy("set_order", "asc")
      .get();
    break;
  case "currencies":
    snap = await db.collection("currencies").where("isActive", "==", true).get();
    break;
  default: {
    const _exhaustive: never = family;
    throw new Error(`Unknown catalog family: ${_exhaustive}`);
  }
  }

  return {
    family,
    cachedAt: Date.now(),
    items: mapDocs(snap.docs),
  };
}

export async function getCatalogCached(
  family: CatalogFamily,
  options?: {forceRefresh?: boolean},
): Promise<{
  family: CatalogFamily;
  cachedAt: number;
  items: Record<string, unknown>[];
  source: "redis" | "firestore";
}> {
  const {value, source} = await getOrFillJson({
    key: catalogKey(family),
    lockKey: catalogLockKey(family),
    ttlSeconds: REDIS_TTL.catalogSeconds,
    forceRefresh: options?.forceRefresh === true,
    loader: () => loadFamily(family),
  });
  return {...value, source};
}

export async function invalidateCatalogForCollection(
  collection: string,
): Promise<void> {
  switch (collection) {
  case "vendor_categories":
    await invalidateCatalogFamily("categories", "categories_home");
    break;
  case "vendor_attributes":
    await invalidateCatalogFamily("attributes");
    break;
  case "zone":
    await invalidateCatalogFamily("zones");
    break;
  case "tax":
    await invalidateCatalogFamily("tax");
    break;
  case "menu_items":
    await invalidateCatalogFamily("banners_top", "banners_middle");
    break;
  case "currencies":
    await invalidateCatalogFamily("currencies");
    break;
  default:
    break;
  }
}

export function isCatalogFamily(value: unknown): value is CatalogFamily {
  return (
    typeof value === "string" &&
    [
      "categories",
      "categories_home",
      "attributes",
      "zones",
      "tax",
      "banners_top",
      "banners_middle",
      "currencies",
    ].includes(value)
  );
}
