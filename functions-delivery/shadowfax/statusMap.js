/**
 * Map Shadowfax status strings → our restaurant_orders.status values.
 * Exact Shadowfax tokens unknown — match defensively on substrings.
 * Always keep the raw Shadowfax status in shadowfax.status.
 *
 * Mapping (per product requirements):
 *   picked up / dispatched     → Order Shipped
 *   in transit / out for delivery → In Transit
 *   delivered                  → Order Completed
 *   cancelled / RTO            → No Rider Available (admin-action; NOT cancelled)
 */

const OUR = {
  shipped: "Order Shipped",
  inTransit: "In Transit",
  completed: "Order Completed",
  noRider: "No Rider Available",
};

function normalize(status) {
  return String(status || "")
    .trim()
    .toLowerCase()
    .replace(/[_-]+/g, " ")
    .replace(/\s+/g, " ");
}

/**
 * @returns {{ ourStatus: string|null, isTerminalCancel: boolean, isDelivered: boolean }}
 */
function mapShadowfaxStatusToOurs(rawStatus) {
  const s = normalize(rawStatus);
  if (!s) {
    return { ourStatus: null, isTerminalCancel: false, isDelivered: false };
  }

  if (
    s.includes("cancel") ||
    s.includes("rto") ||
    s.includes("return to origin") ||
    s.includes("undelivered") ||
    s.includes("failed")
  ) {
    // Business rule: Shadowfax cancel/RTO → Needs Action, not Order Cancelled
    return {
      ourStatus: OUR.noRider,
      isTerminalCancel: true,
      isDelivered: false,
    };
  }

  if (s.includes("deliver") && !s.includes("out for")) {
    // "delivered", "delivery completed"
    return {
      ourStatus: OUR.completed,
      isTerminalCancel: false,
      isDelivered: true,
    };
  }

  if (
    s.includes("out for delivery") ||
    s.includes("ofd") ||
    s.includes("in transit") ||
    s.includes("intransit") ||
    s.includes("on the way") ||
    s.includes("reached")
  ) {
    return {
      ourStatus: OUR.inTransit,
      isTerminalCancel: false,
      isDelivered: false,
    };
  }

  // Hyperlocal Marketplace tokens (ACCEPTED, ALLOTTED, ARRIVED_AT_PICKUP, …)
  if (
    s.includes("dispatched") ||
    s.includes("picked") ||
    s.includes("pickup") ||
    s.includes("assigned") ||
    s.includes("allotted") ||
    s.includes("accepted") ||
    s.includes("arrived") ||
    s === "created" ||
    s === "new" ||
    s.includes("manifest") ||
    s.includes("booked") ||
    s.includes("pending pickup")
  ) {
    return {
      ourStatus: OUR.shipped,
      isTerminalCancel: false,
      isDelivered: false,
    };
  }

  // Unknown — do not change our app status
  return { ourStatus: null, isTerminalCancel: false, isDelivered: false };
}

module.exports = {
  OUR,
  mapShadowfaxStatusToOurs,
  normalizeShadowfaxStatus: normalize,
};
