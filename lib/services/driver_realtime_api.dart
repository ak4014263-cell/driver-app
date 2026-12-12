import 'package:driver/services/api_config_driver.dart';
import 'package:driver/services/api_service.dart';

/// Driver realtime location & online/offline status backed by Tangzo Self-Hosted Backend.
class DriverRealtimeApi {
  DriverRealtimeApi._();

  static final ApiService _api = ApiService();

  static Future<bool> updateDriverLocation({
    required double latitude,
    required double longitude,
    double? heading,
  }) async {
    try {
      final response = await _api
          .post(ApiConfig.driverLocationUpdate, {
            'latitude': latitude,
            'longitude': longitude,
            'heading': heading ?? 0.0,
          })
          .timeout(const Duration(seconds: 12));
      return _api.isSuccess(response);
    } catch (e) {
      print('updateDriverLocation failed: $e');
      return false;
    }
  }

  static Future<bool> setDriverPresence() async {
    try {
      final response = await _api
          .post(ApiConfig.driverOnline, {'online': true})
          .timeout(const Duration(seconds: 12));
      if (!_api.isSuccess(response)) return false;
      final body = _api.parseResponse(response);
      if (body['ok'] == false) {
        print('setDriverPresence rejected: ${body['reason'] ?? body['message'] ?? body}');
        return false;
      }
      return true;
    } catch (e) {
      print('setDriverPresence failed: $e');
      return false;
    }
  }

  static Future<bool> clearDriverPresence() async {
    try {
      final response = await _api
          .post(ApiConfig.driverOnline, {'online': false})
          .timeout(const Duration(seconds: 12));
      return _api.isSuccess(response);
    } catch (e) {
      print('clearDriverPresence failed: $e');
      return false;
    }
  }
}
