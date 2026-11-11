const admin = require("firebase-admin");
const { createAdminAlert } = require("./adminAlerts");
const {
  PARTNER_ACTIVE,
  PARTNER_PENDING,
  STATUS_NO_RIDER,
} = require("./constants");

/**
 * Remove an order id from every driver's orderRequestData (and inProgress if present),
 * then send a data-only FCM so newer apps can dismiss a stale Accept popup.
 */
async function clearOrderOffersFromDrivers(orderId, orderData = {}) {
  const db = admin.firestore();
  const driverIds = new Set();

  if (orderData.driverID) {
    driverIds.add(String(orderData.driverID));
  }

  try {
    const snap = await db
      .collection("users")
      .where("orderRequestData", "array-contains", orderId)
      .get();
    snap.docs.forEach((doc) => driverIds.add(doc.id));
  } catch (error) {
    console.error(
      "[shadowfax] orderRequestData array-contains query failed:",
      error.message || error
    );
  }

  // Also catch drivers who already moved it into inProgress (late accept race)
  try {
    const snap = await db
      .collection("users")
      .where("inProgressOrderID", "array-contains", orderId)
      .get();
    snap.docs.forEach((doc) => driverIds.add(doc.id));
  } catch (error) {
    console.error(
      "[shadowfax] inProgressOrderID array-contains query failed:",
      error.message || error
    );
  }

  const cleared = [];
  for (const driverId of driverIds) {
    try {
      const ref = db.collection("users").doc(driverId);
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return;
        const data = snap.data() || {};
        const orderRequestData = Array.isArray(data.orderRequestData)
          ? data.orderRequestData.filter((id) => id !== orderId)
          : [];
        const inProgressOrderID = Array.isArray(data.inProgressOrderID)
          ? data.inProgressOrderID.filter((id) => id !== orderId)
          : [];
        tx.update(ref, { orderRequestData, inProgressOrderID });
      });
      cleared.push(driverId);

      const userSnap = await ref.get();
      const token = userSnap.exists && userSnap.data().fcmToken;
      if (token) {
        try {
          // Data-only / silent — no notification title/body
          await admin.messaging().send({
            token: String(token),
            data: {
              orderId: String(orderId),
              action: "order_offer_revoked",
              reason: "shadowfax_assigned",
              click_action: "FLUTTER_NOTIFICATION_CLICK",
            },
            android: { priority: "high" },
            apns: {
              headers: { "apns-priority": "10" },
              payload: { aps: { "content-available": 1 } },
            },
          });
        } catch (fcmError) {
          console.error(
            "[shadowfax] revoke FCM failed for driver",
            driverId,
            fcmError.message || fcmError
          );
        }
      }
    } catch (error) {
      console.error(
        "[shadowfax] clear offer failed for driver",
        driverId,
        error.message || error
      );
    }
  }

  console.log(
    JSON.stringify({
      msg: "shadowfax_cleared_driver_offers",
      orderId,
      clearedDriverIds: cleared,
    })
  );
  return cleared;
}

function restoreStatusAfterLateAccept(orderData) {
  const partner = orderData.deliveryPartner;
  const sf = orderData.shadowfax || {};
  const current = orderData.status;

  // Preserve progress if webhook already moved us forward
  if (
    current === "In Transit" ||
    current === "Order Completed" ||
    current === "Order Cancelled" ||
    current === STATUS_NO_RIDER
  ) {
    return current;
  }

  if (partner === PARTNER_ACTIVE || sf.awb) {
    return "Order Shipped";
  }
  // pending claim — back to waiting state
  return "Order Accepted";
}

/**
 * Driver wrote Accept on a stale popup after Shadowfax claimed the order.
 * Revert order fields, free the driver, notify, alert admin.
 * Sets shadowfax.lateAcceptHandledAt so the revert write does not loop.
 */
async function revertLateDriverAccept(orderRef, beforeData, afterData) {
  const orderId = orderRef.id;
  const sf = afterData.shadowfax || {};

  if (sf.lateAcceptHandledAt) {
    // Already handled — avoid loops on our own revert write
    return { skipped: true, reason: "already_handled" };
  }

  const driverId = afterData.driverID || (beforeData && beforeData.driverID) || null;
  const restoredStatus = restoreStatusAfterLateAccept(afterData);

  await orderRef.set(
    {
      driverID: null,
      driver: admin.firestore.FieldValue.delete(),
      status: restoredStatus,
      // Keep deliveryPartner as-is (shadowfax / shadowfax_pending)
      shadowfax: {
        ...sf,
        lateAcceptHandledAt: admin.firestore.FieldValue.serverTimestamp(),
        lateAcceptDriverId: driverId,
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      },
    },
    { merge: true }
  );

  if (driverId) {
    try {
      const driverRef = admin.firestore().collection("users").doc(String(driverId));
      await admin.firestore().runTransaction(async (tx) => {
        const snap = await tx.get(driverRef);
        if (!snap.exists) return;
        const data = snap.data() || {};
        tx.update(driverRef, {
          orderRequestData: Array.isArray(data.orderRequestData)
            ? data.orderRequestData.filter((id) => id !== orderId)
            : [],
          inProgressOrderID: Array.isArray(data.inProgressOrderID)
            ? data.inProgressOrderID.filter((id) => id !== orderId)
            : [],
        });
      });

      const driverSnap = await driverRef.get();
      const token = driverSnap.exists && driverSnap.data().fcmToken;
      if (token) {
        await admin.messaging().send({
          token: String(token),
          notification: {
            title: "Order already assigned",
            body: "This order was assigned to a delivery partner. You can ignore it.",
          },
          data: {
            orderId: String(orderId),
            action: "order_already_assigned",
            reason: "shadowfax",
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          },
        });
      }
    } catch (error) {
      console.error(
        "[shadowfax] late-accept driver cleanup failed",
        error.message || error
      );
    }
  }

  await createAdminAlert({
    orderId,
    reason: "late_driver_accept_on_shadowfax_order",
    details: {
      driverId,
      previousStatus: afterData.status,
      restoredStatus,
      deliveryPartner: afterData.deliveryPartner,
    },
  });

  console.log(
    JSON.stringify({
      msg: "shadowfax_late_accept_reverted",
      orderId,
      driverId,
      restoredStatus,
    })
  );

  return { skipped: false, driverId, restoredStatus };
}

function isLateDriverAcceptOnPartnerOrder(beforeData, afterData) {
  if (!afterData) return false;
  const partner = afterData.deliveryPartner;
  if (partner !== PARTNER_ACTIVE && partner !== PARTNER_PENDING) return false;
  if (afterData.shadowfax && afterData.shadowfax.lateAcceptHandledAt) return false;

  const driverJustSet =
    !!afterData.driverID &&
    (!beforeData || beforeData.driverID !== afterData.driverID);
  const statusIsAccept =
    afterData.status === "Driver Accepted" ||
    afterData.status === "Driver Pending";

  // Also catch: partner already set, and driver fields appear
  const hasDriverWrite =
    driverJustSet ||
    statusIsAccept ||
    (afterData.driver && (!beforeData || !beforeData.driver));

  return hasDriverWrite;
}

module.exports = {
  clearOrderOffersFromDrivers,
  revertLateDriverAccept,
  isLateDriverAcceptOnPartnerOrder,
  restoreStatusAfterLateAccept,
};
