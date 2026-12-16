import 'dart:async';
import 'dart:developer';
import 'package:driver/app/auth_screen/login_screen.dart';
import 'package:driver/app/dash_board_screen/dash_board_screen.dart';
import 'package:driver/app/maintenance_mode_screen/maintenance_mode_screen.dart';
import 'package:driver/app/on_boarding_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/auth_service_new.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/notification_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:get/get.dart';

class SplashController extends GetxController {
  @override
  void onInit() {
    // Remove artificial delay - redirect immediately
    redirectScreen();
    super.onInit();
  }

  Future<void> redirectScreen() async {
    if (await FireStoreUtils.isMaintenanceMode() == true) {
      Get.offAll(() => MaintenanceModeScreen());
      return;
    } else {
      if (Preferences.getBoolean(Preferences.isClickOnNotification) != true) {
        if (Preferences.getBoolean(Preferences.isFinishOnBoardingKey) == false) {
          Get.offAll(const OnBoardingScreen());
        } else {
          final authService = AuthServiceNew();
          if (await authService.isLoggedIn()) {
            final userModel = await authService.getCurrentUser();
            if (userModel != null && userModel.role == Constant.userRoleDriver && userModel.active == true) {
              Constant.userModel = userModel;
              final token = await NotificationService.getToken();
              userModel.fcmToken = token;
              await FireStoreUtils.updateFcmTokenIfChanged(
                userId: userModel.id ?? FireStoreUtils.getCurrentUid(),
                token: token,
              );
              await SocketService().connect();
              Get.offAll(const DashBoardScreen());
              return;
            }
          }
          bool isLogin = await FireStoreUtils.isLogin();
          if (isLogin == true) {
            final value = await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid());
            if (value != null) {
              UserModel userModel = value;
              Constant.userModel = userModel;
              log(userModel.toJson().toString());
              if (userModel.role == Constant.userRoleDriver) {
                if (userModel.active == true) {
                  final token = await NotificationService.getToken();
                  userModel.fcmToken = token;
                  await FireStoreUtils.updateFcmTokenIfChanged(
                    userId: userModel.id ?? FireStoreUtils.getCurrentUid(),
                    token: token,
                  );
                  RemoteMessage? initialMessage = await FirebaseMessaging.instance.getInitialMessage();
                  if (initialMessage != null && initialMessage.data['type'] != null) {
                    // handleMessageClick(role: initialMessage.data['chatType'], type: initialMessage.data['type'], isBgApp: true);
                  } else {
                    Get.offAll(const DashBoardScreen());
                  }
                } else {
                  await AuthServiceNew().logout();
                  Get.offAll(const LoginScreen());
                }
              } else {
                await AuthServiceNew().logout();
                Get.offAll(const LoginScreen());
              }
            } else {
              await AuthServiceNew().logout();
              Get.offAll(const LoginScreen());
            }
          } else {
            await AuthServiceNew().logout();
            Get.offAll(const LoginScreen());
          }
        }
      } else {
        final authService = AuthServiceNew();
        final isLoggedIn = await authService.isLoggedIn();
        final userModel = isLoggedIn ? await authService.getCurrentUser() : null;
        if (userModel != null && userModel.role == Constant.userRoleDriver && userModel.active == true) {
          Constant.userModel = userModel;
          final token = await NotificationService.getToken();
          userModel.fcmToken = token;
          await FireStoreUtils.updateFcmTokenIfChanged(
            userId: userModel.id ?? FireStoreUtils.getCurrentUid(),
            token: token,
          );
          await SocketService().connect();
          DashBoardController controller = Get.put(DashBoardController());
          controller.drawerIndex.value = 9;
          Get.offAll(const DashBoardScreen());
        } else {
          await authService.logout();
          Get.offAll(const LoginScreen());
        }
      }
    }
  }
}
