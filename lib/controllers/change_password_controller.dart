import 'package:driver/app/dash_board_screen/dash_board_screen.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/services/auth_service_new.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ChangePasswordController extends GetxController {
  RxBool isLoading = false.obs;
  Rx<TextEditingController> currentPasswordController = TextEditingController().obs;
  Rx<TextEditingController> newPasswordController = TextEditingController().obs;
  Rx<TextEditingController> confirmPasswordController = TextEditingController().obs;

  RxBool currentPasswordVisible = true.obs;
  RxBool newPasswordVisible = true.obs;
  RxBool confirmPasswordVisible = true.obs;

  Future<void> changePassword() async {
    final currentPassword = currentPasswordController.value.text;
    final newPassword = newPasswordController.value.text;
    final confirmPassword = confirmPasswordController.value.text;

    if (currentPassword.isEmpty) {
      ShowToastDialog.showToast("Please enter your current password.".tr);
      return;
    }
    if (newPassword.length < 8) {
      ShowToastDialog.showToast("New password must be at least 8 characters.".tr);
      return;
    }
    if (newPassword != confirmPassword) {
      ShowToastDialog.showToast("Passwords do not match.".tr);
      return;
    }

    try {
      ShowToastDialog.showLoader("Please wait");
      final success = await AuthServiceNew().changePassword(
        oldPassword: currentPassword,
        newPassword: newPassword,
      );
      ShowToastDialog.closeLoader();
      if (success) {
        currentPasswordController.value.clear();
        newPasswordController.value.clear();
        confirmPasswordController.value.clear();
        ShowToastDialog.showToast("Password changed successfully".tr);
        DashBoardController dashBoardController = Get.put(DashBoardController());
        dashBoardController.drawerIndex.value = 0;
        Get.offAll(DashBoardScreen());
      } else {
        ShowToastDialog.showToast("Failed to change password. Please check your current password.".tr);
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast('An error occurred');
    }
  }
}
