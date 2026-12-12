import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:driver/app/auth_screen/signup_screen.dart';
import 'package:driver/app/dash_board_screen/dash_board_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/services/auth_service_new.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/notification_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:flutter/cupertino.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

class LoginController extends GetxController {
  static const String _googleWebClientId = '728732933030-060cg97kmedeo6hbb84ocgms5e4lo267.apps.googleusercontent.com';
  static const List<String> _googleScopes = ['email', 'profile'];
  static bool _googleSignInInitialized = false;

  Rx<TextEditingController> emailEditingController = TextEditingController().obs;
  Rx<TextEditingController> passwordEditingController = TextEditingController().obs;

  RxBool passwordVisible = true.obs;


  Future<void> loginWithEmailAndPassword() async {
    ShowToastDialog.showLoader("Please wait.");
    try {
      final userModel = await AuthServiceNew().loginWithEmail(
        email: emailEditingController.value.text.trim().toLowerCase(),
        password: passwordEditingController.value.text.trim(),
      );
      if (userModel.role == Constant.userRoleDriver) {
        if (userModel.active == true) {
          Constant.userModel = userModel;
          Get.offAll(const DashBoardScreen());
        } else {
          await AuthServiceNew().logout();
          ShowToastDialog.showToast("This user is disable please contact to administrator");
        }
      } else {
        await AuthServiceNew().logout();
        ShowToastDialog.showToast("This user is not created in driver application.");
      }
    } catch (e) {
      ShowToastDialog.showToast(e.toString().replaceFirst('Exception: ', ''));
    }
    ShowToastDialog.closeLoader();
  }

  Future<void> loginWithGoogle() async {
    ShowToastDialog.showLoader("Please wait.");
    final value = await signInWithGoogle();
    ShowToastDialog.closeLoader();
    if (value == null) {
      return;
    }
    await _routeAfterSocialLogin(result: value, provider: 'google');
  }

  Future<void> loginWithApple() async {
    ShowToastDialog.showLoader("please wait...");
    final value = await signInWithApple();
    ShowToastDialog.closeLoader();
    if (value == null) {
      return;
    }
    await _routeAfterSocialLogin(result: value, provider: 'apple');
  }

  Future<void> _routeAfterSocialLogin({
    required Map<String, dynamic> result,
    required String provider,
  }) async {
    final bool isNewUser = result['isNewUser'] == true;
    final UserModel? userModelFromBackend = result['userModel'] as UserModel?;

    if (isNewUser || userModelFromBackend == null) {
      final UserModel userModel = UserModel(
        id: result['uid']?.toString() ?? '',
        email: result['email']?.toString(),
        firstName: result['firstName']?.toString() ?? '',
        lastName: result['lastName']?.toString() ?? '',
        profilePictureURL: result['profilePictureUrl']?.toString(),
        provider: provider,
      );

      Get.off(const SignupScreen(), arguments: {
        "userModel": userModel,
        "type": provider,
      });
      return;
    }

    if (userModelFromBackend.role == Constant.userRoleDriver) {
      if (userModelFromBackend.active == true) {
        Constant.userModel = userModelFromBackend;
        Get.offAll(const DashBoardScreen());
      } else {
        await AuthServiceNew().logout();
        ShowToastDialog.showToast("This user is disable please contact to administrator");
      }
    } else {
      await AuthServiceNew().logout();
      ShowToastDialog.showToast("This user is not created in driver application.");
    }
  }

  Future<UserModel?> _handleSocialAuthSuccess(Map<String, dynamic> data) async {
    if (data['accessToken'] != null) {
      await Preferences.setString(Preferences.accessToken, data['accessToken'].toString());
    }
    if (data['refreshToken'] != null) {
      await Preferences.setString(Preferences.refreshToken, data['refreshToken'].toString());
    }
    final UserModel? backendUser = data['user'] is Map<String, dynamic>
        ? UserModel.fromJson(data['user'] as Map<String, dynamic>)
        : (data['user'] is Map ? UserModel.fromJson(Map<String, dynamic>.from(data['user'])) : null);

    if (backendUser?.id != null && backendUser!.id!.isNotEmpty) {
      await Preferences.setString(Preferences.userId, backendUser.id!);
      Constant.userModel = backendUser;
      try {
        final fcmToken = await NotificationService.getToken();
        if (fcmToken != null && fcmToken.isNotEmpty) {
          await FireStoreUtils.updateFcmTokenIfChanged(
            userId: backendUser.id!,
            token: fcmToken,
          );
          backendUser.fcmToken = fcmToken;
        }
      } catch (e) {
        debugPrint("Failed to update FCM token: $e");
      }
      await SocketService().connect();
    }
    return backendUser;
  }

  Future<void> _ensureGoogleSignInInitialized() async {
    if (_googleSignInInitialized) {
      return;
    }
    await GoogleSignIn.instance.initialize(
      serverClientId: _googleWebClientId,
    );
    _googleSignInInitialized = true;
  }

  Future<Map<String, dynamic>?> signInWithGoogle() async {
    try {
      await _ensureGoogleSignInInitialized();

      await GoogleSignIn.instance.signOut();

      final GoogleSignInAccount googleUser = await GoogleSignIn.instance.authenticate(
        scopeHint: _googleScopes,
      );
      if (googleUser.id.isEmpty) {
        return null;
      }

      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
        debugPrint("Google Sign-In Error: idToken is null");
        ShowToastDialog.showToast("Google sign-in failed. Please try again.");
        return null;
      }

      final displayName = (googleUser.displayName ?? '').trim();
      final nameParts = displayName.isEmpty ? <String>[] : displayName.split(RegExp(r'\s+'));
      final firstName = nameParts.isNotEmpty ? nameParts.first : '';
      final lastName = nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';
      final profilePictureUrl = googleUser.photoUrl;

      final api = ApiService();
      final response = await api.post(
        '/auth/social-login',
        {
          'idToken': googleAuth.idToken,
          'email': googleUser.email.toLowerCase(),
          'firstName': firstName,
          'lastName': lastName,
          if (profilePictureUrl != null && profilePictureUrl.isNotEmpty)
            'profilePictureUrl': profilePictureUrl,
          'provider': 'google',
          'role': Constant.userRoleDriver,
        },
        needsAuth: false,
      );

      if (api.isSuccess(response)) {
        final data = api.parseResponse(response);
        final backendUser = await _handleSocialAuthSuccess(data);
        return {
          'isNewUser': data['isNewUser'] == true || backendUser == null,
          'userModel': backendUser,
          'uid': backendUser?.id ?? googleUser.id,
          'email': googleUser.email,
          'firstName': firstName,
          'lastName': lastName,
          'profilePictureUrl': profilePictureUrl,
          'displayName': displayName,
        };
      }

      ShowToastDialog.showToast(api.getErrorMessage(response));
      return null;
    } on GoogleSignInException catch (e) {
      debugPrint("Google Sign-In Error: $e");
      final message = e.toString();
      if (message.contains('Account reauth failed') ||
          message.contains('ApiException: 10') ||
          message.contains('DEVELOPER_ERROR')) {
        ShowToastDialog.showToast(
          "Google sign-in config error: verify Play App signing SHA-1 is configured properly.",
        );
      } else if (e.code != GoogleSignInExceptionCode.canceled) {
        ShowToastDialog.showToast("Google sign-in failed. Please try again.");
      }
      return null;
    } catch (e) {
      debugPrint("Google Sign-In Error: $e");
      ShowToastDialog.showToast("Google sign-in failed. Please try again.");
      return null;
    }
  }

  String sha256ofString(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  Future<Map<String, dynamic>?> signInWithApple() async {
    try {
      final rawNonce = generateNonce();
      final nonce = sha256ofString(rawNonce);

      AuthorizationCredentialAppleID appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: nonce,
      );

      final idToken = appleCredential.identityToken;
      if (idToken == null || idToken.isEmpty) {
        debugPrint("Apple Sign-In Error: identityToken is null");
        ShowToastDialog.showToast("Apple sign-in failed. Please try again.");
        return null;
      }

      final email = appleCredential.email;
      final firstName = appleCredential.givenName ?? '';
      final lastName = appleCredential.familyName ?? '';

      final api = ApiService();
      final response = await api.post(
        '/auth/social-login',
        {
          'idToken': idToken,
          if (email != null && email.isNotEmpty) 'email': email,
          'firstName': firstName,
          'lastName': lastName,
          'profilePictureUrl': null,
          'provider': 'apple',
          'role': Constant.userRoleDriver,
          'authorizationCode': appleCredential.authorizationCode,
          'rawNonce': rawNonce,
        },
        needsAuth: false,
      );

      if (api.isSuccess(response)) {
        final data = api.parseResponse(response);
        final backendUser = await _handleSocialAuthSuccess(data);
        return {
          'appleCredential': appleCredential,
          'isNewUser': data['isNewUser'] == true || backendUser == null,
          'userModel': backendUser,
          'uid': backendUser?.id ?? appleCredential.userIdentifier ?? '',
          'email': email,
          'firstName': firstName,
          'lastName': lastName,
          'profilePictureUrl': null,
        };
      }
      ShowToastDialog.showToast(api.getErrorMessage(response));
    } catch (e) {
      debugPrint(e.toString());
    }
    return null;
  }
}
