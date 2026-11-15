/**
 * Ensure config.shadowfaxMode matches SHADOWFAX_HL_BASE_URL host.
 * staging  ↔ *.staging.shadowfax.in
 * production ↔ hlbackend / api.shadowfax.in without "staging"
 */

function classifyBaseUrl(baseUrl) {
  const url = String(baseUrl || "").toLowerCase();
  if (!url) return "unknown";
  if (url.includes("staging")) return "staging";
  if (url.includes("hlbackend")) return "production";
  if (url.includes("api.shadowfax.in")) return "production";
  if (url.includes("shadowfax.in")) return "production";
  return "unknown";
}

/**
 * @returns {{ ok: boolean, urlMode: string, reason?: string }}
 */
function assertModeMatchesBaseUrl(shadowfaxMode, baseUrl) {
  const mode =
    String(shadowfaxMode || "").toLowerCase() === "production"
      ? "production"
      : "staging";
  const urlMode = classifyBaseUrl(baseUrl);

  if (urlMode === "unknown") {
    return {
      ok: false,
      urlMode,
      reason:
        "SHADOWFAX_HL_BASE_URL could not be classified as staging or production: " +
        String(baseUrl || ""),
    };
  }

  if (mode !== urlMode) {
    return {
      ok: false,
      urlMode,
      reason:
        "config.shadowfaxMode=" +
        mode +
        " does not match SHADOWFAX_HL_BASE_URL mode=" +
        urlMode +
        " (" +
        String(baseUrl || "") +
        ")",
    };
  }

  return { ok: true, urlMode };
}

module.exports = {
  classifyBaseUrl,
  assertModeMatchesBaseUrl,
};
