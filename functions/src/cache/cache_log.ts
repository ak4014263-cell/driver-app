/**
 * Structured cache metrics — key family only, never PII payloads.
 */

export type CacheLogEvent =
  | "cache_hit"
  | "cache_miss"
  | "cache_fill"
  | "cache_invalidate"
  | "cache_lock_wait"
  | "cache_negative";

export function cacheLog(
  event: CacheLogEvent,
  family: string,
  extra?: Record<string, string | number | boolean | undefined>,
): void {
  const payload: Record<string, unknown> = {
    event,
    family,
    ts: Date.now(),
  };
  if (extra) {
    for (const [k, v] of Object.entries(extra)) {
      if (v !== undefined) {
        payload[k] = v;
      }
    }
  }
  console.log(JSON.stringify(payload));
}
