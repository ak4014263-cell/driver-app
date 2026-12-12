import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/models/payment_model/flutter_wave_model.dart';
import 'package:driver/models/payment_model/paypal_model.dart';
import 'package:driver/models/payment_model/razorpay_model.dart';
import 'package:driver/models/payment_model/stripe_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/models/withdraw_method_model.dart';
import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/fire_store_utils.dart';

class WithdrawMethodSetupController extends GetxController {
  Rx<TextEditingController> accountNumberFlutterWave = TextEditingController().obs;
  Rx<TextEditingController> bankCodeFlutterWave = TextEditingController().obs;
  Rx<TextEditingController> emailPaypal = TextEditingController().obs;
  Rx<TextEditingController> accountIdRazorPay = TextEditingController().obs;
  Rx<TextEditingController> accountIdStripe = TextEditingController().obs;

  Rx<UserBankDetails> userBankDetails = UserBankDetails().obs;
  Rx<WithdrawMethodModel> withdrawMethodModel = WithdrawMethodModel().obs;

  RxBool isBankDetailsAdded = false.obs;

  RxBool isLoading = true.obs;
  Rx<RazorPayModel> razorPayModel = RazorPayModel().obs;
  Rx<PayPalModel> paypalDataModel = PayPalModel().obs;
  Rx<StripeModel> stripeSettingData = StripeModel().obs;
  Rx<FlutterWaveModel> flutterWaveSettingData = FlutterWaveModel().obs;

  @override
  void onInit() {
    getPaymentMethod();

    super.onInit();
  }

  Future<void> getPaymentMethod() async {
    accountNumberFlutterWave.value.clear();
    bankCodeFlutterWave.value.clear();
    emailPaypal.value.clear();
    accountIdRazorPay.value.clear();
    accountIdStripe.value.clear();

    await FireStoreUtils.getWithdrawMethod().then(
      (value) {
        if (value != null) {
          withdrawMethodModel.value = value;

          if (withdrawMethodModel.value.flutterWave != null) {
            accountNumberFlutterWave.value.text = withdrawMethodModel.value.flutterWave!.accountNumber ?? '';
            bankCodeFlutterWave.value.text = withdrawMethodModel.value.flutterWave!.bankCode ?? '';
          }

          if (withdrawMethodModel.value.paypal != null) {
            emailPaypal.value.text = withdrawMethodModel.value.paypal!.email ?? '';
          }

          if (withdrawMethodModel.value.razorpay != null) {
            accountIdRazorPay.value.text = withdrawMethodModel.value.razorpay!.accountId ?? '';
          }
          if (withdrawMethodModel.value.stripe != null) {
            accountIdStripe.value.text = withdrawMethodModel.value.stripe!.accountId ?? '';
          }
        }
      },
    );
    await getPaymentSettings();
    isLoading.value = false;
  }

  Future<void> getPaymentSettings() async {
    if (Constant.userModel?.userBankDetails != null) {
      userBankDetails.value = Constant.userModel!.userBankDetails!;
      isBankDetailsAdded.value = userBankDetails.value.accountNumber.isNotEmpty;
    }

    final api = ApiService();
    Map<String, dynamic> settingsBundle = {};
    try {
      final res = await api.get(ApiConfig.settings, needsAuth: false);
      if (api.isSuccess(res)) {
        settingsBundle = api.parseResponse(res);
      }
    } catch (e) {
      debugPrint(e.toString());
    }

    Map<String, dynamic>? getSetting(String key) {
      final val = settingsBundle[key];
      return val is Map<String, dynamic> ? val : null;
    }

    final razorData = getSetting('razorpaySettings');
    if (razorData != null) {
      try {
        razorPayModel.value = RazorPayModel.fromJson(razorData);
      } catch (e) {
        debugPrint('Failed to parse razorpaySettings: $e');
      }
    }

    final paypalData = getSetting('paypalSettings');
    if (paypalData != null) {
      try {
        paypalDataModel.value = PayPalModel.fromJson(paypalData);
      } catch (error) {
        debugPrint(error.toString());
      }
    }

    final stripeData = getSetting('stripeSettings');
    if (stripeData != null) {
      try {
        stripeSettingData.value = StripeModel.fromJson(stripeData);
      } catch (error) {
        debugPrint(error.toString());
      }
    }

    final flutterWaveData = getSetting('flutterWave');
    if (flutterWaveData != null) {
      try {
        flutterWaveSettingData.value = FlutterWaveModel.fromJson(flutterWaveData);
      } catch (error) {
        debugPrint(error.toString());
      }
    }
    isLoading.value = false;
  }
}
