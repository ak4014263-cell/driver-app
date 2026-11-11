import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {FUNCTIONS_REGION, MENU_FUNCTION_SECRETS, hasRedisConfig} from "../config";
import {bumpVendorMenuVersion, invalidateVendorMenuCache} from "./menu_cache";

function vendorIdFromData(
  data: Record<string, unknown> | undefined,
): string | null {
  const raw = data?.vendorID ?? data?.vendorId;
  return typeof raw === "string" && raw.trim() ? raw.trim() : null;
}

/**
 * When restaurant/admin changes any product, drop the shared Redis menu
 * and bump vendors.menuVersion so Flutter local caches invalidate too.
 */
export const onVendorProductWrite = onDocumentWritten(
  {
    document: "vendor_products/{productId}",
    region: FUNCTIONS_REGION,
    secrets: [...MENU_FUNCTION_SECRETS],
  },
  async (event) => {
    const before = event.data?.before?.data() as Record<string, unknown> | undefined;
    const after = event.data?.after?.data() as Record<string, unknown> | undefined;
    const vendorId =
      vendorIdFromData(after) ?? vendorIdFromData(before);
    if (!vendorId) {
      return;
    }

    // Skip no-op updates that don't affect the published menu payload.
    if (event.data?.before.exists && event.data?.after.exists) {
      const b = before ?? {};
      const a = after ?? {};
      const relevantKeys = [
        "publish",
        "name",
        "price",
        "disPrice",
        "photo",
        "photos",
        "description",
        "categoryID",
        "veg",
        "nonveg",
        "addOnsTitle",
        "addOnsPrice",
        "item_attribute",
        "product_specification",
        "quantity",
        "taxSetting",
        "takeawayOption",
      ] as const;
      const changed = relevantKeys.some(
        (key) => JSON.stringify(b[key]) !== JSON.stringify(a[key]),
      );
      if (!changed) {
        return;
      }
    }

    try {
      await bumpVendorMenuVersion(vendorId);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[onVendorProductWrite] bump menuVersion failed:", message);
    }

    if (!hasRedisConfig()) {
      console.warn("[onVendorProductWrite] Redis not configured; skipped invalidate.");
      return;
    }

    try {
      await invalidateVendorMenuCache(vendorId);
      console.info(`[onVendorProductWrite] invalidated menu:${vendorId}`);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[onVendorProductWrite] Redis invalidate failed:", message);
    }
  },
);
