import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

/// Streams live GPS route pings for logged-in users with the `driver` role
/// strictly while they have an active punched-in shift. Stops immediately on
/// punch-out or logout.
class DriverRouteTracker {
  DriverRouteTracker._internal();
  static final DriverRouteTracker instance = DriverRouteTracker._internal();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const Duration _minPingInterval = Duration(seconds: 15);
  static const Duration _heartbeatInterval = Duration(seconds: 90);
  static const double _minMoveMeters = 20.0;

  StreamSubscription<Position>? _positionSub;
  Timer? _fallbackTimer;
  DateTime? _lastPingAt;
  double? _lastLat;
  double? _lastLng;
  bool _isRunning = false;
  bool _isSending = false;

  Future<bool> hasDriverRole() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final primary =
          ((await _storage.read(key: 'userRole')) ??
                  prefs.getString('userRole') ??
                  prefs.getString('role') ??
                  '')
              .trim()
              .toLowerCase();
      if (primary == 'driver') return true;

      final storedExtra = (await _storage.read(key: 'userAdditionalRoles')) ?? '';
      if (storedExtra
          .split(',')
          .any((r) => r.trim().toLowerCase() == 'driver')) {
        return true;
      }

      final prefExtra = prefs.getStringList('userAdditionalRoles') ?? const [];
      return prefExtra.any((r) => r.trim().toLowerCase() == 'driver');
    } catch (_) {
      return false;
    }
  }

  Future<String?> _readToken() async {
    try {
      final s = (await _storage.read(key: 'token'))?.trim();
      if (s != null && s.isNotEmpty) return s;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final p =
          (prefs.getString('token') ?? prefs.getString('auth_token'))?.trim();
      if (p != null && p.isNotEmpty) return p;
    } catch (_) {}
    return null;
  }

  Future<void> startTrackingIfDriver() async {
    if (!await hasDriverRole()) {
      await stopTracking(notifyServer: false);
      return;
    }
    if (_isRunning) return;
    _isRunning = true;
    debugPrint('DriverRouteTracker: Starting live route tracking for Driver.');

    try {
      _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 25,
        ),
      ).listen(
        (Position pos) {
          unawaited(_sendPosition(pos));
        },
        onError: (e) {
          debugPrint('DriverRouteTracker stream error: $e');
        },
      );
    } catch (e) {
      debugPrint('DriverRouteTracker failed to attach position stream: $e');
    }

    _fallbackTimer?.cancel();
    _fallbackTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(pingCurrentLocationIfDriver());
    });

    unawaited(pingCurrentLocationIfDriver());
  }

  Future<void> pingCurrentLocationIfDriver() async {
    if (!await hasDriverRole()) return;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 8));
      await _sendPosition(pos);
    } catch (e) {
      debugPrint('DriverRouteTracker current position error: $e');
    }
  }

  Future<void> pingFromPositionIfDriver(Position pos) async {
    if (!await hasDriverRole()) return;
    await _sendPosition(pos);
  }

  Future<void> _sendPosition(Position pos) async {
    if (_isSending) return;
    if (pos.latitude == 0 && pos.longitude == 0) return;
    if (pos.accuracy > 120) return;

    final now = DateTime.now();
    if (_lastPingAt != null) {
      final elapsed = now.difference(_lastPingAt!);
      if (elapsed < _minPingInterval) return;

      if (_lastLat != null && _lastLng != null && elapsed < _heartbeatInterval) {
        final moved = Geolocator.distanceBetween(
          _lastLat!,
          _lastLng!,
          pos.latitude,
          pos.longitude,
        );
        if (moved < _minMoveMeters) return;
      }
    }

    final token = await _readToken();
    if (token == null || token.isEmpty) return;

    _isSending = true;
    try {
      final res = await http
          .post(
            Uri.parse('${ApiService.baseUrl}/driver-routes/ping'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'latitude': pos.latitude,
              'longitude': pos.longitude,
              'accuracy': pos.accuracy,
              'speed': pos.speed >= 0 ? pos.speed : 0,
              'heading': pos.heading >= 0 ? pos.heading : 0,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        _lastPingAt = now;
        _lastLat = pos.latitude;
        _lastLng = pos.longitude;
      } else {
        debugPrint(
          'DriverRouteTracker ping rejected (${res.statusCode}): ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('DriverRouteTracker ping error: $e');
    } finally {
      _isSending = false;
    }
  }

  Future<void> stopTracking({bool notifyServer = false}) async {
    final wasRunning = _isRunning;
    _isRunning = false;
    await _positionSub?.cancel();
    _positionSub = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;

    if (!notifyServer || !wasRunning) return;
    if (!await hasDriverRole()) return;

    final token = await _readToken();
    if (token == null || token.isEmpty) return;

    try {
      await http
          .post(
            Uri.parse('${ApiService.baseUrl}/driver-routes/ping'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'stop': true}),
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('DriverRouteTracker stop error: $e');
    }
  }
}
