const admin = require("firebase-admin");

function todayKey(date = new Date()) {
  const y = date.getUTCFullYear();
  const m = String(date.getUTCMonth() + 1).padStart(2, "0");
  const d = String(date.getUTCDate()).padStart(2, "0");
  return y + "-" + m + "-" + d;
}

/**
 * Lightweight daily aggregate for admin summary cards.
 * Doc: stats/shadowfax_YYYY-MM-DD
 */
async function updateShadowfaxDailyStats(orderData, mapped, previousShadowfax) {
  const key = "shadowfax_" + todayKey();
  const ref = admin.firestore().collection("stats").doc(key);
  const prevStatus = previousShadowfax && previousShadowfax.status;
  const nextStatus = mapped && mapped.ourStatus;

  const inc = {};
  // Count delivered transitions
  if (mapped && mapped.isDelivered && previousShadowfax && !previousShadowfax.completionEffectsApplied) {
    inc.delivered = admin.firestore.FieldValue.increment(1);
  }
  if (mapped && mapped.isTerminalCancel) {
    inc.failedOrCancelled = admin.firestore.FieldValue.increment(1);
  }
  if (nextStatus === "In Transit" || nextStatus === "Order Shipped") {
    inc.inProgressTouches = admin.firestore.FieldValue.increment(1);
  }

  // COD collected approximation on delivered
  if (mapped && mapped.isDelivered) {
    const sf = orderData.shadowfax || previousShadowfax || {};
    if (sf.paymentMode === "cod" && sf.codAmount) {
      inc.codCollected = admin.firestore.FieldValue.increment(Number(sf.codAmount) || 0);
    }
  }

  if (!Object.keys(inc).length) {
    await ref.set(
      {
        date: todayKey(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    return;
  }

  await ref.set(
    {
      ...inc,
      date: todayKey(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      lastPrevStatus: prevStatus || null,
      lastOurStatus: nextStatus || null,
    },
    { merge: true }
  );
}

async function incrementShadowfaxCreatedStat(orderData) {
  const key = "shadowfax_" + todayKey();
  const ref = admin.firestore().collection("stats").doc(key);
  const sf = (orderData && orderData.shadowfax) || {};
  await ref.set(
    {
      date: todayKey(),
      created: admin.firestore.FieldValue.increment(1),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      mode: sf.mode || null,
    },
    { merge: true }
  );
}

module.exports = {
  todayKey,
  updateShadowfaxDailyStats,
  incrementShadowfaxCreatedStat,
};
