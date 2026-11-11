# Redis + Firebase Load Report — Tangzo Food Delivery

**Date:** 22 Sep 2026  
**Project:** `tangzo-apps`  
**Scope:** Phases 0–7 (implemented Redis realtime layer)  
**Language:** Hinglish summary + technical detail  

---

## 1. Executive summary (seedha jawab)

| Sawal | Jawab |
|-------|--------|
| Firebase load kitna % kam hua? | **Exact % nahi maap sakte** bina production Firebase Usage metrics ke. Code se: **sabse bada GPS write storm hata diya** — yehi pehle Firebase ko sabse zyada maar raha tha. Practical estimate: online drivers ke liye **location-related Firestore load ka majority (roughly ~70–90% of that path)** Redis pe shift ho sakta hai — **poori app ka total Firebase load itna nahi**, kyunki orders/menu/wallet/chat ab bhi Firestore pe hain. |
| Firebase ab kitna % “jhel” lega? | Same infra pe **zyada concurrent online drivers** sustain ho sakte hain, kyunki har 50m GPS pe full `users` document write band ho gaya (flags ON hone par). Poori marketplace ka ceiling ab bhi orders, geo restaurant listing, aur settings listeners se bound hai. |
| TTL kya hai? | Location/presence **90s**, OTP **300s**, OTP RL **900s**, menu **1200s**, menu lock **10s**, settings **600s**, catalog **900s**, track authz **45s**, dashboard stats **60s**. |
| Cache penetration / Bloom filter? | **Bloom filter nahi.** Phase 7 cache **ab implement** (menu already live; settings/catalog/stats/`v1:` keys). Protection: NX locks, negative cache, OTP rate limits, location coalesce + TTL, tracking `null = unavailable`. |

---

## 2. Firebase pe pehle kya load tha (high-frequency)

### 2.1 Driver live GPS (sabse heavy)

**Pehle:**
```
GPS move (≥ ~50m)
  → Firestore getUserProfile (READ)
  → users/{driverId} full document .set() (WRITE)
  → saare listeners (driver home, dashboard, customer tracking) ko update
```

Yeh **continuous** tha jab driver `isActive == true`.

**Ab (Redis ON):**
```
GPS move
  → Cloud Function updateDriverLocation
  → Redis driver:{id}:location (+ GEO) + presence refresh
  → Firestore users doc GPS tick pe NOT written
```

### 2.2 Customer live tracking

**Pehle:** `users/{driverId}` snapshot — har GPS write pe listener cost.  
**Ab:** Order status Firestore; location Redis poll (5s) via `getDriverLocation`.

### 2.3 Jo Firebase pe hi rehta hai (load kam nahi hua)

- Auth, orders, wallet, chat history, menu CRUD, coupons, settings, restaurant geo listing  
- Driver `isActive` toggle (durable Firestore write — intentional)

Isliye: **“Firebase 80% kam ho gaya” poori app ke liye claim galat hoga.**  
Sahi claim: **live location / tracking path ka Firestore churn dramatically kam.**

---

## 3. Kitna % tak Firebase “jhel” lega? (estimate, not measured)

### 3.1 Honest framing

| Metric | Status |
|--------|--------|
| Exact Firebase bill % reduction | **Unknown** — console usage/billing data is repo mein nahi |
| Exact QPS before/after | **Unknown** — production telemetry nahi li |
| Architecture-based estimate | Neeche |

### 3.2 Path-wise estimate (flags ON maanke)

| Path | Firestore load change | Rough share of *realtime* pain |
|------|----------------------|--------------------------------|
| Driver GPS full-doc writes | **~Eliminated** on each tick | **Very high** (often #1) |
| Customer nested user listeners | **Eliminated** for GPS | **High** while tracking |
| Presence | Small (toggle only); Redis TTL for liveness | Medium (correctness > cost) |
| OTP | Firestore pe pehle bhi nahi tha | Security win |
| Orders / menu / home geo | **Unchanged** | Can dominate at scale later |

### 3.3 “Kitna % jhel lega” ka practical matlab

Same Firebase project pe:

- **100 → 1,000 online drivers:** pehle GPS writes linearly explode; ab Redis absorb karta hai → Firebase is path pe bottleneck kam.  
- **10,000+ drivers:** Firebase ab bhi orders + restaurant geo streams + settings se load lega; Redis location layer alag scale karti hai.  
- **Poori app capacity:** Redis se ~**location realtime headroom bahut badh jati hai**; overall app capacity ka exact % **metrics ke bina claim mat karo**.

**Recommended next step for real %:** Firebase Console → Usage (Firestore reads/writes) compare 7 days before vs after flags `true` + production traffic.

---

## 4. TTL report (exact values from code)

Source: `functions/src/config.ts` + Flutter controllers.

| Key / concern | TTL / interval | Purpose |
|---------------|----------------|---------|
| `driver:{driverId}:location` | **90 seconds** | Live GPS; expire = “not current” |
| `driver:{driverId}:online` | **90 seconds** | Presence; app kill → auto offline in Redis |
| `drivers:geo` member | Refreshed on each location write (no separate soft TTL on member; removed on clear) | Nearby index (future dispatch) |
| `otp:{phone}` (SHA-256 hash) | **300 seconds (5 min)** | OTP one-time verify |
| `rl:otp:send:{phone}` | **900 seconds (15 min)** | Max **5** sends |
| `rl:otp:verify:{phone}` | **900 seconds (15 min)** | Max **10** verifies |

### Client-side intervals (TTL nahi, lekin related)

| Control | Value |
|---------|-------|
| GPS `distanceFilter` | ~**50 meters** (`driverLocationUpdate`) |
| Min Redis publish interval | **8 seconds** (coalesce) |
| Heartbeat while online | **45 seconds** (90s TTL ko refresh) |
| Customer location poll | **5 seconds** |

**Design note:** Heartbeat **45s** < location TTL **90s**, taaki slow/stationary driver pe Redis key expire na ho.

---

## 5. Cache penetration / Bloom filter / rate limiting

### 5.1 Bloom filter

| Item | Status |
|------|--------|
| Bloom filter | **NOT implemented** |
| Why | Phase 7 cache **active** (menu + `v1:` settings/catalog/stats). Mitigation = NX locks, short negative cache, TTL; not Bloom. Ephemeral location/presence/OTP keys remain separate from CDN-style caches. |

### 5.2 Jo protection **implement** hai

| Threat | Mitigation in this project |
|--------|----------------------------|
| OTP brute force / spam | **Rate limiting** in Redis: 5 send / 15m, 10 verify / 15m per phone |
| OTP leak to client | OTP **never returned**; only hash in Redis; peppered SHA-256 |
| Stale GPS as “live” | TTL **90s**; customer pe Redis miss → **location unavailable** (invent nahi) |
| GPS/CF stampede | **8s min interval** + in-flight **coalesce** (latest pending only) |
| Driver offline / app kill | Presence + location keys expire; `clearDriverPresence` deletes keys |
| Unauthorized location read | CF checks Auth + order ownership (`authorID` + assigned `driverID`) |
| Redis down | Location publish fails soft (log); Firestore GPS **silent fallback nahi** (flag path); tracking shows unavailable |
| Menu cache stampede / penetration | **N/A** — menu Redis cache nahi |

### 5.3 Cache penetration (agar future mein menu cache add ho)

Abhi nahi kiya. Agar baad mein `cache:menu:{vendorId}` add karo, tab consider:

1. Short TTL + explicit invalidate on product write  
2. Singleflight / request coalescing on CF  
3. Optional Bloom / negative cache for missing vendor IDs  
4. Rate limit per IP/uid on cache-miss endpoints  

**Abhi inme se sirf OTP rate limit + location coalesce maujood hain.**

---

## 6. Feature flags (load reduction tabhi jab ON)

| Flag | File | Must be |
|------|------|---------|
| `useRedisDriverLocation` | `driver/lib/constant/constant.dart` | `true` for GPS Firestore cut |
| `useRedisDriverPresence` | `driver/lib/constant/constant.dart` | `true` for Redis presence |
| `useRedisDriverTracking` | `customer/lib/constant/constant.dart` | `true` for Redis tracking |

**OTP:** flag nahi — hamesha Cloud Functions + Redis.

Agar flags `false` hain, to location/presence/tracking ka Firebase load **pehle jaisa** hai.

---

## 7. Architecture (after Redis)

```
Driver GPS / Online
        ↓
Cloud Functions (us-central1, codebase redis-realtime)
        ↓
Upstash Redis  ── TTL 90s location/presence; OTP 300s; RL 900s
        ↓
Customer tracking (poll getDriverLocation)

Firestore still:
  orders, profiles, wallet, chat, menu, isActive (durable), settings, geo restaurants
```

Flutter **kabhi** Redis se direct connect nahi karta.

---

## 8. Phase status snapshot

| Phase | Result |
|-------|--------|
| 0–1 Foundation | Done |
| 2 / 2A Location + rate control | Done |
| 3 Presence | Done |
| 4 Customer tracking | Done |
| 5 OTP + RL | Done |
| 6 Dispatch | **Stopped** — `orderRequestData` writer repo mein nahi |
| 7 Optional cache | **Skipped** — clear benefit nahi |
| FCM SA cleanup | **Still remaining** (client ab bhi SA JSON se FCM bhej sakta hai) |

---

## 9. Final takeaways

1. **Firebase “kitna % jhelega”:** location realtime ke liye capacity **bahut improve**; overall app ka exact % **unknown** without console metrics.  
2. **TTL:** location/presence **90s**, OTP **300s**, OTP rate-limit window **900s**.  
3. **Bloom filter:** nahi. **Rate limiting:** OTP pe haan. Location pe coalesce + min interval + TTL.  
4. Flags **`true`** karo warna GPS wala Firebase saving apply nahi hoga.  
5. Real % chahiye ho to Firebase Usage dashboard se before/after compare karo.

---

*Report generated from actual codebase (`functions/src/config.ts`, driver/customer controllers, Redis implementation plan). No invented Firebase pricing.*
