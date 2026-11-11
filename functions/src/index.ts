/**
 * Tangzo Cloud Functions — Redis realtime + shared caches.
 *
 * IMPORTANT:
 * - Existing remote function `deleteUser` is NOT defined here and must remain untouched.
 * - Flutter apps must never connect to Redis; use these Cloud Functions only.
 * - Legacy Redis keys (driver:*, otp:*, rl:otp:*, menu:*) must not be renamed.
 * - New cache families use CACHE_SCHEMA_VERSION prefix (v1:).
 */

import {setGlobalOptions} from "firebase-functions/v2";
import {FUNCTIONS_REGION} from "./config";
import {loadLocalEnv} from "./load_env";

// Local emulator / scripts: load functions/.env.local (ignored by deploy).
loadLocalEnv();

setGlobalOptions({
  region: FUNCTIONS_REGION,
  maxInstances: 20,
});

export {redisHealth} from "./health/redis_health";
export {updateDriverLocation} from "./drivers/update_location";
export {getDriverLocation} from "./drivers/get_location";
export {
  setDriverPresence,
  clearDriverPresence,
  getDriverPresence,
} from "./drivers/presence";
export {sendWhatsAppOtp} from "./otp/send_otp";
export {verifyWhatsAppOtp} from "./otp/verify_otp";
export {getVendorMenu} from "./menu/get_vendor_menu";
export {getVendorOwnerMenu} from "./menu/get_vendor_owner_menu";
export {onVendorProductWrite} from "./menu/invalidate_menu_cache";

export {invalidateCache} from "./cache/invalidate_cache";
export {getSettingsBundle} from "./settings/get_settings_bundle";
export {onSettingsWrite} from "./settings/on_settings_write";
export {getCatalog} from "./catalog/get_catalog";
export {
  onVendorCategoryWrite,
  onVendorAttributeWrite,
  onZoneWrite,
  onTaxWrite,
  onMenuItemWrite,
  onCurrencyWrite,
} from "./catalog/on_catalog_write";
export {getDashboardStats} from "./stats/get_dashboard_stats";
export {
  onOrderStatsWrite,
  onUserStatsWrite,
  onVendorStatsWrite,
  onProductStatsWrite,
} from "./stats/on_stats_invalidate";

// Re-export service types for internal use / future modules (not HTTP endpoints).
export {redisService} from "./redis/redis_service";
export type {DriverLocation} from "./redis/redis_service";
