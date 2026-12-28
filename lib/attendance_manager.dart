import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';
import 'driver_route_tracker.dart';
import 'geofence_util.dart';

class AttendanceManager {
  static final AttendanceManager instance = AttendanceManager._internal();
  AttendanceManager._internal();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static final ValueNotifier<bool> isPunchedInNotifier = ValueNotifier<bool>(false);
  static bool get isPunchedIn => isPunchedInNotifier.value;
  static bool _hasActiveSessionCached = false;

  /// Checks if the given role requires attendance before granting access to app features.
  /// Roles included: Chef, Driver, Supervisor, Accountant, Manager, Store Keeper.
  /// Excluded: Watcher.
  static bool isAttendanceMandatoryRole(String? role) {
    if (role == null) return false;
    final r = role.trim().toLowerCase().replaceAll(' ', '').replaceAll('_', '');
    if (r == 'watcher') return false;
    return r == 'chef' ||
        r == 'driver' ||
        r == 'supervisor' ||
        r == 'accountant' ||
        r == 'account' ||
        r == 'manager' ||
        r == 'storekeeper' ||
        r == 'kitchen';
  }

  /// Sets the global attendance punched-in state, notifies listeners, and persists.
  static Future<void> setPunchedInState(
    bool punchedIn, {
    String? punchInTime,
  }) async {
    isPunchedInNotifier.value = punchedIn;
    _hasActiveSessionCached = punchedIn;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_punched_in', punchedIn);
      const storage = FlutterSecureStorage();
      if (punchedIn) {
        if (punchInTime != null && punchInTime.isNotEmpty) {
          await prefs.setString('activePunchIn', punchInTime);
          await storage.write(key: 'activePunchIn', value: punchInTime);
        }
      } else {
        await prefs.remove('activePunchIn');
        await storage.delete(key: 'activePunchIn');
        await storage.delete(key: 'pastWorkSeconds');
      }
    } catch (e) {
      debugPrint('AttendanceManager setPunchedInState error: $e');
    }

    if (!instance._updateController.isClosed) {
      instance._updateController.add({
        'type': punchedIn ? 'punch_in' : 'punch_out',
        'isPunchedIn': punchedIn,
        'timestamp': DateTime.now().toIso8601String(),
      });
    }

    if (punchedIn) {
      unawaited(DriverRouteTracker.instance.startTrackingIfDriver());
    } else {
      unawaited(DriverRouteTracker.instance.stopTracking(notifyServer: true));
    }
  }

  /// Synchronous check from SharedPreferences whether user is punched in for today.
  static bool isPunchedInFromPrefs(SharedPreferences prefs) {
    final flag = prefs.getBool('is_punched_in');
    final punchInStr = prefs.getString('activePunchIn');
    if (punchInStr != null && punchInStr.isNotEmpty) {
      final punchInTime = DateTime.tryParse(punchInStr)?.toLocal();
      if (punchInTime != null) {
        final now = DateTime.now();
        final localMidnight = DateTime(now.year, now.month, now.day);
        if (punchInTime.isAfter(localMidnight)) {
          return flag ?? true;
        }
      }
    }
    return flag ?? false;
  }

  /// Checks whether user is currently punched in for today.
  /// First checks local cache for instant result, then verifies with server if possible.
  Future<bool> checkAttendanceStatus({
    SharedPreferences? prefs,
    bool forceRefresh = false,
  }) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    const storage = FlutterSecureStorage();

    // 1. Check local cache first
    String? cachedPunchIn = p.getString('activePunchIn');
    if (cachedPunchIn == null || cachedPunchIn.isEmpty) {
      cachedPunchIn = await storage.read(key: 'activePunchIn');
      if (cachedPunchIn != null && cachedPunchIn.isNotEmpty) {
        await p.setString('activePunchIn', cachedPunchIn);
      }
    }

    bool localActive = false;
    if (cachedPunchIn != null && cachedPunchIn.isNotEmpty) {
      final activeStart = DateTime.tryParse(cachedPunchIn)?.toLocal();
      if (activeStart != null) {
        final now = DateTime.now();
        final localMidnight = DateTime(now.year, now.month, now.day);
        if (activeStart.isAfter(localMidnight)) {
          localActive = p.getBool('is_punched_in') ?? true;
        }
      }
    }

    isPunchedInNotifier.value = localActive;
    _hasActiveSessionCached = localActive;

    // 2. Query server if token & userId exist
    final token = p.getString('token') ?? (await storage.read(key: 'token'));
    final userId = p.getString('userId') ??
        p.getString('user_id') ??
        (await storage.read(key: 'userId'));

    if (token == null || token.isEmpty || userId == null || userId.isEmpty) {
      await setPunchedInState(false);
      return false;
    }

    try {
      final now = DateTime.now();
      final localMidnight = DateTime(now.year, now.month, now.day);
      final queryDate = localMidnight
          .subtract(const Duration(days: 1))
          .toUtc()
          .toIso8601String();
      final queryDateStr = DateFormat('yyyy-MM-dd').format(localMidnight);

      final url =
          '${ApiService.baseUrl}/attendance?where[user][equals]=$userId&where[date][greater_than_equal]=$queryDate&sort=-date&limit=5';

      final response = await http
          .get(
            Uri.parse(url),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final docs =
            (data is Map<String, dynamic> ? data['docs'] : null) as List?;
        if (docs != null) {
          bool serverActive = false;
          String? serverPunchInTime;

          for (final dynamic doc in docs) {
            if (doc is! Map<String, dynamic>) continue;
            final docDateStr = doc['dateString']?.toString() ?? '';
            final docDateRaw = doc['date']?.toString() ?? '';
            final isToday = docDateStr == queryDateStr ||
                docDateRaw.startsWith(queryDateStr);
            if (!isToday) continue;

            final acts = (doc['activities'] as List?) ?? [];
            for (int i = acts.length - 1; i >= 0; i--) {
              final a = acts[i];
              if (a is Map<String, dynamic> &&
                  a['type'] == 'session' &&
                  a['status'] == 'active') {
                serverActive = true;
                serverPunchInTime = a['punchIn']?.toString();
                break;
              }
            }
            if (serverActive) break;
          }

          await setPunchedInState(
            serverActive,
            punchInTime: serverPunchInTime,
          );
          return serverActive;
        }
      }
    } catch (e) {
      debugPrint('AttendanceManager checkAttendanceStatus error: $e');
    }
    return localActive;
  }

  final StreamController<Map<String, dynamic>> _updateController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get onAttendanceUpdate => _updateController.stream;

  Timer? _foregroundTimer;
  static bool _isExecuting = false;
  static DateTime? _lastActionTime;
  static int _consecutiveOutsideTicks = 0;
  static DateTime? _firstOutsideDetectedAt;
  static int _consecutiveInsideTicks = 0;

  /// Starts the app-wide foreground geofence watcher that runs every 15-20 seconds
  /// regardless of which page the user is viewing.
  void startForegroundWatcher() async {
    final userRole = (await _storage.read(key: 'userRole'))?.toLowerCase();
    if (userRole == 'watcher') {
      debugPrint('AttendanceManager: Skipping foreground watcher for watcher role.');
      return;
    }

    _foregroundTimer?.cancel();
    _foregroundTimer = null;

    debugPrint('AttendanceManager: Starting foreground attendance watcher...');
    // Initial immediate check
    checkNow();

    // Check periodically in the foreground
    _foregroundTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      await checkAndProcessAttendance(isBackground: false);
    });
  }

  /// Stops the foreground attendance watcher (e.g. on user logout).
  void stopForegroundWatcher() {
    debugPrint('AttendanceManager: Stopping foreground attendance watcher.');
    _foregroundTimer?.cancel();
    _foregroundTimer = null;
    _consecutiveOutsideTicks = 0;
    _firstOutsideDetectedAt = null;
    _consecutiveInsideTicks = 0;
    unawaited(DriverRouteTracker.instance.stopTracking(notifyServer: true));
  }

  /// Immediately triggers a check and auto-punch-in / auto-punch-out evaluation.
  Future<void> checkNow() async {
    await checkAndProcessAttendance(isBackground: false);
  }

  /// Core logic executed by both the foreground manager and the background service.
  static Future<void> checkAndProcessAttendance({bool isBackground = false}) async {
    if (_isExecuting) {
      debugPrint('AttendanceManager: Check already in progress, skipping tick.');
      return;
    }

    _isExecuting = true;
    try {
      final token = await _storage.read(key: 'token');
      final userId = await _storage.read(key: 'userId');
      final userRole = (await _storage.read(key: 'userRole'))?.toLowerCase();

      if (token == null || token.isEmpty || userId == null || userId.isEmpty) {
        // User not logged in, nothing to do
        return;
      }

      if (userRole == 'watcher') {
        // Watchers work from home and are exempt from branch geofence auto punch-in / auto punch-out
        return;
      }

      final isDriver = await DriverRouteTracker.instance.hasDriverRole();

      // 1. Check GPS position & Geofence
      final geo = await GeofenceUtil.checkLocationAndGeofence();
      final position = geo.position;

      if (geo.hasError || position == null) {
        debugPrint(
            'AttendanceManager: GPS/Geofence unavailable or uncertain (${geo.errorMessage}). Skipping attendance check.');
        return;
      }

      final isInside = geo.isInside;
      final isOutside = geo.isOutside;

      // 2. Fetch today's attendance document for this user
      final now = DateTime.now();
      final localMidnight = DateTime(now.year, now.month, now.day);
      final queryDate = localMidnight
          .subtract(const Duration(days: 1))
          .toUtc()
          .toIso8601String();
      final queryDateStr = DateFormat('yyyy-MM-dd').format(localMidnight);

      final url =
          '${ApiService.baseUrl}/attendance?where[user][equals]=$userId&where[date][greater_than_equal]=$queryDate&sort=-date&limit=5';

      final response = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        debugPrint('AttendanceManager: Failed to fetch attendance (${response.statusCode})');
        return;
      }

      final data = jsonDecode(response.body);
      final docs = (data is Map<String, dynamic> ? data['docs'] : null) as List?;
      if (docs == null) return;

      // 3. Stale session auto-close (past days active sessions)
      for (final dynamic doc in docs) {
        if (doc is! Map<String, dynamic>) continue;
        final acts = (doc['activities'] as List?) ?? [];
        bool modified = false;

        for (final dynamic a in acts) {
          if (a is Map<String, dynamic> &&
              a['type'] == 'session' &&
              a['status'] == 'active') {
            final punchIn = DateTime.tryParse(a['punchIn']?.toString() ?? '')?.toLocal();
            if (punchIn != null && punchIn.isBefore(localMidnight)) {
              final endOfDay = DateTime(
                punchIn.year,
                punchIn.month,
                punchIn.day,
                23,
                59,
                59,
              );
              a['punchOut'] = endOfDay.toUtc().toIso8601String();
              a['status'] = 'closed';
              a['durationSeconds'] = endOfDay.difference(punchIn).inSeconds;
              a['punchOutType'] = 'auto';
              modified = true;
            }
          }
        }

        if (modified && doc['id'] != null) {
          try {
            await http.patch(
              Uri.parse('${ApiService.baseUrl}/attendance/${doc['id']}'),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'activities': acts}),
            );
          } catch (e) {
            debugPrint('AttendanceManager: Stale session close error: $e');
          }
        }
      }

      // 4. Resolve today's document and current session state
      Map<String, dynamic>? todayDoc;
      String? docId;
      List<dynamic> rawActivities = [];

      if (docs.isNotEmpty && docs.first is Map<String, dynamic>) {
        final firstDoc = docs.first as Map<String, dynamic>;
        final docDateStr = firstDoc['dateString']?.toString() ?? '';
        if (docDateStr == queryDateStr ||
            (firstDoc['date']?.toString().startsWith(queryDateStr) == true)) {
          todayDoc = firstDoc;
          docId = firstDoc['id']?.toString();
          rawActivities = List<dynamic>.from((firstDoc['activities'] as List?) ?? []);
        }
      }

      Map<String, dynamic>? activeSession;
      bool activePhotoFound = true;
      String? latestPunchOutType;

      for (int i = rawActivities.length - 1; i >= 0; i--) {
        final a = rawActivities[i];
        if (a is Map<String, dynamic> &&
            a['type'] == 'session' &&
            a['status'] == 'active') {
          activeSession = a;
          final img = a['capturedImage'];
          activePhotoFound = img != null && img.toString().trim().isNotEmpty;
          break;
        }
      }

      bool hasSessionToday = false;
      String? todayLatestPunchOutType;

      if (activeSession == null) {
        // Only check today's sessions so yesterday's auto punch-out never triggers today's first punch-in.
        for (int i = rawActivities.length - 1; i >= 0; i--) {
          final a = rawActivities[i];
          if (a is Map && a['type'] == 'session') {
            hasSessionToday = true;
            if (todayLatestPunchOutType == null && a['status'] == 'closed') {
              todayLatestPunchOutType = a['punchOutType']?.toString();
            }
          }
        }
        latestPunchOutType = todayLatestPunchOutType;

        if (!hasSessionToday) {
          await _storage.delete(key: 'lastPunchOutType');
        }
      }

      debugPrint(
        'AttendanceManager tick: [bg=$isBackground] isInside=$isInside, isOutside=$isOutside, hasActive=${activeSession != null}, hasPhoto=$activePhotoFound, lastPunchOut=$latestPunchOutType',
      );

      if (activeSession != null) {
        unawaited(setPunchedInState(true, punchInTime: activeSession['punchIn']?.toString()));
      } else {
        unawaited(setPunchedInState(false));
      }

      // ── 5. AUTO PUNCH OUT EVALUATION ──────────────────────────────────────
      if (activeSession != null) {
        _consecutiveInsideTicks = 0;

        // Drivers travel outside the branch on delivery routes: record live route pings
        // and exempt them from branch geofence auto punch-out while on duty.
        if (isDriver) {
          _consecutiveOutsideTicks = 0;
          _firstOutsideDetectedAt = null;
          unawaited(DriverRouteTracker.instance.startTrackingIfDriver());
          unawaited(DriverRouteTracker.instance.pingFromPositionIfDriver(position));
          return;
        }

        if (isOutside) {
          _firstOutsideDetectedAt ??= now;
          _consecutiveOutsideTicks++;
          final outsideSecs = now.difference(_firstOutsideDetectedAt!).inSeconds;
          debugPrint(
            'AttendanceManager: Outside tick $_consecutiveOutsideTicks/3 (${outsideSecs}s continuous, accuracy: ${position.accuracy.toStringAsFixed(1)}m, dist: ${geo.distance?.toStringAsFixed(1)}m)',
          );

          const int requiredTicks = 3;
          const int minContinuousOutsideSecs = 120;
          if (_consecutiveOutsideTicks >= requiredTicks &&
              outsideSecs >= minContinuousOutsideSecs) {
            // Check minimum active session duration: do not auto punch-out a session that started < 2 minutes ago
            // unless user is verified far away (> 500m)
            final punchInStr = activeSession['punchIn']?.toString() ?? '';
            final punchInTime = DateTime.tryParse(punchInStr)?.toLocal() ?? now;
            final durationSecs = now.difference(punchInTime).inSeconds;

            if (durationSecs < 120 && (geo.distance ?? 0) < 500.0) {
              debugPrint('AttendanceManager: Session started recently ($durationSecs s ago). Holding auto punch-out.');
              return;
            }

            // Check action cooldown (at least 90 seconds since last punch action)
            if (_lastActionTime != null &&
                now.difference(_lastActionTime!).inSeconds < 90) {
              debugPrint('AttendanceManager: Auto punch-out debounced (action cooldown).');
              return;
            }

            // Fresh high-accuracy GPS re-verification before committing punch-out
            final verifyGeo = await GeofenceUtil.checkLocationAndGeofence(
              forceRefresh: true,
              highAccuracyOnly: true,
            );
            if (verifyGeo.isInside) {
              debugPrint(
                'AttendanceManager: High-accuracy re-verify showed user INSIDE branch — aborting auto punch-out.',
              );
              _consecutiveOutsideTicks = 0;
              _firstOutsideDetectedAt = null;
              _consecutiveInsideTicks = 1;
              return;
            }
            if (verifyGeo.hasError || !verifyGeo.isOutside) {
              debugPrint(
                'AttendanceManager: High-accuracy re-verify inconclusive (acc=${verifyGeo.accuracy?.toStringAsFixed(1)}m) — holding auto punch-out.',
              );
              return;
            }

            // Punch out
            activeSession['punchOut'] = now.toUtc().toIso8601String();
            activeSession['status'] = 'closed';
            activeSession['durationSeconds'] = durationSecs > 0 ? durationSecs : 0;
            activeSession['punchOutType'] = 'auto';

            final patchUrl = '${ApiService.baseUrl}/attendance/$docId';
            final patchRes = await http.patch(
              Uri.parse(patchUrl),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'activities': rawActivities}),
            );

            if (patchRes.statusCode == 200) {
              debugPrint('AttendanceManager: Auto punch-out SUCCESS!');
              _lastActionTime = now;
              _consecutiveOutsideTicks = 0;
              _firstOutsideDetectedAt = null;
              _consecutiveInsideTicks = 0;
              await _storage.write(key: 'lastPunchOutType', value: 'auto');
              unawaited(setPunchedInState(false));

              await _showLocalNotification(
                id: 991,
                title: '🏢 Auto Punched Out',
                body: 'You left the branch area. Your work session has been automatically punched out.',
                payload: 'profile',
              );

              if (!isBackground) {
                instance._updateController.add({
                  'type': 'auto_punch_out',
                  'docId': docId,
                  'timestamp': now.toIso8601String(),
                });
              }
            } else {
              debugPrint('AttendanceManager: Auto punch-out failed on server (${patchRes.statusCode}): ${patchRes.body}');
            }
          }
        } else {
          // Inside branch or in hysteresis buffer zone
          if (_consecutiveOutsideTicks > 0) {
            debugPrint('AttendanceManager: User confirmed inside/buffer zone. Resetting outside ticks.');
          }
          _consecutiveOutsideTicks = 0;
          _firstOutsideDetectedAt = null;
        }
      }

      // ── 6. AUTO PUNCH IN EVALUATION ───────────────────────────────────────
      else {
        _consecutiveOutsideTicks = 0;
        _firstOutsideDetectedAt = null;
        // User rule: First attendance of the day MUST be manual with a selfie.
        // Auto punch-in only proceeds IF today already has a session that ended via AUTO punch-out.
        final shouldAutoPunchIn = docId != null &&
            hasSessionToday &&
            latestPunchOutType == 'auto';

        if (shouldAutoPunchIn && isInside) {
          _consecutiveInsideTicks++;
          debugPrint('AttendanceManager: Inside tick $_consecutiveInsideTicks/2 for auto punch-in.');

          // Cooldown check: at least 90 seconds between punch actions
          if (_lastActionTime != null &&
              now.difference(_lastActionTime!).inSeconds < 90) {
            debugPrint('AttendanceManager: Auto punch-in debounced (action cooldown).');
            return;
          }

          // Require at least 2 consecutive inside ticks to confirm stable arrival
          if (_consecutiveInsideTicks >= 2) {
            _lastActionTime = now;
            _consecutiveInsideTicks = 0;
            _consecutiveOutsideTicks = 0;

            final newActivity = {
              'type': 'session',
              'punchIn': now.toUtc().toIso8601String(),
              'status': 'active',
              'capturedImage': null,
              'punchInType': 'auto',
              'latitude': position.latitude,
              'longitude': position.longitude,
            };

            final updatedActivities = List<dynamic>.from(rawActivities)..add(newActivity);
            final patchUrl = '${ApiService.baseUrl}/attendance/$docId';
            final Map<String, dynamic> patchBody = {
              'activities': updatedActivities,
            };
            final geoBranchId = geo.branchId?.trim() ?? '';
            final geoBranchName = geo.branchName?.trim() ?? '';
            if (geoBranchId.isNotEmpty) {
              patchBody['loginBranch'] = geoBranchId;
            }
            final patchRes = await http.patch(
              Uri.parse(patchUrl),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(patchBody),
            );

            if (patchRes.statusCode == 200) {
              debugPrint('AttendanceManager: Auto punch-in SUCCESS (patched)!');
              _lastActionTime = now;
              await _storage.delete(key: 'lastPunchOutType');
              if (geoBranchId.isNotEmpty) {
                final prevBranchId = (await _storage.read(key: 'userBranchId'))?.trim() ?? '';
                await _storage.write(key: 'userBranchId', value: geoBranchId);
                if (geoBranchName.isNotEmpty) {
                  await _storage.write(key: 'userBranchName', value: geoBranchName);
                  await _storage.write(key: 'branchName', value: geoBranchName);
                }
                try {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString('branchId', geoBranchId);
                  await prefs.setString('branch', geoBranchId);
                  if (geoBranchName.isNotEmpty) {
                    await prefs.setString('branchName', geoBranchName);
                    await prefs.setString('lastGpsBranchName', geoBranchName);
                  }
                } catch (_) {}
                if (prevBranchId.isNotEmpty && prevBranchId != geoBranchId) {
                  await _storage.delete(key: 'userKitchenId');
                  await _storage.delete(key: 'userKitchenName');
                  await _storage.write(key: 'userKitchenCategoryIds', value: '');
                }
              }
              unawaited(setPunchedInState(true, punchInTime: now.toIso8601String()));

              await _showLocalNotification(
                id: 992,
                title: '⚡ Auto Punched In',
                body: 'You arrived at the branch! Session started. Tap here to add your selfie.',
                payload: 'auto_punch_in',
              );

              if (!isBackground) {
                instance._updateController.add({
                  'type': 'auto_punch_in',
                  'docId': docId,
                  'timestamp': now.toIso8601String(),
                });
              }
            } else {
              debugPrint('AttendanceManager: Auto punch-in PATCH failed (${patchRes.statusCode}): ${patchRes.body}');
            }
          }
        } else {
          _consecutiveInsideTicks = 0;
        }
      }
    } catch (e) {
      debugPrint('AttendanceManager error: $e');
    } finally {
      _isExecuting = false;
    }
  }

  static Future<void> _showLocalNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      final notificationsPlugin = FlutterLocalNotificationsPlugin();

      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        'auto_attendance_channel',
        'Auto Attendance Alerts',
        description: 'Notifications for automatic punch-in and punch-out based on geofence',
        importance: Importance.max,
      );

      await notificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);

      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'auto_attendance_channel',
        'Auto Attendance Alerts',
        channelDescription: 'Notifications for automatic punch-in and punch-out based on geofence',
        importance: Importance.max,
        priority: Priority.high,
        ticker: 'Attendance Alert',
        icon: '@mipmap/launcher_icon',
      );

      const NotificationDetails platformDetails = NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );

      await notificationsPlugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: platformDetails,
        payload: payload,
      );
    } catch (e) {
      debugPrint('AttendanceManager notification error: $e');
    }
  }
}
