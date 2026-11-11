import assert from "node:assert/strict";
import {describe, it} from "node:test";
import {REDIS_TTL} from "../config";

describe("cache TTL constants", () => {
  it("keeps production TTLs for legacy families", () => {
    assert.equal(REDIS_TTL.driverLocationSeconds, 90);
    assert.equal(REDIS_TTL.driverPresenceSeconds, 90);
    assert.equal(REDIS_TTL.otpSeconds, 300);
    assert.equal(REDIS_TTL.otpRateLimitSeconds, 900);
    assert.equal(REDIS_TTL.menuSeconds, 1200);
    assert.equal(REDIS_TTL.menuLockSeconds, 10);
  });

  it("defines new cache family TTLs", () => {
    assert.equal(REDIS_TTL.settingsSeconds, 600);
    assert.equal(REDIS_TTL.catalogSeconds, 900);
    assert.equal(REDIS_TTL.trackAuthzSeconds, 45);
    assert.equal(REDIS_TTL.dashboardStatsSeconds, 60);
    assert.equal(REDIS_TTL.negativeCacheSeconds, 30);
    assert.equal(REDIS_TTL.cacheLockSeconds, 10);
  });
});
