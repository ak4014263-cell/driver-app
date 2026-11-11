import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, OTP_FUNCTION_SECRETS, REDIS_TTL, hasRedisConfig} from "../config";
import {generateOtp, normalizePhone, otpRedis} from "./otp_redis";
import {sendMsg91WhatsAppOtp} from "./msg91";

/**
 * Public callable (signup users are not authenticated yet).
 * Generates OTP server-side, stores hash in Redis (TTL 300s), sends via MSG91.
 * Does NOT return the OTP to the client.
 */
export const sendWhatsAppOtp = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...OTP_FUNCTION_SECRETS],
  },
  async (request) => {
    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    let phone: string;
    try {
      phone = normalizePhone((request.data as {phoneNumber?: unknown})?.phoneNumber);
    } catch {
      throw new HttpsError("invalid-argument", "Invalid phone number.");
    }

    try {
      await otpRedis.assertSendAllowed(phone);
    } catch (err) {
      throw new HttpsError(
        "resource-exhausted",
        err instanceof Error ? err.message : "Rate limit exceeded.",
      );
    }

    const otp = generateOtp();
    try {
      await otpRedis.storeOtp(phone, otp);
      await sendMsg91WhatsAppOtp(phone, otp);
    } catch (err) {
      const message = err instanceof Error ? err.message : "OTP send failed.";
      console.error("[sendWhatsAppOtp] failed:", message);
      throw new HttpsError("unavailable", message);
    }

    return {
      ok: true,
      expiresInSeconds: REDIS_TTL.otpSeconds,
      // never include otp
    };
  },
);
