# Redis Implementation Plan — Tangzo Food Delivery

**Status:** Phases 1–5 live (location/presence/OTP/menu). **Phase 7 caching IN PROGRESS** — settings, catalog, dashboard stats, track authz, Laravel Redis. FCM SA cleanup still separate.  
**Project:** `tangzo-apps`  
**Repo root:** `customer/`, `driver/`, `restaurant/`, `functions/`, `tangzo-admin-web/`  
**Redis provider:** Upstash / compatible (via `REDIS_URL`)  
**Goal:** Reduce high-frequency Firestore reads/writes and Firebase cost. Redis is **not** a primary database. Firestore remains source of truth; Flutter never talks to Redis directly.

---

## 0. Phase 0 Findings (re-audit)

### Confirmed apps
| App | Path | Firebase project |
|-----|------|------------------|
| Customer | `customer/` | `tangzo-apps` |
| Driver | `driver/` | `tangzo-apps` |
| Restaurant | `restaurant/` | `tangzo-apps` |

### Firebase services in use
| Service | Status |
|---------|--------|
| Auth | Used (email/Google/Apple) |
| Firestore | **Primary data plane** |
| Storage | Used (media) |
| FCM | Receive + **client-side send** via SA JSON URL |
| App Check | Present in apps |
| Realtime Database | URL in `firebase_options.dart`; package in pubspec; **no business-logic usage** (only unused pagination widget comments) |
| Cloud Functions (remote) | `us-central1-tangzo-apps.cloudfunctions.net/deleteUser` called from all 3 apps |
| Cloud Functions (source) | **In repo** — `functions/` codebase `redis-realtime` (`firebase.json`), region `us-central1` |
| Redis | **Present** — ioredis via `REDIS_URL`; legacy + `v1:` cache families |
| Other backend in repo | Laravel admin `tangzo-admin-web/` (Blade + PHP Firestore REST helper) |

### `deleteUser` call sites
| App | File | Function |
|-----|------|----------|
| Customer | `customer/lib/utils/fire_store_utils.dart` | `deleteAuthUser` → HTTP POST + Bearer ID token |
| Driver | `driver/lib/utils/fire_store_utils.dart` | same |
| Restaurant | `restaurant/lib/utils/fire_store_utils.dart` | same |

This proves Functions exist **in Firebase**, but **source is outside this repo**. Phase 1 will create a local `functions/` project that can be deployed alongside (or merged with) the existing remote Functions.

### High-frequency pain points (cost drivers)

1. **Driver live location → full Firestore `users` document `.set()`**
   - `driver/lib/controllers/dash_board_controller.dart` → `_startBackgroundLocationUpdates()`
   - On every GPS move (≥ `Constant.driverLocationUpdate` meters, default **`50`**, loaded from `settings/DriverNearBy`)
   - Pattern: `getUserProfile` (read) + `updateUser` (full doc write)
   - Fans out to all `users/{uid}.snapshots()` listeners

2. **Customer live tracking listens to driver user doc**
   - `customer/lib/controllers/live_tracking_controller.dart` → nested `restaurant_orders` + `users/{driverId}` snapshots
   - Location fields drive map updates

3. **Driver self-map also consumes `users.location` via Firestore listener**
   - `driver/lib/controllers/home_controller.dart` reads `driverModel.location` / `rotation` from user snapshot

4. **Online/offline**
   - `driver/lib/app/dash_board_screen/dash_board_screen.dart` toggles `isActive` via Firestore `updateUser`
   - No heartbeat / TTL presence today

5. **OTP**
   - Client-generated OTP, passed in GetX args, client verify (customer/driver/restaurant)
   - MSG91 WhatsApp send from client

6. **FCM security**
   - `*/lib/constant/send_notification.dart` downloads service-account JSON from `Constant.jsonNotificationFileURL` (`settings/notification_setting.serviceJson`)
   - Must move to Cloud Functions (dedicated cleanup phase)

7. **Order dispatch writer**
   - Apps consume/remove `orderRequestData`; **no writer found in this repo**
   - Phase 6 must STOP unless writer is found later

### Consumers of `users.location` / `rotation` (must update safely in Phase 2–4)

| Consumer | App | File | Notes |
|----------|-----|------|-------|
| Location writer | Driver | `dash_board_controller.dart` | Stop Firestore GPS writes |
| Self map | Driver | `home_controller.dart`, `home_screen.dart` | Prefers local `Constant.locationDataFinal` in places; still uses Firestore location |
| Live tracking | Customer | `live_tracking_controller.dart`, `live_tracking_screen.dart` | Primary cross-app reader |
| Model fields | All | `models/user_model.dart` | Keep fields; stop high-frequency writes |
| Vendor/address `location` | Customer | many screens | **Unrelated** (addresses/vendors) — do not change |

**Decision:** Do **not** delete Firestore `location`/`rotation` fields. Stop updating them on GPS ticks. Optionally write a rare “last known” snapshot (e.g. on go-offline) later if needed. Prefer Redis for live values.

---

## 1. Current Architecture

```
Customer Flutter  ──┐
Driver Flutter    ──┼──► Firebase Auth
Restaurant Flutter──┘         │
                              ▼
                         Cloud Firestore
                    (orders, users, menu, wallet,
                     chat, settings, GPS on users…)
                              │
                    FCM send from Flutter clients
                    (SA JSON downloaded from URL)
                              │
              Remote CF only: deleteUser (source not in repo)
```

---

## 2. Target Architecture

```
Customer / Driver / Restaurant Flutter
              │
              │  Firebase Auth ID token
              ▼
     Cloud Functions (HTTPS / Callable)   ◄── NEW in repo: functions/
              │
      ┌───────┴────────┐
      ▼                ▼
   Redis            Firestore
 (ephemeral)      (durable SoT)
  - location       - profiles
  - presence       - orders
  - OTP/rl         - wallet
  - (later cache)  - chat history
                   - menu CRUD
```

**Rules**
- Flutter **never** connects to Redis.
- Redis credentials **only** in Functions secrets / env.
- Firestore remains source of truth for durable data.
- Redis failure must not corrupt Firestore; degrade gracefully.

---

## 3. Files That Will Change (by phase)

### Phase 1 — Backend foundation (new)
| Path | Action |
|------|--------|
| `functions/` | **Create** Node.js + TypeScript Firebase Functions project |
| `functions/package.json` | Create |
| `functions/tsconfig.json` | Create |
| `functions/src/index.ts` | Export HTTP/callable functions |
| `functions/src/redis/redis_client.ts` | Redis connection singleton |
| `functions/src/redis/redis_service.ts` | `setDriverLocation`, `getDriverLocation`, `setDriverPresence`, `getDriverPresence`, `removeDriverPresence` |
| `functions/src/auth/verify_token.ts` | Verify Firebase ID token + role checks |
| `functions/src/health/redis_health.ts` | Health/test endpoint (auth-protected or admin-only) |
| `firebase.json` (repo root) | Create Functions + (optional) FlutterFire coexistence config |
| `.gitignore` (root or functions) | Ensure `.env`, secrets, `lib/` JS build artifacts handled |
| `.env.example` | Document `REDIS_URL` / host / port / password — **no real secrets** |

**Flutter apps:** untouched in Phase 1.

### Phase 2 — Driver live location
| Path | Action |
|------|--------|
| `functions/src/drivers/update_location.ts` | New HTTPS/callable: auth as driver → Redis |
| `functions/src/drivers/get_location.ts` | New: authorized read |
| `driver/lib/services/driver_realtime_api.dart` | **New** thin HTTPS client (Auth header only) |
| `driver/lib/controllers/dash_board_controller.dart` | Call API instead of Firestore location `updateUser` |
| `driver/lib/constant/constant.dart` | Optional API base URL from settings (not Redis secrets) |
| `driver/lib/controllers/home_controller.dart` | Prefer local GPS / Redis-backed path for map; stop depending on Firestore GPS churn |

### Phase 2A — Rate control
| Path | Action |
|------|--------|
| `driver/.../dash_board_controller.dart` | Debounce / min interval if needed |
| Document decision in this plan (append) | Keep or adjust `driverLocationUpdate` (meters) |

### Phase 3 — Presence
| Path | Action |
|------|--------|
| `functions/src/drivers/presence.ts` | set/get/remove + TTL refresh with location |
| `driver/.../dash_board_screen.dart` | On toggle: Firestore `isActive` **and** CF presence |
| `driver/.../dash_board_controller.dart` | Heartbeat via location updates |
| `restaurant/...` (later, minimal) | Optional CF to list online drivers — **only if** we replace `getAvalibleDrivers` hot path |

### Phase 4 — Customer tracking
| Path | Action |
|------|--------|
| `customer/lib/services/driver_tracking_api.dart` | **New** authorized location poll/stream client |
| `customer/lib/controllers/live_tracking_controller.dart` | Keep order Firestore snapshot; **remove** nested `users/{driverId}` location dependency; poll/subscribe CF; cancel timers/subscriptions in `onClose` |
| `functions/.../get_location.ts` | Authorize: customer owns order OR assigned restaurant |

### Phase 5 — OTP
| Path | Action |
|------|--------|
| `functions/src/otp/send_otp.ts`, `verify_otp.ts` | Redis TTL + rate limit + MSG91 server-side |
| `customer/driver/restaurant` phone + otp controllers | Call CF; stop client OTP generation/compare |
| `*/services/msg91_whatsapp_service.dart` | Stop direct send from client **or** leave unused |

### Phase 6 — Dispatch
**Gate:** Search again for `orderRequestData` writer.  
If missing → **STOP** with report; no invented dispatch.

### Phase 7 — Cache (IN PROGRESS / ACTIVE)
Menu cache already shipped (`menu:{vendorId}`, owner keys, `onVendorProductWrite`). Extending with `v1:` settings/catalog/stats/track-authz caches, Laravel Redis for settings boot, admin dashboard aggregation stats. Legacy driver/OTP/menu keys unchanged.

### FCM security cleanup (after Phase 1 foundation; preferably before/with Phase 5)
| Path | Action |
|------|--------|
| `functions/src/notifications/send_fcm.ts` | Server-side FCM with Admin SDK |
| `*/constant/send_notification.dart` | Replace with CF call; remove SA JSON download |

---

## 4. New Backend / Cloud Functions Files Required

```
functions/
  package.json
  tsconfig.json
  src/
    index.ts
    config.ts                 # reads secrets
    redis/
      redis_client.ts
      redis_service.ts
    auth/
      verify_token.ts
      authorize.ts
    drivers/
      update_location.ts
      get_location.ts
      presence.ts
    health/
      redis_health.ts
    otp/                      # Phase 5
      send_otp.ts
      verify_otp.ts
    notifications/            # FCM cleanup
      send_fcm.ts
  .env.example
```

**Runtime recommendation:** Node.js 20 + TypeScript + `firebase-functions` v2 HTTPS callables + `ioredis` (or `redis` package).  
**Region:** `us-central1` (matches existing `deleteUser` URL).

**Coexistence with remote `deleteUser`:** Deploy new functions into the same project without deleting existing remote functions. Do not overwrite `deleteUser` unless we obtain its source.

---

## 5. Redis Provider / Configuration Required

### Provider options (choose before Phase 1 deploy)
- Managed Redis (Upstash / Redis Cloud / Memorystore) — preferred for production
- Local Redis for development only

### Secrets (Functions only — Firebase secrets / `.env` local)
```
REDIS_URL=redis://:...          # preferred single URL
# OR
REDIS_HOST=
REDIS_PORT=
REDIS_PASSWORD=
```

**Never** place these in:
- Flutter apps, `pubspec.yaml`, `google-services.json`, `GoogleService-Info.plist`, Android/iOS resources, client env files shipped in APK/IPA

### Key design (initial)
| Key | Type | TTL | Purpose |
|-----|------|-----|---------|
| `driver:{id}:location` | Hash `{lat,lng,heading,ts}` | 90s | Live GPS |
| `drivers:geo` | GEO | refreshed on update | Nearby (Phase 6+) |
| `driver:{id}:online` | String `1` | 90s | Presence |
| `zone:{zoneId}:drivers:online` | Set | membership | **Optional** — only if zoneId reliably on driver |
| `otp:{e164}` | Hash (hashed OTP) | 300s | Phase 5 |
| `rl:otp:{e164}` | Counter | ~15m | Phase 5 |

---

## 6. Driver Location Flow (Phase 2)

```
Driver GPS (package:location, distanceFilter = driverLocationUpdate)
    → dash_board_controller (only if isActive)
    → HTTPS Callable/HTTP updateDriverLocation
         Auth: Firebase ID token
         AuthZ: uid == driverId AND role == driver
    → redis_service.setDriverLocation + GEOADD
    → TTL 90s refresh

Firestore users doc: NOT updated with lat/lng/heading on each tick
```

**Local UI:** Driver map may use `Constant.locationDataFinal` (already set in controller) to avoid reading Redis for self-view.

**Cost effect (qualitative):** Eliminates 1 Firestore read + 1 full-doc write per GPS event while online, and stops listener fan-out of full user docs for location churn.

---

## 7. Driver Presence Flow (Phase 3)

```
Toggle Online:
  → Firestore update isActive=true (durable audit — KEEP)
  → CF setDriverPresence (Redis TTL 90s)
  → Start location updates (also refresh presence)

Toggle Offline:
  → Firestore isActive=false
  → CF removeDriverPresence
  → Stop treating location as publishable

Heartbeat:
  → Each successful location update refreshes presence TTL
  → If app killed: Redis keys expire → appears offline to real-time consumers
```

---

## 8. Customer Tracking Flow (Phase 4)

```
LiveTrackingController:
  KEEP: restaurant_orders/{orderId}.snapshots()  → status, vendor, address, driverID
  REMOVE: nested users/{driverId}.snapshots() for GPS

  ADD: Timer / short poll OR streaming endpoint:
       getDriverLocation(orderId) via CF
       AuthZ: order.authorID == uid OR privileged roles
       If Redis miss / TTL expired → show “location unavailable”, do NOT invent stale coords

  onClose: cancel order subscription + location poll/timer (fix leak)
```

---

## 9. Security Considerations

| Requirement | Approach |
|-------------|----------|
| No Redis credentials in clients | Secrets only in Functions |
| Verify Auth tokens | `admin.auth().verifyIdToken` |
| Driver can only write own location | `token.uid === driverId` + role check from Firestore `users/{uid}.role` |
| Customer can only read location for own active order | Load order; verify `authorID` / assignment |
| Restaurant access | Verify vendor ownership / order.vendorID |
| OTP not returned to client | Send-only; verify returns success/fail |
| No OTP in logs | Redact |
| FCM SA key | Move to Functions Admin SDK; remove client download |
| Trust boundaries | Never trust client-supplied role; read from Firestore |

---

## 10. Firebase Cost Reduction Strategy

| Workload | BEFORE | AFTER | Cost impact (qualitative) |
|----------|--------|-------|---------------------------|
| Driver GPS | Firestore read+full write every ≥50m move; listeners re-read large user docs | Redis set + TTL; no Firestore write per tick | **Largest write reduction** |
| Customer tracking | Continuous user-doc snapshots | Order snapshot + lightweight location fetch | **Large listener/read reduction** |
| Presence | Firestore flag only (stale) | Redis TTL (+ keep Firestore flag for audit) | Better accuracy; fewer availability queries later |
| OTP | N/A Firestore (client) | Redis — not a Firestore cost item; security win | Security first |
| Menu/settings cache | Many one-shot/geo reads | Phase 7 only if measured | Optional |

**Do not claim exact $ savings** without production usage metrics / Firebase console data.

---

## 11. Rollback Strategy

| Phase | Rollback |
|-------|----------|
| 1 | Undeploy new functions; remove `functions/` if needed; apps unchanged |
| 2 | Feature flag / settings: `useRedisDriverLocation=false` → restore Firestore location writes in `dash_board_controller` |
| 3 | Stop calling presence CF; keep Firestore `isActive` only |
| 4 | Re-enable nested user snapshot in `live_tracking_controller` |
| 5 | Re-enable client OTP temporarily (not preferred) |
| Data | Redis ephemeral — wipe safe; Firestore remains intact |

Keep dual-write **briefly** only if needed for canary (location to Redis + optional rare Firestore) — prefer hard cut of GPS Firestore writes once CF+Redis proven, with flag for emergency rollback.

---

## 12. Testing Strategy

### After every phase
- `npm run build` (functions)
- Flutter `dart analyze` on touched apps
- Manual smoke: login, core flows listed below

### Customer
Login, browse, menu, cart, checkout, order, **tracking**, notifications

### Driver
Login, online/offline, location, background location, accept, delivery status, notifications

### Restaurant
Login, incoming orders, accept/reject, prep, menu, notifications

### Redis-specific (from Phase 2+)
Location write/read, TTL expiry, presence expiry, multi-driver, tracking auth rejection, Redis down graceful behavior

### Failure behavior (define in code comments + this plan)
| Failure | Behavior |
|---------|----------|
| Redis down on location write | Return 503; driver keeps local map via `locationDataFinal`; **do not** spam Firestore as silent fallback unless flag enabled |
| Redis miss on tracking | UI: location temporarily unavailable |
| CF down | Same; no Firestore corruption |
| Driver app killed | Presence/location TTL expire |
| Customer disconnect | Poll stops; order status still via Firestore when reopened |

---

## 13. Implementation Order (strict)

| Phase | Scope | Stop condition |
|-------|-------|----------------|
| **0** | Audit + this plan | DONE |
| **1** | `functions/` + Redis service + health | **DONE** — compile OK; set Upstash `REDIS_URL` secret before deploy/ping |
| **2** | Driver location → Redis | **DONE** — GPS no longer full user `.set` when `useRedisDriverLocation=true` |
| **2A** | Throttle/debounce decision | **DONE** — keep 50m filter; 8s min Redis publish; 45s heartbeat |
| **3** | Presence TTL | **DONE** — Redis `driver:{id}:online` + Firestore `isActive` retained; no zone set |
| **4** | Customer tracking location from Redis | **DONE** — order Firestore; GPS via `getDriverLocation` poll; cleanup onClose |
| **5** | OTP + rate limit | **DONE** — server OTP hash in Redis TTL 300s; MSG91 server-side; client key removed |
| **6** | Dispatch | **STOPPED** — `orderRequestData` writer not in this repository |
| **7** | Cache | **IN PROGRESS** — menu live; settings/catalog/stats/authz/`v1:` + Laravel Redis |
| **FCM** | Move send to Functions | Remove SA from client path |

---

## 14. Explicit Non-Goals

- Do not migrate wallet, orders, chat history, menu SoT, auth, payouts to Redis
- Do not connect Flutter to Redis
- Do not invent `orderRequestData` dispatch writer
- Do not increase GPS frequency because Redis is faster
- Do not unrelated refactors

---

## 15. Confirmation Checklist (for you)

Before Phase 1 starts, please confirm:

1. [ ] Approve this plan (`REDIS_IMPLEMENTATION_PLAN.md`)
2. [ ] Approve creating repo-root `functions/` (TypeScript, `us-central1`)
3. [ ] Confirm Redis provider preference (Upstash / Redis Cloud / Memorystore / local-dev-only for now)
4. [ ] Confirm we may leave existing remote `deleteUser` untouched
5. [ ] Confirm Phase 1 should **not** change Flutter app behavior yet

---

**PHASE 7 ACTIVE.** Menu Redis cache + Flutter local cache shipped; settings/catalog/dashboard/track-authz/`v1:` keys and Laravel Redis boot cache are being added. Do not FLUSHALL (would drop live driver GPS/OTP).

### Phase 7 cache families (current)

| Candidate | Pattern | Redis? | Keys / notes |
|-----------|---------|--------|--------------|
| Menu | CF `getVendorMenu` / owner + `onVendorProductWrite` | **Yes** | Legacy `menu:{vendorId}` (+ owner/lock); `menuVersion` CF-only |
| Settings | Boot bundle + Laravel openai/globalSettings | **Yes** | `v1:settings:*` |
| Catalog | Categories, zones, banners, attributes, tax | **Yes** | `v1:catalog:*` |
| Track authz | `getDriverLocation` order check | **Yes** | `v1:order:{id}:track` TTL 45s |
| Dashboard | Admin count aggregations | **Yes** | `v1:stats:dashboard` TTL 60s |
| Coupons / geo listing | Still Firestore | Deferred | Geo stream stays realtime |

Rollback: feature flags → Firestore; delete only `v1:*` on corruption; never FLUSHALL.

### Phase 6 gate result
Searched entire monorepo for writers of `orderRequestData`.

| Finding | Detail |
|---------|--------|
| **Writer that ADDS to `orderRequestData`** | **Not found** |
| Consumers | Driver app reads/removes on accept/reject (`home_controller`, `home_screen_multiple_order_controller`, `deliver_order_controller`) |
| Preserve-on-toggle | `dash_board_controller.setAvailableStatus` copies existing arrays when updating `isActive` |
| Model fields only | `user_model.dart` in customer/driver/restaurant |
| In-repo assignment | Restaurant self-delivery assigns via `inProgressOrderID` + order `driverID` (manual), not `orderRequestData` |
| Backend/admin package | Not present (only `customer/`, `driver/`, `restaurant/`, `functions/`) |

**No Redis dispatch queue / GEO claim logic was implemented** (would invent missing product behavior).

#### Integration required (outside this repo)
Whoever currently pushes order IDs into driver `users.orderRequestData` (likely admin panel or remote Cloud Function not in this tree) should later:
1. Prefer Redis GEO + presence for candidate drivers
2. Atomically claim/assign
3. Still write durable result to Firestore (`restaurant_orders` status + driver fields / `orderRequestData` if kept for compatibility)

### Phase 5 notes (OTP)
- Callables: `sendWhatsAppOtp`, `verifyWhatsAppOtp` (no Firebase Auth required for signup)
- Redis: `otp:{phone}` hashed OTP TTL 300s; `rl:otp:send:{phone}` max 5/15m; `rl:otp:verify:{phone}` max 10/15m
- OTP never returned to Flutter / never logged
- MSG91 credentials moved to Secret Manager; client `Msg91WhatsappService` stubbed
- Apps: customer / driver / restaurant use `OtpApi`
- Recommend rotating MSG91 auth key (it was previously embedded in Flutter source)

### Phase 4 notes (customer tracking)
- Order status: still `restaurant_orders` Firestore snapshots
- Driver GPS: Redis via `getDriverLocation` every 5s (not `users/{driverId}` snapshots)
- Redis miss/TTL expiry: banner “location temporarily unavailable”; does not treat stale coords as current
- Listeners/timers cancelled in `onClose`
- Rollback: `Constant.useRedisDriverTracking = false` (legacy user-doc listener)

### Phase 3 notes (presence)
- Firestore `users.isActive` still written on toggle (durable)
- Redis `driver:{id}:online` TTL ~90s via `setDriverPresence` / refreshed by location updates
- Offline → `clearDriverPresence` also removes Redis location + geo member
- Zone set `zone:{zoneId}:drivers:online` **not** added (restaurant drivers are vendor-scoped via Firestore `getAvalibleDrivers`; zone membership not reliable enough for dispatch yet)
- Restaurant app unchanged this phase (still filters `isActive` in Firestore)
- Rollback: `Constant.useRedisDriverPresence = false`

### Phase 2A decision (location rate control)

| Setting | Decision | Reason |
|---------|----------|--------|
| GPS `distanceFilter` | **Keep** admin `driverLocationUpdate` (default **50m**) | Do not increase GPS/CF load because Redis is faster; do not raise meters blindly (hurts tracking) |
| Redis publish min interval | **8 seconds** + coalesce latest pending | Cuts burst CF calls when GPS delivers several fixes quickly |
| In-flight handling | Coalesce latest (not drop) | Avoid losing newest fix while a publish is in progress |
| Heartbeat while `isActive` | **45 seconds** re-publish last known | Redis TTL ~90s; distanceFilter is silent when nearly stationary |
| Local map UI | Still updates on every GPS event via `locationDataFinal` | No UX regression for driver self-map |

Code: `driver/lib/controllers/dash_board_controller.dart`

### Phase 2 notes
- Rollback: set `Constant.useRedisDriverLocation = false` in `driver/lib/constant/constant.dart`
- Customer live map still reads Firestore `users.location` until Phase 4 (may appear stale for GPS)
- Deployed callables: `updateDriverLocation`, `getDriverLocation`, `setDriverPresence`, `clearDriverPresence`, `getDriverPresence`, `redisHealth`
