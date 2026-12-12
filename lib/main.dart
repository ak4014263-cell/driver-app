import 'dart:async';
import 'dart:convert';
import 'package:country_code_picker/country_code_picker.dart';
import 'package:driver/app/splash_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/controllers/global_setting_controller.dart';
import 'package:driver/firebase_options.dart';
import 'package:driver/models/language_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/services/localization_service.dart';
import 'package:driver/services/settings_api.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/themes/safe_bottom_app_builder.dart';
import 'package:driver/themes/styles.dart';
import 'package:driver/utils/dark_theme_provider.dart';

import 'package:driver/utils/notification_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

void main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized(); //<= the key is here
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseMessaging.onBackgroundMessage(firebaseMessageBackgroundHandle);
    await Preferences.initPref();
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {}
    SettingsApi.prefetch();
    // _initLanguage();
    runApp(const MyApp());
  }, (error, stackTrace) {
    debugPrint('Uncaught zone error: $error\n$stackTrace');
  });
}

// Future<void> _initLanguage() async {
//   final storedLang = Preferences.getString(Preferences.languageCodeKey);

//   if (storedLang.isEmpty) {
//     final defaultLang = LanguageModel(
//       slug: "en",
//       isRtl: false,
//       title: "english",
//     );
//     await Preferences.setString(
//       Preferences.languageCodeKey,
//       jsonEncode(defaultLang.toJson()),
//     );
//   }

/// ✅ Set initial locale BEFORE runApp
//   final language = Constant.getLanguage(); // from SharedPreferences
//   Constant.currentLangCode = language.slug!;
//   DynamicTranslator.setLanguage(language.slug ?? 'en');

//   /// ✅ Notify ML translator
// }

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  DarkThemeProvider themeChangeProvider = DarkThemeProvider();

  @override
  void initState() {
    getCurrentAppTheme();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Preferences.getString(Preferences.languageCodeKey).toString().isNotEmpty) {
        LanguageModel languageModel = Constant.getLanguage();
        LocalizationService().changeLocale(languageModel.slug.toString());
      } else {
        LanguageModel languageModel = LanguageModel(slug: "en", isRtl: false, title: "English");
        Preferences.setString(Preferences.languageCodeKey, jsonEncode(languageModel.toJson()));
        LocalizationService().changeLocale(languageModel.slug.toString());
      }
    });
    super.initState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      AudioPlayerService.initAudio();
    }
    if (state == AppLifecycleState.resumed) {
      // A backgrounded app's socket is usually dead; reconnect so new offers and order updates keep flowing.
      SocketService().ensureConnected();
    }
    getCurrentAppTheme();
  }

  void getCurrentAppTheme() async {
    themeChangeProvider.darkTheme = await themeChangeProvider.darkThemePreference.getTheme();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) {
        return themeChangeProvider;
      },
      child: Consumer<DarkThemeProvider>(
        builder: (context, value, child) {
          return GetMaterialApp(
            title: 'Tangzo Driver',
            debugShowCheckedModeBanner: false,
            theme: Styles.themeData(
                themeChangeProvider.darkTheme == 0
                    ? true
                    : themeChangeProvider.darkTheme == 1
                        ? false
                        : false,
                context),
            localizationsDelegates: const [
              CountryLocalizations.delegate,
            ],
            locale: LocalizationService.locale,
            fallbackLocale: LocalizationService.locale,
            translations: LocalizationService(),
            builder: safeBottomAppBuilder(),
            home: GetBuilder<GlobalSettingController>(
              init: GlobalSettingController(),
              builder: (context) {
                return const SplashScreen();
              },
            ),
          );
        },
      ),
    );
  }
}
