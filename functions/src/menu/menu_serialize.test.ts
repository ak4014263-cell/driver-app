import assert from "node:assert/strict";
import {describe, it} from "node:test";
import {Timestamp} from "firebase-admin/firestore";

/**
 * Mirrors menu_cache serializeValue shape used by Flutter MenuCacheRepository.
 */
function serializeValue(value: unknown): unknown {
  if (value === null || value === undefined) {
    return value;
  }
  if (value instanceof Timestamp) {
    return {
      __type: "timestamp",
      seconds: value.seconds,
      nanoseconds: value.nanoseconds,
    };
  }
  if (value instanceof Date) {
    return {__type: "datetime", iso: value.toISOString()};
  }
  if (Array.isArray(value)) {
    return value.map(serializeValue);
  }
  if (typeof value === "object") {
    const proto = Object.prototype.toString.call(value);
    if (proto === "[object Object]") {
      const out: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
        out[k] = serializeValue(v);
      }
      return out;
    }
    return String(value);
  }
  return value;
}

describe("menu serialize", () => {
  it("encodes Timestamp for Flutter disk cache", () => {
    const ts = new Timestamp(1700000000, 123);
    const out = serializeValue({createdAt: ts, name: "Pizza"}) as Record<
      string,
      unknown
    >;
    assert.deepEqual(out.createdAt, {
      __type: "timestamp",
      seconds: 1700000000,
      nanoseconds: 123,
    });
    assert.equal(out.name, "Pizza");
  });

  it("round-trips JSON without losing product list shape", () => {
    const payload = {
      vendorId: "v1",
      menuVersion: 3,
      cachedAt: Date.now(),
      products: [serializeValue({id: "p1", publish: true})],
    };
    const parsed = JSON.parse(JSON.stringify(payload));
    assert.equal(parsed.menuVersion, 3);
    assert.equal(parsed.products.length, 1);
    assert.equal(parsed.products[0].id, "p1");
  });
});
