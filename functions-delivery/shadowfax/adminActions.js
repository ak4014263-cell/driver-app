const admin = require("firebase-admin");
const { assertAdmin, resolveOrderTrackingId } = require("./callables");
const { createAdminAlert } = require("./adminAlerts");
const { runHyperlocalFallback } = require("./hyperlocalFallback");
const { getDeliveryConfig } = require("./config");
const { assertModeMatchesBaseUrl } = require("./modeGuard");
const { createHyperlocalClient } = require("./hyperlocalClient");
const { computeOrderPayable } = require("./orderAmount");
const { clearOrderOffersFromDrivers } = require("./driverOffers");

async function logAdminAction(orderId, adminUid, action, details) {
  const ref = admin
    .firestore()
    .collection("restaurant_orders")
    .doc(String(orderId))
    .collection("adminActions")
    .doc();
  await ref.set({
    id: ref.id,
    action,
    adminUid: adminUid || null,
    details: details || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return ref.id;
}

function num(v, fallback = 0) {
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
}

async function adjustWallet(userId, delta, meta) {
  const db = admin.firestore();
  const userRef = db.collection("users").doc(String(userId));
  const walletRef = db.collection("wallet").doc();
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    if (!snap.exists) throw new Error("user-missing:" + userId);
    const current = num(snap.data().wallet_amount);
    tx.update(userRef, { wallet_amount: current + delta });
    tx.set(walletRef, {
      id: walletRef.id,
      amount: Math.abs(delta),
      date: admin.firestore.FieldValue.serverTimestamp(),
      paymentMethod: meta.paymentMethod || "Wallet",
      transactionUser: meta.transactionUser || "user",
      userId: String(userId),
      isTopup: delta >= 0,
      orderId: meta.orderId || null,
      note: meta.note || "",
      paymentStatus: "success",
    });
  });
}

/**
 * Mirror admin getRefund / restaurant cancel:
 * - reverse vendor credit (approx via order amount)
 * - credit customer wallet if not COD
 * - clear any Tangzo driver arrays
 * - set Order Cancelled
 * No Razorpay refund API exists in this project.
 */
async function cancelAndRefundOrder(orderRef, orderData, { adminUid, reason }) {
  const orderId = orderRef.id;
  const amounts = computeOrderPayable(orderData);
  const refundAmount = amounts.productValue;
  const paymentMethod = String(orderData.payment_method || "").toLowerCase();
  const vendorId = orderData.vendorID || (orderData.vendor && orderData.vendor.id);
  const customerId = orderData.authorID || (orderData.author && orderData.author.id);

  // Cancel Shadowfax AWB first if present
  // (caller may pass client — handled outside)

  if (vendorId) {
    try {
      await adjustWallet(vendorId, -refundAmount, {
        orderId,
        transactionUser: "vendor",
        note: "Order credit reversed on cancel",
        paymentMethod: "Order Cancel",
      });
    } catch (error) {
      console.error("[shadowfax] vendor reverse failed", error.message || error);
    }
  }

  if (customerId && paymentMethod !== "cod") {
    try {
      await adjustWallet(customerId, refundAmount, {
        orderId,
        transactionUser: "user",
        note: "Order amount refunded",
        paymentMethod: "Order Refund",
      });
    } catch (error) {
      console.error("[shadowfax] customer refund failed", error.message || error);
      throw error;
    }
  }

  if (orderData.driverID) {
    await clearOrderOffersFromDrivers(orderId, orderData);
  }

  await orderRef.set(
    {
      status: "Order Cancelled",
      driverID: null,
      driver: admin.firestore.FieldValue.delete(),
      deliveryPartner: null,
      shadowfax: {
        ...(orderData.shadowfax || {}),
        status: "cancelled_by_admin",
        failureReason: reason || "admin_cancel_refund",
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      },
    },
    { merge: true }
  );

  await logAdminAction(orderId, adminUid, "cancel_and_refund", {
    refundAmount,
    paymentMethod,
    vendorId: vendorId || null,
    customerId: customerId || null,
  });

  // Notify customer if possible
  const token = orderData.author && orderData.author.fcmToken;
  if (token) {
    try {
      await admin.messaging().send({
        token: String(token),
        notification: {
          title: "Order cancelled",
          body: "Your order was cancelled. Any refund will appear in your wallet.",
        },
        data: {
          orderId: String(orderId),
          status: "Order Cancelled",
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
      });
    } catch (_) {
      /* ignore */
    }
  }

  return { refundAmount, paymentMethod };
}

function createAdminActionHandlers(getCredentials) {
  const HttpsError = require("firebase-functions").https.HttpsError;

  async function shadowfaxRetry(data, context) {
    const adminUser = await assertAdmin(context);
    const orderId = data && data.orderId;
    if (!orderId) throw new HttpsError("invalid-argument", "orderId required");

    const orderRef = admin.firestore().collection("restaurant_orders").doc(orderId);
    const snap = await orderRef.get();
    if (!snap.exists) throw new HttpsError("not-found", "Order not found");
    let orderData = snap.data();

    const credentials = getCredentials();
    const config = await getDeliveryConfig();
    const baseUrl = credentials.hlBaseUrl || credentials.baseUrl;
    const modeCheck = assertModeMatchesBaseUrl(config.shadowfaxMode, baseUrl);
    if (!modeCheck.ok) {
      throw new HttpsError("failed-precondition", modeCheck.reason);
    }

    // Reset to eligible state for claim
    await orderRef.set(
      {
        status: "Order Accepted",
        driverID: null,
        deliveryPartner: null,
        dispatchWakeCount: 0,
        shadowfax: {
          ...(orderData.shadowfax || {}),
          awb: admin.firestore.FieldValue.delete(),
          sfxOrderId: admin.firestore.FieldValue.delete(),
          failure: admin.firestore.FieldValue.delete(),
          failureReason: admin.firestore.FieldValue.delete(),
          recoveryAttempted: admin.firestore.FieldValue.delete(),
          recoveryInProgress: false,
          reason: "admin_retry_shadowfax",
          mode: config.shadowfaxMode,
          product: "hyperlocal",
          graceStartedAt: admin.firestore.Timestamp.fromMillis(Date.now() - 999999),
          lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );

    orderData = (await orderRef.get()).data();
    const result = await runHyperlocalFallback(orderRef, orderData, {
      baseUrl,
      token: credentials.hlToken || null,
      clientId: credentials.hlClientId || null,
      clientSecret: credentials.hlClientSecret || null,
      clientCode: credentials.hlClientCode || null,
      mode: config.shadowfaxMode,
      reason: "admin_retry_shadowfax",
    });

    await logAdminAction(orderId, context.auth.uid, "retry_shadowfax", {
      result,
      product: "hyperlocal",
      adminEmail: adminUser.email || null,
    });

    return { ok: true, result, product: "hyperlocal" };
  }

  async function shadowfaxAssignOwnDriver(data, context) {
    const adminUser = await assertAdmin(context);
    const orderId = data && data.orderId;
    const driverId = data && data.driverId;
    if (!orderId || !driverId) {
      throw new HttpsError("invalid-argument", "orderId and driverId required");
    }

    const db = admin.firestore();
    const orderRef = db.collection("restaurant_orders").doc(orderId);
    const driverRef = db.collection("users").doc(driverId);

    await db.runTransaction(async (tx) => {
      const orderSnap = await tx.get(orderRef);
      const driverSnap = await tx.get(driverRef);
      if (!orderSnap.exists) throw new HttpsError("not-found", "Order not found");
      if (!driverSnap.exists) throw new HttpsError("not-found", "Driver not found");

      const order = orderSnap.data();
      const driver = driverSnap.data();
      if (driver.role !== "driver") {
        throw new HttpsError("failed-precondition", "User is not a driver");
      }

      const orderRequestData = Array.isArray(driver.orderRequestData)
        ? driver.orderRequestData.slice()
        : [];
      if (!orderRequestData.includes(orderId)) orderRequestData.push(orderId);

      tx.update(driverRef, { orderRequestData });
      tx.set(
        orderRef,
        {
          status: "Driver Pending",
          driverID: driverId,
          deliveryPartner: null,
          shadowfax: {
            ...(order.shadowfax || {}),
            clearedByAdmin: true,
            clearedReason: "assign_own_driver",
            awb: admin.firestore.FieldValue.delete(),
            sfxOrderId: admin.firestore.FieldValue.delete(),
            lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
          },
        },
        { merge: true }
      );
    });

    const driverSnap = await driverRef.get();
    const token = driverSnap.exists && driverSnap.data().fcmToken;
    if (token) {
      try {
        await admin.messaging().send({
          token: String(token),
          notification: {
            title: "New order received",
            body: "You have a new order assigned by admin",
          },
          data: {
            orderId: String(orderId),
            status: "Driver Pending",
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          },
        });
      } catch (_) {
        /* ignore */
      }
    }

    await logAdminAction(orderId, context.auth.uid, "assign_own_driver", {
      driverId,
      adminEmail: adminUser.email || null,
    });

    return { ok: true, orderId, driverId };
  }

  async function shadowfaxCancelAndRefund(data, context) {
    const adminUser = await assertAdmin(context);
    const orderId = data && data.orderId;
    if (!orderId) throw new HttpsError("invalid-argument", "orderId required");

    const orderRef = admin.firestore().collection("restaurant_orders").doc(orderId);
    const snap = await orderRef.get();
    if (!snap.exists) throw new HttpsError("not-found", "Order not found");
    const orderData = snap.data();

    const credentials = getCredentials();
    const trackingId = resolveOrderTrackingId(orderData);
    if (trackingId) {
      try {
        const client = createHyperlocalClient({
          baseUrl: credentials.hlBaseUrl || credentials.baseUrl,
          token: credentials.hlToken || null,
          clientId: credentials.hlClientId || null,
          clientSecret: credentials.hlClientSecret || null,
        });
        await client.cancelOrder(trackingId, {
          reason: data.reason || "cancelled_by_admin",
          user: "Seller",
        });
      } catch (error) {
        await createAdminAlert({
          orderId,
          reason: "shadowfax_cancel_before_refund_failed",
          details: {
            message: error.message || String(error),
            sfxOrderId: trackingId,
            product: "hyperlocal",
          },
        });
        // Continue with local cancel/refund — admin may resolve manually
      }
    }

    const result = await cancelAndRefundOrder(orderRef, orderData, {
      adminUid: context.auth.uid,
      reason: data.reason || "admin_cancel_refund",
    });

    await createAdminAlert({
      orderId,
      reason: "admin_cancel_refund",
      details: { ...result, adminUid: context.auth.uid },
    });

    return { ok: true, ...result };
  }

  async function shadowfaxListOnlineDrivers(data, context) {
    await assertAdmin(context);
    const snap = await admin
      .firestore()
      .collection("users")
      .where("role", "==", "driver")
      .get();

    const drivers = [];
    for (const doc of snap.docs) {
      const d = doc.data();
      const online = d.isActive === true || d.active === true;
      if (!online) continue;
      if (d.vendorID) continue;
      const busy =
        (Array.isArray(d.orderRequestData) && d.orderRequestData.length > 0) ||
        (Array.isArray(d.inProgressOrderID) && d.inProgressOrderID.length > 0);
      drivers.push({
        id: doc.id,
        firstName: d.firstName || "",
        lastName: d.lastName || "",
        phoneNumber: d.phoneNumber || "",
        busy,
        wallet_amount: d.wallet_amount || 0,
        zoneId: d.zoneId || null,
      });
    }
    return { ok: true, drivers };
  }

  return {
    shadowfaxRetry,
    shadowfaxAssignOwnDriver,
    shadowfaxCancelAndRefund,
    shadowfaxListOnlineDrivers,
  };
}

module.exports = {
  createAdminActionHandlers,
  logAdminAction,
  cancelAndRefundOrder,
};
