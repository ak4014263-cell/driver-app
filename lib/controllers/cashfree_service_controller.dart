import 'dart:developer';

import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/api/cftheme/cftheme.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfexceptions.dart';

class CashfreeService {
  final CFPaymentGatewayService _gateway = CFPaymentGatewayService();
  String? lastErrorMessage;

  Future<Map<String, dynamic>?> createOrder({
    required Map<String, dynamic> createPayload,
  }) async {
    lastErrorMessage = null;
    try {
      final response = await ApiService().post(ApiConfig.paymentCreate, createPayload);
      if (ApiService().isSuccess(response)) {
        final data = ApiService().parseResponse(response);
        return {
          "order_id": data["gatewayOrderId"]?.toString() ?? "",
          "payment_session_id": data["paymentSessionId"]?.toString() ?? "",
          "sandbox": data["sandbox"] == true,
        };
      }
      final msg = ApiService().getErrorMessage(response);
      lastErrorMessage = msg;
      log("Cashfree backend createOrder error: $msg");
      return null;
    } catch (e) {
      lastErrorMessage = "Unable to connect to payment server. Please try again.";
      log("Cashfree createOrder error: $e");
      return null;
    }
  }

  /// Confirms payment via backend /payments/cashfree/verify (returns true only when PAID).
  Future<bool> verifyOrderPaid({
    required String orderId,
    int maxAttempts = 10,
  }) async {
    if (orderId.trim().isEmpty) return false;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final response = await ApiService().post(
          ApiConfig.paymentVerify,
          {"gatewayOrderId": orderId.trim()},
        );
        if (ApiService().isSuccess(response)) {
          final data = ApiService().parseResponse(response);
          final status = (data["status"] ?? "").toString().toUpperCase();
          log("Cashfree verify attempt ${attempt + 1}: order=$orderId status=$status");
          if (status == "PAID") return true;
          if (status == "EXPIRED" ||
              status == "TERMINATED" ||
              status == "CANCELLED" ||
              status == "FAILED") {
            return false;
          }
        } else {
          log("Cashfree verify HTTP ${response.statusCode}: ${response.body}");
        }
      } catch (e) {
        log("Cashfree verifyOrderPaid error: $e");
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    return false;
  }

  /// Opens Cashfree Web Checkout via backend session creation and verification.
  Future<bool> startCheckoutPayment({
    required Map<String, dynamic> createPayload,
    required void Function(String orderId) onSuccess,
    required void Function(String message) onError,
    void Function()? onVerifying,
  }) async {
    try {
      final order = await createOrder(createPayload: createPayload);

      if (order == null ||
          (order["order_id"]?.toString() ?? "").isEmpty ||
          (order["payment_session_id"]?.toString() ?? "").isEmpty) {
        onError(lastErrorMessage?.isNotEmpty == true ? lastErrorMessage! : "Unable to create Cashfree order. Please try again.");
        return false;
      }

      final bool isSandbox = order["sandbox"] == true;
      final String gatewayOrderId = order["order_id"].toString();
      final String sessionId = order["payment_session_id"].toString();

      _gateway.setCallback(
        (String orderId) {
          Future<void>(() async {
            onVerifying?.call();
            final paid = await verifyOrderPaid(orderId: orderId);
            if (paid) {
              onSuccess(orderId);
            } else {
              onError("Payment not confirmed by Cashfree. Please check your wallet after a moment.");
            }
          });
        },
        (CFErrorResponse error, String orderId) => onError(error.getMessage() ?? "Payment failed"),
      );

      final session = CFSessionBuilder()
          .setEnvironment(isSandbox ? CFEnvironment.SANDBOX : CFEnvironment.PRODUCTION)
          .setOrderId(gatewayOrderId)
          .setPaymentSessionId(sessionId)
          .build();

      final theme = CFThemeBuilder()
          .setNavigationBarBackgroundColorColor("#FF6B00")
          .setNavigationBarTextColor("#FFFFFF")
          .build();

      final payment = CFWebCheckoutPaymentBuilder().setSession(session).setTheme(theme).build();
      _gateway.doPayment(payment);
      return true;
    } on CFException catch (e) {
      onError(e.message);
      return false;
    } catch (e) {
      onError(e.toString());
      return false;
    }
  }
}
