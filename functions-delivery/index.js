const functions = require("firebase-functions");
const admin = require("firebase-admin");
const { defineSecret, defineString } = require("firebase-functions/params");
const {
  shouldSkipDispatchForPartner,
  isShadowfaxPending,
  maybeShadowfaxAfterNoDriver,
  recoverStalePendingOrder,
  STATUS_NO_RIDER,
} = require("./shadowfax/fallback");
const { getDeliveryConfig } = require("./shadowfax/config");
const { createWebhookHandler } = require("./shadowfax/webhook");
const {
  createRefreshStatusHandler,
  createCancelOrderHandler,
} = require("./shadowfax/callables");
const { createAdminActionHandlers } = require("./shadowfax/adminActions");
const { createAdminHttpHandler } = require("./shadowfax/adminHttp");
const {
  isLateDriverAcceptOnPartnerOrder,
  revertLateDriverAccept,
} = require("./shadowfax/driverOffers");
const { PARTNER_ACTIVE, PARTNER_PENDING } = require("./shadowfax/constants");

if (!admin.apps.length) {
  admin.initializeApp();
}

const firestore = admin.firestore();
const MAX_DISPATCH_ATTEMPTS = 6;

// Non-secret: loaded from functions-delivery/.env or .env.<projectId> on deploy.
// There is no `firebase functions:params:set` — use dotenv files (see .env.example).
/** Hyperlocal Marketplace API host (food). No /api suffix. */
const SHADOWFAX_HL_BASE_URL = defineString("SHADOWFAX_HL_BASE_URL", {
  default: "https://hlbackend.staging.shadowfax.in",
});
/** Merchant client_code shared by Shadowfax for Hyperlocal place-order. */
const SHADOWFAX_HL_CLIENT_CODE = defineString("SHADOWFAX_HL_CLIENT_CODE", {
  default: "",
});

// Secrets — must be bound via runWith({ secrets: [...] }) on every function
// that calls Shadowfax.
const SHADOWFAX_WEBHOOK_SECRET = defineSecret("SHADOWFAX_WEBHOOK_SECRET");
// Shared with Laravel tangzo-admin-web (.env ADMIN_API_SECRET). Never expose to browser.
const ADMIN_API_SECRET = defineSecret("ADMIN_API_SECRET");
// Hyperlocal auth — either Token OR OAuth client_id + client_secret.
const SHADOWFAX_HL_TOKEN = defineSecret("SHADOWFAX_HL_TOKEN");
const SHADOWFAX_HL_CLIENT_ID = defineSecret("SHADOWFAX_HL_CLIENT_ID");
const SHADOWFAX_HL_CLIENT_SECRET = defineSecret("SHADOWFAX_HL_CLIENT_SECRET");

const HL_SECRETS = [
  SHADOWFAX_HL_TOKEN,
  SHADOWFAX_HL_CLIENT_ID,
  SHADOWFAX_HL_CLIENT_SECRET,
];

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function safeSecretValue(secretParam) {
  try {
    const v = secretParam.value();
    if (v == null) return null;
    const s = String(v).trim();
    if (!s || s === "PENDING" || s === "UNSET") return null;
    return s;
  } catch (_) {
    return null;
  }
}

/**
 * Read secrets that are bound on the *current* function only.
 * Never call SHADOWFAX_WEBHOOK_SECRET / ADMIN_API_SECRET here — those are only
 * mounted on webhook / adminApi.
 */
function getShadowfaxCredentials() {
  const hlBaseUrl = SHADOWFAX_HL_BASE_URL.value();
  const hlClientCode = String(SHADOWFAX_HL_CLIENT_CODE.value() || "").trim();
  return {
    baseUrl: hlBaseUrl,
    hlBaseUrl,
    hlToken: safeSecretValue(SHADOWFAX_HL_TOKEN),
    hlClientId: safeSecretValue(SHADOWFAX_HL_CLIENT_ID),
    hlClientSecret: safeSecretValue(SHADOWFAX_HL_CLIENT_SECRET),
    hlClientCode,
    webhookSecret: null,
  };
}

/** Same wake bump used when no own driver is free (keeps legacy retry behaviour). */
async function scheduleDispatchWake(orderRef, orderData, rejectedByDrivers) {
  const wakeCount = Number((orderData && orderData.dispatchWakeCount) || 0);
  if (wakeCount >= 20) {
    console.log("Max dispatch wakes reached for order #" + orderRef.id);
    return false;
  }

  await sleep(30000);
  const latest = await orderRef.get();
  const latestData = latest.data();
  if (
    latestData &&
    (latestData.status === "Order Accepted" || latestData.status === "Driver Rejected") &&
    !latestData.driverID &&
    !shouldSkipDispatchForPartner(latestData) &&
    !isShadowfaxPending(latestData) &&
    latestData.status !== STATUS_NO_RIDER
  ) {
    await orderRef.set(
      {
        status: "Order Accepted",
        driverID: null,
        rejectedByDrivers: rejectedByDrivers || latestData.rejectedByDrivers || [],
        dispatchWakeAt: admin.firestore.FieldValue.serverTimestamp(),
        dispatchWakeCount: wakeCount + 1,
      },
      { merge: true }
    );
    console.log(
      "Scheduled dispatch wake #" + (wakeCount + 1) + " for order #" + orderRef.id
    );
    return true;
  }
  return false;
}

/*
|--------------------------------------------------------------------------
| MAIN ORDER DISPATCH  (deployed name: deliveryDispatch)
|--------------------------------------------------------------------------
| Timeout kept at 540s (max gen1). Worst Shadowfax path after own-driver
| waits: grace wakes (~120s wall via separate invocations) + in-function
| serviceability 3× + create 3× with backoff (~45s) + geocode (~20s) fits
| easily. Raising further is unnecessary; lowering retries would hurt
| reliability more than saving time.
|--------------------------------------------------------------------------
*/
exports.deliveryDispatch = functions
  .runWith({
    timeoutSeconds: 540,
    secrets: [...HL_SECRETS],
  })
  .firestore.document("restaurant_orders/{orderID}")
  .onWrite(async (change, context) => {
    const orderData = change.after.data();
    const beforeData = change.before.data();

    if (beforeData && orderData) {
      const keysChanged = Object.keys(orderData).filter(
        (key) => JSON.stringify(orderData[key]) !== JSON.stringify(beforeData[key])
      );

      // Ignore pure auto-cancel timestamp updates
      if (keysChanged.length === 1 && keysChanged.includes("orderAutoCancelAt")) {
        console.log("Only orderAutoCancelAt changed. Skipping dispatch.");
        return null;
      }

      // Ignore pure wake-field updates that we already handled via assignWaitingOrderToDriver
      // Still allow dispatchWakeAt to re-run dispatch for waiting "Order Accepted" orders.
    }

    if (!orderData) return null;

    // Late Accept race (req 1b): stale driver popup writes Driver Accepted /
    // driverID onto an order already claimed by Shadowfax. Revert before any
    // early-return. lateAcceptHandledAt prevents revert-write loops.
    if (isLateDriverAcceptOnPartnerOrder(beforeData, orderData)) {
      console.log(
        "Order #" +
          change.after.ref.id +
          " late driver accept on Shadowfax order — reverting."
      );
      await revertLateDriverAccept(change.after.ref, beforeData, orderData);
      return null;
    }

    // Ignore our own late-accept revert writes (partner + handled flag, no driver)
    if (
      (orderData.deliveryPartner === PARTNER_ACTIVE ||
        orderData.deliveryPartner === PARTNER_PENDING) &&
      orderData.shadowfax &&
      orderData.shadowfax.lateAcceptHandledAt &&
      !orderData.driverID
    ) {
      return null;
    }

    // Terminal / active Shadowfax — never re-enter own-driver dispatch
    // (webhook status writes to In Transit / Completed must not restart dispatch).
    if (
      shouldSkipDispatchForPartner(orderData) ||
      orderData.status === STATUS_NO_RIDER
    ) {
      console.log(
        "Order #" +
          change.after.ref.id +
          " skipped dispatch (deliveryPartner=" +
          orderData.deliveryPartner +
          ", status=" +
          orderData.status +
          ")."
      );
      return null;
    }

    // Stuck claim recovery (function crash after shadowfax_pending)
    if (isShadowfaxPending(orderData)) {
      console.log(
        "Order #" + change.after.ref.id + " is shadowfax_pending — recovery check."
      );
      const config = await getDeliveryConfig();
      await recoverStalePendingOrder(
        change.after.ref,
        orderData,
        getShadowfaxCredentials(),
        config
      );
      return null;
    }

    if (orderData.status === "Order Cancelled") {
      console.log("Order #" + change.after.ref.id + " was cancelled.");
      return null;
    }

    if (orderData.status === "Order Placed") {
      console.log("Order #" + change.after.ref.id + " waiting for restaurant approval.");
      return null;
    }

    if (orderData.takeAway === true) {
      console.log("Order #" + change.after.ref.id + " is takeaway.");
      return null;
    }

    if (orderData.status === "Order Accepted" || orderData.status === "Driver Rejected") {
      const orderId = change.after.ref.id;
      console.log("Starting driver dispatch for order #" + orderId);

      // Fresh restaurant accept → clear stale Shadowfax grace so we always
      // search own drivers first on this accept cycle (not leftover grace).
      const beforeStatus = beforeData && beforeData.status;
      const isFreshAccept =
        orderData.status === "Order Accepted" &&
        beforeStatus &&
        beforeStatus !== "Order Accepted" &&
        beforeStatus !== "Driver Rejected" &&
        beforeStatus !== "Driver Pending" &&
        !orderData.deliveryPartner &&
        !(orderData.shadowfax && orderData.shadowfax.awb);
      if (isFreshAccept && orderData.shadowfax && orderData.shadowfax.graceStartedAt) {
        console.log(
          "Order #" + orderId + " fresh accept — clearing stale shadowfax graceStartedAt"
        );
        await change.after.ref.set(
          {
            shadowfax: {
              ...(orderData.shadowfax || {}),
              graceStartedAt: admin.firestore.FieldValue.delete(),
              reason: admin.firestore.FieldValue.delete(),
              failureReason: admin.firestore.FieldValue.delete(),
            },
            dispatchWakeCount: 0,
          },
          { merge: true }
        );
        // Re-entry via this write will run dispatch with clean grace.
        return null;
      }

      let rejectedByDrivers = Array.isArray(orderData.rejectedByDrivers)
        ? orderData.rejectedByDrivers.slice()
        : [];

      const driverNearByData = await getDriverNearByData();

      let minimumDepositToRideAccept = 0;
      let orderAcceptRejectDuration = 0;
      let kDistanceRadiusForDispatch = 50;
      let singleOrderReceive = false;

      if (driverNearByData) {
        if (driverNearByData.minimumDepositToRideAccept !== undefined) {
          minimumDepositToRideAccept = parseInt(driverNearByData.minimumDepositToRideAccept);
        }
        if (driverNearByData.driverOrderAcceptRejectDuration !== undefined) {
          orderAcceptRejectDuration = parseInt(driverNearByData.driverOrderAcceptRejectDuration);
        }
        if (driverNearByData.driverRadios !== undefined) {
          kDistanceRadiusForDispatch = parseInt(driverNearByData.driverRadios);
        }
        if (driverNearByData.distanceType === "miles") {
          kDistanceRadiusForDispatch = parseInt(driverNearByData.driverRadios * 1.60934);
        }
        if (driverNearByData.singleOrderReceive !== undefined) {
          singleOrderReceive = driverNearByData.singleOrderReceive === true;
        }
      }

      console.log("singleOrderReceive:", singleOrderReceive);

      if (rejectedByDrivers.length >= MAX_DISPATCH_ATTEMPTS) {
        console.log("Maximum driver attempts reached for order #" + orderId);
        // When Shadowfax fallback is enabled, treat "all drivers rejected" like no driver.
        // When disabled, behaviour stays identical (return null).
        const maxRejectResult = await maybeShadowfaxAfterNoDriver(
          change.after.ref,
          orderData,
          getShadowfaxCredentials(),
          { reason: "max_own_driver_rejects" }
        );
        if (maxRejectResult.action === "legacy") {
          return null;
        }
        if (maxRejectResult.action === "wait") {
          await scheduleDispatchWake(change.after.ref, orderData, rejectedByDrivers);
        }
        return null;
      }

      const vendor = orderData.vendor;
      if (!vendor) {
        console.log("Order #" + orderId + " has no vendor information.");
        return null;
      }

      let zone_id = null;
      if (
        orderData.address &&
        orderData.address.location &&
        orderData.address.location.longitude &&
        orderData.address.location.latitude
      ) {
        zone_id = await getUserZoneId(
          orderData.address.location.longitude,
          orderData.address.location.latitude
        );
        console.log("Order zone:", zone_id);
      }

      const vendorZoneId = vendor.zoneId || null;
      // Restaurant "World Wide" (or empty) → distance-only matching.
      const skipZoneFilter =
        !zone_id ||
        (await isWorldwideZone(zone_id)) ||
        (await isWorldwideZone(vendorZoneId));
      console.log(
        "Zone filter:",
        skipZoneFilter ? "SKIP (worldwide/empty)" : "ENFORCE",
        "orderZone=",
        zone_id,
        "vendorZone=",
        vendorZoneId
      );

      try {
        // Do not filter wallet in the query — wallet_amount is often a string in Flutter
        // and inequality queries then return zero drivers.
        // Also include drivers flagged with legacy `active` if isActive missing.
        const snapshot = await firestore
          .collection("users")
          .where("role", "==", "driver")
          .get();

        const candidates = [];
        const vendorLatLng = toLatLng(vendor.latitude, vendor.longitude);
        if (!vendorLatLng) {
          console.log("Order #" + orderId + " vendor has invalid coordinates.", vendor.latitude, vendor.longitude);
          return null;
        }

        for (const doc of snapshot.docs) {
          const driver = doc.data();
          driver.id = driver.id || doc.id;

          const driverOnline = driver.isActive === true || driver.active === true;
          if (!driverOnline) {
            continue;
          }

          if (driver.vendorID !== undefined && driver.vendorID !== null && driver.vendorID !== "") {
            continue;
          }
          if (!driver.fcmToken) {
            console.log("Skip driver #" + driver.id + ": no fcmToken");
            continue;
          }
          // Empty / World Wide zoneId must NOT block nearby drivers.
          if (!skipZoneFilter && !driverMatchesOrderZoneSync(driver.zoneId, zone_id, vendorZoneId)) {
            // Async worldwide check only when sync match fails.
            if (!(await driverMatchesOrderZone(driver.zoneId, zone_id, vendorZoneId))) {
              console.log(
                "Skip driver #" + driver.id + ": zone mismatch driver=" + driver.zoneId + " order=" + zone_id
              );
              continue;
            }
          }

          const driverLatLng = readLatLng(driver.location);
          if (!driverLatLng) {
            console.log("Skip driver #" + driver.id + ": no/invalid location");
            continue;
          }
          if (rejectedByDrivers.includes(driver.id)) continue;

          const walletAmount = Number(driver.wallet_amount || 0);
          if (!Number.isFinite(walletAmount) || walletAmount < minimumDepositToRideAccept) {
            console.log(
              "Skip driver #" +
                driver.id +
                ": wallet " +
                driver.wallet_amount +
                " < min " +
                minimumDepositToRideAccept
            );
            continue;
          }

          const distance = distanceRadius(
            driverLatLng.lat,
            driverLatLng.lng,
            vendorLatLng.lat,
            vendorLatLng.lng
          );
          if (!Number.isFinite(distance) || distance >= kDistanceRadiusForDispatch) {
            console.log(
              "Skip driver #" +
                driver.id +
                ": distance " +
                distance +
                "km outside radius " +
                kDistanceRadiusForDispatch
            );
            continue;
          }

          if (singleOrderReceive === true) {
            const hasPendingOrder =
              Array.isArray(driver.orderRequestData) && driver.orderRequestData.length > 0;
            const hasActiveOrder =
              Array.isArray(driver.inProgressOrderID) && driver.inProgressOrderID.length > 0;
            if (hasPendingOrder || hasActiveOrder) {
              console.log(
                "Driver #" + driver.id + " is busy. Waiting instead of assigning another order."
              );
              continue;
            }
          }

          candidates.push({ ref: doc.ref, driver, distance });
        }

        candidates.sort((a, b) => a.distance - b.distance);
        console.log(
          "Available eligible drivers:",
          candidates.length,
          candidates.map((c) => c.driver.id + "@" + c.distance.toFixed(2) + "km").join(", ")
        );

        if (candidates.length === 0) {
          console.log(
            "No currently available driver for order #" +
              orderId +
              ". Order will remain waiting for driverBecameAvailable / onOrderCompletedAssign / retry wake."
          );

          // Shadowfax path only when config/delivery.shadowfaxFallbackEnabled === true.
          // Otherwise action === 'legacy' and we keep today's wake loop 100% unchanged.
          const sfResult = await maybeShadowfaxAfterNoDriver(
            change.after.ref,
            orderData,
            getShadowfaxCredentials(),
            { reason: "no_own_driver_available" }
          );

          if (sfResult.action === "done") {
            console.log(
              "Shadowfax fallback finished for order #" +
                orderId +
                " result=" +
                sfResult.result
            );
            return null;
          }

          // action === 'legacy' | 'wait' → existing wake / retry behaviour
          const wakeCount = Number(orderData.dispatchWakeCount || 0);
          if (wakeCount >= 20) {
            console.log("Max dispatch wakes reached for order #" + orderId);
            if (sfResult.action === "wait") {
              // Grace still running but wakes exhausted → force Shadowfax / no-rider now
              const forced = await maybeShadowfaxAfterNoDriver(
                change.after.ref,
                {
                  ...orderData,
                  shadowfax: {
                    ...(orderData.shadowfax || {}),
                    // Ensure grace looks expired on next check
                    graceStartedAt:
                      (orderData.shadowfax && orderData.shadowfax.graceStartedAt) ||
                      admin.firestore.Timestamp.fromMillis(
                        Date.now() - (sfResult.config.graceSeconds + 1) * 1000
                      ),
                  },
                },
                getShadowfaxCredentials(),
                { reason: "no_own_driver_after_max_wakes" }
              );
              console.log(
                "Forced Shadowfax after max wakes for order #" +
                  orderId +
                  " result=" +
                  (forced.result || forced.action)
              );
              return null;
            }
            if (orderData.status !== "Order Accepted") {
              await change.after.ref.set(
                {
                  status: "Order Accepted",
                  driverID: null,
                  rejectedByDrivers: rejectedByDrivers,
                },
                { merge: true }
              );
            }
            return null;
          }

          // Wait then bump dispatchWakeAt so deliveryDispatch runs again for free drivers.
          await sleep(30000);
          const latest = await change.after.ref.get();
          const latestData = latest.data();
          if (
            latestData &&
            (latestData.status === "Order Accepted" || latestData.status === "Driver Rejected") &&
            !latestData.driverID &&
            !shouldSkipDispatchForPartner(latestData) &&
            !isShadowfaxPending(latestData) &&
            latestData.status !== STATUS_NO_RIDER
          ) {
            const wakePayload = {
              status: "Order Accepted",
              driverID: null,
              rejectedByDrivers: rejectedByDrivers,
              dispatchWakeAt: admin.firestore.FieldValue.serverTimestamp(),
              dispatchWakeCount: wakeCount + 1,
            };
            await change.after.ref.set(wakePayload, { merge: true });
            console.log(
              "Scheduled dispatch wake #" + (wakeCount + 1) + " for order #" + orderId
            );
          }
          return null;
        }

        let attempted = rejectedByDrivers.length;

        for (const candidate of candidates) {
          if (attempted >= MAX_DISPATCH_ATTEMPTS) {
            console.log("Maximum attempts reached.");
            break;
          }

          let reserved = false;
          try {
            await firestore.runTransaction(async (tx) => {
              const freshSnap = await tx.get(candidate.ref);
              if (!freshSnap.exists) throw new Error("driver-doc-missing");
              const freshData = freshSnap.data();

              const freshOrderSnap = await tx.get(change.after.ref);
              const freshOrder = freshOrderSnap.exists ? freshOrderSnap.data() : null;
              if (!freshOrder) throw new Error("order-missing");
              if (shouldSkipDispatchForPartner(freshOrder) || freshOrder.deliveryPartner) {
                throw new Error("order-partner-assigned");
              }
              if (
                freshOrder.status !== "Order Accepted" &&
                freshOrder.status !== "Driver Rejected"
              ) {
                throw new Error("order-status-changed");
              }

              if (singleOrderReceive === true) {
                const hasPendingOrder =
                  Array.isArray(freshData.orderRequestData) &&
                  freshData.orderRequestData.length > 0;
                const hasActiveOrder =
                  Array.isArray(freshData.inProgressOrderID) &&
                  freshData.inProgressOrderID.length > 0;
                if (hasPendingOrder || hasActiveOrder) {
                  throw new Error("driver-busy");
                }
              }

              const orderRequestData = Array.isArray(freshData.orderRequestData)
                ? freshData.orderRequestData.slice()
                : [];
              if (!orderRequestData.includes(orderId)) {
                orderRequestData.push(orderId);
              }
              tx.update(candidate.ref, { orderRequestData: orderRequestData });
              tx.set(
                change.after.ref,
                {
                  status: "Driver Pending",
                  driverID: candidate.driver.id,
                },
                { merge: true }
              );
            });
            reserved = true;
          } catch (error) {
            console.log(
              "Could not reserve driver #" + candidate.driver.id + ": " + error.message
            );
            if (error.message === "order-partner-assigned") {
              console.log(
                "Order #" + orderId + " already claimed by delivery partner; stop dispatch."
              );
              return null;
            }
            continue;
          }

          if (!reserved) continue;

          attempted++;
          console.log(
            "Attempt " +
              attempted +
              "/" +
              MAX_DISPATCH_ATTEMPTS +
              " for order #" +
              orderId +
              " to driver #" +
              candidate.driver.id
          );

          const time =
            Math.floor(orderAcceptRejectDuration / 60) +
            ":" +
            (orderAcceptRejectDuration % 60 ? orderAcceptRejectDuration % 60 : "00");

          try {
            await admin.messaging().send({
              notification: {
                title: "New order received",
                body:
                  "You have a new order, please accept the order in " + time + " mins",
              },
              data: {
                orderId: orderId,
                status: "Driver Pending",
                click_action: "FLUTTER_NOTIFICATION_CLICK",
              },
              token: candidate.driver.fcmToken,
            });
          } catch (error) {
            console.log("Notification Error:", error);
          }

          if (orderAcceptRejectDuration > 0) {
            await sleep(orderAcceptRejectDuration * 1000);
          }

          const latestSnap = await change.after.ref.get();
          const latestData = latestSnap.data();
          if (!latestData) return null;

          if (shouldSkipDispatchForPartner(latestData)) {
            console.log(
              "Order #" +
                orderId +
                " moved to delivery partner during offer; releasing driver #" +
                candidate.driver.id
            );
            try {
              const freshDriverSnap = await candidate.ref.get();
              if (freshDriverSnap.exists) {
                const freshDriverData = freshDriverSnap.data();
                if (Array.isArray(freshDriverData.orderRequestData)) {
                  const cleaned = freshDriverData.orderRequestData.filter(
                    (oid) => oid !== orderId
                  );
                  await candidate.ref.update({ orderRequestData: cleaned });
                }
              }
            } catch (error) {
              console.log("Error releasing driver:", error);
            }
            return null;
          }

          if (
            latestData.status === "Driver Accepted" ||
            latestData.status === "Order Shipped"
          ) {
            console.log(
              "Driver #" + candidate.driver.id + " accepted order #" + orderId
            );
            return null;
          }

          console.log(
            "Driver #" +
              candidate.driver.id +
              " rejected/timed out for order #" +
              orderId
          );

          try {
            const freshDriverSnap = await candidate.ref.get();
            if (freshDriverSnap.exists) {
              const freshDriverData = freshDriverSnap.data();
              if (Array.isArray(freshDriverData.orderRequestData)) {
                const cleaned = freshDriverData.orderRequestData.filter(
                  (oid) => oid !== orderId
                );
                await candidate.ref.update({ orderRequestData: cleaned });
              }
            }
          } catch (error) {
            console.log("Error releasing driver:", error);
          }

          if (!rejectedByDrivers.includes(candidate.driver.id)) {
            rejectedByDrivers.push(candidate.driver.id);
          }

          if (rejectedByDrivers.length < MAX_DISPATCH_ATTEMPTS) {
            await change.after.ref.set(
              {
                status: "Order Accepted",
                driverID: null,
                rejectedByDrivers: rejectedByDrivers,
              },
              { merge: true }
            );
          }

          break;
        }

        console.log("Order #" + orderId + " is waiting for driver availability.");
        return null;
      } catch (error) {
        console.log("Dispatch error:", error);
        return null;
      }
    }

    if (orderData.status === "Driver Accepted") {
      try {
        await change.after.ref.set({ status: "Order Shipped" }, { merge: true });
        console.log("Order #" + change.after.ref.id + " was shipped.");
      } catch (error) {
        console.log("Error shipping order:", error);
      }
      return null;
    }

    return null;
  });

/*
|--------------------------------------------------------------------------
| DRIVER BECAME AVAILABLE
|--------------------------------------------------------------------------
| CRITICAL: This must be deployed. Without it, waiting Order Accepted
| orders are never assigned after a driver finishes an active trip.
|--------------------------------------------------------------------------
*/
exports.driverBecameAvailable = functions.firestore
  .document("users/{driverId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    if (!after || after.role !== "driver") return null;
    if (after.isActive !== true) return null;

    const wasBusy =
      (Array.isArray(before.orderRequestData) && before.orderRequestData.length > 0) ||
      (Array.isArray(before.inProgressOrderID) && before.inProgressOrderID.length > 0);

    const isFreeNow =
      (!Array.isArray(after.orderRequestData) || after.orderRequestData.length === 0) &&
      (!Array.isArray(after.inProgressOrderID) || after.inProgressOrderID.length === 0);

    if (!wasBusy || !isFreeNow) return null;

    const driverId = context.params.driverId;
    console.log("Driver #" + driverId + " became available.");

    return assignOldestWaitingOrderToDriver(driverId, after);
  });

/*
|--------------------------------------------------------------------------
| ORDER COMPLETED → assign waiting order to the freed driver
|--------------------------------------------------------------------------
| Backup for race where user-doc clear happens after order status update,
| or if driverBecameAvailable misses the busy→free transition.
|--------------------------------------------------------------------------
*/
exports.onOrderCompletedAssign = functions.firestore
  .document("restaurant_orders/{orderID}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    if (!before || !after) return null;
    if (before.status === after.status) return null;
    if (after.status !== "Order Completed") return null;

    // Shadowfax deliveries have no Tangzo driver to free / re-assign from
    if (shouldSkipDispatchForPartner(after)) {
      console.log(
        "Completed Shadowfax/no-rider order #" +
          context.params.orderID +
          " — skip driver re-assign."
      );
      return null;
    }

    const driverId = after.driverID;
    if (!driverId) {
      console.log("Completed order has no driverID.");
      return null;
    }

    console.log(
      "Order #" +
        context.params.orderID +
        " completed by driver #" +
        driverId +
        ". Waiting briefly then assigning waiting orders."
    );

    // App clears inProgressOrderID after setOrder(Completed). Give it time.
    await sleep(2500);

    const driverSnap = await firestore.collection("users").doc(driverId).get();
    if (!driverSnap.exists) return null;

    const driver = driverSnap.data();
    if (!driver || driver.role !== "driver" || driver.isActive !== true) return null;

    const stillBusy =
      (Array.isArray(driver.orderRequestData) && driver.orderRequestData.length > 0) ||
      (Array.isArray(driver.inProgressOrderID) && driver.inProgressOrderID.length > 0);

    if (stillBusy) {
      console.log(
        "Driver #" + driverId + " still busy after complete; driverBecameAvailable will handle."
      );
      return null;
    }

    return assignOldestWaitingOrderToDriver(driverId, driver);
  });

/*
|--------------------------------------------------------------------------
| Shared: assign oldest eligible waiting order to a free driver
|--------------------------------------------------------------------------
*/
async function assignOldestWaitingOrderToDriver(driverId, driver) {
  if (!driver.fcmToken || !readLatLng(driver.location)) {
    console.log("Driver #" + driverId + " has no FCM/location.");
    return null;
  }

  if (!(driver.isActive === true || driver.active === true)) {
    console.log("Driver #" + driverId + " is not online (isActive/active).");
    return null;
  }

  if (driver.vendorID !== undefined && driver.vendorID !== null && driver.vendorID !== "") {
    return null;
  }

  const driverNearByData = await getDriverNearByData();
  const singleOrderReceive =
    driverNearByData && driverNearByData.singleOrderReceive === true;

  // In multi-order mode dispatch already offers work; still useful as fallback
  // when no free drivers existed at Order Accepted time.
  console.log("singleOrderReceive for assign:", singleOrderReceive === true);

  let kDistanceRadiusForDispatch = 50;
  let minimumDepositToRideAccept = 0;

  if (driverNearByData) {
    if (driverNearByData.driverRadios !== undefined) {
      kDistanceRadiusForDispatch = parseInt(driverNearByData.driverRadios);
    }
    if (driverNearByData.distanceType === "miles") {
      kDistanceRadiusForDispatch = parseInt(driverNearByData.driverRadios * 1.60934);
    }
    if (driverNearByData.minimumDepositToRideAccept !== undefined) {
      minimumDepositToRideAccept = parseInt(driverNearByData.minimumDepositToRideAccept);
    }
  }

  const walletAmount = Number(driver.wallet_amount || 0);
  if (!Number.isFinite(walletAmount) || walletAmount < minimumDepositToRideAccept) {
    console.log(
      "Driver #" + driverId + " wallet below minimum:",
      driver.wallet_amount,
      "<",
      minimumDepositToRideAccept
    );
    return null;
  }

  let waitingOrdersSnap;
  try {
    waitingOrdersSnap = await firestore
      .collection("restaurant_orders")
      .where("status", "==", "Order Accepted")
      .limit(50)
      .get();
  } catch (error) {
    console.log("Waiting orders query failed:", error);
    return null;
  }

  if (waitingOrdersSnap.empty) {
    console.log("No waiting orders.");
    return null;
  }

  const waitingDocs = waitingOrdersSnap.docs.slice().sort((a, b) => {
    const aTime = a.data().createdAt && a.data().createdAt.toMillis
      ? a.data().createdAt.toMillis()
      : 0;
    const bTime = b.data().createdAt && b.data().createdAt.toMillis
      ? b.data().createdAt.toMillis()
      : 0;
    return aTime - bTime;
  });

  for (const orderDoc of waitingDocs) {
    const orderData = orderDoc.data();
    const orderId = orderDoc.id;

    if (orderData.takeAway === true) continue;
    // Never offer Shadowfax / no-rider orders to Tangzo drivers
    if (shouldSkipDispatchForPartner(orderData)) continue;

    const rejectedByDrivers = Array.isArray(orderData.rejectedByDrivers)
      ? orderData.rejectedByDrivers
      : [];
    if (rejectedByDrivers.includes(driverId)) continue;

    const vendor = orderData.vendor;
    if (!vendor) continue;

    let zone_id = null;
    if (
      orderData.address &&
      orderData.address.location &&
      orderData.address.location.longitude &&
      orderData.address.location.latitude
    ) {
      zone_id = await getUserZoneId(
        orderData.address.location.longitude,
        orderData.address.location.latitude
      );
    }

    const vendorZoneId = vendor.zoneId || null;
    const skipZoneFilter =
      !zone_id ||
      (await isWorldwideZone(zone_id)) ||
      (await isWorldwideZone(vendorZoneId));
    if (
      !skipZoneFilter &&
      !(await driverMatchesOrderZone(driver.zoneId, zone_id, vendorZoneId))
    ) {
      continue;
    }

    const vendorLatLng = toLatLng(vendor.latitude, vendor.longitude);
    const driverLatLng = readLatLng(driver.location);
    if (!vendorLatLng || !driverLatLng) continue;

    const distance = distanceRadius(
      driverLatLng.lat,
      driverLatLng.lng,
      vendorLatLng.lat,
      vendorLatLng.lng
    );
    if (!Number.isFinite(distance) || distance >= kDistanceRadiusForDispatch) continue;

    let reserved = false;
    try {
      await firestore.runTransaction(async (tx) => {
        const driverRef = firestore.collection("users").doc(driverId);
        const freshDriverSnap = await tx.get(driverRef);
        if (!freshDriverSnap.exists) throw new Error("driver-doc-missing");

        const freshDriverData = freshDriverSnap.data();
        const stillFree =
          (!Array.isArray(freshDriverData.orderRequestData) ||
            freshDriverData.orderRequestData.length === 0) &&
          (!Array.isArray(freshDriverData.inProgressOrderID) ||
            freshDriverData.inProgressOrderID.length === 0);

        if (!stillFree) throw new Error("driver-no-longer-free");

        const freshOrderSnap = await tx.get(orderDoc.ref);
        const freshOrder = freshOrderSnap.exists ? freshOrderSnap.data() : null;
        if (!freshOrder || freshOrder.status !== "Order Accepted") {
          throw new Error("order-no-longer-pending");
        }
        if (shouldSkipDispatchForPartner(freshOrder) || freshOrder.deliveryPartner) {
          throw new Error("order-partner-assigned");
        }

        tx.update(driverRef, { orderRequestData: [orderId] });
        tx.update(orderDoc.ref, {
          status: "Driver Pending",
          driverID: driverId,
        });
      });
      reserved = true;
    } catch (error) {
      console.log(
        "Could not assign driver #" +
          driverId +
          " to order #" +
          orderId +
          ": " +
          error.message
      );
      continue;
    }

    if (!reserved) continue;

    const orderAcceptRejectDuration =
      driverNearByData &&
      driverNearByData.driverOrderAcceptRejectDuration !== undefined
        ? parseInt(driverNearByData.driverOrderAcceptRejectDuration)
        : 0;

    const time =
      Math.floor(orderAcceptRejectDuration / 60) +
      ":" +
      (orderAcceptRejectDuration % 60 ? orderAcceptRejectDuration % 60 : "00");

    try {
      await admin.messaging().send({
        notification: {
          title: "New order received",
          body: "You have a new order, please accept the order in " + time + " mins",
        },
        data: {
          orderId: orderId,
          status: "Driver Pending",
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
        token: driver.fcmToken,
      });
    } catch (error) {
      console.log("Notification Error:", error);
    }

    console.log(
      "Waiting order #" + orderId + " assigned to newly available driver #" + driverId
    );
    return null;
  }

  console.log("No eligible waiting order found for driver #" + driverId);
  return null;
}

function toLatLng(lat, lng) {
  const parsedLat = Number(lat);
  const parsedLng = Number(lng);
  if (!Number.isFinite(parsedLat) || !Number.isFinite(parsedLng)) return null;
  return { lat: parsedLat, lng: parsedLng };
}

function readLatLng(location) {
  if (!location) return null;
  // GeoPoint, plain map, or Flutter UserLocation JSON
  return toLatLng(
    location.latitude !== undefined ? location.latitude : location._latitude,
    location.longitude !== undefined ? location.longitude : location._longitude
  );
}

const zoneNameCache = new Map();

async function getZoneName(zoneId) {
  if (!zoneId) return "";
  if (zoneNameCache.has(zoneId)) return zoneNameCache.get(zoneId);
  try {
    const snap = await firestore.collection("zone").doc(String(zoneId)).get();
    const name = snap.exists ? String(snap.data().name || "") : "";
    zoneNameCache.set(zoneId, name);
    return name;
  } catch (e) {
    zoneNameCache.set(zoneId, "");
    return "";
  }
}

async function isWorldwideZone(zoneId) {
  if (!zoneId) return true; // empty zone → treat as unrestricted
  const name = (await getZoneName(zoneId)).toLowerCase().replace(/\s+/g, "");
  return name === "worldwide" || name.includes("worldwide");
}

function driverMatchesOrderZoneSync(driverZoneId, orderZoneId, vendorZoneId) {
  const driverZone = driverZoneId || "";
  if (!driverZone) return true;
  if (orderZoneId && driverZone === orderZoneId) return true;
  if (vendorZoneId && driverZone === vendorZoneId) return true;
  return false;
}

async function driverMatchesOrderZone(driverZoneId, orderZoneId, vendorZoneId) {
  if (driverMatchesOrderZoneSync(driverZoneId, orderZoneId, vendorZoneId)) return true;
  const driverZone = driverZoneId || "";
  if (!driverZone) return true;
  if (await isWorldwideZone(driverZone)) return true;
  return false;
}

const distanceRadius = (lat1, lon1, lat2, lon2) => {
  const a = Number(lat1);
  const b = Number(lon1);
  const c = Number(lat2);
  const d = Number(lon2);
  if (![a, b, c, d].every(Number.isFinite)) return Number.NaN;
  if (a === c && b === d) return 0;
  const radlat1 = (Math.PI * a) / 180;
  const radlat2 = (Math.PI * c) / 180;
  const theta = b - d;
  const radtheta = (Math.PI * theta) / 180;
  let dist =
    Math.sin(radlat1) * Math.sin(radlat2) +
    Math.cos(radlat1) * Math.cos(radlat2) * Math.cos(radtheta);
  if (dist > 1) dist = 1;
  dist = Math.acos(dist);
  dist = (dist * 180) / Math.PI;
  dist = dist * 60 * 1.1515;
  dist = dist * 1.60934;
  return dist;
};

async function getDriverNearByData() {
  const snapshot = await firestore.collection("settings").doc("DriverNearBy").get();
  return snapshot.data();
}

async function getUserZoneId(address_lng, address_lat) {
  let zone_id = null;
  const zone_list = [];
  const snapshots = await firestore.collection("zone").where("publish", "==", true).get();
  if (snapshots.docs.length > 0) {
    snapshots.docs.forEach((snapshot) => {
      zone_list.push(snapshot.data());
    });
  }
  if (zone_list.length > 0) {
    for (let i = 0; i < zone_list.length; i++) {
      const zone = zone_list[i];
      const vertices_x = [];
      const vertices_y = [];
      for (let j = 0; j < zone.area.length; j++) {
        const geopoint = zone.area[j];
        vertices_x.push(geopoint.longitude);
        vertices_y.push(geopoint.latitude);
      }
      const points_polygon = vertices_x.length - 1;
      if (is_in_polygon(points_polygon, vertices_x, vertices_y, address_lng, address_lat)) {
        zone_id = zone.id;
        break;
      }
    }
  }
  return zone_id;
}

function is_in_polygon(points_polygon, vertices_x, vertices_y, longitude_x, latitude_y) {
  let i;
  let j;
  let c = false;
  for (i = 0, j = points_polygon; i < points_polygon; j = i++) {
    const point = i;
    if (vertices_y[point] > latitude_y !== vertices_y[j] > latitude_y) {
      if (
        longitude_x <
        ((vertices_x[j] - vertices_x[point]) * (latitude_y - vertices_y[point])) /
          (vertices_y[j] - vertices_y[point]) +
          vertices_x[point]
      ) {
        c = !c;
      }
    }
  }
  return c;
}

/*
|--------------------------------------------------------------------------
| Shadowfax webhook (HTTPS)
| Register in Shadowfax portal:
|   https://<region>-<project>.cloudfunctions.net/shadowfaxWebhook?token=<SHADOWFAX_WEBHOOK_SECRET>
|--------------------------------------------------------------------------
*/
exports.shadowfaxWebhook = functions
  .runWith({
    timeoutSeconds: 60,
    secrets: [SHADOWFAX_WEBHOOK_SECRET],
  })
  .https.onRequest((req, res) => {
    const handler = createWebhookHandler({
      webhookSecret: SHADOWFAX_WEBHOOK_SECRET.value(),
    });
    return handler(req, res);
  });

/*
|--------------------------------------------------------------------------
| Admin callables — never call Shadowfax from the browser
|--------------------------------------------------------------------------
*/
exports.shadowfaxRefreshStatus = functions
  .runWith({
    timeoutSeconds: 60,
    secrets: [...HL_SECRETS],
  })
  .https.onCall(async (data, context) => {
    const handler = createRefreshStatusHandler(getShadowfaxCredentials);
    return handler(data, context);
  });

exports.shadowfaxCancelOrder = functions
  .runWith({
    timeoutSeconds: 60,
    secrets: [...HL_SECRETS],
  })
  .https.onCall(async (data, context) => {
    const handler = createCancelOrderHandler(getShadowfaxCredentials);
    return handler(data, context);
  });

/*
|--------------------------------------------------------------------------
| Recover stuck shadowfax_pending orders every 5 minutes
|--------------------------------------------------------------------------
*/
exports.shadowfaxRecoverPending = functions
  .runWith({
    timeoutSeconds: 300,
    secrets: [...HL_SECRETS],
  })
  .pubsub.schedule("every 5 minutes")
  .onRun(async () => {
    const config = await getDeliveryConfig();
    if (!config.shadowfaxFallbackEnabled) {
      console.log("[shadowfax] recover skipped — feature disabled");
      return null;
    }

    const credentials = getShadowfaxCredentials();
    const snap = await firestore
      .collection("restaurant_orders")
      .where("deliveryPartner", "==", "shadowfax_pending")
      .limit(25)
      .get();

    console.log(
      "[shadowfax] recover scan pending count=",
      snap.size,
      "mode=",
      config.shadowfaxMode
    );

    for (const doc of snap.docs) {
      try {
        await recoverStalePendingOrder(doc.ref, doc.data(), credentials, config);
      } catch (error) {
        console.error(
          "[shadowfax] recover failed for",
          doc.id,
          error.message || error
        );
      }
    }
    return null;
  });

/*
|--------------------------------------------------------------------------
| Admin Shadowfax actions (retry / assign own driver / cancel+refund)
| Callables kept for Firebase-Auth admins; tangzo-admin-web uses HTTP below.
|--------------------------------------------------------------------------
*/
const adminActions = createAdminActionHandlers(getShadowfaxCredentials);

exports.shadowfaxRetry = functions
  .runWith({
    timeoutSeconds: 120,
    secrets: [...HL_SECRETS],
  })
  .https.onCall(adminActions.shadowfaxRetry);

exports.shadowfaxAssignOwnDriver = functions
  .runWith({ timeoutSeconds: 60 })
  .https.onCall(adminActions.shadowfaxAssignOwnDriver);

exports.shadowfaxCancelAndRefund = functions
  .runWith({
    timeoutSeconds: 120,
    secrets: [...HL_SECRETS],
  })
  .https.onCall(adminActions.shadowfaxCancelAndRefund);

exports.shadowfaxListOnlineDrivers = functions
  .runWith({ timeoutSeconds: 60 })
  .https.onCall(adminActions.shadowfaxListOnlineDrivers);

/*
|--------------------------------------------------------------------------
| Admin HTTPS API for Laravel (shared secret — no Firebase Auth in browser)
| POST https://us-central1-<project>.cloudfunctions.net/shadowfaxAdminApi
| Header: X-Admin-Secret: <ADMIN_API_SECRET>
| Body: { action, orderId?, driverId?, reason?, awb?, admin: { uid, email, name } }
|--------------------------------------------------------------------------
*/
exports.shadowfaxAdminApi = functions
  .runWith({
    timeoutSeconds: 120,
    secrets: [ADMIN_API_SECRET, ...HL_SECRETS],
  })
  .https.onRequest((req, res) => {
    const handler = createAdminHttpHandler({
      getCredentials: getShadowfaxCredentials,
      getAdminSecret: () => ADMIN_API_SECRET.value(),
    });
    return handler(req, res);
  });
