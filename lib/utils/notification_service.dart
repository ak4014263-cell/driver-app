import 'dart:convert';
import 'dart:developer';
import 'dart:typed_data';
import 'package:driver/app/chat_screens/chat_screen.dart';
import 'package:driver/app/dash_board_screen/dash_board_screen.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/dash_board_controller.dart';
import 'package:driver/controllers/home_controller.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:driver/firebase_options.dart';

/// New channel id: Android keeps a channel's sound forever, so the loud bell needs a fresh channel.
const String kOrderAlertChannelId = 'tangzo_order_alerts_bell';

bool _isOrderRingtoneMessage(RemoteMessage message) {
  final type = (message.data['type']?.toString() ?? '').toLowerCase();
  if (message.data['play_ringtone']?.toString() == 'true') return true;
  if (type.contains('order_placed') ||
      type.contains('new_order') ||
      type.contains('schedule_order') ||
      type.contains('dinein_placed') ||
      type.contains('new_delivery_order')) {
    return true;
  }
  if (message.data['status']?.toString() == 'Driver Pending') return true;
  return false;
}

@pragma('vm:entry-point')
Future<void> firebaseMessageBackgroundHandle(RemoteMessage message) async {
  log("BackGround Message :: ${message.messageId}");
  // FCM already shows the system notification when a notification payload is present.
  if (message.notification != null) return;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
    final plugin = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(
      settings: const InitializationSettings(
        android: androidInit,
        iOS: DarwinInitializationSettings(),
      ),
    );
    await _ensureOrderAlertChannel(plugin);
    final title = message.notification?.title ?? message.data['title']?.toString() ?? 'Tangzo';
    final body = message.notification?.body ?? message.data['body']?.toString() ?? 'New order update';
    await plugin.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          kOrderAlertChannelId,
          'Tangzo Order Alerts',
          channelDescription: 'High-priority order alerts with a bell',
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          sound: const RawResourceAndroidNotificationSound('order_bell'),
          category: AndroidNotificationCategory.alarm,
          visibility: NotificationVisibility.public,
          icon: '@mipmap/launcher_icon',
          // FLAG_INSISTENT: keep ringing until the driver reacts or the offer time is over.
          additionalFlags: Int32List.fromList(<int>[4]),
          timeoutAfter: 70000,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  } catch (e) {
    log('Background notification error: $e');
  }
}

Future<void> _ensureOrderAlertChannel(FlutterLocalNotificationsPlugin plugin) async {
  final channel = AndroidNotificationChannel(
    kOrderAlertChannelId,
    'Tangzo Order Alerts',
    description: 'High-priority order alerts with a bell',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    sound: const RawResourceAndroidNotificationSound('order_bell'),
  );
  await plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

class NotificationService {
  FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> initInfo() async {
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    var request = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: true,
      provisional: false,
      sound: true,
    );

    if (request.authorizationStatus == AuthorizationStatus.authorized ||
        request.authorizationStatus == AuthorizationStatus.provisional) {
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      var iosInitializationSettings = const DarwinInitializationSettings();
      final InitializationSettings initializationSettings = InitializationSettings(
        android: initializationSettingsAndroid,
        iOS: iosInitializationSettings,
      );
      await flutterLocalNotificationsPlugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: (response) {
          if (response.payload != null) {
            final data = jsonDecode(response.payload!);
            final String type = data['type'] ?? '';
            final String role = data['chatType'] ?? '';
            final String orderId = data['orderId'] ?? '';
            final String senderId = data['senderId'] ?? '';
            handleMessageClick(
              type: type,
              role: role,
              orderId: orderId,
              senderId: senderId,
            );
          }
        },
      );
      await _ensureOrderAlertChannel(flutterLocalNotificationsPlugin);
      try {
        await FirebaseMessaging.instance.subscribeToTopic("driver");
      } catch (e) {
        log('subscribeToTopic(driver) error: $e');
      }
      setupInteractedMessage();
      // The alert shown while the app was closed belongs to the background engine: if the app was opened by
      // tapping it, open that order now.
      final launch = await flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if (launch?.didNotificationLaunchApp == true && payload != null) {
        try {
          final data = jsonDecode(payload);
          Future<void>.delayed(const Duration(seconds: 3), () {
            handleMessageClick(type: (data['type'] ?? '').toString(), role: (data['chatType'] ?? '').toString(), orderId: (data['orderId'] ?? '').toString(), senderId: (data['senderId'] ?? '').toString());
          });
        } catch (_) {}
      }
    }
  }

  void _openDashboardAt(int index) {
    ShowToastDialog.closeLoader();
    if (Get.isRegistered<DashBoardController>()) {
      Get.find<DashBoardController>().drawerIndex.value = index;
      Get.until((route) => route.isFirst);
    } else {
      Get.offAll(() => DashBoardScreen(initialDrawerIndex: index));
    }
  }

  Future<void> handleMessageClick({
    required String type,
    String? senderId,
    String? orderId,
    required String role,
  }) async {
    final String uid = FireStoreUtils.getCurrentUid();
    if (type == 'admin_chat' && uid.isNotEmpty) {
      _openDashboardAt(7);
    } else if (type == 'orderChat') {
      ShowToastDialog.showLoader("Please wait");
      log("Customer Notification :: $senderId :: ${FireStoreUtils.getCurrentUid()}");
      UserModel? customer = await FireStoreUtils.getUserProfile(senderId.toString());
      UserModel? driver = await FireStoreUtils.getUserProfile(FireStoreUtils.getCurrentUid());
      ShowToastDialog.closeLoader();
      _openDashboardAt(5);
      Get.to(const ChatScreen(), arguments: {
        "senderName": driver?.fullName() ?? "",
        "senderId": driver?.id ?? uid,
        "senderProfileUrl": driver?.profilePictureURL ?? "",
        "receivedName": customer?.fullName() ?? "",
        "receivedId": customer?.id ?? senderId ?? "",
        "receivedProfileUrl": customer?.profilePictureURL ?? "",
        "orderId": orderId,
        "token": customer?.fcmToken,
        "chatType": Constant.userRoleDriver,
      });
    } else if (uid.isNotEmpty &&
        ((orderId ?? '').isNotEmpty ||
            type == 'order_ready' ||
            type == 'order_handover' ||
            type == 'driver_accepted' ||
            type == 'order_cancelled' ||
            type == 'new_delivery_order' ||
            type == 'order_status_updated')) {
      _openDashboardAt(0);
      // Load the order that this notification is about, so it is on screen when the app opens.
      if (Get.isRegistered<HomeController>()) {
        Get.find<HomeController>().getDriver();
      }
    }
  }

  Future<void> setupInteractedMessage() async {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      log("::::::::::::onMessage:::::::::::::::::");
      if (_isOrderRingtoneMessage(message)) {
        await AudioPlayerService.playSound(true);
        // Show the new order on screen right away instead of waiting for the next refresh.
        if (Get.isRegistered<HomeController>()) {
          Get.find<HomeController>().getDriver();
        }
      }
      if (message.notification != null) {
        log(message.notification.toString());
        display(message);
      }
    });
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage? message) async {
      log("::::::::::::onMessageOpenedApp:::::::::::::::::");
      if (message != null) {
        final String type = message.data['type'] ?? '';
        final String role = message.data['chatType'] ?? '';
        final String orderId = message.data['orderId'] ?? '';
        final String senderId = message.data['senderId'] ?? '';
        handleMessageClick(
          type: type,
          role: role,
          orderId: orderId,
          senderId: senderId,
        );
      }
    });
    FirebaseMessaging.instance.getInitialMessage().then((message) {
      log("::::::::::::getInitialMessage:::::::::::::::::");
      if (message != null) {
        final String type = message.data['type'] ?? '';
        final String role = message.data['chatType'] ?? '';
        final String orderId = message.data['orderId'] ?? '';
        final String senderId = message.data['senderId'] ?? '';
        handleMessageClick(
          type: type,
          role: role,
          orderId: orderId,
          senderId: senderId,
        );
      }
    });
    log("::::::::::::Permission authorized:::::::::::::::::");
    await FirebaseMessaging.instance.subscribeToTopic("driver");
  }

  static Future<String?> getToken() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      return "";
    }
  }

  void display(RemoteMessage message) async {
    log('Got a message whilst in the foreground!');
    log('Message data: ${message.notification!.body.toString()}');
    try {
      await _ensureOrderAlertChannel(flutterLocalNotificationsPlugin);
      const AndroidNotificationDetails notificationDetails = AndroidNotificationDetails(
        kOrderAlertChannelId,
        'Tangzo Order Alerts',
        channelDescription: 'High-priority order alerts with sound',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        ticker: 'ticker',
        icon: '@mipmap/launcher_icon',
        largeIcon: DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
      );
      const DarwinNotificationDetails darwinNotificationDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      const NotificationDetails notificationDetailsBoth = NotificationDetails(
        android: notificationDetails,
        iOS: darwinNotificationDetails,
      );
      await flutterLocalNotificationsPlugin.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title: message.notification!.title,
        body: message.notification!.body,
        notificationDetails: notificationDetailsBoth,
        payload: jsonEncode(message.data),
      );
    } on Exception catch (e) {
      log(e.toString());
    }
  }
}
