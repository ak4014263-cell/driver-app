import 'dart:developer';

import 'package:driver/constant/constant.dart';
import 'package:driver/constant/send_notification.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/controllers/wallet_controller.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:get/get.dart';

class DeliverOrderController extends GetxController {
  RxBool isLoading = true.obs;
  RxBool conformPickup = false.obs;
  RxBool isCompleting = false.obs;

  @override
  void onInit() {
    getArgument();
    super.onInit();
  }

  Rx<OrderModel> orderModel = OrderModel().obs;

  RxInt totalQuantity = 0.obs;

  void getArgument() {
    dynamic argumentData = Get.arguments;
    if (argumentData != null) {
      orderModel.value = argumentData['orderModel'];
      for (var element in orderModel.value.products ?? []) {
        totalQuantity.value += ((element.quantity ?? 0) as num).toInt();
      }
    }
    isLoading.value = false;
  }

  Future<void> completedOrder() async {
    if (isCompleting.value) return;
    isCompleting.value = true;
    ShowToastDialog.showLoader("Please wait");

    try {
      await AudioPlayerService.playSound(false);
      final delivered = await FireStoreUtils.deliverOrder(orderModel.value.id ?? '');
      if (!delivered) {
        ShowToastDialog.showToast("Unable to complete order. Please try again.");
        isCompleting.value = false;
        ShowToastDialog.closeLoader();
        return;
      }
      orderModel.value.status = Constant.orderCompleted;

      // Backend POST /orders/:id/deliver atomically settles driver earnings, COD deductions,
      // and cashback. Refresh authoritative server wallet/profile for UI sync.
      try {
        final freshUser = await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid());
        if (freshUser != null) {
          Constant.userModel = freshUser;
          if (Get.isRegistered<DashBoardController>()) {
            Get.find<DashBoardController>().userModel.value = freshUser;
            Get.find<DashBoardController>().userModel.refresh();
          }
        }
        if (Get.isRegistered<WalletController>()) {
          await Get.find<WalletController>().getWalletTransaction();
        }
      } catch (e, s) {
        log('wallet refresh after deliver failed: $e\n$s');
      }

      try {
        await SendNotification.sendFcmMessage(
          Constant.driverCompleted,
          orderModel.value.author?.fcmToken ?? '',
          {},
        );
      } catch (e, s) {
        log('completion notification failed: $e\n$s');
      }

      try {
        final isFirst = await FireStoreUtils.getFirestOrderOrNOt(orderModel.value);
        if (isFirst == true) {
          await FireStoreUtils.updateReferralAmount(orderModel.value);
        }
      } catch (e, s) {
        log('referral update failed: $e\n$s');
      }
    } catch (e, s) {
      log('completedOrder failed: $e\n$s');
      ShowToastDialog.showToast("Something went wrong. Please try again.");
      isCompleting.value = false;
      ShowToastDialog.closeLoader();
      return;
    } finally {
      ShowToastDialog.closeLoader();
    }

    // Leave deliver screen first so Accept/Reject is not under the loader.
    Get.back(result: Constant.userModel);

    // Free driver AFTER UI is clear — this may trigger next-order assignment.
    try {
      Constant.userModel?.orderRequestData?.remove(orderModel.value.id);
      Constant.userModel?.inProgressOrderID?.remove(orderModel.value.id);
      if (Constant.userModel != null) {
        await FireStoreUtils.updateUser(Constant.userModel!);
      }
    } catch (e, s) {
      log('free driver after complete failed: $e\n$s');
    }

    isCompleting.value = false;
  }
}
