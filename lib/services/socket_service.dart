import 'dart:async';
import 'dart:convert';

import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';
import 'package:driver/utils/preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

/// Real-time Socket.IO service: order status, driver location, chat and offers.
///
/// Built to stay connected for the whole time someone is logged in:
///  * Listeners are kept here, not on the socket object, so they survive every reconnect.
///  * A dropped or rejected connection is retried with back-off. Each attempt first makes sure the
///    access token is fresh, because the server only accepts valid tokens and they last 15 minutes.
///  * Logging in as a different account replaces the socket, so events reach the right person.
///  * [ensureConnected] revives the connection when the app returns from the background.
class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  IO.Socket? _socket;
  bool _isConnected = false;
  bool _handshaking = false;
  bool _wantConnected = false;
  String? _socketUserId;
  Timer? _retryTimer;
  Timer? _stableTimer;
  int _retryAttempt = 0;
  final Set<String> _pendingOrderSubscriptions = <String>{};
  final Map<String, List<Function(dynamic)>> _listeners = {};

  bool get isConnected => _isConnected;

  // ---------------------------------------------------------------- connection

  /// Connects with the current login. Safe to call repeatedly.
  Future<void> connect() async {
    _wantConnected = true;
    final token = Preferences.getString(Preferences.accessToken);
    if (token.isEmpty) return;

    // Same account and the socket is up (or coming up): nothing to do.
    final sameUser = _socketUserId != null && _socketUserId == _userIdOf(token);
    if (_socket != null && sameUser && (_isConnected || _handshaking)) return;
    await _open();
  }

  /// Call when the app returns to the foreground: a backgrounded app's socket is usually dead.
  Future<void> ensureConnected() async {
    if (Preferences.getString(Preferences.accessToken).isEmpty) return;
    if (_isConnected && _socket?.connected == true) return;
    _wantConnected = true;
    _retryAttempt = 0;
    await _open();
  }

  /// Drops the current socket and connects again with a fresh token.
  Future<void> reconnect() async {
    _wantConnected = true;
    _retryAttempt = 0;
    await _open();
  }

  Future<void>? _opening;

  /// One open attempt at a time; concurrent callers share it.
  Future<void> _open() => _opening ??= _openNow().whenComplete(() => _opening = null);

  Future<void> _openNow() async {
    _retryTimer?.cancel();
    try {
      final token = await _freshAccessToken();
      if (token.isEmpty || !_wantConnected) return;

      _closeSocket();
      _handshaking = true;
      _socketUserId = _userIdOf(token);

      final socket = IO.io(
        ApiConfig.socketUrl,
        IO.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            // The library reuses a cached connection (and its old token) for the same URL unless told not to.
            .enableForceNew()
            // Reconnecting is handled here so every attempt can carry a fresh token.
            .disableReconnection()
            .setAuth({'token': token})
            .build(),
      );
      _socket = socket;

      socket.onConnect((_) {
        if (!identical(_socket, socket)) return;
        debugPrint('Socket connected');
        _isConnected = true;
        _handshaking = false;
        // Only a connection that stays up counts as healthy. The server accepts a connection and then
        // drops it when the token is bad, so resetting the back-off at once would retry every second.
        _stableTimer?.cancel();
        _stableTimer = Timer(const Duration(seconds: 5), () => _retryAttempt = 0);
        for (final orderId in _pendingOrderSubscriptions) {
          socket.emit('order:subscribe', {'orderId': orderId});
        }
      });
      socket.onDisconnect((_) {
        if (!identical(_socket, socket)) return;
        debugPrint('Socket disconnected');
        _isConnected = false;
        _handshaking = false;
        _stableTimer?.cancel();
        _scheduleRetry();
      });
      socket.onConnectError((error) {
        if (!identical(_socket, socket)) return;
        debugPrint('Socket connection error: $error');
        _isConnected = false;
        _handshaking = false;
        _stableTimer?.cancel();
        _scheduleRetry();
      });

      _listeners.forEach((event, callbacks) {
        for (final callback in callbacks) {
          socket.on(event, callback);
        }
      });

      socket.connect();
    } catch (e) {
      debugPrint('Failed to open socket: $e');
      _handshaking = false;
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    if (!_wantConnected) return;
    if (Preferences.getString(Preferences.accessToken).isEmpty) return; // logged out
    _retryTimer?.cancel();
    final seconds = _retryAttempt >= 5 ? 30 : (1 << _retryAttempt); // 1, 2, 4, 8, 16, then every 30
    _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: seconds), () {
      if (!_isConnected && _wantConnected) {
        // ignore: unawaited_futures
        _open();
      }
    });
  }

  void _closeSocket() {
    final socket = _socket;
    _socket = null; // cleared first, so late callbacks from the old socket are ignored
    _isConnected = false;
    _handshaking = false;
    if (socket != null) {
      try {
        socket.dispose();
      } catch (_) {}
    }
  }

  /// The stored access token, refreshed first when it is expired or about to expire.
  Future<String> _freshAccessToken() async {
    var token = Preferences.getString(Preferences.accessToken);
    if (token.isEmpty) return '';
    if (_expiresWithin(token, const Duration(seconds: 60))) {
      try {
        // An ordinary authenticated request: on a 401 the API client refreshes and stores new tokens.
        await ApiService().get(ApiConfig.me);
      } catch (_) {}
      token = Preferences.getString(Preferences.accessToken);
    }
    return token;
  }

  /// Stops live updates (for example on logout) and forgets order subscriptions.
  void disconnect() {
    _wantConnected = false;
    _retryTimer?.cancel();
    _stableTimer?.cancel();
    _pendingOrderSubscriptions.clear();
    _socketUserId = null;
    _closeSocket();
    debugPrint('Socket disconnected and disposed');
  }

  // ------------------------------------------------------------------ listeners

  /// Listens to [event]. Survives reconnects. Returns a function that removes this listener.
  void Function() on(String event, Function(dynamic) callback) {
    final list = _listeners.putIfAbsent(event, () => <Function(dynamic)>[]);
    if (!list.contains(callback)) {
      list.add(callback);
      _socket?.on(event, callback);
    }
    return () => removeListener(event, callback);
  }

  /// Removes one listener added with [on].
  void removeListener(String event, Function(dynamic) callback) {
    final list = _listeners[event];
    list?.remove(callback);
    if (list != null && list.isEmpty) _listeners.remove(event);
    _socket?.off(event, callback);
  }

  /// Removes every listener for [event].
  void off(String event) {
    _listeners.remove(event);
    _socket?.off(event);
  }

  void Function() onOrderUpdate(Function(dynamic) callback) => on('order.updated', callback);

  void Function() onDriverLocation(Function(dynamic) callback) => on('driver.location', callback);

  void Function() onChatMessage(Function(dynamic) callback) => on('chat.message', callback);

  void Function() onDineInUpdate(Function(dynamic) callback) => on('dinein.updated', callback);

  void Function() onOfferNew(Function(dynamic) callback) => on('offer.new', callback);

  void Function() onOfferClosed(Function(dynamic) callback) => on('offer.closed', callback);

  // --------------------------------------------------------------- order rooms

  /// Joins the live room of one order. Re-joined automatically after every reconnect.
  void subscribeOrder(String orderId) {
    if (orderId.isEmpty) return;
    _pendingOrderSubscriptions.add(orderId);
    if (_socket == null || !_isConnected) return; // sent when the connection comes up
    _socket!.emit('order:subscribe', {'orderId': orderId});
  }

  void unsubscribeOrder(String orderId) {
    _pendingOrderSubscriptions.remove(orderId);
    if (_socket == null || !_isConnected) return;
    _socket!.emit('order:unsubscribe', {'orderId': orderId});
  }

  /// Compatibility helper for callers passing room names like `order:<id>`.
  void subscribeToRooms(List<String> rooms) {
    for (final room in rooms) {
      if (room.startsWith('order:')) subscribeOrder(room.substring('order:'.length));
    }
  }

  /// Compatibility helper for callers passing room names like `order:<id>`.
  void unsubscribeFromRooms(List<String> rooms) {
    for (final room in rooms) {
      if (room.startsWith('order:')) unsubscribeOrder(room.substring('order:'.length));
    }
  }

  // ------------------------------------------------------------------- tokens

  static Map<String, dynamic>? _jwtPayload(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return null;
      final json = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static String? _userIdOf(String jwt) => _jwtPayload(jwt)?['sub']?.toString();

  static bool _expiresWithin(String jwt, Duration within) {
    final exp = (_jwtPayload(jwt)?['exp'] as num?)?.toInt();
    if (exp == null) return false;
    return DateTime.fromMillisecondsSinceEpoch(exp * 1000).isBefore(DateTime.now().add(within));
  }
}
