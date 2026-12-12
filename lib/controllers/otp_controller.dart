import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/otp_api.dart';
import 'package:get/get.dart';
import 'package:pin_code_fields/pin_code_fields.dart';

class OtpController extends GetxController {
  Rx<PinInputController> otpController = PinInputController().obs;

  RxString countryCode = "".obs;
  RxString countryISOCode = "".obs;
  RxString phoneNumber = "".obs;
  RxString fullPhoneNumber = "".obs;
  RxBool isLoading = true.obs;

  @override
  void onInit() {
    getArgument();
    super.onInit();
  }

  void getArgument() {
    final dynamic args = Get.arguments;
    if (args != null) {
      countryCode.value = args['countryCode'] ?? '';
      countryISOCode.value = args['countryISOCode'] ?? '';
      phoneNumber.value = args['phoneNumber'] ?? '';
      fullPhoneNumber.value = args['fullPhoneNumber'] ?? '';
    }
    isLoading.value = false;
    update();
  }

  String? get lastError => OtpApi.lastError;

  Future<bool> verifyOtp(String entered) async {
    return OtpApi.verifyOtp(
      phoneNumber: fullPhoneNumber.value,
      otp: entered.trim(),
      countryCode: countryCode.value.isNotEmpty ? countryCode.value : null,
    );
  }

  Future<UserModel?> verifyOtpUser(String entered) async {
    return OtpApi.verifyOtpAndLogin(
      phoneNumber: fullPhoneNumber.value,
      otp: entered.trim(),
      countryCode: countryCode.value.isNotEmpty ? countryCode.value : null,
    );
  }

  Future<void> sendOTP() async {
    ShowToastDialog.showLoader("Sending OTP…");
    final error = await OtpApi.sendOtp(phoneNumber: fullPhoneNumber.value);
    ShowToastDialog.closeLoader();
    if (error == null) {
      ShowToastDialog.showToast("OTP sent to your WhatsApp");
    } else {
      ShowToastDialog.showToast(error);
    }
  }
}
