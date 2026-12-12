import 'package:driver/constant/constant.dart';
import 'package:driver/controllers/change_password_controller.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:driver/themes/round_button_fill.dart';
import 'package:driver/themes/text_field_widget.dart';
import 'package:driver/utils/dark_theme_provider.dart';
import 'package:driver/widget/translated_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

class ChangePasswordScreen extends StatelessWidget {
  const ChangePasswordScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final themeChange = Provider.of<DarkThemeProvider>(context);
    return GetX(
        init: ChangePasswordController(),
        builder: (controller) {
          return Scaffold(
              body: controller.isLoading.value
                  ? Constant.loader()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TranslatedText(
                            "Change Password",
                            style: TextStyle(
                              fontSize: 24,
                              color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                              fontFamily: AppThemeData.semiBold,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          TranslatedText(
                            "Update your password to keep your account secure.",
                            style: TextStyle(
                              fontSize: 16,
                              color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900,
                              fontFamily: AppThemeData.regular,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          const SizedBox(
                            height: 20,
                          ),
                          TextFieldWidget(
                            title: 'Current Password',
                            controller: controller.currentPasswordController.value,
                            hintText: 'Enter current password',
                            obscureText: controller.currentPasswordVisible.value,
                            prefix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: SvgPicture.asset(
                                "assets/icons/ic_lock.svg",
                                colorFilter: ColorFilter.mode(
                                  themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ),
                            suffix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: InkWell(
                                onTap: () {
                                  controller.currentPasswordVisible.value = !controller.currentPasswordVisible.value;
                                },
                                child: controller.currentPasswordVisible.value
                                    ? SvgPicture.asset(
                                        "assets/icons/ic_password_show.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      )
                                    : SvgPicture.asset(
                                        "assets/icons/ic_password_close.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          TextFieldWidget(
                            title: 'New Password',
                            controller: controller.newPasswordController.value,
                            hintText: 'Enter new password',
                            obscureText: controller.newPasswordVisible.value,
                            prefix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: SvgPicture.asset(
                                "assets/icons/ic_lock.svg",
                                colorFilter: ColorFilter.mode(
                                  themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ),
                            suffix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: InkWell(
                                onTap: () {
                                  controller.newPasswordVisible.value = !controller.newPasswordVisible.value;
                                },
                                child: controller.newPasswordVisible.value
                                    ? SvgPicture.asset(
                                        "assets/icons/ic_password_show.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      )
                                    : SvgPicture.asset(
                                        "assets/icons/ic_password_close.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          TextFieldWidget(
                            title: 'Confirm Password',
                            controller: controller.confirmPasswordController.value,
                            hintText: 'Confirm new password',
                            obscureText: controller.confirmPasswordVisible.value,
                            prefix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: SvgPicture.asset(
                                "assets/icons/ic_lock.svg",
                                colorFilter: ColorFilter.mode(
                                  themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ),
                            suffix: Padding(
                              padding: const EdgeInsets.all(12),
                              child: InkWell(
                                onTap: () {
                                  controller.confirmPasswordVisible.value = !controller.confirmPasswordVisible.value;
                                },
                                child: controller.confirmPasswordVisible.value
                                    ? SvgPicture.asset(
                                        "assets/icons/ic_password_show.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      )
                                    : SvgPicture.asset(
                                        "assets/icons/ic_password_close.svg",
                                        colorFilter: ColorFilter.mode(
                                          themeChange.getThem() ? AppThemeData.grey300 : AppThemeData.grey600,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(
                            height: 20,
                          ),
                          RoundedButtonFill(
                            title: "Change Password",
                            color: AppThemeData.driverApp300,
                            textColor: AppThemeData.grey50,
                            onPress: () async {
                              controller.changePassword();
                            },
                          ),
                        ],
                      ),
                    ));
        });
  }
}
