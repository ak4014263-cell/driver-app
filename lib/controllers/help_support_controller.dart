import 'dart:async';
import 'dart:convert';
import 'package:driver/constant/constant.dart';
import 'package:driver/models/conversation_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/utils/preferences.dart';
import 'package:driver/utils/timestamp.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

class HelpSupportController extends GetxController {
  Rx<TextEditingController> messageController = TextEditingController().obs;
  Rx<UserModel> userModel = UserModel().obs;
  Rx<ScrollController> scrollController = ScrollController().obs;
  RxList<ConversationModel> messages = <ConversationModel>[].obs;
  RxString threadId = ''.obs;
  Future<String?>? _resolvingThread;

  @override
  void onInit() {
    setSeen();
    setPref();
    fetchMessages();
    super.onInit();
  }

  Future<String?> resolveThreadId() {
    if (threadId.value.isNotEmpty) return Future.value(threadId.value);
    return _resolvingThread ??= _openAdminThread();
  }

  Future<String?> _openAdminThread() async {
    try {
      final api = ApiService();
      final response = await api.post('/chat/threads', {
        'with': 'admin',
      });
      if (api.isSuccess(response)) {
        final decoded = jsonDecode(response.body);
        final id = decoded is Map
            ? (decoded['id']?.toString() ?? decoded['threadId']?.toString() ?? '')
            : '';
        if (id.isNotEmpty) {
          threadId.value = id;
          return id;
        }
      }
    } catch (_) {
    } finally {
      _resolvingThread = null;
    }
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

  @override
  void onClose() {
    FireStoreUtils.stopSeenListener();
    super.onClose();
  }

  Future<void> setPref() async {
    await Preferences.setBoolean(Preferences.isClickOnNotification, false);
  }

  Future<void> setSeen() async {
    await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid()).then((value) {
      if (value?.id != null) {
        userModel.value = value!;
      }
    });
    final id = await resolveThreadId();
    if (id == null || id.isEmpty) return;
    try {
      await ApiService().post('/chat/threads/$id/seen', {});
    } catch (_) {}
  }

  Future<void> sendMessage({required String message, Url? url, required String videoThumbnail, required String messageType}) async {
    final id = await resolveThreadId();
    if (id == null || id.isEmpty) return;

    final currentUid = userModel.value.id ?? FireStoreUtils.getCurrentUid();
    ConversationModel conversationModel = ConversationModel(
        id: const Uuid().v4(),
        message: message,
        senderId: currentUid,
        receiverId: Constant.adminType,
        createdAt: Timestamp.now(),
        url: url,
        orderId: null,
        messageType: messageType,
        videoThumbnail: videoThumbnail,
        seen: false);

    if (url != null) {
      if (url.mime.contains('image')) {
        conversationModel.message = "sent an image";
      } else if (url.mime.contains('video')) {
        conversationModel.message = "sent an Video";
      } else if (url.mime.contains('audio')) {
        conversationModel.message = "Sent a voice message";
      }
    }
    messages.insert(0, conversationModel);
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
    if (scrollController.value.hasClients) {
      Timer(const Duration(milliseconds: 500), () {
        if (scrollController.value.hasClients) {
          scrollController.value.jumpTo(scrollController.value.position.minScrollExtent);
        }
      });
    }
  }
}
