import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {CACHE_FUNCTION_SECRETS, FUNCTIONS_REGION} from "../config";
import {onSettingsDocChanged} from "./settings_cache";

const CRITICAL_SETTINGS = new Set([
  "globalSettings",
  "googleMapKey",
  "Version",
  "RestaurantNearBy",
  "DriverNearBy",
  "localisationSettings",
  "restaurant",
  "DineinForRestaurant",
  "home_page_theme",
  "cashbackOffer",
  "privacyPolicy",
  "termsAndConditions",
  "walletSettings",
  "story",
  "adminSettings",
  "referral_amount",
  "placeHolderImage",
  "emailSetting",
  "specialDiscountOffer",
  "AdminCommission",
  "notification_setting",
  "document_verification_settings",
  "scheduleOrderNotification",
  "ContactUs",
  "openai_settings",
  "stripeSettings",
  "razorpaySettings",
  "paypalSettings",
  "paytmSettings",
  "walletSettings",
]);

/**
 * Invalidate Redis settings caches when admin/app writes settings docs.
 */
export const onSettingsWrite = onDocumentWritten(
  {
    document: "settings/{docId}",
    region: FUNCTIONS_REGION,
    secrets: [...CACHE_FUNCTION_SECRETS],
  },
  async (event) => {
    const docId = event.params.docId;
    if (!CRITICAL_SETTINGS.has(docId)) {
      // Still invalidate bundles — cheap and keeps clients fresh.
    }
    try {
      await onSettingsDocChanged(docId);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[onSettingsWrite] invalidate failed:", message);
    }
  },
);
