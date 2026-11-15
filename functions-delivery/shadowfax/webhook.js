const crypto = require("crypto");
const admin = require("firebase-admin");
const {
  extractSfxOrderId,
  extractHlStatus,
  extractHlRider,
} = require("./hyperlocalClient");
const { mapShadowfaxStatusToOurs } = require("./statusMap");
const { applyShadowfaxDeliveryEffects } = require("./completionEffects");
const { createAdminAlert } = require("./adminAlerts");
const { updateShadowfaxDailyStats } = require("./stats");

function timingSafeEqualString(a, b) {
  const left = Buffer.from(String(a || ""), "utf8");
  const right = Buffer.from(String(b || ""), "utf8");
  if (left.length !== right.length) {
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

  const q = (req.query && (req.query.token || req.query.secret)) || "";
  return String(q).trim();
}

/**
 * Apply a Shadowfax status update onto a restaurant_orders doc.
 * Used by webhook + refresh callable.
 */
async function applyShadowfaxStatusUpdate(
  orderRef,
  orderData,
  { rawStatus, rawPayload, source, rider }
) {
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
      product: "hyperlocal",
      status: rawStatus || existing.status || null,
      lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      lastWebhookRaw: rawPayload || null,
      history: admin.firestore.FieldValue.arrayUnion(historyEntry),
    },
  };

  if (rider) {
    patch.shadowfax.rider = rider;
  }

  if (mapped.ourStatus) {
    const current = orderData.status;
    const terminal =
      current === "Order Completed" || current === "Order Cancelled";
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
    await orderRef.set(
      {
        status: "No Rider Available",
        shadowfax: {
          ...(existing || {}),
          product: "hyperlocal",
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
  const id = String(awb);
  const bySfx = await admin
    .firestore()
    .collection("restaurant_orders")
    .where("shadowfax.sfxOrderId", "==", id)
    .limit(1)
    .get();
  if (!bySfx.empty) return bySfx.docs[0];

  const byAwb = await admin
    .firestore()
    .collection("restaurant_orders")
    .where("shadowfax.awb", "==", id)
    .limit(1)
    .get();
  if (byAwb.empty) return null;
  return byAwb.docs[0];
}

/**
 * HTTPS webhook handler.
 * Auth (prefer header — query tokens appear in access logs):
 *   X-Webhook-Token: <SHADOWFAX_WEBHOOK_SECRET>
 */
function createWebhookHandler({ webhookSecret }) {
  return async (req, res) => {
    if (req.method !== "POST" && req.method !== "GET") {
      res.status(405).send("Method Not Allowed");
      return;
    }

    const provided = extractWebhookToken(req);
    const expected = String(webhookSecret || "");
    if (!expected || !timingSafeEqualString(provided, expected)) {
      console.warn("[shadowfax] webhook auth failed");
      res.status(401).json({ ok: false, error: "unauthorized" });
      return;
    }

    const rawPayload = req.body || {};
    console.log(
      JSON.stringify({
        msg: "shadowfax_webhook_raw",
        method: req.method,
        raw: rawPayload,
      })
    );

    const sfxOrderId =
      extractSfxOrderId(rawPayload) ||
      rawPayload.sfx_order_id ||
      rawPayload.awb_number ||
      rawPayload.awb ||
      (rawPayload.data &&
        (rawPayload.data.sfx_order_id ||
          rawPayload.data.awb_number ||
          rawPayload.data.awb)) ||
      null;

    const rawStatus =
      extractHlStatus(rawPayload) ||
      rawPayload.status ||
      rawPayload.order_status ||
      rawPayload.current_status ||
      null;

    const rider = extractHlRider(rawPayload);

    if (!sfxOrderId) {
      console.warn("[shadowfax] webhook missing sfx_order_id — logged only");
      res.status(200).json({ ok: true, ignored: "missing_sfx_order_id" });
      return;
    }

    try {
      const orderDoc = await findOrderByAwb(sfxOrderId);
      if (!orderDoc) {
        console.warn("[shadowfax] webhook sfx_order_id not found:", sfxOrderId);
        await createAdminAlert({
          orderId: null,
          reason: "webhook_unknown_sfx_order_id",
          details: { sfxOrderId, rawPayload },
        });
        res.status(200).json({ ok: true, ignored: "unknown_sfx_order_id" });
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
      await createAdminAlert({
        orderId: null,
        reason: "webhook_handler_error",
        details: {
          sfxOrderId,
          message: error.message || String(error),
        },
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
