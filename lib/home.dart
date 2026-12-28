import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:http_parser/http_parser.dart';
import 'login.dart';
import 'production_requests.dart';
import 'store_keeper_screens.dart';
import 'raw_material_instock_screen.dart';
import 'common_scaffold.dart';
import 'raw_material_billing.dart';
import 'raw_material_bill_list.dart';
import 'branch_list.dart';
import 'stock_ticket_list.dart';
import 'api_service.dart';
import 'stockorder_report.dart';
import 'review_list.dart';
import 'package:audioplayers/audioplayers.dart';
import 'notification_service.dart';
import 'kitchen_notifications_page.dart';
import 'kitchen_footer.dart';
import 'dart:convert';
import 'module_switcher_footer.dart';
import 'dealer_order.dart';
import 'stock_footer.dart';
import 'smooth_navigation.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'profile_page.dart';
import 'chat_page.dart';
import 'manager_dashboard.dart';
import 'manager_home.dart';
import 'watcher_home.dart';
import 'attendance_manager.dart';
import 'tracker_contact_book_page.dart';
import 'stock_invoice_helper.dart';
import 'supervisor_invoice_page.dart';
import 'tracker_realtime_service.dart';
import 'chef_category_management_screen.dart';
import 'chef_qr_printing_page.dart';
import 'chef_cleaning_audit_dialog.dart';
import 'chef_products_menu_page.dart';
import 'app_grid_settings.dart';
import 'accountant_cashdrawer_page.dart';
import 'attendance_flow_pages.dart';
import 'chef_targets_page.dart';
import 'daily_tasks_page.dart';
import 'rank_card_page.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static int activeStockTab = 2;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const int _kitchenPreparationTimerStartDelaySeconds = 60;
  static const int _kitchenPreparationEditWindowSeconds = 45;

  // final ApiService _api = ApiService(); // Singleton usage
  final _storage = const FlutterSecureStorage();
  int _stockCount = 0;
  int _branchCount = 0;
  int _reviewCount = 0;
  int _chatUnreadCount = 0;
  int _pendingProdRequestsCount = 0;
  int _chefTargetCount = 0;
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _branches = [];
  String _selectedDepartmentFilter = 'ALL';
  String _selectedBranch = 'ALL';
  List<dynamic> _recentOrders = [];
  bool _isLoading = true;
  String _userRole = '';
  List<String> _userAdditionalRoles = [];

  bool _hasRole(String target) {
    final normalizedTarget =
        target.trim().replaceAll(' ', '').replaceAll('_', '').toLowerCase();
    final normalizedPrimary =
        _userRole.trim().replaceAll(' ', '').replaceAll('_', '').toLowerCase();
    if (normalizedPrimary == normalizedTarget) return true;
    return _userAdditionalRoles.any(
      (r) =>
          r.trim().replaceAll(' ', '').replaceAll('_', '').toLowerCase() ==
          normalizedTarget,
    );
  }
  String _userName = '';
  String _userBranchName = '';
  bool _isKitchenEnabled = false;
  bool _isStockEnabled = false;
  bool _isAuditDialogShowing = false;
  DateTime? _lastAuditCheckTime;
  String _activeModule = 'STOCK'; // Default to STOCK
  bool _isFirstLoad = true;
  String _userBranchId = '';
  String _userKitchenId = '';
  String _userKitchenName = '';
  List<String> _userKitchenCategoryIds = [];
  List<String> _userStockCategoryIds = [];
  List<dynamic> _kitchenOrders = [];
  DateTime? _selectedKitchenDate;
  final PageController _kitchenPageController = PageController();
  final ItemScrollController _kitchenItemScrollController =
      ItemScrollController();
  final ItemPositionsListener _kitchenItemPositionsListener =
      ItemPositionsListener.create();
  final ItemScrollController _kitchenCombinedItemScrollController =
      ItemScrollController();
  final ItemPositionsListener _kitchenCombinedItemPositionsListener =
      ItemPositionsListener.create();
  int _kitchenViewIndex = 0;
  DateTime _selectedDate = DateTime.now();
  Timer? _syncTimer;
  Timer? _kitchenClockTimer;
  StreamSubscription? _categoryUpdateSubscription;
  bool _isKitchenSyncInProgress = false;
  List<Map<String, dynamic>> _kitchenNotifications = [];
  final Set<String> _readNotificationIds = {};
  final Set<String> _suppressedNotificationItemKeys = {};
  final Set<String> _selectedKitchenItemKeys = {};
  final Map<String, String> _kitchenItemStartedAtByKey = {};
  final Map<String, String> _kitchenItemPreparedAtByKey = {};
  final Map<String, Map<String, dynamic>> _kitchenItemPrepApiByKey = {};
  final Set<String> _kitchenPreparationFetchInFlight = {};
  final Map<String, int> _kitchenPreparationAlertBucketByKey = {};
  final Map<String, DateTime> _kitchenPreparationAlertSnoozeUntilByKey = {};
  final Map<String, DateTime> _kitchenPreparationAlertLastShownAtByKey = {};
  final Set<String> _kitchenPreparationAlertSuppressedKeys = {};
  bool _isKitchenPreparationAlertDialogOpen = false;
  bool _isKitchenPreparationTimeDialogOpen = false;
  final Set<String> _kitchenPreviouslyActiveTableKeys = {};
  final Set<String> _kitchenCompletedTableKeys = {};
  final Map<String, DateTime> _kitchenTableSessionStartedAt = {};
  final Map<String, int> _suppressedItemCountByBucket = {};
  final _audioPlayer = AudioPlayer();
  String _userId = '';
  List<dynamic>? _cachedStockCategories;
  final Map<String, List<dynamic>> _cachedStockProductsByCategory = {};
  final Map<String, int> _stockOutOrderByProductId = {};
  int _stockOutOrderCounter = 0;
  final Set<String> _stockAlertingProductIds = {};
  int _stockTabSelected = 1; // 0 = Stock Add, 1 = Stock Live, 2 = Raw Material
  KitchenFooterTab _kitchenTabSelected = KitchenFooterTab.kot;
  String? _selectedStockAddCategoryId;
  String _selectedStockAddCategoryName = '';
  String? _selectedRawMaterialCategoryId;
  String _selectedRawMaterialCategoryName = '';

  // Carts mapping productId -> quantity
  final Map<String, double> _stockAddCart = {};
  final Map<String, double> _rawMaterialCart = {};

  List<dynamic>? _rawMaterialCategories;
  List<dynamic>? _rawMaterials;
  List<dynamic>? _rawMaterialDealers;
  String? _selectedRawMaterialDealerId;
  String? _cachedPlaceholderMediaId;
  String? _profilePhotoUrl;
  List<String> _managerCompanyIds = [];


  bool _isLoadingRawMaterial = false;
  bool _isLoadingStockAdd = false;
  bool _isSubmittingRMOrder = false;
  bool _isSubmittingStockOrder = false;
  String _rmSearchQuery = '';
  String _stockAddSearchQuery = '';

  final Map<String, Map<String, dynamic>> _kitchenProductCacheById = {};
  final Set<String> _kitchenProductHydrationInFlight = {};
  final Map<String, Map<String, dynamic>> _kitchenMediaCacheById = {};
  final Set<String> _kitchenMediaHydrationInFlight = {};
  final Set<String> _kitchenMissingImageDebugLogged = {};

  bool get _isStoreKeeper => _hasRole('storekeeper');

  bool get _isChef => _hasRole('chef');

  bool get _isManager => _hasRole('manager');

  bool get _isWatcher => _hasRole('watcher');

  bool get _isAccountant => _hasRole('account') || _hasRole('accountant');

  Widget _buildStoreKeeperListItem(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.grey[400],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHomeHeroBanner() {
    final canOpenTasks =
        AttendanceManager.isAttendanceMandatoryRole(_userRole);
    return IFoodzHomeHeroCard(
      userName: _userName,
      userRole: _userRole,
      branchName: _userBranchName,
      onTasksTap: canOpenTasks
          ? () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const DailyTasksPage(),
                ),
              );
            }
          : null,
      onReportTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const RankCardPage(),
          ),
        );
      },
    );
  }

  Widget _buildStoreKeeperGridItem(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return IFoodzGlassFeatureTile(
      title: title,
      icon: icon,
      color: color,
      onTap: onTap,
      badgeCount: badgeCount,
      iconSize: 22,
      fontSize: 13.5,
      maxLines: 2,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppGridSettings.init();
    AttendanceManager.instance.startForegroundWatcher();
    AttendanceManager.isPunchedInNotifier.addListener(_onAttendanceStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAttendanceGate();
    });
    _categoryUpdateSubscription = TrackerRealtimeService.instance.onCategoryUpdated.listen(_handleRealtimeCategoryUpdate);
    _initData();
    _startSyncTimer();
    _startKitchenClockTimer();
  }

  Future<void> _checkAttendanceGate() async {
    final prefs = await SharedPreferences.getInstance();
    final role = prefs.getString('userRole') ?? _userRole;
    if (AttendanceManager.isAttendanceMandatoryRole(role)) {
      final isPunched = await AttendanceManager.instance.checkAttendanceStatus(prefs: prefs);
      if (!isPunched && mounted) {
        _redirectToProfileGate();
      }
    }
  }

  void _onAttendanceStateChanged() {
    if (!mounted) return;
    if (AttendanceManager.isAttendanceMandatoryRole(_userRole) && !AttendanceManager.isPunchedIn) {
      _redirectToProfileGate();
    } else {
      unawaited(_fetchUserRole());
      setState(() {});
    }
  }

  void _redirectToProfileGate() {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Please punch in attendance first to access Home, Review, and Chat.'),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const ProfilePage(isLockedForAttendance: true)),
      (route) => false,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AttendanceManager.instance.stopForegroundWatcher();
    AttendanceManager.isPunchedInNotifier.removeListener(_onAttendanceStateChanged);
    _categoryUpdateSubscription?.cancel();
    _syncTimer?.cancel();
    _kitchenClockTimer?.cancel();
    _kitchenPageController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _syncTimer?.cancel();
      _kitchenClockTimer?.cancel();
      debugPrint('DEBUG: App paused/inactive -> Timers paused');
    } else if (state == AppLifecycleState.resumed) {
      debugPrint('DEBUG: App resumed -> Timers restarted');
      AttendanceManager.instance.checkNow();
      unawaited(_fetchUserRole());
      _startSyncTimer();
      _startKitchenClockTimer();
      if (_isKitchenEnabled) {
        _fetchKitchenOrders(showLoader: false);
        _syncLiveNotifications();
      }
    }
  }

  Future<void> _initData() async {
    await _fetchUserRole();
    if (_isKitchenEnabled) {
      await _loadKitchenRunningTableCycleState();
    }
    await _fetchDepartments();

    // Initial fetch for shared footer components
    await Future.wait([
      _fetchCounts(),
      _fetchReviewsCount(),
      _fetchChatUnreadCount(),
      if (_isChef) _fetchChefTargetCount(),
      if (_isStoreKeeper) _fetchPendingProductionRequestsCount(),
    ]);

    // Initial fetch based on module
    if (_activeModule == 'KITCHEN') {
      await Future.wait([_fetchKitchenOrders(), _syncLiveNotifications()]);
    }
    await _fetchBranches();
  }

  Future<void> _fetchBranches() async {
    try {
      final branches = await ApiService.instance.fetchBranches();
      if (mounted) {
        setState(() {
          _branches = branches.cast<Map<String, dynamic>>();
          _branches.sort(
            (a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''),
          );
        });
      }
    } catch (e) {
      debugPrint('Error fetching branches: $e');
    }
  }

  Future<void> _fetchUserRole() async {
    final values = await Future.wait([
      _storage.read(key: 'userRole'),
      _storage.read(key: 'userBranchId'),
      _storage.read(key: 'userKitchenId'),
      _storage.read(key: 'userKitchenCategoryIds'),
      _storage.read(key: 'userIsKitchen'),
      _storage.read(key: 'userIsStock'),
      _storage.read(key: 'userId'),
      _storage.read(key: 'user_id'),
      _storage.read(key: 'managerCompanyIds'),
      _storage.read(key: 'userStockCategoryIds'),
      _storage.read(key: 'userKitchenName'),
      _storage.read(key: 'userName'),
      _storage.read(key: 'branchName'),
      _storage.read(key: 'userAdditionalRoles'),
    ]);

    final role = values[0];
    final bId = values[1];
    final kId = values[2];
    final catIds = values[3];
    final isKit = values[4];
    final isStk = values[5];
    String uId = values[6] ?? values[7] ?? '';
    final managerCompaniesStr = values[8];
    final stockCatIds = values[9];
    final kName = values[10];
    String syncedName = (values[11] ?? '').trim();
    String syncedBranchName = (values[12] ?? '').trim();
    List<String> syncedAdditionalRoles = (values[13] ?? '')
        .split(',')
        .map((r) => r.trim().toLowerCase())
        .where((r) => r.isNotEmpty)
        .toList();

    String syncedRole = role ?? '';
    String syncedIsKit = isKit ?? 'false';
    String syncedIsStk = isStk ?? 'false';
    String syncedBranchId = bId ?? '';
    String syncedKitchenId = kId ?? '';
    String syncedKitchenName = kName ?? '';
    List<String> syncedKitchenCategoryIds =
        catIds?.split(',').where((id) => id.isNotEmpty).toList() ?? [];
    List<String> syncedStockCategoryIds =
        stockCatIds?.split(',').where((id) => id.isNotEmpty).toList() ?? [];
    List<String> syncedManagerCompanyIds = managerCompaniesStr?.split(',').where((id) => id.isNotEmpty).toList() ?? [];

    // Immediately update local role state from cached storage to prevent UI flash
    if (mounted && syncedRole.isNotEmpty) {
      setState(() {
        _userRole = syncedRole.toLowerCase();
        _userAdditionalRoles = syncedAdditionalRoles;
        _userName = syncedName;
        _userBranchName = syncedBranchName;
        _userKitchenName = syncedKitchenName;
        _isKitchenEnabled = syncedIsKit == 'true';
        _isStockEnabled = syncedIsStk == 'true';
        _managerCompanyIds = syncedManagerCompanyIds;
        if (_hasRole('chef')) {
          _stockTabSelected = 2;
          HomeScreen.activeStockTab = 2;
        }
      });
    }

    // Sync user profile and today's attendance branch to ensure branch & kitchen take effect immediately
    try {
      final profile = await ApiService.instance.fetchUserProfile();
      Map<String, dynamic>? todayAttDoc;
      try {
        final targetUId = (profile['id'] ?? profile['_id'])?.toString() ?? uId;
        todayAttDoc = await ApiService.instance.fetchTodayAttendanceDoc(
          userId: targetUId.isNotEmpty ? targetUId : null,
        );
      } catch (_) {}
      if (profile.isNotEmpty) {
        uId = (profile['id'] ?? profile['_id'])?.toString() ?? '';
        final profileRole = profile['role']?.toString().toLowerCase() ?? '';
        final rawAdditionalRoles = profile['additionalRoles'];
        final List<String> profileAdditionalRoles = rawAdditionalRoles is List
            ? rawAdditionalRoles
                .map((r) => r.toString().toLowerCase().trim())
                .where((r) => r.isNotEmpty)
                .toList()
            : [];
        final allProfileRoles = <String>{
          if (profileRole.isNotEmpty) profileRole,
          ...profileAdditionalRoles,
        };
        syncedAdditionalRoles = profileAdditionalRoles;
        await _storage.write(
          key: 'userAdditionalRoles',
          value: profileAdditionalRoles.join(','),
        );
        final profileName =
            (profile['name'] ?? profile['username'] ?? '').toString().trim();
        if (profileName.isNotEmpty) {
          syncedName = profileName;
          await _storage.write(key: 'userName', value: profileName);
        }
        final dynamic resolvedBranchObj =
            todayAttDoc?['loginBranch'] ??
            profile['lastLoginBranch'] ??
            profile['branch'] ??
            ((profile['kitchenBranches'] is List &&
                    (profile['kitchenBranches'] as List).isNotEmpty)
                ? (profile['kitchenBranches'] as List).first
                : null) ??
            (profile['employee'] is Map ? profile['employee']['branch'] : null);
        final String resolvedBranchId = (resolvedBranchObj is Map
                ? (resolvedBranchObj['id'] ?? resolvedBranchObj['_id'])
                : resolvedBranchObj)
            ?.toString()
            .trim() ?? '';
        final String resolvedBranchName =
            (resolvedBranchObj is Map ? resolvedBranchObj['name'] : null)
                ?.toString()
                .trim() ?? '';
        if (resolvedBranchId.isNotEmpty) {
          syncedBranchId = resolvedBranchId;
          await _storage.write(key: 'userBranchId', value: resolvedBranchId);
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('branchId', resolvedBranchId);
            await prefs.setString('branch', resolvedBranchId);
          } catch (_) {}
        }
        if (resolvedBranchName.isNotEmpty) {
          syncedBranchName = resolvedBranchName;
          await _storage.write(key: 'branchName', value: syncedBranchName);
          await _storage.write(key: 'userBranchName', value: syncedBranchName);
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('branchName', syncedBranchName);
          } catch (_) {}
        }
        final profileIsKitchen = profile['isKitchen'] is bool
            ? profile['isKitchen'] as bool
            : (profile['isKitchen'] == true || allProfileRoles.contains('kitchen'));
        final profileIsStock = profile['isStock'] is bool
            ? profile['isStock'] as bool
            : (profile['isStock'] == true ||
                allProfileRoles.contains('chef') ||
                allProfileRoles.contains('supervisor') ||
                allProfileRoles.contains('manager') ||
                allProfileRoles.contains('driver') ||
                allProfileRoles.contains('factory'));

        syncedRole = profileRole;
        syncedIsKit = profileIsKitchen.toString();
        syncedIsStk = profileIsStock.toString();

        await _storage.write(key: 'userId', value: uId);
        await _storage.write(key: 'userRole', value: profileRole);
        await _storage.write(key: 'userIsKitchen', value: profileIsKitchen.toString());
        await _storage.write(key: 'userIsStock', value: profileIsStock.toString());

        if (allProfileRoles.contains('manager')) {
          final rawCompanies = profile['manager_companies'];
          final companyIds = <String>[];
          if (rawCompanies is List) {
            for (final c in rawCompanies) {
              final id = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
              if (id.isNotEmpty) companyIds.add(id);
            }
          }
          await _storage.write(key: 'managerCompanyIds', value: companyIds.join(','));
          if (mounted) {
            setState(() {
              _managerCompanyIds = companyIds;
            });
          }
        }

        // Extract employee photo for app bar avatar
        final employeeData = profile['employee'];
        if (employeeData is Map) {
          final photo = employeeData['photo'];
          String? rawPhotoUrl;
          if (photo is Map) {
            rawPhotoUrl = photo['thumbnailURL']?.toString() ??
                photo['thumbnailUrl']?.toString() ??
                photo['url']?.toString();
          } else if (photo is String && photo.isNotEmpty) {
            rawPhotoUrl = photo;
          }
          if (rawPhotoUrl != null && rawPhotoUrl.isNotEmpty) {
            final resolved = rawPhotoUrl.startsWith('http')
                ? rawPhotoUrl
                : 'https://bfc.theblackforestcakes.com$rawPhotoUrl';
            if (mounted) {
              setState(() {
                _profilePhotoUrl = resolved;
              });
            }
            await _storage.write(key: 'userProfilePhoto', value: resolved);
          }
        }


        if (profileIsKitchen || profileRole == 'chef') {
          final kitchenObj = profile['kitchen'];
          String kitchenId = '';
          String kitchenName = '';
          List<String> categories = [];
          if (kitchenObj is List && kitchenObj.isNotEmpty) {
            final firstK = kitchenObj.first;
            if (firstK is Map) {
              kitchenId = (firstK['id'] ?? firstK['_id'])?.toString() ?? '';
              kitchenName = firstK['name']?.toString().trim() ?? '';
            } else if (firstK is String) {
              kitchenId = firstK;
            }
          } else if (kitchenObj is Map) {
            kitchenId = (kitchenObj['id'] ?? kitchenObj['_id'])?.toString() ?? '';
            kitchenName = kitchenObj['name']?.toString().trim() ?? '';
          } else if (kitchenObj is String) {
            kitchenId = kitchenObj;
          }

          if (kitchenId.isNotEmpty && syncedBranchId.isNotEmpty) {
            try {
              final kDetails = await ApiService.instance.fetchKitchenDetails(kitchenId);
              final bList = kDetails['branches'] as List?;
              final matchesBranch = bList != null && bList.isNotEmpty
                  ? bList.any((b) =>
                      (b is Map ? (b['id'] ?? b['_id']) : b)?.toString().trim() ==
                      syncedBranchId)
                  : true;
              if (!matchesBranch) {
                kitchenId = '';
                kitchenName = '';
              } else if (kitchenName.isEmpty) {
                kitchenName = kDetails['name']?.toString().trim() ?? '';
              }
            } catch (_) {}
          }

          final userCats = profile['categories'] as List?;
          if (kitchenId.isNotEmpty && userCats != null && userCats.isNotEmpty) {
            for (var c in userCats) {
              final cId = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
              if (cId.isNotEmpty && !categories.contains(cId)) {
                categories.add(cId);
              }
            }
          }

          syncedKitchenId = kitchenId;
          syncedKitchenName = kitchenName;
          syncedKitchenCategoryIds = categories;

          await _storage.write(key: 'userKitchenId', value: kitchenId);
          if (kitchenName.isNotEmpty) {
            await _storage.write(key: 'userKitchenName', value: kitchenName);
          } else {
            await _storage.delete(key: 'userKitchenName');
          }
          await _storage.write(key: 'userKitchenCategoryIds', value: categories.join(','));
        }

        if (profileIsStock || profileRole == 'chef' || profileRole == 'supervisor') {
          final userStockCats = profile['stockCategories'] as List?;
          List<String> stockCategories = [];
          if (userStockCats != null && userStockCats.isNotEmpty) {
            for (var c in userStockCats) {
              final cId = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString() ?? '';
              if (cId.isNotEmpty && !stockCategories.contains(cId)) {
                stockCategories.add(cId);
              }
            }
          }

          syncedStockCategoryIds = stockCategories;
          await _storage.write(key: 'userStockCategoryIds', value: stockCategories.join(','));
        }
      }
    } catch (e) {
      debugPrint('DEBUG: Live profile sync failed: $e');
    }

    // Fallback: If userId is missing (e.g. session from before update), fetch it
    if (uId.isEmpty) {
      try {
        final profile = await ApiService.instance.fetchUserProfile();
        uId = (profile['id'] ?? profile['_id'])?.toString() ?? '';
        if (uId.isNotEmpty) {
          await _storage.write(key: 'userId', value: uId);
        }
      } catch (e) {
        debugPrint('DEBUG: Fallback userId fetch failed: $e');
      }
    }

    // Fallback: If userStorekeeperCompanies is missing for a store keeper, fetch and save it
    final checkRole = syncedRole.isNotEmpty ? syncedRole : role;
    if (checkRole != null &&
        checkRole.trim().replaceAll(' ', '').replaceAll('_', '').toLowerCase() == 'storekeeper') {
      try {
        final skCompaniesStr = await _storage.read(key: 'userStorekeeperCompanies');
        if (skCompaniesStr == null) {
          final profile = await ApiService.instance.fetchUserProfile();
          final skCompanies = profile['storekeeper_companies'] as List?;
          if (skCompanies != null && skCompanies.isNotEmpty) {
            final ids = skCompanies
                .map((c) => (c is Map ? c['id'] : c)?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList();
            await _storage.write(key: 'userStorekeeperCompanies', value: ids.join(','));
          } else {
            await _storage.write(key: 'userStorekeeperCompanies', value: '');
          }
        }
      } catch (e) {
        debugPrint('DEBUG: Fallback storekeeper_companies fetch failed: $e');
      }
    }

    if (mounted) {
      setState(() {
        _userRole = syncedRole.isNotEmpty ? syncedRole.toLowerCase() : (role?.toLowerCase() ?? '');
        _userAdditionalRoles = syncedAdditionalRoles;
        if (syncedName.isNotEmpty) _userName = syncedName;
        if (syncedBranchName.isNotEmpty) _userBranchName = syncedBranchName;
        _userBranchId = syncedBranchId;
        _userKitchenId = syncedKitchenId;
        _userKitchenName = syncedKitchenName;
        _userId = uId;
        _userKitchenCategoryIds = syncedKitchenCategoryIds;
        _userStockCategoryIds = syncedStockCategoryIds;
        _isKitchenEnabled = syncedIsKit == 'true';
        _isStockEnabled = syncedIsStk == 'true';
        _selectedDepartmentFilter = 'ALL';
        if (_hasRole('chef')) {
          _stockTabSelected = 2;
          HomeScreen.activeStockTab = 2;
        }

        // Set default module ONLY ONCE during initial app load
        if (_isFirstLoad) {
          if (_isKitchenEnabled && _userRole == 'kitchen') {
            _activeModule = 'KITCHEN';
          } else if (_isStockEnabled) {
            _activeModule = 'STOCK';
          } else if (_isKitchenEnabled) {
            _activeModule = 'KITCHEN';
          }
          _isFirstLoad = false;
        }
      });
    }
  }

  void _handleRealtimeCategoryUpdate(Map<String, dynamic> data) async {
    final targetUserId = data['targetUserId']?.toString();
    if (targetUserId != null && targetUserId.isNotEmpty && targetUserId != _userId) {
      return; // Not targeted to this user
    }

    final action = data['action']?.toString();
    final claimedByName = data['claimedByChefName']?.toString() ?? 'Another Chef';
    final rawKitchenCats = data['kitchenCategoryIds'] as List?;
    final rawStockCats = data['stockCategoryIds'] as List?;

    List<String>? newKitchenCats;
    if (rawKitchenCats != null) {
      newKitchenCats = rawKitchenCats
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    List<String>? newStockCats;
    if (rawStockCats != null) {
      newStockCats = rawStockCats
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    if (newKitchenCats != null) {
      _userKitchenCategoryIds = newKitchenCats;
      await _storage.write(key: 'userKitchenCategoryIds', value: newKitchenCats.join(','));
    }

    if (newStockCats != null) {
      _userStockCategoryIds = newStockCats;
      await _storage.write(key: 'userStockCategoryIds', value: newStockCats.join(','));
    }

    if (!mounted) return;

    setState(() {});

    if (action == 'removed' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.info_outline, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text('A category was claimed by $claimedByName and removed from your list.'),
              ),
            ],
          ),
          backgroundColor: Colors.orange.shade900,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    } else if (action == 'assigned' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle_outline, color: Colors.white),
              SizedBox(width: 8),
              Expanded(child: Text('Your assigned categories have been updated.')),
            ],
          ),
          backgroundColor: Colors.teal.shade800,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }

    // Instantly refresh orders without loader so products of the old category disappear immediately
    if (_isKitchenEnabled) {
      _fetchKitchenOrders(showLoader: false);
    }
    if (_isStockEnabled) {
      _fetchCounts(forceRefresh: true);
    }
    _fetchReviewsCount();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();

    // 1. Sync counts and reviews for the shared footer (every 30 seconds)
    Timer.periodic(const Duration(seconds: 30), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _fetchCounts(forceRefresh: false);
      _fetchReviewsCount();
      if (_isStoreKeeper) _fetchPendingProductionRequestsCount();
      if (_isChef) _checkChefRandomTasks();
    });

    // 2. Sync notifications, kitchen orders, and unread chat (every 10 seconds)
    _syncTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _fetchChatUnreadCount();
      if (_isKitchenEnabled) {
        if (_isKitchenSyncInProgress) return;
        _isKitchenSyncInProgress = true;

        final List<Future> futures = [_syncLiveNotifications()];
        if (_activeModule == 'KITCHEN') {
          futures.add(_fetchKitchenOrders(showLoader: false));
        }

        Future.wait(futures).whenComplete(() {
          _isKitchenSyncInProgress = false;
        });
      }
    });
  }

  Future<void> _checkChefRandomTasks() async {
    if (!_isChef || _isAuditDialogShowing || !mounted) return;

    final now = DateTime.now();
    if (_lastAuditCheckTime != null && now.difference(_lastAuditCheckTime!).inSeconds < 25) {
      return;
    }
    _lastAuditCheckTime = now;

    try {
      final res = await ApiService.instance.fetchMyDailyTasks(activeModule: _activeModule);
      if (res['success'] != true || res['tasks'] is! List) return;

      final tasks = List<Map<String, dynamic>>.from(
        (res['tasks'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );

      final currentModule = (_activeModule ?? '').toUpperCase().trim();

      // 1. Check for manual / sudden inspection triggered from Dashboard Checking Menu
      try {
        final pendingRes = await ApiService.instance.fetchPendingAudit(
          userId: _userId.isNotEmpty ? _userId : null,
          branchId: _userBranchId.isNotEmpty ? _userBranchId : null,
          role: 'chef',
        );

        if (pendingRes['hasPendingAudit'] == true && pendingRes['audit'] is Map) {
          final auditMap = Map<String, dynamic>.from(pendingRes['audit'] as Map);
          final targetChefType = (auditMap['chefType']?.toString() ?? 'both').toLowerCase().trim();

          // Strict role & active module scoping:
          bool shouldShow = true;
          if (targetChefType == 'kitchen' && currentModule != 'KITCHEN') shouldShow = false;
          if (targetChefType == 'stock' && currentModule != 'STOCK') shouldShow = false;

          if (shouldShow && mounted && !_isAuditDialogShowing) {
            _isAuditDialogShowing = true;
            await ChefCleaningAuditDialog.show(
              context,
              task: {
                'id': auditMap['id'] ?? 'sudden_inspection',
                'title': auditMap['taskTitle'] ?? 'Mandatory Kitchen Cleaning Audit',
                'requiresPhoto': true,
              },
              chefType: currentModule == 'KITCHEN' ? 'kitchen' : (currentModule == 'STOCK' ? 'stock' : 'both'),
              branchId: _userBranchId,
              onCompleted: () {
                _isAuditDialogShowing = false;
                _fetchCounts(forceRefresh: true);
              },
            );
            _isAuditDialogShowing = false;
            return;
          }
        }
      } catch (pendingErr) {
        debugPrint('Error checking sudden inspection audit: $pendingErr');
      }

      for (final t in tasks) {
        final freq = (t['frequency']?.toString() ?? '').toLowerCase().trim();
        final requiresPhoto = t['requiresPhoto'] == true;
        final isCompleted = t['completed'] == true;
        final targetChefType = (t['chefType']?.toString() ?? 'both').toLowerCase().trim();

        // Strict role & active module scoping:
        // If the task is designated for kitchen cleaning, do NOT show it when the chef is actively managing stock.
        if (targetChefType == 'kitchen' && currentModule != 'KITCHEN') {
          continue;
        }
        if (targetChefType == 'stock' && currentModule != 'STOCK') {
          continue;
        }

        if (freq == 'random' && requiresPhoto) {
          bool isDue = false;

          final intervalVal = int.tryParse(t['randomIntervalValue']?.toString() ?? '') ?? 2;
          final intervalUnit = (t['randomIntervalUnit']?.toString() ?? 'hours').toLowerCase();
          final totalMinutes = intervalUnit == 'minutes' ? intervalVal : intervalVal * 60;

          final completedAtStr = t['completedAt']?.toString();
          if (completedAtStr == null || completedAtStr.isEmpty || !isCompleted) {
            isDue = true;
          } else {
            final completedAt = DateTime.tryParse(completedAtStr);
            if (completedAt != null) {
              final elapsedMinutes = now.difference(completedAt).inMinutes;
              final jitterFactor = 0.85 + (0.15 * ((t['id'].toString().hashCode.abs() % 100) / 100.0));
              final triggerThresholdMinutes = (totalMinutes * jitterFactor).round();

              if (elapsedMinutes >= triggerThresholdMinutes) {
                isDue = true;
              }
            }
          }

          if (isDue && mounted && !_isAuditDialogShowing) {
            _isAuditDialogShowing = true;
            await ChefCleaningAuditDialog.show(
              context,
              task: t,
              chefType: currentModule == 'KITCHEN' ? 'kitchen' : (currentModule == 'STOCK' ? 'stock' : 'both'),
              branchId: _userBranchId,
              onCompleted: () {
                _isAuditDialogShowing = false;
                _fetchCounts(forceRefresh: true);
              },
            );
            _isAuditDialogShowing = false;
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking chef random cleaning tasks: $e');
    }
  }

  void _startKitchenClockTimer() {
    _kitchenClockTimer?.cancel();
    _kitchenClockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || !_isKitchenEnabled) return;
      if (_activeModule == 'KITCHEN') {
        setState(() {});
      }
      // unawaited(_checkAndShowKitchenPreparationAlert());
    });
  }

  Future<void> _syncLiveNotifications() async {
    try {
      if (!_isKitchenEnabled) {
        debugPrint(
          'DEBUG: _syncLiveNotifications skipped - kitchen module not enabled',
        );
        return;
      }

      final bool isChefUser = _userRole == 'chef' || _isKitchenEnabled;
      if (isChefUser && _userKitchenCategoryIds.isEmpty) {
        if (_kitchenNotifications.isNotEmpty && mounted) {
          setState(() {
            _kitchenNotifications = [];
          });
        }
        return;
      }

      debugPrint(
        'DEBUG: _syncLiveNotifications running for role: $_userRole, user: $_userId, branch: $_userBranchId',
      );

      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      // Fetch pending/ordered billings
      final billings = await ApiService.instance.fetchBillings(
        status: null, // We'll filter in the backend manually or update service
        fromDate: todayStart,
        createdBy: null,
        branchId: _userBranchId.isNotEmpty ? _userBranchId : null,
        limit: 50,
      );

      // Update: Filter for pending/ordered status if not already done in service
      // But fetchBillings currently doesn't support list of statuses easily.
      // Let's rely on the fromDate and user filters for now.

      debugPrint('DEBUG: Found ${billings.length} billings to check');

      List<Map<String, dynamic>> readyItems = [];
      for (var bill in billings) {
        if (!_isKotTableOrder(bill)) continue;
        if (_isBillClosedForNotification(bill)) continue;
        final billId = (bill['id'] ?? bill['_id'])?.toString() ?? '';
        if (billId.isEmpty) continue;
        final tableObj = bill['table'] ?? bill['tableDetails'];

        final tableName =
            (tableObj is Map
                    ? (tableObj['name'] ?? tableObj['tableNumber'])
                    : tableObj)
                ?.toString() ??
            'N/A';
        final items = bill['items'] as List?;
        if (items == null) continue;
        final Map<String, int> suppressedUsedByBucket = {};

        for (var item in items) {
          // --- Category Filter Logic ---
          final product = item['product'];
          final category = product is Map ? product['category'] : null;
          final cId =
              (category is Map ? (category['id'] ?? category['_id']) : category)
                  ?.toString() ??
              '';

          // --- Category Filter Logic ---
          final bool matchesCategory =
              cId.isNotEmpty && _userKitchenCategoryIds.contains(cId);
          if (!matchesCategory) {
            continue; // Skip items not belonging to the Chef's assigned categories
          }
          // -----------------------------

          final itemKeys = _buildNotificationItemKeys(billId, item);
          if (itemKeys.any(_suppressedNotificationItemKeys.contains)) continue;

          final status = (item['status'] as String?)?.toLowerCase();
          if (_isHiddenKitchenNotificationItemStatus(status)) {
            _suppressedNotificationItemKeys.addAll(itemKeys);
            continue;
          }

          if (status == 'ordered' &&
              _shouldSuppressByPreparedCount(
                billId,
                item,
                suppressedUsedByBucket,
              )) {
            continue;
          }

          final productName =
              (item['name'] ??
                      (item['product'] is Map
                          ? item['product']['name']
                          : null) ??
                      'Item')
                  .toString();
          final quantity =
              item['quantity'] ??
              item['requiredQty'] ??
              item['sendingQty'] ??
              0;
          final String itemId = _buildNotificationItemKey(billId, item);

          if (_readNotificationIds.contains(itemId)) continue;

          if (status == 'ordered') {
            readyItems.add({
              'id': itemId,
              'itemKey': itemId,
              'billId': billId,
              'kotNumber': bill['kotNumber']?.toString() ?? 'N/A',
              'tableName': tableName,
              'productName': productName,
              'quantity': quantity,
              'status': status,
              'updatedAt': item['updatedAt'],
            });
          }
        }
      }

      bool hasNew = false;
      final existingIds = _kitchenNotifications
          .map((n) => n['id'] as String)
          .toSet();

      for (var n in readyItems) {
        if (!existingIds.contains(n['id'])) {
          hasNew = true;
          break;
        }
      }

      final newItems = readyItems
          .where((n) => !existingIds.contains(n['id']))
          .toList();
      debugPrint(
        'DEBUG: readyItems=${readyItems.length}, existing=${existingIds.length}, new=${newItems.length}',
      );

      if (hasNew) {
        try {
          await _audioPlayer.play(AssetSource('sounds/alert.wav'));
        } catch (e) {
          debugPrint('DEBUG: Failed to play alert sound: $e');
        }

        if (newItems.isNotEmpty) {
          final item = newItems.first;
          try {
            await NotificationService().showNotification(
              id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
              title: 'New Table Order - ${item['tableName']}',
              body: '${item['productName']} (${item['quantity']})',
            );
          } catch (e) {
            debugPrint('DEBUG: Failed to show local notification: $e');
          }
        }
      }

      if (mounted) {
        setState(() {
          _kitchenNotifications = readyItems;
        });
      }
    } catch (e) {
      debugPrint('Error syncing notifications: $e');
    }
  }

  bool _isKotTableOrder(dynamic bill) {
    if (bill is! Map) return false;

    // Must be table-based order
    final tableObj = bill['table'] ?? bill['tableDetails'];
    if (tableObj == null) return false;

    // Must have a valid KOT number
    final kotNumber = (bill['kotNumber'] ?? '').toString().trim();
    if (kotNumber.isEmpty || kotNumber.toLowerCase() == 'null') return false;

    // If type hints exist, block non-table/normal billing types.
    final typeHint = (bill['orderType'] ?? bill['type'] ?? bill['serviceType'])
        ?.toString()
        .toLowerCase();
    if (typeHint != null &&
        (typeHint.contains('normal') ||
            typeHint.contains('parcel') ||
            typeHint.contains('takeaway') ||
            typeHint.contains('delivery'))) {
      return false;
    }

    if (tableObj is Map) {
      final tableName = (tableObj['name'] ?? '').toString().trim();
      final tableNumber = (tableObj['tableNumber'] ?? '').toString().trim();
      if (tableName.isEmpty && tableNumber.isEmpty) return false;
    }

    return true;
  }

  bool _isHiddenKitchenNotificationItemStatus(String? status) {
    final s = (status ?? '').toLowerCase().trim();
    if (s.isEmpty) return false;
    // Notification stream should only alert for active ordered items.
    return s != 'ordered';
  }

  bool _isVisibleKitchenDashboardItemStatus(String? status) {
    final s = (status ?? '').toLowerCase().trim();
    if (s.isEmpty) return true;
    // Combined dashboard keeps prepared/served items visible until billing.
    return s == 'ordered' ||
        s == 'confirmed' ||
        s == 'prepared' ||
        s == 'served' ||
        s == 'delivered' ||
        s == 'cancelled' ||
        s == 'canceled';
  }

  String _resolveKitchenTwoGridTargetStatus() {
    return _userRole == 'supervisor' ? 'prepared' : 'ordered';
  }

  bool _isBillClosedForNotification(dynamic bill) {
    if (bill is! Map) return false;

    final status =
        (bill['status'] ?? bill['billingStatus'] ?? bill['orderStatus'] ?? '')
            .toString()
            .toLowerCase()
            .trim();

    const closedStatuses = {
      'completed',
      'closed',
      'cancelled',
      'paid',
      'delivered',
      'settled',
      'archived',
      'returned',
    };

    if (closedStatuses.contains(status)) return true;

    bool isTrue(dynamic v) => v == true || v.toString().toLowerCase() == 'true';

    if (isTrue(bill['isClosed']) ||
        isTrue(bill['closed']) ||
        isTrue(bill['isCompleted']) ||
        isTrue(bill['isCancelled']) ||
        isTrue(bill['isPaid'])) {
      return true;
    }

    bool hasValue(dynamic v) => v != null && v.toString().trim().isNotEmpty;

    if (hasValue(bill['closedAt']) ||
        hasValue(bill['completedAt']) ||
        hasValue(bill['cancelledAt']) ||
        hasValue(bill['paidAt'])) {
      return true;
    }

    return false;
  }

  String _buildNotificationItemKey(String billId, dynamic item) {
    return _buildNotificationItemKeys(billId, item).first;
  }

  String _buildKitchenSelectionKey(String billId, dynamic item) {
    if (item is! Map) return '${billId}_${item.hashCode}';

    final itemId = (item['id'] ?? item['_id'])?.toString().trim() ?? '';
    if (itemId.isNotEmpty) {
      return '${billId}_$itemId';
    }

    final product = item['product'];
    final productId = product is Map
        ? ((product['id'] ?? product['_id'])?.toString().trim() ?? '')
        : '';
    final name = (item['name'] ?? '').toString().trim().toLowerCase();
    final createdAt =
        (item['createdAt'] ??
                item['addedAt'] ??
                item['orderedAt'] ??
                item['updatedAt'] ??
                item['timestamp'] ??
                item['billingCreatedAt'] ??
                item['orderCreatedAt'])
            ?.toString()
            .trim() ??
        '';
    final qty =
        (item['quantity'] ?? item['requiredQty'] ?? item['sendingQty'] ?? '')
            .toString()
            .trim();

    return '${billId}_${productId}_${name}_${createdAt}_$qty';
  }

  Set<String> _buildNotificationItemKeys(String billId, dynamic item) {
    if (item is! Map) return {'${billId}_${item.hashCode}'};

    final keys = <String>{};

    final itemId = (item['id'] ?? item['_id'])?.toString().trim() ?? '';
    if (itemId.isNotEmpty) {
      keys.add('${billId}_$itemId');
    }

    final product = item['product'];
    String productId = '';
    if (product is Map) {
      productId = (product['id'] ?? product['_id'])?.toString().trim() ?? '';
    } else if (product != null) {
      productId = product.toString().trim();
    }

    final name = (item['name'] ?? '').toString().trim().toLowerCase();
    final createdAt =
        (item['createdAt'] ?? item['addedAt'] ?? item['orderedAt'])
            ?.toString()
            .trim();
    final updatedAt = (item['updatedAt'] ?? '').toString().trim();
    final qty =
        (item['quantity'] ?? item['requiredQty'] ?? item['sendingQty'] ?? '')
            .toString()
            .trim();

    keys.add('${billId}_${productId}_${name}_${createdAt ?? ''}_$qty');
    keys.add('${billId}_${productId}_${name}_$updatedAt');

    return keys;
  }

  String _buildSuppressionBucketKey(String billId, dynamic item) {
    if (item is! Map) return '${billId}_${item.hashCode}';

    final product = item['product'];
    String productId = '';
    if (product is Map) {
      productId = (product['id'] ?? product['_id'])?.toString().trim() ?? '';
    } else if (product != null) {
      productId = product.toString().trim();
    }

    final name = (item['name'] ?? '').toString().trim().toLowerCase();
    return '${billId}_${productId}_$name';
  }

  bool _shouldSuppressByPreparedCount(
    String billId,
    dynamic item,
    Map<String, int> usedByBucket,
  ) {
    final bucketKey = _buildSuppressionBucketKey(billId, item);
    final suppressLimit = _suppressedItemCountByBucket[bucketKey] ?? 0;
    if (suppressLimit <= 0) return false;

    final used = usedByBucket[bucketKey] ?? 0;
    if (used < suppressLimit) {
      usedByBucket[bucketKey] = used + 1;
      return true;
    }
    return false;
  }

  int? _extractKitchenIntMinutes(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      final cleaned = value.trim();
      if (cleaned.isEmpty) return null;
      return int.tryParse(cleaned);
    }
    return null;
  }

  void _mergeKitchenPreparationSnapshotIntoItem(
    Map<String, dynamic> item,
    Map<String, dynamic> snapshot,
  ) {
    const keys = [
      'orderedAt',
      'preparedAt',
      'preparedDurationMinutes',
      'currentPreparationMinutes',
      'preparingTime',
      'preparing_time',
      'preparationTime',
      'preparation_time',
      'status',
    ];

    for (final key in keys) {
      final value = snapshot[key];
      if (value == null) continue;
      item[key] = value;
    }
  }

  void _applyKitchenPreparationSnapshotToItem(
    Map<String, dynamic> item,
    String selectionKey,
  ) {
    final snapshot = _kitchenItemPrepApiByKey[selectionKey];
    if (snapshot != null) {
      _mergeKitchenPreparationSnapshotIntoItem(item, snapshot);
    }

    final cachedPreparedAt = _kitchenItemPreparedAtByKey[selectionKey];
    if (cachedPreparedAt != null && cachedPreparedAt.isNotEmpty) {
      item['preparedAt'] = cachedPreparedAt;
    }
  }

  Map<String, dynamic>? _buildKitchenPreparationSnapshotFromApi(
    Map<String, dynamic> payload,
  ) {
    final rawItem = payload['item'];
    if (rawItem is! Map) return null;

    return {
      'orderedAt': rawItem['orderedAt'],
      'preparedAt': rawItem['preparedAt'],
      'preparedDurationMinutes': rawItem['preparedDurationMinutes'],
      'currentPreparationMinutes': rawItem['currentPreparationMinutes'],
      'preparingTime': rawItem['preparingTime'],
      'preparing_time': rawItem['preparing_time'],
      'preparationTime': rawItem['preparationTime'],
      'preparation_time': rawItem['preparation_time'],
      'status': rawItem['status'],
    };
  }

  void _applyKitchenPreparationSnapshotToOrders(
    String selectionKey,
    Map<String, dynamic> snapshot,
  ) {
    for (final group in _kitchenOrders) {
      if (group is! Map<String, dynamic>) continue;
      final items = (group['items'] as List?) ?? const [];
      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final itemSelectionKey = item['selectionKey']?.toString();
        if (itemSelectionKey != selectionKey) continue;

        _mergeKitchenPreparationSnapshotIntoItem(item, snapshot);
        if ((snapshot['preparedAt']?.toString().trim().isNotEmpty ?? false)) {
          _kitchenItemPreparedAtByKey[selectionKey] = snapshot['preparedAt']
              .toString();
        }
        rawItem.addAll(item);
      }
    }
  }

  Future<void> _fetchKitchenPreparationDurations(
    List<Map<String, String>> requests,
  ) async {
    if (requests.isEmpty) return;

    final updatesBySelectionKey = <String, Map<String, dynamic>>{};

    await Future.wait(
      requests.map((request) async {
        final selectionKey = request['selectionKey'] ?? '';
        final billingId = request['billingId'] ?? '';
        final itemId = request['itemId'] ?? '';
        if (selectionKey.isEmpty || billingId.isEmpty || itemId.isEmpty) return;
        if (_kitchenPreparationFetchInFlight.contains(selectionKey)) return;

        _kitchenPreparationFetchInFlight.add(selectionKey);
        try {
          final payload = await ApiService.instance
              .fetchBillingItemPreparationTime(
                billingId: billingId,
                itemId: itemId,
              );
          if (payload == null) return;

          final snapshot = _buildKitchenPreparationSnapshotFromApi(payload);
          if (snapshot == null) return;
          updatesBySelectionKey[selectionKey] = snapshot;
        } catch (e) {
          debugPrint(
            'DEBUG: fetchBillingItemPreparationTime failed for $selectionKey: $e',
          );
        } finally {
          _kitchenPreparationFetchInFlight.remove(selectionKey);
        }
      }),
    );

    if (!mounted || updatesBySelectionKey.isEmpty) return;

    setState(() {
      updatesBySelectionKey.forEach((selectionKey, snapshot) {
        _kitchenItemPrepApiByKey[selectionKey] = snapshot;
        _applyKitchenPreparationSnapshotToOrders(selectionKey, snapshot);
      });
    });
  }

  void _removeKitchenItemLocally({
    required String billingId,
    required String selectionKey,
    String? itemId,
    String newStatus = 'prepared',
  }) {
    final updatedOrders = <dynamic>[];

    for (final group in _kitchenOrders) {
      if (group is! Map<String, dynamic>) {
        updatedOrders.add(group);
        continue;
      }

      final groupBillingId = (group['billingId'] ?? group['id'] ?? group['_id'])
          ?.toString()
          .trim();
      final rawItems = (group['items'] as List?) ?? const [];
      final updatedItems = <dynamic>[];

      for (final rawItem in rawItems) {
        if (rawItem is! Map) {
          updatedItems.add(rawItem);
          continue;
        }

        final itemMap = Map<String, dynamic>.from(rawItem);
        final rawItemId =
            (itemMap['id'] ?? itemMap['_id'])?.toString().trim() ?? '';
        final rawSelectionKey =
            itemMap['selectionKey']?.toString() ??
            _buildKitchenSelectionKey(
              (itemMap['billingId'] ?? groupBillingId ?? billingId).toString(),
              itemMap,
            );

        final sameBilling = (groupBillingId ?? billingId) == billingId;
        final sameItemById =
            itemId != null && itemId.isNotEmpty && rawItemId == itemId;
        final sameItemBySelection = rawSelectionKey == selectionKey;

        if (sameBilling && (sameItemById || sameItemBySelection)) {
          // Update status based on the action taken
          final nowIso = DateTime.now().toIso8601String();
          itemMap['status'] = newStatus;

          if (newStatus == 'prepared') {
            itemMap['preparedAt'] = nowIso;
            _kitchenItemPreparedAtByKey[rawSelectionKey] = nowIso;
          }

          itemMap['updatedAt'] = nowIso;
          final existingPreparedAt =
              _kitchenItemPreparedAtByKey[rawSelectionKey];
          final effectivePreparedAt =
              itemMap['preparedAt'] ??
              existingPreparedAt ??
              (newStatus == 'prepared' ? nowIso : null);

          // Ensure the itemMap itself has the timestamp so UI helpers find it
          itemMap['preparedAt'] = effectivePreparedAt;

          _kitchenItemPrepApiByKey[rawSelectionKey] = {
            'status': newStatus,
            'preparedAt': effectivePreparedAt,
            'orderedAt': itemMap['orderedAt'] ?? itemMap['itemStartedAt'],
            'preparedDurationMinutes': itemMap['preparedDurationMinutes'],
            'currentPreparationMinutes': null,
          };
        }

        updatedItems.add(itemMap);
      }

      final updatedGroup = Map<String, dynamic>.from(group);
      updatedGroup['items'] = updatedItems;
      updatedOrders.add(updatedGroup);
    }

    setState(() {
      _kitchenOrders = updatedOrders;
    });
    _updateKitchenRunningTableCycleState(
      updatedOrders.whereType<Map<String, dynamic>>().toList(),
    );
    _selectedKitchenItemKeys.remove(selectionKey);
    _kitchenPreparationAlertBucketByKey.remove(selectionKey);
    _kitchenPreparationAlertSnoozeUntilByKey.remove(selectionKey);
    _kitchenPreparationAlertLastShownAtByKey.remove(selectionKey);
    _kitchenPreparationAlertSuppressedKeys.remove(selectionKey);
  }

  void _markNotificationAsRead(String id) {
    setState(() {
      _readNotificationIds.add(id);
      _kitchenNotifications.removeWhere((n) => n['id'] == id);
    });
  }

  Widget _buildKitchenStockIcon() {
    if (!_isStockEnabled) return const SizedBox.shrink();
    return IconButton(
      icon: const Icon(Icons.analytics_outlined),
      tooltip: 'Stock Orders Dashboard',
      onPressed: () {
        setState(() => _activeModule = 'STOCK');
        _initData();
      },
    );
  }

  Widget _buildNotificationIcon() {
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.notifications_none),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => KitchenNotificationsPage(
                  notifications: List.from(_kitchenNotifications),
                  onMarkAsRead: (id) {
                    _markNotificationAsRead(id);
                  },
                  onRefresh: _syncLiveNotifications,
                ),
              ),
            );
          },
        ),
        if (_kitchenNotifications.isNotEmpty)
          Positioned(
            right: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(10),
              ),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                '${_kitchenNotifications.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _fetchKitchenOrders({bool showLoader = true}) async {
    debugPrint(
      'DEBUG: _fetchKitchenOrders called. Role: $_userRole, Branch: $_userBranchId, Kitchen: $_userKitchenId',
    );
    if (_userBranchId.isEmpty ||
        (!_isKitchenEnabled && _userKitchenId.isEmpty)) {
      debugPrint('DEBUG: Branch or Kitchen ID is empty. Stopping fetch.');
      if (mounted && showLoader) setState(() => _isLoading = false);
      return;
    }
    try {
      if (mounted && showLoader) setState(() => _isLoading = true);

      final bool isChefUser = _userRole == 'chef' || _isKitchenEnabled;
      if (isChefUser && _userKitchenCategoryIds.isEmpty) {
        debugPrint('DEBUG: Chef has no assigned categories. Showing zero kitchen orders.');
        if (mounted) {
          setState(() {
            _kitchenOrders = [];
            if (showLoader) _isLoading = false;
          });
        }
        return;
      }

      // Default dashboard should show today's live KOTs.
      // History mode (calendar selection) should show only the selected date.
      final DateTime targetDate = _selectedKitchenDate ?? DateTime.now();

      final orders = await ApiService.instance.fetchKitchenKOTs(
        branchId: _userBranchId,
        kitchenId: _userKitchenId,
        fromDate: targetDate,
        toDate: targetDate,
      );
      debugPrint('DEBUG: fetchKitchenKOTs returned ${orders.length} billings');

      // Group and Filter by Kitchen Categories
      final List<Map<String, dynamic>> groupedOrders = [];
      final validKitchenSelectionKeys = <String>{};
      final prepDurationRequests = <Map<String, String>>[];
      final prepDurationRequestKeys = <String>{};
      final missingKitchenProductIds = <String>{};
      final missingKitchenMediaIds = <String>{};
      for (var billing in orders) {
        final bId = (billing['id'] ?? billing['_id'])?.toString();
        final isTargetOrder = bId == '6986e2f542fe15984da62652';

        if (isTargetOrder) {
          debugPrint('DEBUG: Found target order $bId. Checking items...');
        }

        final items = (billing['items'] as List?) ?? [];
        final List<dynamic> tableItems = [];

        for (var item in items) {
          final status =
              (item['status'] as String?)?.toLowerCase() ?? 'ordered';
          if (isTargetOrder) {
            debugPrint(
              'DEBUG: Item in target order: ${item['name']}, status: $status',
            );
          }

          if (!_isVisibleKitchenDashboardItemStatus(status)) {
            final billKey = (bId ?? '').isNotEmpty ? (bId ?? '') : 'unknown';
            _suppressedNotificationItemKeys.addAll(
              _buildNotificationItemKeys(billKey, item),
            );
            continue;
          }

          final rawProduct = item['product'];
          Map<String, dynamic>? productMap;
          String productId = '';

          if (rawProduct is Map) {
            productMap = Map<String, dynamic>.from(rawProduct);
            productId =
                (productMap['id'] ?? productMap['_id'])?.toString().trim() ??
                '';
          } else if (rawProduct != null) {
            productId = rawProduct.toString().trim();
          }

          final fallbackProductDetails =
              item['productDetails'] ??
              item['productData'] ??
              item['productInfo'];
          if (productMap == null && fallbackProductDetails is Map) {
            productMap = Map<String, dynamic>.from(fallbackProductDetails);
            productId = productId.isNotEmpty
                ? productId
                : ((productMap['id'] ?? productMap['_id'])?.toString().trim() ??
                      '');
          }

          if (productMap == null && productId.isNotEmpty) {
            final cachedProduct = _kitchenProductCacheById[productId];
            if (cachedProduct != null) {
              productMap = cachedProduct;
            } else {
              missingKitchenProductIds.add(productId);
            }
          }

          if (productMap != null) {
            _collectKitchenMediaIds(productMap, missingKitchenMediaIds);
          }
          _collectKitchenMediaIds(item['image'], missingKitchenMediaIds);
          _collectKitchenMediaIds(item['thumbnail'], missingKitchenMediaIds);
          _collectKitchenMediaIds(item['thumbnailURL'], missingKitchenMediaIds);
          _collectKitchenMediaIds(item['productImage'], missingKitchenMediaIds);
          _collectKitchenMediaIds(item['imageUrl'], missingKitchenMediaIds);

          String cId = '';
          final category = productMap?['category'] ?? item['category'];
          if (category is Map) {
            cId = (category['id'] ?? category['_id'])?.toString().trim() ?? '';
          } else if (category is String) {
            cId = category.trim();
          }

          if (isTargetOrder) {
            debugPrint(
              'DEBUG: Item ${item['name']} cId: $cId, KitchenCats: $_userKitchenCategoryIds',
            );
          }

          final bool matchesCategory =
              cId.isNotEmpty && _userKitchenCategoryIds.contains(cId);
          if (!matchesCategory) {
            continue;
          }

          final flatItem = Map<String, dynamic>.from(item as Map);
          if (productMap != null) {
            flatItem['product'] = productMap;
          }
          if (productId.isNotEmpty) {
            flatItem['productId'] = productId;
          }
          if ((flatItem['name'] == null ||
                  flatItem['name'].toString().trim().isEmpty) &&
              productMap != null &&
              productMap['name'] != null) {
            flatItem['name'] = productMap['name'];
          }
          flatItem['billingId'] = bId;
          final selectionKey = _buildKitchenSelectionKey(
            (bId ?? '').isNotEmpty ? (bId ?? '') : 'unknown',
            flatItem,
          );
          final initialFallbackStartedAt =
              billing['createdAt'] ?? billing['updatedAt'];
          final fallbackStartedAtString =
              (initialFallbackStartedAt?.toString().trim().isNotEmpty ?? false)
              ? initialFallbackStartedAt.toString().trim()
              : '';
          final parsedStartedAt = _parseKitchenOrderStartedAt(
            flatItem,
            allowBillingFallback: false,
          );
          final existingStartedAt = _tryParseKitchenDateTime(
            _kitchenItemStartedAtByKey[selectionKey],
          );
          final fallbackStartedAt = _tryParseKitchenDateTime(
            fallbackStartedAtString,
          );
          DateTime? resolvedStartedAt = parsedStartedAt;
          resolvedStartedAt ??= existingStartedAt;
          resolvedStartedAt ??= fallbackStartedAt;
          final itemStartedAt = resolvedStartedAt?.toIso8601String() ?? '';
          flatItem['selectionKey'] = selectionKey;
          flatItem['itemStartedAt'] = itemStartedAt;
          _kitchenItemStartedAtByKey[selectionKey] = itemStartedAt;
          _applyKitchenPreparationSnapshotToItem(flatItem, selectionKey);
          final itemStatus =
              (flatItem['status'] as String?)?.toLowerCase().trim() ??
              'ordered';
          if (itemStatus == 'prepared') {
            final cachedPreparedAt = _kitchenItemPreparedAtByKey[selectionKey];
            final parsedPreparedAt = _parseKitchenOrderPreparedAt(
              flatItem,
            )?.toIso8601String();
            final statusUpdatedAt = _tryParseKitchenDateTime(
              flatItem['statusUpdatedAt'],
            )?.toIso8601String();
            final updatedAt = _tryParseKitchenDateTime(
              flatItem['updatedAt'],
            )?.toIso8601String();
            final resolvedPreparedAt =
                cachedPreparedAt ??
                parsedPreparedAt ??
                statusUpdatedAt ??
                updatedAt;
            if (resolvedPreparedAt != null && resolvedPreparedAt.isNotEmpty) {
              flatItem['preparedAt'] = resolvedPreparedAt;
              _kitchenItemPreparedAtByKey[selectionKey] = resolvedPreparedAt;
            }

            final preparedDuration = _extractKitchenIntMinutes(
              flatItem['preparedDurationMinutes'],
            );
            final itemId =
                (flatItem['id'] ?? flatItem['_id'])?.toString().trim() ?? '';
            final billId = (bId ?? '').toString().trim();
            final requestKey = '${selectionKey}_${billId}_$itemId';
            if (preparedDuration == null &&
                itemId.isNotEmpty &&
                billId.isNotEmpty &&
                !prepDurationRequestKeys.contains(requestKey) &&
                !_kitchenPreparationFetchInFlight.contains(selectionKey)) {
              prepDurationRequestKeys.add(requestKey);
              prepDurationRequests.add({
                'selectionKey': selectionKey,
                'billingId': billId,
                'itemId': itemId,
              });
            }
          } else {
            _kitchenItemPreparedAtByKey.remove(selectionKey);
          }
          validKitchenSelectionKeys.add(
            flatItem['selectionKey']?.toString() ?? '',
          );
          tableItems.add(flatItem);
        }

        if (tableItems.isNotEmpty) {
          final tableData = billing['tableDetails'];
          final tableNum =
              (tableData is Map ? tableData['tableNumber'] : tableData)
                  ?.toString() ??
              'N/A';

          final billingId = billing['id'] ?? billing['_id'];

          // Attach tableNum and billingId to each item for interaction
          for (var item in tableItems) {
            item['tableNumber'] = tableNum;
            item['billingId'] = billingId;
            item['billingCreatedAt'] = billing['createdAt'];
            item['orderCreatedAt'] =
                billing['createdAt'] ?? billing['updatedAt'];
          }

          groupedOrders.add({
            'billingId': billingId,
            'invoiceNumber': billing['invoiceNumber'],
            'createdAt': billing['createdAt'],
            'tableDetails': tableData,
            'kotNumber': _resolveKitchenKotLabel(billing),
            'waiterName': _resolveKitchenWaiterName(billing),
            'createdByName': _resolveKitchenCreatedByName(billing),
            'customerName': _resolveKitchenCustomerName(billing),
            'isExistingCustomer': billing['customer'] != null,
            'items': tableItems,
          });
        } else if (isTargetOrder) {
          debugPrint(
            'DEBUG: Target order $bId had no items matching kitchen categories or all were prepared.',
          );
        }
      }

      debugPrint(
        'DEBUG: Grouped into ${groupedOrders.length} tables after filtering',
      );

      if (mounted) {
        setState(() {
          _updateKitchenRunningTableCycleState(groupedOrders);
          _kitchenOrders = groupedOrders;
          _selectedKitchenItemKeys.retainWhere(
            validKitchenSelectionKeys.contains,
          );
          _kitchenItemStartedAtByKey.removeWhere(
            (key, value) => !validKitchenSelectionKeys.contains(key),
          );
          _kitchenItemPreparedAtByKey.removeWhere(
            (key, value) => !validKitchenSelectionKeys.contains(key),
          );
          _kitchenPreparationAlertBucketByKey.removeWhere(
            (key, value) => !validKitchenSelectionKeys.contains(key),
          );
          _kitchenPreparationAlertSnoozeUntilByKey.removeWhere(
            (key, value) => !validKitchenSelectionKeys.contains(key),
          );
          _kitchenPreparationAlertLastShownAtByKey.removeWhere(
            (key, value) => !validKitchenSelectionKeys.contains(key),
          );
          _kitchenPreparationAlertSuppressedKeys.removeWhere(
            (key) => !validKitchenSelectionKeys.contains(key),
          );
          if (showLoader) _isLoading = false;
        });
      }

      if (prepDurationRequests.isNotEmpty) {
        unawaited(_fetchKitchenPreparationDurations(prepDurationRequests));
      }
      if (missingKitchenProductIds.isNotEmpty) {
        unawaited(
          _hydrateKitchenProductsForCards(missingKitchenProductIds.toList()),
        );
      }
      if (missingKitchenMediaIds.isNotEmpty) {
        unawaited(
          _hydrateKitchenMediaForCards(missingKitchenMediaIds.toList()),
        );
      }
    } catch (e) {
      debugPrint('DEBUG: Error in _fetchKitchenOrders: $e');
      if (mounted && showLoader) setState(() => _isLoading = false);
    }
  }

  Future<void> _hydrateKitchenProductsForCards(List<String> productIds) async {
    final ids = productIds
        .map((id) => id.trim())
        .where(
          (id) =>
              id.isNotEmpty &&
              !_kitchenProductCacheById.containsKey(id) &&
              !_kitchenProductHydrationInFlight.contains(id),
        )
        .toList();
    if (ids.isEmpty) return;

    for (final id in ids) {
      _kitchenProductHydrationInFlight.add(id);
    }

    var hasCacheUpdates = false;
    final missingKitchenMediaIds = <String>{};
    for (final chunk in _chunkKitchenIds(ids, 40)) {
      try {
        final products = await ApiService.instance.fetchProductsByIds(
          chunk,
          depth: 2,
        );
        for (final raw in products) {
          if (raw is! Map) continue;
          final product = Map<String, dynamic>.from(raw);
          final productId =
              (product['id'] ?? product['_id'])?.toString().trim() ?? '';
          if (productId.isEmpty) continue;
          _kitchenProductCacheById[productId] = product;
          hasCacheUpdates = true;
          _collectKitchenMediaIds(product, missingKitchenMediaIds);
        }
      } catch (e) {
        debugPrint('DEBUG: Failed to hydrate kitchen products batch: $e');
      }
      for (final id in chunk) {
        _kitchenProductHydrationInFlight.remove(id);
      }
    }

    if (!mounted || !hasCacheUpdates) return;

    setState(() {
      for (final rawGroup in _kitchenOrders) {
        if (rawGroup is! Map<String, dynamic>) continue;
        final rawItems = rawGroup['items'];
        if (rawItems is! List) continue;

        for (final rawItem in rawItems) {
          if (rawItem is! Map) continue;
          final item = rawItem;

          String productId = (item['productId']?.toString().trim() ?? '');
          final currentProduct = item['product'];

          if (productId.isEmpty) {
            if (currentProduct is String) {
              productId = currentProduct.trim();
            } else if (currentProduct is Map) {
              productId =
                  (currentProduct['id'] ?? currentProduct['_id'])
                      ?.toString()
                      .trim() ??
                  '';
            }
          }

          if (productId.isEmpty) continue;
          final cachedProduct = _kitchenProductCacheById[productId];
          if (cachedProduct == null) continue;

          item['product'] = cachedProduct;
          item['productId'] = productId;
          if ((item['name']?.toString().trim().isEmpty ?? true) &&
              cachedProduct['name'] != null) {
            item['name'] = cachedProduct['name'];
          }
        }
      }
    });

    if (missingKitchenMediaIds.isNotEmpty) {
      unawaited(_hydrateKitchenMediaForCards(missingKitchenMediaIds.toList()));
    }
  }

  bool _isLikelyKitchenMediaId(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return false;
    return RegExp(r'^[a-f0-9]{20,32}$', caseSensitive: false).hasMatch(raw);
  }

  List<List<String>> _chunkKitchenIds(List<String> ids, int size) {
    if (ids.isEmpty || size <= 0) return const [];
    final chunks = <List<String>>[];
    for (int i = 0; i < ids.length; i += size) {
      final end = (i + size < ids.length) ? i + size : ids.length;
      chunks.add(ids.sublist(i, end));
    }
    return chunks;
  }

  void _collectKitchenMediaIds(dynamic value, Set<String> collector) {
    if (value == null) return;

    if (value is String) {
      final id = value.trim();
      if (_isLikelyKitchenMediaId(id) &&
          !_kitchenMediaCacheById.containsKey(id)) {
        collector.add(id);
      }
      return;
    }

    if (value is List) {
      for (final entry in value) {
        _collectKitchenMediaIds(entry, collector);
      }
      return;
    }

    if (value is Map) {
      final id = (value['id'] ?? value['_id'])?.toString().trim() ?? '';
      if (id.isNotEmpty &&
          _isLikelyKitchenMediaId(id) &&
          !_kitchenMediaCacheById.containsKey(id)) {
        collector.add(id);
      }

      _collectKitchenMediaIds(value['image'], collector);
      _collectKitchenMediaIds(value['images'], collector);
      _collectKitchenMediaIds(value['thumbnail'], collector);
      _collectKitchenMediaIds(value['thumbnailURL'], collector);
      _collectKitchenMediaIds(value['featuredImage'], collector);
      _collectKitchenMediaIds(value['media'], collector);
      _collectKitchenMediaIds(value['photo'], collector);
    }
  }

  Future<void> _hydrateKitchenMediaForCards(List<String> mediaIds) async {
    final ids = mediaIds
        .map((id) => id.trim())
        .where(
          (id) =>
              id.isNotEmpty &&
              !_kitchenMediaCacheById.containsKey(id) &&
              !_kitchenMediaHydrationInFlight.contains(id) &&
              _isLikelyKitchenMediaId(id),
        )
        .toSet()
        .toList();
    if (ids.isEmpty) return;

    for (final id in ids) {
      _kitchenMediaHydrationInFlight.add(id);
    }

    var hasUpdates = false;
    for (final chunk in _chunkKitchenIds(ids, 50)) {
      try {
        final mediaDocs = await ApiService.instance.fetchMediaByIds(chunk);
        for (final raw in mediaDocs) {
          if (raw is! Map) continue;
          final media = Map<String, dynamic>.from(raw);
          final mediaId =
              (media['id'] ?? media['_id'])?.toString().trim() ?? '';
          if (mediaId.isEmpty) continue;
          _kitchenMediaCacheById[mediaId] = media;
          hasUpdates = true;
        }
      } catch (e) {
        debugPrint('DEBUG: Failed to hydrate kitchen media batch: $e');
      }
      for (final id in chunk) {
        _kitchenMediaHydrationInFlight.remove(id);
      }
    }

    if (!mounted || !hasUpdates) return;
    setState(() {});
  }

  Future<void> _fetchCounts({bool forceRefresh = false}) async {
    try {
      if (forceRefresh || _recentOrders.isEmpty) {
        if (mounted) setState(() => _isLoading = true);
      }

      // Use _selectedDate for filtering
      final from = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
      );
      final to = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        23,
        59,
        59,
      );

      final orders = await ApiService.instance.fetchStockOrders(
        fromDate: from,
        toDate: to,
        forceRefresh: forceRefresh,
      );

      int stockCount = 0;
      int branchCount = 0;
      List<dynamic> validOrders = [];

      for (var o in orders) {
        final cDate = DateTime.tryParse(o['createdAt'] ?? '')?.toLocal();
        final dDate = DateTime.tryParse(o['deliveryDate'] ?? '')?.toLocal();

        if (cDate != null && dDate != null) {
          bool isOrderedOnFilterDate =
              cDate.year == _selectedDate.year &&
              cDate.month == _selectedDate.month &&
              cDate.day == _selectedDate.day;
          bool isDeliveryOnFilterDate =
              dDate.year == _selectedDate.year &&
              dDate.month == _selectedDate.month &&
              dDate.day == _selectedDate.day;

          final items = (o['items'] as List?) ?? [];

          // Role-Based Visibility Logic
          bool shouldShow = false;

          if (_userRole == 'chef') {
            if (_userStockCategoryIds.isEmpty) {
              shouldShow = false;
            } else {
              shouldShow = items.any((item) {
                final catId = _resolveItemCategoryId(item);
                if (catId.isEmpty || !_userStockCategoryIds.contains(catId)) return false;
                final s = (item['status'] as String?)?.toLowerCase() ?? 'pending';
                return s == 'ordered' || s == 'pending' || s == 'sending';
              });
            }
          } else if (_userRole == 'supervisor' || _isManager) {
            // Supervisor/Manager sees ALL orders for the day (Simplified for full visibility)
            shouldShow = true;
          } else if (_userRole == 'driver') {
            // Driver sees orders with ANY Confirmed OR Picked items
            shouldShow = items.any((item) {
              final s =
                  (item['status'] as String?)?.toLowerCase() ?? 'confirmed';
              return s == 'confirmed' || s == 'picked';
            });
          }

          int status = _getOrderStatus(o);
          if (status == 2) {
            if (_userRole == 'chef') {
              shouldShow = _userStockCategoryIds.isNotEmpty && items.any((item) {
                final catId = _resolveItemCategoryId(item);
                return catId.isNotEmpty && _userStockCategoryIds.contains(catId);
              });
            } else {
              shouldShow = true; // Still show completed orders for the day
            }
          }

          bool isLive = isOrderedOnFilterDate && isDeliveryOnFilterDate;

          if (shouldShow) {
            // Only add to display list if it's a Live Order (Branch Order)
            if (isLive) {
              validOrders.add(o);
            }

            // Notification/Badge Count Logic:
            if (status < 2) {
              if (isLive) {
                branchCount++;
              } else {
                stockCount++;
              }
            }
          }
        }
      }

      // Generate Short Codes
      final Map<String, List<Map<String, dynamic>>> ordersByBranch = {};
      for (var o in validOrders) {
        final bName = (o['branch'] is Map ? o['branch']['name'] : 'UNK')
            .toString();
        ordersByBranch.putIfAbsent(bName, () => []).add(o);
      }

      for (var entry in ordersByBranch.entries) {
        final bName = entry.key;
        final branchOrders = entry.value;
        // Sort by creation time to ensure stable ordering
        branchOrders.sort((a, b) {
          final da = DateTime.tryParse(a['createdAt'] ?? '') ?? DateTime(0);
          final db = DateTime.tryParse(b['createdAt'] ?? '') ?? DateTime(0);
          return da.compareTo(db);
        });

        final codePrefix = bName.length > 3
            ? bName.substring(0, 3).toUpperCase()
            : bName.toUpperCase();
        for (int i = 0; i < branchOrders.length; i++) {
          String suffix = (i + 1).toString().padLeft(2, '0');

          final invoice = (branchOrders[i]['invoiceNumber'] ?? '').toString();
          if (invoice.isNotEmpty && invoice.contains('-')) {
            final internalParts = invoice.split('-');
            final lastPart = internalParts.last;
            if (int.tryParse(lastPart) != null) {
              suffix = lastPart.padLeft(2, '0');
            }
          }

          branchOrders[i]['shortCode'] = '$codePrefix-$suffix';
        }
      }

      if (mounted) {
        setState(() {
          _stockCount = stockCount;
          _branchCount = branchCount;
          _recentOrders = validOrders;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchReviewsCount() async {
    try {
      final reviews = await ApiService.instance.fetchReviews(
        branchId: _userBranchId,
      );
      int count = 0;
      final isChef = _userRole == 'chef' || _userRole == 'kitchen';
      final chefCatIds = isChef
          ? {..._userKitchenCategoryIds, ..._userStockCategoryIds}
          : <String>{};

      for (var review in reviews) {
        final items = (review['items'] as List?) ?? [];
        for (var item in items) {
          final itemStatus = item['status'] ?? 'waiting';
          final hasReply = (item['chefReply'] as String?)?.isNotEmpty ?? false;
          if (itemStatus == 'waiting' && !hasReply) {
            if (isChef && chefCatIds.isNotEmpty) {
              String? cId;
              final prod = item['product'];
              if (prod is Map) {
                final cat = prod['category'];
                if (cat is Map) {
                  cId = (cat['id'] ?? cat['_id'] ?? cat['value'])?.toString().trim();
                } else if (cat != null) {
                  cId = cat.toString().trim();
                }
              } else if (prod != null) {
                final cat = item['category'];
                if (cat is Map) {
                  cId = (cat['id'] ?? cat['_id'])?.toString().trim();
                } else if (cat != null) {
                  cId = cat.toString().trim();
                }
              }
              if (cId == null || !chefCatIds.contains(cId)) {
                continue;
              }
            }
            count++;
          }
        }
      }
      if (mounted) {
        setState(() {
          _reviewCount = count;
        });
      }
    } catch (e) {
      debugPrint('Error fetching reviews count: $e');
    }
  }

  Future<void> _fetchChatUnreadCount() async {
    try {
      final count = await ChatPage.checkUnreadChatCount();
      if (mounted) {
        setState(() {
          _chatUnreadCount = count;
        });
      }
    } catch (e) {
      debugPrint('Error fetching chat unread count: $e');
    }
  }

  Future<void> _fetchPendingProductionRequestsCount() async {
    try {
      final docs = await ApiService.instance.fetchProductionRequests();
      int count = 0;
      for (var req in docs) {
        if (req['status'] == 'pending' || req['status'] == 'approved') {
          count++;
        }
      }
      if (mounted) {
        setState(() {
          _pendingProdRequestsCount = count;
        });
      }
    } catch (e) {
      debugPrint('Error fetching pending production requests: $e');
    }
  }

  Future<void> _fetchChefTargetCount() async {
    try {
      final mode = _activeModule == 'KITCHEN'
          ? 'kitchen'
          : (_isStockEnabled ? 'stock' : 'all');
      final cats = mode == 'kitchen'
          ? _userKitchenCategoryIds
          : mode == 'stock'
              ? _userStockCategoryIds
              : {..._userStockCategoryIds, ..._userKitchenCategoryIds}.toList();
      final res = await ApiService.instance.fetchChefTargets(
        mode: mode,
        categoryIds: cats,
      );
      final items = (res['items'] as List<dynamic>?) ?? const [];
      if (mounted) {
        setState(() {
          _chefTargetCount = items.length;
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchDepartments() async {
    try {
      final docs = await ApiService.instance.fetchDepartments();
      if (mounted) {
        setState(() {
          // Ensure unique departments and sorting if needed
          _departments = docs.cast<Map<String, dynamic>>();
          _departments.sort(
            (a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''),
          );
          // Add ALL if not present (handled in UI usually, but good to have)
        });
      }
    } catch (e) {
      debugPrint('Error fetching departments: $e');
    }
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _isLoading = true;
      });
      _fetchCounts();
    }
  }

  Widget _buildChip(String label, int count, int index) {
    bool isSelected = _selectedTab == index;
    Color badgeColor = Colors.red;
    if (index == 1) {
      badgeColor = Colors.yellow[700]!; // Darker yellow for white text contrast
    } else if (index == 2) {
      badgeColor = Colors.green;
    }

    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase()),
          if (count > 0) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      selected: isSelected,
      onSelected: (bool selected) {
        if (selected) setState(() => _selectedTab = index);
      },
      selectedColor: Colors.black,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.black,
        fontWeight: FontWeight.bold,
        fontSize: 14,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      showCheckmark: false,
    );
  }

  int _selectedTab = 0; // 0=New, 1=Working, 2=Completed

  String _resolveItemCategoryId(dynamic item) {
    if (item is! Map) return '';
    final cat = item['category'] ?? item['categoryId'];
    if (cat != null) {
      if (cat is Map) {
        final id = (cat['id'] ?? cat['_id'] ?? cat[r'$oid'])?.toString().trim();
        if (id != null && id.isNotEmpty) return id;
      } else {
        final id = cat.toString().trim();
        if (id.isNotEmpty) return id;
      }
    }
    final prod = item['product'];
    if (prod is Map) {
      final pCat = prod['category'] ?? prod['categoryId'];
      if (pCat != null) {
        if (pCat is Map) {
          final id = (pCat['id'] ?? pCat['_id'] ?? pCat[r'$oid'])?.toString().trim();
          if (id != null && id.isNotEmpty) return id;
        } else {
          final id = pCat.toString().trim();
          if (id.isNotEmpty) return id;
        }
      }
    }
    return '';
  }

  int _getOrderStatus(dynamic order) {
    final rawItems = (order['items'] as List?) ?? [];
    if (rawItems.isEmpty) return 0; // New (Safe default)

    final items = _userRole == 'chef'
        ? rawItems.where((item) {
            final catId = _resolveItemCategoryId(item);
            return catId.isNotEmpty && _userStockCategoryIds.contains(catId);
          }).toList()
        : rawItems;
    if (items.isEmpty) return 0;

    int totalItems = items.length;
    int touchedItems = 0;

    for (var item in items) {
      bool isTouched = false;
      if (_userRole == 'chef') {
        isTouched = ((item['sendingQty'] as num?) ?? 0) > 0;
      } else if (_userRole == 'supervisor' || _isManager) {
        isTouched = ((item['confirmedQty'] as num?) ?? 0) > 0;
      } else if (_userRole == 'driver') {
        isTouched = ((item['pickedQty'] as num?) ?? 0) > 0;
      }

      if (isTouched) touchedItems++;
    }

    if (touchedItems == 0) return 0; // New
    if (touchedItems == totalItems) return 2; // Completed
    return 1; // Working
  }

  Widget _buildChefGridItemWithBadge(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return IFoodzGlassFeatureTile(
      title: title,
      icon: icon,
      color: color,
      onTap: onTap,
      badgeCount: badgeCount,
      iconSize: 22,
      fontSize: 13.5,
      maxLines: 2,
    );
  }

  Widget _buildChefRawMaterialTabBody() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: AttendanceFlowTheme.pageGradient,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHomeHeroBanner(),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(
                    color: AttendanceFlowTheme.pinkGlow,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'KITCHEN & STOCK',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFBCFE8),
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 600 ? 5 : 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.95,
              children: [
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Raw Material',
                  icon: Icons.inventory_2_rounded,
                  color: Colors.teal,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const ChefRawMaterialScreen(),
                      ),
                    );
                  },
                  badgeCount: 0,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'My Reqs',
                  icon: Icons.assignment_rounded,
                  color: Colors.deepOrange,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const ChefProductionRequestsScreen(),
                      ),
                    );
                  },
                  badgeCount: 0,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Live',
                  icon: Icons.receipt_long_rounded,
                  color: Colors.redAccent,
                  onTap: () {
                    setState(() {
                      _stockTabSelected = 1;
                      HomeScreen.activeStockTab = 1;
                    });
                  },
                  badgeCount: _branchCount,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Stock Category',
                  icon: Icons.inventory_2_rounded,
                  color: Colors.teal,
                  onTap: () async {
                    final updated = await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const ChefCategoryManagementScreen(
                          mode: ChefCategoryMode.stock,
                        ),
                      ),
                    );
                    if (updated == true) {
                      await _fetchUserRole();
                      _fetchCounts(forceRefresh: true);
                    }
                  },
                  badgeCount: _userStockCategoryIds.length,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Stock',
                  icon: Icons.inventory_2_rounded,
                  color: Colors.orange,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const StockTicketListScreen(),
                      ),
                    ).then((_) {
                      if (mounted && _isChef) {
                        setState(() {
                          _stockTabSelected = HomeScreen.activeStockTab;
                        });
                      }
                    });
                  },
                  badgeCount: _stockCount,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Recipe Manager',
                  icon: Icons.restaurant_menu_rounded,
                  color: AttendanceFlowTheme.magenta,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => MyProductsMenuPage(
                          userRole: _userRole,
                          kitchenCategoryIds: _userKitchenCategoryIds,
                          stockCategoryIds: _userStockCategoryIds,
                        ),
                      ),
                    );
                  },
                  badgeCount: 0,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'Target',
                  icon: Icons.track_changes_rounded,
                  color: Colors.amber.shade700,
                  onTap: () {
                    final targetMode = _activeModule == 'KITCHEN'
                        ? 'kitchen'
                        : (_isStockEnabled ? 'stock' : 'all');
                    final targetCats = targetMode == 'kitchen'
                        ? _userKitchenCategoryIds
                        : targetMode == 'stock'
                            ? _userStockCategoryIds
                            : {
                                ..._userStockCategoryIds,
                                ..._userKitchenCategoryIds,
                              }.toList();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ChefTargetsPage(
                          mode: targetMode,
                          categoryIds: targetCats,
                        ),
                      ),
                    ).then((_) => _fetchChefTargetCount());
                  },
                  badgeCount: _chefTargetCount,
                ),
                _buildChefGridItemWithBadge(
                  context,
                  title: 'QR Printing',
                  icon: Icons.qr_code_2_rounded,
                  color: Colors.indigo,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ChefQrPrintingPage(
                          categoryIds: _userStockCategoryIds,
                        ),
                      ),
                    );
                  },
                  badgeCount: 0,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountantHome() {
    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgTop,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IFoodzBrandTitle(fontSize: 22),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AttendanceFlowTheme.magenta.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                ),
              ),
              child: const Text(
                'Accountant',
                style: TextStyle(
                  color: Color(0xFFFBCFE8),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: AttendanceFlowTheme.bgTop,
        foregroundColor: Colors.white,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.2),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call_rounded, color: Color(0xFF4ADE80)),
            tooltip: 'Live Contacts & Call History',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const TrackerContactBookPage(),
                ),
              );
            },
          ),
          GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ProfilePage()),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: Colors.white24,
                backgroundImage: _profilePhotoUrl != null && _profilePhotoUrl!.isNotEmpty
                    ? NetworkImage(_profilePhotoUrl!)
                    : null,
                child: _profilePhotoUrl == null || _profilePhotoUrl!.isEmpty
                    ? const Icon(Icons.person, size: 20, color: Colors.white)
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: AttendanceFlowTheme.pageGradient,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(
            children: [
              _buildHomeHeroBanner(),
              const SizedBox(height: 28),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE6DAFA), Color(0xFFD3C0F2)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFFC0A5EE),
                      width: 1.3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                      BoxShadow(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.18),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AttendanceFlowTheme.magenta.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AttendanceFlowTheme.magenta.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.account_balance_wallet_rounded,
                          size: 48,
                          color: AttendanceFlowTheme.magenta,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Cash Drawer',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF210A3A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Tap to access and open the cash register',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF5B4378),
                          fontWeight: FontWeight.w500,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 22),
                      GlowingPrimaryButton(
                        label: 'OPEN DRAWER →',
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const AccountantCashDrawerPage(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_userRole.isEmpty) {
      return Scaffold(
        backgroundColor: AttendanceFlowTheme.bgTop,
        body: Container(
          decoration: AttendanceFlowTheme.pageGradient,
          child: const Center(
            child: CircularProgressIndicator(
              color: AttendanceFlowTheme.pinkGlow,
            ),
          ),
        ),
      );
    }
    if (_isWatcher) {
      return WatcherHome(profilePhotoUrl: _profilePhotoUrl ?? '');
    }
    if (_isAccountant) {
      return _buildAccountantHome();
    }
    if (_isStoreKeeper) {
      return Scaffold(
        backgroundColor: AttendanceFlowTheme.bgTop,
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const IFoodzBrandTitle(fontSize: 22),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AttendanceFlowTheme.magenta.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'Store Keeper',
                  style: TextStyle(
                    color: Color(0xFFFBCFE8),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: AttendanceFlowTheme.bgTop,
          foregroundColor: Colors.white,
          elevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(
              height: 1,
              color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.2),
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.call_rounded, color: Color(0xFF4ADE80)),
              tooltip: 'Live Contacts & Call History',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const TrackerContactBookPage(),
                  ),
                );
              },
            ),
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const ProfilePage()),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.white24,
                  backgroundImage: _profilePhotoUrl != null && _profilePhotoUrl!.isNotEmpty
                      ? NetworkImage(_profilePhotoUrl!)
                      : null,
                  child: _profilePhotoUrl == null || _profilePhotoUrl!.isEmpty
                      ? const Icon(Icons.person, size: 20, color: Colors.white)
                      : null,
                ),
              ),
            ),
          ],
        ),
        body: Container(
          decoration: AttendanceFlowTheme.pageGradient,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHomeHeroBanner(),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 16,
                      decoration: BoxDecoration(
                        color: AttendanceFlowTheme.pinkGlow,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'RAW MATERIAL',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFFBCFE8),
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: MediaQuery.of(context).size.width > 600 ? 5 : 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.95,
                  children: [
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'New Bill',
                      icon: Icons.receipt_long_rounded,
                      color: Colors.teal,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const RawMaterialDealerSelectionScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Instock Entry',
                      icon: Icons.fact_check_rounded,
                      color: const Color(0xFF11998E),
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const RawMaterialInstockCategoryScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Order Dealer',
                      icon: Icons.add_shopping_cart_rounded,
                      color: Colors.green,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const DealerOrderSelectionScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Prod Reqs',
                      icon: Icons.kitchen_rounded,
                      color: Colors.deepOrange,
                      badgeCount: _pendingProdRequestsCount,
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => const StoreKeeperProductionRequestsScreen()));
                        _fetchPendingProductionRequestsCount();
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Bill List',
                      icon: Icons.receipt_rounded,
                      color: Colors.indigoAccent,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const RawMaterialBillingsListScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Dealer',
                      icon: Icons.local_shipping_rounded,
                      color: Colors.purpleAccent,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const CreateRawMaterialDealerScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Product',
                      icon: Icons.inventory_2_rounded,
                      color: Colors.orangeAccent,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const CreateRawMaterialScreen()));
                      },
                    ),
                    _buildStoreKeeperGridItem(
                      context,
                      title: 'Category',
                      icon: Icons.category_rounded,
                      color: Colors.blueAccent,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const RawMaterialCategoryScreen()));
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: KitchenFooter(
          selectedTab: KitchenFooterTab.home, // Home is always selected on dashboard
          onSelected: _handleKitchenFooterSelection,
          stockBadgeCount: _stockCount,
          liveBadgeCount: _branchCount,
          reviewBadgeCount: _reviewCount,
          chatBadgeCount: _chatUnreadCount,
          isStoreKeeper: true,
          userRole: _userRole,
        ),
      );
    }

    if (_activeModule == 'KITCHEN') {
      return _buildKitchenDashboard();
    }


    // Filter Logic
    final filteredOrders = _recentOrders.where((order) {
      if (_getOrderStatus(order) == 2) return false;
      return true;
    }).toList();

    Widget stockBody;
    if (_isManager) {
      // Manager sees the home grid of features
      stockBody = Container(
        width: double.infinity,
        height: double.infinity,
        decoration: AttendanceFlowTheme.pageGradient,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: _buildHomeHeroBanner(),
              ),
              ManagerHomeGrid(
                managerCompanyIds: _managerCompanyIds,
              ),
            ],
          ),
        ),
      );
    } else if (_stockTabSelected == 0) {
      stockBody = _buildStockAddView();
    } else if (_stockTabSelected == 2) {
      stockBody = _isChef ? _buildChefRawMaterialTabBody() : _buildRawMaterialView();
    } else {
      stockBody = Container(
        width: double.infinity,
        height: double.infinity,
        decoration: AttendanceFlowTheme.pageGradient,
        child: RefreshIndicator(
          color: AttendanceFlowTheme.pinkGlow,
          onRefresh: () => _fetchCounts(forceRefresh: true),
          child: ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              _buildHomeHeroBanner(),
              const SizedBox(height: 14),
              if (filteredOrders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 42.0),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.receipt_long_rounded,
                          size: 48,
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No live orders right now.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...filteredOrders.map(_buildTicketItem),
            ],
          ),
        ),
      );
    }

    return CommonScaffold(
      title: '',
      actions: [
        if (_isKitchenEnabled && _isStockEnabled)
          IconButton(
            icon: const Icon(Icons.restaurant_menu_rounded),
            onPressed: () => _handleModuleChanged('KITCHEN'),
            tooltip: 'Switch to Kitchen',
          ),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: () {
            setState(() {
              _isLoading = true;
            });
            _fetchCounts(forceRefresh: true);
            _fetchReviewsCount();
            if (_stockTabSelected == 0) {
              _loadStockAddData();
            } else if (_stockTabSelected == 2) {
              _loadRawMaterialData();
            }
          },
        ),
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const ProfilePage()),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
            child: CircleAvatar(
              radius: 17,
              backgroundColor: Colors.white24,
              backgroundImage: _profilePhotoUrl != null && _profilePhotoUrl!.isNotEmpty
                  ? NetworkImage(_profilePhotoUrl!)
                  : null,
              child: _profilePhotoUrl == null || _profilePhotoUrl!.isEmpty
                  ? const Icon(Icons.person, size: 20, color: Colors.white)
                  : null,
            ),
          ),
        ),

      ],
      body: _isLoading
          ? Container(
              decoration: AttendanceFlowTheme.pageGradient,
              child: const Center(
                child: CircularProgressIndicator(
                  color: AttendanceFlowTheme.pinkGlow,
                ),
              ),
            )
          : stockBody,
      bottomNavigationBar: StockFooter(
        selectedTab: _isChef
            ? (_stockTabSelected == 1 ? StockFooterTab.live : StockFooterTab.home)
            : StockFooterTab.home,
        onSelected: _handleStockFooterSelection,
        stockBadgeCount: _stockCount,
        liveBadgeCount: _branchCount,
        reviewBadgeCount: _reviewCount,
        chatBadgeCount: _chatUnreadCount,
        isChef: _isChef,
        isDriver: _userRole == 'driver',
        isManager: _isManager,
        userRole: _userRole,
      ),
    );
  }

  void _handleModuleChanged(String module) {
    if (_activeModule == module) return;
    setState(() {
      _activeModule = module;
      _isLoading = true;
    });
    _initData();
  }

  Widget _buildKitchenDashboard() {
    return CommonScaffold(
      title: '',
      actions: [
        _buildNotificationIcon(),
        _buildKitchenStockIcon(),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _fetchKitchenOrders,
        ),
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const ProfilePage()),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
            child: CircleAvatar(
              radius: 17,
              backgroundColor: Colors.white24,
              backgroundImage: _profilePhotoUrl != null && _profilePhotoUrl!.isNotEmpty
                  ? NetworkImage(_profilePhotoUrl!)
                  : null,
              child: _profilePhotoUrl == null || _profilePhotoUrl!.isEmpty
                  ? const Icon(Icons.person, size: 20, color: Colors.white)
                  : null,
            ),
          ),
        ),

      ],
      body: Container(
        decoration: _kitchenTabSelected == KitchenFooterTab.home
            ? AttendanceFlowTheme.pageGradient
            : const BoxDecoration(color: Color(0xFFF6F6F1)),
        child: _isLoading
            ? Center(
                child: CircularProgressIndicator(
                  color: _kitchenTabSelected == KitchenFooterTab.home
                      ? AttendanceFlowTheme.pinkGlow
                      : null,
                ),
              )
            : _kitchenTabSelected == KitchenFooterTab.home
                ? SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHomeHeroBanner(),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Container(
                              width: 4,
                              height: 16,
                              decoration: BoxDecoration(
                                color: AttendanceFlowTheme.pinkGlow,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'KITCHEN',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFFBCFE8),
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        GridView.count(
                          crossAxisCount:
                              MediaQuery.of(context).size.width > 600 ? 5 : 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.95,
                          children: [
                            _buildChefGridItemWithBadge(
                              context,
                              title: 'Stock',
                              icon: Icons.inventory_2_rounded,
                              color: Colors.orange,
                              onTap: () {
                                _showKitchenStockProducts();
                              },
                              badgeCount: _stockCount,
                            ),
                            _buildChefGridItemWithBadge(
                              context,
                              title: 'KOT Category',
                              icon: Icons.category_rounded,
                              color: Colors.indigo,
                              onTap: () async {
                                final updated = await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        ChefCategoryManagementScreen(
                                      mode: ChefCategoryMode.kitchen,
                                      kitchenId: _userKitchenId,
                                      kitchenName: _userKitchenName,
                                    ),
                                  ),
                                );
                                if (updated == true) {
                                  await _fetchUserRole();
                                  _fetchKitchenOrders();
                                  _fetchChefTargetCount();
                                }
                              },
                              badgeCount: _userKitchenCategoryIds.length,
                            ),
                            if (_isChef)
                              _buildChefGridItemWithBadge(
                                context,
                                title: 'Recipe Manager',
                                icon: Icons.restaurant_menu_rounded,
                                color: AttendanceFlowTheme.magenta,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => MyProductsMenuPage(
                                        userRole: _userRole,
                                        kitchenCategoryIds:
                                            _userKitchenCategoryIds,
                                        stockCategoryIds: _userStockCategoryIds,
                                      ),
                                    ),
                                  );
                                },
                                badgeCount: 0,
                              ),
                            if (_isChef)
                              _buildChefGridItemWithBadge(
                                context,
                                title: 'Target',
                                icon: Icons.track_changes_rounded,
                                color: Colors.amber.shade700,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => ChefTargetsPage(
                                        mode: 'kitchen',
                                        categoryIds: _userKitchenCategoryIds,
                                      ),
                                    ),
                                  ).then((_) => _fetchChefTargetCount());
                                },
                                badgeCount: _chefTargetCount,
                              ),
                          ],
                        ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    if (_selectedKitchenDate != null)
                      _buildKitchenHistoryHeader(),
                    _buildKitchenTableQuickLinkList(),
                    Expanded(
                      child: _kitchenOrders.isEmpty
                          ? RefreshIndicator(
                              onRefresh: _fetchKitchenOrders,
                              child: _buildKitchenEmptyOrdersView(),
                            )
                          : PageView(
                              controller: _kitchenPageController,
                              onPageChanged: (index) {
                                if (!mounted) return;
                                setState(() {
                                  _kitchenViewIndex = index;
                                });
                              },
                              children: [
                                RefreshIndicator(
                                  onRefresh: _fetchKitchenOrders,
                                  child: _buildKitchenTablesPage(),
                                ),
                                RefreshIndicator(
                                  onRefresh: _fetchKitchenOrders,
                                  child: _buildKitchenCombinedOrdersPage(),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
    ),
    bottomNavigationBar: KitchenFooter(
      selectedTab: _kitchenTabSelected,
      onSelected: _handleKitchenFooterSelection,
      stockBadgeCount: _stockCount,
      liveBadgeCount: _branchCount,
      reviewBadgeCount: _reviewCount,
      chatBadgeCount: _chatUnreadCount,
      isDriver: _userRole == 'driver',
      isStoreKeeper: _isStoreKeeper,
      userRole: _userRole,
    ),
  );
}

  Future<void> _pickKitchenDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedKitchenDate ?? DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      helpText: 'SELECT KITCHEN HISTORY DATE',
    );
    if (picked != null) {
      setState(() {
        _selectedKitchenDate = picked;
        _isLoading = true;
      });
      _fetchKitchenOrders();
    }
  }

  Widget _buildKitchenHistoryHeader() {
    if (_selectedKitchenDate == null) return const SizedBox.shrink();
    final isToday =
        DateFormat('yyyyMMdd').format(_selectedKitchenDate!) ==
        DateFormat('yyyyMMdd').format(DateTime.now());

    return Container(
      width: double.infinity,
      color: Colors.orange.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.history, size: 16, color: Colors.orange.shade900),
          const SizedBox(width: 8),
          Text(
            isToday
                ? 'TODAY\'S KITCHEN'
                : 'HISTORY: ${DateFormat('EEE, MMM d').format(_selectedKitchenDate!).toUpperCase()}',
            style: TextStyle(
              color: Colors.orange.shade900,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () {
              setState(() {
                _selectedKitchenDate = null;
                _isLoading = true;
              });
              _fetchKitchenOrders();
            },
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'RESET',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKitchenTableQuickLinkList() {
    if (_kitchenOrders.isEmpty) return const SizedBox.shrink();

    final List<String> tableNumbers = [];
    final Set<String> seen = {};

    for (var group in _kitchenOrders) {
      if (group is! Map<String, dynamic>) continue;
      final tableData = group['tableDetails'];
      final tableNum =
          (tableData is Map ? tableData['tableNumber'] : tableData)
              ?.toString() ??
          '';
      if (tableNum.isNotEmpty && !seen.contains(tableNum)) {
        tableNumbers.add(tableNum);
        seen.add(tableNum);
      }
    }

    if (tableNumbers.isEmpty) return const SizedBox.shrink();

    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tableNumbers.length,
        itemBuilder: (context, index) {
          final tableNum = tableNumbers[index];

          // Check preparation progress and customer type for this table
          int totalItems = 0;
          int preparedCount = 0;
          bool isExistingCustomer = false;

          for (var group in _kitchenOrders) {
            if (group is! Map<String, dynamic>) continue;
            final tableData = group['tableDetails'];
            final tNum =
                (tableData is Map ? tableData['tableNumber'] : tableData)
                    ?.toString() ??
                '';
            if (tNum == tableNum) {
              if (group['isExistingCustomer'] == true) {
                isExistingCustomer = true;
              }
              final items = (group['items'] as List?) ?? [];
              totalItems += items.length;
              for (var item in items) {
                final status =
                    (item['status'] as String?)?.toLowerCase().trim() ??
                    'ordered';
                if (status == 'prepared' ||
                    status == 'served' ||
                    status == 'delivered') {
                  preparedCount++;
                }
              }
            }
          }

          Color boxColor = const Color(0xFFC62828); // Default Red (Pending)
          if (totalItems > 0) {
            if (preparedCount == totalItems) {
              boxColor = const Color(0xFF2E7D32); // Success Green (Complete)
            } else if (isExistingCustomer) {
              boxColor = const Color(
                0xFF1976D2,
              ); // Premium Blue (Existing Cust)
            } else if (preparedCount > 0) {
              boxColor = const Color(0xFFEF6C00); // Progress Orange (Partial)
            }
          } else if (isExistingCustomer) {
            boxColor = const Color(0xFF1976D2);
          }

          return GestureDetector(
            onTap: () {
              // Determine which view is active and scroll accordingly
              if (_kitchenViewIndex == 0) {
                // Scroll in Tables View
                final groups = _getVisibleKitchenTableGroups();
                final targetIndex = groups.indexWhere((g) {
                  final tableData = g['tableDetails'];
                  final tNum =
                      (tableData is Map ? tableData['tableNumber'] : tableData)
                          ?.toString() ??
                      '';
                  return tNum == tableNum;
                });

                if (targetIndex != -1 &&
                    _kitchenItemScrollController.isAttached) {
                  _kitchenItemScrollController.scrollTo(
                    index: targetIndex,
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeInOut,
                  );
                }
              } else {
                // Scroll in Combined View
                final combinedCards = _buildKitchenCombinedOrderCards();
                final targetIndex = combinedCards.indexWhere((g) {
                  final group = g['group'] as Map?;
                  final tableData = group?['tableDetails'];
                  final tNum =
                      (tableData is Map ? tableData['tableNumber'] : tableData)
                          ?.toString() ??
                      '';
                  return tNum == tableNum;
                });

                if (targetIndex != -1 &&
                    _kitchenCombinedItemScrollController.isAttached) {
                  _kitchenCombinedItemScrollController.scrollTo(
                    index: targetIndex + 1, // +1 for the header card
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeInOut,
                  );
                }
              }
            },
            child: Container(
              margin: const EdgeInsets.only(right: 12),
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: boxColor.withOpacity(0.2),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                tableNum,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildKitchenEmptyOrdersView() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 120),
      children: const [
        Center(
          child: Text(
            'No kitchen orders found.',
            style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _getVisibleKitchenTableGroups() {
    final visibleTableGroups = <Map<String, dynamic>>[];

    final targetStatus = _resolveKitchenTwoGridTargetStatus();
    for (final rawGroup in _kitchenOrders) {
      if (rawGroup is! Map<String, dynamic>) continue;
      final items = (rawGroup['items'] as List?) ?? const [];
      final hasMatching = items.any((rawItem) {
        if (rawItem is! Map) return false;
        final s =
            (rawItem['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
        return s == targetStatus;
      });
      if (!hasMatching) continue;
      visibleTableGroups.add(rawGroup);
    }

    visibleTableGroups.sort((a, b) {
      List<Map<String, dynamic>> collectItems(Map<String, dynamic> group) {
        return ((group['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      }

      int resolvePriority(Map<String, dynamic> group) {
        final items = collectItems(group);
        final startedAt = _resolveKitchenEffectiveGroupStartedAt(group, items);
        final hasPrepared = items.any((item) {
          final status =
              (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
          return status == 'prepared';
        });
        final allPrepared =
            items.isNotEmpty &&
            items.every((item) {
              final status =
                  (item['status'] as String?)?.toLowerCase().trim() ??
                  'ordered';
              return status == 'prepared';
            });
        final forcePreparing = hasPrepared && !allPrepared;
        final alertMeta = _resolveKitchenCombinedAlertMeta(
          startedAt,
          allPrepared: allPrepared,
          forcePreparing: forcePreparing,
        );
        return (alertMeta['priority'] as int?) ?? 0;
      }

      DateTime? resolveStartedAt(Map<String, dynamic> group) {
        final items = collectItems(group);
        return _resolveKitchenEffectiveGroupStartedAt(group, items);
      }

      final aStartedAt = resolveStartedAt(a);
      final bStartedAt = resolveStartedAt(b);
      if (aStartedAt == null && bStartedAt == null) return 0;
      if (aStartedAt == null) return 1;
      if (bStartedAt == null) return -1;

      // Two-grid view requirement: latest table orders first.
      final startedAtDiff = bStartedAt.compareTo(aStartedAt);
      if (startedAtDiff != 0) return startedAtDiff;

      // If timestamps are equal, keep alert priority as secondary ordering.
      return resolvePriority(b).compareTo(resolvePriority(a));
    });

    return visibleTableGroups;
  }

  Widget _buildKitchenTablesPage() {
    final visibleTableGroups = _getVisibleKitchenTableGroups();

    return ScrollablePositionedList.builder(
      itemScrollController: _kitchenItemScrollController,
      itemPositionsListener: _kitchenItemPositionsListener,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      itemCount: visibleTableGroups.length,
      itemBuilder: (context, index) {
        final group = visibleTableGroups[index];
        return _buildKitchenTableSection(group);
      },
    );
  }

  Widget _buildKitchenCombinedOrdersPage() {
    final combinedCards = _buildKitchenCombinedOrderCards();
    final totalQty = combinedCards.fold<int>(
      0,
      (sum, card) => sum + ((card['totalQty'] as int?) ?? 0),
    );
    final delayedCount = combinedCards.where((card) {
      return ((card['alertPriority'] as int?) ?? 0) >= 3;
    }).length;

    return ScrollablePositionedList.builder(
      itemScrollController: _kitchenCombinedItemScrollController,
      itemPositionsListener: _kitchenCombinedItemPositionsListener,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 22),
      itemCount: combinedCards.isEmpty ? 1 : (1 + combinedCards.length),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'COMBINED ORDERS',
                            style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            combinedCards.isEmpty
                                ? 'No active table orders'
                                : 'Scroll down. Alerted tables are shown first.',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$totalQty QTY',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (delayedCount > 0)
                          Text(
                            '$delayedCount delayed',
                            style: const TextStyle(
                              color: Color(0xFFC62828),
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (combinedCards.isEmpty)
                Container(
                  height: 280,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE0E0E0)),
                  ),
                  child: const Text(
                    'No kitchen orders found.',
                    style: TextStyle(
                      color: Colors.grey,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          );
        }

        final card = combinedCards[index - 1];
        return _buildKitchenCombinedOrderCard(card);
      },
    );
  }

  int _resolveKitchenItemQuantity(Map<String, dynamic> item) {
    final rawQuantity =
        item['quantity'] ?? item['requiredQty'] ?? item['sendingQty'] ?? 0;
    if (rawQuantity is int) return rawQuantity;
    if (rawQuantity is num) return rawQuantity.round();
    return int.tryParse(rawQuantity.toString()) ?? 0;
  }

  List<Map<String, dynamic>> _buildKitchenCombinedOrderCards() {
    final cards = <Map<String, dynamic>>[];

    for (final rawGroup in _kitchenOrders) {
      if (rawGroup is! Map<String, dynamic>) continue;

      final allItems = ((rawGroup['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (allItems.isEmpty) continue;

      final matchingItems = allItems.where((item) {
        final s =
            (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
        // Chef/Kitchen/Supervisor: show all active items
        return _isVisibleKitchenDashboardItemStatus(s);
      }).toList();

      // Only show card if there are items visible for this dashboard
      if (matchingItems.isEmpty) continue;

      final startedAt = _resolveKitchenEffectiveGroupStartedAt(
        rawGroup,
        allItems,
      );
      final hasPrepared = allItems.any((item) {
        final status =
            (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
        return status == 'prepared';
      });
      final allPrepared = allItems.every((item) {
        final status =
            (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
        return status == 'prepared';
      });
      final forcePreparing = hasPrepared && !allPrepared;
      final alertMeta = _resolveKitchenCombinedAlertMeta(
        startedAt,
        allPrepared: allPrepared,
        forcePreparing: forcePreparing,
      );
      final totalQty = matchingItems.fold<int>(
        0,
        (sum, item) => sum + _resolveKitchenItemQuantity(item),
      );

      cards.add({
        'group': rawGroup,
        'items': matchingItems,
        'startedAt': startedAt,
        'totalQty': totalQty,
        'alertPriority': alertMeta['priority'],
        'alertMeta': alertMeta,
      });
    }

    cards.sort((a, b) {
      final aStartedAt = a['startedAt'] as DateTime?;
      final bStartedAt = b['startedAt'] as DateTime?;
      if (aStartedAt == null && bStartedAt == null) return 0;
      if (aStartedAt == null) return 1;
      if (bStartedAt == null) return -1;

      // Combined view requirement: latest table orders first.
      final startedAtDiff = bStartedAt.compareTo(aStartedAt);
      if (startedAtDiff != 0) return startedAtDiff;

      // If timestamps are equal, keep alert priority as secondary ordering.
      return ((b['alertPriority'] as int?) ?? 0).compareTo(
        (a['alertPriority'] as int?) ?? 0,
      );
    });

    return cards;
  }

  DateTime? _resolveKitchenGroupStartedAt(
    Map<String, dynamic> group,
    List<Map<String, dynamic>> items,
  ) {
    DateTime? startedAt = _tryParseKitchenDateTime(group['createdAt']);

    for (final item in items) {
      final itemStartedAt = _parseKitchenOrderStartedAt(
        item,
        fallbackStartedAt: group['createdAt'],
      );

      if (itemStartedAt == null) continue;
      if (startedAt == null || itemStartedAt.isBefore(startedAt)) {
        startedAt = itemStartedAt;
      }
    }

    if (startedAt != null) return startedAt;

    final now = DateTime.now();
    int? maxElapsedSeconds;
    for (final item in items) {
      final elapsedSeconds = _resolveKitchenElapsedSeconds(
        item,
        fallbackStartedAt: group['createdAt'],
        allowBillingFallback: false,
      );
      if (elapsedSeconds == null) continue;
      if (maxElapsedSeconds == null || elapsedSeconds > maxElapsedSeconds) {
        maxElapsedSeconds = elapsedSeconds;
      }
    }

    if (maxElapsedSeconds != null) {
      return now.subtract(Duration(seconds: maxElapsedSeconds));
    }

    return _tryParseKitchenDateTime(group['createdAt']);
  }

  DateTime? _resolveKitchenEffectiveGroupStartedAt(
    Map<String, dynamic> group,
    List<Map<String, dynamic>> items,
  ) {
    final computedStartedAt = _resolveKitchenGroupStartedAt(group, items);
    final tableKey = _resolveKitchenTableIdentityKey(group);
    if (tableKey.isEmpty) return computedStartedAt;

    final sessionStartedAt = _kitchenTableSessionStartedAt[tableKey];
    if (sessionStartedAt == null) return computedStartedAt;
    if (computedStartedAt == null) return sessionStartedAt;
    return sessionStartedAt.isBefore(computedStartedAt)
        ? sessionStartedAt
        : computedStartedAt;
  }

  Map<String, dynamic> _resolveKitchenCombinedAlertMeta(
    DateTime? startedAt, {
    bool allPrepared = false,
    bool forcePreparing = false,
  }) {
    if (allPrepared) {
      return {
        'priority': -1,
        'label': 'ALL DONE',
        'accentColor': const Color(0xFF2E7D32),
        'badgeColor': const Color(0xFF2E7D32),
        'badgeTextColor': Colors.white,
        'surfaceColor': const Color(0xFFE5F3E8),
        'borderColor': const Color(0xFF9CCC65),
      };
    }

    if (forcePreparing) {
      return {
        'priority': 2,
        'label': 'PREPARING',
        'accentColor': const Color(0xFF9D6D00),
        'badgeColor': const Color(0xFFF0E2A4),
        'badgeTextColor': const Color(0xFF9D6D00),
        'surfaceColor': const Color(0xFFFFF7DD),
        'borderColor': const Color(0xFFFFCC80),
      };
    }

    final minutes = startedAt == null
        ? 0
        : DateTime.now().difference(startedAt).inMinutes;

    if (minutes >= 10) {
      return {
        'priority': 3,
        'label': 'DELAYED',
        'accentColor': const Color(0xFFC62828),
        'badgeColor': const Color(0xFFC62828),
        'badgeTextColor': Colors.white,
        'surfaceColor': const Color(0xFFFFEBEE),
        'borderColor': const Color(0xFFEF9A9A),
      };
    }

    if (minutes >= 5) {
      return {
        'priority': 2,
        'label': 'PREPARING',
        'accentColor': const Color(0xFF9D6D00),
        'badgeColor': const Color(0xFFF0E2A4),
        'badgeTextColor': const Color(0xFF9D6D00),
        'surfaceColor': const Color(0xFFFFF7DD),
        'borderColor': const Color(0xFFFFCC80),
      };
    }

    if (minutes >= 2) {
      return {
        'priority': 1,
        'label': 'WAITING',
        'accentColor': const Color(0xFF455A64),
        'badgeColor': const Color(0xFF455A64),
        'badgeTextColor': Colors.white,
        'surfaceColor': const Color(0xFFECEFF1),
        'borderColor': const Color(0xFFB0BEC5),
      };
    }

    return {
      'priority': 0,
      'label': 'NEW',
      'accentColor': const Color(0xFF37474F),
      'badgeColor': const Color(0xFFE0E0E0),
      'badgeTextColor': const Color(0xFF424242),
      'surfaceColor': const Color(0xFFF5F5F5),
      'borderColor': const Color(0xFFE0E0E0),
    };
  }

  String _formatKitchenTableLabel(dynamic rawTableNumber) {
    final raw = rawTableNumber?.toString().trim() ?? '';
    if (raw.isEmpty) return 'TABLE';

    final numeric = int.tryParse(raw);
    if (numeric != null) {
      return 'TABLE_${numeric.toString().padLeft(2, '0')}';
    }

    return 'TABLE_${raw.toUpperCase().replaceAll(RegExp(r'\s+'), '_')}';
  }

  String _kitchenRunningStateStorageKey(String suffix) {
    final dateKey = DateFormat('yyyyMMdd').format(DateTime.now());
    final branchKey = _userBranchId.trim().isEmpty
        ? 'NA'
        : _userBranchId.trim().toUpperCase();
    final kitchenKey = _userKitchenId.trim().isEmpty
        ? 'NA'
        : _userKitchenId.trim().toUpperCase();
    return 'kitchen_running_${branchKey}_${kitchenKey}_${dateKey}_$suffix';
  }

  Future<void> _loadKitchenRunningTableCycleState() async {
    if (_userRole != 'kitchen') return;

    try {
      final completedRaw = await _storage.read(
        key: _kitchenRunningStateStorageKey('completed'),
      );
      final sessionsRaw = await _storage.read(
        key: _kitchenRunningStateStorageKey('sessions'),
      );

      final loadedCompleted = <String>{};
      if (completedRaw != null && completedRaw.trim().isNotEmpty) {
        loadedCompleted.addAll(
          completedRaw
              .split('|')
              .map((key) => key.trim())
              .where((key) => key.isNotEmpty),
        );
      }

      final loadedSessions = <String, DateTime>{};
      if (sessionsRaw != null && sessionsRaw.trim().isNotEmpty) {
        final decoded = jsonDecode(sessionsRaw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final rawKey = entry.key?.toString().trim() ?? '';
            if (rawKey.isEmpty) continue;
            final parsed = _tryParseKitchenDateTime(entry.value);
            if (parsed == null) continue;
            loadedSessions[rawKey] = parsed;
          }
        }
      }

      if (!mounted) {
        _kitchenCompletedTableKeys
          ..clear()
          ..addAll(loadedCompleted);
        _kitchenTableSessionStartedAt
          ..clear()
          ..addAll(loadedSessions);
        return;
      }

      setState(() {
        _kitchenCompletedTableKeys
          ..clear()
          ..addAll(loadedCompleted);
        _kitchenTableSessionStartedAt
          ..clear()
          ..addAll(loadedSessions);
      });
    } catch (e) {
      debugPrint('DEBUG: Failed to load kitchen running-table state: $e');
    }
  }

  Future<void> _persistKitchenRunningTableCycleState() async {
    if (_userRole != 'kitchen') return;

    try {
      final completedValue = _kitchenCompletedTableKeys.join('|');
      final sessionsPayload = <String, String>{};
      _kitchenTableSessionStartedAt.forEach((key, value) {
        sessionsPayload[key] = value.toIso8601String();
      });

      await _storage.write(
        key: _kitchenRunningStateStorageKey('completed'),
        value: completedValue,
      );
      await _storage.write(
        key: _kitchenRunningStateStorageKey('sessions'),
        value: jsonEncode(sessionsPayload),
      );
    } catch (e) {
      debugPrint('DEBUG: Failed to persist kitchen running-table state: $e');
    }
  }

  bool _isKitchenGroupWithOrderedItems(Map<String, dynamic> group) {
    final items = (group['items'] as List?) ?? const [];
    for (final rawItem in items) {
      if (rawItem is! Map) continue;
      final status =
          (rawItem['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
      if (status == 'ordered' || status == 'confirmed') {
        return true;
      }
    }
    return false;
  }

  Set<String> _resolveKitchenTableIdentityKeys(Map<String, dynamic> group) {
    final keys = <String>{};
    final table = group['tableDetails'] ?? group['table'];

    String normalizeTableNumber(dynamic value) {
      final raw = value?.toString().trim() ?? '';
      if (raw.isEmpty) return '';

      final upperRaw = raw.toUpperCase();
      if (upperRaw.startsWith('TABLE') ||
          RegExp(r'^T[\s\-_]*\d+$').hasMatch(upperRaw)) {
        final digitsOnly = upperRaw.replaceAll(RegExp(r'[^0-9]'), '');
        final parsedFromDigits = int.tryParse(digitsOnly);
        if (parsedFromDigits != null) return parsedFromDigits.toString();
      }

      final parsed = int.tryParse(raw);
      if (parsed != null) return parsed.toString();
      return upperRaw.replaceAll(RegExp(r'\s+'), '_');
    }

    void addTableNumberKey(dynamic value) {
      final normalized = normalizeTableNumber(value);
      if (normalized.isEmpty) return;
      keys.add('TABLE_NO_$normalized');
    }

    void addTableIdKey(dynamic value) {
      final raw = value?.toString().trim() ?? '';
      if (raw.isEmpty) return;
      keys.add('TABLE_ID_${raw.toUpperCase()}');
    }

    if (table is Map) {
      addTableNumberKey(table['tableNumber']);
      addTableNumberKey(table['number']);
      addTableNumberKey(table['tableNo']);
      addTableNumberKey(table['name']);

      addTableIdKey(table['id']);
      addTableIdKey(table['_id']);
      addTableIdKey(table['tableId']);
      addTableIdKey(table['tableID']);
    } else {
      addTableNumberKey(table);
    }

    addTableNumberKey(group['tableNumber']);
    addTableNumberKey(group['tableNo']);
    addTableNumberKey(group['table']);
    addTableIdKey(group['tableId']);
    addTableIdKey(group['tableID']);

    return keys;
  }

  String _resolveKitchenTableIdentityKey(Map<String, dynamic> group) {
    final keys = _resolveKitchenTableIdentityKeys(group);
    if (keys.isEmpty) return '';

    for (final key in keys) {
      if (key.startsWith('TABLE_NO_')) return key;
    }
    return keys.first;
  }

  void _updateKitchenRunningTableCycleState(
    List<Map<String, dynamic>> groupedOrders,
  ) {
    final currentActiveKeys = <String>{};
    var hasStateMutation = false;

    for (final group in groupedOrders) {
      if (!_isKitchenGroupWithOrderedItems(group)) continue;
      final tableKeys = _resolveKitchenTableIdentityKeys(group);
      if (tableKeys.isEmpty) continue;
      currentActiveKeys.addAll(tableKeys);

      final groupItems = ((group['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final groupStartedAt = _resolveKitchenGroupStartedAt(group, groupItems);
      if (groupStartedAt != null) {
        final wasPreviouslyActive = tableKeys.any(
          _kitchenPreviouslyActiveTableKeys.contains,
        );
        final hasCompletedHistory = tableKeys.any(
          _kitchenCompletedTableKeys.contains,
        );
        DateTime? earliestPersistedSessionStart;
        for (final tableKey in tableKeys) {
          final persisted = _kitchenTableSessionStartedAt[tableKey];
          if (persisted == null) continue;
          if (earliestPersistedSessionStart == null ||
              persisted.isBefore(earliestPersistedSessionStart)) {
            earliestPersistedSessionStart = persisted;
          }
        }

        final hasStalePersistedSession =
            !wasPreviouslyActive &&
            earliestPersistedSessionStart != null &&
            groupStartedAt.isAfter(
              earliestPersistedSessionStart.add(const Duration(minutes: 45)),
            );

        // New cycle: table became active again after a previous completion.
        // Reset session start to current cycle's first order time.
        final shouldResetForNewCycle =
            !wasPreviouslyActive &&
            (hasCompletedHistory || hasStalePersistedSession);

        if (shouldResetForNewCycle && !hasCompletedHistory) {
          _kitchenCompletedTableKeys.addAll(tableKeys);
          hasStateMutation = true;
        }

        for (final tableKey in tableKeys) {
          final existingStartedAt = _kitchenTableSessionStartedAt[tableKey];
          if (shouldResetForNewCycle) {
            if (existingStartedAt == null ||
                existingStartedAt != groupStartedAt) {
              _kitchenTableSessionStartedAt[tableKey] = groupStartedAt;
              hasStateMutation = true;
            }
            continue;
          }

          if (existingStartedAt == null ||
              groupStartedAt.isBefore(existingStartedAt)) {
            _kitchenTableSessionStartedAt[tableKey] = groupStartedAt;
            hasStateMutation = true;
          }
        }
      }
    }

    final completedNow = _kitchenPreviouslyActiveTableKeys.difference(
      currentActiveKeys,
    );
    if (completedNow.isNotEmpty) {
      _kitchenCompletedTableKeys.addAll(completedNow);
      hasStateMutation = true;
    }

    final previousActiveEqualsCurrent =
        _kitchenPreviouslyActiveTableKeys.length == currentActiveKeys.length &&
        _kitchenPreviouslyActiveTableKeys.containsAll(currentActiveKeys);

    _kitchenPreviouslyActiveTableKeys
      ..clear()
      ..addAll(currentActiveKeys);

    if (!previousActiveEqualsCurrent) {
      hasStateMutation = true;
    }

    if (hasStateMutation) {
      unawaited(_persistKitchenRunningTableCycleState());
    }
  }

  bool _shouldShowKitchenRunningTablePrefix(Map<String, dynamic> group) {
    final tableKeys = _resolveKitchenTableIdentityKeys(group);
    if (tableKeys.isEmpty) return false;
    for (final key in tableKeys) {
      if (_kitchenCompletedTableKeys.contains(key)) {
        return true;
      }
    }

    final groupItems = ((group['items'] as List?) ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final activeOrderedItems = groupItems.where((item) {
      final status =
          (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
      return status == 'ordered' || status == 'confirmed';
    }).toList();
    if (activeOrderedItems.isEmpty) return false;

    final currentStartedAt = _resolveKitchenGroupStartedAt(
      group,
      activeOrderedItems,
    );
    if (currentStartedAt == null) return false;

    for (final key in tableKeys) {
      final sessionStartedAt = _kitchenTableSessionStartedAt[key];
      if (sessionStartedAt == null) continue;
      if (sessionStartedAt.isBefore(
        currentStartedAt.subtract(const Duration(minutes: 1)),
      )) {
        return true;
      }
    }

    return false;
  }

  String _formatKitchenKotBadgeLabel(Map<String, dynamic> group) {
    final resolvedKot = _resolveKitchenKotLabel(group).trim().toUpperCase();
    if (resolvedKot.isEmpty) return '';

    final match = RegExp(r'KOT[-\s]?(\d+)').firstMatch(resolvedKot);
    if (match != null) {
      final parsed = int.tryParse(match.group(1)!);
      final suffix = parsed?.toString().padLeft(2, '0') ?? match.group(1)!;
      return 'KOT-$suffix';
    }

    final compact = resolvedKot.replaceAll(RegExp(r'\s+'), '');
    if (compact.startsWith('KOT') && !compact.contains('-')) {
      final suffix = compact.substring(3);
      if (suffix.isEmpty) return 'KOT';
      final parsed = int.tryParse(suffix);
      final normalized = parsed?.toString().padLeft(2, '0') ?? suffix;
      return 'KOT-$normalized';
    }

    return compact;
  }

  String _formatKitchenAgoLabel(
    DateTime? startedAt, {
    DateTime? endedAt,
    bool includeAgoSuffix = true,
  }) {
    if (startedAt == null) return '--';
    final effectiveEnd = endedAt ?? DateTime.now();
    final diff = effectiveEnd.difference(startedAt);
    final safeSeconds = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    final suffix = includeAgoSuffix ? ' ago' : '';
    if (safeSeconds >= 3600) return '${safeSeconds ~/ 3600}h$suffix';
    if (safeSeconds >= 60) return '${safeSeconds ~/ 60}m$suffix';
    return '${safeSeconds}s$suffix';
  }

  Widget _buildKitchenCombinedOrderCard(Map<String, dynamic> cardData) {
    final group = cardData['group'] as Map<String, dynamic>? ?? const {};
    final items = List<Map<String, dynamic>>.from(
      (cardData['items'] as List?) ?? const [],
    );
    final startedAt = cardData['startedAt'] as DateTime?;
    final alertMeta =
        cardData['alertMeta'] as Map<String, dynamic>? ?? const {};
    final table = group['tableDetails'] ?? {};
    final tableNumber = (table is Map ? table['tableNumber'] : table)
        ?.toString()
        .trim();
    final tableLabel = _formatKitchenTableLabel(tableNumber);
    final kotBadgeLabel = _formatKitchenKotBadgeLabel(group);
    final waiterName = (group['waiterName'] ?? '').toString().trim();
    final createdByName = (group['createdByName'] ?? '').toString().trim();
    final customerName = (group['customerName'] ?? '').toString().trim();
    final normalizedTableLabel = tableLabel.replaceAll('_', '-');
    final showRunningPrefix = _shouldShowKitchenRunningTablePrefix(group);
    final runningTableLabel = showRunningPrefix
        ? 'RUNNING $normalizedTableLabel'
        : normalizedTableLabel;
    final waiterLooksLikeLocation = _isKitchenLocationLikeName(waiterName);
    final effectiveWaiterName = waiterLooksLikeLocation ? '' : waiterName;
    final hasCustomerName =
        customerName.isNotEmpty &&
        customerName.toLowerCase() != 'customer' &&
        customerName.toLowerCase() != 'guest';
    final hasWaiterName =
        effectiveWaiterName.isNotEmpty &&
        effectiveWaiterName.toLowerCase() != 'waiter';
    final waiterLabel = effectiveWaiterName.toUpperCase();
    final customerLabel = customerName.toUpperCase();
    final elapsedLabel = startedAt == null
        ? '0m'
        : (_formatKitchenElapsedTime({
                'createdAt': startedAt.toIso8601String(),
              }, allowBillingFallback: false) ??
              '0m');
    final elapsedColor = _getKitchenElapsedTimeColor({
      'createdAt': startedAt?.toIso8601String(),
    }, allowBillingFallback: false);
    final accentColor =
        (alertMeta['accentColor'] as Color?) ?? const Color(0xFF37474F);
    final badgeColor =
        (alertMeta['badgeColor'] as Color?) ?? const Color(0xFFE0E0E0);
    final badgeTextColor =
        (alertMeta['badgeTextColor'] as Color?) ?? const Color(0xFF424242);
    final surfaceColor =
        (alertMeta['surfaceColor'] as Color?) ?? const Color(0xFFF5F5F5);
    final borderColor =
        (alertMeta['borderColor'] as Color?) ?? const Color(0xFFE0E0E0);
    final alertLabel = (alertMeta['label'] ?? 'NEW').toString();
    const commonPersonColor = Color(0xFF263238);

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  runningTableLabel,
                                  style: const TextStyle(
                                    color: Color(0xFFFFD54F),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ),
                              if (kotBadgeLabel.isNotEmpty)
                                const SizedBox(width: 6),
                              if (kotBadgeLabel.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF263238),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    kotBadgeLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            alertLabel,
                            style: TextStyle(
                              color: badgeTextColor,
                              fontWeight: FontWeight.w900,
                              fontSize: 11,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            TextSpan(
                              children: [
                                if (hasCustomerName) ...[
                                  const TextSpan(
                                    text: 'CUSTOMER: ',
                                    style: TextStyle(
                                      color: commonPersonColor,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  TextSpan(
                                    text: customerLabel,
                                    style: const TextStyle(
                                      color: commonPersonColor,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                                if (hasCustomerName && hasWaiterName)
                                  const TextSpan(
                                    text: ' | ',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                    ),
                                  ),
                                if (hasWaiterName) ...[
                                  const TextSpan(
                                    text: 'WAITER: ',
                                    style: TextStyle(
                                      color: commonPersonColor,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  TextSpan(
                                    text: waiterLabel,
                                    style: const TextStyle(
                                      color: commonPersonColor,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                                if (!hasCustomerName && !hasWaiterName)
                                  const TextSpan(
                                    text: 'CUSTOMER: WALK-IN',
                                    style: TextStyle(
                                      color: commonPersonColor,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: elapsedColor,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            elapsedLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Container(
              width: double.infinity,
              color: const Color(0xFFFAFAFA),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                children: [
                  for (int i = 0; i < items.length; i++)
                    _buildKitchenCombinedOrderLine(
                      items[i],
                      fallbackStartedAt: group['createdAt'],
                      quantityColor: accentColor,
                      showDivider: i != items.length - 1,
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(12),
                  bottomRight: Radius.circular(12),
                ),
                border: Border(
                  top: BorderSide(color: Colors.black.withValues(alpha: 0.07)),
                ),
              ),
              child: _buildKitchenCombinedOrderActions(alertLabel: alertLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKitchenCombinedOrderLine(
    Map<String, dynamic> item, {
    dynamic fallbackStartedAt,
    required Color quantityColor,
    required bool showDivider,
  }) {
    final product = item['product'];
    final rawName =
        (item['name'] ?? (product is Map ? product['name'] : null) ?? 'Item')
            .toString();
    final unit = (product is Map ? product['unit'] : null)?.toString() ?? '';
    final productName = _formatKitchenProductName(
      (unit.isNotEmpty ? '$rawName ($unit)' : rawName).toUpperCase(),
    );
    final instruction = _resolveKitchenItemInstruction(item, product);
    final quantity = _resolveKitchenItemQuantity(item);
    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    final isPreparedStyleStatus = status == 'prepared' || status == 'confirmed';
    final isFinalized =
        isPreparedStyleStatus || status == 'delivered' || status == 'served';
    final isPrepared = isPreparedStyleStatus;
    final isCancelled = status == 'cancelled' || status == 'canceled';
    final elapsedLabel =
        _formatKitchenElapsedTime(item, fallbackStartedAt: fallbackStartedAt) ??
        '--';
    final elapsedColor = _getKitchenElapsedTimeColor(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final startedAt = _parseKitchenOrderStartedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final finalizedAt = _parseKitchenOrderFinalizedAt(item);
    final startedLabel = startedAt == null
        ? '--:--'
        : DateFormat('HH:mm').format(startedAt);
    final agoLabel = _formatKitchenAgoLabel(
      startedAt,
      endedAt: finalizedAt,
      includeAgoSuffix: finalizedAt == null,
    );
    final preparedByValue = _readKitchenMapValueByAliases(item, [
      'preparedBy',
      'preparedByName',
      'prepared_by',
      'preparedByUser',
      'preparedByStaff',
    ]);
    final confirmedByValue = _readKitchenMapValueByAliases(item, [
      'confirmedBy',
      'confirmedByName',
      'confirmed_by',
      'confirmedByUser',
      'confirmedByStaff',
    ]);
    final preparedByName = _extractKitchenPersonName(preparedByValue);
    final confirmedByName = _extractKitchenPersonName(confirmedByValue);
    final showPreparedBy = isFinalized;

    String preparedByLabel = '--';
    if (preparedByName != null && preparedByName.trim().isNotEmpty) {
      preparedByLabel = preparedByName.trim().toUpperCase();
      if (confirmedByName != null && confirmedByName.trim().isNotEmpty) {
        preparedByLabel += ' & ${confirmedByName.trim().toUpperCase()}';
      }
    } else if (confirmedByName != null && confirmedByName.trim().isNotEmpty) {
      preparedByLabel = confirmedByName.trim().toUpperCase();
    }
    final selectionKey = item['selectionKey']?.toString();
    final isSelected =
        selectionKey != null && _selectedKitchenItemKeys.contains(selectionKey);
    final shouldStrike = isSelected || isFinalized || isCancelled;
    final quantityDisplayColor = isCancelled
        ? const Color(0xFFC62828)
        : isFinalized
        ? const Color(0xFF8E8E8E)
        : quantityColor;
    final productDisplayColor = isCancelled
        ? const Color(0xFFC62828)
        : isFinalized
        ? const Color(0xFF8E8E8E)
        : const Color(0xFF212121);
    final metaIconColor = isCancelled
        ? const Color(0xFFE57373)
        : isFinalized
        ? const Color(0xFFB0B0B0)
        : elapsedColor;
    final metaTextColor = isCancelled
        ? const Color(0xFFE57373)
        : isFinalized
        ? const Color(0xFFB0B0B0)
        : elapsedColor;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      // Combined page is read-only: do not allow status updates from here.
      onTap: null,
      onDoubleTap: null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${quantity}x',
                  style: TextStyle(
                    color: quantityDisplayColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 34,
                    height: 1,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: productDisplayColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                      decoration: shouldStrike
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                      decorationThickness: 2.0,
                      decorationColor: isCancelled
                          ? const Color(0xFFC62828)
                          : isPrepared
                          ? const Color(0xFF9E9E9E)
                          : const Color(0xFF2E7D32),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (isCancelled)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFC62828),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: const Text(
                      'CANCELLED',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 10,
                        letterSpacing: 0.8,
                      ),
                    ),
                  )
                else if (shouldStrike)
                  Icon(
                    Icons.check_circle_rounded,
                    color: isPrepared
                        ? const Color(0xFF6BAE95)
                        : const Color(0xFF2E7D32),
                    size: 22,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.access_time_rounded,
                  size: 12,
                  color: Colors.grey[500],
                ),
                const SizedBox(width: 4),
                Text(
                  startedLabel,
                  style: TextStyle(
                    color: Colors.grey[500],
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.timer_outlined, size: 12, color: metaIconColor),
                const SizedBox(width: 4),
                Text(
                  agoLabel,
                  style: TextStyle(
                    color: metaTextColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  elapsedLabel,
                  style: TextStyle(
                    color: metaTextColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
                if (showPreparedBy) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      preparedByLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: metaTextColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (instruction != null && instruction.isNotEmpty) ...[
              const SizedBox(height: 7),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F1F1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'SPECIAL: $instruction',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFC62828),
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
            if (showDivider) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: Colors.black.withValues(alpha: 0.08)),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildKitchenCombinedOrderActions({required String alertLabel}) {
    if (alertLabel == 'PREPARING') {
      return _buildKitchenCombinedActionButton(
        label: 'PREAPARING',
        icon: Icons.check_circle_outline_rounded,
        backgroundColor: const Color(0xFFF4BC00),
        foregroundColor: const Color(0xFF1E1E1E),
        onTap: null,
      );
    }

    String label = 'START PREPPING';
    IconData icon = Icons.play_arrow_rounded;
    Color bg = const Color(0xFF1D1D25);
    Color fg = Colors.white;

    if (alertLabel == 'DELAYED') {
      label = 'EXPEDITE IMMEDIATELY';
      icon = Icons.flash_on_rounded;
      bg = const Color(0xFFC9181D);
    } else if (alertLabel == 'ALL DONE') {
      label = 'ALL DONE';
      icon = Icons.check_circle_rounded;
      bg = const Color(0xFF2E7D32);
    } else if (alertLabel == 'WAITING') {
      label = 'START PREPPING';
      icon = Icons.play_arrow_rounded;
      bg = const Color(0xFF1D1D25);
    }

    return _buildKitchenCombinedActionButton(
      label: label,
      icon: icon,
      backgroundColor: bg,
      foregroundColor: fg,
      onTap: null,
    );
  }

  Widget _buildKitchenCombinedActionButton({
    required String label,
    required IconData icon,
    required Color backgroundColor,
    required Color foregroundColor,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      height: 44,
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: foregroundColor, size: 15),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foregroundColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 10,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleKitchenCombinedCardAction({required String action}) {
    if (!mounted) return;

    switch (action) {
      case 'complete':
      case 'complete_order':
        _showKitchenCombinedSnack('Double tap an item to mark prepared.');
        break;
      case 'expedite':
        _showKitchenCombinedSnack(
          'Expedite alert acknowledged for this table.',
          color: const Color(0xFFC62828),
        );
        break;
      case 'done':
        _showKitchenCombinedSnack(
          'All items are prepared for this table.',
          color: const Color(0xFF2E7D32),
        );
        break;
      default:
        _showKitchenCombinedSnack(
          'Start prepping with a double tap on an item.',
        );
    }
  }

  void _showKitchenCombinedSnack(String message, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _handleStockFooterSelection(StockFooterTab tab) {
    if (AttendanceManager.isAttendanceMandatoryRole(_userRole) && !AttendanceManager.isPunchedIn) {
      _redirectToProfileGate();
      return;
    }
    switch (tab) {
      case StockFooterTab.home:
        if (_isChef) {
          setState(() {
            _stockTabSelected = 2;
            HomeScreen.activeStockTab = 2;
          });
        }
        break;
      case StockFooterTab.live:
        if (_isChef) {
          setState(() {
            _stockTabSelected = 1;
            HomeScreen.activeStockTab = 1;
          });
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const BranchListPage(),
            ),
          );
        }
        break;
      case StockFooterTab.stock:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const StockTicketListScreen(),
          ),
        ).then((_) {
          if (mounted && _isChef) {
            setState(() {
              _stockTabSelected = HomeScreen.activeStockTab;
            });
          }
        });
        break;
      case StockFooterTab.invoice:
        Navigator.push(
          context,
          smoothPageRoute(
            SupervisorInvoicePage(
              userRole: _userRole,
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              chatBadgeCount: _chatUnreadCount,
            ),
          ),
        );
        break;
      case StockFooterTab.review:
        Navigator.push(
          context,
          smoothPageRoute(
            ReviewListScreen(
              showKitchenFooter: true,
              onKotTap: _returnToKitchenKotFromNestedScreen,
              onStockTap: _openKitchenStockFromNestedScreen,
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'STOCK',
              branchId: _userBranchId,
              companyIds: _managerCompanyIds,
              userRole: _userRole,
              categoryIds: _isChef ? {..._userKitchenCategoryIds, ..._userStockCategoryIds}.toList() : null,
            ),
          ),
        ).then((_) {
          _fetchReviewsCount();
          if (mounted && _isChef) {
            setState(() {
              _stockTabSelected = HomeScreen.activeStockTab;
            });
          }
        });
        break;
      case StockFooterTab.chat:
        Navigator.push(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: _returnToKitchenKotFromNestedScreen,
              onStockTap: _openKitchenStockFromNestedScreen,
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'STOCK',
              isStoreKeeper: _isStoreKeeper,
              branchId: _userBranchId,
              userRole: _userRole,
            ),
          ),
        ).then((_) {
          _fetchChatUnreadCount();
          if (mounted && _isChef) {
            setState(() {
              _stockTabSelected = HomeScreen.activeStockTab;
            });
          }
        });
        break;
    }
  }

  void _handleKitchenFooterSelection(KitchenFooterTab tab) {
    if (AttendanceManager.isAttendanceMandatoryRole(_userRole) && !AttendanceManager.isPunchedIn) {
      _redirectToProfileGate();
      return;
    }
    switch (tab) {
      case KitchenFooterTab.home:
        setState(() {
          _kitchenTabSelected = KitchenFooterTab.home;
        });
        break;
      case KitchenFooterTab.kot:
        if (_kitchenTabSelected == KitchenFooterTab.kot) {
          _toggleKitchenKotView();
        } else {
          setState(() {
            _kitchenTabSelected = KitchenFooterTab.kot;
          });
        }
        break;
      case KitchenFooterTab.stock:
        _showKitchenStockProducts();
        break;
      case KitchenFooterTab.review:
        Navigator.push(
          context,
          smoothPageRoute(
            ReviewListScreen(
              showKitchenFooter: true,
              onKotTap: _returnToKitchenKotFromNestedScreen,
              onStockTap: _openKitchenStockFromNestedScreen,
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'KITCHEN',
              branchId: _userBranchId,
              companyIds: _managerCompanyIds,
              userRole: _userRole,
              categoryIds: _isChef ? {..._userKitchenCategoryIds, ..._userStockCategoryIds}.toList() : null,
            ),
          ),
        ).then((_) {
          _fetchReviewsCount();
        });
        break;
      case KitchenFooterTab.chat:
        Navigator.push(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: _returnToKitchenKotFromNestedScreen,
              onStockTap: _openKitchenStockFromNestedScreen,
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'KITCHEN',
              isStoreKeeper: _isStoreKeeper,
              branchId: _userBranchId,
              userRole: _userRole,
            ),
          ),
        ).then((_) {
          _fetchChatUnreadCount();
        });
        break;
    }
  }

  Future<void> _loadStockAddData() async {
    if (_cachedStockCategories != null && _cachedStockProductsByCategory.isNotEmpty) {
      return;
    }
    setState(() => _isLoadingStockAdd = true);
    try {
      final kitchens = await ApiService.instance.fetchKitchens();
      List<dynamic> targetKitchens = [];
      if (_userKitchenId.isNotEmpty) {
        targetKitchens = kitchens.where((k) {
          final kId = (k['id'] ?? k['_id'])?.toString();
          return kId == _userKitchenId;
        }).toList();
      }
      if (targetKitchens.isEmpty && _userBranchId.isNotEmpty) {
        targetKitchens = kitchens.where((k) {
          final bList = k['branches'] as List?;
          if (bList != null) {
            return bList.any((b) {
              final id = (b is Map ? (b['id'] ?? b['_id']) : b)?.toString();
              return id == _userBranchId;
            });
          }
          final bId = (k['branch'] is Map ? (k['branch']['id'] ?? k['branch']['_id']) : k['branch'])?.toString();
          return bId == _userBranchId;
        }).toList();
      }
      if (targetKitchens.isEmpty) {
        targetKitchens = kitchens;
      }

      final List<String> categoryIds = [];
      for (var kitchen in targetKitchens) {
        final categories = (kitchen['categories'] as List?) ?? [];
        for (var cat in categories) {
          final id = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString();
          if (id != null && !categoryIds.contains(id)) {
            categoryIds.add(id);
          }
        }
      }

      if (categoryIds.isEmpty) return;

      final categoryDocs = await ApiService.instance.fetchCategories(onlyStock: true);
      final products = await ApiService.instance.fetchProducts(categoryIds: categoryIds);

      final filteredCategories = categoryDocs.where((rawCategory) {
        if (rawCategory is! Map) return false;
        final categoryId = (rawCategory['id'] ?? rawCategory['_id'])?.toString();
        return categoryId != null && categoryIds.contains(categoryId);
      }).toList();

      filteredCategories.sort((a, b) {
        final aName = (a['name'] ?? '').toString().toLowerCase();
        final bName = (b['name'] ?? '').toString().toLowerCase();
        return aName.compareTo(bName);
      });

      final groupedProducts = <String, List<dynamic>>{};
      for (final rawProduct in products) {
        if (rawProduct is! Map) continue;
        String categoryId = '';
        final category = rawProduct['category'];
        if (category is Map) {
          categoryId = (category['id'] ?? category['_id'] ?? category['value'])?.toString().trim() ?? '';
        } else if (category != null) {
          categoryId = category.toString().trim();
        }
        if (categoryId.isEmpty) continue;
        groupedProducts.putIfAbsent(categoryId, () => []);
        groupedProducts[categoryId]!.add(rawProduct);
      }

      for (final entries in groupedProducts.values) {
        entries.sort((a, b) {
          final aName = ((a is Map ? a['name'] : null) ?? '').toString().toLowerCase();
          final bName = ((b is Map ? b['name'] : null) ?? '').toString().toLowerCase();
          return aName.compareTo(bName);
        });
      }

      setState(() {
        _cachedStockCategories = filteredCategories;
        _cachedStockProductsByCategory.clear();
        _cachedStockProductsByCategory.addAll(groupedProducts);
      });
    } catch (e) {
      debugPrint('Error loading Stock Add data: $e');
    } finally {
      setState(() => _isLoadingStockAdd = false);
    }
  }

  Future<void> _loadRawMaterialData() async {
    if (_rawMaterialCategories != null && _rawMaterials != null && _rawMaterialDealers != null) {
      return;
    }
    setState(() => _isLoadingRawMaterial = true);
    try {
      final categories = await ApiService.instance.fetchRawMaterialCategories();
      final products = await ApiService.instance.fetchRawMaterials();
      final dealers = await ApiService.instance.fetchRawMaterialDealers();
      
      const storage = FlutterSecureStorage();
      List<String> companyIds = [];
      
      final profile = await ApiService.instance.fetchUserProfile();
      final profileCompany = profile['company'];
      if (profileCompany != null) {
        if (profileCompany is Map) {
          final cId = profileCompany['id']?.toString();
          if (cId != null && cId.isNotEmpty) companyIds.add(cId);
        } else if (profileCompany is String && profileCompany.isNotEmpty) {
          companyIds.add(profileCompany);
        }
      }

      if (companyIds.isEmpty) {
        final skCompaniesStr = await storage.read(key: 'userStorekeeperCompanies');
        if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
          companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
        }
      }
      if (companyIds.isEmpty) {
        final branchId = await storage.read(key: 'userBranchId');
        if (branchId != null && branchId.isNotEmpty) {
          final branches = await ApiService.instance.fetchBranches();
          final currentBranch = branches.firstWhere(
            (b) => b['id']?.toString() == branchId,
            orElse: () => null,
          );
          if (currentBranch != null) {
            final companyObj = currentBranch['company'];
            String? defaultCompanyId;
            if (companyObj is Map) {
              defaultCompanyId = companyObj['id']?.toString();
            } else if (companyObj is String) {
              defaultCompanyId = companyObj;
            }
            if (defaultCompanyId != null) {
              companyIds.add(defaultCompanyId);
            }
          }
        }
      }

      var filteredCategories = categories;
      if (companyIds.isNotEmpty) {
        filteredCategories = categories.where((cat) {
          final catCompanies = cat['company'];
          if (catCompanies is List) {
            return catCompanies.any((c) {
              final cId = c is Map ? c['id']?.toString() : c?.toString();
              return cId != null && companyIds.contains(cId);
            });
          }
          return false;
        }).toList();
      }

      setState(() {
        _rawMaterialCategories = filteredCategories;
        _rawMaterials = products;
        _rawMaterialDealers = dealers;
        if (dealers.isNotEmpty) {
          _selectedRawMaterialDealerId = dealers.first['id']?.toString();
        }
      });
    } catch (e) {
      debugPrint('Error loading Raw Material data: $e');
    } finally {
      setState(() => _isLoadingRawMaterial = false);
    }
  }

  Future<String?> _getPlaceholderMediaId() async {
    if (_cachedPlaceholderMediaId != null) return _cachedPlaceholderMediaId;
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      if (token == null) return null;

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/placeholder.png');
      if (!await file.exists()) {
        await file.writeAsBytes([
          137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
          0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
          120, 156, 99, 96, 64, 0, 0, 0, 2, 0, 1, 73, 175, 168, 116, 0, 0, 0, 0,
          73, 69, 78, 68, 174, 66, 96, 130
        ]);
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiService.baseUrl}/media?prefix=dummy_rm'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['alt'] = 'System Placement Placeholder';
      request.files.add(http.MultipartFile(
        'file',
        file.readAsBytes().asStream(),
        file.lengthSync(),
        filename: 'placeholder.png',
        contentType: MediaType('image', 'png'),
      ));

      final response = await request.send();
      if (response.statusCode == 201 || response.statusCode == 200) {
        final body = await response.stream.bytesToString();
        final data = jsonDecode(body);
        _cachedPlaceholderMediaId = data['doc']['id'];
        return _cachedPlaceholderMediaId;
      }
    } catch (e) {
      debugPrint('Error uploading placeholder: $e');
    }
    return null;
  }

  Future<void> _placeRawMaterialOrder() async {
    if (_selectedRawMaterialDealerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a dealer first'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_rawMaterialCart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cart is empty'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSubmittingRMOrder = true);

    try {
      final mediaId = await _getPlaceholderMediaId();
      if (mediaId == null) {
        throw Exception('Failed to upload placeholder photos to media collection.');
      }

      const storage = FlutterSecureStorage();
      final skCompaniesStr = await storage.read(key: 'userStorekeeperCompanies');
      List<String> companyIds = [];
      if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
        companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
      }
      if (companyIds.isEmpty) {
        final branchId = await storage.read(key: 'userBranchId');
        if (branchId != null && branchId.isNotEmpty) {
          final branches = await ApiService.instance.fetchBranches();
          final currentBranch = branches.firstWhere(
            (b) => b['id']?.toString() == branchId,
            orElse: () => null,
          );
          if (currentBranch != null) {
            final companyObj = currentBranch['company'];
            String? defaultCompanyId;
            if (companyObj is Map) {
              defaultCompanyId = companyObj['id']?.toString();
            } else if (companyObj is String) {
              defaultCompanyId = companyObj;
            }
            if (defaultCompanyId != null) {
              companyIds.add(defaultCompanyId);
            }
          }
        }
      }

      if (companyIds.isEmpty) {
        throw Exception('No company code associated with your account.');
      }
      final companyId = companyIds.first;

      final List<Map<String, dynamic>> rawMaterialsListData = [];
      for (var entry in _rawMaterialCart.entries) {
        rawMaterialsListData.add({
          'rawMaterial': entry.key,
          'quantity': entry.value,
          'totalAmount': 0.0,
        });
      }

      final payload = {
        'dealer': _selectedRawMaterialDealerId,
        'company': companyId,
        'bills': [
          {
            'amount': 0.0,
            'invoiceNumber': 'RM-${DateTime.now().millisecondsSinceEpoch}',
          }
        ],
        'total': 0.0,
        'billCopyPhoto': mediaId,
        'deliveryPersonPhoto': mediaId,
        'productsPhoto': [mediaId],
        'rawMaterialsList': rawMaterialsListData,
        'date': DateTime.now().toUtc().toIso8601String(),
        'createdBy': _userId,
        'createdByName': (await storage.read(key: 'userName')) ?? 'Unknown',
        'createdByRole': (await storage.read(key: 'userRole')) ?? 'storekeeper',
      };

      await ApiService.instance.createRawMaterialBilling(payload);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Raw Material order placed successfully!'), backgroundColor: Colors.green),
      );

      setState(() {
        _rawMaterialCart.clear();
        _selectedRawMaterialCategoryId = null;
        _selectedRawMaterialCategoryName = '';
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to place order: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isSubmittingRMOrder = false);
    }
  }

  Future<void> _placeStockOrder() async {
    if (_userBranchId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No branch associated with your user'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_stockAddCart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cart is empty'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSubmittingStockOrder = true);

    try {
      final List<Map<String, dynamic>> itemsData = [];
      for (var entry in _stockAddCart.entries) {
        final productId = entry.key;
        final qty = entry.value;

        String pName = 'Unknown Product';
        if (_cachedStockProductsByCategory.isNotEmpty) {
          for (var list in _cachedStockProductsByCategory.values) {
            final found = list.firstWhere(
              (p) => (p['id'] ?? p['_id'])?.toString() == productId,
              orElse: () => null,
            );
            if (found != null) {
              pName = (found['name'] ?? 'Unknown').toString();
              break;
            }
          }
        }

        itemsData.add({
          'product': productId,
          'name': pName,
          'inStock': 0.0,
          'requiredQty': qty,
        });
      }

      final payload = {
        'branch': _userBranchId,
        'deliveryDate': DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String(),
        'items': itemsData,
      };

      await ApiService.instance.createStockOrder(payload);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stock order submitted successfully!'), backgroundColor: Colors.green),
      );

      setState(() {
        _stockAddCart.clear();
        _selectedStockAddCategoryId = null;
        _selectedStockAddCategoryName = '';
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to submit stock order: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isSubmittingStockOrder = false);
    }
  }

  Future<double?> _showWeightDialog(String productName, String unit) async {
    final TextEditingController controller = TextEditingController();
    return await showDialog<double>(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.grey[900],
          title: Text(
            'Enter Quantity for $productName ($unit)',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: Colors.white),
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'e.g. 1.5',
              hintStyle: const TextStyle(color: Colors.grey),
              labelText: 'Quantity ($unit)',
              labelStyle: const TextStyle(color: Colors.white70),
              enabledBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: Colors.white54),
              ),
              focusedBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: Colors.white),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () {
                final val = double.tryParse(controller.text.trim());
                if (val != null && val > 0) {
                  Navigator.pop(context, val);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid quantity'), backgroundColor: Colors.red),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
              child: const Text('Add', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  String? _resolveProductImageUrl(dynamic product) {
    if (product == null) return null;
    if (product is Map) {
      final imageUrl = _resolveKitchenProductImageUrl(product);
      if (imageUrl != null) return imageUrl;
    }
    return null;
  }

  String? _resolveRawMaterialImageUrl(dynamic rm) {
    if (rm == null) return null;
    if (rm is Map) {
      final images = rm['images'];
      if (images is List && images.isNotEmpty) {
        final firstImageObj = images.first;
        if (firstImageObj is Map) {
          final imageVal = firstImageObj['image'];
          final extracted = _extractKitchenImageUrl(imageVal);
          if (extracted != null) {
            if (extracted.startsWith('http')) {
              return extracted;
            }
            return 'https://bfc.theblackforestcakes.com$extracted';
          }
        }
      }
    }
    return null;
  }

  Widget _buildStockHeader() {
    final isChef = _isChef;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Row(
        children: [
          if (!isChef) ...[
            Expanded(child: _buildStockHeaderButton('STOCK ORDER', 0)),
            const SizedBox(width: 8),
            Expanded(child: _buildStockHeaderButton('STOCK LIVE', 1)),
            const SizedBox(width: 8),
          ],
          Expanded(child: _buildStockHeaderButton('RAW MATERIAL', 2)),
        ],
      ),
    );
  }

  Widget _buildStockHeaderButton(String title, int tabIndex) {
    final isSelected = _stockTabSelected == tabIndex;
    return GestureDetector(
      onTap: () {
        setState(() {
          _stockTabSelected = tabIndex;
        });
        if (tabIndex == 0) {
          _loadStockAddData();
        } else if (tabIndex == 2) {
          _loadRawMaterialData();
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.grey[100],
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? Colors.black : Colors.grey.shade300,
            width: 1,
          ),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.black87,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildStockAddView() {
    if (_isLoadingStockAdd) {
      return const Center(child: CircularProgressIndicator());
    }

    final categories = (_cachedStockCategories ?? []).cast<Map<String, dynamic>>();

    if (_selectedStockAddCategoryId == null) {
      if (categories.isEmpty) {
        return const Center(
          child: Text('No categories found.', style: TextStyle(color: Colors.grey)),
        );
      }
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 0.65,
        ),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final cat = categories[index];
          final catId = (cat['id'] ?? cat['_id'])?.toString() ?? '';
          final catName = (cat['name'] ?? 'Unknown').toString();
          final imageUrl = _resolveKitchenCategoryImageUrl(cat);

          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedStockAddCategoryId = catId;
                _selectedStockAddCategoryName = catName;
              });
            },
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE5E7EB)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: imageUrl != null
                          ? Image.network(imageUrl, fit: BoxFit.cover)
                          : Container(
                              color: Colors.grey[100],
                              child: const Icon(Icons.category, color: Colors.grey, size: 40),
                            ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      color: Colors.black,
                      child: Text(
                        catName,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          letterSpacing: 0.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } else {
      final allProducts = _cachedStockProductsByCategory[_selectedStockAddCategoryId!] ?? [];
      final filtered = allProducts.where((p) {
        if (_stockAddSearchQuery.isEmpty) return true;
        final name = (p['name'] ?? '').toString().toLowerCase();
        return name.contains(_stockAddSearchQuery.toLowerCase());
      }).toList();

      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                  onPressed: () {
                    setState(() {
                      _selectedStockAddCategoryId = null;
                      _selectedStockAddCategoryName = '';
                    });
                  },
                ),
                Text(
                  _selectedStockAddCategoryName.toUpperCase(),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              onChanged: (val) {
                setState(() {
                  _stockAddSearchQuery = val;
                });
              },
              decoration: InputDecoration(
                hintText: 'Search stock products...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                fillColor: Colors.grey[100],
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No products found.'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.65,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final product = filtered[index];
                      final productId = (product['id'] ?? product['_id'])?.toString() ?? '';
                      final pName = (product['name'] ?? 'Unknown').toString();
                      final unit = product['defaultPriceDetails']?['unit']?.toString() ?? 'pcs';
                      final isKg = unit.toLowerCase().contains('kg');
                      final cartQty = _stockAddCart[productId] ?? 0.0;
                      
                      return GestureDetector(
                        onTap: () async {
                          if (isKg) {
                            final qty = await _showWeightDialog(pName, unit);
                            if (qty != null) {
                              setState(() {
                                _stockAddCart[productId] = qty;
                              });
                            }
                          } else {
                            setState(() {
                              _stockAddCart[productId] = cartQty + 1.0;
                            });
                          }
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: cartQty > 0 ? Colors.green.shade400 : const Color(0xFFE5E7EB),
                              width: cartQty > 0 ? 2 : 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.04),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: Builder(
                                        builder: (context) {
                                          final imgUrl = _resolveProductImageUrl(product);
                                          return imgUrl != null
                                              ? Image.network(
                                                  imgUrl,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) => Container(
                                                    color: Colors.grey[100],
                                                    child: const Icon(Icons.shopping_bag_outlined, color: Colors.grey, size: 40),
                                                  ),
                                                )
                                              : Container(
                                                  color: Colors.grey[100],
                                                  child: const Icon(Icons.shopping_bag_outlined, color: Colors.grey, size: 40),
                                                );
                                        },
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                      color: Colors.black,
                                      child: Text(
                                        unit.isNotEmpty ? '$pName ($unit)' : pName,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          letterSpacing: 0.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (cartQty > 0)
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.green,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      cartQty == cartQty.floorToDouble() ? '${cartQty.toInt()}' : cartQty.toStringAsFixed(1),
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_stockAddCart.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 10,
                      offset: const Offset(0, -3),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _isSubmittingStockOrder ? null : _placeStockOrder,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _isSubmittingStockOrder
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white))
                      : Text('SUBMIT STOCK ORDER (${_stockAddCart.length} ITEMS)', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ),
        ],
      );
    }
  }

  Widget _buildRawMaterialView() {
    if (_isLoadingRawMaterial) {
      return const Center(child: CircularProgressIndicator());
    }

    final categories = (_rawMaterialCategories ?? []).cast<Map<String, dynamic>>();

    final width = MediaQuery.of(context).size.width;
    final categoryCrossAxisCount = width > 960 ? 5 : width > 600 ? 4 : 3;

    return Column(
      children: [
        if (!_isChef && _rawMaterialDealers != null && _rawMaterialDealers!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selectedRawMaterialDealerId,
                  isExpanded: true,
                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  items: _rawMaterialDealers!.map((dealer) {
                    final name = dealer['companyName'] ?? dealer['name'] ?? 'Unknown';
                    return DropdownMenuItem<String>(
                      value: dealer['id']?.toString(),
                      child: Text(name.toString()),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() {
                      _selectedRawMaterialDealerId = val;
                    });
                  },
                ),
              ),
            ),
          ),

        Expanded(
          child: _selectedRawMaterialCategoryId == null
              ? (categories.isEmpty
                  ? const Center(child: Text('No categories found for your company.', style: TextStyle(color: Colors.grey)))
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 0.65,
                      ),
                      itemCount: categories.length,
                      itemBuilder: (context, index) {
                        final cat = categories[index];
                        final catId = (cat['id'] ?? cat['_id'])?.toString() ?? '';
                        final catName = (cat['name'] ?? 'Unknown').toString();
                        final imageUrl = _resolveKitchenCategoryImageUrl(cat);

                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedRawMaterialCategoryId = catId;
                              _selectedRawMaterialCategoryName = catName;
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE5E7EB)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: imageUrl != null
                                        ? Image.network(imageUrl, fit: BoxFit.cover)
                                        : Container(
                                            color: Colors.grey[100],
                                            child: const Icon(Icons.category, color: Colors.grey, size: 40),
                                          ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    color: Colors.black,
                                    child: Text(
                                      catName,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        letterSpacing: 0.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ))
              : _buildRawMaterialProductsView(),
        ),

        if (_rawMaterialCart.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: _isSubmittingRMOrder ? null : _placeRawMaterialOrder,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal[700],
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isSubmittingRMOrder
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white))
                    : Text('PLACE RAW MATERIAL ORDER (${_rawMaterialCart.length} ITEMS)', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRawMaterialProductsView() {
    final rawList = (_rawMaterials ?? []).where((p) {
      final category = p['category'];
      String catId = '';
      if (category is Map) {
        catId = (category['id'] ?? category['_id'])?.toString() ?? '';
      } else if (category != null) {
        catId = category.toString();
      }
      return catId == _selectedRawMaterialCategoryId;
    }).toList();

    final filtered = rawList.where((p) {
      if (_rmSearchQuery.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      return name.contains(_rmSearchQuery.toLowerCase());
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                onPressed: () {
                  setState(() {
                    _selectedRawMaterialCategoryId = null;
                    _selectedRawMaterialCategoryName = '';
                  });
                },
              ),
              Text(
                _selectedRawMaterialCategoryName.toUpperCase(),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            onChanged: (val) {
              setState(() {
                _rmSearchQuery = val;
              });
            },
            decoration: InputDecoration(
              hintText: 'Search raw materials...',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.grey[100],
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No products found.'))
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.65,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final product = filtered[index];
                    final productId = (product['id'] ?? product['_id'])?.toString() ?? '';
                    final pName = (product['name'] ?? 'Unknown').toString();
                    final unit = (product['unit'] ?? '').toString();
                    final isKg = unit.toLowerCase().contains('kg');
                    final cartQty = _rawMaterialCart[productId] ?? 0.0;

                    return GestureDetector(
                      onTap: () async {
                        if (isKg) {
                          final qty = await _showWeightDialog(pName, unit);
                          if (qty != null) {
                            setState(() {
                              _rawMaterialCart[productId] = qty;
                            });
                          }
                        } else {
                          setState(() {
                            _rawMaterialCart[productId] = cartQty + 1.0;
                          });
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: cartQty > 0 ? Colors.teal : const Color(0xFFE5E7EB),
                            width: cartQty > 0 ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: Builder(
                                      builder: (context) {
                                        final imgUrl = _resolveRawMaterialImageUrl(product);
                                        return imgUrl != null
                                            ? Image.network(
                                                imgUrl,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => Container(
                                                  color: Colors.grey[100],
                                                  child: const Icon(Icons.restaurant, color: Colors.grey, size: 40),
                                                ),
                                              )
                                            : Container(
                                                color: Colors.grey[100],
                                                child: const Icon(Icons.restaurant, color: Colors.grey, size: 40),
                                              );
                                      },
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    color: Colors.black,
                                    child: Text(
                                      unit.isNotEmpty ? '$pName ($unit)' : pName,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        letterSpacing: 0.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (cartQty > 0)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.teal,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    cartQty == cartQty.floorToDouble() ? '${cartQty.toInt()}' : cartQty.toStringAsFixed(1),
                                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _returnToKitchenKotFromNestedScreen() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openKitchenStockFromNestedScreen() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showKitchenStockProducts();
    });
  }

  Future<void> _showKotCategoryDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final branchId = _userBranchId;
      final kitchens = await ApiService.instance.fetchKitchens();
      List<dynamic> branchKitchens = [];
      if (_userKitchenId.isNotEmpty) {
        branchKitchens = kitchens.where((k) {
          final id = (k['id'] ?? k['_id'])?.toString() ?? '';
          return id == _userKitchenId;
        }).toList();
      } else if (branchId.isNotEmpty) {
        branchKitchens = kitchens.where((k) {
          final bList = k['branches'] as List?;
          if (bList == null) return false;
          return bList.any((b) {
            final id = (b is Map ? (b['id'] ?? b['_id']) : b)?.toString() ?? '';
            return id == branchId;
          });
        }).toList();
      }

      final allChefs = await ApiService.instance.fetchChefs();

      if (mounted) Navigator.pop(context); // Dismiss loading spinner

      if (branchKitchens.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No kitchen assigned to your profile. Please contact admin.')),
          );
        }
        return;
      }

      // Map category ID to assigned chefs' names
      final Map<String, List<String>> categoryToChefsMap = {};
      for (var cDoc in allChefs) {
        final cIdDoc = (cDoc['id'] ?? cDoc['_id'])?.toString() ?? '';
        if (cIdDoc == _userId) continue;
        final cName = (cDoc['name'] ?? cDoc['username'])?.toString() ?? 'Chef';
        final cCats = (cDoc['categories'] as List?) ?? [];
        for (var cat in cCats) {
          final catId = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString() ?? '';
          if (catId.isNotEmpty) {
            categoryToChefsMap.putIfAbsent(catId, () => []).add(cName);
          }
        }
      }

      if (!mounted) return;

      showDialog(
        context: context,
        builder: (dialogContext) {
          int selectedKitchenIndex = 0;
          if (_userKitchenId.isNotEmpty) {
            final idx = branchKitchens.indexWhere((k) {
              final id = (k['id'] ?? k['_id'])?.toString() ?? '';
              return id == _userKitchenId;
            });
            if (idx != -1) selectedKitchenIndex = idx;
          }

          final Set<String> selectedCatIds = Set<String>.from(_userKitchenCategoryIds);

          return StatefulBuilder(
            builder: (context, setDialogState) {
              final activeKitchen = branchKitchens[selectedKitchenIndex];
              final activeKitchenId = (activeKitchen['id'] ?? activeKitchen['_id'])?.toString() ?? '';
              final activeKitchenName = activeKitchen['name']?.toString() ?? 'Kitchen';
              final rawCategories = List<dynamic>.from((activeKitchen['categories'] as List?) ?? []);

              // Sort categories: assigned first (mine first, others next), unassigned after
              rawCategories.sort((a, b) {
                final aId = (a is Map ? (a['id'] ?? a['_id']) : a)?.toString() ?? '';
                final bId = (b is Map ? (b['id'] ?? b['_id']) : b)?.toString() ?? '';

                final aMine = selectedCatIds.contains(aId);
                final bMine = selectedCatIds.contains(bId);

                final aOthers = categoryToChefsMap[aId]?.isNotEmpty ?? false;
                final bOthers = categoryToChefsMap[bId]?.isNotEmpty ?? false;

                final aPriority = aMine ? 0 : (aOthers ? 1 : 2);
                final bPriority = bMine ? 0 : (bOthers ? 1 : 2);

                if (aPriority != bPriority) return aPriority.compareTo(bPriority);

                final aName = (a is Map ? (a['name']?.toString() ?? '') : '').toLowerCase();
                final bName = (b is Map ? (b['name']?.toString() ?? '') : '').toLowerCase();
                return aName.compareTo(bName);
              });

              return AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Select KOT Categories',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose categories to receive KOT orders',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (branchKitchens.length > 1) ...[
                        const Text(
                          'Select Kitchen:',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: List.generate(branchKitchens.length, (i) {
                              final k = branchKitchens[i];
                              final kName = k['name']?.toString() ?? 'Kitchen ${i + 1}';
                              final isSelected = i == selectedKitchenIndex;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: ChoiceChip(
                                  label: Text(kName),
                                  selected: isSelected,
                                  selectedColor: Colors.teal.shade100,
                                  labelStyle: TextStyle(
                                    color: isSelected ? Colors.teal.shade900 : Colors.black87,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  ),
                                  onSelected: (selected) {
                                    if (selected) {
                                      setDialogState(() {
                                        selectedKitchenIndex = i;
                                      });
                                    }
                                  },
                                ),
                              );
                            }),
                          ),
                        ),
                        const Divider(height: 20),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '$activeKitchenName Categories',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.teal),
                          ),
                          Text(
                            '${rawCategories.length} Total',
                            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (rawCategories.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24.0),
                          child: Center(child: Text('No categories assigned to this kitchen.')),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280),
                          child: Scrollbar(
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: rawCategories.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final cat = rawCategories[index];
                                final catId = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString() ?? '';
                                final catName = cat is Map ? (cat['name']?.toString() ?? 'Category') : 'Category';
                                final isChecked = selectedCatIds.contains(catId);

                                final otherChefs = categoryToChefsMap[catId] ?? [];

                                String chefLabel = 'Unassigned';
                                Color chefLabelColor = Colors.grey;
                                if (otherChefs.isNotEmpty) {
                                  chefLabel = 'Assigned: ${otherChefs.join(', ')}';
                                  chefLabelColor = Colors.orange.shade800;
                                }
                                if (isChecked) {
                                  chefLabel = otherChefs.isNotEmpty
                                      ? 'Assigned to You & ${otherChefs.join(', ')}'
                                      : 'Assigned to You';
                                  chefLabelColor = Colors.green.shade700;
                                }

                                return CheckboxListTile(
                                  value: isChecked,
                                  activeColor: Colors.teal,
                                  dense: true,
                                  title: Text(
                                    catName,
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                  subtitle: Row(
                                    children: [
                                      Icon(
                                        isChecked ? Icons.check_circle_rounded : Icons.person_outline_rounded,
                                        size: 14,
                                        color: chefLabelColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        chefLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: chefLabelColor,
                                          fontWeight: isChecked ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  ),
                                  onChanged: (bool? val) {
                                    setDialogState(() {
                                      if (val == true) {
                                        selectedCatIds.add(catId);
                                      } else {
                                        selectedCatIds.remove(catId);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      await _saveUserKotCategoryAssignments(
                        activeKitchenId,
                        selectedCatIds.toList(),
                      );
                    },
                    child: const Text('Save Assignments'),
                  ),
                ],
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) Navigator.pop(context);
      debugPrint('DEBUG: Error in _showKotCategoryDialog: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading categories: $e')),
        );
      }
    }
  }

  Future<void> _saveUserKotCategoryAssignments(String kitchenId, List<String> categoryIds) async {
    if (_userId.isEmpty) {
      final savedId = await _storage.read(key: 'userId');
      if (savedId != null && savedId.isNotEmpty) {
        _userId = savedId;
      } else {
        try {
          final profile = await ApiService.instance.fetchUserProfile();
          _userId = (profile['id'] ?? profile['_id'])?.toString() ?? '';
        } catch (_) {}
      }
    }
    if (_userId.isEmpty) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await ApiService.instance.updateUserCategories(
        userId: _userId,
        kitchenId: kitchenId,
        categoryIds: categoryIds,
      );

      await _storage.write(key: 'userKitchenId', value: kitchenId);
      await _storage.write(key: 'userKitchenCategoryIds', value: categoryIds.join(','));

      try {
        final allCats = await ApiService.instance.fetchCategories();
        final selectedNames = allCats
            .where((cat) {
              final id = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString() ?? '';
              return categoryIds.contains(id);
            })
            .map((cat) => (cat is Map ? cat['name'] : '')?.toString() ?? '')
            .where((name) => name.isNotEmpty)
            .toList();
        await _storage.write(key: 'userKitchenCategoryNames', value: selectedNames.join(','));
        await _storage.write(key: 'userKitchenOnlyCategoryNames', value: selectedNames.join(','));
      } catch (_) {}

      if (mounted) {
        setState(() {
          _userKitchenId = kitchenId;
          _userKitchenCategoryIds = categoryIds;
        });
      }

      if (mounted) Navigator.pop(context);

      await _fetchKitchenOrders();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('KOT categories updated successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      debugPrint('DEBUG: Failed to save category assignments: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update categories: $e')),
        );
      }
    }
  }

  Future<void> _showKitchenStockProducts() async {
    String searchQuery = '';
    String? selectedCategoryId;
    String selectedCategoryName = '';

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            if (_cachedStockCategories == null ||
                _cachedStockProductsByCategory.isEmpty) {
              Future.microtask(() async {
                try {
                  final kitchens = await ApiService.instance.fetchKitchens();

                  // Filter kitchens that match the user's specific kitchen first,
                  // then fallback to branch, then finally to all kitchens.
                  List<dynamic> targetKitchens = [];
                  if (_userKitchenId.isNotEmpty) {
                    targetKitchens = kitchens.where((k) {
                      final kId = (k['id'] ?? k['_id'])?.toString();
                      return kId == _userKitchenId;
                    }).toList();
                  }

                  if (targetKitchens.isEmpty && _userBranchId.isNotEmpty) {
                    targetKitchens = kitchens.where((k) {
                      final bList = k['branches'] as List?;
                      if (bList != null) {
                        return bList.any((b) {
                          final id = (b is Map ? (b['id'] ?? b['_id']) : b)?.toString();
                          return id == _userBranchId;
                        });
                      }
                      final bId =
                          (k['branch'] is Map
                                  ? (k['branch']['id'] ?? k['branch']['_id'])
                                  : k['branch'])
                              ?.toString();
                      return bId == _userBranchId;
                    }).toList();
                  }

                  if (targetKitchens.isEmpty) {
                    targetKitchens = kitchens;
                  }

                  final List<String> categoryIds = [];
                  for (var kitchen in targetKitchens) {
                    final categories = (kitchen['categories'] as List?) ?? [];
                    for (var cat in categories) {
                      final id = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)
                          ?.toString();
                      if (id != null && !categoryIds.contains(id)) {
                        categoryIds.add(id);
                      }
                    }
                  }

                  if (categoryIds.isEmpty) {
                    if (context.mounted) Navigator.pop(context);
                    return;
                  }

                  // Resolve company IDs (same pattern as store keeper screens)
                  List<String> companyIds = [];
                  final skCompaniesStr = await _storage.read(key: 'userStorekeeperCompanies');
                  if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
                    companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
                  }

                  if (companyIds.isEmpty && _userBranchId.isNotEmpty) {
                    final List<Map<String, dynamic>> branchesList = _branches.isNotEmpty
                        ? _branches
                        : (await ApiService.instance.fetchBranches()).cast<Map<String, dynamic>>();
                    final currentBranch = branchesList.firstWhere(
                      (b) => (b['id'] ?? b['_id'])?.toString() == _userBranchId,
                      orElse: () => {},
                    );
                    if (currentBranch.isNotEmpty) {
                      final companyObj = currentBranch['company'];
                      String? defaultCompanyId;
                      if (companyObj is Map) {
                        defaultCompanyId = (companyObj['id'] ?? companyObj['_id'])?.toString();
                      } else if (companyObj is String) {
                        defaultCompanyId = companyObj;
                      }
                      if (defaultCompanyId != null && defaultCompanyId.isNotEmpty) {
                        companyIds.add(defaultCompanyId);
                      }
                    }
                  }

                  final categoryDocs = await ApiService.instance
                      .fetchCategories(onlyStock: true);
                  final products = await ApiService.instance.fetchProducts(
                    categoryIds: categoryIds,
                  );

                  final filteredCategories = categoryDocs.where((rawCategory) {
                    if (rawCategory is! Map) return false;
                    final categoryId = (rawCategory['id'] ?? rawCategory['_id'])
                        ?.toString();
                    if (categoryId == null || !categoryIds.contains(categoryId)) {
                      return false;
                    }

                    // Filter by company if resolved
                    if (companyIds.isNotEmpty) {
                      final compList = rawCategory['company'];
                      if (compList is List) {
                        final hasMatch = compList.any((comp) {
                          final compId = (comp is Map ? (comp['id'] ?? comp['_id']) : comp)?.toString();
                          return compId != null && companyIds.contains(compId);
                        });
                        if (!hasMatch) return false;
                      } else if (compList != null) {
                        final compId = (compList is Map ? (compList['id'] ?? compList['_id']) : compList)?.toString();
                        if (compId == null || !companyIds.contains(compId)) {
                          return false;
                        }
                      } else {
                        return false;
                      }
                    }

                    return true;
                  }).toList();

                  filteredCategories.sort((a, b) {
                    final aName = (a['name'] ?? '').toString().toLowerCase();
                    final bName = (b['name'] ?? '').toString().toLowerCase();
                    return aName.compareTo(bName);
                  });

                  final groupedProducts = <String, List<dynamic>>{};
                  for (final rawProduct in products) {
                    if (rawProduct is! Map) continue;

                    String categoryId = '';
                    final category = rawProduct['category'];
                    if (category is Map) {
                      categoryId =
                          (category['id'] ??
                                  category['_id'] ??
                                  category['value'])
                              ?.toString()
                              .trim() ??
                          '';
                    } else if (category is String) {
                      categoryId = category.trim();
                    } else if (category != null) {
                      categoryId = category.toString().trim();
                    }

                    if (categoryId.isEmpty) continue;
                    groupedProducts.putIfAbsent(categoryId, () => []);
                    groupedProducts[categoryId]!.add(rawProduct);
                  }

                  for (final entries in groupedProducts.values) {
                    entries.sort((a, b) {
                      final aName = ((a is Map ? a['name'] : null) ?? '')
                          .toString()
                          .toLowerCase();
                      final bName = ((b is Map ? b['name'] : null) ?? '')
                          .toString()
                          .toLowerCase();
                      return aName.compareTo(bName);
                    });
                  }

                  if (context.mounted) {
                    setSheetState(() {
                      _cachedStockCategories = filteredCategories;
                      _cachedStockProductsByCategory
                        ..clear()
                        ..addAll(groupedProducts);
                    });
                  }
                } catch (e) {
                  if (context.mounted) Navigator.pop(context);
                }
              });
            }

            final categories = (_cachedStockCategories ?? [])
                .cast<Map<String, dynamic>>();
            final selectedProducts = selectedCategoryId == null
                ? <dynamic>[]
                : (_cachedStockProductsByCategory[selectedCategoryId!] ??
                      <dynamic>[]);

            String stockProductId(dynamic rawProduct) {
              if (rawProduct is! Map) return '';
              return (rawProduct['id'] ?? rawProduct['_id'])
                      ?.toString()
                      .trim() ??
                  '';
            }

            String stockProductBranchId(dynamic rawBranch) {
              if (rawBranch is Map) {
                return (rawBranch['id'] ??
                            rawBranch['_id'] ??
                            rawBranch[r'$oid'])
                        ?.toString()
                        .trim() ??
                    '';
              }
              return rawBranch?.toString().trim() ?? '';
            }

            bool stockProductIsOut(dynamic rawProduct) {
              if (rawProduct is! Map) return false;
              final branchId = _userBranchId.trim();
              if (branchId.isNotEmpty) {
                final outOfStockBranches = rawProduct['outOfStockBranches'];
                if (outOfStockBranches is List) {
                  for (final rawBranch in outOfStockBranches) {
                    if (stockProductBranchId(rawBranch) == branchId) {
                      return true;
                    }
                  }
                }
              }

              final isStock = rawProduct['isStock'];
              if (isStock is bool) {
                return !isStock;
              }
              return rawProduct['isOutOfStock'] == true;
            }

            String stockProductName(dynamic rawProduct) {
              if (rawProduct is! Map) return '';
              return (rawProduct['name'] ?? '').toString().toLowerCase();
            }

            final normalizedQuery = searchQuery.trim().toLowerCase();
            final filteredProducts = selectedProducts.where((rawProduct) {
              if (rawProduct is! Map) return false;
              final product = Map<String, dynamic>.from(rawProduct);
              if (normalizedQuery.isEmpty) return true;

              final name = (product['name'] ?? '').toString().toLowerCase();
              final description = (product['description'] ?? '')
                  .toString()
                  .toLowerCase();
              return name.contains(normalizedQuery) ||
                  description.contains(normalizedQuery);
            }).toList();
            filteredProducts.sort((a, b) {
              final aOut = stockProductIsOut(a);
              final bOut = stockProductIsOut(b);
              if (aOut != bOut) {
                return aOut ? -1 : 1;
              }

              if (aOut) {
                final aId = stockProductId(a);
                final bId = stockProductId(b);
                final aOrder = _stockOutOrderByProductId[aId] ?? 1 << 30;
                final bOrder = _stockOutOrderByProductId[bId] ?? 1 << 30;
                if (aOrder != bOrder) {
                  return aOrder.compareTo(bOrder);
                }
              }

              return stockProductName(a).compareTo(stockProductName(b));
            });

            return DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              builder: (context, scrollController) {
                return Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(30),
                    ),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      if (selectedCategoryId != null)
                                        IconButton(
                                          onPressed: () {
                                            setSheetState(() {
                                              selectedCategoryId = null;
                                              selectedCategoryName = '';
                                              searchQuery = '';
                                            });
                                          },
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          icon: const Icon(
                                            Icons.arrow_back_ios_new_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      if (selectedCategoryId != null)
                                        const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          selectedCategoryId == null
                                              ? 'STOCK CATEGORIES'
                                              : selectedCategoryName
                                                    .toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (selectedCategoryId == null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      (_branches.firstWhere(
                                                (b) =>
                                                    (b['id'] ?? b['_id'])
                                                        .toString() ==
                                                    _userBranchId,
                                                orElse: () => {
                                                  'name': 'Branch',
                                                },
                                              )['name'] ??
                                              'Branch')
                                          .toString()
                                          .toUpperCase(),
                                      style: TextStyle(
                                        color: Colors.grey[600],
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                setSheetState(() {
                                  _cachedStockCategories = null;
                                  _cachedStockProductsByCategory.clear();
                                  selectedCategoryId = null;
                                  selectedCategoryName = '';
                                  searchQuery = '';
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.red[50],
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.refresh_rounded,
                                  size: 20,
                                  color: Colors.red,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: _cachedStockCategories == null
                            ? const Center(child: CircularProgressIndicator())
                            : selectedCategoryId == null
                            ? GridView.builder(
                                controller: scrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  18,
                                ),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      mainAxisSpacing: 12,
                                      crossAxisSpacing: 12,
                                      childAspectRatio: 0.85,
                                    ),
                                itemCount: categories.length,
                                itemBuilder: (context, index) {
                                  final category = categories[index];
                                  final categoryId =
                                      (category['id'] ?? category['_id'])
                                          ?.toString()
                                          .trim() ??
                                      '';
                                  final categoryName =
                                      (category['name'] ?? 'CATEGORY')
                                          .toString();
                                  final imageUrl =
                                      _resolveKitchenCategoryImageUrl(category);

                                  return GestureDetector(
                                    onTap: () {
                                      if (categoryId.isEmpty) return;

                                      setSheetState(() {
                                        selectedCategoryId = categoryId;
                                        selectedCategoryName = categoryName;
                                        searchQuery = '';
                                      });
                                    },
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.grey.shade200,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.04,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        children: [
                                          Expanded(
                                            child: ClipRRect(
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                    top: Radius.circular(14),
                                                  ),
                                              child: imageUrl != null
                                                  ? Image.network(
                                                      imageUrl,
                                                      fit: BoxFit.cover,
                                                      width: double.infinity,
                                                      errorBuilder:
                                                          (
                                                            context,
                                                            error,
                                                            stackTrace,
                                                          ) {
                                                            return Container(
                                                              color: Colors
                                                                  .grey[200],
                                                              child: const Icon(
                                                                Icons
                                                                    .inventory_2_rounded,
                                                                color:
                                                                    Colors.grey,
                                                              ),
                                                            );
                                                          },
                                                    )
                                                  : Container(
                                                      color: Colors.grey[200],
                                                      child: const Icon(
                                                        Icons
                                                            .inventory_2_rounded,
                                                        color: Colors.grey,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 10,
                                            ),
                                            child: Text(
                                              categoryName.toUpperCase(),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 11,
                                                letterSpacing: 0.3,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              )
                            : Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 24,
                                    ),
                                    child: TextField(
                                      onChanged: (value) {
                                        setSheetState(() {
                                          searchQuery = value;
                                        });
                                      },
                                      decoration: InputDecoration(
                                        hintText: 'Search products...',
                                        prefixIcon: const Icon(Icons.search),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.grey[100],
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 12,
                                            ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: selectedProducts.isEmpty
                                        ? const Center(
                                            child: Text(
                                              'No products found in this category.',
                                              style: TextStyle(
                                                color: Colors.grey,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          )
                                        : filteredProducts.isEmpty
                                        ? const Center(
                                            child: Text(
                                              'No matching products found.',
                                              style: TextStyle(
                                                color: Colors.grey,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          )
                                        : ListView.separated(
                                            controller: scrollController,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 24,
                                              vertical: 10,
                                            ),
                                            itemCount: filteredProducts.length,
                                            separatorBuilder:
                                                (context, index) =>
                                                    const Divider(height: 32),
                                            itemBuilder: (context, index) {
                                              final product =
                                                  filteredProducts[index];
                                              final name =
                                                  (product['name'] ?? 'N/A')
                                                      .toString()
                                                      .toUpperCase();
                                              final description =
                                                  (product['description'] ?? '')
                                                      .toString();
                                              final productId =
                                                  (product['id'] ??
                                                          product['_id'])
                                                      ?.toString()
                                                      .trim() ??
                                                  '';
                                              final isOutOfStock =
                                                  stockProductIsOut(product);
                                              final isAlerting =
                                                  _stockAlertingProductIds
                                                      .contains(productId);

                                              return Row(
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          name,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 18,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w900,
                                                                height: 1.1,
                                                                color: Color(
                                                                  0xFF1A1A1A,
                                                                ),
                                                              ),
                                                        ),
                                                        if (description
                                                            .isNotEmpty) ...[
                                                          const SizedBox(
                                                            height: 6,
                                                          ),
                                                          Text(
                                                            description,
                                                            style: TextStyle(
                                                              fontSize: 14,
                                                              color: Colors
                                                                  .grey[500],
                                                              height: 1.3,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w500,
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 16),
                                                  _buildOutAlertButton(
                                                    isSending: isAlerting,
                                                    isOutOfStock: isOutOfStock,
                                                    onPressed: () async {
                                                      if (productId.isEmpty) {
                                                        if (context.mounted) {
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            const SnackBar(
                                                              content: Text(
                                                                'Unable to alert this product right now.',
                                                              ),
                                                              backgroundColor:
                                                                  Colors.red,
                                                            ),
                                                          );
                                                        }
                                                        return;
                                                      }

                                                      if (_userBranchId
                                                          .isEmpty) {
                                                        if (context.mounted) {
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            const SnackBar(
                                                              content: Text(
                                                                'No branch found for this kitchen alert.',
                                                              ),
                                                              backgroundColor:
                                                                  Colors.red,
                                                            ),
                                                          );
                                                        }
                                                        return;
                                                      }

                                                      setSheetState(() {
                                                        _stockAlertingProductIds
                                                            .add(productId);
                                                      });

                                                      try {
                                                        await ApiService
                                                            .instance
                                                            .createStockAlert(
                                                              productId:
                                                                  productId,
                                                              branchId:
                                                                  _userBranchId,
                                                            );
                                                        if (context.mounted) {
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            SnackBar(
                                                              content: Text(
                                                                '$name alert sent to branch.',
                                                              ),
                                                              backgroundColor:
                                                                  Colors.green,
                                                            ),
                                                          );
                                                        }
                                                      } catch (e) {
                                                        if (context.mounted) {
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            SnackBar(
                                                              content: Text(
                                                                'Alert failed: $e',
                                                              ),
                                                              backgroundColor:
                                                                  Colors.red,
                                                            ),
                                                          );
                                                        }
                                                      } finally {
                                                        if (mounted) {
                                                          setSheetState(() {
                                                            _stockAlertingProductIds
                                                                .remove(
                                                                  productId,
                                                                );
                                                          });
                                                        } else {
                                                          _stockAlertingProductIds
                                                              .remove(
                                                                productId,
                                                              );
                                                        }
                                                      }
                                                    },
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildOutAlertButton({
    required bool isSending,
    required bool isOutOfStock,
    required Future<void> Function() onPressed,
  }) {
    final backgroundColor = isOutOfStock
        ? const Color(0xFF546E7A)
        : const Color(0xFFD84315);
    final shadowColor = backgroundColor.withValues(alpha: 0.3);
    final label = isSending
        ? 'SENDING'
        : isOutOfStock
        ? 'OUT OF STOCK'
        : 'OUT ALERT';

    return GestureDetector(
      onTap: (isSending || isOutOfStock) ? null : onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: isOutOfStock ? 146 : 118,
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: backgroundColor,
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isSending)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            else
              Icon(
                isOutOfStock
                    ? Icons.block_rounded
                    : Icons.notifications_active_rounded,
                color: Colors.white,
                size: 18,
              ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: isOutOfStock ? 11 : 12,
                  letterSpacing: isOutOfStock ? 0.2 : 0.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleKitchenKotView() {
    if (_kitchenOrders.isEmpty) return;

    final nextIndex = _kitchenViewIndex == 0 ? 1 : 0;

    if (!_kitchenPageController.hasClients) {
      setState(() {
        _kitchenViewIndex = nextIndex;
      });
      return;
    }

    _kitchenPageController.animateToPage(
      nextIndex,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
    );
  }

  Widget _buildKitchenTableSection(Map<String, dynamic> group) {
    final table = group['tableDetails'] ?? {};
    final tableNumber =
        (table is Map ? table['tableNumber'] : table)?.toString() ?? 'N/A';
    final kotNumber = (group['kotNumber'] ?? '').toString().trim();
    final waiterName = (group['waiterName'] ?? 'Waiter').toString().trim();
    final createdByName = (group['createdByName'] ?? '').toString().trim();
    final customerName = (group['customerName'] ?? '').toString().trim();
    final waiterLooksLikeLocation = _isKitchenLocationLikeName(waiterName);
    final effectiveWaiterName = waiterLooksLikeLocation ? '' : waiterName;
    final hasCustomerName =
        customerName.isNotEmpty &&
        customerName.toLowerCase() != 'customer' &&
        customerName.toLowerCase() != 'guest' &&
        !_isKitchenPlaceholderCustomerName(customerName);
    final hasWaiterName =
        effectiveWaiterName.isNotEmpty &&
        effectiveWaiterName.toLowerCase() != 'waiter';
    final List<String> personSubtitleParts = [];
    if (hasCustomerName) {
      personSubtitleParts.add('CUSTOMER: ${customerName.toUpperCase()}');
    }
    if (hasWaiterName) {
      personSubtitleParts.add('WAITER: ${effectiveWaiterName.toUpperCase()}');
    }
    final personSubtitle = personSubtitleParts.isNotEmpty
        ? personSubtitleParts.join(' | ')
        : 'CUSTOMER: WALK-IN';
    final items = (group['items'] as List?) ?? [];
    final gridItems = items
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) {
          final targetStatus = _resolveKitchenTwoGridTargetStatus();
          final status =
              (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';
          return status == targetStatus;
        })
        .toList();
    gridItems.sort((a, b) {
      final aElapsed = _resolveKitchenElapsedSeconds(
        a,
        fallbackStartedAt: group['createdAt'],
        allowBillingFallback: false,
      );
      final bElapsed = _resolveKitchenElapsedSeconds(
        b,
        fallbackStartedAt: group['createdAt'],
        allowBillingFallback: false,
      );
      return (bElapsed ?? -1).compareTo(aElapsed ?? -1);
    });
    final allTimingItems = items.whereType<Map>().map((item) {
      return Map<String, dynamic>.from(item.cast<String, dynamic>());
    }).toList();
    final tableStartedAt = _resolveKitchenEffectiveGroupStartedAt(
      group,
      allTimingItems,
    );
    final tableTimerItem = tableStartedAt == null
        ? null
        : {'createdAt': tableStartedAt.toIso8601String()};
    final startedAtFallback =
        tableStartedAt?.toIso8601String() ?? group['createdAt'];
    final showRunningPrefix = _shouldShowKitchenRunningTablePrefix(group);
    final tableBadgeMainLabel = showRunningPrefix
        ? 'RUNNING TABLE $tableNumber'
        : 'TABLE $tableNumber';

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: RichText(
                        text: TextSpan(
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            letterSpacing: 0.8,
                          ),
                          children: [
                            TextSpan(
                              text: tableBadgeMainLabel,
                              style: const TextStyle(color: Color(0xFFFFD54F)),
                            ),
                            if (kotNumber.isNotEmpty)
                              const TextSpan(
                                text: ' - ',
                                style: TextStyle(color: Colors.white),
                              ),
                            if (kotNumber.isNotEmpty)
                              TextSpan(
                                text: kotNumber,
                                style: const TextStyle(color: Colors.white),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (tableTimerItem != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _getKitchenElapsedTimeColor(tableTimerItem),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.access_time_filled_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _formatKitchenElapsedTime(tableTimerItem) ?? '0s',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  personSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF263238),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<int>(
            valueListenable: AppGridSettings.columnCount,
            builder: (context, colCount, _) {
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: colCount,
                  childAspectRatio: colCount == 3 ? 0.72 : 0.85,
                  crossAxisSpacing: colCount == 3 ? 8 : 16,
                  mainAxisSpacing: colCount == 3 ? 12 : 22,
                ),
                itemCount: gridItems.length,
                itemBuilder: (context, index) {
                  return _buildKitchenOrderCard(
                    gridItems[index],
                    fallbackStartedAt: startedAtFallback,
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  void _showKitchenInfo() {
    final branch = _branches.firstWhere(
      (b) => (b['id'] ?? b['_id']).toString() == _userBranchId,
      orElse: () => {},
    );
    final branchName = branch['name'] ?? 'Unknown Branch';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Kitchen Session Info'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Role: $_userRole'),
            const Divider(),
            Text('Branch Name: $branchName'),
            Text('Branch ID: $_userBranchId'),
            const Divider(),
            const Text(
              'Kitchen Info:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text('ID: $_userKitchenId'),
            Text('Categories: ${_userKitchenCategoryIds.length} loaded'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }

  String? _resolveKitchenCategoryImageUrl(dynamic category) {
    if (category is! Map) return null;

    String? imageUrl;
    imageUrl ??= _extractKitchenImageUrl(category['image']);
    imageUrl ??= _extractKitchenImageUrl(category['thumbnail']);
    imageUrl ??= _extractKitchenImageUrl(category['thumbnailURL']);

    if (imageUrl != null &&
        imageUrl.isNotEmpty &&
        !imageUrl.startsWith('http')) {
      imageUrl = 'https://bfc.theblackforestcakes.com$imageUrl';
    }

    return (imageUrl == null || imageUrl.isEmpty) ? null : imageUrl;
  }

  String? _resolveKitchenProductImageUrl(dynamic product) {
    if (product is! Map) return null;

    String? imageUrl;
    final images = product['images'];
    if (images is List && images.isNotEmpty) {
      for (final entry in images) {
        imageUrl = _extractKitchenImageUrl(entry);
        if (imageUrl != null && imageUrl.isNotEmpty) {
          break;
        }
      }
    }

    imageUrl ??= _extractKitchenImageUrl(product['image']);
    imageUrl ??= _extractKitchenImageUrl(product['thumbnail']);
    imageUrl ??= _extractKitchenImageUrl(product['thumbnailURL']);
    imageUrl ??= _extractKitchenImageUrl(product['featuredImage']);
    imageUrl ??= _extractKitchenImageUrl(product['media']);
    imageUrl ??= _extractKitchenImageUrl(product['photo']);
    imageUrl ??= _resolveKitchenCategoryImageUrl(product['category']);

    if (imageUrl != null &&
        imageUrl.isNotEmpty &&
        !imageUrl.startsWith('http')) {
      imageUrl = 'https://bfc.theblackforestcakes.com$imageUrl';
    }

    return (imageUrl == null || imageUrl.isEmpty) ? null : imageUrl;
  }

  String? _resolveKitchenOrderItemImageUrl(dynamic item) {
    if (item is! Map) return null;

    String? imageUrl;
    imageUrl ??= _extractKitchenImageUrl(item['image']);
    imageUrl ??= _extractKitchenImageUrl(item['thumbnail']);
    imageUrl ??= _extractKitchenImageUrl(item['thumbnailURL']);
    imageUrl ??= _extractKitchenImageUrl(item['productImage']);
    imageUrl ??= _extractKitchenImageUrl(item['imageUrl']);
    imageUrl ??= _resolveKitchenProductImageUrl(item['product']);

    if (imageUrl != null &&
        imageUrl.isNotEmpty &&
        !imageUrl.startsWith('http')) {
      imageUrl = 'https://bfc.theblackforestcakes.com$imageUrl';
    }

    return (imageUrl == null || imageUrl.isEmpty) ? null : imageUrl;
  }

  String? _extractKitchenImageUrl(
    dynamic value, [
    Set<String>? visitedMediaIds,
  ]) {
    final seen = visitedMediaIds ?? <String>{};
    if (value == null) return null;
    if (value is String) {
      final raw = value.trim();
      if (raw.isEmpty || raw.toLowerCase() == 'null') return null;

      // Ignore relation IDs like "67f..." that are not actual URLs/paths.
      final looksLikeMediaId = _isLikelyKitchenMediaId(raw);
      if (looksLikeMediaId) {
        if (seen.contains(raw)) return null;
        seen.add(raw);
        final cachedMedia = _kitchenMediaCacheById[raw];
        if (cachedMedia != null) {
          return _extractKitchenImageUrl(cachedMedia, seen);
        }
        return null;
      }

      if (raw.startsWith('http://') ||
          raw.startsWith('https://') ||
          raw.startsWith('/')) {
        return raw;
      }

      if (raw.startsWith('media/') || raw.startsWith('uploads/')) {
        return '/$raw';
      }

      // For plain filenames (e.g. image.jpg), keep a safe media fallback.
      if (RegExp(r'^[^/]+\.[a-zA-Z0-9]+$').hasMatch(raw)) {
        return '/media/$raw';
      }

      return null;
    }
    if (value is Map) {
      final direct = value['url']?.toString();
      if (direct != null && direct.isNotEmpty) return direct;
      final thumbnail = value['thumbnailURL']?.toString();
      if (thumbnail != null && thumbnail.isNotEmpty) return thumbnail;
      final src = value['src']?.toString();
      if (src != null && src.isNotEmpty) return src;
      final filename = value['filename']?.toString();
      if (filename != null && filename.isNotEmpty) return '/media/$filename';

      final relationId = (value['id'] ?? value['_id'])?.toString().trim() ?? '';
      if (relationId.isNotEmpty && _isLikelyKitchenMediaId(relationId)) {
        if (seen.contains(relationId)) return null;
        seen.add(relationId);
        final cachedMedia = _kitchenMediaCacheById[relationId];
        if (cachedMedia != null) {
          final resolved = _extractKitchenImageUrl(cachedMedia, seen);
          if (resolved != null && resolved.isNotEmpty) return resolved;
        }
      }

      return _extractKitchenImageUrl(value['image'], seen);
    }
    return null;
  }

  String _formatKitchenProductName(String rawName) {
    final normalized = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    return normalized.isEmpty ? rawName : normalized;
  }

  String _resolveKitchenKotLabel(dynamic billing) {
    if (billing is! Map) return '';

    final rawKot =
        (billing['kotNumber'] ??
                billing['kotNo'] ??
                billing['invoiceNumber'] ??
                billing['orderNumber'])
            ?.toString()
            .trim() ??
        '';

    if (rawKot.isEmpty) return '';

    final upperKot = rawKot.toUpperCase();
    final kotMatch = RegExp(r'(KOT[-\s]?\d+)$').firstMatch(upperKot);
    if (kotMatch != null) {
      return kotMatch.group(1)!.replaceAll(' ', '');
    }

    if (upperKot.startsWith('KOT')) {
      return upperKot.replaceAll(' ', '');
    }

    final lastPart = rawKot.split('-').last.trim().toUpperCase();
    return lastPart.startsWith('KOT') ? lastPart.replaceAll(' ', '') : '';
  }

  String? _normalizeKitchenInstruction(dynamic value) {
    if (value == null) return null;

    if (value is String) {
      final normalized = value.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.isEmpty || normalized.toLowerCase() == 'null') {
        return null;
      }
      return normalized.toUpperCase();
    }

    if (value is List) {
      final parts = value
          .map(_normalizeKitchenInstruction)
          .whereType<String>()
          .toList();
      if (parts.isEmpty) return null;
      return parts.join(', ');
    }

    if (value is Map) {
      final candidates = [
        value['instruction'],
        value['instructions'],
        value['note'],
        value['notes'],
        value['remark'],
        value['remarks'],
        value['comment'],
        value['comments'],
        value['text'],
        value['label'],
        value['name'],
      ];

      for (final candidate in candidates) {
        final normalized = _normalizeKitchenInstruction(candidate);
        if (normalized != null) return normalized;
      }
    }

    return null;
  }

  String? _resolveKitchenItemInstruction(dynamic item, dynamic product) {
    final candidates = <dynamic>[
      if (item is Map) ...[
        item['instruction'],
        item['instructions'],
        item['note'],
        item['notes'],
        item['remark'],
        item['remarks'],
        item['comment'],
        item['comments'],
        item['specialInstruction'],
        item['specialInstructions'],
        item['customerNote'],
        item['customerNotes'],
        item['description'],
      ],
      if (product is Map) ...[
        product['instruction'],
        product['instructions'],
        product['note'],
        product['notes'],
      ],
    ];

    for (final candidate in candidates) {
      final normalized = _normalizeKitchenInstruction(candidate);
      if (normalized != null) return normalized;
    }

    return null;
  }

  String? _extractKitchenPersonName(dynamic value) {
    if (value == null) return null;

    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      if (RegExp(r'^[a-f0-9]{24}$', caseSensitive: false).hasMatch(trimmed)) {
        return null;
      }
      if (trimmed.contains('@')) {
        final prefix = trimmed.split('@').first.trim();
        return prefix.isEmpty ? null : prefix;
      }
      return trimmed;
    }

    if (value is Map) {
      final candidates = [
        value['name'],
        value['fullName'],
        value['displayName'],
        value['userName'],
        value['username'],
        value['email'],
        value['user'],
      ];

      for (final candidate in candidates) {
        final name = _extractKitchenPersonName(candidate);
        if (name != null && name.isNotEmpty) return name;
      }
    }

    return null;
  }

  String _resolveKitchenWaiterName(dynamic billing) {
    if (billing is! Map) return 'Waiter';

    final candidates = [
      billing['waiter'],
      billing['waiterName'],
      billing['server'],
      billing['serverName'],
      billing['captain'],
      billing['captainName'],
      billing['staff'],
      billing['staffName'],
      billing['servedBy'],
      billing['createdBy'],
      billing['user'],
    ];

    for (final candidate in candidates) {
      final name = _extractKitchenPersonName(candidate);
      if (name != null && name.isNotEmpty) return name;
    }

    return 'Waiter';
  }

  String _resolveKitchenCreatedByName(dynamic billing) {
    if (billing is! Map) return '';

    final candidates = [
      billing['createdByName'],
      billing['createdBy'],
      billing['creatorName'],
      billing['creator'],
      billing['createdUser'],
      billing['createdUserName'],
      billing['user'],
    ];

    for (final candidate in candidates) {
      final name = _extractKitchenPersonName(candidate);
      if (name != null && name.isNotEmpty) return name;
    }

    return '';
  }

  bool _isKitchenLocationLikeName(String value) {
    final normalized = value.trim().toUpperCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (normalized.isEmpty) return true;
    if (normalized == 'WAITER') return true;
    if (normalized == 'ETTAYAPURAM RODA') return true;
    if (RegExp(r'\b(ROAD|RODA|STREET|BRANCH)\b').hasMatch(normalized)) {
      return true;
    }
    return false;
  }

  bool _isKitchenPlaceholderCustomerName(String value) {
    final normalized = value.trim().toUpperCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (normalized.isEmpty) return true;

    const placeholders = {
      'WALK IN',
      'WALK-IN',
      'CUSTOMER',
      'GUEST',
      'NA',
      'N/A',
      'NONE',
      'UNKNOWN',
    };
    return placeholders.contains(normalized);
  }

  String _resolveKitchenCustomerName(dynamic billing) {
    if (billing is! Map) return '';

    final tableDetails = billing['tableDetails'];
    final customer = billing['customer'];
    final billDetails =
        billing['billDetails'] ??
        billing['billingDetails'] ??
        billing['billingDetail'] ??
        billing['billInfo'] ??
        billing['bill'];
    final customerDetails =
        billing['customerDetails'] ??
        billing['guestDetails'] ??
        billing['clientDetails'] ??
        billing['partyDetails'] ??
        billing['customerInfo'];
    final contactDetails =
        billing['contactDetails'] ??
        billing['contact'] ??
        billing['phoneDetails'];

    String? readPersonFromMap(dynamic rawMap) {
      if (rawMap is! Map) return null;

      const personAliases = [
        'customerName',
        'customerFullName',
        'customerDisplayName',
        'guestName',
        'clientName',
        'partyName',
        'contactName',
        'orderedByName',
        'fullName',
        'displayName',
        'name',
        'label',
      ];

      for (final alias in personAliases) {
        final raw = _readKitchenMapValueByAliases(rawMap, [alias]);
        final name = _extractKitchenPersonName(raw);
        if (name == null || name.isEmpty) continue;
        if (_isKitchenPlaceholderCustomerName(name)) continue;
        return name;
      }

      final linkedCustomer = _readKitchenMapValueByAliases(rawMap, [
        'customer',
        'customerDetails',
        'guest',
        'guestDetails',
        'client',
        'party',
        'contact',
      ]);
      final linkedName = _extractKitchenPersonName(linkedCustomer);
      if (linkedName != null &&
          linkedName.isNotEmpty &&
          !_isKitchenPlaceholderCustomerName(linkedName)) {
        return linkedName;
      }

      return null;
    }

    final candidates = [
      billing['customerName'],
      billing['customerFullName'],
      billing['customerDisplayName'],
      billing['guestName'],
      billing['clientName'],
      billing['contactName'],
      billing['orderedByName'],
      billing['orderedBy'],
      customer,
      customerDetails,
      billDetails,
      contactDetails,
      if (customer is Map) ...[
        customer['name'],
        customer['fullName'],
        customer['displayName'],
        customer['userName'],
      ],
      if (customerDetails is Map) ...[
        customerDetails['customerName'],
        customerDetails['name'],
        customerDetails['fullName'],
        customerDetails['displayName'],
      ],
      if (billDetails is Map) ...[
        billDetails['customerName'],
        billDetails['customer'],
        billDetails['guestName'],
        billDetails['name'],
      ],
      if (tableDetails is Map) ...[
        tableDetails['customerName'],
        tableDetails['guestName'],
        tableDetails['occupiedBy'],
      ],
    ];

    for (final candidate in candidates) {
      final name = _extractKitchenPersonName(candidate);
      if (name == null || name.isEmpty) continue;
      if (_isKitchenPlaceholderCustomerName(name)) continue;
      return name;
    }

    final nestedCandidates = [
      customer,
      customerDetails,
      billDetails,
      tableDetails,
      contactDetails,
    ];
    for (final nested in nestedCandidates) {
      final name = readPersonFromMap(nested);
      if (name != null && name.isNotEmpty) return name;
    }

    return '';
  }

  String _normalizeKitchenDateKey(String key) {
    return key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  DateTime? _tryParseKitchenDateTime(dynamic value) {
    if (value == null) return null;

    if (value is DateTime) return value.toLocal();

    if (value is num) {
      final asInt = value.round();
      final millis = asInt > 9999999999 ? asInt : asInt * 1000;
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal();
    }

    if (value is String) {
      final raw = value.trim();
      if (raw.isEmpty || raw.toLowerCase() == 'null') return null;

      final numeric = int.tryParse(raw);
      if (numeric != null) {
        final millis = numeric > 9999999999 ? numeric : numeric * 1000;
        return DateTime.fromMillisecondsSinceEpoch(
          millis,
          isUtc: true,
        ).toLocal();
      }

      final isoParsed = DateTime.tryParse(raw)?.toLocal();
      if (isoParsed != null) return isoParsed;

      const patterns = [
        'dd/MM/yyyy HH:mm:ss',
        'dd/MM/yyyy HH:mm',
        'd/M/yyyy HH:mm:ss',
        'd/M/yyyy HH:mm',
        'dd-MM-yyyy HH:mm:ss',
        'dd-MM-yyyy HH:mm',
        'd-M-yyyy HH:mm:ss',
        'd-M-yyyy HH:mm',
        'yyyy/MM/dd HH:mm:ss',
        'yyyy/MM/dd HH:mm',
        'yyyy-MM-dd HH:mm:ss',
        'yyyy-MM-dd HH:mm',
        'dd/MM/yyyy hh:mm:ss a',
        'dd/MM/yyyy hh:mm a',
        'd/M/yyyy hh:mm:ss a',
        'd/M/yyyy hh:mm a',
        'dd-MM-yyyy hh:mm:ss a',
        'dd-MM-yyyy hh:mm a',
        'd-M-yyyy hh:mm:ss a',
        'd-M-yyyy hh:mm a',
        'M/d/yyyy h:mm:ss a',
        'M/d/yyyy h:mm a',
        'MM/dd/yyyy h:mm:ss a',
        'MM/dd/yyyy h:mm a',
        'M/d/yyyy, h:mm:ss a',
        'M/d/yyyy, h:mm a',
        'MM/dd/yyyy, h:mm:ss a',
        'MM/dd/yyyy, h:mm a',
      ];
      for (final pattern in patterns) {
        try {
          return DateFormat(pattern).parseLoose(raw).toLocal();
        } catch (_) {
          // Continue trying other patterns.
        }
      }

      return null;
    }

    if (value is Map) {
      const nestedKeys = [
        'date',
        'time',
        'at',
        'value',
        'timestamp',
        'createdAt',
        'updatedAt',
      ];
      for (final key in nestedKeys) {
        final nested = value[key];
        final parsed = _tryParseKitchenDateTime(nested);
        if (parsed != null) return parsed;
      }
      return null;
    }

    if (value is List) {
      for (final entry in value) {
        final parsed = _tryParseKitchenDateTime(entry);
        if (parsed != null) return parsed;
      }
    }

    return null;
  }

  DateTime? _tryParseKitchenTimeOnly(dynamic value, {DateTime? referenceDate}) {
    if (value == null) return null;
    final raw = value.toString().trim();
    if (raw.isEmpty || raw.toLowerCase() == 'null') return null;

    final twentyFourHour = RegExp(
      r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$',
    ).firstMatch(raw);
    final twelveHour = RegExp(
      r'^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([AaPp][Mm])$',
    ).firstMatch(raw);

    int? hour;
    int? minute;
    int second = 0;

    if (twentyFourHour != null) {
      hour = int.tryParse(twentyFourHour.group(1)!);
      minute = int.tryParse(twentyFourHour.group(2)!);
      second = int.tryParse(twentyFourHour.group(3) ?? '0') ?? 0;
    } else if (twelveHour != null) {
      hour = int.tryParse(twelveHour.group(1)!);
      minute = int.tryParse(twelveHour.group(2)!);
      second = int.tryParse(twelveHour.group(3) ?? '0') ?? 0;
      final period = (twelveHour.group(4) ?? '').toUpperCase();
      if (hour == null || minute == null) return null;
      if (hour == 12) {
        hour = period == 'AM' ? 0 : 12;
      } else if (period == 'PM') {
        hour += 12;
      }
    } else {
      return null;
    }

    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    if (second < 0 || second > 59) return null;

    final base = referenceDate ?? DateTime.now();
    var parsed = DateTime(
      base.year,
      base.month,
      base.day,
      hour,
      minute,
      second,
    );
    final futureSkewLimit = DateTime.now().add(const Duration(hours: 4));
    if (parsed.isAfter(futureSkewLimit)) {
      parsed = parsed.subtract(const Duration(days: 1));
    }
    return parsed;
  }

  dynamic _readKitchenMapValueByAliases(Map map, List<String> aliases) {
    for (final alias in aliases) {
      if (map.containsKey(alias)) return map[alias];
    }

    final normalizedAliases = aliases.map(_normalizeKitchenDateKey).toSet();
    for (final entry in map.entries) {
      final rawKey = entry.key;
      if (rawKey is! String) continue;
      final normalizedKey = _normalizeKitchenDateKey(rawKey);
      if (normalizedAliases.contains(normalizedKey)) {
        return entry.value;
      }
    }

    return null;
  }

  DateTime? _extractKitchenTimestampFromMap(Map map, List<String> aliases) {
    final raw = _readKitchenMapValueByAliases(map, aliases);
    return _tryParseKitchenDateTime(raw);
  }

  DateTime? _extractKitchenStatusTimelineTimestamp(
    Map item,
    Set<String> targetStatuses, [
    DateTime? referenceDate,
  ]) {
    const timelineAliases = [
      'statusHistory',
      'statusLogs',
      'history',
      'timeline',
      'events',
      'eventLogs',
      'activities',
      'activityLogs',
      'tracking',
      'trackings',
    ];
    const statusAliases = [
      'status',
      'state',
      'event',
      'action',
      'type',
      'toStatus',
      'nextStatus',
      'label',
      'name',
    ];
    const timeAliases = [
      'at',
      'time',
      'date',
      'timestamp',
      'createdAt',
      'updatedAt',
      'statusUpdatedAt',
    ];

    for (final alias in timelineAliases) {
      final timeline = _readKitchenMapValueByAliases(item, [alias]);
      if (timeline is! List) continue;

      for (final entry in timeline) {
        if (entry is! Map) continue;
        final rawStatus = _readKitchenMapValueByAliases(entry, statusAliases);
        final status = rawStatus?.toString().toLowerCase().trim() ?? '';
        if (!targetStatuses.contains(status)) continue;

        final parsed = _extractKitchenTimestampFromMap(entry, timeAliases);
        if (parsed != null) return parsed;
        final rawTime = _readKitchenMapValueByAliases(entry, timeAliases);
        final parsedTimeOnly = _tryParseKitchenTimeOnly(
          rawTime,
          referenceDate: referenceDate,
        );
        if (parsedTimeOnly != null) return parsedTimeOnly;
      }
    }

    return null;
  }

  DateTime? _parseKitchenOrderOrderedAt(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    if (item is! Map) {
      if (!allowBillingFallback) return null;
      return _tryParseKitchenDateTime(fallbackStartedAt);
    }

    const orderedAliases = [
      'itemStartedAt',
      'orderedAt',
      'orderedOn',
      'ordered_at',
      'orderAt',
      'orderOn',
      'order_at',
      'orderedTime',
      'orderTime',
      'createdAt',
      'addedAt',
      'timestamp',
    ];

    final directRaw = _readKitchenMapValueByAliases(item, orderedAliases);
    final direct = _tryParseKitchenDateTime(directRaw);
    if (direct != null) return direct;
    final referenceDate =
        _tryParseKitchenDateTime(item['billingCreatedAt']) ??
        _tryParseKitchenDateTime(item['orderCreatedAt']) ??
        _tryParseKitchenDateTime(fallbackStartedAt);
    final directTimeOnly = _tryParseKitchenTimeOnly(
      directRaw,
      referenceDate: referenceDate,
    );
    if (directTimeOnly != null) return directTimeOnly;

    final timeline = _extractKitchenStatusTimelineTimestamp(item, {
      'ordered',
      'order',
      'pending',
      'new',
    }, referenceDate);
    if (timeline != null) return timeline;

    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    if (status == 'ordered' || status == 'confirmed') {
      final updateRaw = _readKitchenMapValueByAliases(item, [
        'statusUpdatedAt',
        'status_updated_at',
        'updatedAt',
        'updated_at',
      ]);
      final updateParsed = _tryParseKitchenDateTime(updateRaw);
      if (updateParsed != null) return updateParsed;
      final updateTimeOnly = _tryParseKitchenTimeOnly(
        updateRaw,
        referenceDate: referenceDate,
      );
      if (updateTimeOnly != null) return updateTimeOnly;
    }

    if (!allowBillingFallback) return null;

    return _tryParseKitchenDateTime(item['billingCreatedAt']) ??
        _tryParseKitchenDateTime(item['orderCreatedAt']) ??
        _tryParseKitchenDateTime(fallbackStartedAt);
  }

  DateTime? _parseKitchenOrderStartedAt(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    return _parseKitchenOrderOrderedAt(
          item,
          fallbackStartedAt: fallbackStartedAt,
          allowBillingFallback: allowBillingFallback,
        ) ??
        _tryParseKitchenDateTime(fallbackStartedAt);
  }

  DateTime? _parseKitchenOrderPreparedAt(dynamic item) {
    if (item is! Map) return null;

    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    final isDoneStatus =
        status == 'prepared' || status == 'delivered' || status == 'served';
    if (!isDoneStatus) return null;

    const preparedAliases = [
      'preparedAt',
      'preparedOn',
      'prepared_at',
      'preparedTime',
      'prepared_time',
      'prepareAt',
      'prepareOn',
      'prepare_at',
      'prepareTime',
    ];

    // Try aliases and timeline first
    final preparedByStaff = _extractKitchenTimestampFromMap(
      item,
      preparedAliases,
    );
    if (preparedByStaff != null) return preparedByStaff;

    final referenceDate =
        _tryParseKitchenDateTime(item['billingCreatedAt']) ??
        _tryParseKitchenDateTime(item['orderCreatedAt']) ??
        _tryParseKitchenDateTime(item['createdAt']);
    final timeline = _extractKitchenStatusTimelineTimestamp(item, {
      'prepared',
      'complete',
      'completed',
      'done',
    }, referenceDate);
    if (timeline != null) return timeline;

    // Fallback to updatedAt ONLY if status is 'prepared'
    if (status == 'prepared') {
      return _extractKitchenTimestampFromMap(item, [
        'statusUpdatedAt',
        'status_updated_at',
        'updatedAt',
        'updated_at',
      ]);
    }

    return null;
  }

  DateTime? _parseKitchenOrderFinalizedAt(dynamic item) {
    if (item is! Map) return null;

    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    final isPrepared =
        status == 'prepared' || status == 'delivered' || status == 'served';
    final isCancelled = status == 'cancelled' || status == 'canceled';
    if (!isPrepared && !isCancelled) return null;

    if (isPrepared) {
      final preparedAt = _parseKitchenOrderPreparedAt(item);
      if (preparedAt != null) return preparedAt;
    }

    if (isCancelled) {
      final cancelledAt = _extractKitchenTimestampFromMap(item, [
        'cancelledAt',
        'canceledAt',
        'cancelAt',
        'cancelledOn',
        'canceledOn',
        'cancelled_at',
        'canceled_at',
        'cancelledTime',
        'canceledTime',
      ]);
      if (cancelledAt != null) return cancelledAt;

      final referenceDate =
          _tryParseKitchenDateTime(item['billingCreatedAt']) ??
          _tryParseKitchenDateTime(item['orderCreatedAt']) ??
          _tryParseKitchenDateTime(item['createdAt']);
      final cancelledTimeline = _extractKitchenStatusTimelineTimestamp(item, {
        'cancel',
        'cancelled',
        'canceled',
      }, referenceDate);
      if (cancelledTimeline != null) return cancelledTimeline;
    }

    return _extractKitchenTimestampFromMap(item, [
      'statusUpdatedAt',
      'status_updated_at',
    ]);
  }

  bool _canShowKitchenPreparationCountdown(String status) {
    return status == 'pending' ||
        status == 'ordered' ||
        status == 'confirmed' ||
        status == 'prepared';
  }

  bool _isKitchenPreparationCountdownStoppedStatus(String status) {
    return status == 'prepared' ||
        status == 'delivered' ||
        status == 'completed' ||
        status == 'cancelled' ||
        status == 'canceled';
  }

  double? _extractKitchenDoubleMinutes(dynamic value) {
    if (value == null) return null;
    if (value is num) {
      final minutes = value.toDouble();
      if (!minutes.isFinite || minutes <= 0) return null;
      return minutes;
    }
    if (value is String) {
      final cleaned = value.trim();
      if (cleaned.isEmpty) return null;
      final minutes = double.tryParse(cleaned);
      if (minutes == null || !minutes.isFinite || minutes <= 0) return null;
      return minutes;
    }
    return null;
  }

  double? _resolveKitchenPreparationMinutes(dynamic item) {
    if (item is! Map) return null;

    const aliases = [
      'preparingTime',
      'preparing_time',
      'preparationTime',
      'preparation_time',
      'preparationMinutes',
      'preparation_minutes',
      'preparationTimeMinutes',
      'preparation_time_minutes',
      'prepTime',
      'prep_time',
      'prepMinutes',
      'prep_minutes',
    ];

    final fromItem = _extractKitchenDoubleMinutes(
      _readKitchenMapValueByAliases(item, aliases),
    );
    if (fromItem != null) return fromItem;

    final product = item['product'];
    if (product is Map) {
      final fromProduct = _extractKitchenDoubleMinutes(
        _readKitchenMapValueByAliases(product, aliases),
      );
      if (fromProduct != null) return fromProduct;
    }

    final variant = _readKitchenMapValueByAliases(item, [
      'variant',
      'selectedVariant',
      'productVariant',
      'selectedProductVariant',
    ]);
    if (variant is Map) {
      final fromVariant = _extractKitchenDoubleMinutes(
        _readKitchenMapValueByAliases(variant, aliases),
      );
      if (fromVariant != null) return fromVariant;
    }

    return null;
  }

  int? _resolveKitchenPreparationRemainingSeconds(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
    bool clampAtZero = true,
  }) {
    if (item is! Map) return null;

    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    if (!_canShowKitchenPreparationCountdown(status)) return null;

    final preparationMinutes = _resolveKitchenPreparationMinutes(item);
    if (preparationMinutes == null) return null;

    final preparationSeconds = (preparationMinutes * 60).round();
    if (preparationSeconds <= 0) return null;

    final orderedAt = _parseKitchenOrderOrderedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
      allowBillingFallback: allowBillingFallback,
    );
    if (orderedAt == null) return preparationSeconds;

    DateTime effectiveNow = DateTime.now();
    if (_isKitchenPreparationCountdownStoppedStatus(status)) {
      DateTime? finalizedAt = _parseKitchenOrderFinalizedAt(item);
      finalizedAt ??= _extractKitchenTimestampFromMap(item, [
        'deliveredAt',
        'deliveredOn',
        'delivered_at',
        'deliveredTime',
        'completedAt',
        'completedOn',
        'completed_at',
        'completedTime',
      ]);
      finalizedAt ??= _extractKitchenStatusTimelineTimestamp(item, {
        'delivered',
        'complete',
        'completed',
      }, orderedAt);
      if (finalizedAt != null && !finalizedAt.isBefore(orderedAt)) {
        effectiveNow = finalizedAt;
      }
    }

    final elapsedSeconds = effectiveNow.difference(orderedAt).inSeconds;
    final safeElapsedSeconds = elapsedSeconds < 0 ? 0 : elapsedSeconds;
    final elapsedAfterDelay =
        safeElapsedSeconds - _kitchenPreparationTimerStartDelaySeconds;
    final consumedSeconds = elapsedAfterDelay < 0 ? 0 : elapsedAfterDelay;

    final remainingSeconds = preparationSeconds - consumedSeconds;
    return clampAtZero && remainingSeconds < 0 ? 0 : remainingSeconds;
  }

  String? _formatKitchenPreparationCountdown(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    final remainingSeconds = _resolveKitchenPreparationRemainingSeconds(
      item,
      fallbackStartedAt: fallbackStartedAt,
      allowBillingFallback: allowBillingFallback,
    );
    if (remainingSeconds == null) return null;

    final minutes = remainingSeconds ~/ 60;
    final seconds = remainingSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  int? _resolveKitchenPreparationEditRemainingSeconds(
    dynamic item, {
    dynamic fallbackStartedAt,
  }) {
    final orderedAt = _parseKitchenOrderOrderedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    if (orderedAt == null) return null;

    final elapsedSeconds = DateTime.now().difference(orderedAt).inSeconds;
    final safeElapsedSeconds = elapsedSeconds < 0 ? 0 : elapsedSeconds;
    return _kitchenPreparationEditWindowSeconds - safeElapsedSeconds;
  }

  Future<void> _checkAndShowKitchenPreparationAlert() async {
    try {
      if (!mounted ||
          _userRole != 'kitchen' ||
          _isKitchenPreparationAlertDialogOpen ||
          _isKitchenPreparationTimeDialogOpen) {
        return;
      }

      final now = DateTime.now();
      final activeSelectionKeys = <String>{};
      Map<String, dynamic>? candidate;
      int candidateBucket = -1;
      int candidateRemainingSeconds = 1 << 30;

      for (final group in _kitchenOrders) {
        if (group is! Map<String, dynamic>) continue;

        final groupBillingId =
            (group['billingId'] ?? group['id'] ?? group['_id'])
                ?.toString()
                .trim() ??
            '';
        final tableObj = group['tableDetails'] ?? group['table'];
        final tableNumberRaw =
            (tableObj is Map
                    ? (tableObj['tableNumber'] ?? tableObj['name'])
                    : tableObj)
                ?.toString()
                .trim() ??
            '';
        final tableNumber = tableNumberRaw.isEmpty ? 'N/A' : tableNumberRaw;
        final kotNumber = (group['kotNumber'] ?? '').toString().trim();

        final personCandidates = [
          group['customerName'],
          group['waiterName'],
          group['createdByName'],
        ];
        String personName = '';
        for (final candidateName in personCandidates) {
          final resolved = candidateName?.toString().trim() ?? '';
          if (resolved.isEmpty) continue;
          final lower = resolved.toLowerCase();
          if (lower == 'customer' || lower == 'guest' || lower == 'waiter') {
            continue;
          }
          personName = resolved;
          break;
        }

        final rawItems = (group['items'] as List?) ?? const [];
        for (final rawItem in rawItems) {
          if (rawItem is! Map) continue;
          final item = Map<String, dynamic>.from(rawItem);
          final status =
              (item['status'] as String?)?.toLowerCase().trim() ?? '';
          if (status != 'ordered' && status != 'confirmed') continue;

          final billingId = (item['billingId'] ?? groupBillingId)
              .toString()
              .trim();
          if (billingId.isEmpty) continue;

          final hasSelectionKey =
              item['selectionKey']?.toString().trim().isNotEmpty ?? false;
          final selectionKey = hasSelectionKey
              ? item['selectionKey'].toString().trim()
              : _buildKitchenSelectionKey(billingId, item);
          if (selectionKey.isEmpty) continue;
          activeSelectionKeys.add(selectionKey);

          if (_kitchenPreparationAlertSuppressedKeys.contains(selectionKey)) {
            continue;
          }

          final snoozeUntil =
              _kitchenPreparationAlertSnoozeUntilByKey[selectionKey];
          if (snoozeUntil != null && now.isBefore(snoozeUntil)) continue;

          final remainingSeconds = _resolveKitchenPreparationRemainingSeconds(
            item,
            fallbackStartedAt: group['createdAt'],
            clampAtZero: false,
          );
          if (remainingSeconds == null) {
            _kitchenPreparationAlertBucketByKey.remove(selectionKey);
            _kitchenPreparationAlertLastShownAtByKey.remove(selectionKey);
            continue;
          }

          if (remainingSeconds > 60) {
            _kitchenPreparationAlertBucketByKey.remove(selectionKey);
            _kitchenPreparationAlertLastShownAtByKey.remove(selectionKey);
            continue;
          }

          int bucket;
          String alertLabel;
          if (remainingSeconds > 0) {
            bucket = 0;
            alertLabel = 'LAST 1 MINUTE';
          } else {
            final overdueMinutes = ((-remainingSeconds) ~/ 60) + 1;
            bucket = overdueMinutes;
            alertLabel =
                'DELAYED BY $overdueMinutes ${overdueMinutes == 1 ? 'MIN' : 'MINS'}';
          }

          final previousBucket =
              _kitchenPreparationAlertBucketByKey[selectionKey];
          if (remainingSeconds > 0) {
            if (previousBucket != null && bucket <= previousBucket) continue;
          } else {
            final lastShownAt =
                _kitchenPreparationAlertLastShownAtByKey[selectionKey];
            final dueByInterval =
                lastShownAt == null ||
                now.difference(lastShownAt).inSeconds >= 30;
            final dueByBucketChange =
                previousBucket == null || bucket > previousBucket;
            if (!dueByInterval && !dueByBucketChange) continue;
          }

          final shouldReplaceCandidate =
              candidate == null ||
              bucket > candidateBucket ||
              (bucket == candidateBucket &&
                  remainingSeconds < candidateRemainingSeconds);
          if (!shouldReplaceCandidate) continue;

          item['billingId'] = billingId;
          item['selectionKey'] = selectionKey;

          candidate = {
            'item': item,
            'selectionKey': selectionKey,
            'bucket': bucket,
            'alertLabel': alertLabel,
            'tableNumber': tableNumber,
            'kotNumber': kotNumber,
            'personName': personName,
            'fallbackStartedAt': group['createdAt'],
          };
          candidateBucket = bucket;
          candidateRemainingSeconds = remainingSeconds;
        }
      }

      _kitchenPreparationAlertSnoozeUntilByKey.removeWhere(
        (key, value) =>
            !activeSelectionKeys.contains(key) || !value.isAfter(now),
      );
      _kitchenPreparationAlertBucketByKey.removeWhere(
        (key, value) => !activeSelectionKeys.contains(key),
      );
      _kitchenPreparationAlertLastShownAtByKey.removeWhere(
        (key, value) => !activeSelectionKeys.contains(key),
      );
      _kitchenPreparationAlertSuppressedKeys.removeWhere(
        (key) => !activeSelectionKeys.contains(key),
      );

      if (!mounted || candidate == null) return;

      final selectionKey = candidate['selectionKey'].toString();
      final bucket = (candidate['bucket'] as int?) ?? 0;
      _kitchenPreparationAlertBucketByKey[selectionKey] = bucket;
      _kitchenPreparationAlertLastShownAtByKey[selectionKey] = now;
      _isKitchenPreparationAlertDialogOpen = true;

      try {
        final action = await _showKitchenPreparationAlertDialog(
          item: candidate['item'],
          alertLabel: candidate['alertLabel']?.toString() ?? 'LAST 1 MINUTE',
          tableNumber: candidate['tableNumber']?.toString() ?? 'N/A',
          kotNumber: candidate['kotNumber']?.toString() ?? '',
          personName: candidate['personName']?.toString() ?? '',
          fallbackStartedAt: candidate['fallbackStartedAt'],
        );

        if (!mounted) return;

        if (action == 'preparing') {
          _kitchenPreparationAlertSnoozeUntilByKey[selectionKey] =
              DateTime.now().add(const Duration(minutes: 1));
        } else if (action == 'serve_later') {
          _kitchenPreparationAlertSuppressedKeys.add(selectionKey);
          _kitchenPreparationAlertSnoozeUntilByKey.remove(selectionKey);
          _kitchenPreparationAlertLastShownAtByKey.remove(selectionKey);
          _kitchenPreparationAlertBucketByKey.remove(selectionKey);
        } else if (action == 'prepared') {
          _kitchenPreparationAlertSnoozeUntilByKey.remove(selectionKey);
          await _onKitchenItemTapped(candidate['item']);
        }
      } finally {
        _isKitchenPreparationAlertDialogOpen = false;
      }
    } catch (e) {
      debugPrint('DEBUG: Kitchen preparation alert check failed: $e');
      _isKitchenPreparationAlertDialogOpen = false;
    }
  }

  Future<String?> _showKitchenPreparationAlertDialog({
    required dynamic item,
    required String alertLabel,
    required String tableNumber,
    required String kotNumber,
    required String personName,
    dynamic fallbackStartedAt,
  }) async {
    if (!mounted) return null;

    final product = item is Map ? item['product'] : null;
    final itemName =
        ((item is Map ? item['name'] : null) ??
                (product is Map ? product['name'] : null) ??
                'Item')
            .toString();
    final orderedAt = _parseKitchenOrderOrderedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final timeLabel = orderedAt == null
        ? '--'
        : DateFormat('h:mm a').format(orderedAt);
    final tableLine = personName.isEmpty
        ? 'Table $tableNumber'
        : 'Table $tableNumber • $personName';
    final kotLine = kotNumber.isEmpty
        ? timeLabel
        : 'KOT-$kotNumber • $timeLabel';

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          contentPadding: EdgeInsets.zero,
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                  decoration: const BoxDecoration(
                    color: Color(0xFFC4151C),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.notifications_active_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'REAL-TIME ALERT',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Table $tableNumber',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 38,
                          height: 1,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  child: Column(
                    children: [
                      Text(
                        itemName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF202124),
                          fontWeight: FontWeight.w900,
                          fontSize: 30,
                          height: 1.06,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        alertLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFC4151C),
                          fontWeight: FontWeight.w900,
                          fontSize: 24,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tableLine,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF202124),
                          fontWeight: FontWeight.w800,
                          fontSize: 22,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        kotLine,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF4A4F56),
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop('preparing'),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                                backgroundColor: const Color(0xFF2748E6),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Preparing',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop('prepared'),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                                backgroundColor: const Color(0xFF2E7D32),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Prepared',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop('serve_later'),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            backgroundColor: const Color(0xFF8D6E63),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Server Later',
                              maxLines: 1,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  int? _resolveKitchenElapsedSeconds(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    final status =
        (item is Map ? item['status'] as String? : null)
            ?.toLowerCase()
            .trim() ??
        'ordered';

    if (item is Map) {
      final preparedMinutes = _extractKitchenIntMinutes(
        _readKitchenMapValueByAliases(item, [
          'preparedDurationMinutes',
          'prepared_duration_minutes',
          'preparationMinutes',
          'preparation_minutes',
        ]),
      );
      if (preparedMinutes != null && preparedMinutes >= 0) {
        return preparedMinutes * 60;
      }

      if (status != 'prepared' && status != 'delivered' && status != 'served') {
        final currentMinutes = _extractKitchenIntMinutes(
          _readKitchenMapValueByAliases(item, [
            'currentPreparationMinutes',
            'current_preparation_minutes',
          ]),
        );
        if (currentMinutes != null && currentMinutes >= 0) {
          return currentMinutes * 60;
        }
      }
    }

    final startedAt = _parseKitchenOrderOrderedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
      allowBillingFallback: allowBillingFallback,
    );
    if (startedAt == null) return null;

    var endAt = DateTime.now();
    final finalizedAt = _parseKitchenOrderFinalizedAt(item);
    if (finalizedAt != null && !finalizedAt.isBefore(startedAt)) {
      endAt = finalizedAt;
    } else if (status == 'delivered' || status == 'served') {
      // Fallback to stop the timer if no specialized finalizedAt is found
      final fallback = (item is Map)
          ? _extractKitchenTimestampFromMap(item, [
              'statusUpdatedAt',
              'updatedAt',
              'updated_at',
            ])
          : null;
      if (fallback != null && !fallback.isBefore(startedAt)) {
        endAt = fallback;
      }
    }

    final totalSeconds = endAt.difference(startedAt).inSeconds;
    return totalSeconds < 0 ? 0 : totalSeconds;
  }

  String? _formatKitchenElapsedTime(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    final safeSeconds = _resolveKitchenElapsedSeconds(
      item,
      fallbackStartedAt: fallbackStartedAt,
      allowBillingFallback: allowBillingFallback,
    );
    if (safeSeconds == null) return null;

    final hours = safeSeconds ~/ 3600;
    final minutes = (safeSeconds % 3600) ~/ 60;
    final seconds = safeSeconds % 60;
    final minuteLabel = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final secondLabel = seconds.toString().padLeft(2, '0');

    if (hours > 0) {
      return '$hours:$minuteLabel:$secondLabel';
    }
    if (minutes == 0) {
      return seconds.toString();
    }
    return '$minuteLabel:$secondLabel';
  }

  Color _getKitchenElapsedTimeColor(
    dynamic item, {
    dynamic fallbackStartedAt,
    bool allowBillingFallback = true,
  }) {
    final safeSeconds = _resolveKitchenElapsedSeconds(
      item,
      fallbackStartedAt: fallbackStartedAt,
      allowBillingFallback: allowBillingFallback,
    );
    if (safeSeconds == null) return Colors.black.withValues(alpha: 0.72);
    final minutes = safeSeconds ~/ 60;

    if (minutes >= 10) {
      return Colors.red;
    } else if (minutes >= 5) {
      return Colors.orange[800]!;
    } else {
      return Colors.green[700]!;
    }
  }

  Color? _getKitchenOrderCardOverlayColor(DateTime? startedAt) {
    if (startedAt == null) return null;

    final minutes = DateTime.now().difference(startedAt).inMinutes;

    if (minutes >= 10) {
      return Colors.red.withValues(alpha: 0.28);
    }
    if (minutes >= 5) {
      return Colors.orange.withValues(alpha: 0.24);
    }
    return null;
  }

  Widget _buildKitchenOrderCard(dynamic item, {dynamic fallbackStartedAt}) {
    final product = item['product'] ?? {};
    final productId =
        ((item['productId'] ??
                (product is Map ? (product['id'] ?? product['_id']) : null) ??
                item['product'])
            ?.toString()
            .trim()) ??
        '';
    final rawName = (item['name'] ?? product['name'] ?? 'Item').toString();
    final unit = (product['unit'] ?? '').toString();
    final productName = (unit.isNotEmpty ? '$rawName ($unit)' : rawName)
        .toUpperCase();
    final formattedProductName = _formatKitchenProductName(productName);
    final instructionText = _resolveKitchenItemInstruction(item, product);
    final qty = item['quantity'] ?? 0;
    final imageUrl = _resolveKitchenOrderItemImageUrl(item);
    if (imageUrl == null || imageUrl.isEmpty) {
      final missingKey = productId.isNotEmpty
          ? productId
          : '${rawName.trim().toUpperCase()}_${item['selectionKey'] ?? item['id'] ?? item['_id'] ?? ''}';
      if (!_kitchenMissingImageDebugLogged.contains(missingKey)) {
        _kitchenMissingImageDebugLogged.add(missingKey);
        final productMap = product is Map ? product : <String, dynamic>{};
        debugPrint(
          'DEBUG: Missing kitchen image for "$rawName" '
          '(productId="$productId", billingId="${item['billingId'] ?? ''}", '
          'itemId="${item['id'] ?? item['_id'] ?? ''}") '
          'product.images=${productMap['images']} '
          'product.image=${productMap['image']} '
          'product.thumbnail=${productMap['thumbnail']} '
          'product.thumbnailURL=${productMap['thumbnailURL']} '
          'product.featuredImage=${productMap['featuredImage']} '
          'item.image=${item['image']} '
          'item.productImage=${item['productImage']}',
        );
      }
    }
    final itemStartedAt = _parseKitchenOrderStartedAt(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final elapsedLabel = _formatKitchenElapsedTime(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final elapsedColor = _getKitchenElapsedTimeColor(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final preparationCountdown = _formatKitchenPreparationCountdown(
      item,
      fallbackStartedAt: fallbackStartedAt,
    );
    final orderOverlayColor = _getKitchenOrderCardOverlayColor(itemStartedAt);
    final hasInstruction = instructionText != null;
    final status = (item['status'] as String?)?.toLowerCase().trim() ?? '';
    final isPrepared = status == 'prepared';
    final isCancelled = status == 'cancelled' || status == 'canceled';
    final canShowReadyButton = !isPrepared && !isCancelled;
    final canShowSupervisorConfirmButton =
        _userRole == 'supervisor' && isPrepared && !isCancelled;
    final showActionButton =
        canShowReadyButton || canShowSupervisorConfirmButton;
    final actionButtonLabel = canShowSupervisorConfirmButton
        ? 'CONFIRM'
        : 'READY';

    return GestureDetector(
      onTap: null,
      onDoubleTap: (isCancelled || (isPrepared && _userRole != 'supervisor'))
          ? null
          : () => _onKitchenItemTapped(item),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              spreadRadius: 1,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageUrl != null)
              Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFE8E1D6), Color(0xFFB39A7D)],
                      ),
                    ),
                    child: Icon(
                      Icons.fastfood_rounded,
                      color: Colors.white.withValues(alpha: 0.75),
                      size: 54,
                    ),
                  );
                },
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFE8E1D6), Color(0xFFB39A7D)],
                  ),
                ),
                child: Icon(
                  Icons.fastfood_rounded,
                  color: Colors.white.withValues(alpha: 0.75),
                  size: 54,
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hasInstruction ? 100 : 75,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.18),
                      Colors.black.withValues(alpha: 0.34),
                    ],
                    stops: const [0.0, 0.62, 1.0],
                  ),
                ),
              ),
            ),
            if (orderOverlayColor != null)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: orderOverlayColor),
                ),
              ),
            Positioned.fill(
              child: Align(
                alignment: const Alignment(0, -0.35),
                child: GestureDetector(
                  onTap: isCancelled
                      ? null
                      : () => _showKitchenPreparationTimeDialog(item),
                  child: Container(
                    width: 36,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      qty.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (preparationCountdown != null)
              Positioned(
                top: 0,
                left: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4F5F),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(18),
                      bottomRight: Radius.circular(12),
                    ),
                  ),
                  child: Text(
                    preparationCountdown,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      height: 1,
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: elapsedColor,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(12),
                    topRight: Radius.circular(18),
                  ),
                ),
                child: Text(
                  elapsedLabel ?? '--:--',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    height: 1,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasInstruction)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: const BoxDecoration(
                        color: Color(0xFF2E7D32),
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(6),
                          topRight: Radius.circular(6),
                        ),
                      ),
                      child: KitchenInstructionMarquee(
                        text: instructionText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 10,
                          height: 1.1,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                    color: Colors.black.withValues(alpha: 0.74),
                    child: SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formattedProductName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            height: 1,
                            letterSpacing: 0.05,
                          ),
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                  ),
                  if (showActionButton)
                    GestureDetector(
                      onTap: () => _onKitchenItemTapped(item),
                      child: Container(
                        width: double.infinity,
                        color: const Color(0xFFC62828),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              actionButtonLabel,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: AppGridSettings.columnCount.value == 3 ? 16 : 20,
                                letterSpacing: AppGridSettings.columnCount.value == 3 ? 1.0 : 2.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Quantity Overlay (Always shown as it's an order)
          ],
        ),
      ),
    );
  }

  Future<void> _showKitchenPreparationTimeDialog(dynamic item) async {
    if (!mounted || item is! Map) return;

    final billingId = (item['billingId'] ?? '').toString().trim();
    final itemId = (item['id'] ?? item['_id'])?.toString().trim() ?? '';
    if (billingId.isEmpty || itemId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to identify billing item for preparation time.',
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    final product = item['product'];
    final rawName =
        (item['name'] ?? (product is Map ? product['name'] : null) ?? 'Item')
            .toString()
            .trim();
    final currentMinutes = _resolveKitchenPreparationMinutes(item);
    final editWindowFallbackStartedAt =
        item['itemStartedAt'] ??
        item['orderedAt'] ??
        item['billingCreatedAt'] ??
        item['orderCreatedAt'] ??
        item['createdAt'];
    final remainingAtOpen = _resolveKitchenPreparationEditRemainingSeconds(
      item,
      fallbackStartedAt: editWindowFallbackStartedAt,
    );
    if (remainingAtOpen == null || remainingAtOpen < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Preparation minutes can be updated only within 45 seconds of order received.',
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final controller = TextEditingController(
      text: currentMinutes == null ? '' : currentMinutes.round().toString(),
    );

    String? errorText;
    bool isSaving = false;

    _isKitchenPreparationTimeDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          Future<void> handleSave(StateSetter setDialogState) async {
            final rawMinutes = controller.text.trim();
            if (rawMinutes.isEmpty) {
              setDialogState(() {
                errorText = 'Enter preparation minutes.';
              });
              return;
            }

            if (!RegExp(r'^\d+$').hasMatch(rawMinutes)) {
              setDialogState(() {
                errorText = 'Minutes must be a whole number (0, 1, 10, 15...).';
              });
              return;
            }

            final parsedMinutes = int.tryParse(rawMinutes);
            if (parsedMinutes == null || parsedMinutes < 0) {
              setDialogState(() {
                errorText = 'Minutes cannot be negative.';
              });
              return;
            }

            // --- OPTIMISTIC UPDATE START ---
            final hasSelectionKey =
                item['selectionKey']?.toString().trim().isNotEmpty ?? false;
            final selectionKey = hasSelectionKey
                ? item['selectionKey'].toString().trim()
                : _buildKitchenSelectionKey(billingId, item);

            setState(() {
              final baseSnapshot = Map<String, dynamic>.from(
                _kitchenItemPrepApiByKey[selectionKey] ?? const {},
              );
              baseSnapshot['preparingTime'] = parsedMinutes;
              baseSnapshot['preparationTime'] = parsedMinutes;
              _kitchenItemPrepApiByKey[selectionKey] = baseSnapshot;
              _applyKitchenPreparationSnapshotToOrders(
                selectionKey,
                baseSnapshot,
              );
            });

            if (mounted) {
              Navigator.of(dialogContext).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Preparation time set: ${parsedMinutes} min'),
                  backgroundColor: Colors.green,
                  duration: const Duration(seconds: 1),
                ),
              );
            }
            // --- OPTIMISTIC UPDATE END ---

            try {
              await ApiService.instance.updateBillingItemStatus(
                billingId: billingId,
                itemId: itemId,
                preparingTime: parsedMinutes,
                actorUserId: _userId,
              );

              // Fetch final state in background
              ApiService.instance
                  .fetchBillingItemPreparationTime(
                    billingId: billingId,
                    itemId: itemId,
                  )
                  .then((preparationPayload) {
                    if (preparationPayload != null && mounted) {
                      final apiSnapshot =
                          _buildKitchenPreparationSnapshotFromApi(
                            preparationPayload,
                          );
                      if (apiSnapshot != null) {
                        setState(() {
                          final current = Map<String, dynamic>.from(
                            _kitchenItemPrepApiByKey[selectionKey] ?? {},
                          );
                          current.addAll(apiSnapshot);
                          _kitchenItemPrepApiByKey[selectionKey] = current;
                          _applyKitchenPreparationSnapshotToOrders(
                            selectionKey,
                            current,
                          );
                        });
                      }
                    }
                  });
            } catch (e) {
              debugPrint('DEBUG: Failed to save preparation time: $e');
              // Revert could be implemented here if needed, but usually minor updates are fine
            }
          }

          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('Preparation Time'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rawName.isEmpty ? 'Item' : rawName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      autofocus: true,
                      enabled: !isSaving,
                      decoration: InputDecoration(
                        labelText: 'Minutes',
                        hintText: 'e.g. 15',
                        errorText: errorText,
                      ),
                      onSubmitted: (_) {
                        handleSave(setDialogState);
                      },
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving
                        ? null
                        : () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: isSaving
                        ? null
                        : () {
                            handleSave(setDialogState);
                          },
                    child: isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      _isKitchenPreparationTimeDialogOpen = false;
      controller.dispose();
    }
  }

  Future<void> _onKitchenItemTapped(
    dynamic item, {
    String? targetStatus,
  }) async {
    final billingId = item['billingId'];
    final itemId = item['id'] ?? item['_id'];
    final itemIdText = itemId?.toString().trim() ?? '';
    if (itemIdText.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to identify item for status update.'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    final currentStatus =
        (item['status'] as String?)?.toLowerCase().trim() ?? 'ordered';

    // Role-based allowed transitions
    bool canProceed = false;
    if (targetStatus == 'delivered') {
      canProceed = true; // Any valid item can be delivered via double tap
    } else if (currentStatus == 'ordered' || currentStatus == 'confirmed') {
      canProceed = true; // Standard preparation flow
    } else if (currentStatus == 'prepared' && _userRole == 'supervisor') {
      canProceed = true; // Supervisor marking prepared as confirmed
    }

    if (!canProceed) return;

    final selectionKey =
        (item is Map ? item['selectionKey']?.toString() : null) ??
        _buildKitchenSelectionKey(billingId.toString(), item);

    if (mounted) {
      setState(() {
        _selectedKitchenItemKeys
          ..clear()
          ..add(selectionKey);
      });
    }

    final itemKeys = _buildNotificationItemKeys(billingId.toString(), item);
    itemKeys.add('${billingId}_$itemIdText');

    String nextStatus = '';
    String loadingMsg = '';
    String successMsg = '';
    Color successColor = Colors.blue;

    if (targetStatus == 'delivered') {
      nextStatus = 'delivered';
      loadingMsg = 'Marking as delivered...';
      successMsg = 'Item Delivered';
      successColor = Colors.orange;
    } else if (currentStatus == 'ordered' || currentStatus == 'confirmed') {
      nextStatus = 'prepared';
      loadingMsg = 'Marking as prepared...';
      successMsg = 'Item Prepared';
      successColor = Colors.green;
    } else if (currentStatus == 'prepared' && _userRole == 'supervisor') {
      nextStatus = 'confirmed';
      loadingMsg = 'Marking as confirmed...';
      successMsg = 'Item Confirmed';
      successColor = Colors.green;
    } else {
      return;
    }

    try {
      // --- OPTIMISTIC UPDATE START ---
      // Update local state immediately so the chef sees the change instantly
      if (mounted) {
        setState(() {
          _removeKitchenItemLocally(
            billingId: billingId.toString(),
            selectionKey: selectionKey,
            itemId: itemIdText,
            newStatus: nextStatus,
          );
          final bucketKey = _buildSuppressionBucketKey(
            billingId.toString(),
            item,
          );
          _suppressedItemCountByBucket[bucketKey] =
              (_suppressedItemCountByBucket[bucketKey] ?? 0) + 1;
          _suppressedNotificationItemKeys.addAll(itemKeys);
          _kitchenNotifications.removeWhere(
            (n) =>
                itemKeys.contains((n['itemKey'] ?? n['id']).toString().trim()),
          );
          _readNotificationIds.addAll(itemKeys);
        });
      }
      // --- OPTIMISTIC UPDATE END ---

      // Perform API updates in the background
      await ApiService.instance.updateBillingItemStatus(
        billingId: billingId.toString(),
        itemId: itemIdText,
        status: nextStatus,
        actorUserId: _userId,
      );

      // Fetch preparation time in background without blocking
      ApiService.instance
          .fetchBillingItemPreparationTime(
            billingId: billingId.toString(),
            itemId: itemIdText,
          )
          .then((preparationPayload) {
            if (preparationPayload != null && mounted) {
              final snapshot = _buildKitchenPreparationSnapshotFromApi(
                preparationPayload,
              );
              if (snapshot != null) {
                setState(() {
                  _kitchenItemPrepApiByKey[selectionKey] = snapshot;
                  _applyKitchenPreparationSnapshotToOrders(
                    selectionKey,
                    snapshot,
                  );

                  final preparedAtIso = _tryParseKitchenDateTime(
                    snapshot['preparedAt'],
                  )?.toIso8601String();
                  if (preparedAtIso != null && preparedAtIso.isNotEmpty) {
                    _kitchenItemPreparedAtByKey[selectionKey] = preparedAtIso;
                  }
                });
              }
            }
          })
          .catchError((e) {
            debugPrint('DEBUG: Background preparation time fetch failed: $e');
          });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMsg),
            backgroundColor: successColor,
            duration: const Duration(milliseconds: 800),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  bool _doesOrderContainDepartment(dynamic order, String deptId) {
    final items = (order['items'] as List?) ?? [];
    for (var item in items) {
      final product = item['product'];
      if (product is Map) {
        final cat = product['category'];
        if (cat is Map) {
          final dept = cat['department']; // May be String ID or Map
          String dId = '';
          if (dept is Map) {
            dId = dept['id'] ?? dept['_id'] ?? '';
          } else if (dept is String) {
            dId = dept;
          }

          if (deptId == 'OTHERS') {
            if (dId.isEmpty) return true;
          } else if (dId == deptId) {
            return true;
          }
        } else if (deptId == 'OTHERS') {
          // If product or category is malformed/missing, it's Others
          return true;
        }
      } else if (deptId == 'OTHERS') {
        // If product or category is malformed/missing, it's Others
        return true;
      }
    }
    return false;
  }

  Widget _buildDepartmentFooter() {
    if (_departments.isEmpty) return const SizedBox.shrink();

    // Clone and sort departments, ensure ALL is first
    final sortedDepts = List<Map<String, dynamic>>.from(_departments);
    // Check if ALL exists, if not add it
    if (!sortedDepts.any((d) => d['id'] == 'ALL')) {
      sortedDepts.insert(0, {'id': 'ALL', 'name': 'All'});
    }
    // Add 'Others' option
    if (!sortedDepts.any((d) => d['id'] == 'OTHERS')) {
      sortedDepts.add({'id': 'OTHERS', 'name': 'Others'});
    }

    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      color: Colors.black, // Dark Footer
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: sortedDepts.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final dept = sortedDepts[index];
          final deptId = dept['id'];
          final isSelected = _selectedDepartmentFilter == deptId;
          return ChoiceChip(
            label: Text(dept['name'] ?? ''),
            selected: isSelected,
            onSelected: (selected) {
              if (selected) {
                setState(() {
                  _selectedDepartmentFilter = deptId;
                });
              }
            },
            selectedColor: Colors.blue,
            labelStyle: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
            backgroundColor: Colors.grey.shade900,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: const BorderSide(color: Colors.transparent),
            ),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _buildTicketItem(dynamic order) {
    // Extract Data
    final shortCode = order['shortCode'] ?? '';
    final invoiceNo = order['invoiceNumber'] ?? 'No Invoice';

    // Calculate Amounts
    double totalOrdered = 0.0;
    double totalSending = 0.0;
    double totalConfirmed = 0.0;
    double totalPicked = 0.0;

    final items = (order['items'] as List?) ?? [];
    for (var item in items) {
      final product = item['product'];
      double price = 0.0;
      if (product is Map) {
        if (product['defaultPriceDetails'] != null &&
            product['defaultPriceDetails'] is Map) {
          price = ((product['defaultPriceDetails']['price'] ?? 0) as num)
              .toDouble();
        } else {
          price = ((product['price'] ?? 0) as num).toDouble();
        }
      }
      final reqQty = ((item['requiredQty'] as num?) ?? 0).toDouble();
      final sentQty = ((item['sendingQty'] as num?) ?? 0).toDouble();
      final confQty = ((item['confirmedQty'] as num?) ?? 0).toDouble();
      final pickQty = ((item['pickedQty'] as num?) ?? 0).toDouble();

      totalOrdered += (price * reqQty);
      totalSending += (price * sentQty);
      totalConfirmed += (price * confQty);
      totalPicked += (price * pickQty);
    }

    final cDate = DateTime.tryParse(order['createdAt'] ?? '')?.toLocal();
    final dDate = DateTime.tryParse(order['deliveryDate'] ?? '')?.toLocal();
    final now = DateTime.now();

    bool isLive = false;
    if (cDate != null && dDate != null) {
      bool isOrderedToday =
          cDate.year == now.year &&
          cDate.month == now.month &&
          cDate.day == now.day;
      bool isDeliveryToday =
          dDate.year == now.year &&
          dDate.month == now.month &&
          dDate.day == now.day;
      isLive = isOrderedToday && isDeliveryToday;
    }

    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');
    final currencyFormat = NumberFormat.currency(symbol: '₹', decimalDigits: 2);

    // Determine Overall Bill Status
    // Use the explicit status from the order object (managed by office team)
    String rawStatus = (order['status'] ?? 'pending').toString().toLowerCase();
    String billStatus = rawStatus.toUpperCase(); // Default to Uppercase

    Color statusColor = Colors.orange; // Default for Ordered/Pending

    if (rawStatus == 'confirmed') {
      statusColor = Colors.blue;
    } else if (rawStatus == 'processing') {
      statusColor = Colors.blueAccent;
    } else if (rawStatus == 'completed') {
      statusColor = Colors.green;
    } else if (rawStatus == 'cancelled') {
      statusColor = Colors.red;
    } else if (rawStatus == 'ordered') {
      statusColor = Colors.orange;
    }
    // Capitalize first letter for display if preferred, or keep CAPS
    // billStatus is already CAPS.
    if (billStatus == 'PENDING') {
      billStatus = 'ORDERED';
    }

    // Determine Amounts to Display based on Role
    String label1 = 'Ord';
    double val1 = totalOrdered;
    Color label1Color = const Color(0xFF475569);

    String label2 = 'Snt';
    double val2 = totalSending;
    Color label2Color = const Color(0xFF15803D);

    if (_userRole == 'chef') {
      label1 = 'Ord';
      val1 = totalOrdered;
      label2 = 'Snt';
      val2 = totalSending;
    } else if (_userRole == 'supervisor') {
      label1 = 'Snt';
      val1 = totalSending;
      label1Color = const Color(0xFFDC2626);
      label2 = 'Con';
      val2 = totalConfirmed;
      label2Color = const Color(0xFF15803D);
    } else if (_userRole == 'driver') {
      label1 = 'Con';
      val1 = totalConfirmed;
      label1Color = const Color(0xFFDC2626);
      label2 = 'Pic';
      val2 = totalPicked;
      label2Color = const Color(0xFF15803D);
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFF6F0FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFE5D4FF),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            // Role Check
            if ([
              'chef',
              'supervisor',
              'driver',
              'factory',
              'kitchen',
            ].contains(_userRole)) {
              final branchId =
                  (order['branch'] is Map
                          ? (order['branch']['id'] ?? order['branch']['_id'])
                          : null)
                      ?.toString();
              if (branchId == null) return;

              final orderId = (order['id'] ?? order['_id'])?.toString();

              // Use Delivery Date for Filter (as per user request)
              DateTime initialFrom = dDate ?? DateTime.now();
              DateTime initialTo = dDate ?? DateTime.now();

              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => StockOrderReportPage(
                    initialBranchId: branchId,
                    initialFromDate: initialFrom,
                    initialToDate: initialTo,
                    initialOrderId: orderId,
                    initialIsReportView: false, // Force Grid
                    onlyTodayOrdered: isLive,
                  ),
                ),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('You are not authorized to update orders.'),
                  duration: Duration(milliseconds: 1000),
                ),
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      shortCode,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: Color(0xFF210A3A),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: isLive
                            ? const Color(0xFFFF2E43)
                            : const Color(0xFF16A34A),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isLive ? 'Live' : 'Stock',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        billStatus,
                        style: TextStyle(
                          color: Color.lerp(statusColor, Colors.black, 0.18) ?? statusColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (cDate != null)
                            Text(
                              'Ord: ${dateFormat.format(cDate)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF4C356A),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          if (dDate != null)
                            Text(
                              'Del: ${dateFormat.format(dDate)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF4C356A),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            'Inv: $invoiceNo',
                            style: const TextStyle(
                              color: Color(0xFF6B538C),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$label1: ${currencyFormat.format(val1)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: label1Color,
                          ),
                        ),
                        Text(
                          '$label2: ${currencyFormat.format(val2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: label2Color,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridItem(
    BuildContext context,
    String title,
    IconData icon,
    int count,
  ) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox.expand(
          child: Card(
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              onTap: () {
                if (title == 'Stock') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const StockTicketListScreen(),
                    ),
                  );
                } else if (title == 'Live') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const BranchListPage(),
                    ),
                  );
                } else if (title == 'Reviews') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ReviewListScreen(
                        companyIds: _managerCompanyIds,
                        userRole: _userRole,
                      ),
                    ),
                  );
                }
              },
              borderRadius: BorderRadius.circular(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 40, color: Colors.black),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (count > 0)
          Positioned(
            right: -4,
            top: -4,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              child: Text(
                '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

class KitchenInstructionMarquee extends StatefulWidget {
  final String text;
  final TextStyle style;

  const KitchenInstructionMarquee({
    super.key,
    required this.text,
    required this.style,
  });

  @override
  State<KitchenInstructionMarquee> createState() =>
      _KitchenInstructionMarqueeState();
}

class _KitchenInstructionMarqueeState extends State<KitchenInstructionMarquee>
    with SingleTickerProviderStateMixin {
  static const double _gap = 28;
  static const double _pixelsPerSecond = 14;

  late final AnimationController _controller;
  double _lastTextWidth = 0;
  double _lastAvailableWidth = 0;
  bool _isScrolling = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _updateScrollState({
    required double textWidth,
    required double availableWidth,
  }) {
    final shouldScroll = textWidth > availableWidth + 1;

    if (!shouldScroll) {
      if (_isScrolling || _controller.value != 0) {
        _controller
          ..stop()
          ..value = 0;
      }
      _isScrolling = false;
      return;
    }

    final loopWidth = textWidth + _gap;
    final durationMs = ((loopWidth / _pixelsPerSecond) * 1000).round().clamp(
      3500,
      12000,
    );

    if (_isScrolling &&
        (_lastTextWidth - textWidth).abs() < 1 &&
        (_lastAvailableWidth - availableWidth).abs() < 1 &&
        _controller.duration?.inMilliseconds == durationMs) {
      return;
    }

    _controller
      ..duration = Duration(milliseconds: durationMs)
      ..repeat();
    _isScrolling = true;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textPainter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
        )..layout();

        final textWidth = textPainter.width;
        final availableWidth = constraints.maxWidth;
        final needsUpdate =
            (_lastTextWidth - textWidth).abs() > 1 ||
            (_lastAvailableWidth - availableWidth).abs() > 1;

        if (needsUpdate) {
          _lastTextWidth = textWidth;
          _lastAvailableWidth = availableWidth;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _updateScrollState(
              textWidth: textWidth,
              availableWidth: availableWidth,
            );
          });
        }

        if (textWidth <= availableWidth + 1) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }

        return ClipRect(
          child: SizedBox(
            width: double.infinity,
            height: textPainter.height,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final travel = textWidth + _gap;
                return Transform.translate(
                  offset: Offset(-travel * _controller.value, 0),
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 0,
                    maxWidth: double.infinity,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.text,
                          maxLines: 1,
                          softWrap: false,
                          style: widget.style,
                        ),
                        const SizedBox(width: _gap),
                        Text(
                          widget.text,
                          maxLines: 1,
                          softWrap: false,
                          style: widget.style,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

// ============================================
// ChefRawMaterialScreen implementation
// ============================================

class ChefRawMaterialScreen extends StatefulWidget {
  const ChefRawMaterialScreen({super.key});

  @override
  State<ChefRawMaterialScreen> createState() => _ChefRawMaterialScreenState();
}

class _ChefRawMaterialScreenState extends State<ChefRawMaterialScreen> {
  static List<dynamic>? _cachedCategories;
  static List<dynamic>? _cachedProducts;
  static List<dynamic>? _cachedDealers;

  final _storage = const FlutterSecureStorage();
  bool _isLoading = false;
  List<dynamic>? _rawMaterialCategories = _cachedCategories;
  List<dynamic>? _rawMaterials = _cachedProducts;
  List<dynamic>? _rawMaterialDealers = _cachedDealers;
  String? _selectedRawMaterialCategoryId;
  String _selectedRawMaterialCategoryName = '';
  String? _selectedRawMaterialDealerId;
  final Map<String, double> _rawMaterialCart = {};
  bool _isSubmittingRMOrder = false;
  String _rmSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadRawMaterialData();
  }

  Future<void> _loadRawMaterialData() async {
    if (_rawMaterialCategories != null && _rawMaterials != null && _rawMaterialDealers != null) {
      return;
    }
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        ApiService.instance.fetchRawMaterialCategories(),
        ApiService.instance.fetchRawMaterials(),
        ApiService.instance.fetchRawMaterialDealers(),
        ApiService.instance.fetchUserProfile(),
      ]);

      var categories = results[0] as List<dynamic>;
      final products = results[1] as List<dynamic>;
      final dealers = results[2] as List<dynamic>;
      final profile = results[3] as Map<String, dynamic>;
      
      List<String> companyIds = [];
      
      // First try to fetch from user profile directly for Chef role
      final profileCompany = profile['company'];
      if (profileCompany != null) {
        if (profileCompany is Map) {
          final cId = profileCompany['id']?.toString();
          if (cId != null && cId.isNotEmpty) companyIds.add(cId);
        } else if (profileCompany is String && profileCompany.isNotEmpty) {
          companyIds.add(profileCompany);
        }
      }

      if (companyIds.isEmpty) {
        final skCompaniesStr = await _storage.read(key: 'userStorekeeperCompanies');
        if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
          companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
        }
      }
      
      if (companyIds.isEmpty) {
        final branchId = await _storage.read(key: 'userBranchId');
        if (branchId != null && branchId.isNotEmpty) {
          final branches = await ApiService.instance.fetchBranches();
          final currentBranch = branches.firstWhere(
            (b) => b['id']?.toString() == branchId,
            orElse: () => null,
          );
          if (currentBranch != null) {
            final companyObj = currentBranch['company'];
            String? defaultCompanyId;
            if (companyObj is Map) {
              defaultCompanyId = companyObj['id']?.toString();
            } else if (companyObj is String) {
              defaultCompanyId = companyObj;
            }
            if (defaultCompanyId != null) {
              companyIds.add(defaultCompanyId);
            }
          }
        }
      }

      // Filter categories if we have specific company restrictions
      if (companyIds.isNotEmpty) {
        categories = categories.where((cat) {
          final catCompanies = cat['company'];
          if (catCompanies is List) {
            return catCompanies.any((c) {
              final cId = c is Map ? c['id']?.toString() : c?.toString();
              return cId != null && companyIds.contains(cId);
            });
          }
          return false;
        }).toList();
      }

      _cachedCategories = categories;
      _cachedProducts = products;
      _cachedDealers = dealers;

      setState(() {
        _rawMaterialCategories = categories;
        _rawMaterials = products;
        _rawMaterialDealers = dealers;
        if (dealers.isNotEmpty) {
          _selectedRawMaterialDealerId = dealers.first['id']?.toString();
        }
      });
    } catch (e) {
      debugPrint('Error loading Raw Material data: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  String? _cachedPlaceholderMediaId;
  Future<String?> _getPlaceholderMediaId() async {
    if (_cachedPlaceholderMediaId != null) return _cachedPlaceholderMediaId;
    try {
      final token = await _storage.read(key: 'token');
      if (token == null) return null;

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/placeholder.png');
      if (!await file.exists()) {
        await file.writeAsBytes([
          137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
          0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
          120, 156, 99, 96, 64, 0, 0, 0, 2, 0, 1, 73, 175, 168, 116, 0, 0, 0, 0,
          73, 69, 78, 68, 174, 66, 96, 130
        ]);
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiService.baseUrl}/media?prefix=dummy_rm'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['alt'] = 'System Placement Placeholder';
      request.files.add(http.MultipartFile(
        'file',
        file.readAsBytes().asStream(),
        file.lengthSync(),
        filename: 'placeholder.png',
        contentType: MediaType('image', 'png'),
      ));

      final response = await request.send();
      if (response.statusCode == 201 || response.statusCode == 200) {
        final body = await response.stream.bytesToString();
        final data = jsonDecode(body);
        _cachedPlaceholderMediaId = data['doc']['id'];
        return _cachedPlaceholderMediaId;
      }
    } catch (e) {
      debugPrint('Error uploading placeholder: $e');
    }
    return null;
  }

  Future<void> _placeRawMaterialOrder() async {
    if (_rawMaterialCart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cart is empty'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSubmittingRMOrder = true);

    try {
      List<String> companyIds = [];
      final skCompaniesStr = await _storage.read(key: 'userStorekeeperCompanies');
      if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
        companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
      }
      if (companyIds.isEmpty) {
        final branchId = await _storage.read(key: 'userBranchId');
        if (branchId != null && branchId.isNotEmpty) {
          final branches = await ApiService.instance.fetchBranches();
          final currentBranch = branches.firstWhere(
            (b) => b['id']?.toString() == branchId,
            orElse: () => null,
          );
          if (currentBranch != null) {
            final companyObj = currentBranch['company'];
            String? defaultCompanyId;
            if (companyObj is Map) {
              defaultCompanyId = companyObj['id']?.toString();
            } else if (companyObj is String) {
              defaultCompanyId = companyObj;
            }
            if (defaultCompanyId != null) {
              companyIds.add(defaultCompanyId);
            }
          }
        }
      }

      if (companyIds.isEmpty) {
        throw Exception('No company code associated with your account.');
      }
      final companyId = companyIds.first;

      final List<Map<String, dynamic>> rawMaterialsListData = [];
      for (var entry in _rawMaterialCart.entries) {
        rawMaterialsListData.add({
          'rawMaterial': entry.key,
          'requestCount': entry.value,
          'sendingCount': 0,
          'status': 'pending',
        });
      }

      final payload = {
        'company': companyId,
        'rawMaterialsList': rawMaterialsListData,
        'date': DateTime.now().toUtc().toIso8601String(),
        'status': 'pending',
      };

      await ApiService.instance.createProductionRequest(payload);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Production request placed successfully!'), backgroundColor: Colors.green),
        );
        setState(() {
          _rawMaterialCart.clear();
          _selectedRawMaterialCategoryId = null;
          _selectedRawMaterialCategoryName = '';
        });
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Request failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmittingRMOrder = false);
      }
    }
  }

  String? _resolveKitchenCategoryImageUrl(dynamic category) {
    if (category is! Map) return null;
    String? imageUrl;
    final img = category['image'];
    if (img is Map) {
      imageUrl = img['url']?.toString();
    } else if (img is String) {
      imageUrl = img;
    }
    if (imageUrl != null && imageUrl.isNotEmpty && !imageUrl.startsWith('http')) {
      imageUrl = 'https://bfc.theblackforestcakes.com$imageUrl';
    }
    return imageUrl;
  }

  String? _resolveRawMaterialImageUrl(dynamic rm) {
    if (rm == null) return null;
    if (rm is Map) {
      final images = rm['images'];
      if (images is List && images.isNotEmpty) {
        final firstImageObj = images.first;
        if (firstImageObj is Map) {
          final imageVal = firstImageObj['image'];
          String? extracted;
          if (imageVal is Map) {
            extracted = imageVal['url']?.toString();
          } else if (imageVal is String) {
            extracted = imageVal;
          }
          if (extracted != null) {
            if (extracted.startsWith('http')) {
              return extracted;
            }
            return 'https://bfc.theblackforestcakes.com$extracted';
          }
        }
      }
    }
    return null;
  }

  Future<double?> _showWeightDialog(String productName, String unit) async {
    final controller = TextEditingController();
    return showDialog<double>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Enter Weight ($unit)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(productName, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: '0.00',
                  suffixText: unit,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () {
                final val = double.tryParse(controller.text);
                if (val != null && val > 0) {
                  Navigator.pop(context, val);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid weight')),
                  );
                }
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _buildRawMaterialView(),
      ),
    );
  }

  void _showSelectedRawMaterialsBottomSheet() {
    if (_rawMaterialCart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cart is empty'), backgroundColor: Colors.orange),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (_, controller) {
            return StatefulBuilder(
              builder: (BuildContext context, StateSetter setModalState) {
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Selected Items',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        controller: controller,
                        itemCount: _rawMaterialCart.length,
                        itemBuilder: (context, index) {
                          final entry = _rawMaterialCart.entries.elementAt(index);
                          final productId = entry.key;
                          final qty = entry.value;
                          
                          Map<String, dynamic>? product;
                          if (_rawMaterials != null) {
                            try {
                              product = _rawMaterials!.firstWhere(
                                (p) => (p['id'] ?? p['_id'])?.toString() == productId,
                              ) as Map<String, dynamic>?;
                            } catch (e) {
                              // Not found
                            }
                          }
                          
                          final productName = (product?['name'] ?? 'Unknown').toString();
                          final unit = (product?['unit'] ?? '').toString();
                          final imageUrl = _resolveRawMaterialImageUrl(product);

                          return ListTile(
                            leading: imageUrl != null
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.network(imageUrl, width: 40, height: 40, fit: BoxFit.cover),
                                  )
                                : Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: Colors.grey[200],
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Icon(Icons.inventory, color: Colors.grey, size: 20),
                                  ),
                            title: Text(productName, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('Qty: $qty $unit'),
                            trailing: IconButton(
                              icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                              onPressed: () {
                                setState(() {
                                  _rawMaterialCart.remove(productId);
                                });
                                setModalState(() {});
                                if (_rawMaterialCart.isEmpty) {
                                  Navigator.pop(context);
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _placeRawMaterialOrder();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal[700],
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('PLACE ORDER (${_rawMaterialCart.length} ITEMS)', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                );
              }
            );
          },
        );
      },
    );
  }

  Widget _buildRawMaterialView() {
    final categories = (_rawMaterialCategories ?? []).cast<Map<String, dynamic>>();

    final width = MediaQuery.of(context).size.width;
    final categoryCrossAxisCount = width > 960 ? 5 : width > 600 ? 4 : 3;

    return Column(
      children: [
        if (_selectedRawMaterialCategoryId == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                const Text(
                  'RAW MATERIAL CATEGORIES',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.shopping_cart, color: Colors.teal),
                      onPressed: _showSelectedRawMaterialsBottomSheet,
                    ),
                    if (_rawMaterialCart.isNotEmpty)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 16,
                            minHeight: 16,
                          ),
                          child: Text(
                            '${_rawMaterialCart.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: _selectedRawMaterialCategoryId == null
              ? (categories.isEmpty
                  ? const Center(child: Text('No categories found for your company.', style: TextStyle(color: Colors.grey)))
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 0.65,
                      ),
                      itemCount: categories.length,
                      itemBuilder: (context, index) {
                        final cat = categories[index];
                        final catId = (cat['id'] ?? cat['_id'])?.toString() ?? '';
                        final catName = (cat['name'] ?? 'Unknown').toString();
                        final imageUrl = _resolveKitchenCategoryImageUrl(cat);

                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedRawMaterialCategoryId = catId;
                              _selectedRawMaterialCategoryName = catName;
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE5E7EB)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: imageUrl != null
                                        ? Image.network(imageUrl, fit: BoxFit.cover)
                                        : Container(
                                            color: Colors.grey[100],
                                            child: const Icon(Icons.category, color: Colors.grey, size: 40),
                                          ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    color: Colors.black,
                                    child: Text(
                                      catName,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        letterSpacing: 0.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ))
              : _buildRawMaterialProductsView(),
        ),

        if (_rawMaterialCart.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: _isSubmittingRMOrder ? null : _placeRawMaterialOrder,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal[700],
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isSubmittingRMOrder
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white))
                    : Text('PLACE RAW MATERIAL ORDER (${_rawMaterialCart.length} ITEMS)', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRawMaterialProductsView() {
    final rawList = (_rawMaterials ?? []).where((p) {
      final category = p['category'];
      String catId = '';
      if (category is Map) {
        catId = (category['id'] ?? category['_id'])?.toString() ?? '';
      } else if (category != null) {
        catId = category.toString();
      }
      return catId == _selectedRawMaterialCategoryId;
    }).toList();

    final filtered = rawList.where((p) {
      if (_rmSearchQuery.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      return name.contains(_rmSearchQuery.toLowerCase());
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                onPressed: () {
                  setState(() {
                    _selectedRawMaterialCategoryId = null;
                    _selectedRawMaterialCategoryName = '';
                  });
                },
              ),
              Text(
                _selectedRawMaterialCategoryName.toUpperCase(),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              const Spacer(),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    icon: const Icon(Icons.shopping_cart, color: Colors.teal),
                    onPressed: _showSelectedRawMaterialsBottomSheet,
                  ),
                  if (_rawMaterialCart.isNotEmpty)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          '${_rawMaterialCart.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            onChanged: (val) {
              setState(() {
                _rmSearchQuery = val;
              });
            },
            decoration: InputDecoration(
              hintText: 'Search raw materials...',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.grey[100],
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No products found.'))
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.65,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final product = filtered[index];
                    final productId = (product['id'] ?? product['_id'])?.toString() ?? '';
                    final pName = (product['name'] ?? 'Unknown').toString();
                    final unit = (product['unit'] ?? '').toString();
                    final isKg = unit.toLowerCase().contains('kg');
                    final cartQty = _rawMaterialCart[productId] ?? 0.0;

                    return GestureDetector(
                      onTap: () async {
                        if (isKg) {
                          final qty = await _showWeightDialog(pName, unit);
                          if (qty != null) {
                            setState(() {
                              _rawMaterialCart[productId] = qty;
                            });
                          }
                        } else {
                          setState(() {
                            _rawMaterialCart[productId] = cartQty + 1.0;
                          });
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: cartQty > 0 ? Colors.teal : const Color(0xFFE5E7EB),
                            width: cartQty > 0 ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: Builder(
                                      builder: (context) {
                                        final imgUrl = _resolveRawMaterialImageUrl(product);
                                        return imgUrl != null
                                            ? Image.network(
                                                imgUrl,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => Container(
                                                  color: Colors.grey[100],
                                                  child: const Icon(Icons.restaurant, color: Colors.grey, size: 40),
                                                ),
                                              )
                                            : Container(
                                                color: Colors.grey[100],
                                                child: const Icon(Icons.restaurant, color: Colors.grey, size: 40),
                                              );
                                      },
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    color: Colors.black,
                                    child: Text(
                                      unit.isNotEmpty ? '$pName ($unit)' : pName,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        letterSpacing: 0.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (cartQty > 0)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.teal,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    cartQty == cartQty.floorToDouble() ? '${cartQty.toInt()}' : cartQty.toStringAsFixed(1),
                                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
