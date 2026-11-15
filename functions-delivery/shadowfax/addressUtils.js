/**
 * Shared address text helpers (Hyperlocal payloads).
 */

function buildAddressText(parts) {
  return (parts || [])
    .filter((p) => p !== null && p !== undefined && String(p).trim() !== "")
    .map((p) => String(p).trim())
    .join(" ");
}

module.exports = {
  buildAddressText,
};
