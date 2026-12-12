import 'dart:async';
import 'dart:convert';
import 'package:driver/constant/send_notification.dart';
import 'package:driver/models/conversation_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/timestamp.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

class ChatController extends GetxController {
  Rx<TextEditingController> messageController = TextEditingController().obs;

  Rx<ScrollController> scrollController = ScrollController().obs;

  @override
  void onInit() {
    getArgument();
    super.onInit();
  }

  RxBool isLoading = true.obs;
  RxString orderId = "".obs;
  RxString threadId = "".obs;
  RxString senderId = "".obs;
  RxString senderName = "".obs;
  RxString senderProfileUrl = "".obs;
  RxString receivedId = "".obs;
  RxString receivedName = "".obs;
  RxString receivedProfileUrl = "".obs;
  RxString token = "".obs;
  RxString chatType = "".obs;
  Rx<UserModel?> receiverUser = UserModel().obs;
  Rx<UserModel> userModel = UserModel().obs;
  RxList<ConversationModel> messages = <ConversationModel>[].obs;

  Future<void> getArgument() async {
    dynamic argumentData = Get.arguments;
    if (argumentData != null) {
      orderId.value = argumentData['orderId'] ?? "";
      threadId.value = argumentData['threadId'] ?? "";
      senderId.value = argumentData['senderId'] ?? "";
      senderName.value = argumentData['senderName'] ?? "";
      senderProfileUrl.value = argumentData['senderProfileUrl'] ?? "";
      receivedId.value = argumentData['receivedId'] ?? "";
      receivedName.value = argumentData['receivedName'] ?? "";
      receivedProfileUrl.value = argumentData['receivedProfileUrl'] ?? "";
      token.value = argumentData['token'] ?? "";
      chatType.value = argumentData['chatType'] ?? "";
      receiverUser.value = await FireStoreUtils.getUserProfile(receivedId.value);
      await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid()).then((value) {
        if (value?.id != null) {
          userModel.value = value!;
        }
      });
    }
    await resolveThreadId();
    await fetchMessages();
    setSeen();
    isLoading.value = false;
  }

  String get _withRole => (receiverUser.value?.role == 'vendor') ? 'vendor' : 'customer';

  Future<String?> resolveThreadId() async {
    if (threadId.value.isNotEmpty) return threadId.value;
    if (orderId.value.isEmpty) return null;
    try {
      final api = ApiService();
      final response = await api.post('/chat/threads', {
        'orderId': orderId.value,
        'with': _withRole,
      });
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        final id = decoded is Map ? (decoded['id']?.toString() ?? '') : '';
        if (id.isNotEmpty) {
          threadId.value = id;
          return id;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> fetchMessages() async {
    final id = await resolveThreadId();
    if (id == null || id.isEmpty) return;
    try {
      final api = ApiService();
      final response = await api.get('/chat/threads/$id/messages');
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['messages'] is List
                ? decoded['messages']
                : (decoded is Map && decoded['data'] is List ? decoded['data'] : []));
        messages.value = list
            .whereType<Map<String, dynamic>>()
            .map((e) => ConversationModel.fromJson(e))
            .toList();
      }
    } catch (_) {}
  }

  Future<void> setSeen() async {
    final id = await resolveThreadId();
    if (id == null || id.isEmpty) return;
    FireStoreUtils.setSeenChatForOrder(orderId: orderId.value, threadId: id);
  }

  Future<void> sendMessage(String message, Url? url, String videoThumbnail, String messageType) async {
    final id = await resolveThreadId();
    if (id == null || id.isEmpty) return;

    ConversationModel conversationModel = ConversationModel(
        id: const Uuid().v4(),
        message: message,
        senderId: FireStoreUtils.getCurrentUid(),
        receiverId: receivedId.value,
        createdAt: Timestamp.now(),
        url: url,
        orderId: orderId.value,
        messageType: messageType,
        videoThumbnail: videoThumbnail,
        seen: false);

    if (url != null) {
      if (url.mime.contains('image')) {
        conversationModel.message = "sent a message";
      } else if (url.mime.contains('video')) {
        conversationModel.message = "Sent a video";
      } else if (url.mime.contains('audio')) {
        conversationModel.message = "Sent a audio";
      }
    }

    messages.insert(0, conversationModel);
    await FireStoreUtils.addChat(conversationModel, threadId: id);

    SendNotification.sendChatFcmMessage(senderName.value, conversationModel.message.toString(), receiverUser.value?.fcmToken ?? '', {'type': 'orderChat', 'chatType': chatType.value});
  }

  final ImagePicker imagePicker = ImagePicker();

// Future pickFile({required ImageSource source}) async {
//   try {
//     XFile? image = await imagePicker.pickImage(source: source);
//     if (image == null) return;
//     Url url = await FireStoreUtils.uploadChatImageToFireStorage(File(image.path), Get.context!);
//     sendMessage('', url, '', 'image');
//     Get.back();
//   } on PlatformException catch (e) {
//     ShowToastDialog.showToast("${"failed_to_pick".tr} : \n $e");
//   }
// }
}
