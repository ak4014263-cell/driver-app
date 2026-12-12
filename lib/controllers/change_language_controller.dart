import 'package:driver/constant/constant.dart';
import 'package:driver/models/language_model.dart';
import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:get/get.dart';

class ChangeLanguageController extends GetxController {
  Rx<LanguageModel> selectedLanguage = LanguageModel().obs;
  RxList<LanguageModel> languageList = <LanguageModel>[].obs;
  RxBool isLoading = true.obs;

  @override
  void onInit() {
    getLanguage();

    super.onInit();
  }

  Future<void> getLanguage() async {
    try {
      final api = ApiService();
      final response = await api.get(ApiConfig.settings, needsAuth: false);
      if (api.isSuccess(response)) {
        final bundle = api.parseResponse(response);
        final raw = bundle['languages'];
        final List languageListTemp = raw is List
            ? raw
            : (raw is Map && raw['list'] is List ? raw['list'] as List : []);
        for (var element in languageListTemp) {
          LanguageModel languageModel = LanguageModel.fromJson(element);
          if (languageModel.isActive == true) {
            languageList.add(languageModel);
          }
        }

        if (Preferences.getString(Preferences.languageCodeKey).toString().isNotEmpty) {
          LanguageModel pref = Constant.getLanguage();
          for (var element in languageList) {
            if (element.slug == pref.slug) {
              selectedLanguage.value = element;
            }
          }
        }
      }
    } catch (_) {}

    isLoading.value = false;
  }
}
