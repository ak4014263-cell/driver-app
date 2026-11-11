/**
 * Shadowfax HTTP client.
 * Auth: Authorization: Token <token>
 * Base URL from params (staging/prod) — never hardcode the token.
 *
 * TODO: confirm exact success/error JSON shapes with Shadowfax docs / staging captures.
 */

const DEFAULT_TIMEOUT_MS = 10000;

function createShadowfaxClient({ baseUrl, token, timeoutMs = DEFAULT_TIMEOUT_MS }) {
  if (!baseUrl) {
    throw new Error("SHADOWFAX_BASE_URL is required");
  }
  if (!token) {
    throw new Error("SHADOWFAX_TOKEN is required");
  }

  const normalizedBase = String(baseUrl).replace(/\/+$/, "");

  async function request(method, path, { query, body } = {}) {
    let url = normalizedBase + path;
    if (query && typeof query === "object") {
      const qs = new URLSearchParams();
      for (const [key, value] of Object.entries(query)) {
        if (value !== undefined && value !== null) {
          qs.set(key, String(value));
        }
      }
      const q = qs.toString();
      if (q) url += (url.includes("?") ? "&" : "?") + q;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);

    const headers = {
      Authorization: "Token " + token,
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
          msg: "shadowfax_http",
          method,
          path,
          status: res.status,
          ok: res.ok,
          // Log raw body for defensive parsing / shape confirmation
          raw: data,
        })
      );

      if (!res.ok) {
        const err = new Error(
          "Shadowfax " + method + " " + path + " failed with HTTP " + res.status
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
   * GET /v1/clients/serviceability/?service=marketplace&pincodes=<pincode>
   * TODO: confirm response shape (serviceable boolean / list of pincodes).
   */
  async function checkServiceability(pincode) {
    const data = await request("GET", "/v1/clients/serviceability/", {
      query: {
        service: "marketplace",
        pincodes: String(pincode),
      },
    });

    const serviceable = inferServiceability(data, pincode);
    return { serviceable, raw: data };
  }

  /**
   * POST /v3/clients/orders/
   * TODO: confirm success envelope and awb field name variants.
   */
  async function createOrder(payload) {
    const data = await request("POST", "/v3/clients/orders/", { body: payload });
    const awb = extractAwb(data);
    return { awb, raw: data };
  }

  /**
   * GET /v4/clients/orders/{awb}/track/
   * TODO: confirm track payload fields (status, rider, location).
   */
  async function trackOrder(awb) {
    const data = await request(
      "GET",
      "/v4/clients/orders/" + encodeURIComponent(String(awb)) + "/track/"
    );
    return { raw: data, status: extractTrackStatus(data), rider: extractRider(data) };
  }

  /**
   * Best-effort lookup by our client_order_id when AWB is unknown (crash recovery).
   * TODO: confirm official Shadowfax endpoint for client_order_id lookup.
   * Tries a few plausible paths; returns null if none work.
   */
  async function findByClientOrderId(clientOrderId) {
    const id = String(clientOrderId);
    const candidates = [
      { method: "GET", path: "/v3/clients/orders/", query: { client_order_id: id } },
      { method: "GET", path: "/v3/clients/orders/" + encodeURIComponent(id) + "/" },
      {
        method: "GET",
        path: "/v4/clients/orders/",
        query: { client_order_id: id },
      },
    ];

    for (const candidate of candidates) {
      try {
        const data = await request(candidate.method, candidate.path, {
          query: candidate.query,
        });
        const awb = extractAwb(data) || extractAwbFromList(data, id);
        if (awb) {
          return { awb, raw: data };
        }
      } catch (error) {
        console.log(
          "[shadowfax] client_order_id lookup path failed:",
          candidate.path,
          error.status || error.message
        );
      }
    }
    return null;
  }

  /**
   * TODO: confirm cancel endpoint with Shadowfax docs.
   */
  async function cancelOrder(awb, reason) {
    // Placeholder — likely POST /v3/clients/orders/{awb}/cancel/ or similar
    const data = await request(
      "POST",
      "/v3/clients/orders/" + encodeURIComponent(String(awb)) + "/cancel/",
      { body: { reason: reason || "cancelled_by_client" } }
    );
    return { raw: data };
  }

  return {
    checkServiceability,
    createOrder,
    trackOrder,
    findByClientOrderId,
    cancelOrder,
  };
}

function extractAwbFromList(data, clientOrderId) {
  const lists = [];
  if (Array.isArray(data)) lists.push(data);
  if (data && Array.isArray(data.data)) lists.push(data.data);
  if (data && Array.isArray(data.results)) lists.push(data.results);
  if (data && Array.isArray(data.orders)) lists.push(data.orders);

  for (const list of lists) {
    for (const row of list) {
      if (!row || typeof row !== "object") continue;
      const cid =
        row.client_order_id ||
        row.clientOrderId ||
        (row.order_details && row.order_details.client_order_id);
      if (cid && String(cid) === String(clientOrderId)) {
        return extractAwb(row);
      }
      const awb = extractAwb(row);
      if (awb && list.length === 1) return awb;
    }
  }
  return null;
}

function extractTrackStatus(data) {
  if (!data || typeof data !== "object") return null;
  // TODO: confirm exact status field from track/webhook payloads
  return (
    data.status ||
    data.order_status ||
    data.current_status ||
    (data.data && (data.data.status || data.data.order_status)) ||
    null
  );
}

function extractRider(data) {
  if (!data || typeof data !== "object") return null;
  // TODO: confirm rider field names from Shadowfax track/webhook
  const raw =
    data.rider ||
    data.delivery_boy ||
    data.deliveryBoy ||
    data.executive ||
    (data.data && (data.data.rider || data.data.delivery_boy)) ||
    null;
  if (!raw || typeof raw !== "object") return null;
  return {
    name: raw.name || raw.rider_name || raw.delivery_boy_name || null,
    phone: raw.phone || raw.contact || raw.mobile || raw.phone_number || null,
    id: raw.id || raw.rider_id || raw.employee_id || null,
    trackingUrl: raw.tracking_url || raw.track_url || raw.live_tracking_url || null,
    location: raw.location || raw.lat_lng || raw.coordinates || null,
    raw,
  };
}

function extractAwb(data) {
  if (!data || typeof data !== "object") return null;
  // Defensive: try common locations
  const candidates = [
    data.awb_number,
    data.awb,
    data.AWB,
    data.data && data.data.awb_number,
    data.data && data.data.awb,
    data.result && data.result.awb_number,
    data.order && data.order.awb_number,
  ];
  for (const c of candidates) {
    if (c !== undefined && c !== null && String(c).trim() !== "") {
      return String(c).trim();
    }
  }
  return null;
}

function inferServiceability(data, pincode) {
  if (data == null) return false;
  if (typeof data === "boolean") return data;
  if (typeof data !== "object") return false;

  // TODO: confirm official serviceability response schema
  if (typeof data.serviceable === "boolean") return data.serviceable;
  if (typeof data.is_serviceable === "boolean") return data.is_serviceable;
  if (typeof data.serviceable_pincode === "boolean") {
    return data.serviceable_pincode;
  }

  if (Array.isArray(data)) {
    return data.some((row) => rowMatchesPincode(row, pincode) && rowLooksServiceable(row));
  }

  if (Array.isArray(data.data)) {
    return data.data.some(
      (row) => rowMatchesPincode(row, pincode) && rowLooksServiceable(row)
    );
  }

  if (Array.isArray(data.pincodes)) {
    return data.pincodes.some(
      (row) => rowMatchesPincode(row, pincode) && rowLooksServiceable(row)
    );
  }

  if (data[pincode] !== undefined) {
    const entry = data[pincode];
    if (typeof entry === "boolean") return entry;
    return rowLooksServiceable(entry);
  }

  // If API returns 200 with opaque success message, be conservative
  if (data.message && /not\s*serviceable|unserviceable|unavailable/i.test(String(data.message))) {
    return false;
  }
  if (data.status === "success" || data.success === true) {
    // Ambiguous success without pincode detail — treat as serviceable
    // TODO: tighten once staging response is captured
    return true;
  }

  return false;
}

function rowMatchesPincode(row, pincode) {
  if (row == null) return false;
  if (typeof row === "string" || typeof row === "number") {
    return String(row) === String(pincode);
  }
  if (typeof row !== "object") return false;
  const pin = row.pincode || row.pin_code || row.postal_code || row.pin;
  if (pin === undefined || pin === null) return true; // no pin field → apply serviceable check only
  return String(pin) === String(pincode);
}

function rowLooksServiceable(row) {
  if (row == null) return false;
  if (typeof row === "boolean") return row;
  if (typeof row !== "object") return Boolean(row);
  if (row.serviceable === false || row.is_serviceable === false) return false;
  if (row.serviceable === true || row.is_serviceable === true) return true;
  if (row.marketplace === true || row.marketplace === "serviceable") return true;
  if (String(row.status || "").toLowerCase() === "serviceable") return true;
  // TODO: confirm — some APIs return the pincode string alone when serviceable
  return false;
}

module.exports = {
  createShadowfaxClient,
  extractAwb,
  extractTrackStatus,
  extractRider,
  inferServiceability,
};
