#!/usr/bin/env node
/**
 * Simulate Shadowfax webhook status progression against a deployed webhook.
 *
 * Usage:
 *   node scripts/simulateShadowfaxWebhook.js \
 *     --url "https://REGION-PROJECT.cloudfunctions.net/shadowfaxWebhook" \
 *     --token "YOUR_SHADOWFAX_WEBHOOK_SECRET" \
 *     --awb "TESTAWB123" \
 *     [--scenario happy|cancelled] \
 *     [--delayMs 1500]
 *
 * Prefer header auth (X-Webhook-Token). Do not put the token in the URL.
 *
 * happy:     picked_up → in_transit → out_for_delivery → delivered
 * cancelled: picked_up → cancelled
 */

const args = parseArgs(process.argv.slice(2));

if (!args.url || !args.token || !args.awb) {
  console.error(`Missing required args.

Usage:
  node scripts/simulateShadowfaxWebhook.js --url <webhookUrl> --token <secret> --awb <awb> [--scenario happy|cancelled] [--delayMs 1500]
`);
  process.exit(1);
}

if (/[?&](token|secret)=/i.test(args.url)) {
  console.error(
    "Refusing to run: put the secret in --token (header), not in the URL query string."
  );
  process.exit(1);
}

const scenario = args.scenario || "happy";
const delayMs = Number(args.delayMs || 1500);

const SEQUENCES = {
  happy: [
    { status: "picked_up", note: "dispatched/picked" },
    { status: "in_transit", note: "in transit" },
    { status: "out_for_delivery", note: "out for delivery" },
    { status: "delivered", note: "delivered — expect cashback/FCM once" },
  ],
  cancelled: [
    { status: "picked_up", note: "dispatched/picked" },
    { status: "cancelled", note: "cancelled/RTO — expect adminAlert" },
  ],
};

const steps = SEQUENCES[scenario];
if (!steps) {
  console.error("Unknown scenario. Use happy or cancelled.");
  process.exit(1);
}

(async () => {
  console.log(
    JSON.stringify({
      msg: "simulate_start",
      urlHost: safeHost(args.url),
      awb: args.awb,
      scenario,
      steps: steps.map((s) => s.status),
    })
  );

  for (const step of steps) {
    const body = {
      // Hyperlocal shapes the webhook parser accepts
      sfx_order_id: args.awb,
      awb_number: args.awb,
      awb: args.awb,
      status: step.status,
      order_status: step.status,
      current_status: step.status,
      rider: {
        name: "Test Rider",
        phone: "9999999999",
        id: "sim-rider-1",
        tracking_url: "https://example.com/track/" + args.awb,
      },
      simulated: true,
      note: step.note,
      at: new Date().toISOString(),
    };

    const res = await fetch(args.url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Webhook-Token": args.token,
      },
      body: JSON.stringify(body),
    });

    const text = await res.text();
    let json = null;
    try {
      json = JSON.parse(text);
    } catch (_) {
      json = { rawText: text.slice(0, 500) };
    }

    console.log(
      JSON.stringify({
        msg: "simulate_step",
        status: step.status,
        http: res.status,
        response: json,
      })
    );

    if (!res.ok) {
      console.error("Stopping — non-OK HTTP status");
      process.exit(1);
    }

    await sleep(delayMs);
  }

  // Delivered twice to verify completionEffectsApplied idempotency
  if (scenario === "happy") {
    console.log(
      JSON.stringify({
        msg: "simulate_idempotency_check",
        note: "sending delivered again — cashback must NOT double-credit",
      })
    );
    const res = await fetch(args.url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Webhook-Token": args.token,
      },
      body: JSON.stringify({
        awb_number: args.awb,
        status: "delivered",
        simulated: true,
        note: "duplicate delivered",
      }),
    });
    console.log(
      JSON.stringify({
        msg: "simulate_duplicate_delivered",
        http: res.status,
        body: await res.json().catch(() => null),
      })
    );
  }

  console.log(
    JSON.stringify({
      msg: "simulate_done",
      verify: [
        "Order status mapped correctly",
        "shadowfax.history has entries",
        "cashback/referral/FCM ran once (completionEffectsApplied)",
        "driver wallet untouched",
        "no Tangzo driverID on order",
      ],
    })
  );
})().catch((error) => {
  console.error("simulate failed:", error.message || error);
  process.exit(1);
});

function parseArgs(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith("--")) {
      const key = a.slice(2);
      const val =
        argv[i + 1] && !argv[i + 1].startsWith("--") ? argv[++i] : true;
      out[key] = val;
    }
  }
  return out;
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function safeHost(url) {
  try {
    const u = new URL(url);
    return u.origin + u.pathname;
  } catch (_) {
    return "(invalid-url)";
  }
}
