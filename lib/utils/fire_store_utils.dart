import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:driver/app/chat_screens/ChatVideoContainer.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/utils/timestamp.dart';
import 'package:driver/models/cashfree_model.dart';
import 'package:driver/models/conversation_model.dart';
import 'package:driver/models/currency_model.dart';
import 'package:driver/models/driver_cashback_model.dart';
import 'package:driver/models/driver_cashback_redeem_model.dart';
import 'package:driver/models/document_model.dart';
import 'package:driver/models/driver_document_model.dart';
import 'package:driver/models/email_template_model.dart';
import 'package:driver/models/foloosi_model.dart';
import 'package:driver/models/inbox_model.dart';
import 'package:driver/models/instamojo_model.dart';
import 'package:driver/models/mail_setting.dart';
import 'package:driver/models/mtnmomo_model.dart';
import 'package:driver/models/notification_model.dart';
import 'package:driver/models/on_boarding_model.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/models/payment_model/cod_setting_model.dart';
import 'package:driver/models/payment_model/flutter_wave_model.dart';
import 'package:driver/models/payment_model/mercado_pago_model.dart';
import 'package:driver/models/payment_model/mid_trans.dart';
import 'package:driver/models/payment_model/orange_money.dart';
import 'package:driver/models/payment_model/pay_fast_model.dart';
import 'package:driver/models/payment_model/pay_stack_model.dart';
import 'package:driver/models/payment_model/paypal_model.dart';
import 'package:driver/models/payment_model/paytm_model.dart';
import 'package:driver/models/payment_model/razorpay_model.dart';
import 'package:driver/models/payment_model/stripe_model.dart';
import 'package:driver/models/payment_model/wallet_setting_model.dart';
import 'package:driver/models/payment_model/xendit.dart';
import 'package:driver/models/paymongo_model.dart';
import 'package:driver/models/phonepe_model.dart';
import 'package:driver/models/tax_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/models/vendor_model.dart';
import 'package:driver/models/wallet_transaction_model.dart';
import 'package:driver/models/withdraw_method_model.dart';
import 'package:driver/models/withdrawal_model.dart';
import 'package:driver/models/zone_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/services/settings_api.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:driver/utils/preferences.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:video_compress/video_compress.dart';

class FireStoreUtils {
  FireStoreUtils._privateConstructor();

  static final FireStoreUtils instance = FireStoreUtils._privateConstructor();

  static String getCurrentUid() {
    final storedUid = Preferences.getString(Preferences.userId);
    if (storedUid.isNotEmpty) return storedUid;
    return Constant.userModel?.id ?? '';
  }

  static Future<bool> isLogin() async {
    return Preferences.getString(Preferences.accessToken).isNotEmpty;
  }

  static Future<bool> isMaintenanceMode() async {
    try {
      final res = await ApiService().get(ApiConfig.settings, needsAuth: false);
      if (ApiService().isSuccess(res)) {
        final data = ApiService().parseResponse(res);
        final maint = data['maintenance_mode_settings'] ?? data['maintenanceModeSettings'];
        if (maint is Map) return maint['driverApp'] == true;
      }
    } catch (e) {
      log("isMaintenanceMode error: $e");
    }
    return false;
  }

  static Future<bool> userExistOrNot(String uid) async {
    try {
      final res = await ApiService().get(ApiConfig.me);
      return ApiService().isSuccess(res);
    } catch (e) {
      log("Failed to check user exist: $e");
      return false;
    }
  }

  static Future<UserModel?> getUserProfile(String uuid) async {
    try {
      final res = await ApiService().get(ApiConfig.me);
      if (ApiService().isSuccess(res)) {
        return UserModel.fromJson(ApiService().parseResponse(res));
      }
    } catch (e) {
      log("Failed to get user profile: $e");
    }
    return null;
  }

  static Future<bool?> updateUserWallet({required String amount, required String userId}) async {
    bool isAdded = false;
    await getUserProfile(userId).then((value) async {
      if (value != null) {
        UserModel userModel = value;
        final currentWallet = double.tryParse(userModel.walletAmount?.toString() ?? '0.0') ?? 0.0;
        final delta = double.tryParse(amount) ?? 0.0;
        userModel.walletAmount = currentWallet + delta;
        await FireStoreUtils.updateUser(userModel).then((value) {
          isAdded = value;
        });
      }
    });
    return isAdded;
  }

  static Future<bool> updateUser(UserModel userModel) async {
    try {
      final api = ApiService();
      final res = await api.patch(ApiConfig.userMe, userModel.toUpdateMeJson());
      if (api.isSuccess(res)) {
        if (userModel.role == Constant.userRoleDriver) {
          Constant.userModel = userModel;
        }
        return true;
      }
    } catch (error) {
      log("Failed to update user: $error");
    }
    return false;
  }

  /// Update FCM token via REST API.
  static Future<void> updateFcmTokenIfChanged({
    required String userId,
    required String? token,
  }) async {
    if (userId.isEmpty || token == null || token.isEmpty) return;
    try {
      if (Constant.userModel?.id == userId && Constant.userModel?.fcmToken == token) {
        return;
      }
      final api = ApiService();
      final res = await api.patch(ApiConfig.userMe, {'fcmToken': token});
      if (api.isSuccess(res) && Constant.userModel?.id == userId) {
        Constant.userModel!.fcmToken = token;
      }
    } catch (e) {
      log('updateFcmTokenIfChanged: $e');
    }
  }

  static Future<List<OnBoardingModel>> getOnBoardingList() async {
    List<OnBoardingModel> onBoardingModel = [];
    try {
      final api = ApiService();
      final res = await api.get('/catalog/on-boarding', queryParams: {'audience': 'driver'}, needsAuth: false);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List ? decoded : (decoded is Map && decoded['data'] is List ? decoded['data'] : []);
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            onBoardingModel.add(OnBoardingModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return onBoardingModel;
  }

  static Future<List<VendorModel>> getVendors() async {
    List<VendorModel> vendorList = [];
    try {
      final api = ApiService();
      final res = await api.get(
        ApiConfig.vendors,
        queryParams: {
          if (Constant.selectedZone?.id != null) 'zoneId': Constant.selectedZone!.id.toString(),
        },
        needsAuth: false,
      );
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List ? decoded : (decoded is Map && decoded['vendors'] is List ? decoded['vendors'] : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            vendorList.add(VendorModel.fromJson(element));
          }
        }
      }
    } catch (e) {
      debugPrint('FireStoreUtils.getVendors error $e');
    }
    return vendorList;
  }

  static Future<bool?> setWalletTransaction(WalletTransactionModel walletTransactionModel) async {
    try {
      final api = ApiService();
      final res = await api.post('${ApiConfig.wallet}/transactions', walletTransactionModel.toJson());
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to setWalletTransaction: $error");
      return false;
    }
  }

  static Future<void> getSettings() async {
    try {
      var bundle = await SettingsApi.getBundle();
      if (bundle == null || bundle.docs.isEmpty) {
        bundle = await SettingsApi.raceBundle(
          firestoreLoader: _fetchDriverSettingsDocs,
        );
      }
      if (bundle != null && bundle.docs.isNotEmpty) {
        await _applyDriverSettingsDocs(bundle.docs);
        SettingsApi.markApplied(bundle);
        if (bundle.docs['driverCashbackOffer'] == null) {
          await _loadDriverCashbackOfferSetting();
        }
      } else {
        await _applyDriverSettingsDocs(await _fetchDriverSettingsDocs());
        await _loadDriverCashbackOfferSetting();
      }

      // ignore: unawaited_futures
      SettingsApi.refreshInBackground(
        onFresh: (fresh) async {
          await _applyDriverSettingsDocs(fresh.docs);
          SettingsApi.markApplied(fresh);
        },
      );

      Constant.currencyModel ??= CurrencyModel(
        id: "",
        code: "INR",
        decimalDigits: 2,
        enable: true,
        name: "Indian Rupee",
        symbol: "₹",
        symbolAtRight: false,
      );
      Constant.currencyModel!.symbol = "₹";
      Constant.currencyModel!.code = "INR";
      Constant.currencyModel!.name = "Indian Rupee";
      Constant.currencyModel!.symbolAtRight = false;

      // Live cashback listener deferred until dashboard — see ensureDriverLiveSettingsAttached().
    } catch (e) {
      log(e.toString());
    }
  }

  static Future<Map<String, Map<String, dynamic>?>>
      _fetchDriverSettingsDocs() async {
    final docs = <String, Map<String, dynamic>?>{};
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.settings, needsAuth: false);
      if (api.isSuccess(res)) {
        final data = api.parseResponse(res);
        data.forEach((key, value) {
          if (value is Map<String, dynamic>) {
            docs[key] = value;
          }
        });
      }
    } catch (e) {
      log('_fetchDriverSettingsDocs error: $e');
    }
    return docs;
  }

  static Future<void> _applyDriverSettingsDocs(
    Map<String, Map<String, dynamic>?> docs,
  ) async {
    final global = docs['globalSettings'];
    if (global != null) {
      Constant.defaultCountryCode = global['defaultCountryCode'] ?? '';
      Constant.orderRingtoneUrl = global['order_ringtone_url'] ?? '';
      Constant.isSelfDeliveryFeature = global['isSelfDelivery'] ?? false;
      Preferences.setString(Preferences.orderRingtone, Constant.orderRingtoneUrl);
      final color = global['app_driver_color']?.toString();
      if (color != null && color.isNotEmpty) {
        AppThemeData.driverApp300 =
            Color(int.parse(color.replaceFirst("#", "0xff")));
      }
      if (Constant.orderRingtoneUrl.isNotEmpty) {
        await AudioPlayerService.initAudio();
      }
    }
    final mapKey = docs['googleMapKey'];
    if (mapKey != null) Constant.mapAPIKey = mapKey['key'];
    final notif = docs['notification_setting'];
    if (notif != null) {
      Constant.senderId = notif['projectId'];
      Constant.jsonNotificationFileURL = notif['serviceJson'];
    }
    final nearby = docs['RestaurantNearBy'];
    if (nearby != null) Constant.distanceType = nearby['distanceType'];
    final privacy = docs['privacyPolicy'];
    if (privacy != null) Constant.privacyPolicy = privacy['privacy_policy'];
    final terms = docs['termsAndConditions'];
    if (terms != null) {
      Constant.termsAndConditions = terms['termsAndConditions'];
    }
    final version = docs['Version'];
    if (version != null) {
      Constant.googlePlayLink = version['googlePlayLink'] ?? '';
      Constant.appStoreLink = version['appStoreLink'] ?? '';
      Constant.appVersion = version['app_version'] ?? '';
    }
    final referral = docs['referral_amount'];
    if (referral != null) Constant.referralAmount = referral['referralAmount'];
    final email = docs['emailSetting'];
    if (email != null) Constant.mailSettings = MailSettings.fromJson(email);
    final placeholder = docs['placeHolderImage'];
    if (placeholder != null) Constant.placeHolderImage = placeholder['image'];
    final docVer = docs['document_verification_settings'];
    if (docVer != null) {
      Constant.isDriverVerification = docVer['isDriverVerification'];
    }
    final driverNear = docs['DriverNearBy'];
    if (driverNear != null) {
      Constant.minimumDepositToRideAccept =
          (driverNear['minimumDepositToRideAccept'] ?? '0.0').toString();
      Constant.minimumAmountToWithdrawal =
          (driverNear['minimumAmountToWithdrawal'] ?? '0.0').toString();
      Constant.driverLocationUpdate = driverNear['driverLocationUpdate'];
      Constant.singleOrderReceive = driverNear['singleOrderReceive'];
      Constant.selectedMapType = driverNear['selectedMapType'];
      Constant.mapType = driverNear['mapType'];
      Constant.autoApproveDriver = driverNear['auto_approve_driver'];
    }
    final driverCashbackOffer = docs['driverCashbackOffer'];
    if (driverCashbackOffer != null) {
      Constant.isDriverCashbackActive = driverCashbackOffer['isEnable'] ?? false;
    }
    final localisation = docs['localisationSettings'];
    if (localisation != null) {
      Constant.apiKeyOfDeepl = localisation['apiKeyOfDeepl'] ?? '';
      Constant.localisationType = localisation['localisationType'] ?? '';
    }
  }

  static bool _driverLiveSettingsAttached = false;

  static void ensureDriverLiveSettingsAttached() {
    if (_driverLiveSettingsAttached) return;
    _driverLiveSettingsAttached = true;
    SocketService().on('settings:updated', (data) {
      if (data is Map && data['driverCashbackOffer'] is Map) {
        Constant.isDriverCashbackActive = data['driverCashbackOffer']['isEnable'] ?? false;
      }
    });
  }

  static Future<List<ZoneModel>?> getZone() async {
    List<ZoneModel> zoneList = [];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.zones, needsAuth: false);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List ? decoded : (decoded is Map && decoded['zones'] is List ? decoded['zones'] : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            zoneList.add(ZoneModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return zoneList;
  }

  static Future<List<WalletTransactionModel>?> getWalletTransaction() async {
    List<WalletTransactionModel> walletTransactionList = [];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.wallet);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['items'] is List
                ? decoded['items']
                : (decoded is Map && decoded['transactions'] is List
                    ? decoded['transactions']
                    : (decoded is Map && decoded['data'] is List ? decoded['data'] : [])));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            walletTransactionList.add(WalletTransactionModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return walletTransactionList;
  }

  static Future getPaymentSettingsData() async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.settings, needsAuth: false);
      if (!api.isSuccess(res)) return;
      final data = api.parseResponse(res);

      Future<void> saveIfPresent(String key, String prefKey, dynamic Function(Map<String, dynamic>) fromJson) async {
        final raw = data[key];
        if (raw is Map<String, dynamic>) {
          final model = fromJson(raw);
          await Preferences.setString(prefKey, jsonEncode((model as dynamic).toJson()));
        }
      }

      await saveIfPresent('payFastSettings', Preferences.payFastSettings, PayFastModel.fromJson);
      await saveIfPresent('MercadoPago', Preferences.mercadoPago, MercadoPagoModel.fromJson);
      await saveIfPresent('paypalSettings', Preferences.paypalSettings, PayPalModel.fromJson);
      await saveIfPresent('stripeSettings', Preferences.stripeSettings, StripeModel.fromJson);
      await saveIfPresent('flutterWave', Preferences.flutterWave, FlutterWaveModel.fromJson);
      await saveIfPresent('payStack', Preferences.payStack, PayStackModel.fromJson);
      await saveIfPresent('PaytmSettings', Preferences.paytmSettings, PaytmModel.fromJson);
      await saveIfPresent('walletSettings', Preferences.walletSettings, WalletSettingModel.fromJson);
      await saveIfPresent('razorpaySettings', Preferences.razorpaySettings, RazorPayModel.fromJson);
      await saveIfPresent('CODSettings', Preferences.codSettings, CodSettingModel.fromJson);
      await saveIfPresent('midtrans_settings', Preferences.midTransSettings, MidTrans.fromJson);
      await saveIfPresent('orange_money_settings', Preferences.orangeMoneySettings, OrangeMoney.fromJson);
      await saveIfPresent('xendit_settings', Preferences.xenditSettings, Xendit.fromJson);
      await saveIfPresent('mtnMomo_settings', Preferences.mtnMomoSettings, MtnMomo.fromJson);
      await saveIfPresent('phonepay_settings', Preferences.phonePaySettings, PhonePe.fromJson);
      await saveIfPresent('foloosi_settings', Preferences.foloosiSettings, Foloosi.fromJson);
      await saveIfPresent('cashfree_settings', Preferences.cashFreeSettings, Cashfree.fromJson);
      await saveIfPresent('paymongo_settings', Preferences.payMongoSettings, PayMongo.fromJson);
      await saveIfPresent('instamojo_settings', Preferences.instamojoSettings, Instamojo.fromJson);
    } catch (e) {
      log('getPaymentSettingsData error: $e');
    }
  }

  static Future<VendorModel?> getVendorById(String vendorId) async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.vendorDetail(vendorId), needsAuth: false);
      if (api.isSuccess(res)) {
        return VendorModel.fromJson(api.parseResponse(res));
      }
    } catch (e, s) {
      log('FireStoreUtils.getVendorById $e $s');
    }
    return null;
  }

  static Future<OrderModel?> getOrderById(String orderId) async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.orderDetail(orderId));
      if (api.isSuccess(res)) {
        return OrderModel.fromJson(api.parseResponse(res));
      }
    } catch (e, s) {
      log('FireStoreUtils.getOrderById $e $s');
    }
    return null;
  }

  static Future<DeliveryCharge?> getDeliveryCharge() async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.settings, needsAuth: false);
      if (api.isSuccess(res)) {
        final data = api.parseResponse(res);
        final dc = data['DeliveryCharge'];
        if (dc is Map<String, dynamic>) {
          return DeliveryCharge.fromJson(dc);
        }
      }
    } catch (e, s) {
      log('FireStoreUtils.getDeliveryCharge $e $s');
    }
    return null;
  }

  static Future<List<TaxModel>?> getTaxList() async {
    List<TaxModel> taxList = [];
    try {
      List<Placemark> placeMarks = await placemarkFromCoordinates(Constant.selectedLocation.location!.latitude!, Constant.selectedLocation.location!.longitude!);
      final api = ApiService();
      final res = await api.get(
        ApiConfig.taxes,
        queryParams: {
          if (placeMarks.isNotEmpty && placeMarks.first.country != null) 'country': placeMarks.first.country!,
        },
        needsAuth: false,
      );
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List ? decoded : (decoded is Map && decoded['taxes'] is List ? decoded['taxes'] : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            taxList.add(TaxModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return taxList;
  }

  static Future<bool?> setOrder(OrderModel orderModel) async {
    try {
      final api = ApiService();
      final res = await api.put(ApiConfig.orderDetail(orderModel.id ?? ''), orderModel.toJson());
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to setOrder: $error");
      return false;
    }
  }

  static Future<List<OrderModel>> getDriverOffers() async {
    final List<OrderModel> offers = [];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.driverOffers);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['offers'] is List
                ? decoded['offers']
                : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (final element in list) {
          if (element is Map<String, dynamic>) {
            final orderRaw = element['order'];
            if (orderRaw is Map<String, dynamic>) {
              final order = OrderModel.fromJson(orderRaw);
              order.offerId = element['id']?.toString();
              offers.add(order);
            }
          }
        }
      }
    } catch (error) {
      log("Failed to getDriverOffers: $error");
    }
    return offers;
  }

  static Future<List<OrderModel>> getDriverActiveOrders() async {
    final List<OrderModel> orders = [];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.driverActiveOrders);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['orders'] is List
                ? decoded['orders']
                : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (final element in list) {
          if (element is Map<String, dynamic>) {
            orders.add(OrderModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log("Failed to getDriverActiveOrders: $error");
    }
    return orders;
  }

  static Future<String?> resolveOfferIdForOrder(String orderId) async {
    if (orderId.isEmpty) return null;
    final offers = await getDriverOffers();
    for (final offer in offers) {
      if (offer.id == orderId && offer.offerId != null && offer.offerId!.isNotEmpty) {
        return offer.offerId;
      }
    }
    return null;
  }

  static Future<bool> acceptDriverOffer(String offerId) async {
    if (offerId.isEmpty) return false;
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.driverAcceptOffer(offerId), {});
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to acceptDriverOffer: $error");
      return false;
    }
  }

  static Future<bool> rejectDriverOffer(String offerId) async {
    if (offerId.isEmpty) return false;
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.driverRejectOffer(offerId), {});
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to rejectDriverOffer: $error");
      return false;
    }
  }

  static Future<bool> reachedRestaurant(String orderId) async {
    if (orderId.isEmpty) return false;
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.orderReached(orderId), {});
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to reachedRestaurant: $error");
      return false;
    }
  }

  static Future<bool> pickupOrder(String orderId) async {
    if (orderId.isEmpty) return false;
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.orderPickup(orderId), {});
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to pickupOrder: $error");
      return false;
    }
  }

  static Future<bool> deliverOrder(String orderId) async {
    if (orderId.isEmpty) return false;
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.orderDeliver(orderId), {});
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to deliverOrder: $error");
      return false;
    }
  }

  static Future<EmailTemplateModel?> getEmailTemplates(String type) async {
    try {
      final api = ApiService();
      final res = await api.get('/catalog/email-templates', queryParams: {'type': type}, needsAuth: false);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
          return EmailTemplateModel.fromJson(decoded.first);
        } else if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          return EmailTemplateModel.fromJson(decoded);
        }
      }
    } catch (e) {
      log('getEmailTemplates error: $e');
    }
    return null;
  }

  // static Future<void> updateWallateAmount(OrderModel orderModel) async {
  //   double subTotal = 0.0;
  //   double specialDiscountAmount = 0.0;
  //   double couponAmount = 0.0;
  //   double productTaxAmount = 0.0;
  //   double orderTaxAmount = 0.0;
  //   double driverDeliveryTaxAmount = 0.0;
  //   double packagingTaxAmount = 0.0;
  //   double platformTaxAmount = 0.0;
  //   double platformFee = 0.0;
  //   double deliveryCharges = 0.0;
  //   double deliveryTips = 0.0;
  //   double packagingCharge = 0.0;
  //
  //   /// ---------------- SUBTOTAL ----------------
  //   for (var element in orderModel.products!) {
  //     final double price = (double.parse(element.discountPrice.toString()) > 0) ? double.parse(element.discountPrice.toString()) : double.parse(element.price.toString());
  //
  //     final double qty = double.parse(element.quantity.toString());
  //     final double extras = double.parse(element.extrasPrice.toString());
  //
  //     subTotal += (price * qty) + (extras * qty);
  //   }
  //
  //   /// ---------------- DISCOUNTS ----------------
  //   couponAmount = double.parse(orderModel.discount.toString());
  //
  //   if (orderModel.specialDiscount != null && orderModel.specialDiscount!['special_discount'] != null) {
  //     specialDiscountAmount = double.parse(orderModel.specialDiscount!['special_discount'].toString());
  //   }
  //
  //   final double totalDiscount = couponAmount + specialDiscountAmount;
  //
  //   /// ---------------- DISCOUNT RATIO ----------------
  //   double discountRatio = 0.0;
  //   if (subTotal > 0 && totalDiscount > 0) {
  //     discountRatio = totalDiscount / subTotal;
  //   }
  //
  //   /// ---------------- PRODUCT TAX (AFTER DISCOUNT) ----------------
  //   if (orderModel.taxScope == "product") {
  //     for (var element in orderModel.products!) {
  //       final double price = (double.parse(element.discountPrice.toString()) > 0) ? double.parse(element.discountPrice.toString()) : double.parse(element.price.toString());
  //
  //       final double qty = double.parse(element.quantity.toString());
  //       final double extras = double.parse(element.extrasPrice.toString());
  //
  //       final double itemAmount = (price * qty) + (extras * qty);
  //
  //       final double discountedItemAmount = itemAmount - (itemAmount * discountRatio);
  //
  //       for (var taxElement in element.taxSetting!) {
  //         if (taxElement.type == "fix") {
  //           productTaxAmount += Constant.calculateTax(
  //                 amount: discountedItemAmount.toString(),
  //                 taxModel: taxElement,
  //               ) *
  //               qty;
  //         } else {
  //           productTaxAmount += Constant.calculateTax(
  //             amount: discountedItemAmount.toString(),
  //             taxModel: taxElement,
  //           );
  //         }
  //       }
  //     }
  //   }
  //
  //   /// ---------------- ORDER LEVEL TAX ----------------
  //   if (orderModel.taxScope == "order") {
  //     for (var taxElement in orderModel.taxSetting ?? []) {
  //       orderTaxAmount += Constant.calculateTax(
  //         amount: (subTotal - totalDiscount).toString(),
  //         taxModel: taxElement,
  //       );
  //     }
  //   }
  //
  //   /// ---------------- OTHER CHARGES ----------------
  //   deliveryCharges = double.parse(orderModel.deliveryCharge.toString());
  //
  //   deliveryTips = double.parse(orderModel.tipAmount.toString());
  //
  //   packagingCharge = double.parse(orderModel.vendor!.packagingCharge.toString());
  //
  //   platformFee = double.parse(orderModel.platformFee ?? '0.0');
  //
  //   /// ---------------- DELIVERY TAX ----------------
  //   if (orderModel.takeAway != true && orderModel.vendor?.isSelfDelivery != true) {
  //     for (var taxElement in orderModel.driverDeliveryTax ?? []) {
  //       driverDeliveryTaxAmount += Constant.calculateTax(
  //         amount: deliveryCharges.toString(),
  //         taxModel: taxElement,
  //       );
  //     }
  //   }
  //
  //   /// ---------------- PACKAGING TAX ----------------
  //   if (packagingCharge > 0) {
  //     for (var taxElement in orderModel.packagingTax ?? []) {
  //       packagingTaxAmount += Constant.calculateTax(
  //         amount: packagingCharge.toString(),
  //         taxModel: taxElement,
  //       );
  //     }
  //   }
  //
  //   /// ---------------- PLATFORM TAX ----------------
  //   if (platformFee > 0) {
  //     for (var taxElement in orderModel.platformTax ?? []) {
  //       platformTaxAmount += Constant.calculateTax(
  //         amount: platformFee.toString(),
  //         taxModel: taxElement,
  //       );
  //     }
  //   }
  //
  //   double driverAmount = 0.0;
  //   final isCOD = orderModel.paymentMethod?.toLowerCase() == "cod";
  //
  //   if (isCOD) {
  //     // Driver gives money back
  //     driverAmount = -((subTotal - totalDiscount) + productTaxAmount + orderTaxAmount + packagingTaxAmount + platformTaxAmount + packagingCharge + platformFee);
  //
  //     WalletTransactionModel codTxn = WalletTransactionModel(
  //       id: Constant.getUuid(),
  //       amount: driverAmount,
  //       date: Timestamp.now(),
  //       paymentMethod: "COD",
  //       transactionUser: "driver",
  //       userId: FireStoreUtils.getCurrentUid(),
  //       isTopup: false,
  //       note: "COD order amount deduction",
  //       orderId: orderModel.id,
  //       paymentStatus: "success",
  //     );
  //
  //     await FireStoreUtils.setWalletTransaction(codTxn);
  //   } else {
  //     // Online payment → driver earns
  //     driverAmount = deliveryCharges + deliveryTips + driverDeliveryTaxAmount;
  //
  //     WalletTransactionModel onlineTxn = WalletTransactionModel(
  //       id: Constant.getUuid(),
  //       amount: driverAmount,
  //       date: Timestamp.now(),
  //       paymentMethod: orderModel.paymentMethod ?? "online",
  //       transactionUser: "driver",
  //       userId: FireStoreUtils.getCurrentUid(),
  //       isTopup: true,
  //       note: "Delivery charge & tips credited",
  //       orderId: orderModel.id,
  //       paymentStatus: "success",
  //     );
  //
  //     await FireStoreUtils.setWalletTransaction(onlineTxn);
  //   }
  //
  //   // ---------------- UPDATE DRIVER WALLET ----------------
  //   await FireStoreUtils.updateUserWallet(
  //     userId: orderModel.driverID!,
  //     amount: driverAmount.toString(),
  //   );
  // }

  static Future<void> updateWallateAmount(OrderModel orderModel) async {
    double subTotal = 0.0;
    double specialDiscountAmount = 0.0;
    double couponAmount = 0.0;
    double productTaxAmount = 0.0;
    double orderTaxAmount = 0.0;
    double driverDeliveryTaxAmount = 0.0;
    double packagingTaxAmount = 0.0;
    double platformTaxAmount = 0.0;
    double platformFee = 0.0;
    double deliveryCharges = 0.0;
    double deliveryTips = 0.0;
    double packagingCharge = 0.0;

    /// ---------------- SUBTOTAL ----------------
    for (var element in orderModel.products ?? []) {
      final double discountPrice = double.tryParse(element.discountPrice?.toString() ?? '0') ?? 0.0;
      final double basePrice = double.tryParse(element.price?.toString() ?? '0') ?? 0.0;
      final double price = discountPrice > 0 ? discountPrice : basePrice;

      final double qty = double.tryParse(element.quantity?.toString() ?? '0') ?? 0.0;
      final double extras = double.tryParse(element.extrasPrice?.toString() ?? '0') ?? 0.0;

      subTotal += (price * qty) + (extras * qty);
    }

    /// ---------------- DISCOUNTS ----------------
    couponAmount = double.tryParse(orderModel.discount?.toString() ?? '0') ?? 0.0;

    if (orderModel.specialDiscount != null && orderModel.specialDiscount!['special_discount'] != null) {
      specialDiscountAmount = double.tryParse(orderModel.specialDiscount!['special_discount'].toString()) ?? 0.0;
    }

    final double totalDiscount = couponAmount + specialDiscountAmount;

    /// ---------------- DISCOUNT RATIO ----------------
    double discountRatio = 0.0;
    if (subTotal > 0 && totalDiscount > 0) {
      discountRatio = totalDiscount / subTotal;
    }

    /// ---------------- PRODUCT TAX (AFTER DISCOUNT) ----------------
    if (orderModel.taxScope == "product") {
      for (var element in orderModel.products ?? []) {
        final double discountPrice = double.tryParse(element.discountPrice?.toString() ?? '0') ?? 0.0;
        final double basePrice = double.tryParse(element.price?.toString() ?? '0') ?? 0.0;
        final double price = discountPrice > 0 ? discountPrice : basePrice;

        final double qty = double.tryParse(element.quantity?.toString() ?? '0') ?? 0.0;
        final double extras = double.tryParse(element.extrasPrice?.toString() ?? '0') ?? 0.0;

        final double itemAmount = (price * qty) + (extras * qty);

        final double discountedItemAmount = itemAmount - (itemAmount * discountRatio);

        for (var taxElement in element.taxSetting ?? []) {
          if (taxElement.type == "fix") {
            productTaxAmount += Constant.calculateTax(
              amount: discountedItemAmount.toString(),
              taxModel: taxElement,
            ) *
                qty;
          } else {
            productTaxAmount += Constant.calculateTax(
              amount: discountedItemAmount.toString(),
              taxModel: taxElement,
            );
          }
        }
      }
    }

    /// ---------------- ORDER LEVEL TAX ----------------
    if (orderModel.taxScope == "order") {
      for (var taxElement in orderModel.taxSetting ?? []) {
        orderTaxAmount += Constant.calculateTax(
          amount: (subTotal - totalDiscount).toString(),
          taxModel: taxElement,
        );
      }
    }

    /// ---------------- OTHER CHARGES ----------------
    deliveryCharges = double.tryParse(orderModel.deliveryCharge?.toString() ?? '0') ?? 0.0;
    deliveryTips = double.tryParse(orderModel.tipAmount?.toString() ?? '0') ?? 0.0;
    packagingCharge = double.tryParse(orderModel.vendor?.packagingCharge?.toString() ?? '0') ?? 0.0;
    platformFee = double.tryParse(orderModel.platformFee ?? '0.0') ?? 0.0;

    /// ---------------- DELIVERY TAX ----------------
    if (orderModel.takeAway != true && orderModel.vendor?.isSelfDelivery != true) {
      for (var taxElement in orderModel.driverDeliveryTax ?? []) {
        driverDeliveryTaxAmount += Constant.calculateTax(
          amount: deliveryCharges.toString(),
          taxModel: taxElement,
        );
      }
    }

    /// ---------------- PACKAGING TAX ----------------
    if (packagingCharge > 0) {
      for (var taxElement in orderModel.packagingTax ?? []) {
        packagingTaxAmount += Constant.calculateTax(
          amount: packagingCharge.toString(),
          taxModel: taxElement,
        );
      }
    }

    /// ---------------- PLATFORM TAX ----------------
    if (platformFee > 0) {
      for (var taxElement in orderModel.platformTax ?? []) {
        platformTaxAmount += Constant.calculateTax(
          amount: platformFee.toString(),
          taxModel: taxElement,
        );
      }
    }

    double driverAmount = 0.0;
    final isCOD = orderModel.paymentMethod?.toLowerCase() == "cod";

    if (isCOD) {
      // Driver collected the full order in cash from the customer,
      // including the delivery tax portion (driverDeliveryTaxAmount).
      // That tax money belongs to Tangzo, not the driver -- so it is
      // now included in what gets deducted/remitted back here.
      driverAmount = -((subTotal - totalDiscount) + productTaxAmount + orderTaxAmount + packagingTaxAmount + platformTaxAmount + driverDeliveryTaxAmount + packagingCharge + platformFee);

      WalletTransactionModel codTxn = WalletTransactionModel(
        id: Constant.getUuid(),
        amount: driverAmount,
        date: Timestamp.now(),
        paymentMethod: "COD",
        transactionUser: "driver",
        userId: FireStoreUtils.getCurrentUid(),
        isTopup: false,
        note: "COD order amount deduction",
        orderId: orderModel.id,
        paymentStatus: "success",
      );

      await FireStoreUtils.setWalletTransaction(codTxn);
    } else {
      // Online payment -> driver earns strictly the base delivery fee
      // plus customer tips. No tax money is ever included here.
      driverAmount = deliveryCharges + deliveryTips;

      WalletTransactionModel onlineTxn = WalletTransactionModel(
        id: Constant.getUuid(),
        amount: driverAmount,
        date: Timestamp.now(),
        paymentMethod: orderModel.paymentMethod ?? "online",
        transactionUser: "driver",
        userId: FireStoreUtils.getCurrentUid(),
        isTopup: true,
        note: "Delivery charge & tips credited",
        orderId: orderModel.id,
        paymentStatus: "success",
      );

      await FireStoreUtils.setWalletTransaction(onlineTxn);
    }

    // ---------------- UPDATE DRIVER WALLET ----------------
    final driverId = orderModel.driverID ?? FireStoreUtils.getCurrentUid();
    if (driverId.isEmpty) {
      throw Exception('Driver id missing for wallet update');
    }
    await FireStoreUtils.updateUserWallet(
      userId: driverId,
      amount: driverAmount.toString(),
    );
  }

  static Future<void> sendTopUpMail({required String amount, required String paymentMethod, required String tractionId}) async {
    try {
      EmailTemplateModel? emailTemplateModel = await FireStoreUtils.getEmailTemplates(Constant.walletTopup);
      if (emailTemplateModel == null || Constant.userModel == null) return;

      String newString = (emailTemplateModel.message ?? '').toString();
      newString = newString.replaceAll("{username}", "${Constant.userModel?.firstName ?? ''} ${Constant.userModel?.lastName ?? ''}".trim());
      newString = newString.replaceAll("{date}", DateFormat('yyyy-MM-dd').format(Timestamp.now().toDate()));
      newString = newString.replaceAll("{amount}", Constant.amountShow(amount: amount));
      newString = newString.replaceAll("{paymentmethod}", paymentMethod.toString());
      newString = newString.replaceAll("{transactionid}", tractionId.toString());
      newString = newString.replaceAll("{newwalletbalance}.", Constant.amountShow(amount: "${Constant.userModel?.walletAmount ?? 0.0}"));
      await Constant.sendMail(subject: emailTemplateModel.subject, isAdmin: emailTemplateModel.isSendToAdmin, body: newString, recipients: [Constant.userModel?.email]);
    } catch (e) {
      log('sendTopUpMail error: $e');
    }
  }

  static Future<List> getVendorCuisines(String id) async {
    List tagList = [];
    if (id.isEmpty) return tagList;
    try {
      final api = ApiService();
      final res = await api.get('${ApiConfig.vendorDetail(id)}/cuisines', needsAuth: false);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          tagList = decoded;
        } else if (decoded is Map && decoded['cuisines'] is List) {
          tagList = decoded['cuisines'];
        }
      }
    } catch (e) {
      log('getVendorCuisines error: $e');
    }
    return tagList;
  }

  static Future<NotificationModel?> getNotificationContent(String type) async {
    NotificationModel? notificationModel;
    try {
      final api = ApiService();
      final res = await api.get('/catalog/notification-templates', queryParams: {'type': type}, needsAuth: false);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
          notificationModel = NotificationModel.fromJson(decoded.first);
        } else if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          notificationModel = NotificationModel.fromJson(decoded);
        }
      }
    } catch (e) {
      log('getNotificationContent error: $e');
    }
    notificationModel ??= NotificationModel(id: "", message: "Notification setup is pending", subject: "setup notification", type: "");
    return notificationModel;
  }

  static Future<bool?> deleteUser() async {
    try {
      final api = ApiService();
      final res = await api.delete(ApiConfig.userMe);
      if (api.isSuccess(res)) {
        await api.clearSession();
        return true;
      }
    } catch (e, s) {
      log('FireStoreUtils.deleteUser $e $s');
    }
    return false;
  }

  static Future<bool> deleteAuthUser(String uid) async {
    final res = await deleteUser();
    return res == true;
  }

  static Future<List<DocumentModel>> getDocumentList() async {
    List<DocumentModel> documentList = [];
    try {
      final api = ApiService();
      final res = await api.get('/catalog/document-types', queryParams: {'audience': 'driver'}, needsAuth: false);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List ? decoded : (decoded is Map && decoded['documents'] is List ? decoded['documents'] : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            documentList.add(DocumentModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return documentList;
  }

  static Future<DriverDocumentModel?> getDocumentOfDriver() async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.userDocuments);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final docs = decoded
              .whereType<Map<String, dynamic>>()
              .map((e) => Documents.fromJson(e))
              .toList();
          return DriverDocumentModel(documents: docs);
        } else if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          return DriverDocumentModel.fromJson(decoded);
        }
      }
    } catch (e) {
      log('getDocumentOfDriver error: $e');
    }
    return null;
  }

  static Future addDriverInbox(InboxModel inboxModel) async {
    return await addInbox(inboxModel);
  }

  static Future addDriverChat(ConversationModel conversationModel) async {
    return await addChat(conversationModel);
  }

  static Future addRestaurantChat(ConversationModel conversationModel) async {
    return await addChat(conversationModel);
  }

  static Future<String> _uploadFileToBackend(File file, String folder) async {
    final token = Preferences.getString(Preferences.accessToken);
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}${ApiConfig.upload}'),
    );
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['folder'] = folder;
    request.files.add(await http.MultipartFile.fromPath('file', file.path));
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data is Map && data['url'] != null) {
        return data['url'].toString();
      }
    }
    throw Exception('Upload failed with status ${response.statusCode}');
  }

  static Future<Url> uploadChatImageToFireStorage(File image, BuildContext context) async {
    ShowToastDialog.showLoader("Please wait");
    try {
      final downloadUrl = await _uploadFileToBackend(image, 'images');
      ShowToastDialog.closeLoader();
      return Url(mime: 'image/png', url: downloadUrl);
    } catch (e) {
      ShowToastDialog.closeLoader();
      rethrow;
    }
  }

  static Future<ChatVideoContainer?> uploadChatVideoToFireStorage(BuildContext context, File video) async {
    try {
      ShowToastDialog.showLoader("Uploading video...");
      final String videoUrl = await _uploadFileToBackend(video, 'videos');
      ShowToastDialog.showLoader("Generating thumbnail...");
      File thumbnail = await VideoCompress.getFileThumbnail(
        video.path,
        quality: 75,
        position: -1,
      );
      final String thumbnailUrl = await _uploadFileToBackend(thumbnail, 'thumbnails');
      ShowToastDialog.closeLoader();
      return ChatVideoContainer(videoUrl: Url(url: videoUrl, mime: 'video/mp4'), thumbnailUrl: thumbnailUrl);
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Error: ${e.toString()}");
      return null;
    }
  }

  static Future<String> uploadVideoThumbnailToFireStorage(File file) async {
    return await _uploadFileToBackend(file, 'thumbnails');
  }

  static Future<bool> uploadDriverDocument(Documents documents) async {
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.userDocuments, {
        'documentTypeId': documents.documentId,
        if (documents.frontImage != null) 'frontImage': documents.frontImage,
        if (documents.backImage != null) 'backImage': documents.backImage,
      });
      return api.isSuccess(res);
    } catch (error) {
      log(error.toString());
      return false;
    }
  }

  static Future<WithdrawMethodModel?> getWithdrawMethod() async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.payoutMethod);
      if (api.isSuccess(res) && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          return WithdrawMethodModel.fromJson(decoded);
        }
      }
    } catch (e) {
      log('getWithdrawMethod error: $e');
    }
    return null;
  }

  static Future<WithdrawMethodModel?> setWithdrawMethod(WithdrawMethodModel withdrawMethodModel) async {
    if (withdrawMethodModel.id == null) {
      withdrawMethodModel.id = const Uuid().v4();
      withdrawMethodModel.userId = getCurrentUid();
    }
    try {
      final api = ApiService();
      await api.put(ApiConfig.payoutMethod, {'data': withdrawMethodModel.toJson()});
    } catch (e) {
      log('setWithdrawMethod error: $e');
    }
    return withdrawMethodModel;
  }

  static Future<List<WithdrawalModel>?> getWithdrawHistory() async {
    List<WithdrawalModel> walletTransactionList = [];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.payouts);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['items'] is List
                ? decoded['items']
                : (decoded is Map && decoded['payouts'] is List
                    ? decoded['payouts']
                    : (decoded is Map && decoded['data'] is List ? decoded['data'] : [])));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            walletTransactionList.add(WithdrawalModel.fromJson(element));
          }
        }
      }
    } catch (error) {
      log(error.toString());
    }
    return walletTransactionList;
  }

  static Future<void> sendPayoutMail({required String amount, required String payoutrequestid}) async {
    EmailTemplateModel? emailTemplateModel = await FireStoreUtils.getEmailTemplates(Constant.payoutRequest);
    if (emailTemplateModel == null) return;

    String body = emailTemplateModel.subject.toString();
    body = body.replaceAll("{userid}", Constant.userModel!.id.toString());

    String newString = emailTemplateModel.message.toString();
    newString = newString.replaceAll("{username}", Constant.userModel!.fullName());
    newString = newString.replaceAll("{userid}", Constant.userModel!.id.toString());
    newString = newString.replaceAll("{amount}", Constant.amountShow(amount: amount));
    newString = newString.replaceAll("{payoutrequestid}", payoutrequestid.toString());
    newString = newString.replaceAll("{usercontactinfo}", "${Constant.userModel!.email}\n${Constant.userModel!.phoneNumber}");
    await Constant.sendMail(subject: body, isAdmin: emailTemplateModel.isSendToAdmin, body: newString, recipients: [Constant.userModel!.email]);
  }

  static Future<bool> withdrawWalletAmount(WithdrawalModel userModel) async {
    try {
      final api = ApiService();
      final res = await api.post(ApiConfig.payouts, userModel.toJson());
      return api.isSuccess(res);
    } catch (error) {
      log("Failed to withdrawWalletAmount: $error");
      return false;
    }
  }

  static Future<bool> getFirestOrderOrNOt(OrderModel orderModel) async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.orders);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['items'] is List
                ? decoded['items']
                : (decoded is Map && decoded['orders'] is List ? decoded['orders'] : []));
        return list.length <= 1;
      }
    } catch (e) {
      log('getFirestOrderOrNOt error: $e');
    }
    return false;
  }

  static Future updateReferralAmount(OrderModel orderModel) async {
    if (orderModel.id == null || orderModel.id!.isEmpty) return;
    try {
      final api = ApiService();
      final res = await api.post('/referrals/reward', {'orderId': orderModel.id});
      if (!api.isSuccess(res)) {
        log('updateReferralAmount non-2xx: ${res.statusCode}');
      }
    } catch (e) {
      log('updateReferralAmount error: $e');
    }
  }

  static void setSeen() {
    final currentUserId = FireStoreUtils.getCurrentUid();
    if (currentUserId.isEmpty) return;
    ApiService().post('/chat/threads/$currentUserId/seen', {}).catchError((e) {
      log('setSeen error: $e');
      return http.Response('', 500);
    });
  }

  static void stopSeenListener() {}

  static Future<ConversationModel> addChat(ConversationModel conversationModel, {String? threadId}) async {
    var id = threadId;
    if ((id == null || id.isEmpty) && conversationModel.orderId != null && conversationModel.orderId!.isNotEmpty) {
      final withRole = conversationModel.receiverId == 'vendor' ? 'vendor' : 'customer';
      final res = await ApiService().post('/chat/threads', {
        'orderId': conversationModel.orderId,
        'with': withRole,
      });
      if (ApiService().isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['id'] != null) {
          id = decoded['id'].toString();
        }
      }
    }
    if (id != null && id.isNotEmpty) {
      await ApiService().post('/chat/threads/$id/messages', {
        'messageType': conversationModel.messageType ?? 'text',
        if (conversationModel.message != null && conversationModel.message!.isNotEmpty)
          'message': conversationModel.message,
        if (conversationModel.url != null && conversationModel.url!.url.isNotEmpty)
          'url': conversationModel.url!.url,
        if (conversationModel.url != null && conversationModel.url!.mime.isNotEmpty)
          'mime': conversationModel.url!.mime,
        if (conversationModel.videoThumbnail != null && conversationModel.videoThumbnail!.isNotEmpty)
          'videoThumbnail': conversationModel.videoThumbnail,
      });
    }
    return conversationModel;
  }

  static Future<InboxModel> addInbox(InboxModel inboxModel) async {
    if (inboxModel.orderId != null && inboxModel.orderId!.isNotEmpty) {
      final withRole = inboxModel.receiverId == 'vendor' ? 'vendor' : 'customer';
      await ApiService().post('/chat/threads', {
        'orderId': inboxModel.orderId,
        'with': withRole,
      });
    }
    return inboxModel;
  }

  static Future<UserModel?> getUserByPhoneNumber(
      {required String countryCode, required String phoneNumber}) async {
    log("getUserByPhoneNumber: /users/lookup is not supported by backend; skipping.");
    return null;
  }

  static Future<UserModel?> getUserByEmail(String email) async {
    log("getUserByEmail: /users/lookup is not supported by backend; skipping.");
    return null;
  }

  static void setSeenChatForOrder({required String orderId, String? threadId}) {
    final id = (threadId != null && threadId.isNotEmpty) ? threadId : orderId;
    if (id.isEmpty) return;
    ApiService().post('/chat/threads/$id/seen', {}).catchError((e) {
      log('setSeenChatForOrder error: $e');
      return http.Response('', 500);
    });
  }

  static Future<UserModel?> getUserByEmailRole(String email) async {
    log("getUserByEmailRole: /users/lookup is not supported by backend; skipping.");
    return null;
  }

  static void stopSeenForOrderListener() {}

  static Future<void> _loadDriverCashbackOfferSetting() async {
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.settings, needsAuth: false);
      if (api.isSuccess(res)) {
        final data = api.parseResponse(res);
        final offer = data['driverCashbackOffer'];
        if (offer is Map) {
          Constant.isDriverCashbackActive = offer['isEnable'] ?? false;
        }
      }
    } catch (e) {
      log('load driverCashbackOffer: $e');
    }
  }

  /// Fresh read used right before attaching cashback (avoids stale in-memory flag).
  static Future<bool> refreshDriverCashbackOfferEnabled() async {
    await _loadDriverCashbackOfferSetting();
    return Constant.isDriverCashbackActive;
  }

  static Future<List<DriverCashbackModel>> getAllDriverCashbacks() async {
    final list = <DriverCashbackModel>[];
    try {
      final api = ApiService();
      final res = await api.get(ApiConfig.cashbacks);
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> items = decoded is List ? decoded : (decoded is Map && decoded['cashbacks'] is List ? decoded['cashbacks'] : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        for (final doc in items) {
          if (doc is Map<String, dynamic>) {
            list.add(DriverCashbackModel.fromJson(doc));
          }
        }
      }
    } catch (e) {
      log('getAllDriverCashbacks: $e');
    }
    return list;
  }

  static Future<List<DriverCashbackRedeemModel>> getDriverRedeemedCashbacks(
    String cashbackId,
    String driverId,
  ) async {
    final list = <DriverCashbackRedeemModel>[];
    try {
      final api = ApiService();
      final res = await api.get(
        '${ApiConfig.cashbacks}/redeemed',
        queryParams: {'cashbackId': cashbackId, 'userId': driverId},
      );
      if (api.isSuccess(res)) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> items = decoded is List ? decoded : (decoded is Map && decoded['data'] is List ? decoded['data'] : []);
        for (final doc in items) {
          if (doc is Map<String, dynamic>) {
            list.add(DriverCashbackRedeemModel.fromJson(doc));
          }
        }
      }
    } catch (e) {
      log('getDriverRedeemedCashbacks: $e');
    }
    return list;
  }

  static Future<bool> setDriverCashbackRedeem(DriverCashbackRedeemModel model) async {
    try {
      final api = ApiService();
      final res = await api.post('${ApiConfig.cashbacks}/redeems', model.toJson());
      return api.isSuccess(res);
    } catch (e) {
      log('setDriverCashbackRedeem: $e');
      return false;
    }
  }

  static Future<bool> deleteDriverCashbackRedeem(OrderModel orderModel) async {
    try {
      final api = ApiService();
      final res = await api.delete('${ApiConfig.cashbacks}/redeems/${orderModel.id ?? ''}');
      return api.isSuccess(res);
    } catch (e) {
      log('deleteDriverCashbackRedeem: $e');
      return false;
    }
  }
}
