import {Timestamp} from "firebase-admin/firestore";
import {admin} from "../auth/verify_token";
import {REDIS_TTL} from "../config";
import {getOrFillJson} from "../cache/cache_get_set";
import {
  settingsBundleKey,
  settingsLockKey,
} from "../cache/cache_keys";
import {invalidateSettings} from "../cache/invalidate";

export type SettingsApp = "customer" | "driver" | "restaurant";

const BUNDLE_DOCS: Record<SettingsApp, string[]> = {
  customer: [
    "localisationSettings",
    "restaurant",
    "RestaurantNearBy",
    "globalSettings",
    "DineinForRestaurant",
    "googleMapKey",
    "home_page_theme",
    "cashbackOffer",
    "DriverNearBy",
    "privacyPolicy",
    "termsAndConditions",
    "walletSettings",
    "Version",
    "story",
    "adminSettings",
    "referral_amount",
    "placeHolderImage",
    "emailSetting",
    "specialDiscountOffer",
    "AdminCommission",
    "notification_setting",
  ],
  driver: [
    "localisationSettings",
    "globalSettings",
    "googleMapKey",
    "notification_setting",
    "RestaurantNearBy",
    "privacyPolicy",
    "termsAndConditions",
    "Version",
    "referral_amount",
    "emailSetting",
    "placeHolderImage",
    "document_verification_settings",
    "DriverNearBy",
  ],
  restaurant: [
    "localisationSettings",
    "globalSettings",
    "restaurant",
    "DriverNearBy",
    "scheduleOrderNotification",
    "DineinForRestaurant",
    "AdminCommission",
    "googleMapKey",
    "story",
    "placeHolderImage",
    "Version",
    "RestaurantNearBy",
    "specialDiscountOffer",
    "emailSetting",
    "ContactUs",
    "notification_setting",
    "document_verification_settings",
    "privacyPolicy",
    "termsAndConditions",
    "openai_settings",
  ],
};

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
    return {__type: "datetime", iso: value.toISOString()};
  }
  if (Array.isArray(value)) {
    return value.map(serializeValue);
  }
  if (typeof value === "object") {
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

async function loadBundleFromFirestore(
  app: SettingsApp,
): Promise<{
  app: SettingsApp;
  cachedAt: number;
  docs: Record<string, Record<string, unknown> | null>;
  version: number;
}> {
  const db = admin.firestore();
  const docIds = BUNDLE_DOCS[app];
  const snaps = await Promise.all(
    docIds.map((id) => db.collection("settings").doc(id).get()),
  );
  const docs: Record<string, Record<string, unknown> | null> = {};
  for (let i = 0; i < docIds.length; i++) {
    const snap = snaps[i];
    docs[docIds[i]] = snap.exists
      ? (serializeValue(snap.data() ?? {}) as Record<string, unknown>)
      : null;
  }
  return {
    app,
    cachedAt: Date.now(),
    docs,
    version: Date.now(),
  };
}

export async function getSettingsBundleCached(
  app: SettingsApp,
  options?: {forceRefresh?: boolean},
): Promise<{
  app: SettingsApp;
  cachedAt: number;
  docs: Record<string, Record<string, unknown> | null>;
  version: number;
  source: "redis" | "firestore";
}> {
  const key = settingsBundleKey(app);
  const {value, source} = await getOrFillJson({
    key,
    lockKey: settingsLockKey(`bundle:${app}`),
    ttlSeconds: REDIS_TTL.settingsSeconds,
    forceRefresh: options?.forceRefresh === true,
    loader: () => loadBundleFromFirestore(app),
  });
  return {...value, source};
}

export async function onSettingsDocChanged(docId: string): Promise<void> {
  await invalidateSettings(docId);
}

export function isSettingsApp(value: unknown): value is SettingsApp {
  return value === "customer" || value === "driver" || value === "restaurant";
}
