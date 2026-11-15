const admin = require("firebase-admin");
const {
  createHyperlocalClient,
  extractHlRider,
  extractHlStatus,
  extractSfxOrderId,
} = require("./hyperlocalClient");
const { applyShadowfaxStatusUpdate, findOrderByAwb } = require("./webhook");
const { createAdminAlert } = require("./adminAlerts");

async function assertAdmin(context) {
  if (!context.auth || !context.auth.uid) {
    throw new (require("firebase-functions").https.HttpsError)(
      "unauthenticated",
      "Authentication required."
    );
  }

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
  if (role !== "admin" && user.isAdmin !== true && user.admin !== true) {
    throw new (require("firebase-functions").https.HttpsError)(
      "permission-denied",
      "Admin role required."
    );
  }
  return user;
}

function resolveOrderTrackingId(orderData, awbInput) {
  const sf = (orderData && orderData.shadowfax) || {};
  return sf.sfxOrderId || sf.awb || awbInput || null;
}

function createHlClientFromCredentials(credentials) {
  return createHyperlocalClient({
    baseUrl: credentials.hlBaseUrl || credentials.baseUrl,
    token: credentials.hlToken || null,
    clientId: credentials.hlClientId || null,
    clientSecret: credentials.hlClientSecret || null,
  });
}

function createRefreshStatusHandler(credentialsOrGetter) {
  return async (data, context) => {
    await assertAdmin(context);
    const credentials =
      typeof credentialsOrGetter === "function"
        ? credentialsOrGetter()
        : credentialsOrGetter;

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
      const snap = await admin
        .firestore()
        .collection("restaurant_orders")
        .doc(orderId)
        .get();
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
          "Order not found for SFX ID"
        );
      }
    }

    const orderData = orderDoc.data();
    const trackingId = resolveOrderTrackingId(orderData, awbInput);
    if (!trackingId) {
      throw new (require("firebase-functions").https.HttpsError)(
        "failed-precondition",
        "Order has no Shadowfax sfx_order_id"
      );
    }

    const client = createHlClientFromCredentials(credentials);
    const tracked = await client.getOrderStatus(trackingId);
    let rawStatus = tracked.status || extractHlStatus(tracked.raw);
    const rider = tracked.rider || extractHlRider(tracked.raw);
    if (
      !rawStatus &&
      tracked.raw &&
      /success/i.test(String(tracked.raw.message || ""))
    ) {
      rawStatus = "ACCEPTED";
    }

    const terminal =
      orderData.status === "Order Completed" ||
      orderData.status === "Order Cancelled";
    if (
      trackingId &&
      !terminal &&
      (orderData.status === "No Rider Available" ||
        !orderData.deliveryPartner ||
        orderData.deliveryPartner === "shadowfax_pending")
    ) {
      await orderDoc.ref.set(
        {
          deliveryPartner: "shadowfax",
          driverID: null,
          status:
            orderData.status === "No Rider Available"
              ? "Order Shipped"
              : orderData.status,
          shadowfax: {
            ...(orderData.shadowfax || {}),
            sfxOrderId: String(trackingId),
            awb: String(trackingId),
            product: "hyperlocal",
            reason: admin.firestore.FieldValue.delete(),
            failure: admin.firestore.FieldValue.delete(),
            failureReason: admin.firestore.FieldValue.delete(),
            lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
          },
        },
        { merge: true }
      );
      const reloaded = await orderDoc.ref.get();
      if (reloaded.exists) {
        orderDoc = reloaded;
      }
    }

    const freshData = orderDoc.data();
    const mapped = await applyShadowfaxStatusUpdate(orderDoc.ref, freshData, {
      rawStatus,
      rawPayload: tracked.raw,
      source: "refresh_callable",
      rider,
    });

    const after = (await orderDoc.ref.get()).data() || freshData;

    return {
      ok: true,
      orderId: orderDoc.id,
      awb: trackingId,
      sfxOrderId:
        (after.shadowfax && after.shadowfax.sfxOrderId) || trackingId,
      product: "hyperlocal",
      shadowfaxStatus:
        rawStatus || (after.shadowfax && after.shadowfax.status) || null,
      ourStatus: mapped.ourStatus || after.status || null,
      deliveryPartner: after.deliveryPartner || null,
      rider: rider || (after.shadowfax && after.shadowfax.rider) || null,
      statusDisplay: rawStatus || null,
      raw: tracked.raw,
    };
  };
}

function createCancelOrderHandler(credentialsOrGetter) {
  return async (data, context) => {
    await assertAdmin(context);
    const credentials =
      typeof credentialsOrGetter === "function"
        ? credentialsOrGetter()
        : credentialsOrGetter;

    const orderId = data && data.orderId;
    if (!orderId) {
      throw new (require("firebase-functions").https.HttpsError)(
        "invalid-argument",
        "orderId required"
      );
    }

    const snap = await admin
      .firestore()
      .collection("restaurant_orders")
      .doc(orderId)
      .get();
    if (!snap.exists) {
      throw new (require("firebase-functions").https.HttpsError)(
        "not-found",
        "Order not found"
      );
    }
    const orderData = snap.data();
    const trackingId = resolveOrderTrackingId(orderData);
    if (!trackingId) {
      throw new (require("firebase-functions").https.HttpsError)(
        "failed-precondition",
        "Order has no Shadowfax sfx_order_id"
      );
    }

    let raw = null;
    try {
      const client = createHlClientFromCredentials(credentials);
      const result = await client.cancelOrder(trackingId, {
        reason: data.reason || "cancelled_by_admin",
        user: data.user || "Seller",
      });
      raw = result.raw;
    } catch (error) {
      await createAdminAlert({
        orderId,
        reason: "shadowfax_cancel_api_failed",
        details: {
          message: error.message || String(error),
          response: error.response || null,
          product: "hyperlocal",
        },
      });
      throw new (require("firebase-functions").https.HttpsError)(
        "internal",
        "Shadowfax cancel failed. See adminAlerts."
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
      details: { sfxOrderId: trackingId, awb: trackingId, raw },
    });

    return {
      ok: true,
      orderId,
      awb: trackingId,
      sfxOrderId: trackingId,
      raw,
    };
  };
}

module.exports = {
  createRefreshStatusHandler,
  createCancelOrderHandler,
  assertAdmin,
  resolveOrderTrackingId,
  extractSfxOrderId,
};
