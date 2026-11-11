const admin = require("firebase-admin");
const { createShadowfaxClient, extractRider } = require("./shadowfaxClient");
const { applyShadowfaxStatusUpdate, findOrderByAwb } = require("./webhook");
const { createAdminAlert } = require("./adminAlerts");

async function assertAdmin(context) {
  if (!context.auth || !context.auth.uid) {
    throw new (require("firebase-functions").https.HttpsError)(
      "unauthenticated",
      "Authentication required."
    );
  }

  // Trusted Laravel → HTTPS gateway (X-Admin-Secret already verified server-side).
  // Laravel admins are not Firebase Auth users; do not require users/{uid}.role.
  if (context.auth.token && context.auth.token.adminGateway === true) {
    return {
      email: context.auth.token.email || null,
      name: context.auth.token.name || null,
      role: "admin",
      isAdmin: true,
      gateway: "laravel",
    };
  }

  const uid = context.auth.uid;
  const snap = await admin.firestore().collection("users").doc(uid).get();
  if (!snap.exists) {
    throw new (require("firebase-functions").https.HttpsError)(
      "permission-denied",
      "User not found."
    );
  }
  const user = snap.data() || {};
  const role = String(user.role || "").toLowerCase();
  // TODO: confirm admin role values used in this project (admin / Admin / etc.)
  if (role !== "admin" && user.isAdmin !== true && user.admin !== true) {
    throw new (require("firebase-functions").https.HttpsError)(
      "permission-denied",
      "Admin role required."
    );
  }
  return user;
}

function createRefreshStatusHandler({ baseUrl, token }) {
  return async (data, context) => {
    await assertAdmin(context);
    const orderId = data && data.orderId;
    const awbInput = data && data.awb;
    if (!orderId && !awbInput) {
      throw new (require("firebase-functions").https.HttpsError)(
        "invalid-argument",
        "orderId or awb required"
      );
    }

    let orderDoc = null;
    if (orderId) {
      const snap = await admin.firestore().collection("restaurant_orders").doc(orderId).get();
      if (!snap.exists) {
        throw new (require("firebase-functions").https.HttpsError)(
          "not-found",
          "Order not found"
        );
      }
      orderDoc = snap;
    } else {
      orderDoc = await findOrderByAwb(awbInput);
      if (!orderDoc) {
        throw new (require("firebase-functions").https.HttpsError)(
          "not-found",
          "Order not found for AWB"
        );
      }
    }

    const orderData = orderDoc.data();
    const awb = (orderData.shadowfax && orderData.shadowfax.awb) || awbInput;
    if (!awb) {
      throw new (require("firebase-functions").https.HttpsError)(
        "failed-precondition",
        "Order has no Shadowfax AWB"
      );
    }

    const client = createShadowfaxClient({ baseUrl, token });
    const tracked = await client.trackOrder(awb);
    const rider = tracked.rider || extractRider(tracked.raw);

    const mapped = await applyShadowfaxStatusUpdate(orderDoc.ref, orderData, {
      rawStatus: tracked.status,
      rawPayload: tracked.raw,
      source: "refresh_callable",
      rider,
    });

    return {
      ok: true,
      orderId: orderDoc.id,
      awb,
      shadowfaxStatus: tracked.status,
      ourStatus: mapped.ourStatus,
      raw: tracked.raw,
    };
  };
}

function createCancelOrderHandler({ baseUrl, token }) {
  return async (data, context) => {
    await assertAdmin(context);
    const orderId = data && data.orderId;
    if (!orderId) {
      throw new (require("firebase-functions").https.HttpsError)(
        "invalid-argument",
        "orderId required"
      );
    }

    const snap = await admin.firestore().collection("restaurant_orders").doc(orderId).get();
    if (!snap.exists) {
      throw new (require("firebase-functions").https.HttpsError)(
        "not-found",
        "Order not found"
      );
    }
    const orderData = snap.data();
    const awb = orderData.shadowfax && orderData.shadowfax.awb;
    if (!awb) {
      throw new (require("firebase-functions").https.HttpsError)(
        "failed-precondition",
        "Order has no Shadowfax AWB"
      );
    }

    const client = createShadowfaxClient({ baseUrl, token });
    // TODO: confirm cancel endpoint + body with Shadowfax docs
    let raw = null;
    try {
      const result = await client.cancelOrder(awb, data.reason || "cancelled_by_admin");
      raw = result.raw;
    } catch (error) {
      await createAdminAlert({
        orderId,
        reason: "shadowfax_cancel_api_failed",
        details: {
          message: error.message || String(error),
          response: error.response || null,
        },
      });
      throw new (require("firebase-functions").https.HttpsError)(
        "internal",
        "Shadowfax cancel failed (endpoint TODO). See adminAlerts."
      );
    }

    await snap.ref.set(
      {
        status: "Order Cancelled",
        shadowfax: {
          ...(orderData.shadowfax || {}),
          status: "cancelled",
          lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
          cancelRaw: raw,
          history: admin.firestore.FieldValue.arrayUnion({
            status: "cancelled",
            at: new Date().toISOString(),
            source: "cancel_callable",
          }),
        },
      },
      { merge: true }
    );

    await createAdminAlert({
      orderId,
      reason: "shadowfax_cancelled_by_admin",
      details: { awb, raw },
    });

    return { ok: true, orderId, awb, raw };
  };
}

module.exports = {
  createRefreshStatusHandler,
  createCancelOrderHandler,
  assertAdmin,
};
