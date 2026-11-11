/**
 * HTTPS admin API for Laravel (tangzo-admin-web has no Firebase Auth sign-in).
 * Auth: X-Admin-Secret header == ADMIN_API_SECRET (Secret Manager).
 * Laravel checks its own login + `orders` permission before proxying.
 * Secret must NEVER be sent to the browser.
 */

const crypto = require("crypto");
const { createAdminActionHandlers } = require("./adminActions");
const {
  createRefreshStatusHandler,
  createCancelOrderHandler,
} = require("./callables");

function timingSafeEqualString(a, b) {
  const left = Buffer.from(String(a || ""), "utf8");
  const right = Buffer.from(String(b || ""), "utf8");
  if (left.length !== right.length) {
    if (left.length > 0) crypto.timingSafeEqual(left, left);
    return false;
  }
  return crypto.timingSafeEqual(left, right);
}

function laravelContext(adminMeta) {
  const uid = String(
    (adminMeta && (adminMeta.uid || adminMeta.id)) || "laravel-admin"
  );
  return {
    auth: {
      uid,
      token: {
        email: (adminMeta && adminMeta.email) || null,
        name: (adminMeta && adminMeta.name) || null,
        adminGateway: true,
      },
    },
  };
}

function httpStatusForCode(code) {
  switch (code) {
    case "invalid-argument":
    case "failed-precondition":
      return 400;
    case "not-found":
      return 404;
    case "permission-denied":
    case "unauthenticated":
      return 403;
    default:
      return 500;
  }
}

function createAdminHttpHandler({ getCredentials, getAdminSecret }) {
  const handlers = createAdminActionHandlers(getCredentials);

  async function run(action, data, adminMeta) {
    const context = laravelContext(adminMeta);
    const credentials = getCredentials();

    switch (action) {
      case "retry":
      case "shadowfaxRetry":
        return handlers.shadowfaxRetry(data, context);
      case "assign_own_driver":
      case "shadowfaxAssignOwnDriver":
        return handlers.shadowfaxAssignOwnDriver(data, context);
      case "cancel_and_refund":
      case "shadowfaxCancelAndRefund":
        return handlers.shadowfaxCancelAndRefund(data, context);
      case "list_online_drivers":
      case "shadowfaxListOnlineDrivers":
        return handlers.shadowfaxListOnlineDrivers(data, context);
      case "refresh_status":
      case "shadowfaxRefreshStatus": {
        const refresh = createRefreshStatusHandler({
          baseUrl: credentials.baseUrl,
          token: credentials.token,
        });
        return refresh(data, context);
      }
      case "cancel_order":
      case "shadowfaxCancelOrder": {
        const cancel = createCancelOrderHandler({
          baseUrl: credentials.baseUrl,
          token: credentials.token,
        });
        return cancel(data, context);
      }
      default:
        throw Object.assign(new Error("Unknown action: " + action), {
          code: "invalid-argument",
        });
    }
  }

  return async (req, res) => {
    if (req.method === "OPTIONS") {
      res.set("Access-Control-Allow-Origin", "*");
      res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
      res.set("Access-Control-Allow-Headers", "Content-Type, X-Admin-Secret");
      res.status(204).send("");
      return;
    }

    if (req.method !== "POST") {
      res.status(405).json({ ok: false, error: "method_not_allowed" });
      return;
    }

    const provided =
      req.get("x-admin-secret") || req.get("X-Admin-Secret") || "";
    const expected = String(getAdminSecret() || "");
    if (!expected || !timingSafeEqualString(provided, expected)) {
      console.warn("[shadowfax] admin HTTP auth failed");
      res.status(401).json({ ok: false, error: "unauthorized" });
      return;
    }

    const body = req.body || {};
    const action = body.action;
    const adminMeta = body.admin || {};
    const data = {
      orderId: body.orderId,
      driverId: body.driverId,
      reason: body.reason,
      awb: body.awb,
    };

    try {
      const result = await run(action, data, adminMeta);
      res.status(200).json({ ok: true, data: result });
    } catch (error) {
      const code = error.code || "internal";
      const status = httpStatusForCode(code);
      console.error(
        "[shadowfax] admin HTTP action failed",
        action,
        error.message || error
      );
      res.status(status).json({
        ok: false,
        error: error.message || String(error),
        code,
      });
    }
  };
}

module.exports = {
  createAdminHttpHandler,
  timingSafeEqualString,
};
