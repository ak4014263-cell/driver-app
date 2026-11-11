const admin = require("firebase-admin");

async function createAdminAlert({ orderId, reason, details }) {
  const ref = admin.firestore().collection("adminAlerts").doc();
  await ref.set({
    type: "shadowfax",
    orderId: orderId || null,
    reason: reason || "unknown",
    details: details || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    read: false,
  });
  return ref.id;
}

module.exports = { createAdminAlert };
