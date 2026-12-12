import 'dart:convert';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ForgotPasswordController extends GetxController {
  Rx<TextEditingController> emailEditingController = TextEditingController().obs;
  Rx<TextEditingController> otpEditingController = TextEditingController().obs;
  Rx<TextEditingController> newPasswordEditingController = TextEditingController().obs;

  RxBool otpSent = false.obs;
  RxBool passwordVisible = true.obs;

  Future<void> forgotPassword() async {
    final email = emailEditingController.value.text.trim().toLowerCase();
    if (email.isEmpty) {
      ShowToastDialog.showToast("Please enter a valid email.");
      return;
    }

    try {
      ShowToastDialog.showLoader("Please wait");

      UserModel? userModel = await FireStoreUtils.getUserByEmailRole(email);

      // Only block when we know this account uses Google/Apple (not email/password).
      if (userModel != null &&
          userModel.provider != null &&
          userModel.provider != 'email' &&
          userModel.provider!.isNotEmpty) {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("This email address is not registered with an email and password.");
        return;
      }

      final api = ApiService();
      final response = await api.post(
        '/auth/forgot-password',
        {'email': email},
        needsAuth: false,
      );
      ShowToastDialog.closeLoader();
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['ok'] == false) {
          ShowToastDialog.showToast(decoded['message']?.toString() ?? 'Unable to send recovery OTP.');
          return;
        }
        otpSent.value = true;
        final msg = decoded is Map && decoded['message'] != null
            ? decoded['message'].toString()
            : 'A reset code was sent to your e-mail.';
        ShowToastDialog.showToast(msg);
      } else {
        ShowToastDialog.showToast(api.getErrorMessage(response));
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast('Something went wrong');
    }
  }

  Future<void> resetPassword() async {
    final email = emailEditingController.value.text.trim().toLowerCase();
    final otp = otpEditingController.value.text.trim();
    final newPassword = newPasswordEditingController.value.text;

    if (email.isEmpty) {
      ShowToastDialog.showToast("Please enter a valid email.");
      return;
    }
    if (otp.length != 6) {
      ShowToastDialog.showToast("Please enter the 6-digit code.");
      return;
    }
    if (newPassword.length < 8) {
      ShowToastDialog.showToast("New password must be at least 8 characters.");
      return;
    }

    try {
      ShowToastDialog.showLoader("Please wait");
      final api = ApiService();
      final response = await api.post(
        '/auth/reset-password',
        {
          'email': email,
          'otp': otp,
          'newPassword': newPassword,
        },
        needsAuth: false,
      );
      ShowToastDialog.closeLoader();
      if (api.isSuccess(response)) {
        ShowToastDialog.showToast('Password reset successfully'.tr);
        Get.back();
      } else {
        ShowToastDialog.showToast(api.getErrorMessage(response));
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast('Something went wrong');
    }
  }
}
