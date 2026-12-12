import 'package:driver/models/user_model.dart';
import 'package:driver/services/auth_service_new.dart';

/// OTP API backed by Tangzo Self-Hosted Backend (`/auth/otp/send`, `/auth/otp/verify`).
class OtpApi {
  OtpApi._();

  static final AuthServiceNew _auth = AuthServiceNew();

  static Future<String?> sendOtp({required String phoneNumber}) async {
    try {
      await _auth.sendOTP(phoneNumber);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  static Future<bool> verifyOtp({
    required String phoneNumber,
    required String otp,
    String? countryCode,
  }) async {
    try {
      await _auth.verifyOTP(
        phoneNumber: phoneNumber,
        otp: otp,
        countryCode: countryCode,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static String? lastError;

  static Future<UserModel?> verifyOtpAndLogin({
    required String phoneNumber,
    required String otp,
    String? countryCode,
  }) async {
    lastError = null;
    try {
      return await _auth.verifyOTP(
        phoneNumber: phoneNumber,
        otp: otp,
        countryCode: countryCode,
      );
    } catch (e) {
      lastError = e
          .toString()
          .replaceFirst('Exception: Failed to verify OTP: ', '')
          .replaceFirst('Exception: ', '')
          .trim();
      return null;
    }
  }
}
