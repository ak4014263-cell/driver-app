import 'package:driver/app/auth_screen/otp_screen.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/services/otp_api.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:driver/constant/constant.dart';

class PhoneNumberController extends GetxController {
  Rx<TextEditingController> phoneNUmberEditingController =
      TextEditingController().obs;
  Rx<TextEditingController> countryCodeEditingController =
      TextEditingController(text: Constant.defaultCountryCode).obs;
  Rx<TextEditingController> countryISOCodeEditingController =
      TextEditingController(text: Constant.defaultCountryCode).obs;

  Future<void> sendCode() async {
    ShowToastDialog.showLoader("Please wait");

    var rawCountry = countryCodeEditingController.value.text
        .replaceAll(RegExp(r'\D'), '');
    if (rawCountry.isEmpty) {
      rawCountry = '91';
    }
    final rawPhone = phoneNUmberEditingController.value.text
        .trim()
        .replaceAll(RegExp(r'\D'), '');
    final fullNumber = '$rawCountry$rawPhone';

    final error = await OtpApi.sendOtp(phoneNumber: fullNumber);

    ShowToastDialog.closeLoader();

    if (error == null) {
      Get.to(const OtpScreen(), arguments: {
        "countryCode": '+$rawCountry',
        "countryISOCode": countryISOCodeEditingController.value.text,
        "phoneNumber": rawPhone,
        "fullPhoneNumber": fullNumber,
      });
    } else {
      ShowToastDialog.showToast(error);
    }
  }
}
