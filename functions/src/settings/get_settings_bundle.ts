import {onCall, HttpsError} from "firebase-functions/v2/https";
import {CACHE_FUNCTION_SECRETS, FUNCTIONS_REGION, hasRedisConfig} from "../config";
import {
  getSettingsBundleCached,
  isSettingsApp,
} from "./settings_cache";

/**
 * Boot settings bundle for Flutter apps (Redis-backed).
 * Public callable — settings docs are already world-readable in client rules.
 */
export const getSettingsBundle = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...CACHE_FUNCTION_SECRETS],
  },
  async (request) => {
    const data = (request.data ?? {}) as {
      app?: unknown;
      forceRefresh?: unknown;
    };

    if (!isSettingsApp(data.app)) {
      throw new HttpsError(
        "invalid-argument",
        "app must be customer, driver, or restaurant.",
      );
    }

    if (!hasRedisConfig()) {
      // Still fill from Firestore so clients can use a single code path.
      const bundle = await getSettingsBundleCached(data.app, {
        forceRefresh: true,
      });
      return {ok: true, ...bundle, source: "firestore", redis: false};
    }

    try {
      const bundle = await getSettingsBundleCached(data.app, {
        forceRefresh: data.forceRefresh === true,
      });
      return {ok: true, ...bundle, redis: true};
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[getSettingsBundle]", message);
      throw new HttpsError("unavailable", "Failed to load settings bundle.");
    }
  },
);
