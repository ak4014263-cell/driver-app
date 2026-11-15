/**
 * Own-driver exhausted → Shadowfax Hyperlocal Marketplace fallback.
 */
const admin = require("firebase-admin");
const {
  getDeliveryConfig,
  isVendorAllowedForShadowfax,
} = require("./config");
const { createAdminAlert } = require("./adminAlerts");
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
  return partner === PARTNER_ACTIVE;
}

function isShadowfaxPending(orderData) {
  return orderData && orderData.deliveryPartner === PARTNER_PENDING;
}

function logDecision(payload) {
  console.log(JSON.stringify({ msg: "shadowfax_decision", ...payload }));
}

function existingShadowfaxId(orderData) {
  const sf = (orderData && orderData.shadowfax) || {};
  return sf.sfxOrderId || sf.awb || null;
}

/**
 * If an sfx_order_id already exists, never demote to No Rider (recovery race).
 */
async function promoteShadowfaxAssigned(orderRef, orderData, sfxOrderId, source) {
  const existing = (orderData && orderData.shadowfax) || {};
  const id = String(sfxOrderId);
  await orderRef.set(
    {
      status: "Order Shipped",
      deliveryPartner: PARTNER_ACTIVE,
      driverID: null,
      shadowfax: {
        ...existing,
        sfxOrderId: existing.sfxOrderId || id,
        awb: id,
        product: "hyperlocal",
        status:
          existing.status === STATUS_NO_RIDER
            ? "ACCEPTED"
            : existing.status || "ACCEPTED",
        reason: admin.firestore.FieldValue.delete(),
        failure: admin.firestore.FieldValue.delete(),
        failureReason: admin.firestore.FieldValue.delete(),
        recoveryInProgress: false,
        recoveryAttempted: true,
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
        history: admin.firestore.FieldValue.arrayUnion({
          status: "ACCEPTED",
          at: new Date().toISOString(),
          source: source || "promote_shadowfax_assigned",
        }),
      },
    },
    { merge: true }
  );
  logDecision({
    orderId: orderRef.id,
    decision: "promoted_shadowfax_assigned",
    sfxOrderId: id,
    source: source || null,
  });
}

async function markNoRiderAvailable(orderRef, orderData, reason, details) {
  const orderId = orderRef.id;

  let latest = orderData;
  try {
    const snap = await orderRef.get();
    if (snap.exists) latest = snap.data();
  } catch (_) {
    /* use provided */
  }
  const existingId =
    existingShadowfaxId(latest) || existingShadowfaxId(orderData);
  if (existingId) {
    await promoteShadowfaxAssigned(
      orderRef,
      latest || orderData,
      existingId,
      "blocked_no_rider_had_sfx_id:" + reason
    );
    return;
  }

  const existing = (latest && latest.shadowfax) || {};
  await orderRef.set(
    {
      status: STATUS_NO_RIDER,
      deliveryPartner: null,
      driverID: null,
      dispatchWakeCount: 999,
      shadowfax: {
        ...existing,
        product: "hyperlocal",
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

async function claimOrderForShadowfax(orderRef, { mode, reason }) {
  return admin.firestore().runTransaction(async (tx) => {
    const snap = await tx.get(orderRef);
    if (!snap.exists) throw new Error("order-missing");
    const data = snap.data();

    if (existingShadowfaxId(data)) throw new Error("already-has-sfx-id");
    if (
      data.deliveryPartner === PARTNER_ACTIVE ||
      data.deliveryPartner === PARTNER_PENDING
    ) {
      throw new Error("already-claimed");
    }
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
        driverID: null,
        driver: admin.firestore.FieldValue.delete(),
        status: "Order Accepted",
        shadowfax: {
          ...(data.shadowfax || {}),
          product: "hyperlocal",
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

/**
 * Recover orders stuck in shadowfax_pending without sfx_order_id.
 */
async function recoverStalePendingOrder(orderRef, orderData, credentials, config) {
  const orderId = orderRef.id;
  const mode =
    (orderData.shadowfax && orderData.shadowfax.mode) || config.shadowfaxMode;
  const claimedMs = claimedAtMs(orderData);
  const staleMs = (config.pendingStaleMinutes || 5) * 60 * 1000;

  if (!claimedMs) {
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

  const existingId = existingShadowfaxId(orderData);
  if (existingId) {
    await promoteShadowfaxAssigned(
      orderRef,
      orderData,
      existingId,
      "pending_recovery_had_id"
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

  await orderRef.set(
    {
      deliveryPartner: null,
      status: "Order Accepted",
      shadowfax: {
        ...(orderData.shadowfax || {}),
        recoveryInProgress: false,
        recoveryLockAt: admin.firestore.FieldValue.serverTimestamp(),
        mode,
        product: "hyperlocal",
      },
    },
    { merge: true }
  );

  const fresh = (await orderRef.get()).data() || orderData;
  const { runHyperlocalFallback } = require("./hyperlocalFallback");
  const result = await runHyperlocalFallback(orderRef, fresh, {
    baseUrl: credentials.hlBaseUrl || credentials.baseUrl,
    token: credentials.hlToken || null,
    clientId: credentials.hlClientId || null,
    clientSecret: credentials.hlClientSecret || null,
    clientCode: credentials.hlClientCode || null,
    mode,
    reason: "pending_stale_hl_recovery",
  });
  return result === "shadowfax" ? "recovered" : result;
}

async function maybeShadowfaxAfterNoDriver(orderRef, orderData, credentials, meta = {}) {
  const config = await getDeliveryConfig();
  if (!config.shadowfaxFallbackEnabled) {
    logDecision({
      orderId: orderRef.id,
      decision: "fallback_disabled",
      reason: meta.reason || null,
      tip: "Set config/delivery.shadowfaxFallbackEnabled=true in Firestore",
    });
    return { action: "legacy", config };
  }

  if (!isVendorAllowedForShadowfax(orderData, config)) {
    logDecision({
      orderId: orderRef.id,
      decision: "vendor_not_in_test_allowlist",
      vendorID: orderData.vendorID || null,
      allowlist: config.shadowfaxTestVendorIds,
      mode: config.shadowfaxMode,
      reason: meta.reason || null,
    });
    return { action: "legacy", config };
  }

  logDecision({
    orderId: orderRef.id,
    decision: "fallback_eligible",
    mode: config.shadowfaxMode,
    vendorID: orderData.vendorID || null,
    product: "hyperlocal",
  });

  if (shouldSkipDispatchForPartner(orderData)) {
    return { action: "done", result: "skipped", config };
  }

  if (existingShadowfaxId(orderData)) {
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

  const wakeCount = Number(orderData.dispatchWakeCount || 0);
  const minWakesRaw = Number(config.minOwnDriverWakesBeforeShadowfax);
  const minWakes =
    Number.isFinite(minWakesRaw) && minWakesRaw >= 0 ? minWakesRaw : 3;
  if (wakeCount < minWakes) {
    logDecision({
      orderId: orderRef.id,
      decision: "grace_expired_waiting_min_own_driver_wakes",
      wakeCount,
      minWakes,
      graceSeconds: config.graceSeconds,
      reason: meta.reason || null,
    });
    return { action: "wait", config };
  }

  const hlBaseUrl = credentials.hlBaseUrl || credentials.baseUrl;
  const hlToken = credentials.hlToken || null;
  const hlClientId = credentials.hlClientId || null;
  const hlClientSecret = credentials.hlClientSecret || null;
  const hlClientCode = credentials.hlClientCode || null;
  const reason =
    meta.reason ||
    "no own driver available after " + config.graceSeconds + "s grace period";

  if (!hlBaseUrl || (!hlToken && !(hlClientId && hlClientSecret))) {
    await markNoRiderAvailable(orderRef, orderData, "missing_credentials", {
      tip: "Set SHADOWFAX_HL_BASE_URL and SHADOWFAX_HL_TOKEN (or CLIENT_ID+SECRET)",
      mode: config.shadowfaxMode,
      product: "hyperlocal",
    });
    return { action: "done", result: "no_rider", config };
  }

  const modeCheck = assertModeMatchesBaseUrl(config.shadowfaxMode, hlBaseUrl);
  if (!modeCheck.ok) {
    console.error(
      JSON.stringify({
        msg: "shadowfax_mode_mismatch",
        orderId: orderRef.id,
        reason: modeCheck.reason,
        configMode: config.shadowfaxMode,
        urlMode: modeCheck.urlMode,
        product: "hyperlocal",
      })
    );
    await markNoRiderAvailable(orderRef, orderData, "mode_baseurl_mismatch", {
      reason: modeCheck.reason,
      configMode: config.shadowfaxMode,
      urlMode: modeCheck.urlMode,
      baseUrl: hlBaseUrl,
      product: "hyperlocal",
    });
    return { action: "done", result: "no_rider", config };
  }

  const { runHyperlocalFallback } = require("./hyperlocalFallback");
  const result = await runHyperlocalFallback(orderRef, orderData, {
    baseUrl: hlBaseUrl,
    token: hlToken,
    clientId: hlClientId,
    clientSecret: hlClientSecret,
    clientCode: hlClientCode,
    mode: config.shadowfaxMode,
    reason,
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
  recoverStalePendingOrder,
  markNoRiderAvailable,
  createAdminAlert,
  claimOrderForShadowfax,
  ensureGraceAndCheckExpired,
  claimedAtMs,
  promoteShadowfaxAssigned,
};
