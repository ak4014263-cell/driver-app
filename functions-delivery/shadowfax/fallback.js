const admin = require("firebase-admin");
const {
  getDeliveryConfig,
  isVendorAllowedForShadowfax,
} = require("./config");
const { createShadowfaxClient } = require("./shadowfaxClient");
const { computeOrderPayable } = require("./orderAmount");
const {
  resolvePincode,
  buildAddressText,
  cacheVendorPincode,
  extractPincodeFromText,
} = require("./resolvePincode");
const { createAdminAlert } = require("./adminAlerts");
const { incrementShadowfaxCreatedStat } = require("./stats");
const { clearOrderOffersFromDrivers } = require("./driverOffers");
const { assertModeMatchesBaseUrl } = require("./modeGuard");
const {
  STATUS_NO_RIDER,
  PARTNER_PENDING,
  PARTNER_ACTIVE,
} = require("./constants");

const PENDING_STALE_DEFAULT_MS = 5 * 60 * 1000;

function shouldSkipDispatchForPartner(orderData) {
  if (!orderData) return false;
  if (orderData.status === STATUS_NO_RIDER) return true;
  const partner = orderData.deliveryPartner;
  // Active Shadowfax orders never re-enter own-driver dispatch.
  // Pending is handled separately (recovery) by the caller.
  return partner === PARTNER_ACTIVE;
}

function isShadowfaxPending(orderData) {
  return orderData && orderData.deliveryPartner === PARTNER_PENDING;
}

function logDecision(payload) {
  console.log(JSON.stringify({ msg: "shadowfax_decision", ...payload }));
}

async function markNoRiderAvailable(orderRef, orderData, reason, details) {
  const orderId = orderRef.id;
  const existing = (orderData && orderData.shadowfax) || {};
  await orderRef.set(
    {
      status: STATUS_NO_RIDER,
      deliveryPartner: null,
      driverID: null,
      dispatchWakeCount: 999,
      shadowfax: {
        ...existing,
        status: STATUS_NO_RIDER,
        reason: reason,
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
        failure: details || {},
      },
    },
    { merge: true }
  );
  await createAdminAlert({ orderId, reason, details });
  logDecision({
    orderId,
    decision: "no_rider_available",
    reason,
    details: details || {},
  });
}

function timestampToMs(value) {
  if (!value) return null;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (value._seconds !== undefined) return value._seconds * 1000;
  if (typeof value === "string" || typeof value === "number") {
    const t = new Date(value).getTime();
    return Number.isFinite(t) ? t : null;
  }
  return null;
}

function graceElapsedMs(orderData) {
  const started = orderData.shadowfax && orderData.shadowfax.graceStartedAt;
  const ms = timestampToMs(started);
  if (ms === null) return null;
  return Date.now() - ms;
}

function claimedAtMs(orderData) {
  const sf = orderData.shadowfax || {};
  return timestampToMs(sf.claimedAt || sf.claimAt);
}

async function ensureGraceAndCheckExpired(orderRef, orderData, graceSeconds) {
  const elapsed = graceElapsedMs(orderData);
  if (elapsed === null) {
    await orderRef.set(
      {
        shadowfax: {
          ...(orderData.shadowfax || {}),
          graceStartedAt: admin.firestore.FieldValue.serverTimestamp(),
          reason: "waiting_grace_for_own_driver",
        },
      },
      { merge: true }
    );
    logDecision({
      orderId: orderRef.id,
      decision: "grace_started",
      graceSeconds,
    });
    return false;
  }

  const expired = elapsed >= graceSeconds * 1000;
  logDecision({
    orderId: orderRef.id,
    decision: expired ? "grace_expired" : "grace_waiting",
    elapsedMs: elapsed,
    graceSeconds,
  });
  return expired;
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function withRetries(fn, { attempts = 3, label = "shadowfax" } = {}) {
  let lastError = null;
  for (let i = 1; i <= attempts; i++) {
    try {
      return await fn(i);
    } catch (error) {
      lastError = error;
      console.error(
        "[shadowfax] " + label + " attempt " + i + "/" + attempts + " failed:",
        error.message || error
      );
      if (i < attempts) {
        await sleep(1000 * Math.pow(2, i - 1));
      }
    }
  }
  throw lastError;
}

async function claimOrderForShadowfax(orderRef, { mode, reason }) {
  return admin.firestore().runTransaction(async (tx) => {
    const snap = await tx.get(orderRef);
    if (!snap.exists) throw new Error("order-missing");
    const data = snap.data();

    if (data.shadowfax && data.shadowfax.awb) throw new Error("already-has-awb");
    if (
      data.deliveryPartner === PARTNER_ACTIVE ||
      data.deliveryPartner === PARTNER_PENDING
    ) {
      throw new Error("already-claimed");
    }
    // 1c: if our driver already accepted, claim MUST fail.
    // Driver Pending (offer waiting) IS reclaimable — we clear the offer next.
    if (data.status === "Driver Accepted") {
      throw new Error("status-not-eligible:Driver Accepted");
    }
    if (
      data.status === "Order Shipped" ||
      data.status === "In Transit" ||
      data.status === "Order Completed" ||
      data.status === "Order Cancelled"
    ) {
      throw new Error("status-not-eligible:" + data.status);
    }
    if (data.status === STATUS_NO_RIDER) throw new Error("already-no-rider");
    if (
      data.status !== "Order Accepted" &&
      data.status !== "Driver Rejected" &&
      data.status !== "Driver Pending"
    ) {
      throw new Error("status-not-eligible:" + data.status);
    }

    tx.set(
      orderRef,
      {
        deliveryPartner: PARTNER_PENDING,
        // Clear any Tangzo driver offer reservation
        driverID: null,
        driver: admin.firestore.FieldValue.delete(),
        status: "Order Accepted",
        shadowfax: {
          ...(data.shadowfax || {}),
          mode: mode || "staging",
          reason: reason || "no own driver available after grace period",
          claimedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
    return data;
  });
}

function readLatLng(location) {
  if (!location) return null;
  const lat =
    location.latitude !== undefined ? location.latitude : location._latitude;
  const lng =
    location.longitude !== undefined ? location.longitude : location._longitude;
  const parsedLat = Number(lat);
  const parsedLng = Number(lng);
  if (!Number.isFinite(parsedLat) || !Number.isFinite(parsedLng)) return null;
  return { lat: parsedLat, lng: parsedLng };
}

async function resolvePickupAndDropPincodes(orderData, geocodingKey) {
  const vendor = orderData.vendor || {};
  const address = orderData.address || {};

  let pickupPincode =
    vendor.pincode || extractPincodeFromText(vendor.location || "") || null;

  if (!pickupPincode) {
    pickupPincode = await resolvePincode({
      addressText: buildAddressText([vendor.location, vendor.title]),
      lat: vendor.latitude,
      lng: vendor.longitude,
      apiKey: geocodingKey,
    });
    if (pickupPincode && (orderData.vendorID || vendor.id)) {
      await cacheVendorPincode(orderData.vendorID || vendor.id, pickupPincode);
    }
  }

  const dropText = buildAddressText([
    address.address,
    address.locality,
    address.landmark,
    address.pincode,
    address.postalCode,
  ]);
  const dropLatLng = readLatLng(address.location);
  let dropPincode =
    address.pincode ||
    address.postalCode ||
    extractPincodeFromText(dropText) ||
    null;

  if (!dropPincode) {
    dropPincode = await resolvePincode({
      addressText: dropText,
      lat: dropLatLng && dropLatLng.lat,
      lng: dropLatLng && dropLatLng.lng,
      apiKey: geocodingKey,
    });
  }

  return { pickupPincode, dropPincode };
}

function buildShadowfaxPayload(orderId, orderData, amounts, pins) {
  const vendor = orderData.vendor || {};
  const author = orderData.author || {};
  const address = orderData.address || {};

  const customerName =
    [author.firstName, author.lastName].filter(Boolean).join(" ").trim() ||
    "Customer";
  const customerContact = String(author.phoneNumber || "").replace(/\s+/g, "");
  const customerAddress =
    buildAddressText([address.address, address.locality, address.landmark]) ||
    "Address not provided";
  const customerCity = address.locality || vendor.city || "Unknown";

  const pickupName = vendor.title || vendor.authorName || "Restaurant";
  const pickupContact = String(vendor.phonenumber || "").replace(/\s+/g, "");
  const pickupAddress = vendor.location || "Pickup address not provided";
  const pickupCity = vendor.city || address.locality || "Unknown";

  const products = Array.isArray(orderData.products) ? orderData.products : [];
  const productDetails = products.map((p, index) => {
    const price =
      Number(p.discountPrice) > 0 ? Number(p.discountPrice) : Number(p.price || 0);
    return {
      sku_name: p.name || "Item " + (index + 1),
      sku_id: String(p.id || index + 1),
      price: Number.isFinite(price) ? price : 0,
      category: p.category_id || "food",
    };
  });

  return {
    customer_details: {
      name: customerName,
      contact: customerContact,
      address_line_1: customerAddress,
      city: customerCity,
      pincode: String(pins.dropPincode),
    },
    order_details: {
      client_order_id: String(orderId),
      product_value: amounts.productValue,
      payment_mode: amounts.paymentMode,
      cod_amount: amounts.codAmount,
      order_service: "Regular",
    },
    pickup_details: {
      pickup_type: "seller",
      name: pickupName,
      contact: pickupContact,
      address_line_1: pickupAddress,
      city: pickupCity,
      pincode: String(pins.pickupPincode),
    },
    return_details: {
      return_type: "seller",
      name: pickupName,
      contact: pickupContact,
      address_line_1: pickupAddress,
      city: pickupCity,
      pincode: String(pins.pickupPincode),
    },
    product_details: productDetails,
  };
}

/**
 * Persist AWB immediately after create succeeds, before any other enrichment.
 */
async function persistAwbImmediately(orderRef, awb, mode) {
  await orderRef.set(
    {
      deliveryPartner: PARTNER_ACTIVE,
      driverID: null,
      shadowfax: {
        awb: String(awb),
        status: "created",
        mode: mode || "staging",
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      },
    },
    { merge: true }
  );
}

async function runShadowfaxFallback(
  orderRef,
  orderData,
  { baseUrl, token, geocodingKey, mode, reason }
) {
  const orderId = orderRef.id;
  const shadowfaxMode = mode || "staging";

  logDecision({
    orderId,
    decision: "fallback_start",
    mode: shadowfaxMode,
    vendorID: orderData.vendorID || null,
  });

  if (orderData.shadowfax && orderData.shadowfax.awb) {
    logDecision({
      orderId,
      decision: "skip_existing_awb",
      awb: orderData.shadowfax.awb,
      mode: shadowfaxMode,
    });
    return "skipped";
  }

  let claimedData;
  try {
    claimedData = await claimOrderForShadowfax(orderRef, {
      mode: shadowfaxMode,
      reason,
    });
  } catch (error) {
    // Includes has-own-driver / status-not-eligible when a Tangzo driver
    // accepted first — Shadowfax must not proceed (req 1c).
    logDecision({
      orderId,
      decision: "claim_aborted",
      reason: error.message || String(error),
      mode: shadowfaxMode,
    });
    return "skipped";
  }

  // Immediately revoke stale driver popups (req 1a)
  try {
    await clearOrderOffersFromDrivers(orderId, claimedData || orderData);
  } catch (error) {
    console.error(
      "[shadowfax] clearOrderOffersFromDrivers failed",
      error.message || error
    );
  }

  const freshSnap = await orderRef.get();
  const freshData = freshSnap.data() || claimedData || orderData;

  const pins = await resolvePickupAndDropPincodes(freshData, geocodingKey);
  if (!pins.pickupPincode || !pins.dropPincode) {
    await markNoRiderAvailable(orderRef, freshData, "pincode_unresolved", {
      pickupPincode: pins.pickupPincode || null,
      dropPincode: pins.dropPincode || null,
      triggerReason: reason || null,
      mode: shadowfaxMode,
    });
    return "no_rider";
  }

  const amounts = computeOrderPayable(freshData);
  const client = createShadowfaxClient({ baseUrl, token });

  let serviceability;
  try {
    serviceability = await withRetries(
      () => client.checkServiceability(pins.dropPincode),
      { attempts: 3, label: "serviceability" }
    );
  } catch (error) {
    await markNoRiderAvailable(orderRef, freshData, "serviceability_api_failed", {
      message: error.message || String(error),
      response: error.response || null,
      dropPincode: pins.dropPincode,
      mode: shadowfaxMode,
    });
    return "no_rider";
  }

  if (!serviceability.serviceable) {
    await markNoRiderAvailable(orderRef, freshData, "not_serviceable", {
      dropPincode: pins.dropPincode,
      raw: serviceability.raw,
      mode: shadowfaxMode,
    });
    return "no_rider";
  }

  const requestPayload = buildShadowfaxPayload(orderId, freshData, amounts, pins);

  let createResult;
  try {
    createResult = await withRetries(
      () => client.createOrder(requestPayload),
      { attempts: 3, label: "create_order" }
    );
  } catch (error) {
    await markNoRiderAvailable(orderRef, freshData, "create_order_failed", {
      message: error.message || String(error),
      response: error.response || null,
      mode: shadowfaxMode,
    });
    return "no_rider";
  }

  if (!createResult.awb) {
    await markNoRiderAvailable(orderRef, freshData, "create_order_no_awb", {
      raw: createResult.raw,
      mode: shadowfaxMode,
    });
    return "no_rider";
  }

  // CRITICAL: write AWB first so a crash after create does not lose the tracking id
  await persistAwbImmediately(orderRef, createResult.awb, shadowfaxMode);

  const assignedAt = admin.firestore.FieldValue.serverTimestamp();
  await orderRef.set(
    {
      deliveryPartner: PARTNER_ACTIVE,
      driverID: null,
      status: "Order Shipped",
      shadowfax: {
        ...(freshData.shadowfax || {}),
        awb: createResult.awb,
        status: "created",
        mode: shadowfaxMode,
        reason:
          reason ||
          "no own driver available after grace period",
        assignedAt,
        createdAt: assignedAt,
        lastUpdate: assignedAt,
        claimedAt: (freshData.shadowfax && freshData.shadowfax.claimedAt) || null,
        productValue: amounts.productValue,
        codAmount: amounts.codAmount,
        paymentMode: amounts.paymentMode,
        dropPincode: String(pins.dropPincode),
        pickupPincode: String(pins.pickupPincode),
        requestPayload,
        rawResponse: createResult.raw,
        history: [
          {
            status: "created",
            at: new Date().toISOString(),
            source: "create_order",
          },
        ],
      },
    },
    { merge: true }
  );

  try {
    await incrementShadowfaxCreatedStat({
      shadowfax: { mode: shadowfaxMode },
    });
  } catch (error) {
    console.error("[shadowfax] created stat failed", error.message || error);
  }

  logDecision({
    orderId,
    decision: "shadowfax_assigned",
    awb: createResult.awb,
    mode: shadowfaxMode,
    productValue: amounts.productValue,
    paymentMode: amounts.paymentMode,
  });

  return "shadowfax";
}

/**
 * Recover orders stuck in shadowfax_pending without AWB (crash/timeout).
 * 1) Lookup by client_order_id if Shadowfax already created
 * 2) Else retry create once
 * 3) Else No Rider Available + adminAlert
 */
async function recoverStalePendingOrder(orderRef, orderData, credentials, config) {
  const orderId = orderRef.id;
  const mode = (orderData.shadowfax && orderData.shadowfax.mode) || config.shadowfaxMode;
  const claimedMs = claimedAtMs(orderData);
  const staleMs = (config.pendingStaleMinutes || 5) * 60 * 1000;

  if (!claimedMs) {
    // claimedAt missing — treat as stale immediately
    logDecision({ orderId, decision: "pending_missing_claimedAt", mode });
  } else if (Date.now() - claimedMs < staleMs) {
    logDecision({
      orderId,
      decision: "pending_not_stale_yet",
      ageMs: Date.now() - claimedMs,
      staleMs,
      mode,
    });
    return "waiting";
  }

  if (orderData.shadowfax && orderData.shadowfax.awb) {
    await orderRef.set(
      { deliveryPartner: PARTNER_ACTIVE },
      { merge: true }
    );
    return "fixed_partner";
  }

  if (orderData.shadowfax && orderData.shadowfax.recoveryInProgress === true) {
    const lockMs = timestampToMs(orderData.shadowfax.recoveryLockAt);
    if (lockMs && Date.now() - lockMs < 2 * 60 * 1000) {
      logDecision({ orderId, decision: "pending_recovery_locked", mode });
      return "locked";
    }
  }

  if (orderData.shadowfax && orderData.shadowfax.recoveryAttempted === true) {
    await markNoRiderAvailable(orderRef, orderData, "pending_recovery_exhausted", {
      mode,
    });
    return "no_rider";
  }

  // Soft lock without flipping recoveryAttempted yet (avoids re-entry → false fail)
  await orderRef.set(
    {
      shadowfax: {
        ...(orderData.shadowfax || {}),
        recoveryInProgress: true,
        recoveryLockAt: admin.firestore.FieldValue.serverTimestamp(),
        mode,
      },
    },
    { merge: true }
  );

  const client = createShadowfaxClient({
    baseUrl: credentials.baseUrl,
    token: credentials.token,
  });

  // 1) Lookup existing Shadowfax order by client_order_id
  try {
    const found = await client.findByClientOrderId(orderId);
    if (found && found.awb) {
      await persistAwbImmediately(orderRef, found.awb, mode);
      await orderRef.set(
        {
          status: "Order Shipped",
          shadowfax: {
            ...(orderData.shadowfax || {}),
            awb: found.awb,
            status: "recovered_existing",
            mode,
            recoveryInProgress: false,
            recoveryAttempted: true,
            rawResponse: found.raw,
            lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
            history: admin.firestore.FieldValue.arrayUnion({
              status: "recovered_existing",
              at: new Date().toISOString(),
              source: "pending_recovery_lookup",
            }),
          },
        },
        { merge: true }
      );
      logDecision({
        orderId,
        decision: "recovered_existing_awb",
        awb: found.awb,
        mode,
      });
      return "recovered";
    }
  } catch (error) {
    console.error("[shadowfax] recovery lookup failed", error.message || error);
  }

  // 2) Retry create once (idempotent via client_order_id)
  try {
    const pins = await resolvePickupAndDropPincodes(
      orderData,
      credentials.geocodingKey
    );
    if (!pins.pickupPincode || !pins.dropPincode) {
      await markNoRiderAvailable(orderRef, orderData, "pincode_unresolved", {
        during: "pending_recovery",
        mode,
      });
      return "no_rider";
    }
    const amounts = computeOrderPayable(orderData);
    const payload = buildShadowfaxPayload(orderId, orderData, amounts, pins);
    const created = await client.createOrder(payload);
    if (created.awb) {
      await persistAwbImmediately(orderRef, created.awb, mode);
      await orderRef.set(
        {
          status: "Order Shipped",
          shadowfax: {
            ...(orderData.shadowfax || {}),
            awb: created.awb,
            status: "created",
            mode,
            recoveryInProgress: false,
            recoveryAttempted: true,
            productValue: amounts.productValue,
            codAmount: amounts.codAmount,
            paymentMode: amounts.paymentMode,
            requestPayload: payload,
            rawResponse: created.raw,
            lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
          },
        },
        { merge: true }
      );
      logDecision({
        orderId,
        decision: "recovered_via_recreate",
        awb: created.awb,
        mode,
      });
      return "recovered";
    }
  } catch (error) {
    console.error("[shadowfax] recovery recreate failed", error.message || error);
  }

  // 3) Give up
  await markNoRiderAvailable(
    orderRef,
    {
      ...orderData,
      shadowfax: {
        ...(orderData.shadowfax || {}),
        recoveryAttempted: true,
        recoveryInProgress: false,
        mode,
      },
    },
    "pending_stale_unrecoverable",
    { mode }
  );
  return "no_rider";
}

async function maybeShadowfaxAfterNoDriver(orderRef, orderData, credentials, meta = {}) {
  const config = await getDeliveryConfig();
  if (!config.shadowfaxFallbackEnabled) {
    return { action: "legacy", config };
  }

  if (!isVendorAllowedForShadowfax(orderData, config)) {
    logDecision({
      orderId: orderRef.id,
      decision: "vendor_not_in_test_allowlist",
      vendorID: orderData.vendorID || null,
      allowlist: config.shadowfaxTestVendorIds,
      mode: config.shadowfaxMode,
    });
    // Behave exactly like feature-off for non-test vendors
    return { action: "legacy", config };
  }

  logDecision({
    orderId: orderRef.id,
    decision: "fallback_eligible",
    mode: config.shadowfaxMode,
    vendorID: orderData.vendorID || null,
  });

  if (shouldSkipDispatchForPartner(orderData)) {
    return { action: "done", result: "skipped", config };
  }

  if (orderData.shadowfax && orderData.shadowfax.awb) {
    return { action: "done", result: "skipped", config };
  }

  const expired = await ensureGraceAndCheckExpired(
    orderRef,
    orderData,
    config.graceSeconds
  );
  if (!expired) {
    return { action: "wait", config };
  }

  if (!credentials || !credentials.token || !credentials.baseUrl) {
    await markNoRiderAvailable(orderRef, orderData, "missing_credentials", {
      note: "SHADOWFAX_TOKEN / SHADOWFAX_BASE_URL not available on function",
      mode: config.shadowfaxMode,
    });
    return { action: "done", result: "no_rider", config };
  }

  const modeCheck = assertModeMatchesBaseUrl(
    config.shadowfaxMode,
    credentials.baseUrl
  );
  if (!modeCheck.ok) {
    console.error(
      JSON.stringify({
        msg: "shadowfax_mode_mismatch",
        orderId: orderRef.id,
        reason: modeCheck.reason,
        configMode: config.shadowfaxMode,
        urlMode: modeCheck.urlMode,
      })
    );
    await markNoRiderAvailable(orderRef, orderData, "mode_baseurl_mismatch", {
      reason: modeCheck.reason,
      configMode: config.shadowfaxMode,
      urlMode: modeCheck.urlMode,
      baseUrl: credentials.baseUrl,
    });
    return { action: "done", result: "no_rider", config };
  }

  const result = await runShadowfaxFallback(orderRef, orderData, {
    baseUrl: credentials.baseUrl,
    token: credentials.token,
    geocodingKey: credentials.geocodingKey || null,
    mode: config.shadowfaxMode,
    reason:
      meta.reason ||
      "no own driver available after " + config.graceSeconds + "s grace period",
  });

  return { action: "done", result, config };
}

module.exports = {
  STATUS_NO_RIDER,
  PARTNER_PENDING,
  PARTNER_ACTIVE,
  PENDING_STALE_DEFAULT_MS,
  shouldSkipDispatchForPartner,
  isShadowfaxPending,
  maybeShadowfaxAfterNoDriver,
  runShadowfaxFallback,
  recoverStalePendingOrder,
  markNoRiderAvailable,
  createAdminAlert,
  claimOrderForShadowfax,
  ensureGraceAndCheckExpired,
  claimedAtMs,
};
