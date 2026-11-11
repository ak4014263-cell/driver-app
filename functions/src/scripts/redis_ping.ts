/**
 * Local smoke: PING Upstash Redis using REDIS_URL from functions/.env or the shell.
 * Usage (from functions/):
 *   npm run redis:ping
 *
 * Does not print the URL or password.
 */
import {loadLocalEnv} from "../load_env";
loadLocalEnv();

import {hasRedisConfig} from "../config";
import {closeRedisClient, pingRedis} from "../redis/redis_client";

async function main(): Promise<void> {
  if (!hasRedisConfig()) {
    console.error("FAIL: REDIS_URL (or HOST/PORT/PASSWORD) is not set.");
    console.error("Create functions/.env from .env.example (or export REDIS_URL), then retry.");
    process.exitCode = 1;
    return;
  }

  const result = await pingRedis();
  if (!result.ok) {
    console.error("FAIL: Redis PING failed:", result.error);
    process.exitCode = 1;
  } else {
    console.log(`OK: Redis PING succeeded (${result.latencyMs} ms). Provider target: Upstash.`);
  }

  await closeRedisClient();
}

main().catch((err) => {
  console.error("FAIL:", err instanceof Error ? err.message : err);
  process.exitCode = 1;
});
