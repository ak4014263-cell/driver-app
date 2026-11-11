/**
 * Customer / restaurant side-effects that today run from the DRIVER app
 * on Order Completed (see driver/.../deliver_order_controller.dart).
 *
 * For Shadowfax we must run these SERVER-SIDE on webhook "delivered",
 * while SKIPPING all Tangzo-driver wallet / inProgressOrderID logic.
 *
 * Restaurant payout (restaurantVendorWalletSet) already runs at
 * Order Accepted — do NOT re-credit here.
 *
 * Effects replicated here:
 *  1. Customer cashback wallet credit (if order.cashback set at place-order)
 *  2. FCM "driver_completed" / order-delivered notification to customer
 *  3. First-order referral credit to referrer
 *
 * Idempotent via shadowfax.completionEffectsApplied flag.
 */

const admin = require("firebase-admin");
const { createAdminAlert } = require("./adminAlerts");

function num(value, fallback = 0) {
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

async function creditUserWallet(userId, amount, meta) {
  const db = admin.firestore();
  const userRef = db.collection("users").doc(String(userId));
  const walletRef = db.collection("wallet").doc();

  await db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) throw new Error("user-missing:" + userId);
    const user = userSnap.data();
    const current = num(user.wallet_amount);
    tx.update(userRef, { wallet_amount: current + amount });
    tx.set(walletRef, {
      id: walletRef.id,
      amount: amount,
      date: admin.firestore.FieldValue.serverTimestamp(),
      paymentMethod: meta.paymentMethod || "Cashback Amount",
      transactionUser: meta.transactionUser || "user",
      userId: String(userId),
      isTopup: true,
      orderId: meta.orderId || null,
      note: meta.note || "Cashback Amount",
      paymentStatus: "success",
    });
  });
}

async function sendCustomerCompletedNotification(orderData) {
  const token =
    (orderData.author && orderData.author.fcmToken) ||
    orderData.authorFcmToken ||
    null;
  if (!token) {
    console.log("[shadowfax] no customer FCM token for completion notify");
    return;
  }

  // Template key used by driver app: Constant.driverCompleted = "driver_completed"
  // Payload shape unknown for dynamic_notification — send a plain FCM.
  // TODO: load dynamic_notification/driver_completed template like admin does.
  try {
    await admin.messaging().send({
      notification: {
        title: "Order delivered",
        body: "Your order has been delivered. Enjoy your meal!",
      },
      data: {
        orderId: String(orderData.id || ""),
        status: "Order Completed",
        deliveryPartner: "shadowfax",
        click_action: "FLUTTER_NOTIFICATION_CLICK",
      },
      token: String(token),
    });
  } catch (error) {
    console.error(
      "[shadowfax] completion FCM failed:",
      error.message || error
    );
  }
}

async function applyReferralIfFirstOrder(orderData) {
  const authorId =
    orderData.authorID || (orderData.author && orderData.author.id);
  if (!authorId) return;

  const db = admin.firestore();
  const prior = await db
    .collection("restaurant_orders")
    .where("authorID", "==", authorId)
    .where("status", "==", "Order Completed")
    .limit(2)
    .get();

  // If more than this order already completed, not first
  const otherCompleted = prior.docs.filter((d) => d.id !== orderData.id);
  if (otherCompleted.length > 0) return;

  const userSnap = await db.collection("users").doc(String(authorId)).get();
  if (!userSnap.exists) return;
  const user = userSnap.data() || {};
  const referralCode = user.referralCode || user.referral_code;
  // Driver app uses referral by referrer's code stored on user — mirror cautiously
  // TODO: confirm exact referral field names used in updateReferralAmount
  const referredBy = user.referralBy || user.referredBy || user.referral_by;
  if (!referredBy) return;

  let referralAmount = 0;
  try {
    const settings = await db.collection("settings").doc("referral").get();
    if (settings.exists) {
      referralAmount = num(
        settings.data().referralAmount || settings.data().amount
      );
    }
  } catch (_) {
    /* ignore */
  }
  if (referralAmount <= 0) return;

  await creditUserWallet(referredBy, referralAmount, {
    paymentMethod: "Referral Amount",
    note: "Referral Amount",
    orderId: orderData.id,
    transactionUser: "user",
  });
}

/**
 * Run once when Shadowfax marks the order delivered.
 * Skips driver wallet entirely.
 */
async function applyShadowfaxDeliveryEffects(orderRef, orderData) {
  const existing = (orderData && orderData.shadowfax) || {};
  if (existing.completionEffectsApplied === true) {
    console.log(
      "[shadowfax] completion effects already applied for",
      orderRef.id
    );
    return { skipped: true };
  }

  const results = {
    cashback: false,
    referral: false,
    notification: false,
  };

  try {
    const cashback = orderData.cashback;
    const cashbackValue = cashback && num(cashback.cashbackValue);
    const customerId =
      orderData.authorID || (orderData.author && orderData.author.id);
    if (cashback && cashback.id && cashbackValue > 0 && customerId) {
      await creditUserWallet(customerId, cashbackValue, {
        paymentMethod: "Cashback Amount",
        note: "Cashback Amount",
        orderId: orderRef.id,
        transactionUser: "user",
      });
      results.cashback = true;
    }
  } catch (error) {
    console.error("[shadowfax] cashback failed", error.message || error);
    await createAdminAlert({
      orderId: orderRef.id,
      reason: "cashback_failed",
      details: { message: error.message || String(error) },
    });
  }

  try {
    await sendCustomerCompletedNotification({
      ...orderData,
      id: orderRef.id,
    });
    results.notification = true;
  } catch (error) {
    console.error("[shadowfax] notify failed", error.message || error);
  }

  try {
    await applyReferralIfFirstOrder({ ...orderData, id: orderRef.id });
    results.referral = true;
  } catch (error) {
    console.error("[shadowfax] referral failed", error.message || error);
  }

  await orderRef.set(
    {
      shadowfax: {
        ...existing,
        completionEffectsApplied: true,
        completionEffectsAt: admin.firestore.FieldValue.serverTimestamp(),
        completionEffects: results,
      },
    },
    { merge: true }
  );

  // Restaurant payout: already done at Order Accepted — intentionally skipped.
  // Driver wallet / inProgressOrderID: intentionally skipped (no Tangzo driver).

  return results;
}

module.exports = {
  applyShadowfaxDeliveryEffects,
  creditUserWallet,
};
