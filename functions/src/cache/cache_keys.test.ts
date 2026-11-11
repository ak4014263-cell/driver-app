import assert from "node:assert/strict";
import {describe, it} from "node:test";
import {
  CACHE_SCHEMA_VERSION,
} from "../config";
import {
  catalogKey,
  dashboardStatsKey,
  familyFromKey,
  menuKey,
  settingsBundleKey,
  trackAuthzKey,
  vKey,
} from "./cache_keys";

describe("cache_keys", () => {
  it("prefixes new keys with CACHE_SCHEMA_VERSION only", () => {
    assert.equal(CACHE_SCHEMA_VERSION, "v1");
    assert.equal(vKey("settings", "globalSettings"), "v1:settings:globalSettings");
    assert.equal(settingsBundleKey("customer"), "v1:settings:bundle:customer");
    assert.equal(catalogKey("categories"), "v1:catalog:categories");
    assert.equal(trackAuthzKey("abc"), "v1:order:abc:track");
    assert.equal(dashboardStatsKey(), "v1:stats:dashboard");
  });

  it("keeps legacy menu keys unversioned", () => {
    assert.equal(menuKey("vendor1"), "menu:vendor1");
    assert.equal(familyFromKey("menu:vendor1"), "menu");
    assert.equal(familyFromKey("v1:menu:negative:x"), "menu");
    assert.equal(familyFromKey("otp:123"), "otp");
    assert.equal(familyFromKey("driver:x:location"), "driver");
  });
});
