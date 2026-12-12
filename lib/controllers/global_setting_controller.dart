import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/notification_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:get/get.dart';

class GlobalSettingController extends GetxController {
  @override
  void onInit() {
    notificationInit();
    getCurrentCurrency();

    super.onInit();
  }

  Future<void> getCurrentCurrency() async {
    await FireStoreUtils.getSettings();
  }

  NotificationService notificationService = NotificationService();

  void notificationInit() {
    notificationService.initInfo().then((value) async {
      // FCM token write is owned by SplashController (partial update only).
      if (Preferences.getString(Preferences.accessToken).isEmpty) return;
      final token = await NotificationService.getToken();
      await FireStoreUtils.updateFcmTokenIfChanged(
        userId: FireStoreUtils.getCurrentUid(),
        token: token,
      );
    });
  }
}
