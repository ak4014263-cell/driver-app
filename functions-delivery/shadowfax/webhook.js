const crypto = require("crypto");
const admin = require("firebase-admin");
const {
  extractAwb,
  extractTrackStatus,
  extractRider,
} = require("./shadowfaxClient");
const { mapShadowfaxStatusToOurs } = require("./statusMap");
const { applyShadowfaxDeliveryEffects } = require("./completionEffects");
const { createAdminAlert } = require("./adminAlerts");
const { updateShadowfaxDailyStats } = require("./stats");

function timingSafeEqualString(a, b) {
  const left = Buffer.from(String(a || ""), "utf8");
  const right = Buffer.from(String(b || ""), "utf8");
  if (left.length !== right.length) {
    // Still do a compare against itself to keep timing flatter
    crypto.timingSafeEqual(left, left);
    return false;
  }
  return crypto.timingSafeEqual(left, right);
}

function extractWebhookToken(req) {
  const headerToken =
    req.get("x-webhook-token") ||
    req.get("X-Webhook-Token") ||
    req.get("x-shadowfax-secret") ||
    req.get("x-webhook-secret") ||
    "";
  if (headerToken) return String(headerToken).replace(/^Bearer\s+/i, "").trim();

  const auth = req.get("authorization") || "";
  if (auth) return String(auth).replace(/^Bearer\s+/i, "").trim();

  // Query still accepted for portal convenience, but prefer header (query appears in logs)
  const q = (req.query && (req.query.token || req.query.secret)) || "";
  return String(q).trim();
}

/**
 * Apply a Shadowfax status update onto a restaurant_orders doc.
 * Used by webhook + refresh callable.
 */
async function applyShadowfaxStatusUpdate(orderRef, orderData, {
  rawStatus,
  rawPayload,
  source,
  rider,
}) {
  const existing = orderData.shadowfax || {};
  const mapped = mapShadowfaxStatusToOurs(rawStatus);
  const historyEntry = {
    status: rawStatus || null,
    ourStatus: mapped.ourStatus,
    at: new Date().toISOString(),
    source: source || "webhook",
  };

  const patch = {
    shadowfax: {
      ...existing,
      status: rawStatus || existing.status || null,
      lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      lastWebhookRaw: rawPayload || null,
      history: admin.firestore.FieldValue.arrayUnion(historyEntry),
    },
  };

  if (rider) {
    patch.shadowfax.rider = rider;
  }

  // Only move our status forward when mapping is known; never restart dispatch
  // (deliveryPartner stays 'shadowfax' → deliveryDispatch early-returns).
  if (mapped.ourStatus) {
    const current = orderData.status;
    const terminal = current === "Order Completed" || current === "Order Cancelled";
    if (!terminal) {
      patch.status = mapped.ourStatus;
    }
  }

  await orderRef.set(patch, { merge: true });

  try {
    await updateShadowfaxDailyStats(orderData, mapped, existing);
  } catch (error) {
    console.error("[shadowfax] stats update failed", error.message || error);
  }

  if (mapped.isDelivered) {
    const fresh = (await orderRef.get()).data() || orderData;
    await applyShadowfaxDeliveryEffects(orderRef, {
      ...fresh,
      id: orderRef.id,
    });
  }

  if (mapped.isTerminalCancel) {
    // Move to No Rider Available (admin-action). Do NOT Order Cancelled / refund.
    await orderRef.set(
      {
        status: "No Rider Available",
        shadowfax: {
          ...(existing || {}),
          status: rawStatus || existing.status || "cancelled",
          failureReason: rawStatus || "shadowfax_cancelled_or_rto",
          lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
    await createAdminAlert({
      orderId: orderRef.id,
      reason: "shadowfax_cancelled_or_rto",
      details: { rawStatus, rawPayload, failureReason: rawStatus },
    });
  }

  return mapped;
}

async function findOrderByAwb(awb) {
  const snap = await admin
    .firestore()
    .collection("restaurant_orders")
    .where("shadowfax.awb", "==", String(awb))
    .limit(1)
    .get();
  if (snap.empty) return null;
  return snap.docs[0];
}

/**
 * HTTPS webhook handler.
 * Auth (prefer header — query tokens appear in access logs):
 *   X-Webhook-Token: <SHADOWFAX_WEBHOOK_SECRET>
 *   also accepts ?token= for portal convenience
 * TODO: replace with Shadowfax's official verification method when documented.
 */
function createWebhookHandler({ webhookSecret }) {
  return async (req, res) => {
    // Always ack quickly after auth — Shadowfax may retry on slow responses
    if (req.method !== "POST" && req.method !== "GET") {
      res.status(405).send("Method Not Allowed");
      return;
    }

    const provided = extractWebhookToken(req);
    const expected = String(webhookSecret || "");
    if (!expected || !timingSafeEqualString(provided, expected)) {
      // Never log token or full URL (query may contain secret)
      console.warn("[shadowfax] webhook auth failed");
      res.status(401).json({ ok: false, error: "unauthorized" });
      return;
    }

    const rawPayload = req.body || {};
    console.log(
      JSON.stringify({
        msg: "shadowfax_webhook_raw",
        method: req.method,
        // Intentionally omit URL / query / headers (may contain secrets)
        raw: rawPayload,
      })
    );

    // Defensive field extraction — TODO: confirm official webhook schema
    const awb =
      extractAwb(rawPayload) ||
      rawPayload.awb_number ||
      rawPayload.awb ||
      (rawPayload.data && (rawPayload.data.awb_number || rawPayload.data.awb)) ||
      null;

    const rawStatus =
      extractTrackStatus(rawPayload) ||
      rawPayload.status ||
      rawPayload.order_status ||
      rawPayload.current_status ||
      null;

    const rider = extractRider(rawPayload);

    if (!awb) {
      console.warn("[shadowfax] webhook missing awb — logged only");
      res.status(200).json({ ok: true, ignored: "missing_awb" });
      return;
    }

    try {
      const orderDoc = await findOrderByAwb(awb);
      if (!orderDoc) {
        console.warn("[shadowfax] webhook awb not found:", awb);
        await createAdminAlert({
          orderId: null,
          reason: "webhook_unknown_awb",
          details: { awb, rawPayload },
        });
        res.status(200).json({ ok: true, ignored: "unknown_awb" });
        return;
      }

      await applyShadowfaxStatusUpdate(orderDoc.ref, orderDoc.data(), {
        rawStatus,
        rawPayload,
        source: "webhook",
        rider,
      });

      res.status(200).json({ ok: true, orderId: orderDoc.id });
    } catch (error) {
      console.error("[shadowfax] webhook handler error", error);
      // Still 200 to avoid endless retries if our bug — alert admin instead
      await createAdminAlert({
        orderId: null,
        reason: "webhook_handler_error",
        details: { awb, message: error.message || String(error) },
      });
      res.status(200).json({ ok: false, error: "handler_error" });
    }
  };
}

module.exports = {
  createWebhookHandler,
  applyShadowfaxStatusUpdate,
  findOrderByAwb,
};
