import 'dart:convert';
import 'dart:developer';

import 'package:driver/constant/constant.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:get/get.dart';

class OrderListController extends GetxController {
  RxBool isLoading = true.obs;
  RxBool isLoadingMore = false.obs;
  RxBool hasMore = true.obs;

  static const int pageSize = 20;
  int _page = 1;

  @override
  void onInit() {
    getOrder(reset: true);
    super.onInit();
  }

  RxList<OrderModel> orderList = <OrderModel>[].obs;

  Future<void> getOrder({bool reset = true}) async {
    if (reset) {
      isLoading.value = true;
      orderList.clear();
      _page = 1;
      hasMore.value = true;
    } else {
      if (!hasMore.value || isLoadingMore.value) return;
      isLoadingMore.value = true;
    }

    try {
      final driverId = Constant.userModel?.id ?? FireStoreUtils.getCurrentUid();
      if (driverId.isEmpty) {
        hasMore.value = false;
        isLoading.value = false;
        isLoadingMore.value = false;
        return;
      }
      final api = ApiService();
      final response = await api.get(
        '/orders',
        queryParams: {
          'driverId': driverId,
          'page': '$_page',
          'limit': '$pageSize',
        },
      );
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['items'] is List
                ? decoded['items']
                : (decoded is Map && decoded['orders'] is List
                    ? decoded['orders']
                    : (decoded is Map && decoded['data'] is List ? decoded['data'] : [])));
        for (var element in list) {
          if (element is Map<String, dynamic>) {
            orderList.add(OrderModel.fromJson(element));
          }
        }
        if (list.length < pageSize) {
          hasMore.value = false;
        } else {
          _page++;
        }
      }
    } catch (error) {
      log(error.toString());
    }

    isLoading.value = false;
    isLoadingMore.value = false;
  }

  Future<void> loadMore() => getOrder(reset: false);
}
