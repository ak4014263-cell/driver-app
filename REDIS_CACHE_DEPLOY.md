# Redis cache deploy & rollback — Tangzo

## Deploy
1. From repo root (with Firebase CLI authenticated to `tangzo-apps`):
   ```bash
   firebase deploy --only functions:redis-realtime
   ```
2. Laravel admin: set the **same** Redis as Functions in hosting env (do **not** commit secrets):
   - `CACHE_DRIVER=redis`
   - `REDIS_URL=rediss://...` **or** `REDIS_HOST` / `REDIS_PORT` / `REDIS_PASSWORD`
3. Smoke:
   - Callable `redisHealth` (auth + optional admin UID allow-list)
   - Customer restaurant details (menu)
   - Restaurant owner product list
   - Customer live tracking (`getDriverLocation`)
   - Admin dashboard counts
   - Laravel AI / `ApiKeyAuth` with Redis up

## Feature flags (Flutter)
- Customer: `kUseSettingsCache`, `kUseCatalogCache` in `settings_api.dart` / `catalog_api.dart`
- Driver / restaurant: `kUseSettingsCache` in each `settings_api.dart`
- Set to `false` and rebuild apps to force Firestore-only paths.

## Rollback
- Flip Flutter flags → Firestore fallback (no Redis required for client boot).
- Redeploy previous Functions revision if a callable misbehaves.
- If **new** cache data is corrupt, delete only `v1:*` keys (settings/catalog/stats/track).
- **Never `FLUSHALL`** — that drops live `driver:*` GPS/presence and `otp:*` / `rl:otp:*`.

## Key policy
| Family | Key pattern | Change policy |
|--------|-------------|---------------|
| Driver | `driver:{id}:location`, `:online`, `drivers:geo` | Do not rename |
| OTP | `otp:{phone}`, `rl:otp:*` | Do not rename |
| Menu | `menu:{vendorId}` (+ owner/lock) | Do not rename |
| New caches | `v1:settings:*`, `v1:catalog:*`, `v1:order:*:track`, `v1:stats:dashboard` | Versioned; safe to flush prefix |

## Absent remote modules (note)
- `deleteUser` remains remote-only (not in this repo) — do not overwrite.
- `scheduleNotification.js` / `autoCancelOrder.js` still absent unless re-added elsewhere.
