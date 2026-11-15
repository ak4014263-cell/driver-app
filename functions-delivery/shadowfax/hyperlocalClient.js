/**
 * Shadowfax Hyperlocal Marketplace API (food delivery).
 * Docs: https://developer.shadowfax.in/docs/api/hyperlocal-marketplace
 *
 * Auth (either):
 *   Authorization: Token <api_token>
 *   Authorization: Bearer <oauth_access_token>
 *     from POST /oauth/token/ with client_id + client_secret
 *
 * Staging: https://hlbackend.staging.shadowfax.in
 * Production: https://api.shadowfax.in
 */

const DEFAULT_TIMEOUT_MS = 15000;

function createHyperlocalClient({
  baseUrl,
  token,
  clientId,
  clientSecret,
  timeoutMs = DEFAULT_TIMEOUT_MS,
}) {
  if (!baseUrl) {
    throw new Error("SHADOWFAX_HL_BASE_URL is required");
  }
  const normalizedBase = String(baseUrl).replace(/\/+$/, "");

  let cachedBearer = null;
  let cachedBearerExpiryMs = 0;

  async function resolveAuthHeader() {
    // Prefer static Token if provided (no client_secret needed).
    if (token && String(token).trim()) {
      return "Token " + String(token).trim();
    }

    if (!clientId || !clientSecret) {
      throw new Error(
        "Hyperlocal auth missing: set SHADOWFAX_HL_TOKEN or SHADOWFAX_HL_CLIENT_ID + SHADOWFAX_HL_CLIENT_SECRET"
      );
    }

    const now = Date.now();
    if (cachedBearer && now < cachedBearerExpiryMs - 60 * 1000) {
      return "Bearer " + cachedBearer;
    }

    const body = new URLSearchParams();
    body.set("client_id", String(clientId));
    body.set("client_secret", String(clientSecret));
    body.set("grant_type", "client_credentials");

    const res = await fetch(normalizedBase + "/oauth/token/", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: body.toString(),
    });
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch (_) {
      data = { rawText: text };
    }
    if (!res.ok || !data || !data.access_token) {
      const err = new Error(
        "Hyperlocal OAuth token failed HTTP " + res.status
      );
      err.status = res.status;
      err.response = data;
      throw err;
    }
    cachedBearer = String(data.access_token);
    const expiresIn = Number(data.expires_in) || 86400;
    cachedBearerExpiryMs = Date.now() + expiresIn * 1000;
    return "Bearer " + cachedBearer;
  }

  async function request(method, path, { query, body } = {}) {
    let url = normalizedBase + path;
    if (query && typeof query === "object") {
      const qs = new URLSearchParams();
      for (const [key, value] of Object.entries(query)) {
        if (value !== undefined && value !== null) qs.set(key, String(value));
      }
      const q = qs.toString();
      if (q) url += (url.includes("?") ? "&" : "?") + q;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    const headers = {
      Authorization: await resolveAuthHeader(),
      Accept: "application/json",
    };
    const init = { method, headers, signal: controller.signal };
    if (body !== undefined) {
      headers["Content-Type"] = "application/json";
      init.body = JSON.stringify(body);
    }

    try {
      const res = await fetch(url, init);
      const text = await res.text();
      let data = null;
      try {
        data = text ? JSON.parse(text) : null;
      } catch (_) {
        data = { rawText: text };
      }

      console.log(
        JSON.stringify({
          msg: "shadowfax_hl_http",
          method,
          path,
          status: res.status,
          ok: res.ok,
          raw: data,
        })
      );

      if (!res.ok) {
        const err = new Error(
          "Hyperlocal " + method + " " + path + " failed with HTTP " + res.status
        );
        err.status = res.status;
        err.response = data;
        throw err;
      }
      return data;
    } finally {
      clearTimeout(timer);
    }
  }

  /**
   * PUT /api/v1/order-serviceability/
   */
  async function checkServiceability(payload) {
    const data = await request("PUT", "/api/v1/order-serviceability/", {
      body: payload,
    });
    const serviceable =
      data &&
      (data.serviceable === true ||
        data.serviceability === true ||
        String(data.serviceable).toLowerCase() === "true");
    return {
      serviceable: !!serviceable,
      reason: (data && (data.reason || data.message)) || null,
      pickupEta: data && data.pickup_eta,
      dropEta: data && data.drop_eta,
      deliveryCost: data && data.delivery_cost,
      raw: data,
    };
  }

  /**
   * POST /api/v2/orders/
   */
  async function createOrder(payload) {
    const data = await request("POST", "/api/v2/orders/", { body: payload });
    const sfxOrderId = extractSfxOrderId(data);
    const trackUrl = extractTrackUrl(data);
    return { sfxOrderId, trackUrl, raw: data };
  }

  /**
   * GET /api/v2/orders/{sfx_order_id}/status/
   */
  async function getOrderStatus(sfxOrderId) {
    const data = await request(
      "GET",
      "/api/v2/orders/" + encodeURIComponent(String(sfxOrderId)) + "/status/"
    );
    return {
      status: extractHlStatus(data),
      rider: extractHlRider(data),
      trackUrl: extractTrackUrl(data),
      raw: data,
    };
  }

  /**
   * PUT /api/v2/orders/{sfx_order_id}/cancel/
   * body: { reason, user: Customer|Seller|Rider }
   */
  async function cancelOrder(sfxOrderId, { reason, user } = {}) {
    const data = await request(
      "PUT",
      "/api/v2/orders/" + encodeURIComponent(String(sfxOrderId)) + "/cancel/",
      {
        body: {
          reason: reason || "cancelled_by_admin",
          user: user || "Seller",
        },
      }
    );
    return { raw: data };
  }

  /**
   * PUT /api/v2/orders/{coid}/dispatch-ready/
   */
  async function markDispatchReady(clientOrderId, shipmentReadyTimestamp) {
    const data = await request(
      "PUT",
      "/api/v2/orders/" + encodeURIComponent(String(clientOrderId)) + "/dispatch-ready/",
      {
        body: {
          shipment_ready_timestamp:
            shipmentReadyTimestamp || new Date().toISOString(),
        },
      }
    );
    return { raw: data };
  }

  return {
    checkServiceability,
    createOrder,
    getOrderStatus,
    cancelOrder,
    markDispatchReady,
  };
}

function extractSfxOrderId(data) {
  if (!data || typeof data !== "object") return null;
  const candidates = [
    data.sfx_order_id,
    data.sfxOrderId,
    data.order_id,
    data.id,
    data.data && data.data.sfx_order_id,
    data.data && data.data.sfxOrderId,
    data.data && data.data.order_id,
    data.data && data.data.id,
  ];
  for (const c of candidates) {
    if (c !== undefined && c !== null && String(c).trim() !== "") {
      return String(c).trim();
    }
  }
  return null;
}

function extractTrackUrl(data) {
  if (!data || typeof data !== "object") return null;
  return (
    data.track_url ||
    data.tracking_url ||
    (data.data && (data.data.track_url || data.data.tracking_url)) ||
    null
  );
}

function extractHlStatus(data) {
  if (!data || typeof data !== "object") return null;
  const d = data.data || data;
  const candidates = [
    d.status,
    d.order_status,
    d.current_status,
    data.status,
    data.message,
  ];
  for (const c of candidates) {
    if (c == null || String(c).trim() === "") continue;
    const s = String(c).trim();
    if (/^(success|failure|ok|done successfully)$/i.test(s)) continue;
    return s;
  }
  return null;
}

function extractHlRider(data) {
  if (!data || typeof data !== "object") return null;
  const d = data.data || data;
  const raw =
    d.rider ||
    d.rider_details ||
    d.delivery_boy ||
    d.allotted_rider ||
    null;
  if (!raw || typeof raw !== "object") return null;
  return {
    name: raw.name || raw.rider_name || null,
    phone: raw.phone || raw.contact_number || raw.mobile || null,
    id: raw.id || raw.rider_id || null,
    trackingUrl: raw.track_url || raw.tracking_url || null,
    location: raw.location || null,
    raw,
  };
}

module.exports = {
  createHyperlocalClient,
  extractSfxOrderId,
  extractHlStatus,
  extractHlRider,
};
