import crypto from "crypto";
import {ensureRedisConnected} from "../redis/redis_client";
import {getOtpPepper, OTP_RATE_LIMIT, REDIS_TTL} from "../config";

function otpKey(phone: string): string {
  return `otp:${phone}`;
}

function sendRlKey(phone: string): string {
  return `rl:otp:send:${phone}`;
}

function verifyRlKey(phone: string): string {
  return `rl:otp:verify:${phone}`;
}

export function normalizePhone(raw: unknown): string {
  const digits = String(raw ?? "").replace(/\D/g, "");
  if (digits.length < 8 || digits.length > 15) {
    throw new Error("Invalid phone number.");
  }
  return digits;
}

function hashOtp(phone: string, otp: string): string {
  return crypto
    .createHash("sha256")
    .update(`${phone}:${otp}:${getOtpPepper()}`)
    .digest("hex");
}

export function generateOtp(): string {
  // 6-digit, never log this value.
  const n = crypto.randomInt(100000, 1000000);
  return String(n);
}

async function bumpRateLimit(
  key: string,
  max: number,
  windowSeconds: number,
): Promise<{allowed: boolean; count: number}> {
  const redis = await ensureRedisConnected();
  const count = await redis.incr(key);
  if (count === 1) {
    await redis.expire(key, windowSeconds);
  }
  return {allowed: count <= max, count};
}

export const otpRedis = {
  async assertSendAllowed(phone: string): Promise<void> {
    const {allowed} = await bumpRateLimit(
      sendRlKey(phone),
      OTP_RATE_LIMIT.maxSendPerWindow,
      REDIS_TTL.otpRateLimitSeconds,
    );
    if (!allowed) {
      throw new Error("Too many OTP requests. Please try again later.");
    }
  },

  async assertVerifyAllowed(phone: string): Promise<void> {
    const {allowed} = await bumpRateLimit(
      verifyRlKey(phone),
      OTP_RATE_LIMIT.maxVerifyPerWindow,
      REDIS_TTL.otpRateLimitSeconds,
    );
    if (!allowed) {
      throw new Error("Too many verification attempts. Please try again later.");
    }
  },

  async storeOtp(phone: string, otp: string): Promise<void> {
    const redis = await ensureRedisConnected();
    const payload = {
      hash: hashOtp(phone, otp),
      createdAt: String(Date.now()),
    };
    await redis.hset(otpKey(phone), payload);
    await redis.expire(otpKey(phone), REDIS_TTL.otpSeconds);
  },

  /**
   * Verifies OTP. On success deletes the key (one-time use).
   * Never returns or logs the OTP.
   */
  async verifyAndConsume(phone: string, otp: string): Promise<boolean> {
    const redis = await ensureRedisConnected();
    const data = await redis.hgetall(otpKey(phone));
    if (!data?.hash) {
      return false;
    }
    const expected = data.hash;
    const actual = hashOtp(phone, otp);
    const ok =
      expected.length === actual.length &&
      crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(actual));
    if (ok) {
      await redis.del(otpKey(phone));
    }
    return ok;
  },
};
