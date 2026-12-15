import 'dart:convert';
import 'package:flutter/material.dart';
import 'dart:io';
import 'app_http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'api_service.dart';
import 'home.dart';
import 'geofence_util.dart';
import 'tracker_realtime_service.dart';
import 'profile_page.dart';
import 'attendance_manager.dart';
import 'attendance_flow_pages.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _branchController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _privateIp;
  bool _isIpAuthorized = true; // Default to true until check completes
  List<String> _dynamicAllowedRanges = [];

  static const List<String> _allowedIpRanges = [
    '157.51.21.130-157.51.21.250',
    '157.51.32.24-157.51.32.78',
  ];

  @override
  void initState() {
    super.initState();
    _initializeAuth();
  }

  Future<void> _initializeAuth() async {
    _fetchDynamicRanges();
    _fetchIp();
    _prewarmLocationAndSettings();
  }

  Future<void> _prewarmLocationAndSettings() async {
    try {
      // Request location permission upfront as soon as the login screen appears
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      // Preload branch settings in memory in background
      GeofenceUtil.preloadSettings();
    } catch (e) {
      debugPrint('Prewarm location/settings error: $e');
    }
  }

  Future<void> _fetchDynamicRanges() async {
    try {
      final res = await http.get(
        Uri.parse('${ApiService.baseUrl}/branches?limit=1000&depth=0'),
        headers: {
          'Accept': 'application/json',
          'x-app-key': 'bf_tracker_4b5c6d7e8f9a0b1c',
          'x-app-secret': 'bf_tracker_4b5c6d7e8f9a0b1c',
        },
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final docs = data['docs'] as List?;
        if (docs != null) {
          final ranges = docs
              .map((d) => d['ipAddress']?.toString().trim() ?? '')
              .where((ip) => ip.isNotEmpty)
              .toList();
          if (mounted) {
            setState(() {
              _dynamicAllowedRanges = ranges;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Failed to fetch dynamic ranges: $e');
    }
  }

  int _ipToLong(String ip) {
    try {
      List<int> parts = ip.split('.').map(int.parse).toList();
      return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3];
    } catch (e) {
      return 0;
    }
  }

  bool _checkIpInRange(String ip, String range) {
    if (!range.contains('-')) return ip == range.trim();

    List<String> parts = range.split('-').map((e) => e.trim()).toList();
    if (parts.length != 2) return false;

    int ipLong = _ipToLong(ip);
    int startLong = _ipToLong(parts[0]);
    int endLong = _ipToLong(parts[1]);

    if (ipLong == 0 || startLong == 0 || endLong == 0) return false;

    return ipLong >= startLong && ipLong <= endLong;
  }

  bool _isPrivateIpAuthorized(String? private) {
    final allRanges = [..._allowedIpRanges, ..._dynamicAllowedRanges];
    for (final range in allRanges) {
      if (private != null && _checkIpInRange(private, range)) return true;
    }
    return false;
  }

  Future<void> _fetchIp() async {
    String? private;

    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      ).timeout(const Duration(seconds: 3));

      if (interfaces.isNotEmpty) {
        // Find the best local IP (prioritize common LAN ranges)
        for (var interface in interfaces) {
          for (var addr in interface.addresses) {
            final ip = addr.address;
            // Prioritize standard private ranges
            if (ip.startsWith('192.168.') ||
                ip.startsWith('10.') ||
                ip.startsWith('172.16.') ||
                ip.startsWith('192.0.')) {
              private = ip;
              break;
            }
            // Fallback to any non-loopback IPv4
            private ??= ip;
          }
          if (private != null) break;
        }
      }
    } catch (e) {
      debugPrint('Failed to fetch Private IP: $e');
    }

    if (mounted) {
      setState(() {
        _privateIp = private;
        _isIpAuthorized = _isPrivateIpAuthorized(private);
      });
    }
  }

  void _login() async {
    if (!_formKey.currentState!.validate()) return;

    // Check GPS service immediately before spinning loader / long network calls
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.location_off, color: Colors.white),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Location services are disabled. Please turn ON GPS.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            backgroundColor: Colors.red[800],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            duration: const Duration(seconds: 4),
          ),
        );
      }
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Location permission is required to verify branch attendance.'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Location permission is permanently denied. Please enable in App Settings.'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      // Fetch Private IP if available (with timeout)
      if (_privateIp == null) {
        await _fetchIp();
      }

      // Quick GPS capture - permission is verified, grab fast fix or last known position
      Position? loginPosition;
      try {
        loginPosition = await Geolocator.getLastKnownPosition();
        if (loginPosition == null) {
          loginPosition = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
            ),
          ).timeout(const Duration(seconds: 3));
        }
      } catch (_) {}

      final rawInput = _branchController.text.trim();
      final emailToUse = rawInput.contains('@') ? rawInput : '$rawInput@bf.com';

      final loginHeaders = <String, String>{
        'Content-Type': 'application/json',
        'x-private-ip': _privateIp ?? '',
        'x-app-secret': 'bf_tracker_4b5c6d7e8f9a0b1c',
        'x-app-key': 'bf_tracker_4b5c6d7e8f9a0b1c',
        if (loginPosition != null) 'x-latitude': loginPosition.latitude.toString(),
        if (loginPosition != null) 'x-longitude': loginPosition.longitude.toString(),
      };

      var res = await http.post(
        Uri.parse('${ApiService.baseUrl}/users/login'),
        headers: loginHeaders,
        body: jsonEncode({
          'email': emailToUse,
          'password': _passwordController.text,
          'privateIp': _privateIp,
          if (loginPosition != null) 'latitude': loginPosition.latitude,
          if (loginPosition != null) 'longitude': loginPosition.longitude,
        }),
      ).timeout(const Duration(seconds: 40));

      // Fallback: If @bf.com failed and input had no @, try sending rawInput directly as identifier
      if (res.statusCode != 200 && !rawInput.contains('@')) {
        try {
          final fallbackRes = await http.post(
            Uri.parse('${ApiService.baseUrl}/users/login'),
            headers: loginHeaders,
            body: jsonEncode({
              'email': rawInput,
              'password': _passwordController.text,
              'privateIp': _privateIp,
              if (loginPosition != null) 'latitude': loginPosition.latitude,
              if (loginPosition != null) 'longitude': loginPosition.longitude,
            }),
          ).timeout(const Duration(seconds: 40));
          if (fallbackRes.statusCode == 200) {
            res = fallbackRes;
          }
        } catch (_) {}
      }

      if (!mounted) return;

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final token = (data['token'] ?? '').toString();
        final user = data['user'] ?? {};

        const storage = FlutterSecureStorage();
        final prefs = await SharedPreferences.getInstance();

        // Immediately persist token so that all subsequent requests are authenticated
        if (token.isNotEmpty) {
          await storage.write(key: 'token', value: token);
          await prefs.setString('token', token);
          await prefs.setString('auth_token', token);
        }

        // FETCH FULL PROFILE to ensure nested fields like user.kitchen are populated
        Map<String, dynamic> fullUser = user;
        try {
          final profile = await ApiService.instance.fetchUserProfile(token: token);
          if (profile.isNotEmpty) fullUser = profile;
        } catch (e) {
          debugPrint('DEBUG: Failed to fetch full profile: $e');
        }

        final userRole = fullUser['role']?.toString().toLowerCase() ?? '';
        final rawAdditionalRoles = fullUser['additionalRoles'];
        final List<String> additionalRoles = rawAdditionalRoles is List
            ? rawAdditionalRoles
                .map((r) => r.toString().toLowerCase().trim())
                .where((r) => r.isNotEmpty)
                .toList()
            : [];
        final allRoles = <String>{if (userRole.isNotEmpty) userRole, ...additionalRoles};
        final userName = fullUser['name']?.toString() ?? '';
        final userId = (fullUser['id'] ?? fullUser['_id'])?.toString() ?? '';

        debugPrint(
          'DEBUG: Login attempt. Role: $userRole, Additional: $additionalRoles, Name: $userName, ID: $userId',
        );

        // Block factory, admin, and superadmin roles from logging into Tracker App (unless they also have an allowed secondary role)
        final isBlockedPrimary = userRole == 'factory' || userRole == 'admin' || userRole == 'superadmin';
        if (isBlockedPrimary && additionalRoles.isEmpty) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Access Denied: $userRole role is not permitted to access Tracker App.',
              ),
              backgroundColor: Colors.red,
            ),
          );
          return;
        }

        // Watcher and Account roles do not require branch geofence circle to login
        final isExemptFromGeofence = allRoles.contains('watcher') ||
            allRoles.contains('account') ||
            allRoles.contains('accountant');

        if (!isExemptFromGeofence) {
          if (!mounted) return;
          final geoResult = await GeofenceUtil.checkLocationAndGeofence(
            existingPosition: loginPosition,
          );
          if (!geoResult.isInside) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.location_off, color: Colors.white),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          geoResult.errorMessage ?? 'Not inside branch geofence. Login blocked.',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  backgroundColor: Colors.red[800],
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  duration: const Duration(seconds: 5),
                ),
              );
            }
            return; // Block login if not inside branch circle
          }
        }

        final bool hasKitchenFlag = fullUser['isKitchen'] is bool;
        final bool hasStockFlag = fullUser['isStock'] is bool;

        final bool isKitchen = hasKitchenFlag
            ? (fullUser['isKitchen'] as bool)
            : (allRoles.contains('kitchen') || allRoles.contains('chef'));
        final bool isStock = hasStockFlag
            ? (fullUser['isStock'] as bool)
            : (allRoles.any((r) => ['supervisor', 'manager', 'driver'].contains(r)) ||
                (allRoles.contains('chef') && !hasKitchenFlag));

        await storage.write(key: 'isLoggedIn', value: 'true');
        await prefs.setString('isLoggedIn', 'true');
        await storage.write(key: 'token', value: token);
        await prefs.setString('token', token);
        await prefs.setString('auth_token', token);
        await storage.write(key: 'userId', value: userId);
        await prefs.setString('userId', userId);
        await storage.write(key: 'userRole', value: userRole);
        await prefs.setString('userRole', userRole);
        await storage.write(key: 'userAdditionalRoles', value: additionalRoles.join(','));
        await prefs.setStringList('userAdditionalRoles', additionalRoles);
        await storage.write(key: 'userName', value: userName);
        await prefs.setString('userName', userName);
        await storage.write(key: 'userIsKitchen', value: isKitchen.toString());
        await prefs.setString('userIsKitchen', isKitchen.toString());
        await storage.write(key: 'userIsStock', value: isStock.toString());
        await prefs.setString('userIsStock', isStock.toString());

          // Extract manager_companies (for manager role)
          if (allRoles.contains('manager')) {
            final rawCompanies = fullUser['manager_companies'];
            final companyIds = <String>[];
            if (rawCompanies is List) {
              for (final c in rawCompanies) {
                final id = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
                if (id.isNotEmpty) companyIds.add(id);
              }
            }
            await storage.write(key: 'managerCompanyIds', value: companyIds.join(','));
            debugPrint('DEBUG: Manager company IDs stored: $companyIds');
          }

          // Extract Branch ID and Name for ALL roles (prefer lastLoginBranch from GPS/login context)
          final branchObj = fullUser['lastLoginBranch'] ?? fullUser['branch'];
          final kitchenBranches = fullUser['kitchenBranches'] as List?;
          var bId = (branchObj is Map ? (branchObj['id'] ?? branchObj['_id']) : branchObj)?.toString() ?? '';
          var bName = (branchObj is Map ? branchObj['name'] : null)?.toString() ?? '';
          
          if (bId.isEmpty && kitchenBranches != null && kitchenBranches.isNotEmpty) {
            final firstBranch = kitchenBranches.first;
            bId = (firstBranch is Map ? (firstBranch['id'] ?? firstBranch['_id']) : firstBranch)?.toString() ?? '';
            if (bName.isEmpty && firstBranch is Map && firstBranch['name'] != null) {
              bName = firstBranch['name'].toString();
            }
          }
          if (bId.isEmpty && fullUser['employee'] is Map) {
            final emp = fullUser['employee'];
            bId = (emp['branch'] is Map ? (emp['branch']['id'] ?? emp['branch']['_id']) : emp['branch'])?.toString() ?? '';
            if (bName.isEmpty && emp['branch'] is Map && emp['branch']['name'] != null) {
              bName = emp['branch']['name'].toString();
            }
          }

          if (bName.isEmpty) {
            bName = prefs.getString('branchName') ?? prefs.getString('lastGpsBranchName') ?? '';
          }

          await storage.write(key: 'userBranchId', value: bId);
          await storage.write(key: 'userBranchName', value: bName);
          await prefs.setString('userIsKitchen', isKitchen.toString());
          await prefs.setString('userIsStock', isStock.toString());
          if (bId.isNotEmpty) {
            await prefs.setString('branchId', bId);
            await prefs.setString('branch', bId);
          }
          if (bName.isNotEmpty) {
            await prefs.setString('branchName', bName);
          }

          // Auto-save branch printerIp if present, matching branch app logic
          String? branchPrinterIp;
          if (fullUser['branch'] is Map && fullUser['branch']['printerIp'] != null) {
            branchPrinterIp = fullUser['branch']['printerIp'].toString().trim();
          } else if (fullUser['employee'] is Map &&
              fullUser['employee']['branch'] is Map &&
              fullUser['employee']['branch']['printerIp'] != null) {
            branchPrinterIp = fullUser['employee']['branch']['printerIp'].toString().trim();
          }
          if (branchPrinterIp != null && branchPrinterIp.isNotEmpty) {
            await prefs.setString('printerIp', branchPrinterIp);
            await prefs.setString('printer_ip', branchPrinterIp);
          }

          if (fullUser['employee'] != null) {
            final emp = fullUser['employee'];
            final empDocId = (emp is Map ? (emp['id'] ?? emp['_id']) : emp)?.toString() ?? '';
            if (empDocId.isNotEmpty) {
              await storage.write(key: 'employeeDocId', value: empDocId);
              await prefs.setString('employee_id', empDocId);
              if (emp is Map && emp['name'] != null) {
                await prefs.setString('employee_name', emp['name'].toString());
              }
            }
          }
          

          if (isKitchen || allRoles.contains('chef')) {
            final kitchenObj = fullUser['kitchen'];

            // Extract Kitchen ID and Categories
            String kitchenId = '';
            String kitchenName = '';
            List<String> categories = [];

            if (kitchenObj is List && kitchenObj.isNotEmpty) {
              final firstK = kitchenObj.first;
              if (firstK is Map) {
                kitchenId =
                    (firstK['id'] ?? firstK['_id'])?.toString() ?? '';
                if (firstK['name'] != null) {
                  kitchenName = firstK['name'].toString();
                }
              } else if (firstK is String) {
                kitchenId = firstK;
              }
            } else if (kitchenObj is Map) {
              kitchenId =
                  (kitchenObj['id'] ?? kitchenObj['_id'])?.toString() ?? '';
              if (kitchenObj['name'] != null) {
                kitchenName = kitchenObj['name'].toString();
              }
            } else if (kitchenObj is String) {
              kitchenId = kitchenObj;
            }

            // Fallback: Check employee collection if still needed for legacy
            if (kitchenId.isEmpty && fullUser['employee'] is Map) {
              final emp = fullUser['employee'];
              final empK = emp['kitchen'];
              if (empK is Map) {
                kitchenId = (empK['id'] ?? empK['_id'])?.toString() ?? '';
                if (kitchenName.isEmpty && empK['name'] != null) {
                  kitchenName = empK['name'].toString();
                }
              } else if (empK is String) {
                kitchenId = empK;
              }
            }

            final userCats = fullUser['categories'] as List?;
            final List<String> categoryNames = [];
            if (userCats != null && userCats.isNotEmpty) {
              for (var c in userCats) {
                final cId = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
                final cName = (c is Map ? (c['name'] ?? c['title']) : null)?.toString() ?? '';
                if (cId.isNotEmpty && !categories.contains(cId)) {
                  categories.add(cId);
                }
                if (cName.isNotEmpty && !categoryNames.contains(cName)) {
                  categoryNames.add(cName);
                }
              }
            }

            if (kitchenName.isEmpty && kitchenId.isNotEmpty) {
              try {
                final kitchenDetails = await ApiService.instance.fetchKitchenDetails(kitchenId);
                if (kitchenDetails['name'] != null) {
                  kitchenName = kitchenDetails['name'].toString();
                }
              } catch (_) {}
            }

            debugPrint(
              'DEBUG: Extracted kitchenId: "$kitchenId", KitchenName: "$kitchenName", BranchId: "$bId", Categories: ${categories.length}',
            );

            await storage.write(key: 'userKitchenId', value: kitchenId);
            if (kitchenName.isNotEmpty) {
              await storage.write(key: 'userKitchenName', value: kitchenName);
            } else {
              await storage.delete(key: 'userKitchenName');
            }
            await storage.write(
              key: 'userKitchenCategoryIds',
              value: categories.join(','),
            );
            await storage.write(
              key: 'userKitchenCategoryNames',
              value: categoryNames.join(','),
            );
          }

          if (isStock || allRoles.contains('chef') || allRoles.contains('supervisor')) {
            // Extract Stock Order Categories
            final userStockCats = fullUser['stockCategories'] as List?;
            final List<String> stockCategoryIds = [];
            final List<String> stockCategoryNames = [];
            if (userStockCats != null && userStockCats.isNotEmpty) {
              for (var c in userStockCats) {
                final cId = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
                final cName = (c is Map ? (c['name'] ?? c['title']) : null)?.toString() ?? '';
                if (cId.isNotEmpty && !stockCategoryIds.contains(cId)) {
                  stockCategoryIds.add(cId);
                }
                if (cName.isNotEmpty && !stockCategoryNames.contains(cName)) {
                  stockCategoryNames.add(cName);
                }
              }
            }

            await storage.write(
              key: 'userStockCategoryIds',
              value: stockCategoryIds.join(','),
            );
            await storage.write(
              key: 'userStockCategoryNames',
              value: stockCategoryNames.join(','),
            );
          }

          if (!mounted) return;
          TrackerRealtimeService.instance.connect();

          final bool isMandatoryRole = AttendanceManager.isAttendanceMandatoryRole(userRole);
          final bool isPunchedIn = await AttendanceManager.instance.checkAttendanceStatus(prefs: prefs);

          if (!mounted) return;

          if (isMandatoryRole && !isPunchedIn) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (context) => const ProfilePage(isLockedForAttendance: true),
              ),
            );
          } else {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => const HomeScreen()),
            );
          }
        } else {
          // Login Failed - Improved error handling
          debugPrint('DEBUG: Login failed status ${res.statusCode}: ${res.body}');
          String errorMessage =
              'Login Failed: ${res.statusCode}. Check credentials.';
          try {
            final errorData = jsonDecode(res.body);
            if (errorData is Map) {
              if (errorData['errors'] != null &&
                  errorData['errors'] is List &&
                  (errorData['errors'] as List).isNotEmpty) {
                final firstErr = errorData['errors'][0];
                if (firstErr is Map && firstErr['message'] != null) {
                  errorMessage = firstErr['message'].toString();
                } else if (firstErr is String) {
                  errorMessage = firstErr;
                }
              } else if (errorData['message'] != null) {
                errorMessage = errorData['message'].toString();
              } else if (errorData['error'] != null) {
                errorMessage = errorData['error'].toString();
              }
            }
          } catch (e) {
            debugPrint('Error parsing login failure response: $e');
          }

          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(errorMessage)));
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Error: $e')));
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
  }

  @override
  void dispose() {
    _branchController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final borderRadius = BorderRadius.circular(14);
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(
        color: Colors.white.withValues(alpha: 0.72),
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: const TextStyle(
        color: Color(0xFFF472B6),
        fontWeight: FontWeight.w700,
      ),
      prefixIcon: Icon(
        prefixIcon,
        color: Colors.white.withValues(alpha: 0.78),
        size: 20,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.08),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(
          color: Colors.white.withValues(alpha: 0.18),
          width: 1.1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(
          color: AttendanceFlowTheme.pinkGlow,
          width: 1.6,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(
          color: Color(0xFFFF5A6E),
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(
          color: Color(0xFFFF5A6E),
          width: 1.6,
        ),
      ),
      errorStyle: const TextStyle(
        color: Color(0xFFFF8A98),
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgTop,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: AttendanceFlowTheme.pageGradient,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const IFoodzBrandTitle(fontSize: 38),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Text(
                          'TRACKER WORKSPACE',
                          style: TextStyle(
                            color: Color(0xFFFBCFE8),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 148,
                        child: Image.asset(
                          'assets/images/lady_chef_welcome.png',
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.restaurant_menu_rounded,
                            size: 80,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                        decoration: BoxDecoration(
                          color: AttendanceFlowTheme.cardDark.withValues(alpha: 0.90),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.48),
                            width: 1.3,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AttendanceFlowTheme.magenta.withValues(alpha: 0.22),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Employee Sign In',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sign in to start your shift & attendance',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.68),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 22),
                            TextFormField(
                              controller: _branchController,
                              textInputAction: TextInputAction.next,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              cursorColor: AttendanceFlowTheme.pinkGlow,
                              decoration: _buildInputDecoration(
                                label: 'Username',
                                prefixIcon: Icons.person_outline_rounded,
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter username';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!_isLoading) _login();
                              },
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              cursorColor: AttendanceFlowTheme.pinkGlow,
                              decoration: _buildInputDecoration(
                                label: 'Password',
                                prefixIcon: Icons.lock_outline_rounded,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: Colors.white.withValues(alpha: 0.65),
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter password';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 22),
                            GlowingPrimaryButton(
                              label: 'LOGIN',
                              icon: Icons.login_rounded,
                              isLoading: _isLoading,
                              enabled: !_isLoading,
                              onPressed: _login,
                            ),
                          ],
                        ),
                      ),
                      if (_privateIp != null) ...[
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _isIpAuthorized
                                  ? AttendanceFlowTheme.emerald.withValues(alpha: 0.45)
                                  : const Color(0xFFFF5A6E).withValues(alpha: 0.6),
                              width: 1.1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildIpRow(
                                Icons.lan_rounded,
                                'Private IP',
                                _privateIp!,
                                isAuthorized: _isIpAuthorized,
                              ),
                              if (!_isIpAuthorized)
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Unauthorized Network',
                                    style: TextStyle(
                                      color: Color(0xFFFF8A98),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIpRow(
    IconData icon,
    String label,
    String value, {
    bool? isAuthorized,
  }) {
    final statusColor = (isAuthorized != null && isAuthorized)
        ? const Color(0xFF4ADE80)
        : (isAuthorized != null && !isAuthorized)
        ? const Color(0xFFFF8A98)
        : Colors.white;

    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: Colors.white.withValues(alpha: 0.68),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.6),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  color: statusColor,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        if (isAuthorized != null)
          Icon(
            isAuthorized ? Icons.check_circle_rounded : Icons.error_rounded,
            size: 18,
            color: statusColor,
          ),
      ],
    );
  }
}
