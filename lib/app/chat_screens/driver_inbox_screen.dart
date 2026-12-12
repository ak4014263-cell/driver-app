import 'dart:convert';
import 'package:driver/app/chat_screens/chat_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/inbox_model.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:driver/themes/responsive.dart';
import 'package:driver/utils/dark_theme_provider.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/network_image_widget.dart';
import 'package:driver/widget/translated_text.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

class DriverInboxScreen extends StatefulWidget {
  const DriverInboxScreen({super.key});

  @override
  State<DriverInboxScreen> createState() => _DriverInboxScreenState();
}

class _DriverInboxScreenState extends State<DriverInboxScreen> {
  late Future<List<InboxModel>> _threadsFuture;

  @override
  void initState() {
    super.initState();
    _threadsFuture = _fetchThreads();
  }

  Future<List<InboxModel>> _fetchThreads() async {
    try {
      final api = ApiService();
      final response = await api.get(
        '/chat/threads',
        queryParams: {
          'chatType': Constant.userRoleDriver,
          'type': 'orderChat',
        },
      );
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['threads'] is List
                ? decoded['threads']
                : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        return list
            .whereType<Map<String, dynamic>>()
            .map((e) => InboxModel.fromJson(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final themeChange = Provider.of<DarkThemeProvider>(context);
    return Scaffold(
      body: FutureBuilder<List<InboxModel>>(
        future: _threadsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Constant.loader();
          }
          final threads = snapshot.data ?? [];
          if (threads.isEmpty) {
            return Constant.showEmptyView(message: "No Conversion found");
          }
          return ListView.builder(
            shrinkWrap: true,
            physics: const BouncingScrollPhysics(),
            itemCount: threads.length,
            itemBuilder: (context, index) {
              InboxModel inboxModel = threads[index];

          return FutureBuilder<OrderModel?>(
              future: (inboxModel.orderId != null && inboxModel.orderId!.isNotEmpty)
                  ? FireStoreUtils.getOrderById(inboxModel.orderId!)
                  : Future.value(null),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting || snapshot.hasError) {
                  return SizedBox();
                } else {
                  UserModel? customerData = snapshot.data?.author;
                  final customerId = customerData?.id ??
                      (inboxModel.receiverId == FireStoreUtils.getCurrentUid()
                          ? inboxModel.senderId
                          : inboxModel.receiverId) ??
                      '';
                  final customerName = (customerData?.fullName().trim().isNotEmpty ?? false)
                      ? customerData!.fullName()
                      : 'Customer';
                  return InkWell(
                    onTap: () async {
                      UserModel? driverData = Constant.userModel;
                      if (driverData == null) {
                        ShowToastDialog.showLoader("Please wait");
                        driverData = await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid());
                        ShowToastDialog.closeLoader();
                      }

                      Get.to(const ChatScreen(), arguments: {
                        "senderName": driverData?.fullName() ?? "",
                        "senderId": driverData?.id ?? FireStoreUtils.getCurrentUid(),
                        "senderProfileUrl": driverData?.profilePictureURL ?? "",
                        "receivedName": customerName,
                        "receivedId": customerId,
                        "receivedProfileUrl": customerData?.profilePictureURL ?? "",
                        "orderId": inboxModel.orderId,
                        "token": customerData?.fcmToken,
                        "chatType": Constant.userRoleDriver,
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                      child: Container(
                        decoration: ShapeDecoration(
                          color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: const BorderRadius.all(Radius.circular(10)),
                                child: NetworkImageWidget(
                                  imageUrl: customerData?.profilePictureURL ?? '',
                                  fit: BoxFit.cover,
                                  height: Responsive.height(6, context),
                                  width: Responsive.width(12, context),
                                ),
                              ),
                              const SizedBox(
                                width: 10,
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TranslatedText(
                                            customerName,
                                            textAlign: TextAlign.start,
                                            style: TextStyle(
                                              fontFamily: AppThemeData.semiBold,
                                              fontSize: 16,
                                              color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                                            ),
                                          ),
                                        ),
                                        TranslatedText(
                                          Constant.timestampToDate(inboxModel.createdAt!),
                                          textAlign: TextAlign.start,
                                          style: TextStyle(
                                            fontFamily: AppThemeData.regular,
                                            fontSize: 16,
                                            color: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(
                                      height: 5,
                                    ),
                                    TranslatedText(
                                      "${"Order".tr} ${Constant.orderId(orderId: inboxModel.orderId.toString())}",
                                      textAlign: TextAlign.start,
                                      style: TextStyle(
                                        fontFamily: AppThemeData.medium,
                                        fontSize: 14,
                                        color: themeChange.getThem() ? AppThemeData.grey200 : AppThemeData.grey700,
                                      ),
                                    )
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }
              });
            },
          );
        },
      ),
    );
  }
}
