// home_controller.dart
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/send_notification.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/order_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/services/audio_player_service.dart';
import 'package:driver/services/driver_cashback_service.dart';
import 'package:driver/services/socket_service.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as flutterMap;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' as gmaps;
import 'package:latlong2/latlong.dart' as location;

/// HomeController - optimized for smooth marker animation and reduced rebuilds
class HomeController extends GetxController {
  // ======= reactive / state =========
  RxBool isLoading = true.obs;

  // OSM
  flutterMap.MapController osmMapController = flutterMap.MapController();
  RxList<flutterMap.Marker> osmMarkers = <flutterMap.Marker>[].obs;

  // Current models
  Rx<OrderModel> orderModel = OrderModel().obs;
  Rx<OrderModel> currentOrder = OrderModel().obs;
  Rx<UserModel> driverModel = UserModel().obs;

  // Google
  GoogleMapController? mapController;

  // polyline/directions for Google
  Rx<PolylinePoints> polylinePoints = PolylinePoints(apiKey: Constant.mapAPIKey).obs;
  RxMap<PolylineId, Polyline> polyLines = <PolylineId, Polyline>{}.obs;
  RxMap<String, Marker> markers = <String, Marker>{}.obs;

  // OSM route points
  RxList<location.LatLng> routePoints = <location.LatLng>[].obs;

  // Icons
  BitmapDescriptor? departureIcon;
  BitmapDescriptor? destinationIcon;
  BitmapDescriptor? taxiIcon;

  // OSM markers & positions (reactive)
  Rx<location.LatLng> source = location.LatLng(21.1702, 72.8311).obs;
  Rx<location.LatLng> current = location.LatLng(21.1800, 72.8400).obs;
  Rx<location.LatLng> destination = location.LatLng(21.2000, 72.8600).obs;

  RxBool isChange = false.obs;

  // internal animation keys to cancel running loops
  int _googleAnimKey = 0;
  int _osmAnimKey = 0;

  // last positions used to compute movement/distance threshold
  gmaps.LatLng? _oldGooglePos;
  location.LatLng? _oldOsmPos;

  // subscriptions
  StreamSubscription? _driverSub;
  StreamSubscription? _orderSub;
  String? _cashbackPreviewOrderId;

  // Camera follow throttle
  DateTime _lastCameraFollow = DateTime.fromMillisecondsSinceEpoch(0);
  final Duration cameraFollowThrottle = const Duration(milliseconds: 200);

  // Movement threshold (meters) below which we snap instead of animate
  final double snapThresholdMeters = 0.8;

  @override
  void onInit() {
    super.onInit();
    getArgument();
    setIcons();
    getDriver();
    WidgetsBinding.instance.addObserver(_lifecycle);
    // Safety net next to the live socket: look for a waiting offer every few seconds so a missed
    // socket event (or a dead connection) never delays a new order.
    _offerPoll = Timer.periodic(const Duration(seconds: 5), (_) => _pollForOffer());
  }

  Timer? _offerPoll;
  bool _polling = false;
  late final _OfferLifecycle _lifecycle = _OfferLifecycle(() {
    SocketService().ensureConnected();
    _pollForOffer();
  });

  Future<void> _pollForOffer() async {
    if (_polling || currentOrder.value.id != null) return;
    final uid = FireStoreUtils.getCurrentUid();
    if (uid.isEmpty) return;
    _polling = true;
    try {
      final offers = await FireStoreUtils.getDriverOffers();
      if (offers.isNotEmpty && currentOrder.value.id == null) {
        await _loadDriverAndOrder(uid);
      }
    } catch (_) {} finally {
      _polling = false;
    }
  }

  @override
  void onClose() {
    _offerPoll?.cancel();
    WidgetsBinding.instance.removeObserver(_lifecycle);
    // cancel running animations/streams
    _googleAnimKey++;
    _osmAnimKey++;
    _driverSub?.cancel();
    _orderSub?.cancel();
    mapController = null;
    super.onClose();
  }

  // -------------------------
  // Arguments
  // -------------------------
  void getArgument() {
    try {
      final dynamic argumentData = Get.arguments;
      if (argumentData != null && argumentData['orderModel'] != null) {
        // orderModel.value = argumentData['orderModel'];
        orderModel.value = argumentData['orderModel'];
      }
    } catch (_) {}
  }

  // -------------------------
  // Order actions
  // -------------------------
  Future<void> acceptOrder() async {
    ShowToastDialog.closeLoader();
    ShowToastDialog.showLoader("Please wait");
    await AudioPlayerService.playSound(false);

    final orderId = currentOrder.value.id;
    if (orderId == null || orderId.isEmpty) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      return;
    }

    final offerId = currentOrder.value.offerId ??
        await FireStoreUtils.resolveOfferIdForOrder(orderId);
    if (offerId == null || offerId.isEmpty) {
      driverModel.value.orderRequestData?.remove(orderId);
      driverModel.value.inProgressOrderID?.remove(orderId);
      currentOrder.value = OrderModel();
      await clearMap();
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      return;
    }

    final accepted = await FireStoreUtils.acceptDriverOffer(offerId);
    if (!accepted) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Order already assigned");
      await _loadDriverAndOrder(driverModel.value.id ?? FireStoreUtils.getCurrentUid());
      return;
    }

    driverModel.value.inProgressOrderID ??= [];
    driverModel.value.orderRequestData?.remove(orderId);
    if (!driverModel.value.inProgressOrderID!.contains(orderId)) {
      driverModel.value.inProgressOrderID!.add(orderId);
    }

    currentOrder.value.status = Constant.driverAccepted;
    currentOrder.value.driverID = driverModel.value.id;
    currentOrder.value.driver = driverModel.value;

    currentOrder.value = await DriverCashbackService.attachIfEligible(
      order: currentOrder.value,
      driverId: driverModel.value.id ?? '',
    );

    final authorToken = currentOrder.value.author?.fcmToken;
    if (authorToken != null && authorToken.isNotEmpty) {
      await SendNotification.sendFcmMessage(Constant.driverAcceptedNotification, authorToken, {});
    }
    final vendorToken = currentOrder.value.vendor?.fcmToken;
    if (vendorToken != null && vendorToken.isNotEmpty) {
      await SendNotification.sendFcmMessage(Constant.driverAcceptedNotification, vendorToken, {});
    }
    ShowToastDialog.closeLoader();
    final cb = currentOrder.value.driverCashback?.cashbackValue ?? 0;
    if (cb > 0) {
      ShowToastDialog.showToast(
        "${Constant.amountShow(amount: cb.toString())} cashback additional once completed",
      );
    }
    await _loadDriverAndOrder(driverModel.value.id ?? FireStoreUtils.getCurrentUid());
  }

  Future<void> rejectOrder() async {
    ShowToastDialog.closeLoader();
    ShowToastDialog.showLoader("Please wait");
    await AudioPlayerService.playSound(false);

    final orderId = currentOrder.value.id ?? '';
    final offerId = currentOrder.value.offerId ??
        await FireStoreUtils.resolveOfferIdForOrder(orderId);

    bool rejected = false;
    if (offerId != null && offerId.isNotEmpty) {
      rejected = await FireStoreUtils.rejectDriverOffer(offerId);
    }
    if (!rejected) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Unable to reject order. Please try again.");
      return;
    }

    currentOrder.value.rejectedByDrivers?.add(driverModel.value.id);
    currentOrder.value.status = Constant.driverRejected;
    currentOrder.value = await DriverCashbackService.clearForOrder(currentOrder.value);
    driverModel.value.orderRequestData?.remove(currentOrder.value.id);
    currentOrder.value = OrderModel();
    await clearMap();

    if (Constant.singleOrderReceive == false) {
      Get.back();
    }
    ShowToastDialog.closeLoader();
  }

  Future<void> clearMap({bool reload = true}) async {
    await AudioPlayerService.playSound(false);
    if (Constant.selectedMapType != 'osm') {
      markers.clear();
      polyLines.clear();
    } else {
      osmMarkers.clear();
      routePoints.clear();
    }
    update();
    if (reload) getDriver();
  }

  // -------------------------
  // Driver & order listeners
  // -------------------------
  Future<void> getDriver() async {
    final uid = FireStoreUtils.getCurrentUid();
    if (uid.isEmpty || uid == '') {
      isLoading.value = false;
      update();
      return;
    }

    _driverSub?.cancel();
    await _loadDriverAndOrder(uid);

    // Replace (not stack) listeners: getDriver() runs many times and each run used to add 3 more.
    SocketService().off('offer.new');
    SocketService().off('offer.closed');
    SocketService().off('order.updated');
    SocketService().onOfferNew((data) {
      if (data is Map && data['order'] is Map<String, dynamic> && Constant.singleOrderReceive != false) {
        final offered = OrderModel.fromJson(data['order'] as Map<String, dynamic>);
        offered.offerId = data['offerId']?.toString();
        currentOrder.value = offered;
      }
      _loadDriverAndOrder(uid);
    });
    SocketService().onOfferClosed((_) => _loadDriverAndOrder(uid));
    SocketService().onOrderUpdate((_) => _loadDriverAndOrder(uid));
  }

  Future<void> _loadDriverAndOrder(String uid) async {
    try {
      final profile = await FireStoreUtils.getUserProfile(uid);
      if (profile != null && profile.id != null) {
        driverModel.value = profile;
        Constant.userModel = profile;
      } else if (Constant.userModel != null && Constant.userModel!.id != null) {
        driverModel.value = Constant.userModel!;
      }

      _applyLocalGpsToDriverModel();
      if (driverModel.value.id != null && driverModel.value.id!.isNotEmpty) {
        isLoading.value = false;
        update();
        changeData();
        await _setupOrderListener();
      }
    } catch (e) {
      print("Driver listener error: $e");
    } finally {
      if (isLoading.value) {
        isLoading.value = false;
        update();
      }
    }
  }

  /// When live GPS is in Redis, Firestore users.location may be stale.
  /// Prefer the device's latest GPS held in Constant.locationDataFinal for the driver map.
  void _applyLocalGpsToDriverModel() {
    final gps = Constant.locationDataFinal;
    if (gps?.latitude == null || gps?.longitude == null) {
      return;
    }
    driverModel.value.location = UserLocation(
      latitude: gps!.latitude,
      longitude: gps.longitude,
    );
    if (gps.heading != null) {
      driverModel.value.rotation = gps.heading;
    }
  }

  Future<void> _setupOrderListener() async {
    // Cancel previous order subscription
    _orderSub?.cancel();

    // Determine order id to listen to: priority -> inProgress -> orderRequestData -> passed argument orderModel
    String? orderId = '';
    if (Constant.singleOrderReceive == false) {
      orderId = orderModel.value.id;
    } else if (driverModel.value.inProgressOrderID != null && driverModel.value.inProgressOrderID?.isNotEmpty == true) {
      orderId = driverModel.value.inProgressOrderID?.first.toString();
    } else if (driverModel.value.orderRequestData != null && driverModel.value.orderRequestData?.isNotEmpty == true) {
      orderId = driverModel.value.orderRequestData?.first.toString();
    } else if (orderModel.value.id != null) {
      orderId = orderModel.value.id.toString();
    }
    if ((orderId == null || orderId.isEmpty) && Constant.singleOrderReceive != false) {
      final activeOrders = await FireStoreUtils.getDriverActiveOrders();
      if (activeOrders.isNotEmpty) {
        orderId = activeOrders.first.id;
      } else {
        final offers = await FireStoreUtils.getDriverOffers();
        if (offers.isNotEmpty) {
          currentOrder.value = offers.first;
          orderId = offers.first.id;
        }
      }
    }
    if (orderId == null || orderId == '') {
      currentOrder.value = OrderModel();
      // reload:false, otherwise clearMap -> getDriver -> here again = endless request loop (429s).
      await clearMap(reload: false);
      await AudioPlayerService.playSound(false);
      if (Constant.selectedMapType == 'osm') {
        osmMarkers.value = [
          flutterMap.Marker(
            point: location.LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
            width: 45,
            height: 45,
            rotate: true,
            child: Transform.rotate(
              angle: (driverModel.value.rotation ?? 0).toDouble() * (math.pi / 180),
              child: Image.asset('assets/images/food_delivery.png'),
            ),
          )
        ];
      } else {
        markers['Driver'] = Marker(
          markerId: const MarkerId('Driver'),
          position: LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
          icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 0.5),
        );
      }
      update();
      return;
    }

    try {
      final newOrder = await FireStoreUtils.getOrderById(orderId);
      if (newOrder != null &&
          newOrder.status != Constant.orderCancelled &&
          newOrder.status != Constant.orderRejected) {
        // Never show no-rider orders in driver UI
        if (newOrder.status == Constant.noRiderAvailable) {
          driverModel.value.orderRequestData?.remove(newOrder.id);
          driverModel.value.inProgressOrderID?.remove(newOrder.id);
          await FireStoreUtils.updateUser(driverModel.value);
          currentOrder.value = OrderModel();
          await clearMap(reload: false);
          await AudioPlayerService.playSound(false);
          update();
          return;
        }
        currentOrder.value = newOrder;
        if (newOrder.status == Constant.driverPending &&
            (driverModel.value.vendorID?.isEmpty ?? true) &&
            _cashbackPreviewOrderId != newOrder.id) {
          _cashbackPreviewOrderId = newOrder.id;
          final previewed = await DriverCashbackService.previewIfEligible(
            order: newOrder,
            driverId: driverModel.value.id ?? '',
          );
          if (currentOrder.value.id == previewed.id) {
            currentOrder.value = previewed;
            currentOrder.refresh();
          }
        } else if (newOrder.status != Constant.driverPending) {
          _cashbackPreviewOrderId = null;
        }
        changeData();
      } else {
        if (Constant.selectedMapType == 'osm') {
          final flutterMap.Marker driverMarker = flutterMap.Marker(
            point: location.LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
            width: 45,
            height: 45,
            rotate: true,
            child: Transform.rotate(
              angle: (driverModel.value.rotation ?? 0).toDouble() * (math.pi / 180),
              child: Image.asset('assets/images/food_delivery.png'),
            ),
          );

          osmMarkers.value = [driverMarker];
        } else {
          osmMarkers.clear();
          markers['Driver'] = Marker(
            markerId: const MarkerId('Driver'),
            position: LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
            icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
            anchor: const Offset(0.5, 0.5),
          );
        }
        // Order removed or not found
        currentOrder.value = OrderModel();
        await AudioPlayerService.playSound(false);
        update();
        return;
      }
    } catch (e) {
      print("Order listener error: $e");
    }
  }

  // -------------------------
  // Change data (trigger when order changes)
  // -------------------------
  Future<void> changeData() async {
    _applyLocalGpsToDriverModel();

    // Build directions / route
    if (Constant.mapType == "inappmap") {
      if (Constant.selectedMapType == "osm") {
        await getOSMPolyline();
      } else {
        await getDirections();
      }
    }

    // Play a sound for pending
    if (currentOrder.value.status == Constant.driverPending) {
      // Ensure any leftover "Please wait" overlay is gone so Accept/Reject work.
      ShowToastDialog.closeLoader();
      await AudioPlayerService.playSound(true);
    } else {
      await AudioPlayerService.playSound(false);
    }
  }

  // -------------------------
  // Map icons
  // -------------------------
  Future<void> setIcons() async {
    try {
      if (Constant.selectedMapType == 'google') {
        final Uint8List departure = await Constant().getBytesFromAsset('assets/images/location_black3x.png', 100);
        final Uint8List destination = await Constant().getBytesFromAsset('assets/images/location_orange3x.png', 100);
        final Uint8List driver = await Constant().getBytesFromAsset('assets/images/food_delivery.png', 100);

        departureIcon = BitmapDescriptor.fromBytes(departure);
        destinationIcon = BitmapDescriptor.fromBytes(destination);
        taxiIcon = BitmapDescriptor.fromBytes(driver);
      }
    } catch (e) {
      print("setIcons error: $e");
    }
  }

  // -------------------------
  // Smooth animation helpers
  // -------------------------
  gmaps.LatLng _lerpLatLng(gmaps.LatLng a, gmaps.LatLng b, double t) {
    return gmaps.LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
  }

  location.LatLng _lerpOsmLatLng(location.LatLng a, location.LatLng b, double t) {
    return location.LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
  }

  double _interpolateRotation(double start, double end, double t) {
    double diff = (end - start) % 360;
    if (diff < -180) diff += 360;
    if (diff > 180) diff -= 360;
    return (start + diff * t) % 360;
  }

  double _deg2rad(double deg) => deg * (math.pi / 180);

  double _calculateDistanceMeters(double lat1, double lon1, double lat2, double lon2) {
    const double R = 6371000;
    final double dLat = _deg2rad(lat2 - lat1);
    final double dLon = _deg2rad(lon2 - lon1);
    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(_deg2rad(lat1)) * math.cos(_deg2rad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    final double d = R * c;
    return d;
  }

  // -------------------------
  // Animate Google Marker (optimized)
  // -------------------------
  Future<void> animateDriverMarkerGoogle(
    gmaps.LatLng newPos, {
    double? newRotation,
    Duration duration = const Duration(milliseconds: 450),
    bool followCamera = true,
  }) async {
    final int myKey = ++_googleAnimKey;
    final gmaps.LatLng from = _oldGooglePos ?? newPos;

    final double distanceMeters = _calculateDistanceMeters(from.latitude, from.longitude, newPos.latitude, newPos.longitude);
    // Avoid micro-churn
    if (distanceMeters <= snapThresholdMeters) {
      // set final immediately
      markers['Driver'] = Marker(
        markerId: const MarkerId('Driver'),
        position: LatLng(newPos.latitude, newPos.longitude),
        icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
        anchor: const Offset(0.5, 0.5),
      );
      _oldGooglePos = newPos;
      if (followCamera && DateTime.now().difference(_lastCameraFollow) > cameraFollowThrottle) {
        _lastCameraFollow = DateTime.now();
        try {
          mapController?.animateCamera(CameraUpdate.newLatLng(LatLng(newPos.latitude, newPos.longitude)));
        } catch (_) {}
      }
      update();
      return;
    }

    final int fps = 60;
    final int totalFrames = (duration.inMilliseconds / (1000 / fps)).round().clamp(1, 999);
    final double startRotation = double.tryParse(driverModel.value.rotation.toString()) ?? 0.0;
    final double targetRotation = newRotation ?? startRotation;

    for (int i = 0; i <= totalFrames; i++) {
      if (myKey != _googleAnimKey) return;

      final double tRaw = (i / totalFrames).clamp(0.0, 1.0);
      final double t = Curves.easeInOut.transform(tRaw);

      final gmaps.LatLng interpolated = _lerpLatLng(from, newPos, t);
      final double rot = _interpolateRotation(startRotation, targetRotation, t);

      // update marker position (recreate marker but avoid heavy UI updates)
      markers['Driver'] = Marker(
        markerId: const MarkerId('Driver'),
        position: LatLng(interpolated.latitude, interpolated.longitude),
        icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
        anchor: const Offset(0.5, 0.5),
        flat: true,
        rotation: rot,
      );

      // move camera less frequently (every 3 frames)
      if (followCamera && (i % 3 == 0) && DateTime.now().difference(_lastCameraFollow) > cameraFollowThrottle) {
        _lastCameraFollow = DateTime.now();
        try {
          mapController?.animateCamera(CameraUpdate.newLatLng(LatLng(interpolated.latitude, interpolated.longitude)));
        } catch (_) {}
      }

      // reduce rebuild rate: update UI only every 2 frames
      if (i % 2 == 0) update();

      await Future.delayed(Duration(milliseconds: (1000 / fps).round()));
    }

    if (myKey == _googleAnimKey) {
      markers['Driver'] = Marker(
        markerId: const MarkerId('Driver'),
        position: LatLng(newPos.latitude, newPos.longitude),
        icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
        anchor: const Offset(0.5, 0.5),
        flat: true,
        rotation: newRotation ?? double.tryParse(driverModel.value.rotation.toString()) ?? 0.0,
      );
      _oldGooglePos = newPos;
      update();
    }
  }

  // -------------------------
  // OSM Animation (optimized)
  // -------------------------
  Future<void> animateDriverMarkerOsm(
    location.LatLng newPos, {
    double? newRotation,
    Duration duration = const Duration(milliseconds: 1000),
    double osmZoom = 14.0,
    bool followCamera = true,
    int cameraUpdateEveryNthFrame = 3,
  }) async {
    final int myKey = ++_osmAnimKey;
    final location.LatLng from = _oldOsmPos ?? newPos;

    final double startRot = double.tryParse(driverModel.value.rotation.toString()) ?? 0.0;
    final double targetRot = newRotation ?? startRot;

    final double distanceMeters = _calculateDistanceMeters(from.latitude, from.longitude, newPos.latitude, newPos.longitude);
    if (distanceMeters <= snapThresholdMeters) {
      _setOsmDriverMarker(newPos, targetRot);
      _oldOsmPos = newPos;
      if (followCamera && DateTime.now().difference(_lastCameraFollow) > cameraFollowThrottle) {
        _lastCameraFollow = DateTime.now();
        try {
          osmMapController.move(newPos, osmZoom);
        } catch (_) {}
      }
      return;
    }

    final int fps = 60;
    final int totalFrames = (duration.inMilliseconds / (1000 / fps)).round().clamp(1, 999);

    for (int i = 0; i <= totalFrames; i++) {
      if (myKey != _osmAnimKey) return;

      final double tRaw = (i / totalFrames).clamp(0.0, 1.0);
      final double t = Curves.easeInOut.transform(tRaw);

      final location.LatLng interpolated = _lerpOsmLatLng(from, newPos, t);
      final double rot = _interpolateRotation(startRot, targetRot, t);

      // update marker but throttle UI updates
      _setOsmDriverMarker(interpolated, rot, triggerUpdate: (i % 2 == 0));

      if (followCamera && (i % cameraUpdateEveryNthFrame == 0) && DateTime.now().difference(_lastCameraFollow) > cameraFollowThrottle) {
        _lastCameraFollow = DateTime.now();
        try {
          osmMapController.move(interpolated, osmZoom);
        } catch (_) {}
      }

      await Future.delayed(Duration(milliseconds: (1000 / fps).round()));
    }

    if (myKey == _osmAnimKey) {
      _setOsmDriverMarker(newPos, targetRot);
      _oldOsmPos = newPos;
    }
  }

  /// OSM marker setter (creates full list of markers but assigns atomically)
  void _setOsmDriverMarker(location.LatLng pos, double rotation, {bool triggerUpdate = true}) {
    try {
      final flutterMap.Marker driverMarker = flutterMap.Marker(
        point: pos,
        width: 45,
        height: 45,
        rotate: true,
        child: Transform.rotate(
          angle: rotation * (math.pi / 180),
          child: Image.asset('assets/images/food_delivery.png'),
        ),
      );

      final flutterMap.Marker sourceMarker = flutterMap.Marker(
        point: source.value,
        width: 40,
        height: 40,
        child: Image.asset('assets/images/location_black3x.png'),
      );

      final flutterMap.Marker destinationMarker = flutterMap.Marker(
        point: destination.value,
        width: 40,
        height: 40,
        child: Image.asset('assets/images/location_orange3x.png'),
      );

      // assign list in one go
      osmMarkers.value = [driverMarker, sourceMarker, destinationMarker];

      if (triggerUpdate) update();
    } catch (e) {
      print("Error _setOsmDriverMarker: $e");
    }
  }

  Future<void> getDirections() async {
    try {
      if (currentOrder.value.id == null) return;

      // Build origin & destination depending on order status
      PointLatLng origin;
      PointLatLng dest;

      if (currentOrder.value.status != Constant.driverPending) {
        if (currentOrder.value.status == Constant.orderShipped) {
          origin = PointLatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0);
          dest = PointLatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0);
        } else if (currentOrder.value.status == Constant.orderInTransit) {
          origin = PointLatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0);
          dest = PointLatLng(currentOrder.value.address?.location?.latitude ?? 0.0, currentOrder.value.address?.location?.longitude ?? 0.0);
        } else {
          // fallback
          origin = PointLatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0);
          dest = PointLatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0);
        }
      } else {
        origin = PointLatLng(currentOrder.value.author?.location?.latitude ?? 0.0, currentOrder.value.author?.location?.longitude ?? 0.0);
        dest = PointLatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0);
      }

      final PolylineResult result = await polylinePoints.value.getRouteBetweenCoordinates(
        request: PolylineRequest(origin: origin, destination: dest, mode: TravelMode.driving),
      );

      List<LatLng> polylineCoordinates = [];
      if (result.points.isNotEmpty) {
        for (var point in result.points) {
          polylineCoordinates.add(LatLng(point.latitude, point.longitude));
        }
      }

      // update map markers & polyline depending on status
      if (currentOrder.value.status == Constant.orderShipped) {
        markers.remove("Departure");
        markers['Departure'] = Marker(
            markerId: const MarkerId('Departure'),
            infoWindow: const InfoWindow(title: "Departure"),
            position: LatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0),
            icon: departureIcon ?? BitmapDescriptor.defaultMarker);
      } else if (currentOrder.value.status == Constant.orderInTransit) {
        markers.remove("Departure");
        markers['Destination'] = Marker(
            markerId: const MarkerId('Destination'),
            infoWindow: const InfoWindow(title: "Destination"),
            position: LatLng(currentOrder.value.address?.location?.latitude ?? 0.0, currentOrder.value.address?.location?.longitude ?? 0.0),
            icon: destinationIcon ?? BitmapDescriptor.defaultMarker);
      } else if (currentOrder.value.status == Constant.driverPending) {
        markers.remove("Departure");
        markers['Departure'] = Marker(
            markerId: const MarkerId('Departure'),
            infoWindow: const InfoWindow(title: "Departure"),
            position: LatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0),
            icon: departureIcon ?? BitmapDescriptor.defaultMarker);

        markers.remove("Destination");
        markers['Destination'] = Marker(
            markerId: const MarkerId('Destination'),
            infoWindow: const InfoWindow(title: "Destination"),
            position: LatLng(currentOrder.value.address?.location?.latitude ?? 0.0, currentOrder.value.address?.location?.longitude ?? 0.0),
            icon: destinationIcon ?? BitmapDescriptor.defaultMarker);
      }

      // ensure driver marker present
      markers['Driver'] = Marker(
        markerId: const MarkerId('Driver'),
        position: LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
        icon: taxiIcon ?? BitmapDescriptor.defaultMarker,
        anchor: const Offset(0.5, 0.5),
      );

      // animate to driver's current location (non-blocking)
      animateDriverMarkerGoogle(
        gmaps.LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0),
        newRotation: double.tryParse(driverModel.value.rotation.toString()) ?? 0.0,
      );

      addPolyLine(polylineCoordinates);
    } catch (e) {
      print("getDirections error: $e");
    }
  }

  void addPolyLine(List<LatLng> polylineCoordinates) {
    try {
      PolylineId id = const PolylineId("poly");
      Polyline polyline = Polyline(
        polylineId: id,
        color: AppThemeData.secondary300,
        points: polylineCoordinates,
        width: 8,
        geodesic: true,
      );
      polyLines[id] = polyline;
      update();
      if (polylineCoordinates.isNotEmpty) updateCameraLocation(polylineCoordinates.first, mapController);
    } catch (e) {
      print("addPolyLine error: $e");
    }
  }

  Future<void> updateCameraLocation(LatLng source, GoogleMapController? mapController) async {
    if (mapController == null) return;
    try {
      await mapController.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(Constant.locationDataFinal?.latitude ?? 0.0, Constant.locationDataFinal?.longitude ?? 0.0),
            zoom: 16,
            bearing: double.tryParse('${driverModel.value.rotation ?? 0.0}') ?? 0.0,
          ),
        ),
      );
    } catch (e) {
      print("updateCameraLocation error: $e");
    }
  }

  // -------------------------
  // OSM helpers
  // -------------------------
  void setOsmMapMarker() {
    final driverMarker = flutterMap.Marker(
        point: current.value,
        width: 45,
        height: 45,
        rotate: true,
        child: Transform.rotate(angle: (double.tryParse('${driverModel.value.rotation ?? 0.0}') ?? 0.0) * (math.pi / 180), child: Image.asset('assets/images/food_delivery.png')));
    final src = flutterMap.Marker(point: source.value, width: 40, height: 40, child: Image.asset('assets/images/location_black3x.png'));
    final dst = flutterMap.Marker(point: destination.value, width: 40, height: 40, child: Image.asset('assets/images/location_orange3x.png'));

    osmMarkers.value = [driverMarker, src, dst];
    update();
  }

  Future<void> getOSMPolyline() async {
    try {
      if (currentOrder.value.id == null) return;
      if (currentOrder.value.status != Constant.driverPending) {
        if (currentOrder.value.status == Constant.orderShipped || currentOrder.value.status == Constant.driverAccepted) {
          current.value = location.LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0);
          destination.value = location.LatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0);
          await fetchRoute(current.value, destination.value);
          updateOMSDriverLocation(lat: driverModel.value.location?.latitude ?? 0.0, lng: driverModel.value.location?.longitude ?? 0.0, rotation: double.tryParse("${driverModel.value.rotation ?? 0.0}") ?? 0.0);
        } else if (currentOrder.value.status == Constant.orderInTransit) {
          current.value = location.LatLng(driverModel.value.location?.latitude ?? 0.0, driverModel.value.location?.longitude ?? 0.0);
          destination.value = location.LatLng(currentOrder.value.address?.location?.latitude ?? 0.0, currentOrder.value.address?.location?.longitude ?? 0.0);
          await fetchRoute(current.value, destination.value);
          updateOMSDriverLocation(lat: driverModel.value.location?.latitude ?? 0.0, lng: driverModel.value.location?.longitude ?? 0.0, rotation: double.tryParse("${driverModel.value.rotation ?? 0.0}") ?? 0.0);
        }
      } else {
        current.value = location.LatLng(currentOrder.value.author?.location?.latitude ?? 0.0, currentOrder.value.author?.location?.longitude ?? 0.0);
        destination.value = location.LatLng(currentOrder.value.vendor?.latitude ?? 0.0, currentOrder.value.vendor?.longitude ?? 0.0);
        await fetchRoute(current.value, destination.value);
        updateOMSDriverLocation(lat: driverModel.value.location?.latitude ?? 0.0, lng: driverModel.value.location?.longitude ?? 0.0, rotation: double.tryParse("${driverModel.value.rotation ?? 0.0}") ?? 0.0);
      }
    } catch (e) {
      print('getOSMPolyline Error: $e');
    }
  }

  Future<void> fetchRoute(location.LatLng source, location.LatLng destination) async {
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${source.longitude},${source.latitude};'
        '${destination.longitude},${destination.latitude}'
        '?overview=full&geometries=geojson&continue_straight=false',
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final geometry = decoded['routes'][0]['geometry']['coordinates'];

        List<location.LatLng> temp = [];

        for (var coord in geometry) {
          temp.add(location.LatLng(coord[1], coord[0]));
        }

        // Smooth points
        routePoints.value = smoothRoute(temp);

        update();
      } else {
        print("Failed to get route: ${response.body}");
      }
    } catch (e) {
      print("fetchRoute error: $e");
    }
  }

  List<location.LatLng> smoothRoute(List<location.LatLng> points) {
    if (points.length < 3) return points;

    final smoothed = <location.LatLng>[];
    for (int i = 1; i < points.length - 1; i++) {
      final p1 = points[i - 1];
      final p2 = points[i];
      final p3 = points[i + 1];

      final dx1 = p2.latitude - p1.latitude;
      final dy1 = p2.longitude - p1.longitude;
      final dx2 = p3.latitude - p2.latitude;
      final dy2 = p3.longitude - p2.longitude;

      final dot = dx1 * dx2 + dy1 * dy2;
      if (dot > 0) smoothed.add(p2);
    }

    return smoothed;
  }

  // -------------------------
  // Misc helpers
  // -------------------------
  /// Public method for updating map marker based on a controlled logic (avoids micro updates)
  void updateOMSDriverLocation({required double lat, required double lng, required double rotation}) {
    final newPosGoogle = gmaps.LatLng(lat, lng);
    final newPosOsm = location.LatLng(lat, lng);

    // Avoid micro-updates (< snapThresholdMeters)
    final last = _oldGooglePos;
    if (last != null) {
      final dist = _calculateDistanceMeters(last.latitude, last.longitude, lat, lng);
      if (dist < snapThresholdMeters) return;
    }

    if (Constant.selectedMapType == 'google') {
      animateDriverMarkerGoogle(newPosGoogle, newRotation: rotation, duration: const Duration(milliseconds: 450), followCamera: true);
    } else {
      animateDriverMarkerOsm(newPosOsm, newRotation: rotation, duration: const Duration(milliseconds: 900), followCamera: true, cameraUpdateEveryNthFrame: 4);
    }
  }

  /// Wrapper to call when driver location updates are received externally
  Future<void> onDriverLocationUpdate({double? lat, double? lng, double? rotation}) async {
    if (lat == null || lng == null) return;
    if (Constant.selectedMapType == 'google') {
      await animateDriverMarkerGoogle(gmaps.LatLng(lat, lng), newRotation: rotation ?? (double.tryParse(driverModel.value.rotation.toString()) ?? 0.0));
    } else {
      await animateDriverMarkerOsm(location.LatLng(lat, lng), newRotation: rotation ?? (double.tryParse(driverModel.value.rotation.toString()) ?? 0.0));
    }
  }
}

/// Forwards the "app resumed" lifecycle event to a callback.
class _OfferLifecycle with WidgetsBindingObserver {
  _OfferLifecycle(this.onResumed);
  final void Function() onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResumed();
  }
}