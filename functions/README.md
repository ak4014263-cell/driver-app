# Tangzo Cloud Functions — Redis realtime layer (Phase 1)

Server-side only. Flutter apps must **not** connect to Redis.

## Stack

- Firebase Functions v2 (TypeScript, Node 20)
- Region: `us-central1`
- Redis: **Upstash** via `REDIS_URL` (`rediss://...`)
- Package: `ioredis`

## Does not include

- `deleteUser` (existing remote function — left untouched)
- Flutter app changes
- Driver location HTTP APIs (Phase 2)
- Presence HTTP APIs (Phase 3) — service methods exist internally

## Setup (local)

1. Create an Upstash Redis database.
2. Copy `.env.example` → `.env` and set `REDIS_URL`.
3. Install & build:

```bash
cd functions
npm install
npm run build
```

4. For deploy, set the secret (do not commit `.env`):

```bash
# From repo root (codebase name is required in --only filter)
firebase functions:secrets:set REDIS_URL
firebase deploy --only functions:redis-realtime

# Or from functions/:
npm run deploy
```

**Why not `functions:redisHealth`?** This project uses codebase `redis-realtime` in root `firebase.json`, so Firebase expects:

`firebase deploy --only functions:redis-realtime`

(or `functions:redis-realtime:redisHealth`).

Optional: `REDIS_HEALTH_ADMIN_UIDS=uid1,uid2` to restrict who can call `redisHealth`.

## Callable: `redisHealth`

- Requires Firebase Auth ID token
- PINGs Redis
- Optional `{ "smoke": true }` write/read/delete of temporary keys
- Never returns Redis credentials

## Redis keys (foundation)

| Key | Purpose | TTL |
|-----|---------|-----|
| `driver:{id}:location` | Live GPS hash | ~90s |
| `drivers:geo` | GEO index | refreshed on update |
| `driver:{id}:online` | Presence | ~90s |

## Security

- No Redis credentials in Flutter / Android / iOS
- Auth required on health endpoint
- Role checks will be enforced on Phase 2+ driver endpoints
