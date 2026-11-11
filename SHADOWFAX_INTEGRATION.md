# Shadowfax Integration

## Secrets

```bash
firebase functions:secrets:set SHADOWFAX_TOKEN
firebase functions:secrets:set GOOGLE_GEOCODING_KEY
firebase functions:secrets:set SHADOWFAX_WEBHOOK_SECRET
firebase functions:secrets:set ADMIN_API_SECRET
```

`GOOGLE_GEOCODING_KEY` must be a **server** key with Geocoding API enabled (not the Android/iOS-restricted Maps key in `settings/googleMapKey`).

`ADMIN_API_SECRET` is shared with Laravel (`tangzo-admin-web/.env`). It authenticates server-to-server calls to `shadowfaxAdminApi`. **Never put it in browser JS, Blade public config, or Flutter.**

## Non-secret base URL

Put in `functions-delivery/.env` or `.env.<projectId>` (gitignored):

```
SHADOWFAX_BASE_URL=https://dale.staging.shadowfax.in/api
```

Production: `https://dale.shadowfax.in/api`

There is no `firebase functions:params:set` — dotenv + `defineString` is the gen1 / FF 5.x pattern. Tokens must **not** live in this `.env`.

## Feature flag (Firestore)

`config/delivery`:

```json
{
  "shadowfaxFallbackEnabled": true,
  "graceSeconds": 120,
  "shadowfaxMode": "staging",
  "shadowfaxTestVendorIds": ["TEST_VENDOR_ID"],
  "pendingStaleMinutes": 5
}
```

Empty `shadowfaxTestVendorIds` = all vendors. Mode must match `SHADOWFAX_BASE_URL` or orders go to **No Rider Available**.

## Admin auth (Laravel → Cloud Functions)

`tangzo-admin-web` loads Firestore/Functions JS **without** Firebase Auth sign-in (`signInWithEmailAndPassword` / custom token are unused). Callable `onCall` admin actions would fail with `unauthenticated`.

**Chosen approach (fits existing FCM curl + Laravel permission pattern):**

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

Firebase Auth custom tokens were not chosen: no service-account mint path in admin for Auth, and Laravel already owns privileged server calls.

## Deploy order

Do this in order. Backend can go live with the feature flag **off** (or allowlisted vendors) before any Flutter release.

1. **Secrets** (once per project): set `SHADOWFAX_TOKEN`, `GOOGLE_GEOCODING_KEY`, `SHADOWFAX_WEBHOOK_SECRET`, `ADMIN_API_SECRET`.
2. **`functions-delivery/.env`**: only `SHADOWFAX_BASE_URL` (staging URL first). Confirm gitignored.
3. **Deploy Cloud Functions** (delivery codebase):
   ```bash
   firebase deploy --only functions:delivery-dispatch
   ```
4. **Firestore**: create indexes from `firestore.indexes.shadowfax.json` / docs table; write `config/delivery` (start with `shadowfaxFallbackEnabled: false` or a test vendor allowlist).
5. **Webhook**: register `shadowfaxWebhook` URL in Shadowfax portal with `X-Webhook-Token`.
6. **Laravel admin**: put `ADMIN_API_SECRET` + `SHADOWFAX_ADMIN_API_URL` in server `.env`, deploy/pull `tangzo-admin-web`, clear config cache if used (`php artisan config:clear`).
7. **Smoke-test admin actions** on a staging order (refresh / list drivers) before enabling fallback broadly.
8. **Flutter apps** (customer, driver, restaurant): build & release after functions+config are live so new statuses (`No Rider Available`, Shadowfax labels) render correctly. Apps still work for own-driver path if you ship functions first with flag off.
9. **Enable fallback**: set `shadowfaxFallbackEnabled: true` (and widen `shadowfaxTestVendorIds` when ready). Switch `SHADOWFAX_BASE_URL` + `shadowfaxMode` to production together.

## Deploy (functions only)

```bash
firebase deploy --only functions:delivery-dispatch
```

## Webhook URL (register in Shadowfax portal)

Prefer header auth:

`https://us-central1-tangzo-apps.cloudfunctions.net/shadowfaxWebhook`

Header: `X-Webhook-Token: <SHADOWFAX_WEBHOOK_SECRET>`

Query `?token=` still works but appears in logs — avoid for production.

## Simulate statuses (staging)

```bash
node functions-delivery/scripts/simulateShadowfaxWebhook.js \
  --url "https://…/shadowfaxWebhook" \
  --token "SECRET" \
  --awb "AWB123" \
  --scenario happy
```

## Firestore indexes (console — not deployed from this repo)

| Collection | Fields |
|---|---|
| `restaurant_orders` | `deliveryPartner` ASC, `createdAt` DESC |
| `restaurant_orders` | `status` ASC, `createdAt` DESC |
| `restaurant_orders` | `authorID` ASC, `status` ASC |
| `adminAlerts` | `type` ASC, `createdAt` DESC |

## Recommended security rules (apply in console)

```
match /restaurant_orders/{id}/adminActions/{aid} {
  allow read, write: if request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
match /adminAlerts/{id} {
  allow read, write: if request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
// Drivers must not accept partner orders
match /restaurant_orders/{id} {
  allow update: if !(resource.data.deliveryPartner in ['shadowfax','shadowfax_pending'])
    || request.auth != null && get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'admin';
}
```

## Admin page

`/shadowfax-orders` (permission: `orders`) — tabs All / Needs Action / Admin Alerts.

Actions (Retry / Assign own driver / Cancel+refund / Refresh) call Laravel `shadowfax.api`, which proxies to `shadowfaxAdminApi`. The browser never sees `ADMIN_API_SECRET`.
