const admin = require("firebase-admin");

const DEFAULTS = {
  shadowfaxFallbackEnabled: false,
  graceSeconds: 120,
  /** Own-driver wake cycles required after grace before Shadowfax (default 3 ≈ 90s+). */
  minOwnDriverWakesBeforeShadowfax: 3,
  shadowfaxTestVendorIds: [],
  shadowfaxMode: "staging",
  pendingStaleMinutes: 5,
};

/**
 * Reads Firestore `config/delivery` for Shadowfax feature flags.
 * Missing doc / fields → safe defaults (fallback OFF).
 *
 * Expected fields:
 *   shadowfaxFallbackEnabled: boolean
 *   graceSeconds: number (default 120)
 *   minOwnDriverWakesBeforeShadowfax: number (default 3)
 *   shadowfaxTestVendorIds: string[]  — if non-empty, only these vendorIDs get fallback
 *   shadowfaxMode: 'staging' | 'production'
 *   pendingStaleMinutes: number (default 5) — stuck shadowfax_pending recovery
 */
async function getDeliveryConfig() {
  try {
    const snap = await admin.firestore().collection("config").doc("delivery").get();
    if (!snap.exists) {
      return { ...DEFAULTS };
    }
    const data = snap.data() || {};
    const graceSeconds = Number(data.graceSeconds);
    const pendingStaleMinutes = Number(data.pendingStaleMinutes);
    const minWakes = Number(data.minOwnDriverWakesBeforeShadowfax);
    const modeRaw = String(data.shadowfaxMode || DEFAULTS.shadowfaxMode)
      .trim()
      .toLowerCase();
    const shadowfaxMode = modeRaw === "production" ? "production" : "staging";

    let testVendorIds = [];
    if (Array.isArray(data.shadowfaxTestVendorIds)) {
      testVendorIds = data.shadowfaxTestVendorIds
        .map((id) => String(id).trim())
        .filter(Boolean);
    }

    return {
      shadowfaxFallbackEnabled: data.shadowfaxFallbackEnabled === true,
      graceSeconds:
        Number.isFinite(graceSeconds) && graceSeconds >= 0
          ? graceSeconds
          : DEFAULTS.graceSeconds,
      minOwnDriverWakesBeforeShadowfax:
        Number.isFinite(minWakes) && minWakes >= 0
          ? minWakes
          : DEFAULTS.minOwnDriverWakesBeforeShadowfax,
      shadowfaxTestVendorIds: testVendorIds,
      shadowfaxMode,
      pendingStaleMinutes:
        Number.isFinite(pendingStaleMinutes) && pendingStaleMinutes > 0
          ? pendingStaleMinutes
          : DEFAULTS.pendingStaleMinutes,
    };
  } catch (error) {
    console.error("[shadowfax] failed to load config/delivery", error);
    return { ...DEFAULTS };
  }
}

/**
 * If testVendorIds is non-empty, only listed vendors get Shadowfax fallback.
 * Empty list → all vendors (when feature enabled).
 */
function isVendorAllowedForShadowfax(orderData, config) {
  const allow = (config && config.shadowfaxTestVendorIds) || [];
  if (!allow.length) return true;
  const vendorId =
    orderData && (orderData.vendorID || (orderData.vendor && orderData.vendor.id));
  if (!vendorId) return false;
  return allow.includes(String(vendorId));
}

module.exports = {
  DEFAULTS,
  getDeliveryConfig,
  isVendorAllowedForShadowfax,
};
