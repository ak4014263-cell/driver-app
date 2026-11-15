# Shadowfax Integration

Food delivery uses **Hyperlocal Marketplace** only (`hlbackend…`, lat/lng, `sfx_order_id`).

Docs: https://developer.shadowfax.in/docs/api/hyperlocal-marketplace

## Secrets

```bash
# Hyperlocal — either Token OR OAuth pair (set when Shadowfax shares credentials)
firebase functions:secrets:set SHADOWFAX_HL_TOKEN
# OR:
firebase functions:secrets:set SHADOWFAX_HL_CLIENT_ID
firebase functions:secrets:set SHADOWFAX_HL_CLIENT_SECRET

firebase functions:secrets:set SHADOWFAX_WEBHOOK_SECRET
firebase functions:secrets:set ADMIN_API_SECRET
```

Until Hyperlocal credentials arrive, create placeholders so deploy can bind secrets:

```bash
# Windows PowerShell
"PENDING" | firebase functions:secrets:set SHADOWFAX_HL_TOKEN --data-file=-
"PENDING" | firebase functions:secrets:set SHADOWFAX_HL_CLIENT_ID --data-file=-
"PENDING" | firebase functions:secrets:set SHADOWFAX_HL_CLIENT_SECRET --data-file=-
```

Runtime treats `PENDING` / `UNSET` as missing. After Shadowfax shares real values, re-run `secrets:set` and set `SHADOWFAX_HL_CLIENT_CODE` in `.env`.

`ADMIN_API_SECRET` is shared with Laravel (`tangzo-admin-web/.env`). It authenticates server-to-server calls to `shadowfaxAdminApi`. **Never put it in browser JS, Blade public config, or Flutter.**

Runtime SA must be able to read secrets. If deploy health-check fails or the HTTPS function returns HTML `500 Server Error`, grant **Secret Manager Secret Accessor** to `tangzo-apps@appspot.gserviceaccount.com` on the project (or each secret), then redeploy.

## Non-secret params (`.env`)

Put in `functions-delivery/.env` or `.env.<projectId>` (gitignored):

```
SHADOWFAX_HL_BASE_URL=https://hlbackend.staging.shadowfax.in
SHADOWFAX_HL_CLIENT_CODE=merchant_code_from_shadowfax
```

Production Hyperlocal host: confirm with Shadowfax (often `https://api.shadowfax.in`).

There is no `firebase functions:params:set` — dotenv + `defineString` is the gen1 / FF 5.x pattern. Tokens must **not** live in this `.env`.

## Feature flag (Firestore)

`config/delivery`:

```json
{
  "shadowfaxFallbackEnabled": true,
  "graceSeconds": 120,
  "minOwnDriverWakesBeforeShadowfax": 3,
  "shadowfaxMode": "staging",
  "shadowfaxTestVendorIds": ["TEST_VENDOR_ID"],
  "pendingStaleMinutes": 5
}
```

Empty `shadowfaxTestVendorIds` = all vendors. Mode must match `SHADOWFAX_HL_BASE_URL` or orders go to **No Rider Available**.

**Own drivers first:** dispatch always searches Tangzo drivers before Shadowfax. Fallback runs only after `graceSeconds` **and** at least `minOwnDriverWakesBeforeShadowfax` wake cycles with no eligible driver.

**Hyperlocal flow:** OAuth/Token → `PUT /api/v1/order-serviceability/` (must be `serviceable: true`) → `POST /api/v2/orders/` within a couple of minutes → store `sfx_order_id` (also mirrored to `shadowfax.awb` for admin tables) → optional dispatch-ready.

## Admin auth (Laravel → Cloud Functions)

`tangzo-admin-web` loads Firestore/Functions JS **without** Firebase Auth sign-in. Callable `onCall` admin actions would fail with `unauthenticated`.

**Chosen approach:**

1. Browser POSTs only to Laravel `POST /shadowfax-orders/api` (CSRF + `auth` + `permission:orders`).
2. Laravel adds `X-Admin-Secret: ADMIN_API_SECRET` and POSTs JSON to:
   `https://us-central1-tangzo-apps.cloudfunctions.net/shadowfaxAdminApi`
3. Cloud Function verifies the secret (timing-safe), then runs the same admin action handlers.

Laravel `.env` (server only):

```
ADMIN_API_SECRET=<same value as Firebase secret>
SHADOWFAX_ADMIN_API_URL=https://us-central1-tangzo-apps.cloudfunctions.net/shadowfaxAdminApi
```

See `tangzo-admin-web/.env.shadowfax.example`.

## Deploy order

1. **Secrets**: Hyperlocal placeholders/real values, `SHADOWFAX_WEBHOOK_SECRET`, `ADMIN_API_SECRET`.
2. **`functions-delivery/.env`**: `SHADOWFAX_HL_BASE_URL`, `SHADOWFAX_HL_CLIENT_CODE`. Confirm gitignored.
3. **Deploy Cloud Functions**:
   ```bash
   firebase deploy --only functions:delivery-dispatch
   ```
4. **Firestore**: write `config/delivery` (start with `shadowfaxFallbackEnabled: false` or a test vendor allowlist).
5. **Webhook**: register `shadowfaxWebhook` URL in Shadowfax portal with `X-Webhook-Token`.
6. **Laravel admin**: `ADMIN_API_SECRET` + `SHADOWFAX_ADMIN_API_URL`, deploy/pull `tangzo-admin-web`.
7. **Smoke-test** admin refresh / retry after credentials are real.
8. **Flutter apps**: release after functions+config are live.
9. **Enable fallback**: `shadowfaxFallbackEnabled: true`. Switch HL base URL + `shadowfaxMode` to production together when ready.

## Deploy (functions only)

```bash
firebase deploy --only functions:delivery-dispatch
```

## Webhook URL (register in Shadowfax portal)

Prefer header auth:

`https://us-central1-tangzo-apps.cloudfunctions.net/shadowfaxWebhook`

Header: `X-Webhook-Token: <SHADOWFAX_WEBHOOK_SECRET>`

## Simulate statuses (staging)

```bash
node functions-delivery/scripts/simulateShadowfaxWebhook.js \
  --url "https://…/shadowfaxWebhook" \
  --token "SECRET" \
  --awb "SFX_ORDER_ID" \
  --scenario happy
```

## Firestore indexes (console — not deployed from this repo)

| Collection | Fields |
|---|---|
| `restaurant_orders` | `deliveryPartner` ASC, `createdAt` DESC |
| `restaurant_orders` | `status` ASC, `createdAt` DESC |
| `restaurant_orders` | `authorID` ASC, `status` ASC |
| `restaurant_orders` | `shadowfax.sfxOrderId` ASC |
| `adminAlerts` | `type` ASC, `createdAt` DESC |

## Recommended security rules (apply in console)

```
match /restaurant_orders/{id}/adminActions/{aid} {
  allow read, write: if request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
match /adminAlerts/{id} {
  allow read, write: if request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
match /restaurant_orders/{id} {
  allow update: if !(resource.data.deliveryPartner in ['shadowfax','shadowfax_pending'])
    || request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
```

## Admin page

`/shadowfax-orders` (permission: `orders`) — tabs All / Needs Action / Admin Alerts.

Shows **SFX ID** (`shadowfax.sfxOrderId` / `shadowfax.awb`).

Actions (Retry / Assign own driver / Cancel+refund / Refresh) call Laravel `shadowfax.api`, which proxies to `shadowfaxAdminApi`. The browser never sees `ADMIN_API_SECRET`.
