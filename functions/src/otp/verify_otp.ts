import {onCall, HttpsError} from "firebase-functions/v2/https";
import {FUNCTIONS_REGION, OTP_FUNCTION_SECRETS, hasRedisConfig} from "../config";
import {normalizePhone, otpRedis} from "./otp_redis";

/**
 * Public callable — verifies OTP against Redis hash and consumes it.
 * Does not return or log the OTP.
 */
export const verifyWhatsAppOtp = onCall(
  {
    region: FUNCTIONS_REGION,
    secrets: [...OTP_FUNCTION_SECRETS],
  },
  async (request) => {
    if (!hasRedisConfig()) {
      throw new HttpsError("failed-precondition", "REDIS_URL is not configured.");
    }

    const data = (request.data ?? {}) as {phoneNumber?: unknown; otp?: unknown};

    let phone: string;
    try {
      phone = normalizePhone(data.phoneNumber);
    } catch {
      throw new HttpsError("invalid-argument", "Invalid phone number.");
    }

    const otp = String(data.otp ?? "").trim();
    if (!/^\d{6}$/.test(otp)) {
      throw new HttpsError("invalid-argument", "OTP must be a 6-digit code.");
    }

    try {
      await otpRedis.assertVerifyAllowed(phone);
    } catch (err) {
      throw new HttpsError(
        "resource-exhausted",
        err instanceof Error ? err.message : "Rate limit exceeded.",
      );
    }

    try {
      const ok = await otpRedis.verifyAndConsume(phone, otp);
      if (!ok) {
        throw new HttpsError("permission-denied", "Incorrect or expired OTP.");
      }
      return {ok: true, verified: true};
    } catch (err) {
      if (err instanceof HttpsError) {
        throw err;
      }
      console.error("[verifyWhatsAppOtp] failed");
      throw new HttpsError("unavailable", "OTP verification failed.");
    }
  },
);
