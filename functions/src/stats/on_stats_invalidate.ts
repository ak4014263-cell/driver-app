import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {CACHE_FUNCTION_SECRETS, FUNCTIONS_REGION} from "../config";
import {invalidateDashboardStatsCache} from "./dashboard_stats";

function makeStatsInvalidate(document: string) {
  return onDocumentWritten(
    {
      document,
      region: FUNCTIONS_REGION,
      secrets: [...CACHE_FUNCTION_SECRETS],
    },
    async () => {
      try {
        await invalidateDashboardStatsCache();
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        console.error("[onStatsInvalidate]", document, message);
      }
    },
  );
}

export const onOrderStatsWrite = makeStatsInvalidate("restaurant_orders/{id}");
export const onUserStatsWrite = makeStatsInvalidate("users/{id}");
export const onVendorStatsWrite = makeStatsInvalidate("vendors/{id}");
export const onProductStatsWrite = makeStatsInvalidate("vendor_products/{id}");
