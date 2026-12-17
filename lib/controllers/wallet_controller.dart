import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:driver/utils/timestamp.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/controllers/cashfree_service_controller.dart';
import 'package:driver/controllers/instamojo_service_controller.dart';
import 'package:driver/controllers/mtnmomo_controller.dart';
import 'package:driver/controllers/paymongo_controller.dart';
import 'package:driver/models/cashfree_model.dart';
import 'package:driver/models/foloosi_model.dart';
import 'package:driver/models/instamojo_model.dart';
import 'package:driver/models/mtnmomo_model.dart';
import 'package:driver/models/payment_model/mid_trans.dart';
import 'package:driver/models/payment_model/orange_money.dart';
import 'package:driver/models/payment_model/xendit.dart';
import 'package:driver/models/paymongo_model.dart';
import 'package:driver/models/phonepe_model.dart';
import 'package:driver/payment/MercadoPagoScreen.dart';
import 'package:driver/payment/PayFastScreen.dart';
import 'package:driver/payment/getPaytmTxtToken.dart';
import 'package:driver/payment/midtrans_screen.dart';
import 'package:driver/payment/mtn_momo_payment_screen.dart';
import 'package:driver/payment/orangePayScreen.dart';
import 'package:driver/payment/paystack/pay_stack_screen.dart';
import 'package:driver/payment/paystack/pay_stack_url_model.dart';
import 'package:driver/payment/paystack/paystack_url_genrater.dart';
import 'package:driver/payment/weburlservicescreen.dart';
import 'package:driver/payment/xenditModel.dart';
import 'package:driver/payment/xenditScreen.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:flutter_paypal/flutter_paypal.dart';
// import 'package:foloosi_plugins/foloosi_plugins.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:driver/models/payment_model/flutter_wave_model.dart';
import 'package:driver/models/payment_model/mercado_pago_model.dart';
import 'package:driver/models/payment_model/pay_fast_model.dart';
import 'package:driver/models/payment_model/pay_stack_model.dart';
import 'package:driver/models/payment_model/paypal_model.dart';
import 'package:driver/models/payment_model/paytm_model.dart';
import 'package:driver/models/payment_model/razorpay_model.dart';
import 'package:driver/models/payment_model/stripe_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/models/wallet_transaction_model.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/preferences.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:math' as maths;
import 'package:http/http.dart' as http;
import 'package:driver/models/withdraw_method_model.dart';
import 'package:driver/models/withdrawal_model.dart';
import 'package:flutter_stripe/flutter_stripe.dart' as flutterStipe;
import 'package:uuid/uuid.dart';

class WalletController extends GetxController {
  RxBool isLoading = true.obs;
  RxBool isLoadingPayment = true.obs;

  Rx<TextEditingController> topUpAmountController = TextEditingController().obs;
  RxString selectedPaymentMethod = "".obs;

  Rx<TextEditingController> amountTextFieldController = TextEditingController().obs;
  Rx<TextEditingController> noteTextFieldController = TextEditingController().obs;

  Rx<UserModel> userModel = UserModel().obs;
  RxList<WalletTransactionModel> walletTopTransactionList = <WalletTransactionModel>[].obs;
  RxList<WithdrawalModel> withdrawalList = <WithdrawalModel>[].obs;

  // RxList<OrderModel> dailyEarningList = <OrderModel>[].obs;
  // RxList<OrderModel> monthlyEarningList = <OrderModel>[].obs;
  // RxList<OrderModel> yearlyEarningList = <OrderModel>[].obs;

  RxInt selectedTabIndex = 0.obs;
  RxInt selectedValue = 0.obs;

  Rx<WithdrawMethodModel> withdrawMethodModel = WithdrawMethodModel().obs;
  RxBool isWithdrawBTnEnabled = true.obs;

  @override
  void onInit() {
    getPaymentSettings();
    getWalletTransaction();
    super.onInit();
  }

  Rx<PayFastModel> payFastModel = PayFastModel().obs;
  Rx<MercadoPagoModel> mercadoPagoModel = MercadoPagoModel().obs;
  Rx<PayPalModel> payPalModel = PayPalModel().obs;
  Rx<StripeModel> stripeModel = StripeModel().obs;
  Rx<FlutterWaveModel> flutterWaveModel = FlutterWaveModel().obs;
  Rx<PayStackModel> payStackModel = PayStackModel().obs;
  Rx<PaytmModel> paytmModel = PaytmModel().obs;
  Rx<RazorPayModel> razorPayModel = RazorPayModel().obs;

  Rx<MidTrans> midTransModel = MidTrans().obs;
  Rx<OrangeMoney> orangeMoneyModel = OrangeMoney().obs;
  Rx<Xendit> xenditModel = Xendit().obs;
  Rx<MtnMomo> mtnMomoModel = MtnMomo().obs;
  Rx<PhonePe> phonePeModel = PhonePe().obs;
  Rx<Instamojo> instamojoModel = Instamojo().obs;
  Rx<Foloosi> foloosiModel = Foloosi().obs;
  Rx<PayMongo> payMongoModel = PayMongo().obs;
  Rx<Cashfree> cashfreeModel = Cashfree().obs;

  T? _decodePref<T>(String key, T Function(Map<String, dynamic>) fromJson) {
    final raw = Preferences.getString(key);
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return fromJson(decoded);
      }
    } catch (e) {
      log('Failed to decode payment setting $key: $e');
    }
    return null;
  }

  Future<void> getPaymentSettings() async {
    isLoadingPayment.value = true;
    try {
      await FireStoreUtils.getPaymentSettingsData();
      payFastModel.value = _decodePref(Preferences.payFastSettings, PayFastModel.fromJson) ?? PayFastModel();
      mercadoPagoModel.value = _decodePref(Preferences.mercadoPago, MercadoPagoModel.fromJson) ?? MercadoPagoModel();
      payPalModel.value = _decodePref(Preferences.paypalSettings, PayPalModel.fromJson) ?? PayPalModel();
      stripeModel.value = _decodePref(Preferences.stripeSettings, StripeModel.fromJson) ?? StripeModel();
      flutterWaveModel.value = _decodePref(Preferences.flutterWave, FlutterWaveModel.fromJson) ?? FlutterWaveModel();
      payStackModel.value = _decodePref(Preferences.payStack, PayStackModel.fromJson) ?? PayStackModel();
      paytmModel.value = _decodePref(Preferences.paytmSettings, PaytmModel.fromJson) ?? PaytmModel();
      razorPayModel.value = _decodePref(Preferences.razorpaySettings, RazorPayModel.fromJson) ?? RazorPayModel();
      midTransModel.value = _decodePref(Preferences.midTransSettings, MidTrans.fromJson) ?? MidTrans();
      orangeMoneyModel.value = _decodePref(Preferences.orangeMoneySettings, OrangeMoney.fromJson) ?? OrangeMoney();
      xenditModel.value = _decodePref(Preferences.xenditSettings, Xendit.fromJson) ?? Xendit();
      mtnMomoModel.value = _decodePref(Preferences.mtnMomoSettings, MtnMomo.fromJson) ?? MtnMomo();
      phonePeModel.value = _decodePref(Preferences.phonePaySettings, PhonePe.fromJson) ?? PhonePe();
      instamojoModel.value = _decodePref(Preferences.instamojoSettings, Instamojo.fromJson) ?? Instamojo();
      foloosiModel.value = _decodePref(Preferences.foloosiSettings, Foloosi.fromJson) ?? Foloosi();
      payMongoModel.value = _decodePref(Preferences.payMongoSettings, PayMongo.fromJson) ?? PayMongo();
      cashfreeModel.value = _decodePref(Preferences.cashFreeSettings, Cashfree.fromJson) ?? Cashfree();

      if (cashfreeModel.value.enable == true) {
        selectedPaymentMethod.value = "cashfree";
      } else if (payStackModel.value.isEnable == true) {
        selectedPaymentMethod.value = "payStack";
      } else if (stripeModel.value.isEnabled == true) {
        selectedPaymentMethod.value = "stripe";
      } else if (razorPayModel.value.isEnabled == true) {
        selectedPaymentMethod.value = "razorpay";
      } else {
        selectedPaymentMethod.value = '';
      }
      if (stripeModel.value.isEnabled == true) {
        flutterStipe.Stripe.publishableKey = stripeModel.value.clientpublishableKey.toString();
        flutterStipe.Stripe.merchantIdentifier = 'Foodie Driver';
        flutterStipe.Stripe.instance.applySettings();
      }
      setRef();

      razorPay.on(Razorpay.EVENT_PAYMENT_SUCCESS, handlePaymentSuccess);
      razorPay.on(Razorpay.EVENT_EXTERNAL_WALLET, handleExternalWaller);
      razorPay.on(Razorpay.EVENT_PAYMENT_ERROR, handlePaymentError);
    } catch (e) {
      log('getPaymentSettings error: $e');
    } finally {
      isLoadingPayment.value = false;
    }
  }

  Future<void> getWalletTransaction() async {
    await FireStoreUtils.getWalletTransaction().then(
      (value) {
        if (value != null) {
          walletTopTransactionList.value = value;
        }
      },
    );

    await FireStoreUtils.getWithdrawHistory().then(
      (value) {
        if (value != null) {
          withdrawalList.value = value;
        }
      },
    );

    // DateTime nowDate = DateTime.now();
    //
    // await FireStoreUtils.fireStore
    //     .collection(CollectionName.restaurantOrders)
    //     .where('driverID', isEqualTo: Constant.userModel!.id.toString())
    //     .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(nowDate.year, nowDate.month, nowDate.day)))
    //     .orderBy('createdAt', descending: true)
    //     .get()
    //     .then((value) {
    //   dailyEarningList.clear();
    //   for (var element in value.docs) {
    //     OrderModel dailyEarningModel = OrderModel.fromJson(element.data());
    //     dailyEarningList.add(dailyEarningModel);
    //   }
    // }).catchError((error) {
    //   log(error.toString());
    // });
    //
    // await FireStoreUtils.fireStore
    //     .collection(CollectionName.restaurantOrders)
    //     .where('driverID', isEqualTo: Constant.userModel!.id.toString())
    //     .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(nowDate.year, nowDate.month)))
    //     .orderBy('createdAt', descending: true)
    //     .get()
    //     .then((value) {
    //   monthlyEarningList.clear();
    //   for (var element in value.docs) {
    //     OrderModel dailyEarningModel = OrderModel.fromJson(element.data());
    //     monthlyEarningList.add(dailyEarningModel);
    //   }
    // }).catchError((error) {
    //   log(error.toString());
    // });
    //
    // await FireStoreUtils.fireStore
    //     .collection(CollectionName.restaurantOrders)
    //     .where('driverID', isEqualTo: Constant.userModel!.id.toString())
    //     .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(nowDate.year)))
    //     .orderBy('createdAt', descending: true)
    //     .get()
    //     .then((value) {
    //   yearlyEarningList.clear();
    //   for (var element in value.docs) {
    //     OrderModel dailyEarningModel = OrderModel.fromJson(element.data());
    //     yearlyEarningList.add(dailyEarningModel);
    //   }
    // }).catchError((error) {
    //   log(error.toString());
    // });

    await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid()).then(
      (value) {
        if (value != null) {
          if (FireStoreUtils.lastWalletBalance != null) {
            value.walletAmount = FireStoreUtils.lastWalletBalance;
          }
          userModel.value = value;
          Constant.userModel = value;
          if (Get.isRegistered<DashBoardController>()) {
            Get.find<DashBoardController>().userModel.value = value;
            Get.find<DashBoardController>().userModel.refresh();
          }
        }
      },
    );
    await getPaymentMethod();
    isLoading.value = false;
  }

  Future<void> getPaymentMethod() async {
    // await FireStoreUtils.fireStore.collection(CollectionName.settings).doc("razorpaySettings").get().then((user) {
    //   try {
    //     razorPayModel.value = RazorPayModel.fromJson(user.data() ?? {});
    //   } catch (e) {
    //     debugPrint('FireStoreUtils.getUserByID failed to parse user object ${user.id}');
    //   }
    // });

    // await FireStoreUtils.fireStore.collection(CollectionName.settings).doc("paypalSettings").get().then((paypalData) {
    //   try {
    //     payPalModel.value = PayPalModel.fromJson(paypalData.data() ?? {});
    //   } catch (error) {
    //     debugPrint(error.toString());
    //   }
    // });

    // await FireStoreUtils.fireStore.collection(CollectionName.settings).doc("stripeSettings").get().then((paypalData) {
    //   try {
    //     stripeModel.value = StripeModel.fromJson(paypalData.data() ?? {});
    //   } catch (error) {
    //     debugPrint(error.toString());
    //   }
    // });

    // await FireStoreUtils.fireStore.collection(CollectionName.settings).doc("flutterWave").get().then((paypalData) {
    //   try {
    //     flutterWaveModel.value = FlutterWaveModel.fromJson(paypalData.data() ?? {});
    //   } catch (error) {
    //     debugPrint(error.toString());
    //   }
    // });

    await FireStoreUtils.getWithdrawMethod().then(
      (value) {
        if (value != null) {
          withdrawMethodModel.value = value;
        }
      },
    );
  }

  Future<void> walletTopUp() async {
    ShowToastDialog.showLoader("Please wait");
    try {
      final parsedAmount = double.tryParse(topUpAmountController.value.text) ?? 0.0;
      WalletTransactionModel transactionModel = WalletTransactionModel(
          id: Constant.getUuid(),
          amount: parsedAmount,
          date: Timestamp.now(),
          paymentMethod: selectedPaymentMethod.value,
          transactionUser: "driver",
          userId: FireStoreUtils.getCurrentUid(),
          isTopup: true,
          note: "Wallet Top-up",
          paymentStatus: "success");

      final isTransactionAdded = await FireStoreUtils.setWalletTransaction(transactionModel);
      if (isTransactionAdded == true) {
        await FireStoreUtils.updateUserWallet(
          amount: topUpAmountController.value.text,
          userId: FireStoreUtils.getCurrentUid(),
        );
        await FireStoreUtils.sendTopUpMail(amount: topUpAmountController.value.text, paymentMethod: selectedPaymentMethod.value, tractionId: transactionModel.id ?? '');
        await getWalletTransaction();
        ShowToastDialog.closeLoader();
        Get.back();
        ShowToastDialog.showToast("Amount Top-up successfully");
      } else {
        await getWalletTransaction();
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("Please use Cashfree to complete wallet top-up.");
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to update wallet: $e");
    }
  }

  // final _flutterPaypalNativePlugin = FlutterPaypalNative.instance;

  // void initPayPal() async {
  //   //set debugMode for error logging
  //   FlutterPaypalNative.isDebugMode = paytmModel.value.isSandboxEnabled == true ? true : false;

  //   //initiate payPal plugin
  //   await _flutterPaypalNativePlugin.init(
  //     //your app id !!! No Underscore!!! see readme.md for help
  //     returnUrl: "com.parkme://paypalpay",
  //     //client id from developer dashboard
  //     clientID: payPalModel.value.paypalClient.toString(),
  //     //sandbox, staging, live etc
  //     payPalEnvironment: payPalModel.value.isLive == false ? FPayPalEnvironment.sandbox : FPayPalEnvironment.live,
  //     //what currency do you plan to use? default is US dollars
  //     currencyCode: FPayPalCurrencyCode.usd,
  //     //action paynow?
  //     action: FPayPalUserAction.payNow,
  //   );

  //   //call backs for payment
  //   _flutterPaypalNativePlugin.setPayPalOrderCallback(
  //     callback: FPayPalOrderCallback(
  //       onCancel: () {
  //         //user canceled the payment
  //         ShowToastDialog.showToast("Payment canceled");
  //       },
  //       onSuccess: (data) {
  //         //successfully paid
  //         //remove all items from queue
  //         // _flutterPaypalNativePlugin.removeAllPurchaseItems();
  //         ShowToastDialog.showToast("Payment Successful!!");
  //         walletTopUp();
  //       },
  //       onError: (data) {
  //         //an error occured
  //         ShowToastDialog.showToast("error: ${data.reason}");
  //       },
  //       onShippingChange: (data) {
  //         //the user updated the shipping address
  //         ShowToastDialog.showToast("shipping change: ${data.shippingChangeAddress?.adminArea1 ?? ""}");
  //       },
  //     ),
  //   );
  // }

//Paypal
  void paypalPaymentSheet(String amount, context) {
    String amountData = double.parse(amount).toStringAsFixed(Constant.currencyModel?.decimalDigits ?? 2);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (BuildContext context) => UsePaypal(
            sandboxMode: payPalModel.value.isLive == true ? false : true,
            clientId: payPalModel.value.paypalClient ?? '',
            secretKey: payPalModel.value.paypalSecret ?? '',
            returnURL: "com.parkme://paypalpay",
            cancelURL: "com.parkme://paypalpay",
            transactions: [
              {
                "amount": {
                  "total": amountData,
                  "currency": "USD",
                  "details": {"subtotal": amountData}
                },
              }
            ],
            note: "Contact us for any questions on your order.",
            onSuccess: (Map params) async {
              log("onSuccess: $params");
              getWalletTransaction();
              ShowToastDialog.showToast("Payment Successful!!");
            },
            onError: (error) {
              log("onError: $error");
              Get.back();
              ShowToastDialog.showToast("Payment UnSuccessful!!");
            },
            onCancel: (params) {
              log("onError: $params");
              Get.back();
              ShowToastDialog.showToast("Payment UnSuccessful!!");
            }),
      ),
    );
  }

  // Strip
  Future<void> stripeMakePayment({required String amount}) async {
    try {
      ShowToastDialog.showLoader("Please wait");
      await flutterStipe.Stripe.instance.resetPaymentSheetCustomer();
      Map<String, dynamic>? paymentIntentData = await createStripeIntent(amount: amount);
      log("stripe Responce====>$paymentIntentData");
      if (paymentIntentData!.containsKey("error")) {
        ShowToastDialog.closeLoader();
        Get.back();
        ShowToastDialog.showToast("Something went wrong, please contact admin.");
      } else {
        await flutterStipe.Stripe.instance.initPaymentSheet(
            paymentSheetParameters: flutterStipe.SetupPaymentSheetParameters(
                paymentIntentClientSecret: paymentIntentData['client_secret'],
                allowsDelayedPaymentMethods: false,
                googlePay: const flutterStipe.PaymentSheetGooglePay(
                  merchantCountryCode: 'US',
                  testEnv: true,
                  currencyCode: "USD",
                ),
                customFlow: true,
                style: ThemeMode.system,
                appearance: flutterStipe.PaymentSheetAppearance(
                  colors: flutterStipe.PaymentSheetAppearanceColors(
                    primary: AppThemeData.driverApp300,
                  ),
                ),
                merchantDisplayName: 'Tangzo'));
        displayStripePaymentSheet(amount: amount);
      }
    } catch (e, s) {
      log("$e \n$s");
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("exception:$e \n$s");
    }
  }

  Future<void> displayStripePaymentSheet({required String amount}) async {
    try {
      ShowToastDialog.closeLoader();
      await flutterStipe.Stripe.instance.presentPaymentSheet().then((value) {
        ShowToastDialog.showToast("Payment successfully");
        walletTopUp();
      });
    } on flutterStipe.StripeException catch (e) {
      if (e.error.code == flutterStipe.FailureCode.Canceled) {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("Payment cancelled");
      } else {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast(e.error.localizedMessage ?? "Payment failed");
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast(e.toString());
    }
  }

  Future<dynamic> createStripeIntent({required String amount}) async {
    try {
      Map<String, dynamic> body = {
        'amount': ((double.parse(amount) * 100).round()).toString(),
        'currency': "USD",
        'payment_method_types[]': 'card',
        "description": "Strip Payment",
        "shipping[name]": userModel.value.fullName(),
        "shipping[address][line1]": "510 Townsend St",
        "shipping[address][postal_code]": "98140",
        "shipping[address][city]": "San Francisco",
        "shipping[address][state]": "CA",
        "shipping[address][country]": "US",
      };
      var stripeSecret = stripeModel.value.stripeSecret;
      var response =
          await http.post(Uri.parse('https://api.stripe.com/v1/payment_intents'), body: body, headers: {'Authorization': 'Bearer $stripeSecret', 'Content-Type': 'application/x-www-form-urlencoded'});

      return jsonDecode(response.body);
    } catch (e) {
      log(e.toString());
    }
  }

  //mercadoo
  Future<Null> mercadoPagoMakePayment({required BuildContext context, required String amount}) async {
    ShowToastDialog.showLoader("Please wait");
    final headers = {
      'Authorization': 'Bearer ${mercadoPagoModel.value.accessToken}',
      'Content-Type': 'application/json',
    };

    final body = jsonEncode({
      "items": [
        {
          "title": "Test",
          "description": "Test Payment",
          "quantity": 1,
          "currency_id": "BRL", // or your preferred currency
          "unit_price": double.parse(amount),
        }
      ],
      "payer": {"email": userModel.value.email},
      "back_urls": {
        "failure": "${Constant.globalUrl}payment/failure",
        "pending": "${Constant.globalUrl}payment/pending",
        "success": "${Constant.globalUrl}payment/success",
      },
      "auto_return": "approved" // Automatically return after payment is approved
    });

    final response = await http.post(
      Uri.parse("https://api.mercadopago.com/checkout/preferences"),
      headers: headers,
      body: body,
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = jsonDecode(response.body);
      Get.to(MercadoPagoScreen(initialURl: data['init_point']))!.then((value) {
        ShowToastDialog.closeLoader();
        if (value == true) {
          ShowToastDialog.showToast("Payment Successful!!");
          walletTopUp();
        } else {
          ShowToastDialog.showToast("Payment UnSuccessful!!");
        }
      });
    } else {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to initialize payment, credentials are invalid or not authorized.Please check credentials, environment (sandbox/live), and account region.");

      print('Error creating preference: ${response.body}');
      return null;
    }
  }

  ///PayStack Payment Method
  Future<void> payStackPayment(String totalAmount) async {
    ShowToastDialog.showLoader("Please wait");
    await PayStackURLGen.payStackURLGen(amount: (double.parse(totalAmount) * 100).toString(), currency: "ZAR", secretKey: payStackModel.value.secretKey.toString(), userModel: userModel.value)
        .then((value) async {
      if (value != null) {
        PayStackUrlModel payStackModel0 = value;
        Get.to(PayStackScreen(
          secretKey: payStackModel.value.secretKey.toString(),
          callBackUrl: payStackModel.value.callbackURL.toString(),
          initialURl: payStackModel0.data.authorizationUrl,
          amount: totalAmount,
          reference: payStackModel0.data.reference,
        ))!
            .then((value) {
          ShowToastDialog.closeLoader();
          if (value) {
            ShowToastDialog.showToast("Payment Successful!!");
            walletTopUp();
          } else {
            ShowToastDialog.showToast("Payment UnSuccessful!!");
          }
        });
      } else {
        ShowToastDialog.showToast("Something went wrong, please contact admin.");
      }
    });
  }

  //flutter wave Payment Method
  Future<Null> flutterWaveInitiatePayment({required BuildContext context, required String amount}) async {
    ShowToastDialog.showLoader("Please wait");
    final url = Uri.parse('https://api.flutterwave.com/v3/payments');
    final headers = {
      'Authorization': 'Bearer ${flutterWaveModel.value.secretKey}',
      'Content-Type': 'application/json',
    };

    final body = jsonEncode({
      "tx_ref": _ref,
      "amount": amount,
      "currency": "NGN",
      "redirect_url": "${Constant.globalUrl}payment/success",
      "payment_options": "ussd, card, barter, payattitude",
      "customer": {
        "email": userModel.value.email.toString(),
        "phonenumber": userModel.value.phoneNumber, // Add a real phone number
        "name": userModel.value.fullName(), // Add a real customer name
      },
      "customizations": {
        "title": "Payment for Services",
        "description": "Payment for XYZ services",
      }
    });

    final response = await http.post(url, headers: headers, body: body);

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      Get.to(MercadoPagoScreen(initialURl: data['data']['link']))!.then((value) {
        ShowToastDialog.closeLoader();
        if (value == true) {
          ShowToastDialog.showToast("Payment Successful!!");
          walletTopUp();
        } else {
          ShowToastDialog.showToast("Payment UnSuccessful!!");
        }
      });
    } else {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to initialize payment, credentials are invalid or not authorized.Please check credentials, environment (sandbox/live), and account region.");

      return null;
    }
  }

  String? _ref;

  void setRef() {
    maths.Random numRef = maths.Random();
    int year = DateTime.now().year;
    int refNumber = numRef.nextInt(20000);
    if (Platform.isAndroid) {
      _ref = "AndroidRef$year$refNumber";
    } else if (Platform.isIOS) {
      _ref = "IOSRef$year$refNumber";
    }
  }

  // payFast
  void payFastPayment({required BuildContext context, required String amount}) {
    ShowToastDialog.showLoader("Please wait");
    PayStackURLGen.getPayHTML(payFastSettingData: payFastModel.value, amount: amount.toString(), userModel: userModel.value).then((String? value) async {
      bool isDone = await Get.to(PayFastScreen(htmlData: value!, payFastSettingData: payFastModel.value));
      ShowToastDialog.closeLoader();
      if (isDone) {
        Get.back();
        ShowToastDialog.showToast("Payment successfully");
        walletTopUp();
      } else {
        Get.back();
        ShowToastDialog.showToast("Payment Failed");
      }
    });
  }

  ///Paytm payment function
  Future<void> getPaytmCheckSum(context, {required double amount}) async {
    ShowToastDialog.showLoader("Please wait");
    final String orderId = DateTime.now().millisecondsSinceEpoch.toString();
    String getChecksum = "${Constant.globalUrl}payments/getpaytmchecksum";

    final response = await http.post(
        Uri.parse(
          getChecksum,
        ),
        headers: {},
        body: {
          "mid": paytmModel.value.paytmMID.toString(),
          "order_id": orderId,
          "key_secret": paytmModel.value.pAYTMMERCHANTKEY.toString(),
        });

    final data = jsonDecode(response.body);
    await verifyCheckSum(checkSum: data["code"], amount: amount, orderId: orderId).then((value) {
      initiatePayment(amount: amount, orderId: orderId).then((value) {
        if (value != null) {
          String callback = "";
          if (paytmModel.value.isSandboxEnabled == true) {
            callback = "${callback}https://securegw-stage.paytm.in/theia/paytmCallback?ORDER_ID=$orderId";
          } else {
            callback = "${callback}https://securegw.paytm.in/theia/paytmCallback?ORDER_ID=$orderId";
          }

          GetPaymentTxtTokenModel result = value;
          startTransaction(context, txnTokenBy: result.body.txnToken, orderId: orderId, amount: amount, callBackURL: callback, isStaging: paytmModel.value.isSandboxEnabled);
        } else {
          ShowToastDialog.closeLoader();
        }
      });
    });
  }

  Future<void> startTransaction(context, {required String txnTokenBy, required orderId, required double amount, required callBackURL, required isStaging}) async {
    // try {
    ShowToastDialog.closeLoader();
    //   var response = AllInOneSdk.startTransaction(
    //     paytmModel.value.paytmMID.toString(),
    //     orderId,
    //     amount.toString(),
    //     txnTokenBy,
    //     callBackURL,
    //     isStaging,
    //     true,
    //     true,
    //   );

    //   response.then((value) {
    //     if (value!["RESPMSG"] == "Txn Success") {
    //       print("txt done!!");
    //       ShowToastDialog.showToast("Payment Successful!!");
    //       walletTopUp();
    //     }
    //   }).catchError((onError) {
    //     if (onError is PlatformException) {
    //       Get.back();
    //       ShowToastDialog.closeLoader();
    //       ShowToastDialog.showToast(onError.message.toString());
    //     } else {
    //       log("======>>2");
    //       Get.back();
    //       ShowToastDialog.showToast(onError.message.toString());
    //     }
    //   });
    // } catch (err) {
    //   Get.back();
    //   ShowToastDialog.showToast(err.toString());
    // }
  }

  Future verifyCheckSum({required String checkSum, required double amount, required orderId}) async {
    String getChecksum = "${Constant.globalUrl}payments/validatechecksum";
    final response = await http.post(
        Uri.parse(
          getChecksum,
        ),
        headers: {},
        body: {
          "mid": paytmModel.value.paytmMID.toString(),
          "order_id": orderId,
          "key_secret": paytmModel.value.pAYTMMERCHANTKEY.toString(),
          "checksum_value": checkSum,
        });
    final data = jsonDecode(response.body);
    return data['status'];
  }

  Future<dynamic> initiatePayment({required double amount, required orderId}) async {
    String initiateURL = "${Constant.globalUrl}payments/initiatepaytmpayment";
    String callback = "";
    if (paytmModel.value.isSandboxEnabled == true) {
      callback = "${callback}https://securegw-stage.paytm.in/theia/paytmCallback?ORDER_ID=$orderId";
    } else {
      callback = "${callback}https://securegw.paytm.in/theia/paytmCallback?ORDER_ID=$orderId";
    }
    final response = await http.post(Uri.parse(initiateURL), headers: {}, body: {
      "mid": paytmModel.value.paytmMID,
      "order_id": orderId,
      "key_secret": paytmModel.value.pAYTMMERCHANTKEY,
      "amount": amount.toString(),
      "currency": "INR",
      "callback_url": callback,
      "custId": FireStoreUtils.getCurrentUid(),
      "issandbox": paytmModel.value.isSandboxEnabled == true ? "1" : "2",
    });
    log(response.body);
    final data = jsonDecode(response.body);
    if (data["body"]["txnToken"] == null || data["body"]["txnToken"].toString().isEmpty) {
      Get.back();
      ShowToastDialog.showToast("something went wrong, please contact admin.");
      return null;
    }
    return GetPaymentTxtTokenModel.fromJson(data);
  }

  ///RazorPay payment function
  final Razorpay razorPay = Razorpay();

  void openCheckout({required amount, required orderId}) async {
    var options = {
      'key': razorPayModel.value.razorpayKey,
      'amount': amount * 100,
      'name': 'Tangzo',
      'order_id': orderId,
      "currency": "INR",
      'description': 'wallet Topup',
      'retry': {'enabled': true, 'max_count': 1},
      'send_sms_hash': true,
      'prefill': {
        'contact': userModel.value.phoneNumber,
        'email': userModel.value.email,
      },
      'external': {
        'wallets': ['paytm']
      }
    };

    try {
      ShowToastDialog.closeLoader();
      razorPay.open(options);
    } catch (e) {
      ShowToastDialog.closeLoader();
      debugPrint('Error: $e');
    }
  }

  void handlePaymentSuccess(PaymentSuccessResponse response) {
    Get.back();
    ShowToastDialog.showToast("Payment Successful!!");
    walletTopUp();
  }

  void handleExternalWaller(ExternalWalletResponse response) {
    Get.back();
    ShowToastDialog.showToast("Payment Processing!! via");
  }

  void handlePaymentError(PaymentFailureResponse response) {
    Get.back();
    ShowToastDialog.showToast("Payment Failed!!");
  }

  //Midtrans payment
  Future<void> midtransMakePayment({required String amount, required BuildContext context}) async {
    ShowToastDialog.showLoader("Please wait");
    await createPaymentLink(amount: amount).then((url) {
      if (url != '') {
        Get.to(() => MidtransScreen(
                  initialURl: url,
                ))!
            .then((value) {
          ShowToastDialog.closeLoader();
          if (value == true) {
            ShowToastDialog.showToast("Payment Successful!!");
            walletTopUp();
          } else {
            ShowToastDialog.showToast("Payment Unsuccessful!!");
          }
        });
      }
    });
  }

  Future<String> createPaymentLink({required var amount}) async {
    var ordersId = const Uuid().v1();
    final url = Uri.parse(midTransModel.value.isSandbox! ? 'https://api.sandbox.midtrans.com/v1/payment-links' : 'https://api.midtrans.com/v1/payment-links');

    final response = await http.post(
      url,
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': generateBasicAuthHeader(midTransModel.value.serverKey!),
      },
      body: jsonEncode({
        'transaction_details': {
          'order_id': ordersId,
          'gross_amount': double.parse(amount.toString()).toInt(),
        },
        'usage_limit': 2,
        "callbacks": {"finish": "https://www.google.com?merchant_order_id=$ordersId"},
      }),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final responseData = jsonDecode(response.body);
      return responseData['payment_url'];
    } else {
      ShowToastDialog.showToast("something went wrong, please contact admin.");
      return '';
    }
  }

  String generateBasicAuthHeader(String apiKey) {
    String credentials = '$apiKey:';
    String base64Encoded = base64Encode(utf8.encode(credentials));
    return 'Basic $base64Encoded';
  }

  //Orangepay payment
  static String accessToken = '';
  static String payToken = '';
  static String orderId = '';
  static String amount = '';

  Future<void> orangeMakePayment({required String amount, required BuildContext context}) async {
    reset();
    ShowToastDialog.showLoader("Please wait");
    var id = const Uuid().v4();
    var paymentURL = await fetchToken(context: context, orderId: id, amount: amount, currency: 'USD');
    if (paymentURL.toString() != '') {
      Get.to(() => OrangeMoneyScreen(
                initialURl: paymentURL,
                accessToken: accessToken,
                amount: amount,
                orangePay: orangeMoneyModel.value,
                orderId: orderId,
                payToken: payToken,
              ))!
          .then((value) {
        ShowToastDialog.closeLoader();
        if (value == true) {
          ShowToastDialog.showToast("Payment Successful!!");
          walletTopUp();
        }
      });
    } else {
      ShowToastDialog.showToast("Payment Unsuccessful!!");
    }
  }

  Future fetchToken({required String orderId, required String currency, required BuildContext context, required String amount}) async {
    String apiUrl = 'https://api.orange.com/oauth/v3/token';
    Map<String, String> requestBody = {
      'grant_type': 'client_credentials',
    };

    var response = await http.post(Uri.parse(apiUrl),
        headers: <String, String>{
          'Authorization': "Basic ${orangeMoneyModel.value.auth!}",
          'Content-Type': 'application/x-www-form-urlencoded',
          'Accept': 'application/json',
        },
        body: requestBody);

    // Handle the response

    if (response.statusCode == 200) {
      Map<String, dynamic> responseData = jsonDecode(response.body);

      accessToken = responseData['access_token'];
      // ignore: use_build_context_synchronously
      return await webpayment(context: context, amountData: amount, currency: currency, orderIdData: orderId);
    } else {
      ShowToastDialog.showToast("Something went wrong, please contact admin.");
      return '';
    }
  }

  Future webpayment({required String orderIdData, required BuildContext context, required String currency, required String amountData}) async {
    orderId = orderIdData;
    amount = amountData;
    String apiUrl = orangeMoneyModel.value.isSandbox! == true ? 'https://api.orange.com/orange-money-webpay/dev/v1/webpayment' : 'https://api.orange.com/orange-money-webpay/cm/v1/webpayment';
    Map<String, String> requestBody = {
      "merchant_key": orangeMoneyModel.value.merchantKey ?? '',
      "currency": orangeMoneyModel.value.isSandbox == true ? "OUV" : currency,
      "order_id": orderId,
      "amount": amount,
      "reference": 'Y-Note Test',
      "lang": "en",
      "return_url": orangeMoneyModel.value.returnUrl!.toString(),
      "cancel_url": orangeMoneyModel.value.cancelUrl!.toString(),
      "notif_url": orangeMoneyModel.value.notifUrl!.toString(),
    };

    var response = await http.post(
      Uri.parse(apiUrl),
      headers: <String, String>{'Authorization': 'Bearer $accessToken', 'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: json.encode(requestBody),
    );

    // Handle the response
    if (response.statusCode == 201) {
      Map<String, dynamic> responseData = jsonDecode(response.body);
      if (responseData['message'] == 'OK') {
        payToken = responseData['pay_token'];
        return responseData['payment_url'];
      } else {
        return '';
      }
    } else {
      ShowToastDialog.showToast("Something went wrong, please contact admin.");
      return '';
    }
  }

  static void reset() {
    accessToken = '';
    payToken = '';
    orderId = '';
    amount = '';
  }

  //XenditPayment
  Future<void> xenditPayment(context, amount) async {
    ShowToastDialog.showLoader("Please wait");
    await createXenditInvoice(amount: amount).then((model) {
      ShowToastDialog.closeLoader();
      if (model.id != null) {
        Get.to(() => XenditScreen(
                  initialURl: model.invoiceUrl ?? '',
                  transId: model.id ?? '',
                  apiKey: xenditModel.value.apiKey!.toString(),
                ))!
            .then((value) {
          ShowToastDialog.closeLoader();
          if (value == true) {
            ShowToastDialog.showToast("Payment Successful!!");
            walletTopUp();
          } else {
            ShowToastDialog.showToast("Payment Unsuccessful!!");
          }
        });
      }
    });
  }

  Future<XenditModel> createXenditInvoice({required var amount}) async {
    const url = 'https://api.xendit.co/v2/invoices';
    var headers = {
      'Content-Type': 'application/json',
      'Authorization': generateBasicAuthHeader(xenditModel.value.apiKey!.toString()),
      // 'Cookie': '__cf_bm=yERkrx3xDITyFGiou0bbKY1bi7xEwovHNwxV1vCNbVc-1724155511-1.0.1.1-jekyYQmPCwY6vIJ524K0V6_CEw6O.dAwOmQnHtwmaXO_MfTrdnmZMka0KZvjukQgXu5B.K_6FJm47SGOPeWviQ',
    };

    final body = jsonEncode({
      'external_id': const Uuid().v1(),
      'amount': amount,
      'payer_email': 'customer@domain.com',
      'description': 'Test - VA Successful invoice payment',
      'currency': 'IDR', //IDR, PHP, THB, VND, MYR
    });

    try {
      final response = await http.post(Uri.parse(url), headers: headers, body: body);

      if (response.statusCode == 200 || response.statusCode == 201) {
        XenditModel model = XenditModel.fromJson(jsonDecode(response.body));
        return model;
      } else {
        return XenditModel();
      }
    } catch (e) {
      return XenditModel();
    }
  }

  Future<void> mtnMomoMakePayment({required String amount}) async {
    ShowToastDialog.showLoader("Please wait..");
    try {
      var paymentURL = await MtnMomoController.apiuserAPI(mtnMomo: mtnMomoModel.value);
      if (paymentURL != '') {
        ShowToastDialog.closeLoader();
        Get.to(MtnPaymentScreen(
          mtnMomoSettingData: mtnMomoModel.value,
          amount: double.parse(amount),
          currency: 'EUR',
        ))?.then((value) {
          if (value) {
            ShowToastDialog.showToast("Payment Successful!!");
            walletTopUp();
          } else {
            ShowToastDialog.showToast("Payment UnSuccessful!!");
          }
        });
      } else {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("Payment UnSuccessful!!");
      }
    } catch (e, s) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("exception:$e \n$s");
    }
  }

  Future<void> cashFreeMakePayment({required BuildContext context, required String amount, required String paymentDesc}) async {
    final parsedAmount = double.tryParse(amount) ?? 0.0;
    if (parsedAmount <= 0) {
      ShowToastDialog.showToast("Invalid amount");
      return;
    }
    ShowToastDialog.showLoader("Please wait");
    final started = await CashfreeService().startCheckoutPayment(
      createPayload: {
        "purpose": "wallet_topup",
        "amount": double.parse(parsedAmount.toStringAsFixed(2)),
      },
      onVerifying: () {
        ShowToastDialog.showLoader("Verifying payment...");
      },
      onSuccess: (orderId) async {
        try {
          await FireStoreUtils.sendTopUpMail(
            amount: amount,
            paymentMethod: "cashfree",
            tractionId: orderId,
          );
          await getWalletTransaction();
        } finally {
          ShowToastDialog.closeLoader();
        }
        ShowToastDialog.showToast("Amount Top-up successfully");
        Get.back();
      },
      onError: (message) {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast(message);
      },
    );
    if (!started) {
      ShowToastDialog.closeLoader();
    }
  }

  Future<void> makeInstamojoPayment({required String amount, required String paymentDesc}) async {
    try {
      ShowToastDialog.showLoader("Please wait");
      final token = await InstamojoService.getAccessToken(instamojoModel: instamojoModel.value);

      if (token == null) {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("Unable to initialize payment, credentials are invalid or not authorized. Please check credentials, environment (sandbox/live), and account region.");
        throw Exception("Token is null");
      }

      final paymentUrl = await InstamojoService.createPaymentRequest(
        accessToken: token,
        amount: double.parse(amount).toStringAsFixed(2),
        purpose: paymentDesc,
      );

      if (paymentUrl != null && paymentUrl != 'null') {
        Get.to(WebUrlServiceScreen(initialURl: paymentUrl))?.then((value) {
          ShowToastDialog.closeLoader();
          if (value) {
            ShowToastDialog.showToast("Payment Successful!!");
            walletTopUp();
          } else {
            ShowToastDialog.showToast("Payment UnSuccessful!!");
          }
        });
      } else {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("Unable to initialize payment, credentials are invalid or not authorized. Please check credentials, environment (sandbox/live), and account region.");
      }
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to initialize payment, credentials are invalid or not authorized. Please check credentials, environment (sandbox/live), and account region.");
      print("Payment Error: $e");
    }
  }

  // Future<void> makeFoloosiPayment({required String amount, required String paymentDesc}) async {
  //   if (foloosiModel.value.merchantKey == '' || foloosiModel.value.merchantKey?.isEmpty == true) {
  //     ShowToastDialog.showToast("Foloosi merchant key is missing or invalid.");
  //     return;
  //   }
  //   try {
  //     await FoloosiPlugins.init(json.encode({
  //       "merchantKey": foloosiModel.value.merchantKey,
  //       "customColor": "#1E8449",
  //     }));
  //
  //     FoloosiPlugins.setLogVisible(true);
  //
  //     final paymentData = {
  //       "orderId": "ORD${Constant.getUuid()}",
  //       "orderDescription": paymentDesc,
  //       "orderAmount": double.parse(amount),
  //       "country": "ARE",
  //       "currencyCode": "AED",
  //       "customer": {
  //         "name": userModel.value.fullName,
  //         "email": userModel.value.email,
  //         "mobile": userModel.value.phoneNumber,
  //       },
  //     };
  //
  //     final result = await FoloosiPlugins.makePayment(json.encode(paymentData));
  //
  //     if (result != null) {
  //       ShowToastDialog.showToast("Payment Successful!!");
  //       walletTopUp();
  //     }
  //   } catch (e) {
  //     ShowToastDialog.showToast("Payment UnSuccessful!!");
  //   }
  // }

  Future<void> makePayMongoPayment({required String amount, required String paymentDesc}) async {
    try {
      ShowToastDialog.showLoader("Please wait");
      if (payMongoModel.value.secretKey == '') {
        ShowToastDialog.closeLoader();
        ShowToastDialog.showToast("PayMongo secret key is missing or invaild.");
        return;
      }
      PayMongoService service = PayMongoService();
      service.secretKey = payMongoModel.value.secretKey ?? '';

      final intentRes = await service.createPaymentIntent(amount: amount);

      String intentId = intentRes["data"]["id"];
      String clientKey = intentRes["data"]["attributes"]["client_key"];

      final methodRes = await service.createPaymentMethodGCash(userModel: userModel.value);
      String paymentMethodId = methodRes["data"]["id"];

      final attachRes = await service.attachPaymentMethod(
        intentId: intentId,
        paymentMethodId: paymentMethodId,
        clientKey: clientKey,
      );

      String redirectUrl = attachRes["data"]["attributes"]["next_action"]["redirect"]["url"];
      ShowToastDialog.showLoader("Please wait");
      Get.to(WebUrlServiceScreen(initialURl: redirectUrl))!.then((value) {
        ShowToastDialog.closeLoader();
        if (value) {
          ShowToastDialog.showToast("Payment Successful!!");
          walletTopUp();
        } else {
          ShowToastDialog.showToast("Payment UnSuccessful!!");
        }
      });
    } catch (e) {
      ShowToastDialog.closeLoader();
      print("Payment Error: $e");
    }
  }
}
