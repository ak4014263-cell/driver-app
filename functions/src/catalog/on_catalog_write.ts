import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {CACHE_FUNCTION_SECRETS, FUNCTIONS_REGION} from "../config";
import {invalidateCatalogForCollection} from "./catalog_cache";

function makeCatalogTrigger(collection: string) {
  return onDocumentWritten(
    {
      document: `${collection}/{docId}`,
      region: FUNCTIONS_REGION,
      secrets: [...CACHE_FUNCTION_SECRETS],
    },
    async () => {
      try {
        await invalidateCatalogForCollection(collection);
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        console.error(`[onCatalogWrite:${collection}]`, message);
      }
    },
  );
}

export const onVendorCategoryWrite = makeCatalogTrigger("vendor_categories");
export const onVendorAttributeWrite = makeCatalogTrigger("vendor_attributes");
export const onZoneWrite = makeCatalogTrigger("zone");
export const onTaxWrite = makeCatalogTrigger("tax");
export const onMenuItemWrite = makeCatalogTrigger("menu_items");
export const onCurrencyWrite = makeCatalogTrigger("currencies");
