import 'package:driver/app/auth_screen/login_screen.dart';
import 'package:driver/app/change_langauge/change_language_screen.dart';
import 'package:driver/app/change_password_screen/change_password_screen.dart';
import 'package:driver/app/chat_screens/driver_inbox_screen.dart';
import 'package:driver/app/edit_profile_screen/edit_profile_screen.dart';
import 'package:driver/app/help_support_screen/help_support_screen.dart';
import 'package:driver/app/home_screen/home_screen.dart';
import 'package:driver/app/home_screen/home_screen_multiple_order.dart';
import 'package:driver/app/order_list_screen/order_list_screen.dart';
import 'package:driver/app/terms_and_condition/terms_and_condition_screen.dart';
import 'package:driver/app/verification_screen/verification_screen.dart';
import 'package:driver/app/wallet_screen/wallet_screen.dart';
import 'package:driver/app/withdraw_method_setup_screens/withdraw_method_setup_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/controllers/wallet_controller.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/services/auth_service_new.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:driver/themes/custom_dialog_box.dart';
import 'package:driver/utils/dark_theme_provider.dart';

import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/network_image_widget.dart';
import 'package:driver/utils/preferences.dart';
import 'package:driver/widget/translated_text.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

class DashBoardScreen extends StatelessWidget {
  final int? initialDrawerIndex;
  const DashBoardScreen({super.key, this.initialDrawerIndex});

  @override
  Widget build(BuildContext context) {
    final themeChange = Provider.of<DarkThemeProvider>(context);
    return GetX<DashBoardController>(
      init: DashBoardController(),
      initState: (_) {
        if (initialDrawerIndex != null && Get.isRegistered<DashBoardController>()) {
          Get.find<DashBoardController>().drawerIndex.value = initialDrawerIndex!;
        }
      },
      builder: (controller) {
        return Scaffold(
            drawerEnableOpenDragGesture: false,
            appBar: AppBar(
              backgroundColor: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
              titleSpacing: 5,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TranslatedText(
                    'Welcome Back 👋',
                    style: TextStyle(
                      color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                      fontSize: 12,
                      fontFamily: AppThemeData.medium,
                    ),
                  ),
                  TranslatedText(
                    (Constant.userModel ?? controller.userModel.value).fullName(),
                    style: TextStyle(
                      color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                      fontSize: 14,
                      fontFamily: AppThemeData.semiBold,
                    ),
                  )
                ],
              ),
              actions: [
                Visibility(
                  visible: Constant.userModel?.vendorID?.isEmpty == true,
                  child: InkWell(
                      onTap: () async {
                        await Get.to(const WalletScreen(isAppBarShow: true));
                        await controller.getUser();
                      },
                      child: SvgPicture.asset("assets/icons/ic_wallet_home.svg")),
                ),
                const SizedBox(
                  width: 10,
                ),
                InkWell(
                    onTap: () {
                      Get.to(const EditProfileScreen());
                    },
                    child: SvgPicture.asset("assets/icons/ic_user_business.svg")),
                const SizedBox(
                  width: 10,
                ),
              ],
              leading: Builder(builder: (context) {
                return InkWell(
                  onTap: () {
                    Scaffold.of(context).openDrawer();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Container(
                        decoration: ShapeDecoration(
                          color: themeChange.getThem() ? AppThemeData.driverApp600 : AppThemeData.driverApp50,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(120),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: SvgPicture.asset("assets/icons/ic_drawer_open.svg"),
                        )),
                  ),
                );
              }),
            ),
            drawer: const DrawerView(),
            body: controller.drawerIndex.value == 0
                ? Constant.singleOrderReceive == true
                    ? const HomeScreen(
                        isAppBarShow: false,
                      )
                    : const HomeScreenMultipleOrder()
                : controller.drawerIndex.value == 1
                    ? const OrderListScreen()
                    : controller.drawerIndex.value == 2
                        ? const WalletScreen(
                            isAppBarShow: false,
                          )
                        : controller.drawerIndex.value == 3
                            ? const WithdrawMethodSetupScreen()
                            : controller.userModel.value.isAutoVerify == false
                                ? controller.drawerIndex.value == 4
                                    ? const VerificationScreen()
                                    : controller.drawerIndex.value == 5
                                        ? const DriverInboxScreen()
                                        : controller.drawerIndex.value == 6
                                            ? const ChangeLanguageScreen()
                                            : controller.drawerIndex.value == 7
                                                ? HelpSupportScreen()
                                                : controller.drawerIndex.value == 8
                                                    ? const TermsAndConditionScreen(type: "temsandcondition")
                                                    : controller.drawerIndex.value == 9
                                                        ? const TermsAndConditionScreen(type: "privacy")
                                                        : ChangePasswordScreen()
                                : controller.drawerIndex.value == 4
                                    ? const DriverInboxScreen()
                                    : controller.drawerIndex.value == 5
                                        ? const ChangeLanguageScreen()
                                        : controller.drawerIndex.value == 6
                                            ? HelpSupportScreen()
                                            : controller.drawerIndex.value == 7
                                                ? const TermsAndConditionScreen(type: "temsandcondition")
                                                : controller.drawerIndex.value == 8
                                                    ? const TermsAndConditionScreen(type: "privacy")
                                                    : ChangePasswordScreen());
      },
    );
  }
}

class DrawerView extends StatelessWidget {
  const DrawerView({super.key});

  void _closeAndSelect(BuildContext context, DashBoardController controller, int index) {
    ShowToastDialog.closeLoader();
    Navigator.of(context).pop();
    controller.drawerIndex.value = index;
    if (index == 2) {
      controller.getUser();
      if (Get.isRegistered<WalletController>()) {
        Get.find<WalletController>().getWalletTransaction();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeChange = Provider.of<DarkThemeProvider>(context);
    final DashBoardController controller = Get.isRegistered<DashBoardController>()
        ? Get.find<DashBoardController>()
        : Get.put(DashBoardController());
    return Obx(() {
          return Drawer(
            backgroundColor: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
            child: Padding(
              padding: EdgeInsets.only(top: MediaQuery.of(context).viewPadding.top + 20, left: 16, right: 16),
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  Row(
                    children: [
                      ClipOval(
                        child: NetworkImageWidget(
                          imageUrl: Constant.userModel == null ? "" : Constant.userModel!.profilePictureURL.toString(),
                          height: 55,
                          width: 55,
                        ),
                      ),
                      const SizedBox(
                        width: 10,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TranslatedText(
                              (Constant.userModel ?? controller.userModel.value).fullName(),
                              style: TextStyle(
                                color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                                fontSize: 18,
                                fontFamily: AppThemeData.semiBold,
                              ),
                            ),
                            TranslatedText(
                              (Constant.userModel ?? controller.userModel.value).email ?? '',
                              style: TextStyle(
                                color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                                fontSize: 14,
                                fontFamily: AppThemeData.regular,
                              ),
                            )
                          ],
                        ),
                      )
                    ],
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    trailing: Transform.scale(
                      scale: 0.8,
                      child: CupertinoSwitch(
                        value: controller.userModel.value.isActive ?? false,
                        activeTrackColor: AppThemeData.driverApp300,
                        onChanged: (value) async {
                          if (controller.userModel.value.isAutoVerify == false) {
                            if (Constant.isDriverVerification == true) {
                              if (controller.userModel.value.isDocumentVerify == true) {
                                await controller.setAvailableStatus(value);
                              } else {
                                ShowToastDialog.showToast("Document verification is pending. Please proceed to set up your document verification.");
                              }
                            } else {
                              await controller.setAvailableStatus(value);
                            }
                          } else {
                            await controller.setAvailableStatus(value);
                          }
                        },
                      ),
                    ),
                    dense: true,
                    title: TranslatedText(
                      'Available Status',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: TranslatedText(
                      'About App',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                        fontSize: 12,
                        fontFamily: AppThemeData.medium,
                      ),
                    ),
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_home_add.svg",
                      width: 20,
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Home',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      _closeAndSelect(context, controller, 0);
                    },
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_shoping_cart.svg",
                      colorFilter: ColorFilter.mode(AppThemeData.driverApp300, BlendMode.srcIn),
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Orders',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      _closeAndSelect(context, controller, 1);
                    },
                  ),
                  Visibility(
                    visible: Constant.userModel?.vendorID?.isEmpty == true,
                    child: ListTile(
                      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                      contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                      leading: SvgPicture.asset(
                        "assets/icons/ic_wallet.svg",
                        colorFilter: const ColorFilter.mode(AppThemeData.secondary300, BlendMode.srcIn),
                      ),
                      trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                      dense: true,
                      title: TranslatedText(
                        'Wallet',
                        style: TextStyle(
                          color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                          fontFamily: AppThemeData.semiBold,
                        ),
                      ),
                      onTap: () {
                        _closeAndSelect(context, controller, 2);
                      },
                    ),
                  ),
                  Visibility(
                    visible: Constant.userModel?.vendorID?.isEmpty == true,
                    child: ListTile(
                      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                      contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                      leading: SvgPicture.asset(
                        "assets/icons/ic_settings.svg",
                      ),
                      trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                      dense: true,
                      title: TranslatedText(
                        'Withdrawal Method',
                        style: TextStyle(
                          color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                          fontFamily: AppThemeData.semiBold,
                        ),
                      ),
                      onTap: () {
                        _closeAndSelect(context, controller, 3);
                      },
                    ),
                  ),
                  Visibility(
                    visible: (Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false,
                    child: ListTile(
                      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                      contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                      leading: SvgPicture.asset(
                        "assets/icons/ic_notes.svg",
                      ),
                      trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                      dense: true,
                      title: TranslatedText(
                        'Document Verification',
                        style: TextStyle(
                          color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                          fontFamily: AppThemeData.semiBold,
                        ),
                      ),
                      onTap: () {
                        _closeAndSelect(context, controller, 4);
                      },
                    ),
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_chat.svg",
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Inbox',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                        _closeAndSelect(context, controller, 5);
                      } else {
                        _closeAndSelect(context, controller, 4);
                      }
                    },
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: TranslatedText(
                      'App Preferences',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                        fontSize: 12,
                        fontFamily: AppThemeData.medium,
                      ),
                    ),
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_change_language.svg",
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Change Language',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                        _closeAndSelect(context, controller, 6);
                      } else {
                        _closeAndSelect(context, controller, 5);
                      }
                    },
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_light_dark.svg",
                    ),
                    trailing: Transform.scale(
                      scale: 0.8,
                      child: CupertinoSwitch(
                        value: controller.isDarkModeSwitch.value,
                        activeTrackColor: AppThemeData.driverApp300,
                        onChanged: (value) {
                          controller.isDarkModeSwitch.value = value;
                          if (controller.isDarkModeSwitch.value == true) {
                            Preferences.setString(Preferences.themKey, "Dark");
                            themeChange.darkTheme = 0;
                          } else if (controller.isDarkMode.value == "Light") {
                            Preferences.setString(Preferences.themKey, "Light");
                            themeChange.darkTheme = 1;
                          } else {
                            Preferences.setString(Preferences.themKey, "");
                            themeChange.darkTheme = 2;
                          }
                        },
                      ),
                    ),
                    dense: true,
                    title: TranslatedText(
                      'Dark Mode',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: TranslatedText(
                      'Social',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                        fontSize: 12,
                        fontFamily: AppThemeData.medium,
                      ),
                    ),
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_share.svg",
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Share app',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      Share.share(
                          '${'Check out Tangzo, your ultimate food delivery application!'.tr} \n\n${'Google Play:'.tr} ${Constant.googlePlayLink} \n\n${'App Store:'.tr} ${Constant.appStoreLink}',
                          subject: 'Look what I made!');
                    },
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_rate.svg",
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Rate the app',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      final InAppReview inAppReview = InAppReview.instance;
                      inAppReview.requestReview();
                    },
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: TranslatedText(
                      'Legal',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                        fontSize: 12,
                        fontFamily: AppThemeData.medium,
                      ),
                    ),
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_help_support.svg",
                      width: 24,
                      colorFilter: ColorFilter.mode(AppThemeData.driverApp300, BlendMode.srcIn),
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Help & Support',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                        _closeAndSelect(context, controller, 7);
                      } else {
                        _closeAndSelect(context, controller, 6);
                      }
                    },
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_terms_condition.svg",
                      colorFilter: ColorFilter.mode(AppThemeData.driverApp300, BlendMode.srcIn),
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Terms and Conditions',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                        _closeAndSelect(context, controller, 8);
                      } else {
                        _closeAndSelect(context, controller, 7);
                      }
                    },
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_privacyPolicy.svg",
                      colorFilter: const ColorFilter.mode(AppThemeData.danger300, BlendMode.srcIn),
                    ),
                    trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                    dense: true,
                    title: TranslatedText(
                      'Privacy Policy',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                        _closeAndSelect(context, controller, 9);
                      } else {
                        _closeAndSelect(context, controller, 8);
                      }
                    },
                  ),
                  if (Constant.userModel?.provider == 'email')
                    ListTile(
                      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                      contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                      leading: SvgPicture.asset(
                        "assets/icons/ic_lock.svg",
                      ),
                      trailing: const Icon(Icons.keyboard_arrow_right_rounded, size: 24),
                      dense: true,
                      title: TranslatedText(
                        'Change Password',
                        style: TextStyle(
                          color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                          fontFamily: AppThemeData.semiBold,
                        ),
                      ),
                      onTap: () {
                        if ((Constant.userModel?.vendorID?.isEmpty == true || Constant.userModel?.vendorID == null) && Constant.userModel?.isAutoVerify == false) {
                          _closeAndSelect(context, controller, 10);
                        } else {
                          _closeAndSelect(context, controller, 9);
                        }
                      },
                    ),
                  const SizedBox(
                    height: 10,
                  ),
                  ListTile(
                    visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                    contentPadding: const EdgeInsets.only(left: 0.0, right: 0.0),
                    leading: SvgPicture.asset(
                      "assets/icons/ic_logout.svg",
                      colorFilter: const ColorFilter.mode(AppThemeData.danger300, BlendMode.srcIn),
                    ),
                    trailing: const Icon(
                      Icons.keyboard_arrow_right_rounded,
                      size: 24,
                      color: AppThemeData.danger300,
                    ),
                    dense: true,
                    title: TranslatedText(
                      'Log out',
                      style: TextStyle(
                        color: themeChange.getThem() ? AppThemeData.danger300 : AppThemeData.danger300,
                        fontFamily: AppThemeData.semiBold,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      showDialog(
                          context: context,
                          builder: (BuildContext context) {
                            return CustomDialogBox(
                              title: "Log out",
                              descriptions: "Are you sure you want to log out? You will need to enter your credentials to log back in.",
                              positiveString: "Log out",
                              negativeString: "Cancel",
                              positiveClick: () async {
                                await AudioPlayerService.playSound(false);
                                Constant.userModel!.fcmToken = "";
                                await FireStoreUtils.updateUser(Constant.userModel!);
                                await AuthServiceNew().logout();
                                Get.offAll(const LoginScreen());
                              },
                              negativeClick: () {
                                Get.back();
                              },
                              img: Image.asset(
                                'assets/images/ic_logout.gif',
                                height: 50,
                                width: 50,
                              ),
                            );
                          });
                    },
                  ),
                  const SizedBox(
                    height: 20,
                  ),
                  InkWell(
                    onTap: () {
                      showDialog(
                          context: context,
                          builder: (BuildContext context) {
                            return CustomDialogBox(
                              title: "Delete Account",
                              descriptions: "Are you sure you want to delete your account? This action is irreversible and will permanently remove all your data.",
                              positiveString: "Delete",
                              negativeString: "Cancel",
                              positiveClick: () async {
                                ShowToastDialog.showLoader("Please wait");
                                await FireStoreUtils.deleteUser().then((value) {
                                  ShowToastDialog.closeLoader();
                                  if (value == true) {
                                    ShowToastDialog.showToast("Account deleted successfully");
                                    Get.offAll(const LoginScreen());
                                  } else {
                                    ShowToastDialog.showToast("Contact Administrator");
                                  }
                                });
                              },
                              negativeClick: () {
                                Get.back();
                              },
                              img: Image.asset(
                                'assets/icons/delete_dialog.gif',
                                height: 50,
                                width: 50,
                              ),
                            );
                          });
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SvgPicture.asset(
                          "assets/icons/ic_delete.svg",
                          colorFilter: const ColorFilter.mode(AppThemeData.danger300, BlendMode.srcIn),
                        ),
                        const SizedBox(
                          width: 10,
                        ),
                        TranslatedText(
                          'Delete Account',
                          style: TextStyle(
                            color: themeChange.getThem() ? AppThemeData.danger300 : AppThemeData.danger300,
                            fontFamily: AppThemeData.semiBold,
                          ),
                        )
                      ],
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Center(
                    child: TranslatedText(
                      "V : ${Constant.appVersion}",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppThemeData.medium,
                        fontSize: 14,
                        color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                      ),
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                ],
              ),
            ),
          );
        });
  }
}
