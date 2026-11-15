/**
 * Own-driver exhausted → Shadowfax Hyperlocal Marketplace create flow.
 */
const admin = require("firebase-admin");
const { createHyperlocalClient } = require("./hyperlocalClient");
const { computeOrderPayable } = require("./orderAmount");
const { buildAddressText } = require("./addressUtils");
const { incrementShadowfaxCreatedStat } = require("./stats");
const { clearOrderOffersFromDrivers } = require("./driverOffers");
const { PARTNER_ACTIVE } = require("./constants");

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function logDecision(payload) {
  console.log(JSON.stringify({ msg: "shadowfax_decision", ...payload }));
}

async function withRetries(fn, { attempts = 3, label = "hl" } = {}) {
  let lastError = null;
  for (let i = 1; i <= attempts; i++) {
    try {
      return await fn(i);
    } catch (error) {
      lastError = error;
      console.error(
        "[shadowfax-hl] " + label + " attempt " + i + "/" + attempts + " failed:",
        error.message || error
      );
      if (i < attempts) await sleep(1000 * Math.pow(2, i - 1));
    }
  }
  throw lastError;
}

function clip(value, max, fallback) {
  const s = String(value == null ? "" : value).trim();
  if (!s) return fallback;
  return s.length > max ? s.slice(0, max).trim() : s;
}

const KNOWN_CITY_RE =
  /\b(New Delhi|Delhi|Mumbai|Bangalore|Bengaluru|Hyderabad|Chennai|Kolkata|Pune|Surat|Noida|Gurgaon|Gurugram|Jaipur|Ahmedabad|Lucknow|Kanpur|Indore|Bhopal|Patna|Ranchi|Chandigarh|Ghaziabad|Faridabad|Meerut|Vadodara|Rajkot|Nagpur|Coimbatore|Kochi|Thiruvananthapuram|Mysore|Mysuru)\b/i;

function looksLikeHouseOrStreet(value) {
  const s = String(value || "").trim();
  if (!s) return true;
  if (/^\d/.test(s)) return true;
  if (/\d+\s*\/\s*\d+/.test(s)) return true;
  if (/^[0-9\-\/.\s]+$/.test(s)) return true;
  return false;
}

function shortCity(...candidates) {
  for (const raw of candidates) {
    if (raw == null || String(raw).trim() === "") continue;
    const match = String(raw).match(KNOWN_CITY_RE);
    if (match) return clip(match[1], 50, "Unknown");
  }
  for (const raw of candidates) {
    if (raw == null || String(raw).trim() === "") continue;
    const text = String(raw).trim();
    const parts = text.split(",").map((p) => p.trim()).filter(Boolean);
    for (const part of parts) {
      if (looksLikeHouseOrStreet(part)) continue;
      if (
        /^(India|IN|Division|Gujarat|Uttar Pradesh|Maharashtra|Karnataka|Tamil Nadu|Delhi Division)$/i.test(
          part
        )
      ) {
        continue;
      }
      if (/^\d{6}$/.test(part)) continue;
      const cleaned = part.replace(/\s+/g, " ").trim();
      if (cleaned.length >= 3) return clip(cleaned, 50, "Unknown");
    }
  }
  return "Unknown";
}

function digitsContact(value) {
  const d = String(value || "").replace(/[^\d+]/g, "");
  if (!d) return "9999999999";
  return clip(d, 14, "9999999999");
}

function readLatLng(location) {
  if (!location) return null;
  const lat =
    location.latitude !== undefined ? location.latitude : location._latitude;
  const lng =
    location.longitude !== undefined ? location.longitude : location._longitude;
  const parsedLat = Number(lat);
  const parsedLng = Number(lng);
  if (!Number.isFinite(parsedLat) || !Number.isFinite(parsedLng)) return null;
  return { lat: parsedLat, lng: parsedLng };
}

function resolveCoords(orderData) {
  const vendor = orderData.vendor || {};
  const address = orderData.address || {};
  const pickup =
    readLatLng({
      latitude: vendor.latitude,
      longitude: vendor.longitude,
    }) || readLatLng(vendor.location);
  const drop = readLatLng(address.location);
  return { pickup, drop, vendor, address };
}

function hasExistingHlOrder(orderData) {
  const sf = (orderData && orderData.shadowfax) || {};
  return !!(sf.sfxOrderId || sf.awb);
}

function buildHyperlocalPayload(orderId, orderData, amounts, coords, clientCode) {
  const { pickup, drop, vendor, address } = coords;
  const author = orderData.author || {};
  const products = Array.isArray(orderData.products) ? orderData.products : [];

  const customerName = clip(
    [author.firstName, author.lastName].filter(Boolean).join(" ").trim() ||
      "Customer",
    100,
    "Customer"
  );
  const pickupName = clip(
    vendor.title || vendor.authorName || "Restaurant",
    100,
    "Restaurant"
  );
  const dropAddress = clip(
    buildAddressText([address.address, address.locality, address.landmark]) ||
      "Customer address",
    250,
    "Customer address"
  );
  const pickupAddress = clip(
    (typeof vendor.location === "string" ? vendor.location : null) ||
      dropAddress ||
      "Restaurant address",
    250,
    "Restaurant address"
  );
  const city = shortCity(
    address.city,
    address.locality,
    vendor.city,
    "Unknown"
  );

  const orderItems = products.map((p, index) => {
    const price =
      Number(p.discountPrice) > 0 ? Number(p.discountPrice) : Number(p.price || 0);
    return {
      id: String(p.id || index + 1),
      name: clip(p.name || "Item " + (index + 1), 100, "Item"),
      price:
        Number.isFinite(price) && price > 0 ? price : amounts.productValue || 1,
      quantity: Number(p.quantity) > 0 ? Number(p.quantity) : 1,
    };
  });
  if (!orderItems.length) {
    orderItems.push({
      id: "1",
      name: "Food order",
      price: amounts.productValue || 1,
      quantity: 1,
    });
  }

  const paid = amounts.paymentMode === "cod" ? "false" : "true";
  const tip = Number(orderData.tip_amount) || 0;

  const payload = {
    client_code: String(clientCode),
    order_details: {
      order_value: amounts.productValue,
      paid,
      client_order_id: String(orderId),
      rain_flag: false,
    },
    pickup_details: {
      city,
      name: pickupName,
      address: pickupAddress,
      contact_number: digitsContact(vendor.phonenumber),
      latitude: pickup.lat,
      longitude: pickup.lng,
    },
    drop_details: {
      city,
      name: customerName,
      address: dropAddress,
      contact_number: digitsContact(author.phoneNumber),
      latitude: drop.lat,
      longitude: drop.lng,
    },
    order_items: orderItems,
  };

  if (tip > 0) {
    payload.has_tip = true;
    payload.tip_amount = tip;
  }

  return payload;
}

/**
 * @returns {"shadowfax"|"skipped"|"no_rider"}
 */
async function runHyperlocalFallback(
  orderRef,
  orderData,
  { baseUrl, token, clientId, clientSecret, clientCode, mode, reason }
) {
  // Lazy require avoids circular init with fallback.js
  const {
    claimOrderForShadowfax,
    markNoRiderAvailable,
  } = require("./fallback");

  const orderId = orderRef.id;
  const shadowfaxMode = mode || "staging";
  const code = String(clientCode || "").trim();

  logDecision({
    orderId,
    decision: "hl_fallback_start",
    mode: shadowfaxMode,
    vendorID: orderData.vendorID || null,
  });

  if (hasExistingHlOrder(orderData)) {
    logDecision({
      orderId,
      decision: "skip_existing_hl_order",
      sfxOrderId: orderData.shadowfax.sfxOrderId || null,
      awb: orderData.shadowfax.awb || null,
    });
    return "skipped";
  }

  if (!baseUrl) {
    await markNoRiderAvailable(orderRef, orderData, "missing_credentials", {
      tip: "Set SHADOWFAX_HL_BASE_URL",
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  if (!token && !(clientId && clientSecret)) {
    await markNoRiderAvailable(orderRef, orderData, "missing_credentials", {
      tip: "Set SHADOWFAX_HL_TOKEN or SHADOWFAX_HL_CLIENT_ID + SHADOWFAX_HL_CLIENT_SECRET",
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  if (!code) {
    await markNoRiderAvailable(orderRef, orderData, "missing_client_code", {
      tip: "Set SHADOWFAX_HL_CLIENT_CODE (merchant code from Shadowfax)",
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  let claimedData;
  try {
    claimedData = await claimOrderForShadowfax(orderRef, {
      mode: shadowfaxMode,
      reason: reason || "hyperlocal_fallback",
    });
  } catch (error) {
    logDecision({
      orderId,
      decision: "claim_aborted",
      reason: error.message || String(error),
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "skipped";
  }

  try {
    await clearOrderOffersFromDrivers(orderId, claimedData || orderData);
  } catch (error) {
    console.error(
      "[shadowfax-hl] clearOrderOffersFromDrivers failed",
      error.message
    );
  }

  const freshSnap = await orderRef.get();
  const freshData = freshSnap.data() || claimedData || orderData;
  const coords = resolveCoords(freshData);

  if (
    !coords.pickup ||
    !coords.drop ||
    !Number.isFinite(coords.pickup.lat) ||
    !Number.isFinite(coords.pickup.lng) ||
    !Number.isFinite(coords.drop.lat) ||
    !Number.isFinite(coords.drop.lng)
  ) {
    await markNoRiderAvailable(orderRef, freshData, "coords_unresolved", {
      pickup: coords.pickup,
      drop: coords.drop,
      tip: "Restaurant and customer need valid latitude/longitude for Hyperlocal",
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  const amounts = computeOrderPayable(freshData);
  const client = createHyperlocalClient({
    baseUrl,
    token,
    clientId,
    clientSecret,
  });

  const paid = amounts.paymentMode === "cod" ? "false" : "true";
  let serviceability;
  try {
    serviceability = await withRetries(
      () =>
        client.checkServiceability({
          pickup_latitude: String(coords.pickup.lat),
          pickup_longitude: String(coords.pickup.lng),
          drop_latitude: String(coords.drop.lat),
          drop_longitude: String(coords.drop.lng),
          paid,
          COID: String(orderId),
          stage_of_check: "post_order",
          order_value: amounts.productValue,
          rain_flag: false,
          client_surge: 0,
        }),
      { attempts: 3, label: "hl_serviceability" }
    );
  } catch (error) {
    await markNoRiderAvailable(orderRef, freshData, "serviceability_api_failed", {
      message: error.message || String(error),
      response: error.response || null,
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  if (!serviceability.serviceable) {
    await markNoRiderAvailable(orderRef, freshData, "not_serviceable", {
      reason: serviceability.reason,
      raw: serviceability.raw,
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  const requestPayload = buildHyperlocalPayload(
    orderId,
    freshData,
    amounts,
    coords,
    code
  );

  let createResult;
  try {
    createResult = await withRetries(
      () => client.createOrder(requestPayload),
      { attempts: 3, label: "hl_create_order" }
    );
  } catch (error) {
    await markNoRiderAvailable(orderRef, freshData, "create_order_failed", {
      message: error.message || String(error),
      response: error.response || null,
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  if (!createResult.sfxOrderId) {
    await markNoRiderAvailable(orderRef, freshData, "create_order_no_sfx_id", {
      raw: createResult.raw,
      mode: shadowfaxMode,
      product: "hyperlocal",
    });
    return "no_rider";
  }

  const sfxOrderId = String(createResult.sfxOrderId);
  // Persist id immediately (awb mirrors sfxOrderId for admin table compatibility)
  await orderRef.set(
    {
      deliveryPartner: PARTNER_ACTIVE,
      driverID: null,
      shadowfax: {
        sfxOrderId,
        awb: sfxOrderId,
        product: "hyperlocal",
        status: "ACCEPTED",
        mode: shadowfaxMode,
        lastUpdate: admin.firestore.FieldValue.serverTimestamp(),
      },
    },
    { merge: true }
  );

  const assignedAt = admin.firestore.FieldValue.serverTimestamp();
  await orderRef.set(
    {
      deliveryPartner: PARTNER_ACTIVE,
      driverID: null,
      status: "Order Shipped",
      shadowfax: {
        ...(freshData.shadowfax || {}),
        sfxOrderId,
        awb: sfxOrderId,
        product: "hyperlocal",
        status: "ACCEPTED",
        mode: shadowfaxMode,
        reason: admin.firestore.FieldValue.delete(),
        failure: admin.firestore.FieldValue.delete(),
        failureReason: admin.firestore.FieldValue.delete(),
        recoveryInProgress: false,
        recoveryAttempted: true,
        assignedReason: reason || "hyperlocal_fallback",
        trackUrl: createResult.trackUrl || null,
        deliveryCost: serviceability.deliveryCost || null,
        pickupEta: serviceability.pickupEta || null,
        dropEta: serviceability.dropEta || null,
        assignedAt,
        createdAt: assignedAt,
        lastUpdate: assignedAt,
        productValue: amounts.productValue,
        codAmount: amounts.codAmount,
        paymentMode: amounts.paymentMode,
        requestPayload,
        rawResponse: createResult.raw,
        history: admin.firestore.FieldValue.arrayUnion({
          status: "ACCEPTED",
          at: new Date().toISOString(),
          source: "hl_create_order",
        }),
      },
    },
    { merge: true }
  );

  try {
    await incrementShadowfaxCreatedStat({
      shadowfax: { mode: shadowfaxMode, product: "hyperlocal" },
    });
  } catch (_) {
    /* ignore */
  }

  try {
    await client.markDispatchReady(orderId, new Date().toISOString());
  } catch (error) {
    console.warn(
      "[shadowfax-hl] dispatch-ready failed (non-blocking)",
      error.message || error
    );
  }

  logDecision({
    orderId,
    decision: "hyperlocal_assigned",
    sfxOrderId,
    mode: shadowfaxMode,
    productValue: amounts.productValue,
  });

  return "shadowfax";
}

module.exports = {
  runHyperlocalFallback,
  buildHyperlocalPayload,
  hasExistingHlOrder,
};
