import 'package:driver/constant/constant.dart';
import 'package:driver/constant/send_notification.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/services/driver_cashback_service.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:get/get.dart';

class HomeScreenMultipleOrderController extends GetxController {
  Rx<UserModel> driverModel = (Constant.userModel ?? UserModel()).obs;
  RxBool isLoading = true.obs;
  RxInt selectedTabIndex = 0.obs;

  RxList<dynamic> newOrder = [].obs;
  RxList<dynamic> activeOrder = [].obs;
  final Map<String, String> _offerIdsByOrderId = {};

  @override
  void onInit() {
    getDriver();
    super.onInit();
  }

  Future<void> getDriver() async {
    try {
      await _refreshDriverProfile();
      SocketService().onOfferNew((data) {
        if (data is Map && data['order'] is Map<String, dynamic>) {
          final orderId = data['order']['id']?.toString();
          final offerId = data['offerId']?.toString();
          if (orderId != null && orderId.isNotEmpty && offerId != null && offerId.isNotEmpty) {
            _offerIdsByOrderId[orderId] = offerId;
          }
        }
        _refreshDriverProfile();
      });
      SocketService().onOfferClosed((_) => _refreshDriverProfile());
      SocketService().onOrderUpdate((_) => _refreshDriverProfile());
    } catch (e) {
      print("HomeScreenMultipleOrder getDriver error: $e");
    } finally {
      isLoading.value = false;
      update();
    }
  }

  Future<void> _refreshDriverProfile() async {
    try {
      final profile =
          await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid());
      final offers = await FireStoreUtils.getDriverOffers();
      final activeOrders = await FireStoreUtils.getDriverActiveOrders();

      if (profile != null) {
        driverModel.value = profile;
        Constant.userModel = driverModel.value;
      }

      newOrder.clear();
      activeOrder.clear();

      for (final offer in offers) {
        if (offer.id != null && offer.id!.isNotEmpty) {
          if (offer.offerId != null && offer.offerId!.isNotEmpty) {
            _offerIdsByOrderId[offer.id!] = offer.offerId!;
          }
          if (!newOrder.contains(offer.id)) {
            newOrder.add(offer.id);
          }
        }
      }
      if (driverModel.value.orderRequestData != null) {
        for (var element in driverModel.value.orderRequestData!) {
          if (!newOrder.contains(element)) {
            newOrder.add(element);
          }
        }
      }

      for (final active in activeOrders) {
        if (active.id != null && active.id!.isNotEmpty && !activeOrder.contains(active.id)) {
          activeOrder.add(active.id);
        }
      }
      if (driverModel.value.inProgressOrderID != null) {
        for (var element in driverModel.value.inProgressOrderID!) {
          if (!activeOrder.contains(element)) {
            activeOrder.add(element);
          }
        }
      }

      if (driverModel.value.vendorID?.isEmpty == true) {
        if (newOrder.isEmpty == true) {
          await AudioPlayerService.playSound(false);
        } else {
          await AudioPlayerService.playSound(true);
        }
      }
    } catch (e) {
      print("HomeScreenMultipleOrder _refreshDriverProfile error: $e");
    }
  }

  Future<void> acceptOrder(OrderModel currentOrder) async {
    ShowToastDialog.showLoader("Please wait");
    await AudioPlayerService.playSound(false);

    final orderId = currentOrder.id;
    if (orderId == null || orderId.isEmpty) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      return;
    }

    final offerId = currentOrder.offerId ??
        _offerIdsByOrderId[orderId] ??
        await FireStoreUtils.resolveOfferIdForOrder(orderId);
    if (offerId == null || offerId.isEmpty) {
      driverModel.value.orderRequestData?.remove(orderId);
      driverModel.value.inProgressOrderID?.remove(orderId);
      newOrder.remove(orderId);
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      return;
    }

    final accepted = await FireStoreUtils.acceptDriverOffer(offerId);
    if (!accepted) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      await _refreshDriverProfile();
      return;
    }

    _offerIdsByOrderId.remove(orderId);
    driverModel.value.inProgressOrderID ??= [];
    driverModel.value.orderRequestData?.remove(orderId);
    if (!driverModel.value.inProgressOrderID!.contains(orderId)) {
      driverModel.value.inProgressOrderID!.add(orderId);
    }

    currentOrder.status = Constant.driverAccepted;
    currentOrder.driverID = driverModel.value.id;
    currentOrder.driver = driverModel.value;
    final withCashback = await DriverCashbackService.attachIfEligible(
      order: currentOrder,
      driverId: driverModel.value.id ?? '',
    );

    final authorToken = currentOrder.author?.fcmToken;
    if (authorToken != null && authorToken.isNotEmpty) {
      await SendNotification.sendFcmMessage(
          Constant.driverAcceptedNotification, authorToken, {});
    }
    final vendorToken = currentOrder.vendor?.fcmToken;
    if (vendorToken != null && vendorToken.isNotEmpty) {
      await SendNotification.sendFcmMessage(
          Constant.driverAcceptedNotification, vendorToken, {});
    }
    ShowToastDialog.closeLoader();
    final cb = withCashback.driverCashback?.cashbackValue ?? 0;
    if (cb > 0) {
      ShowToastDialog.showToast(
        "${Constant.amountShow(amount: cb.toString())} cashback additional once completed",
      );
    }
    await _refreshDriverProfile();
  }

  Future<void> rejectOrder(OrderModel currentOrder) async {
    ShowToastDialog.showLoader("Please wait");
    await AudioPlayerService.playSound(false);

    final orderId = currentOrder.id ?? '';
    final offerId = currentOrder.offerId ??
        _offerIdsByOrderId[orderId] ??
        await FireStoreUtils.resolveOfferIdForOrder(orderId);

    bool rejected = false;
    if (offerId != null && offerId.isNotEmpty) {
      rejected = await FireStoreUtils.rejectDriverOffer(offerId);
    }
    if (!rejected) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to reject order. Please try again.");
      return;
    }

    _offerIdsByOrderId.remove(orderId);
    currentOrder.rejectedByDrivers?.add(driverModel.value.id);
    await DriverCashbackService.clearForOrder(currentOrder);
    driverModel.value.orderRequestData?.remove(currentOrder.id);
    ShowToastDialog.closeLoader();
    await _refreshDriverProfile();
  }
}
