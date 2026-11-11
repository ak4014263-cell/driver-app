const admin = require("firebase-admin");

const PINCODE_RE = /\b[1-9][0-9]{5}\b/;

function extractPincodeFromText(addressText) {
  if (!addressText || typeof addressText !== "string") return null;
  const match = addressText.match(PINCODE_RE);
  return match ? match[0] : null;
}

function buildAddressText(parts) {
  return parts
    .filter((p) => p !== null && p !== undefined && String(p).trim() !== "")
    .map((p) => String(p).trim())
    .join(" ");
}

/**
 * Server-side geocoding must use GOOGLE_GEOCODING_KEY (Secret Manager).
 * Do NOT use settings/googleMapKey — that key is typically Android/iOS-restricted
 * and will fail with REQUEST_DENIED from Cloud Functions.
 */
function getServerGeocodingKey(explicitKey) {
  if (explicitKey && String(explicitKey).trim()) {
    return String(explicitKey).trim();
  }
  if (process.env.GOOGLE_GEOCODING_KEY) {
    return String(process.env.GOOGLE_GEOCODING_KEY).trim();
  }
  return null;
}

/**
 * Reverse-geocode lat/lng via Google Geocoding API → Indian pincode.
 */
async function reverseGeocodePincode(lat, lng, apiKey) {
  const parsedLat = Number(lat);
  const parsedLng = Number(lng);
  if (!Number.isFinite(parsedLat) || !Number.isFinite(parsedLng) || !apiKey) {
    return null;
  }

  const url =
    "https://maps.googleapis.com/maps/api/geocode/json?latlng=" +
    encodeURIComponent(parsedLat + "," + parsedLng) +
    "&key=" +
    encodeURIComponent(apiKey);

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);
  try {
    const res = await fetch(url, { signal: controller.signal });
    const body = await res.json();
    const status = body && body.status;

    console.log(
      JSON.stringify({
        msg: "shadowfax_geocode",
        status,
        error_message: (body && body.error_message) || null,
        results: Array.isArray(body && body.results) ? body.results.length : 0,
      })
    );

    if (status === "REQUEST_DENIED" || status === "OVER_QUERY_LIMIT") {
      console.error(
        "[shadowfax] Geocoding DENIED/limited. Create a server API key with " +
          "Geocoding API enabled (no Android/iOS app restriction) and set secret " +
          "GOOGLE_GEOCODING_KEY. error_message=" +
          ((body && body.error_message) || "")
      );
      return null;
    }

    if (!body || status !== "OK" || !Array.isArray(body.results)) {
      return null;
    }

    for (const result of body.results) {
      const components = Array.isArray(result.address_components)
        ? result.address_components
        : [];
      for (const component of components) {
        const types = Array.isArray(component.types) ? component.types : [];
        if (types.includes("postal_code") && component.long_name) {
          const pin = extractPincodeFromText(String(component.long_name));
          if (pin) return pin;
        }
      }
      const formatted = extractPincodeFromText(result.formatted_address || "");
      if (formatted) return formatted;
    }
    return null;
  } catch (error) {
    console.error("[shadowfax] reverse geocode failed", error.message || error);
    return null;
  } finally {
    clearTimeout(timer);
  }
}

/**
 * @param {{ addressText?: string, lat?: number|string, lng?: number|string, apiKey?: string }} opts
 * @returns {Promise<string|null>}
 */
async function resolvePincode(opts = {}) {
  const fromText = extractPincodeFromText(opts.addressText || "");
  if (fromText) return fromText;

  const apiKey = getServerGeocodingKey(opts.apiKey);
  if (!apiKey) {
    console.error(
      "[shadowfax] GOOGLE_GEOCODING_KEY secret missing/unbound. " +
        "Server geocoding requires a dedicated key (Geocoding API enabled, " +
        "IP or unrestricted — not the Android/iOS Maps key in settings/googleMapKey)."
    );
    return null;
  }

  return reverseGeocodePincode(opts.lat, opts.lng, apiKey);
}

async function cacheVendorPincode(vendorId, pincode) {
  if (!vendorId || !pincode) return;
  try {
    await admin
      .firestore()
      .collection("vendors")
      .doc(String(vendorId))
      .set({ pincode: String(pincode) }, { merge: true });
  } catch (error) {
    console.error(
      "[shadowfax] failed to cache vendor pincode",
      vendorId,
      error.message || error
    );
  }
}

module.exports = {
  PINCODE_RE,
  extractPincodeFromText,
  buildAddressText,
  resolvePincode,
  cacheVendorPincode,
  getServerGeocodingKey,
};
