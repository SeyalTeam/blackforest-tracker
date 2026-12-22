import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login.dart';
import 'home.dart';
import 'notification_service.dart';
import 'background_service.dart';
import 'tracker_live_call_service.dart';
import 'tracker_realtime_service.dart';
import 'tracker_contact_book_page.dart';
import 'profile_page.dart';
import 'attendance_manager.dart';
import 'app_update_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService().init();
  await initializeService();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription? _notificationSubscription;
  bool? _isLoggedIn;
  bool _needsAttendanceLock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TrackerLiveCallService.instance.init(_navigatorKey);
    TrackerRealtimeService.instance.connect();

    _notificationSubscription = NotificationService().onNotificationClick.listen((payload) {
      if (payload != null && payload.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleNotificationClick(payload);
        });
      }
    });

    _checkInitialNotification();
    _checkLoginStatus();

    // Fallback safeguard: Never leave user on splash loading screen for more than 2.5s
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (mounted && _isLoggedIn == null) {
        setState(() {
          _isLoggedIn = false;
        });
      }
    });
  }

  Future<void> _checkInitialNotification() async {
    try {
      final details = await NotificationService()
          .flutterLocalNotificationsPlugin
          .getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp ?? false) {
        final payload = details?.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _handleNotificationClick(payload);
          });
        }
      }
    } catch (e) {
      debugPrint('main: error checking initial notification: $e');
    }
  }

  void _handleNotificationClick(String payload) {
    final trimmedPayload = payload.trim();
    if (trimmedPayload.isEmpty) return;

    final context = _navigatorKey.currentContext;
    if (context != null) {
      if (trimmedPayload == 'call_incoming' || trimmedPayload.startsWith('call_')) {
        if (TrackerLiveCallService.instance.callState != TrackerCallState.idle) {
          TrackerLiveCallService.instance.showIncomingCallScreen();
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const TrackerContactBookPage(
                initialTab: TrackerContactBookTab.allCalls,
              ),
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      TrackerRealtimeService.instance.connect();
      final navContext = _navigatorKey.currentContext;
      if (navContext != null) {
        AppUpdateService.instance.checkOnStartup(navContext);
      }
    }
  }

  Future<void> _checkLoginStatus() async {
    bool loggedIn = false;
    bool needsAttendanceLock = false;
    try {
      // 1. Instant check from SharedPreferences (avoids Android Keystore blocking/hanging on startup)
      final prefs = await SharedPreferences.getInstance();
      final spVal = prefs.getString('isLoggedIn') ?? prefs.getBool('isLoggedIn')?.toString();
      if (spVal == 'true') {
        loggedIn = true;
      } else {
        // 2. Fallback check from FlutterSecureStorage with a safe 2-second timeout
        const storage = FlutterSecureStorage();
        final secVal = await storage.read(key: 'isLoggedIn').timeout(
          const Duration(seconds: 2),
          onTimeout: () => null,
        );
        loggedIn = secVal == 'true';
      }

      if (loggedIn) {
        final role = prefs.getString('userRole') ?? '';
        if (AttendanceManager.isAttendanceMandatoryRole(role)) {
          final isPunched = AttendanceManager.isPunchedInFromPrefs(prefs);
          if (!isPunched) {
            needsAttendanceLock = true;
          }
        }
      }
    } catch (e) {
      debugPrint('main: _checkLoginStatus error: $e');
      loggedIn = false;
    }

    if (mounted) {
      setState(() {
        _isLoggedIn = loggedIn;
        _needsAttendanceLock = needsAttendanceLock;
      });
      if (loggedIn) {
        TrackerRealtimeService.instance.connect();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navContext = _navigatorKey.currentContext;
        if (navContext != null) {
          AppUpdateService.instance.checkOnStartup(navContext);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoggedIn == null) {
      return MaterialApp(
        navigatorKey: _navigatorKey,
        debugShowCheckedModeBanner: false,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Tracker App',
      theme: ThemeData(primarySwatch: Colors.blue, useMaterial3: true),
      home: _isLoggedIn != true
          ? const LoginPage()
          : (_needsAttendanceLock
              ? const ProfilePage(isLockedForAttendance: true)
              : const HomeScreen()),
    );
  }
}
