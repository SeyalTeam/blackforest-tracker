import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:io';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'api_service.dart';
import 'tracker_contact_book_page.dart';
import 'app_grid_settings.dart';
import 'stock_invoice_helper.dart';

class StockOrderReportPage extends StatefulWidget {
  final String? initialBranchId;
  final DateTime? initialFromDate;
  final DateTime? initialToDate;
  final String? categoryId;
  final String? categoryName;
  final String? departmentId;
  final String? departmentName;
  final bool onlyTodayOrdered;

  final String? initialOrderId;
  final bool? initialIsReportView;

  const StockOrderReportPage({
    super.key,
    this.initialBranchId,
    this.initialFromDate,
    this.initialToDate,
    this.categoryId,
    this.categoryName,
    this.departmentId,
    this.departmentName,
    this.onlyTodayOrdered = false,
    this.initialOrderId,
    this.initialIsReportView,
  });

  @override
  State<StockOrderReportPage> createState() => _StockOrderReportPageState();
}

class _StockOrderReportPageState extends State<StockOrderReportPage> {
  bool _loading = true;
  bool _loadingBranches = true;
  bool _isSaving = false;
  final Set<String> _savingProductIds = {};
  DateTime? fromDate;
  DateTime? toDate;
  List<Map<String, String>> branches = [];
  String selectedBranchId = 'ALL';
  List<Map<String, dynamic>> stockOrders = [];
  List<Map<String, dynamic>> _visibleStockOrders = [];
  List<Map<String, dynamic>> categories = [];
  List<Map<String, dynamic>> departments = [];
  Map<String, dynamic>? _combinedOrder;
  String _userRole = '';
  List<String> _chefAssignedCategoryIds = [];

  bool get isChef => _userRole == 'chef' || _userRole == 'kitchen';
  bool get isSupervisor => _userRole == 'supervisor' || isManager;
  bool get isDriver => _userRole == 'driver';
  bool get isFactory => _userRole == 'factory';
  bool get isManager => _userRole == 'manager';
  // Consolidated View Cache
  List<Map<String, dynamic>> _consolidatedItems =
      []; // Deprecated - replaced by specific lists
  List<Map<String, dynamic>> _consolidatedItemsGrid = [];
  List<Map<String, dynamic>> _consolidatedItemsReport = [];
  String _headerBranchCodes = '';
  String _headerDeliveryStr = '';
  String _headerCreatedStr = '';
  String _headerSubtitle = '';

  bool _isConsolidatedExpanded = false;
  bool _isReportView = false;

  String _selectedDepartmentFilter = 'ALL';
  Set<String> _availableDepartments = {'ALL'};
  String _statusFilter = 'ALL';
  String? _selectedOrderId;
  Map<String, String> _orderShortForms = {};
  Map<String, bool> _billOpenedStatus = {};
  Map<String, int> _billPendingItemCounts = {};
  Map<String, bool> _orderIsLive = {};

  // Map to track local edits: OrderID_ItemID -> Controller
  final Map<String, TextEditingController> _controllers = {};

  // Track recently updated items to delay sorting move
  final Set<String> _recentlyUpdatedIds = {};

  void _markUpdated(String productId) {
    if (_recentlyUpdatedIds.contains(productId)) return; // Already tracking

    setState(() {
      _recentlyUpdatedIds.add(productId);
    });

    // Wait 5 seconds then remove and refresh sorting
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _recentlyUpdatedIds.remove(productId);
          _processStockOrders();
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    if (widget.onlyTodayOrdered) {
      fromDate = now;
      toDate = now;
    } else {
      fromDate = widget.initialFromDate ?? now;
      toDate = widget.initialToDate ?? now;
    }

    if (widget.initialBranchId != null) {
      selectedBranchId = widget.initialBranchId!;
    }

    if (widget.initialOrderId != null) {
      _selectedOrderId = widget.initialOrderId;
    }

    if (widget.initialIsReportView != null) {
      _isReportView = widget.initialIsReportView!;
    }

    AppGridSettings.init();
    AppGridSettings.columnCount.addListener(_onGridSettingChanged);

    _bootstrap();
  }

  void _onGridSettingChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppGridSettings.columnCount.removeListener(_onGridSettingChanged);
    for (var controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _getUserRole();
    await _fetchBranches();
    await _fetchDepartments();
    await _fetchCategories();
    await _fetchStockOrders();
  }

  Future<void> _getUserRole() async {
    const storage = FlutterSecureStorage();
    String? role = await storage.read(key: 'userRole');
    String? rawCats = (await storage.read(key: 'userStockCategoryIds')) ??
        (await storage.read(key: 'userKitchenCategoryIds'));
    final cats = rawCats != null && rawCats.isNotEmpty
        ? rawCats.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    setState(() {
      _userRole = role?.toLowerCase() ?? '';
      _chefAssignedCategoryIds = cats;
    });
  }

  // Removed _getToken() as it is handled by ApiService

  double _getFixedChefQty(String? branchName, String? categoryName) {
    return 0;
  }

  Future<void> _fetchBranches({bool forceRefresh = false}) async {
    setState(() => _loadingBranches = true);
    try {
      final docs = await ApiService.instance.fetchBranches(
        forceRefresh: forceRefresh,
      );
      final list = <Map<String, String>>[];
      for (var b in docs) {
        final id = (b['id'] ?? b['_id'])?.toString();
        final name = (b['name'] ?? 'Unnamed Branch').toString();
        if (id != null) list.add({'id': id, 'name': name});
      }
      setState(() => branches = list);
    } catch (e) {
      debugPrint('fetchBranches error: $e');
      setState(
        () => branches = [
          {'id': '1', 'name': 'Factory'},
        ],
      );
    } finally {
      setState(() => _loadingBranches = false);
    }
  }

  Future<void> _fetchDepartments({bool forceRefresh = false}) async {
    try {
      final docs = await ApiService.instance.fetchDepartments(
        forceRefresh: forceRefresh,
      );
      setState(() {
        departments = docs.cast<Map<String, dynamic>>();
      });
    } catch (e) {
      debugPrint('Error fetching departments: $e');
    }
  }

  // Helper
  String _formatQty(num val) {
    if (val % 1 == 0) return val.toInt().toString();
    return val.toStringAsFixed(2);
  }

  Future<void> _fetchCategories({bool forceRefresh = false}) async {
    try {
      final docs = await ApiService.instance.fetchCategories(
        forceRefresh: forceRefresh,
      );
      setState(() {
        categories = docs.cast<Map<String, dynamic>>();
      });
    } catch (e) {
      debugPrint('Error fetching categories: $e');
    }
  }

  List<Map<String, dynamic>> _availableBranches = [];
  Future<void> _handleFullRefresh() async {
    setState(() {
      final now = DateTime.now();
      fromDate = now;
      toDate = now;
      selectedBranchId = widget.initialBranchId ?? 'ALL';
      _selectedCategoryFilter = 'ALL';
      _selectedDepartmentFilter = 'ALL';
      _statusFilter = 'ALL'; // Reset status filter on refresh
      _loading = true; // Show loader
    });
    // Force refresh all data
    await _fetchBranches(forceRefresh: true);
    await _fetchDepartments(forceRefresh: true);
    await _fetchCategories(forceRefresh: true);
    await _fetchStockOrders(forceRefresh: true);
  }

  Future<void> _fetchStockOrders({bool forceRefresh = false}) async {
    if (fromDate == null) return;

    // Only show loader if we don't have data or we are forcing a refresh
    if (forceRefresh || stockOrders.isEmpty) {
      setState(() {
        _loading = true;
        // Do not clear stockOrders here if we want to keep showing old data while refreshing?
        // But usually refresh means we want to see new state.
        // Let's clear perfectly if forceRefresh, otherwise keep it.
        if (forceRefresh) stockOrders = [];
      });
      // Clear old controllers on refresh
      _controllers.clear();
    }

    try {
      final docs = await ApiService.instance.fetchStockOrders(
        fromDate: fromDate!,
        toDate: toDate,
        forceRefresh: forceRefresh,
      );

      setState(() {
        stockOrders = docs.cast<Map<String, dynamic>>();
        stockOrders.sort((a, b) {
          final dateA = DateTime.tryParse(a['createdAt'] ?? '');
          final dateB = DateTime.tryParse(b['createdAt'] ?? '');
          if (dateA == null && dateB == null) return 0;
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateB.compareTo(dateA);
        });

        _processStockOrders();
      });
    } catch (e) {
      debugPrint('fetchStockOrders error: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  void _processStockOrders() {
    // 1. No need to filter available branches from orders. Use logic 'branches' from _fetchBranches.
    // Removed complex logic that filtered available branches and reset selectedBranchId
    // This ensures if a user selects a branch, it STAYS selected even if no data is present.

    // 2. Pre-calculate Consolidated Data
    Map<String, Map<String, dynamic>> productGroups = {};
    double totalReqAmt = 0;
    double totalSent = 0;

    final Set<String> branchCodes = {};
    DateTime? maxDeliveryDate;
    DateTime? maxCreatedDate;

    // PHASE 1: Generate Short Codes & Pre-Calculations (Using ALL Orders for Branch)
    // This ensures indices (ETT-01, ETT-02) match the Home Screen regardless of Live/Stock visibility.

    final Map<String, List<Map<String, dynamic>>> ordersByBranch = {};

    // Filter by Branch selection only for short code generation context
    final allBranchOrders = stockOrders.where((o) {
      final b = o['branch'];
      final bid = b is Map ? (b['id'] ?? b['_id'])?.toString() : null;
      return selectedBranchId == 'ALL' || bid == selectedBranchId.toString();
    }).toList();

    for (var o in allBranchOrders) {
      final b = o['branch'];
      final bName = b is Map ? (b['name'] ?? 'UNK').toString() : 'UNK';
      ordersByBranch.putIfAbsent(bName, () => []).add(o);
    }

    _orderShortForms.clear();
    _billOpenedStatus.clear();
    _billPendingItemCounts.clear();
    _orderIsLive.clear();

    for (var entry in ordersByBranch.entries) {
      final bName = entry.key;
      final branchOrders = entry.value;
      branchOrders.sort((a, b) {
        final dateA = DateTime.tryParse(a['createdAt'] ?? '') ?? DateTime(0);
        final dateB = DateTime.tryParse(b['createdAt'] ?? '') ?? DateTime(0);
        return dateA.compareTo(dateB);
      });

      final code = bName.length > 3
          ? bName.substring(0, 3).toUpperCase()
          : bName.toUpperCase();

      // Track used codes for uniqueness within this branch group
      final Set<String> usedCodes = {};

      for (int i = 0; i < branchOrders.length; i++) {
        final order = branchOrders[i];
        final id = (order['id'] ?? order['_id']).toString();

        // Generate Short Code
        String suffix = (i + 1).toString().padLeft(2, '0');
        final invoice = (order['invoiceNumber'] ?? '').toString();
        if (invoice.isNotEmpty && invoice.contains('-')) {
          final internalParts = invoice.split('-');
          final lastPart = internalParts.last;
          if (int.tryParse(lastPart) != null) {
            suffix = lastPart.padLeft(2, '0');
          }
        }

        String finalCode = '$code-$suffix';

        // Ensure Uniqueness
        if (usedCodes.contains(finalCode)) {
          int counter = 2;
          while (usedCodes.contains('${finalCode}_$counter')) {
            counter++;
          }
          finalCode = '${finalCode}_$counter';
        }
        usedCodes.add(finalCode);

        _orderShortForms[id] = finalCode;

        // Determine if "Opened"
        final items = (order['items'] as List?) ?? [];
        bool isOpened = items.any((item) {
          final s = (item['status'] as String?)?.toLowerCase() ?? 'pending';
          return s != 'ordered' && s != 'pending';
        });
        _billOpenedStatus[id] = isOpened;

        // Calculate Pending Items
        int pendingItems = 0;
        for (var item in items) {
          if (isChef) {
            final product = item['product'];
            final pMap = product is Map ? product : {};
            final catObj = pMap['category'];
            final cId = (catObj is Map ? (catObj['id'] ?? catObj['_id']) : catObj)?.toString() ?? '';
            if (_chefAssignedCategoryIds.isEmpty || cId.isEmpty || !_chefAssignedCategoryIds.contains(cId)) {
              continue;
            }
          }
          bool isDone = false;
          if (isChef) {
            isDone = ((item['sendingQty'] as num?) ?? 0) > 0;
          } else if (isSupervisor) {
            isDone = ((item['confirmedQty'] as num?) ?? 0) > 0;
          } else if (isDriver) {
            isDone = ((item['pickedQty'] as num?) ?? 0) > 0;
          } else {
            isDone = ((item['sendingQty'] as num?) ?? 0) > 0;
          }
          if (!isDone) pendingItems++;
        }
        _billPendingItemCounts[id] = pendingItems;

        // Determine if Live
        final now = DateTime.now();
        final cDate = DateTime.tryParse(order['createdAt'] ?? '')?.toLocal();
        final dDate = DateTime.tryParse(order['deliveryDate'] ?? '')?.toLocal();
        bool isSameDay = false;
        if (cDate != null && dDate != null) {
          bool isOrderedToday =
              cDate.year == now.year &&
              cDate.month == now.month &&
              cDate.day == now.day;
          bool isDeliveryToday =
              dDate.year == now.year &&
              dDate.month == now.month &&
              dDate.day == now.day;
          isSameDay = isOrderedToday && isDeliveryToday;
        }
        _orderIsLive[id] = isSameDay;
      }
    }

    // PHASE 2: Apply Live/Stock Filters & Order Selection
    final filteredOrders = allBranchOrders
        .where((o) {
          final id = (o['id'] ?? o['_id']).toString();
          
          // Filter out completed bills (nothing pending)
          int pending = _billPendingItemCounts[id] ?? 0;
          if (pending == 0) return false;

          // Live vs Stock Filter
          bool isSameDayOrder = _orderIsLive[id] ?? false;

          if (widget.onlyTodayOrdered) {
            return isSameDayOrder;
          } else {
            return !isSameDayOrder;
          }
        })
        .where((o) {
          // Selected Order Filter
          if (_selectedOrderId == null || _selectedOrderId == 'ALL')
            return true;
          final id = (o['id'] ?? o['_id']).toString();
          return id == _selectedOrderId;
        })
        .toList();

    final finalFilteredOrders =
        filteredOrders; // For compatibility with lower code

    _visibleStockOrders = finalFilteredOrders;
    Set<String> uniqueCategories = {}; // Init Set
    Set<String> uniqueDepartments = {'ALL'}; // Init Set for Footer

    for (var order in finalFilteredOrders) {
      final orderId = order['id'] ?? order['_id'];

      final branch = order['branch'];
      String code = 'UNK';
      if (branch is Map && branch['name'] != null) {
        String name = branch['name'];
        code = name.length > 3
            ? name.substring(0, 3).toUpperCase()
            : name.toUpperCase();
      }

      final dDate = DateTime.tryParse(order['deliveryDate'] ?? '');
      if (dDate != null) {
        if (maxDeliveryDate == null || dDate.isAfter(maxDeliveryDate))
          maxDeliveryDate = dDate;
      }

      final cDate = DateTime.tryParse(order['createdAt'] ?? '');
      if (cDate != null) {
        if (maxCreatedDate == null || cDate.isAfter(maxCreatedDate))
          maxCreatedDate = cDate;
      }

      final items = (order['items'] as List?) ?? [];
      for (var item in items) {
        final product = item['product'];
        final pMap = product is Map ? product : {};
        dynamic catObj = pMap['category'];

        // Resolve Category Map for ID and Dept checks
        String cId = '';
        Map<String, dynamic>? cMap;
        if (catObj is Map) {
          cId = catObj['id'] ?? catObj['_id'] ?? '';
          cMap = catObj as Map<String, dynamic>;
        } else if (catObj is String) {
          cId = catObj;
          final found = categories.firstWhere(
            (c) => c['id'] == cId,
            orElse: () => {},
          );
          if (found.isNotEmpty) cMap = found;
        }

        // Filter by Chef assigned categories
        if (isChef) {
          if (_chefAssignedCategoryIds.isEmpty || cId.isEmpty || !_chefAssignedCategoryIds.contains(cId)) {
            continue;
          }
        }

        // Filter by Category if set
        if (widget.categoryId != null) {
          if (cId != widget.categoryId) continue;
        }
        // Filter by Department if set
        else if (widget.departmentId != null) {
          String dId = '';
          if (cMap != null) {
            final d = cMap['department'];
            if (d is Map)
              dId = d['id'] ?? d['_id'] ?? '';
            else if (d is String)
              dId = d;
          }
          if (dId != widget.departmentId) continue;
        }

        // ... (rest of processing)

        branchCodes.add(code);

        // product is already declared above
        String pid = '';
        String pName = 'Unknown';
        String pImage = '';
        Map<String, dynamic> pObj = {};

        if (product is Map) {
          pid = product['id'] ?? product['_id'] ?? '';
          pName = product['name'] ?? 'Unknown';
          pObj = product as Map<String, dynamic>;
        } else {
          pid = product.toString();
        }

        // Metadata
        final meta = _getItemMetadata(product);
        pName = meta['name']!;
        final dept = meta['department']!;
        final cat = meta['category']!;

        // 1. Collect Departments (from all items in branch/date)
        uniqueDepartments.add(dept);

        // 2. Filter by Selected Department (Footer)
        if (_selectedDepartmentFilter != 'ALL' &&
            dept != _selectedDepartmentFilter) {
          continue;
        }

        // 3. Collect Categories (only from items in selected department)
        uniqueCategories.add(cat);

        // 4. Filter by Selected Category
        if (_selectedCategoryFilter != 'ALL' &&
            cat != _selectedCategoryFilter) {
          continue;
        }

        final reqQty = ((item['requiredQty'] as num?) ?? 0).toDouble();
        final sentQty = ((item['sendingQty'] as num?) ?? 0).toDouble();
        final status = item['status'] ?? 'pending';

        if (!productGroups.containsKey(pid)) {
          productGroups[pid] = {
            'type': 'item',
            'productId': pid,
            'productName': pName,
            'product': pObj, // Store full object for image
            'departmentName': dept,
            'categoryName': cat,
            'requiredQty': 0.0,
            'sendingQty': 0.0,
            'confirmedQty': 0.0,
            'pickedQty': 0.0, // NEW: Aggregate Picked
            'inStock': 0,
            'statuses': <String>{},
            'originalItems': [], // Track source items for updating
            'price': 0.0,
            'unit': '',
          };
        }

        final grp = productGroups[pid]!;
        grp['requiredQty'] = (grp['requiredQty'] as double) + reqQty;
        grp['sendingQty'] = (grp['sendingQty'] as double) + sentQty;
        grp['confirmedQty'] =
            (grp['confirmedQty'] as double) +
            ((item['confirmedQty'] as num?) ?? 0).toDouble();
        grp['pickedQty'] =
            (grp['pickedQty'] as double) +
            ((item['pickedQty'] as num?) ?? 0).toDouble();

        if (!grp.containsKey('receivedQty')) grp['receivedQty'] = 0.0;

        if (item['status'] == 'received') {
          // Logic: If status is received, we count the picked qty as received (or confirmed if picked is 0, etc.)
          final p = ((item['pickedQty'] as num?) ?? 0).toDouble();
          final c = ((item['confirmedQty'] as num?) ?? 0).toDouble();
          final s = ((item['sendingQty'] as num?) ?? 0).toDouble();
          final val = p > 0 ? p : (c > 0 ? c : s);
          grp['receivedQty'] = (grp['receivedQty'] as double) + val;
        }

        (grp['statuses'] as Set).add(status);
        if (((item['confirmedQty'] as num?) ?? 0) > 0) {
          (grp['statuses'] as Set).add('confirmed');
        }
        if (((item['pickedQty'] as num?) ?? 0) > 0) {
          (grp['statuses'] as Set).add('picked');
        }
        (grp['originalItems'] as List).add({
          'orderId': orderId,
          'item': item, // Reference for update
          'branchCode': code,
        });

        // Totals & Metadata
        double price = 0.0;
        String unit = '';

        if (product is Map) {
          if (product['defaultPriceDetails'] != null &&
              product['defaultPriceDetails'] is Map) {
            final details = product['defaultPriceDetails'];
            price = ((details['price'] ?? 0) as num).toDouble();
            final qty = ((details['quantity'] ?? 0) as num).toDouble();
            final u = details['unit'] ?? '';
            unit = '${_formatQty(qty)}$u';
          } else {
            price = ((product['price'] ?? 0) as num).toDouble();
            unit = product['unit'] ?? '';
          }
        }

        grp['price'] = price;
        grp['unit'] = unit;
      }
    }

    // Update Available Categories
    final sortedCats = uniqueCategories.toList()..sort();
    _availableCategories = ['ALL', ...sortedCats];

    final dateFmt = DateFormat('MMM d, h:mm a');
    _headerDeliveryStr = maxDeliveryDate != null
        ? dateFmt.format(
            maxDeliveryDate.add(const Duration(hours: 5, minutes: 30)),
          )
        : '';
    _headerCreatedStr = maxCreatedDate != null
        ? dateFmt.format(
            maxCreatedDate.add(const Duration(hours: 5, minutes: 30)),
          )
        : '';
    _headerBranchCodes = branchCodes.join(', ');

    // Flatten groups to list and Sort
    List<Map<String, dynamic>> rawList = productGroups.values
        .toList()
        .cast<Map<String, dynamic>>();

    // Apply Status Filter (APPROVED / NOT APPROVED)
    if (_statusFilter != 'ALL') {
      rawList = rawList.where((item) {
        bool isApproved = false;
        // Logic same as sort logic for "Done" items
        if (isChef) {
          isApproved = ((item['sendingQty'] as num?) ?? 0) > 0;
        } else if (isSupervisor) {
          isApproved = ((item['confirmedQty'] as num?) ?? 0) > 0;
        } else if (isDriver) {
          isApproved = ((item['pickedQty'] as num?) ?? 0) > 0;
        } else {
          // Determine logic for Factory or others - defaulting to Chef logic (Sending > 0) or just ignore
          // Let's assume sending > 0 for now as generic "Action Taken"
          isApproved = ((item['sendingQty'] as num?) ?? 0) > 0;
        }

        if (_statusFilter == 'APPROVED') {
          return isApproved;
        } else {
          return !isApproved;
        }
      }).toList();
    }

    // 1. Grid List (Alphabetical Only - in active grid mode, hide completed items for the user's role)
    List<Map<String, dynamic>> gridList = List.from(rawList);
    if (_statusFilter == 'ALL') {
      gridList = gridList.where((item) {
        if (isChef) {
          return ((item['sendingQty'] as num?) ?? 0) == 0;
        } else if (isSupervisor) {
          return ((item['confirmedQty'] as num?) ?? 0) == 0;
        } else if (isDriver) {
          return ((item['pickedQty'] as num?) ?? 0) == 0;
        }
        return true;
      }).toList();
    }
    gridList.sort((a, b) {
      int cmp = (a['departmentName'] ?? '').compareTo(
        b['departmentName'] ?? '',
      );
      if (cmp != 0) return cmp;

      cmp = (a['categoryName'] ?? '').compareTo(b['categoryName'] ?? '');
      if (cmp != 0) return cmp;

      return (a['productName'] ?? '').compareTo(b['productName'] ?? '');
    });

    // 2. Report List (Status Sorting - "Done" items to bottom)
    rawList.sort((a, b) {
      int cmp = (a['departmentName'] ?? '').compareTo(
        b['departmentName'] ?? '',
      );
      if (cmp != 0) return cmp;

      cmp = (a['categoryName'] ?? '').compareTo(b['categoryName'] ?? '');
      if (cmp != 0) return cmp;

      // Sort Approved/Done items to bottom of category
      bool aDone = false;
      bool bDone = false;

      if (isChef) {
        aDone = ((a['sendingQty'] as num?) ?? 0) > 0;
        bDone = ((b['sendingQty'] as num?) ?? 0) > 0;
      } else if (isSupervisor) {
        aDone = ((a['confirmedQty'] as num?) ?? 0) > 0;
        bDone = ((b['confirmedQty'] as num?) ?? 0) > 0;
      } else if (isDriver) {
        aDone = ((a['pickedQty'] as num?) ?? 0) > 0;
        bDone = ((b['pickedQty'] as num?) ?? 0) > 0;
      }

      // Delay sorting move for recently updated items
      final aId = (a['productId'] as String?) ?? '';
      final bId = (b['productId'] as String?) ?? '';

      if (_recentlyUpdatedIds.contains(aId)) {
        aDone = false;
      }
      if (_recentlyUpdatedIds.contains(bId)) {
        bDone = false;
      }

      if (aDone != bDone) {
        return aDone ? 1 : -1; // Done Items LAST
      }

      return (a['productName'] ?? '').compareTo(b['productName'] ?? '');
    });

    // Define Totals Calculation
    Map<String, Map<String, double>> categoryTotals = {};
    Map<String, Map<String, double>> departmentTotals = {};
    // Reset global totals to calculate from filtered list
    totalReqAmt = 0;
    totalSent = 0;

    for (var item in rawList) {
      final cat = item['categoryName'] as String;
      final dept = item['departmentName'] as String;
      final price = (item['price'] as num).toDouble();
      final req = (item['requiredQty'] as num).toDouble();
      final sent = (item['sendingQty'] as num).toDouble();

      // Global Totals (Filtered)
      totalReqAmt += (req * price);
      totalSent += sent;

      // Category Totals
      if (!categoryTotals.containsKey(cat)) {
        categoryTotals[cat] = {
          'req': 0.0,
          'sent': 0.0,
          'conf': 0.0,
          'pick': 0.0,
        };
      }
      final cTotals = categoryTotals[cat]!;
      cTotals['req'] = (cTotals['req']!) + req;
      cTotals['sent'] = (cTotals['sent']!) + sent;
      cTotals['conf'] =
          (cTotals['conf']!) + ((item['confirmedQty'] as num).toDouble());
      cTotals['pick'] =
          (cTotals['pick']!) + ((item['pickedQty'] as num).toDouble());

      // Department Totals
      if (!departmentTotals.containsKey(dept)) {
        departmentTotals[dept] = {
          'req': 0.0,
          'sent': 0.0,
          'conf': 0.0,
          'pick': 0.0,
        };
      }
      final dTotals = departmentTotals[dept]!;
      dTotals['req'] = (dTotals['req']!) + req;
      dTotals['sent'] = (dTotals['sent']!) + sent;
      dTotals['conf'] =
          (dTotals['conf']!) + ((item['confirmedQty'] as num).toDouble());
      dTotals['pick'] =
          (dTotals['pick']!) + ((item['pickedQty'] as num).toDouble());
    }

    List<Map<String, dynamic>> generateList(List<Map<String, dynamic>> source) {
      List<Map<String, dynamic>> res = [];
      String? lastDept;
      String? lastCat;
      int sIdx = 0;

      for (var item in source) {
        final dept = item['departmentName'] as String;
        final cat = item['categoryName'] as String;

        if (dept != lastDept && widget.categoryId == null) {
          final dTotals =
              departmentTotals[dept] ??
              {'req': 0.0, 'sent': 0.0, 'conf': 0.0, 'pick': 0.0};
          res.add({'type': 'header_dept', 'title': dept, 'totals': dTotals});
          lastDept = dept;
          lastCat = null;
        }
        if (cat != lastCat && widget.categoryId == null) {
          final totals =
              categoryTotals[cat] ??
              {'req': 0.0, 'sent': 0.0, 'conf': 0.0, 'pick': 0.0};
          res.add({'type': 'header_cat', 'title': cat, 'totals': totals});
          lastCat = cat;
        }
        item['stripeIndex'] = sIdx++;
        res.add(item);
      }
      return res;
    }

    _consolidatedItemsReport = generateList(rawList);
    _consolidatedItemsGrid = generateList(gridList);
    _consolidatedItems =
        _consolidatedItemsReport; // Default to report view logic for others

    _headerSubtitle =
        '${_consolidatedItems.where((i) => i['type'] == 'item').length} Products     Req Amt: ${totalReqAmt.toInt()}     Snt Qty: ${_formatQty(totalSent)}';
    _availableDepartments = uniqueDepartments; // Update Footer Options
    _combinedOrder = null;
  }

  Map<String, String> _getItemMetadata(dynamic product) {
    final pMap = product is Map ? product : {};
    final pName = pMap['name'] ?? 'Unknown Product';

    // Extract Category and Dept
    // If product has populated category object
    dynamic catObj = pMap['category'];
    String catName = 'Uncategorized';
    String deptName = 'No Department';

    if (catObj is String) {
      // ID reference, look up in categories list
      final foundCat = categories.firstWhere(
        (c) => c['id'] == catObj,
        orElse: () => {},
      );
      if (foundCat.isNotEmpty) {
        catName = foundCat['name'] ?? 'Uncategorized';
        // Check dept in category
        final d = foundCat['department'];
        if (d is Map)
          deptName = d['name'] ?? 'No Department';
        else if (d is String) {
          final foundDept = departments.firstWhere(
            (dp) => dp['id'] == d,
            orElse: () => {},
          );
          if (foundDept.isNotEmpty)
            deptName = foundDept['name'] ?? 'No Department';
        }
      }
    } else if (catObj is Map) {
      catName = catObj['name'] ?? 'Uncategorized';
      final d = catObj['department'];
      if (d is Map)
        deptName = d['name'] ?? 'No Department';
      else if (d is String) {
        final foundDept = departments.firstWhere(
          (dp) => dp['id'] == d,
          orElse: () => {},
        );
        if (foundDept.isNotEmpty)
          deptName = foundDept['name'] ?? 'No Department';
      }
    }

    return {'name': pName, 'category': catName, 'department': deptName};
  }

  // Helper to get unique ID for controller key
  String _getItemKey(String orderId, dynamic item) {
    String pid = '';
    if (item['product'] is Map) {
      pid = item['product']['id'] ?? item['product']['_id'] ?? '';
    } else {
      pid = item['product']?.toString() ?? '';
    }
    return '${orderId}_$pid';
  }

  Future<void> _updateItemStatus(
    String orderId,
    Map<String, dynamic> itemToUpdate,
    double newSentQty, {
    String? pName,
  }) async {
    final token = await ApiService.storage.read(key: 'token');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Updating...'),
        duration: Duration(milliseconds: 500),
      ),
    );

    try {
      final nowStr = DateTime.now().toUtc().toIso8601String();
      // 1. Find the order to get full list of items
      // We need to send ALL items back to Payload CMS to update the array properly,
      // or at least that's the safest way without a custom endpoint.
      // We use the local `stockOrders` list which should be up to date with `itemToUpdate` reference generally,
      // but let's be safe and use parameters.

      final orderIndex = stockOrders.indexWhere(
        (o) => (o['id'] ?? o['_id']) == orderId,
      );
      if (orderIndex == -1) {
        debugPrint('Order not found locally for update');
        return;
      }
      final order = stockOrders[orderIndex];
      final currentItems = (order['items'] as List?) ?? [];

      // 2. Prepare Items Payload
      // We must map existing items to the format expected by API
      // Usually: { "product": "ID", "sendingQty": N, "status": "S", ... }

      List<Map<String, dynamic>> apiItems = [];
      bool found = false;

      for (var item in currentItems) {
        // Identify item by product ID
        String pid = '';
        if (item['product'] is Map) {
          pid = item['product']['id'] ?? item['product']['_id'] ?? '';
        } else {
          pid = item['product']?.toString() ?? '';
        }

        String targetPid = '';
        if (itemToUpdate['product'] is Map) {
          targetPid =
              itemToUpdate['product']['id'] ??
              itemToUpdate['product']['_id'] ??
              '';
        } else {
          targetPid = itemToUpdate['product']?.toString() ?? '';
        }

        // Clone item for API
        Map<String, dynamic> apiItem = Map<String, dynamic>.from(item);

        if (pid == targetPid) {
          found = true;
          // Fix Product to be ID string for the updated item
          apiItem['product'] = pid;
          apiItem['sendingQty'] = newSentQty;
          apiItem['status'] = 'sending';
          apiItem['sendingDate'] = nowStr;

          itemToUpdate['status'] = 'sending';
          itemToUpdate['sendingQty'] = newSentQty;
          itemToUpdate['sendingDate'] = nowStr;
        }

        apiItems.add(apiItem);
      }

      if (!found) {
        debugPrint('Item not found in order items list');
        return;
      }

      // 3. Send PATCH Request
      final url = 'https://bfc.theblackforestcakes.com/api/stock-orders/$orderId';
      final res = await http.patch(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'items': apiItems}),
      );

      if (res.statusCode == 200) {
        // Success
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        String msg = 'Saved successfully';
        if (pName != null) {
          msg = '${_formatQty(newSentQty)} $pName Sending';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.green,
            duration: const Duration(milliseconds: 800),
          ),
        );
      } else {
        throw Exception('Failed to update: ${res.statusCode} ${res.body}');
      }
    } catch (e) {
      debugPrint('Error updating item: $e');
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _updateConfirmQty(
    String orderId,
    Map<String, dynamic> itemToUpdate,
    double qty, {
    String? pName,
    String? userId,
  }) async {
    final token = await ApiService.storage.read(key: 'token');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Confirming...'),
        duration: Duration(milliseconds: 500),
      ),
    );

    try {
      final nowStr = DateTime.now().toUtc().toIso8601String();
      final orderIndex = stockOrders.indexWhere(
        (o) => (o['id'] ?? o['_id']) == orderId,
      );
      if (orderIndex == -1) return;
      final order = stockOrders[orderIndex];
      final currentItems = (order['items'] as List?) ?? [];

      List<Map<String, dynamic>> apiItems = [];
      bool found = false;

      for (var item in currentItems) {
        String pid = '';
        if (item['product'] is Map) {
          pid = item['product']['id'] ?? item['product']['_id'] ?? '';
        } else {
          pid = item['product']?.toString() ?? '';
        }

        String targetPid = '';
        if (itemToUpdate['product'] is Map) {
          targetPid =
              itemToUpdate['product']['id'] ??
              itemToUpdate['product']['_id'] ??
              '';
        } else {
          targetPid = itemToUpdate['product']?.toString() ?? '';
        }

        Map<String, dynamic> apiItem = Map<String, dynamic>.from(item);

        if (pid == targetPid) {
          found = true;
          apiItem['product'] = pid;
          apiItem['confirmedQty'] = qty;
          apiItem['status'] = itemToUpdate['status'] ?? 'confirmed';
          apiItem['confirmedDate'] = nowStr;

          if (userId != null) {
            apiItem['confirmedBy'] = userId; // Keep for safety
            apiItem['confirmedUpdatedBy'] = userId; // Match JSON output
            apiItem['user'] = userId;
          }

          itemToUpdate['confirmedQty'] = qty;
          itemToUpdate['confirmedDate'] = nowStr;
        }
        apiItems.add(apiItem);
      }

      if (!found) return;

      final url = 'https://bfc.theblackforestcakes.com/api/stock-orders/$orderId';
      final res = await http.patch(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'items': apiItems}),
      );

      if (res.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        String msg = 'Confirmed successfully';
        if (pName != null) {
          msg = '${_formatQty(qty)} $pName Confirmed';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.green,
            duration: const Duration(milliseconds: 800),
          ),
        );
      } else {
        throw Exception('Failed to confirm: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('Error confirming qty: $e');
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error confirming: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Grouping Logic simplified / kept same but returns flat list for simplicity inside the card if needed,
  // currently re-using existing logic is fine but we need to handle the display.

  Future<void> _saveConsolidatedConfirm(Map<String, dynamic> entry) async {
    final pId = (entry['productId'] ?? '').toString();
    if (_savingProductIds.contains(pId)) return;
    _savingProductIds.add(pId);
    setState(() => _isSaving = true);
    try {
      _markUpdated(entry['productId']);
      final originalItems = entry['originalItems'] as List;
      double newTotalConfirmed = 0;

      for (var original in originalItems) {
        final item = original['item'] as Map<String, dynamic>;
        final orderId = original['orderId'] as String;
        final currentSent = ((item['sendingQty'] as num?) ?? 0).toDouble();

        // Confirm the current sent qty
        item['confirmedQty'] = currentSent;
        item['status'] = 'confirmed'; // Update status
        newTotalConfirmed += currentSent;

        await _updateConfirmQty(
          orderId,
          item,
          currentSent,
          pName: entry['productName'],
        );
      }

      setState(() {
        entry['confirmedQty'] = newTotalConfirmed;
        entry['statuses'] = {'confirmed'}; // Update local aggregate status
        _processStockOrders();
      });
    } finally {
      _savingProductIds.remove(pId);
      if (mounted) setState(() => _isSaving = _savingProductIds.isNotEmpty);
    }
  }

  // Update params to accept num/double
  Future<void> _saveStockOrder(
    Map<String, dynamic> entry,
    double totalQty,
  ) async {
    final pId = (entry['productId'] ?? '').toString();
    if (_savingProductIds.contains(pId)) return;
    _savingProductIds.add(pId);
    setState(() => _isSaving = true);
    try {
      double remaining = totalQty;
      final originalItems = entry['originalItems'] as List;
      Set<String> newStatuses = {};
      double newTotalSent = 0;

      // OPTIMIZATION: Single item case checks
      if (originalItems.length == 1) {
        final original = originalItems[0];
        final item = original['item'] as Map<String, dynamic>;
        final orderId = original['orderId'] as String;

        item['status'] = 'sending';
        item['sendingQty'] = totalQty;

        await _updateItemStatus(
          orderId,
          item,
          totalQty,
          pName: entry['productName'],
        );

        newStatuses.add('sending');
        newTotalSent = totalQty;

        // SPECIAL RULE: Ettayapuram Auto-Confirm (REMOVED)
      } else {
        // ... existing multi-item logic
        for (int i = 0; i < originalItems.length; i++) {
          final original = originalItems[i];
          final item = original['item'] as Map<String, dynamic>;
          final orderId = original['orderId'] as String;
          final req = ((item['requiredQty'] as num?) ?? 0).toDouble();

          double allocated = 0;
          double apply = 0;

          if (remaining > 0) {
            apply = (remaining >= req) ? req : remaining;
            allocated = apply;
            remaining -= apply;
          }

          // OVER-SENDING: Dump any remaining surplus into the last item
          if (i == originalItems.length - 1 && remaining > 0) {
            allocated += remaining;
            remaining = 0;
          }

          // Update Local
          item['status'] = 'sending';
          item['sendingQty'] = allocated;
          newTotalSent += allocated;
          newStatuses.add('sending');
          // API Update
          await _updateItemStatus(
            orderId,
            item,
            allocated,
            pName: entry['productName'],
          );

          // SPECIAL RULE: Ettayapuram Auto-Confirm (REMOVED)
        }
      }

      setState(() {
        entry['sendingQty'] = totalQty;
        entry['statuses'] = newStatuses;
        _processStockOrders();
      });
    } finally {
      _savingProductIds.remove(pId);
      if (mounted) setState(() => _isSaving = _savingProductIds.isNotEmpty);
    }
  }

  Future<void> _saveManualConsolidatedConfirm(
    Map<String, dynamic> entry,
    double newVal,
  ) async {
    final pId = (entry['productId'] ?? '').toString();
    if (_savingProductIds.contains(pId)) return;
    _savingProductIds.add(pId);
    setState(() => _isSaving = true);
    try {
      _markUpdated(entry['productId']);
      final originalItems = entry['originalItems'] as List;
      double remainingToAllocate = newVal;

      for (var original in originalItems) {
        final item = original['item'] as Map<String, dynamic>;
        final orderId = original['orderId'] as String;
        final currentSent = ((item['sendingQty'] as num?) ?? 0).toDouble();

        double allocated = 0;
        if (remainingToAllocate >= currentSent) {
          allocated = currentSent;
          remainingToAllocate -= currentSent;
        } else {
          allocated = remainingToAllocate;
          remainingToAllocate = 0;
        }

        if (remainingToAllocate > 0 && original == originalItems.last) {
          allocated += remainingToAllocate;
          remainingToAllocate = 0;
        }

        item['confirmedQty'] = allocated;
        item['status'] = 'confirmed'; // Update status
        await _updateConfirmQty(
          orderId,
          item,
          allocated,
          pName: entry['productName'],
        );
      }

      setState(() {
        entry['confirmedQty'] = newVal;
        if (newVal > 0) {
          final stats = (entry['statuses'] as Set);
          stats.add('confirmed'); // Add confirmed status
        }
        _processStockOrders();
      });
    } finally {
      _savingProductIds.remove(pId);
      if (mounted) setState(() => _isSaving = _savingProductIds.isNotEmpty);
    }
  }

  Future<void> _updatePickQty(
    String orderId,
    Map<String, dynamic> itemToUpdate,
    double qty, {
    String? pName,
    String? userId,
  }) async {
    final token = await ApiService.storage.read(key: 'token');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    try {
      final nowStr = DateTime.now().toUtc().toIso8601String();
      final orderIndex = stockOrders.indexWhere(
        (o) => (o['id'] ?? o['_id']) == orderId,
      );
      if (orderIndex == -1) return;
      final order = stockOrders[orderIndex];
      // We will construct the payload for this order
      // Assuming we need to send ALL items for this order or just the updated one?
      // Usually checking the API: if we send a partial list, it might replace them?
      // Let's assume we modify the specific item in the list and send the whole list back
      // OR if the backend supports partial updates on items array.
      // Based on previous code, we rebuild the list.

      final currentItems = (order['items'] as List?) ?? [];

      List<Map<String, dynamic>> apiItems = [];
      bool found = false;

      for (var item in currentItems) {
        String pid = '';
        if (item['product'] is Map) {
          pid = item['product']['id'] ?? item['product']['_id'] ?? '';
        } else {
          pid = item['product']?.toString() ?? '';
        }

        String targetPid = '';
        if (itemToUpdate['product'] is Map) {
          targetPid =
              itemToUpdate['product']['id'] ??
              itemToUpdate['product']['_id'] ??
              '';
        } else {
          targetPid = itemToUpdate['product']?.toString() ?? '';
        }

        Map<String, dynamic> apiItem = Map<String, dynamic>.from(item);

        if (pid == targetPid) {
          found = true;
          apiItem['product'] = pid;
          apiItem['pickedQty'] = qty;
          apiItem['status'] = 'picked';
          apiItem['pickedDate'] = nowStr;

          itemToUpdate['pickedQty'] = qty;
          itemToUpdate['status'] = 'picked';
          itemToUpdate['pickedDate'] = nowStr;

          if (userId != null) {
            apiItem['pickedBy'] = userId; // Keep for safety
            apiItem['pickedUpdatedBy'] = userId; // Match JSON output
            apiItem['user'] = userId;
          }
        }
        apiItems.add(apiItem);
      }

      if (!found) return;

      final url = 'https://bfc.theblackforestcakes.com/api/stock-orders/$orderId';
      await http.patch(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'items': apiItems}),
      );
      // Success feedback
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      String msg = 'Picked successfully';
      if (pName != null) {
        msg = '${_formatQty(qty)} $pName Picked';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.green,
          duration: const Duration(milliseconds: 800),
        ),
      );
    } catch (e) {
      debugPrint('Error picking qty: $e');
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error picking: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _saveManualConsolidatedPick(
    Map<String, dynamic> entry,
    double val,
  ) async {
    final pId = (entry['productId'] ?? '').toString();
    if (_savingProductIds.contains(pId)) return;
    _savingProductIds.add(pId);
    setState(() => _isSaving = true);
    try {
      _markUpdated(entry['productId']);
      double newVal = val;
      if (newVal < 0) newVal = 0;

      final originalItems = entry['originalItems'] as List;
      double newTotalPicked = 0;

      // Distribute logic
      double remaining = newVal;

      for (var original in originalItems) {
        final item = original['item'] as Map<String, dynamic>;
        final orderId = original['orderId'] as String;
        // Base allocation on confirmed qty
        final conf = ((item['confirmedQty'] as num?) ?? 0).toDouble();

        double apply = 0;
        if (remaining > 0) {
          // Try to match confirmed first
          apply = (remaining >= conf) ? conf : remaining;

          // Let's allow over-pick on last item if needed.
          if (original == originalItems.last) {
            apply = remaining;
          }
        }

        item['pickedQty'] = apply;
        item['status'] = 'picked';

        await _updatePickQty(orderId, item, apply, pName: entry['productName']);

        remaining -= apply;
        newTotalPicked += apply;
      }

      setState(() {
        entry['pickedQty'] = newTotalPicked;
        if (newTotalPicked > 0) entry['statuses'] = {'picked'};
        _processStockOrders();
      });
    } finally {
      _savingProductIds.remove(pId);
      if (mounted) setState(() => _isSaving = _savingProductIds.isNotEmpty);
    }
  }

  Future<void> _saveConsolidatedPick(Map<String, dynamic> entry) async {
    final pId = (entry['productId'] ?? '').toString();
    if (_savingProductIds.contains(pId)) return;
    _savingProductIds.add(pId);
    setState(() => _isSaving = true);
    try {
      _markUpdated(entry['productId']);
      final originalItems = entry['originalItems'] as List;
      double newTotalPicked = 0;

      for (var original in originalItems) {
        final item = original['item'] as Map<String, dynamic>;
        final orderId = original['orderId'] as String;
        final currentConfirmed = ((item['confirmedQty'] as num?) ?? 0)
            .toDouble();

        // Pick the current confirmed qty
        item['pickedQty'] = currentConfirmed;
        item['status'] = 'picked';
        newTotalPicked += currentConfirmed;

        await _updatePickQty(
          orderId,
          item,
          currentConfirmed,
          pName: entry['productName'],
        );
      }

      setState(() {
        entry['pickedQty'] = newTotalPicked;
        entry['statuses'] = {'picked'};
        _processStockOrders();
      });
    } finally {
      _savingProductIds.remove(pId);
      if (mounted) setState(() => _isSaving = _savingProductIds.isNotEmpty);
    }
  }

  // Category Filter State
  List<String> _availableCategories = ['ALL'];
  String _selectedCategoryFilter = 'ALL';

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDate: fromDate ?? now,
    );
    if (picked != null) {
      setState(() {
        fromDate = picked;
        toDate = picked;
        _selectedOrderId = null; // NEW: Reset bill filter
      });
      await _fetchStockOrders();
    }
  }

  Widget _buildDateSelector() {
    final safeFrom = fromDate ?? DateTime.now();
    final dateFmt = DateFormat('MMM d');
    final label = dateFmt.format(safeFrom);

    // Sort branches
    final displayBranches = List<Map<String, dynamic>>.from(branches);
    displayBranches.sort(
      (a, b) => (a['name'] as String).compareTo(b['name'] as String),
    );

    // Prepare Dropdown Items
    final List<DropdownMenuItem<String>> branchItems = [
      const DropdownMenuItem(
        value: 'ALL',
        child: Text(
          'ALL BRANCHES',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      ...displayBranches.map((b) {
        final name = (b['name'] as String? ?? 'UNK').toUpperCase();
        return DropdownMenuItem(
          value: b['id'] as String,
          child: Text(name, overflow: TextOverflow.ellipsis),
        );
      }),
    ];

    return Row(
      children: [
        // 1. Date Picker
        Expanded(
          flex: 2,
          child: InkWell(
            onTap: _pickDateRange,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        const SizedBox(width: 8),

        // 2. Branch Dropdown
        Expanded(
          flex: 3,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade400),
              borderRadius: BorderRadius.circular(8),
              color: Colors.white,
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value:
                    selectedBranchId != null &&
                        (selectedBranchId == 'ALL' ||
                            branches.any((b) => b['id'] == selectedBranchId))
                    ? selectedBranchId
                    : 'ALL',
                items: branchItems,
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      selectedBranchId = val;
                      _selectedOrderId = null; // NEW: Reset bill filter
                      _processStockOrders();
                    });
                  }
                },
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
                icon: const Icon(Icons.arrow_drop_down, color: Colors.black),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryChips() {
    if (_loadingBranches && branches.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        children: _availableCategories.map((cat) {
          final isSelected = _selectedCategoryFilter == cat;
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: ChoiceChip(
              label: Text(cat.toUpperCase()),
              selected: isSelected,
              onSelected: (bool selected) {
                setState(() {
                  _selectedCategoryFilter = cat;
                  _processStockOrders();
                });
              },
              showCheckmark: false,
              backgroundColor: const Color(
                0xFF260206,
              ), // Match branch chip inactive
              selectedColor: Colors.red, // Match active
              labelStyle: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Colors.transparent),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBillScrollBar() {
    if (_orderShortForms.isEmpty) return const SizedBox.shrink();

    final orderIds = _orderShortForms.keys.toList();
    final liveIds = orderIds.where((id) => _orderIsLive[id] == true).toList();
    final stockIds = orderIds.where((id) => _orderIsLive[id] != true).toList();

    // Sort descending (Latest First)
    liveIds.sort(
      (a, b) => _orderShortForms[b]!.compareTo(_orderShortForms[a]!),
    );
    stockIds.sort(
      (a, b) => _orderShortForms[b]!.compareTo(_orderShortForms[a]!),
    );

    List<Widget> children = [];

    // Determine relevant IDs based on mode
    List<String> relevantIds = widget.onlyTodayOrdered ? liveIds : stockIds;
    
    // Filter out completed bills (nothing pending)
    relevantIds = relevantIds.where((id) {
      int pending = _billPendingItemCounts[id] ?? 0;
      return pending > 0;
    }).toList();

    // Helper to build chip
    Widget buildChip(String id) {
      final isAll = id == 'ALL';

      String label = '';
      if (isAll) {
        // Count pending items ONLY for relevant orders
        int pendingCount = relevantIds
            .where((oid) => (_billOpenedStatus[oid] ?? false) == false)
            .length;
        String branchCode = 'ALL';
        if (relevantIds.isNotEmpty) {
          final firstShort = _orderShortForms[relevantIds.first] ?? '';
          if (firstShort.contains('-'))
            branchCode = firstShort.split('-').first;
        }
        label = '$branchCode($pendingCount)';
      } else {
        final baseLabel = _orderShortForms[id]!;
        final pendingCnt = _billPendingItemCounts[id] ?? 0;
        label = pendingCnt > 0 ? '$baseLabel ($pendingCnt)' : baseLabel;
      }

      final isSelected =
          (isAll && (_selectedOrderId == null || _selectedOrderId == 'ALL')) ||
          (_selectedOrderId == id);
      final isOpened = !isAll && (_billOpenedStatus[id] ?? false);

      // Fixed Green for ALL, Dynamic for others
      final chipColor = isAll
          ? Colors.green
          : (isOpened ? Colors.green : Colors.red);

      return Padding(
        padding: const EdgeInsets.only(right: 8.0),
        child: ChoiceChip(
          label: Text(label),
          selected: isSelected,
          onSelected: (selected) {
            setState(() {
              _selectedOrderId = isAll ? null : id;
              _processStockOrders();
            });
          },
          showCheckmark: false,
          backgroundColor: chipColor,
          selectedColor: isSelected ? Colors.blue : chipColor,
          labelStyle: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Colors.transparent),
          ),
        ),
      );
    }

    // ALL Chip Removed as per user request (Show separate bills only)
    // children.add(buildChip('ALL'));

    // Relevant Chips Only
    for (var id in relevantIds) {
      children.add(buildChip(id));
    }

    // Separator and old loop Removed

    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        children: children,
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
        return Colors.green;
      case 'fulfilled':
        return Colors.blue;
      case 'cancelled':
        return Colors.red;
      case 'ordered':
        return Colors.orange;
      case 'sending':
        return Colors.blueAccent;
      case 'confirmed':
        return Colors.green;
      case 'picked':
        return Colors.deepPurple;
      case 'received':
        return Colors.teal;
      case 'pending':
      default:
        return Colors.orange;
    }
  }

  Widget _buildStatusChip(String status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _getStatusColor(status),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  List<Widget> _buildGridSlivers() {
    List<Widget> slivers = [];
    List<Map<String, dynamic>> currentGroup = [];
    bool isUnderCategory = false; // Track if we are inside a category section

    // Check role for builder
    final isChef = _userRole == 'chef' || _userRole == 'kitchen';
    final isSupervisor = _userRole == 'supervisor' || isManager;

    void flushGroup() {
      if (currentGroup.isEmpty) return;
      final items = List<Map<String, dynamic>>.from(currentGroup); // copy
      currentGroup.clear();

      final colCount = AppGridSettings.columnCount.value;
      final aspectRatio = colCount == 2 ? 0.85 : 0.70;
      final spacing = colCount == 2 ? 12.0 : 6.0;

      if (isUnderCategory) {
        // Use BoxAdapter + GridView to safely apply decoration without semantics crash
        Widget decoratedGrid = SliverToBoxAdapter(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: colCount,
                childAspectRatio: aspectRatio,
                crossAxisSpacing: spacing,
                mainAxisSpacing: spacing,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                if (isChef) return _buildChefGridItem(item);
                if (isSupervisor) return _buildSupervisorGridItem(item);
                return _buildDriverGridItem(item);
              },
            ),
          ),
        );

        slivers.add(decoratedGrid);
        slivers.add(
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ); // Gap after section
      } else {
        // Normal SliverGrid (No background)
        Widget grid = SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: colCount,
              childAspectRatio: aspectRatio,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = items[index];
              if (isChef) return _buildChefGridItem(item);
              if (isSupervisor) return _buildSupervisorGridItem(item);
              return _buildDriverGridItem(item);
            }, childCount: items.length),
          ),
        );
        slivers.add(grid);
      }
    }

    for (var item in _consolidatedItemsGrid) {
      if (item['type'] == 'header_dept') {
        flushGroup();
        isUnderCategory = false; // Reset
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          (item['title'] ?? '').toString().toUpperCase(),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Colors.black87,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildTotalsText(item['totals']),
                    ],
                  ),
                  const Divider(color: Colors.black54, thickness: 2, height: 8),
                ],
              ),
            ),
          ),
        );
      } else if (item['type'] == 'header_cat') {
        flushGroup();
        isUnderCategory = true; // Start category section

        slivers.add(
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      (item['title'] ?? '').toString(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildTotalsText(item['totals']),
                ],
              ),
            ),
          ),
        );
      } else if (item['type'] == 'item') {
        currentGroup.add(item);
      }
    }
    flushGroup();

    // Fallback if no headers were found (e.g. filtered view or single list) but items exist
    // The loop handles 'item' type so it should be fine.
    // If _consolidatedItems has items but no headers, they are added to currentGroup and flushed at end.

    return slivers;
  }

  Widget _buildFactoryConsolidatedView() {
    // Filter out headers for clean data iteration if needed, OR verify _consolidatedItems structure.
    // _consolidatedItems contains: header_dept, header_cat, item.
    // We want to render a single long card with this structure.

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Card(
          elevation: 0,
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Header
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ALL BRANCHES CONSOLIDATED',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Delivery: $_headerDeliveryStr',
                      style: TextStyle(
                        color: Colors.blue[700],
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Created: $_headerCreatedStr',
                      style: TextStyle(color: Colors.grey[500], fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              // Table Header
              Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 12,
                ),
                child: Row(
                  children: [
                    const Expanded(
                      flex: 3,
                      child: Text(
                        'Product Name',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Ord',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Snt',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Con',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Pic',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Rec',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Content
              ..._consolidatedItemsReport.map((entry) {
                if (entry['type'] == 'header_dept') {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 16,
                    ),
                    child: Text(
                      (entry['title'] as String).toUpperCase(),
                      style: const TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  );
                } else if (entry['type'] == 'header_cat') {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 16,
                    ),
                    child: Text(
                      (entry['title'] as String).toUpperCase(),
                      style: const TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  );
                } else if (entry['type'] == 'item') {
                  final req = ((entry['requiredQty'] as num?) ?? 0).toDouble();
                  final sent = ((entry['sendingQty'] as num?) ?? 0).toDouble();
                  final conf = ((entry['confirmedQty'] as num?) ?? 0)
                      .toDouble();
                  final picked = ((entry['pickedQty'] as num?) ?? 0).toDouble();
                  final rec = ((entry['receivedQty'] as num?) ?? 0).toDouble();
                  final price = ((entry['price'] as num?) ?? 0).toDouble();
                  final unit = entry['unit'] ?? '';

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Colors.grey.shade100),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry['productName'] ?? 'Unknown',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${_formatQty(price)} $unit',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.grey[600],
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(req),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(sent),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.blue,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(conf),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.orange,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(picked),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.purple,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              rec > 0 ? _formatQty(rec) : '-',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.teal,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return const SizedBox.shrink();
              }),

              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStockOrderCard(Map<String, dynamic> order) {
    final orderId = (order['id'] ?? order['_id'])?.toString() ?? 'unknown';
    final invoiceNumber = order['invoiceNumber'] ?? 'No Invoice';
    final branchName = order['branch'] is Map
        ? order['branch']['name']
        : 'Unknown Branch';
    final status = order['status'] ?? 'pending';
    final items = (order['items'] as List?) ?? [];

    // Filter items first
    final filteredItems = items.where(_matchesCategory).toList();
    if (widget.categoryId != null && filteredItems.isEmpty) {
      return const SizedBox.shrink();
    }

    // Use filteredItems for counts and rendering
    final itemCount = filteredItems.length;
    final createdAt = DateTime.tryParse(order['createdAt'] ?? '');
    final deliveryDate = DateTime.tryParse(order['deliveryDate'] ?? '');
    final dateFmt = DateFormat('MMM d, h:mm a');
    final createdStr = createdAt != null
        ? dateFmt.format(createdAt.add(const Duration(hours: 5, minutes: 30)))
        : '';
    final deliveryStr = deliveryDate != null
        ? dateFmt.format(
            deliveryDate.add(const Duration(hours: 5, minutes: 30)),
          )
        : '';

    final isFactory =
        _userRole == 'factory' || _userRole == 'chef' || _userRole == 'kitchen';
    final isStrictFactory = _userRole == 'factory';
    final isSupervisor = _userRole == 'supervisor' || isManager;

    if (isStrictFactory) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    invoiceNumber,
                    style: TextStyle(color: Colors.grey[500], fontSize: 11),
                  ),
                  _buildStatusChip(status),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                branchName,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Delivery: $deliveryStr',
                    style: TextStyle(
                      color: Colors.blue[700],
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    createdStr,
                    style: TextStyle(color: Colors.grey[500], fontSize: 11),
                  ),
                ],
              ),

              const Divider(height: 16),

              // Table Header
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                color: const Color(0xFFEFEBE9),
                child: Row(
                  children: [
                    const Expanded(
                      flex: 3,
                      child: Text(
                        'Name',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Ord',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Snt',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Con',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Pic',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Center(
                        child: Text(
                          'Rec',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Items List
              ...filteredItems.map((item) {
                final product = item['product'];
                final pName =
                    (product is Map ? product['name'] : 'Unknown') ?? 'Unknown';
                final req = ((item['requiredQty'] as num?) ?? 0).toDouble();
                final sent = ((item['sendingQty'] as num?) ?? 0).toDouble();
                final conf = ((item['confirmedQty'] as num?) ?? 0).toDouble();
                final picked = ((item['pickedQty'] as num?) ?? 0).toDouble();
                final itemStatus =
                    (item['status'] as String?)?.toLowerCase() ?? 'pending';

                double received = 0;
                if (itemStatus == 'received') {
                  received = picked > 0 ? picked : (conf > 0 ? conf : sent);
                }

                // Price/Unit Logic
                double price = 0.0;
                String unit = '';
                if (product is Map) {
                  if (product['defaultPriceDetails'] is Map) {
                    final details = product['defaultPriceDetails'];
                    price = ((details['price'] ?? 0) as num).toDouble();
                    final qty = ((details['quantity'] ?? 0) as num).toDouble();
                    final u = details['unit'] ?? '';
                    unit = '${_formatQty(qty)}$u';
                  } else {
                    price = ((product['price'] ?? 0) as num).toDouble();
                    unit = product['unit'] ?? '';
                  }
                }

                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: received > 0
                        ? Colors.green.shade50
                        : Colors.red.shade50,
                    border: Border(
                      bottom: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pName,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${_formatQty(price)} $unit',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey[600],
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            _formatQty(req),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            _formatQty(sent),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.blue,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            _formatQty(conf),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.orange,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            _formatQty(picked),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.purple,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            received > 0 ? _formatQty(received) : '-',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.teal,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        initiallyExpanded: false, // Start collapsed
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invoiceNumber,
                  style: TextStyle(color: Colors.grey[500], fontSize: 11),
                ),
                _buildStatusChip(status),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              branchName,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 3),
            Text(
              'Delivery: $deliveryStr',
              style: TextStyle(
                color: Colors.blue[700],
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'Created: $createdStr',
              style: TextStyle(color: Colors.grey[500], fontSize: 11),
            ),
          ],
        ),
        subtitle: Builder(
          builder: (context) {
            double totalReqAmt = 0;
            double totalSent = 0;
            for (var item in filteredItems) {
              totalReqAmt += (item['requiredAmount'] ?? 0).toDouble();
              totalSent += ((item['sendingQty'] as num?) ?? 0).toDouble();
            }
            return Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(
                '$itemCount Items     Req Amt: ${totalReqAmt.toInt()}     Snt Qty: ${_formatQty(totalSent)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            );
          },
        ),
        children: [
          const Divider(height: 1),
          // Factory Header
          if (isFactory)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              child: Row(
                children: const [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Product Name',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Center(
                      child: Text(
                        'Ord',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Center(
                      child: Text(
                        'Snt',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            // Original Header for others
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              child: Row(
                children: [
                  const Expanded(
                    flex: 3,
                    child: Text(
                      'Name',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  if (!isSupervisor) ...[
                    const Expanded(
                      flex: 1,
                      child: Text(
                        'Prc',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const Expanded(
                      flex: 1,
                      child: Text(
                        'Req',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  const Expanded(
                    flex: 1,
                    child: Text(
                      'Snt',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (isSupervisor)
                    const Expanded(
                      flex: 1,
                      child: Text(
                        'Con',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  // ... Keep others if needed, simplifying for brevity based on request
                ],
              ),
            ),

          // Items
          ...() {
            // 1. Enrich Processed Items
            final List<Map<String, dynamic>> processedItems = [];
            for (var item in filteredItems) {
              final product = item['product'];
              final meta = _getItemMetadata(product);
              processedItems.add({
                'item': item,
                'dept': meta['department']!,
                'cat': meta['category']!,
                'name': meta['name']!,
              });
            }

            // 2. Sort
            processedItems.sort((a, b) {
              int cmp = (a['dept'] as String).compareTo(b['dept'] as String);
              if (cmp != 0) return cmp;
              cmp = (a['cat'] as String).compareTo(b['cat'] as String);
              if (cmp != 0) return cmp;
              return (a['name'] as String).compareTo(b['name'] as String);
            });

            final List<Widget> widgets = [];
            String? lastDept;
            String? lastCat;

            for (var entry in processedItems) {
              final item = entry['item'];
              final dept = entry['dept'] as String;
              final cat = entry['cat'] as String;

              if (widget.categoryId == null) {
                if (dept != lastDept) {
                  widgets.add(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 16,
                      ),
                      width: double.infinity,
                      alignment: Alignment.center,
                      child: Text(
                        dept.toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Colors.black87,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                  lastDept = dept;
                  lastCat = null;
                }

                if (cat != lastCat) {
                  widgets.add(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 16,
                      ),
                      width: double.infinity,
                      alignment: Alignment.center,
                      child: Text(
                        cat,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Colors.black87,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                  lastCat = cat;
                }
              }

              // Render Item
              final itemStatus = item['status'] ?? 'ordered';
              final isSending = itemStatus == 'sending';

              final product = item['product'];
              final productName =
                  (product is Map ? product['name'] : 'Unknown Product') ??
                  'Unknown Product';
              final req = ((item['requiredQty'] as num?) ?? 0).toDouble();
              final reqAmount = (item['requiredAmount'] ?? 0).toDouble();
              final unitPrice = req > 0 ? (reqAmount / req).round() : 0;
              final sent = ((item['sendingQty'] as num?) ?? 0).toDouble();
              // final inStock = (item['inStock'] ?? 0) as int; // Not used currently in row display logic consistently except below text
              // Actually inStock is usually on product. But `item['inStock']` in consolidated view was aggregated.
              // For individual card, `item` might have `inStock` if backend sends it.
              // If not, it won't show. Let's assume it's there or 0.

              final key = _getItemKey(orderId, item);
              final initialVal = (sent > 0) ? sent : req;

              if (!_controllers.containsKey(key)) {
                _controllers[key] = TextEditingController(
                  text: initialVal.toString(),
                );
              }
              final controller = _controllers[key]!;

              Widget row;
              if (isFactory) {
                // Factory Item Row
                row = InkWell(
                  onDoubleTap: () {
                    if (selectedBranchId == 'ALL') {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Cannot update when ALL Branches are selected. Please select a specific branch.',
                          ),
                          duration: Duration(milliseconds: 1500),
                        ),
                      );
                      return;
                    }
                    final currentVal = double.tryParse(controller.text) ?? req;
                    setState(() {
                      item['status'] = 'sending';
                      item['sendingQty'] = currentVal;
                    });
                    _updateItemStatus(
                      orderId,
                      item,
                      currentVal,
                      pName: productName,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: isSending
                          ? Colors.blue.withValues(alpha: 0.1)
                          : Colors.white,
                      border: Border(
                        bottom: BorderSide(color: Colors.grey.shade100),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                productName,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Text(
                                    'Price: $unitPrice',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'InStock: ${item['inStock'] ?? 0}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                  if (itemStatus != null) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      itemStatus.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: _getStatusColor(itemStatus),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(req),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Container(
                              height: 32,
                              width: 60,
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.grey.shade300),
                                borderRadius: BorderRadius.circular(4),
                                color: Colors.white,
                              ),
                              child: TextField(
                                controller: controller, // Reuse controller
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                                onSubmitted: (val) {
                                  if (selectedBranchId == 'ALL') {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Cannot update when ALL Branches are selected. Please select a specific branch.',
                                        ),
                                        duration: Duration(milliseconds: 1500),
                                      ),
                                    );
                                    return;
                                  }
                                  final v = double.tryParse(val) ?? req;
                                  setState(() {
                                    item['sendingQty'] = v;
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              } else {
                // Non-Factory Item Row (Original)
                row = Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isSending
                        ? Colors.blue.withValues(alpha: 0.1)
                        : Colors.white,
                    border: Border(
                      bottom: BorderSide(color: Colors.grey.shade100),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          productName,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (!isSupervisor) ...[
                        Expanded(
                          flex: 1,
                          child: Text(
                            unitPrice.toString(),
                            style: const TextStyle(fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Center(
                            child: Text(
                              _formatQty(req),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                      Expanded(
                        flex: 1,
                        child: Center(
                          child: Text(
                            _formatQty(sent),
                            style: TextStyle(
                              color: sent > 0 ? Colors.blueAccent : Colors.grey,
                              fontWeight: sent > 0
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      ),
                      if (isSupervisor) ...[
                        Expanded(
                          flex: 1,
                          child: InkWell(
                            onDoubleTap: () {
                              if (selectedBranchId == 'ALL') {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Cannot update when ALL Branches are selected. Please select a specific branch.',
                                    ),
                                    duration: Duration(milliseconds: 1500),
                                  ),
                                );
                                return;
                              }
                              // If already confirmed same amount, maybe allow re-confirm or just confirm.
                              // If already confirmed same amount, maybe allow re-confirm or just confirm.
                              // Logic: User wants to confirm "snt qty".
                              // Actually instruction says: "show snt qty number there if we double tap the qty number need to store in Confirmed Qty"
                              final val = sent;
                              _updateConfirmQty(
                                orderId,
                                item,
                                val.toDouble(),
                                pName: productName,
                              );
                              setState(() {
                                item['confirmedQty'] = val;
                              });
                            },
                            child: Center(
                              child: Text(
                                (item['confirmedQty'] != null
                                    ? _formatQty(item['confirmedQty'])
                                    : _formatQty(sent)),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: (item['confirmedQty'] != null)
                                      ? Colors.blue
                                      : Colors.grey,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }

              widgets.add(row);
            }

            return widgets;
          }(),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  String? _resolveItemImageUrl(Map<String, dynamic> entry) {
    final direct = _cleanImageUrl(entry['imageUrl']) ??
        _cleanImageUrl(entry['image']) ??
        _cleanImageUrl(entry['productImage']) ??
        _cleanImageUrl(entry['thumbnail']);
    if (direct != null) return direct;

    final product = entry['product'];
    if (product is Map) {
      if (product['images'] != null &&
          product['images'] is List &&
          (product['images'] as List).isNotEmpty) {
        for (var imgItem in product['images']) {
          if (imgItem is Map) {
            final u = _cleanImageUrl(imgItem['image']) ??
                _cleanImageUrl(imgItem['url']) ??
                _cleanImageUrl(imgItem['thumbnailURL']) ??
                _cleanImageUrl(imgItem['thumbnailUrl']);
            if (u != null) return u;
          } else if (imgItem is String) {
            final u = _cleanImageUrl(imgItem);
            if (u != null) return u;
          }
        }
      }

      final pUrl = _cleanImageUrl(product['image']) ??
          _cleanImageUrl(product['thumbnail']) ??
          _cleanImageUrl(product['thumbnailURL']) ??
          _cleanImageUrl(product['thumbnailUrl']) ??
          _cleanImageUrl(product['featuredImage']);
      if (pUrl != null) return pUrl;
    }
    return null;
  }

  String? _cleanImageUrl(dynamic val) {
    if (val == null) return null;
    String? raw;
    if (val is Map) {
      final u = val['url'] ?? val['thumbnailURL'] ?? val['thumbnailUrl'];
      if (u is String && u.trim().isNotEmpty) raw = u.trim();
    } else if (val is String) {
      final s = val.trim();
      if (s.isNotEmpty && s.toLowerCase() != 'null') raw = s;
    }
    if (raw == null || raw.isEmpty) return null;

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    if (raw.startsWith('/')) {
      return 'https://bfc.theblackforestcakes.com$raw';
    }
    if (raw.startsWith('media/') || raw.startsWith('uploads/')) {
      return 'https://bfc.theblackforestcakes.com/$raw';
    }
    return 'https://bfc.theblackforestcakes.com/$raw';
  }

  Widget _buildDriverGridItem(Map<String, dynamic> entry) {
    if (entry['type'] != 'item') return const SizedBox.shrink();

    final productName = entry['productName'] as String;
    final confirmedRaw = ((entry['confirmedQty'] as num?) ?? 0).toDouble();
    final pickedRaw = ((entry['pickedQty'] as num?) ?? 0).toDouble();
    final pickedDisplay = (pickedRaw > 0) ? pickedRaw : confirmedRaw;

    // Image Handling
    final imageUrl = _resolveItemImageUrl(entry);

    final statuses = (entry['statuses'] as Set?) ?? {};
    final isLocked =
        statuses.contains('picked') ||
        statuses.contains('received') ||
        pickedRaw > 0;

    final key = 'driver_pick_${entry['productId']}';
    if (!_controllers.containsKey(key)) {
      _controllers[key] = TextEditingController(
        text: _formatQty(pickedDisplay),
      );
    }
    final controller = _controllers[key]!;

    final displayQty = (entry['val_local'] != null)
        ? _formatQty(entry['val_local'])
        : _formatQty(pickedDisplay);

    // Unified Interaction Logic (Single Tap to Pick & Remove)
    void onAutoAction() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (confirmedRaw == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nothing confirmed by Supervisor. Cannot pick.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (isLocked && pickedRaw == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is received by Branch. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (pickedRaw > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item already PICKED.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }

      double valToSave = pickedDisplay;
      if (entry['isTyping'] == true) {
        valToSave = double.tryParse(controller.text) ?? pickedDisplay;
      } else if (entry['val_local'] != null) {
        valToSave = entry['val_local'];
      }

      // Optimistic update and instant removal from list
      setState(() {
        entry['pickedQty'] = valToSave;
        entry['statuses'] = ((entry['statuses'] as Set?) ?? {})..add('picked');
        entry['val_local'] = null;
        entry['isTyping'] = false;
        _processStockOrders();
      });

      _saveManualConsolidatedPick(entry, valToSave);
    }

    void onManualEdit() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (isLocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is received by Branch. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (confirmedRaw == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nothing confirmed by Supervisor. Cannot pick.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      setState(() {
        entry['isTyping'] = true;
        controller.text = displayQty;
      });
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Background Image (Identical to KOT)
          Positioned.fill(
            child: GestureDetector(
              onTap: null,
              onDoubleTap: isLocked ? null : onAutoAction,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? Image.network(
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
                            size: 44,
                          ),
                        );
                      },
                    )
                  : Container(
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
                        size: 44,
                      ),
                    ),
            ),
          ),

          // Top Left: Confirmed Qty
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'CONF: ${_formatQty(confirmedRaw)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Top Right: Price
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                _formatQty(entry['price']),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Middle: Quantity box (kitchen style)
          Positioned.fill(
            child: Align(
              alignment: const Alignment(0, -0.35),
              child: GestureDetector(
                onTap: isLocked ? null : onManualEdit,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: entry['isTyping'] == true
                      ? SizedBox(
                          width: 50,
                          height: 24,
                          child: TextField(
                            controller: controller,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              height: 1.0,
                            ),
                            cursorColor: Colors.white,
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              isCollapsed: true,
                            ),
                            textInputAction: TextInputAction.done,
                            onTapOutside: (event) {
                              final doubleVal =
                                  double.tryParse(controller.text) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            onSubmitted: (val) {
                              final doubleVal = double.tryParse(val) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                          ),
                        )
                      : Text(
                          displayQty,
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

          // Bottom Section: Product Name + PICKED button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Product Name Strip (Low opacity so food image shines through)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  color: Colors.black.withValues(alpha: 0.35),
                  child: SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        productName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          height: 1,
                          letterSpacing: 0.05,
                          shadows: [
                            Shadow(
                              color: Colors.black,
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),

                // Action Button: PICKED (Single Tap!)
                GestureDetector(
                  onTap: onAutoAction,
                  child: Container(
                    width: double.infinity,
                    color: (pickedRaw > 0)
                        ? Colors.green.shade700
                        : (confirmedRaw == 0
                            ? Colors.grey.shade700
                            : const Color(0xFFC62828)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'PICKED',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: AppGridSettings.columnCount.value == 3 ? 13 : 16,
                          letterSpacing: 1.0,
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
    );
  }

  Widget _buildChefGridItem(Map<String, dynamic> entry) {
    if (entry['type'] != 'item') return const SizedBox.shrink();

    final productName = entry['productName'] as String;
    final req = ((entry['requiredQty'] as num?) ?? 0).toDouble();
    final sent = ((entry['sendingQty'] as num?) ?? 0).toDouble();

    // Image Handling
    final imageUrl = _resolveItemImageUrl(entry);

    // Resolve branch name for fixed qty logic
    String? currentBranchName;
    if (selectedBranchId != 'ALL') {
      final found = branches.firstWhere(
        (b) => b['id'] == selectedBranchId,
        orElse: () => {},
      );
      if (found.isNotEmpty) currentBranchName = found['name'];
    }
    final fixedQty = _getFixedChefQty(currentBranchName, entry['categoryName']);
    final suggestedVal = fixedQty > 0 ? fixedQty : req;

    final key = 'consolidated_${entry['productId']}';
    final initialVal = (sent > 0) ? _formatQty(sent) : _formatQty(suggestedVal);

    if (!_controllers.containsKey(key)) {
      _controllers[key] = TextEditingController(text: initialVal);
    }
    final controller = _controllers[key]!;

    final statuses = (entry['statuses'] as Set?) ?? {};
    final confirmedQty = ((entry['confirmedQty'] as num?) ?? 0).toDouble();
    final isLocked =
        statuses.contains('sending') ||
        statuses.contains('confirmed') ||
        statuses.contains('picked') ||
        confirmedQty > 0 ||
        sent > 0;

    final displayQty = (entry['val_local'] != null)
        ? _formatQty(entry['val_local'])
        : ((sent == 0) ? _formatQty(suggestedVal) : _formatQty(sent));

    // Unified Interaction Logic (Single Tap to Complete & Remove)
    void onAutoAction() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (isLocked && sent == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is confirmed/picked. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (sent > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item already marked READY.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }

      double valToSave = (sent > 0) ? sent : suggestedVal;
      if (entry['isTyping'] == true) {
        valToSave = double.tryParse(controller.text) ?? valToSave;
      } else if (entry['val_local'] != null) {
        valToSave = entry['val_local'];
      }

      // Optimistic update and instant removal from list
      setState(() {
        entry['sendingQty'] = valToSave;
        entry['statuses'] = ((entry['statuses'] as Set?) ?? {})..add('sending');
        entry['val_local'] = null;
        entry['isTyping'] = false;
        _processStockOrders();
      });

      _saveStockOrder(entry, valToSave);
    }

    void onManualEdit() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (isLocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is confirmed/picked. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      setState(() {
        entry['isTyping'] = true;
        controller.text = displayQty;
      });
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Background Image (Identical to KOT)
          Positioned.fill(
            child: GestureDetector(
              onTap: null,
              onDoubleTap: isLocked ? null : onAutoAction,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? Image.network(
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
                            size: 44,
                          ),
                        );
                      },
                    )
                  : Container(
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
                        size: 44,
                      ),
                    ),
            ),
          ),

          // Top Left: Ordered Qty
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'REQ: ${_formatQty(req)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Top Right: Price
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                _formatQty(entry['price']),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Middle: Quantity box (kitchen style)
          Positioned.fill(
            child: Align(
              alignment: const Alignment(0, -0.35),
              child: GestureDetector(
                onTap: isLocked ? null : onManualEdit,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: entry['isTyping'] == true
                      ? SizedBox(
                          width: 50,
                          height: 24,
                          child: TextField(
                            controller: controller,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              height: 1.0,
                            ),
                            cursorColor: Colors.white,
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              isCollapsed: true,
                            ),
                            textInputAction: TextInputAction.done,
                            onTapOutside: (event) {
                              final doubleVal =
                                  double.tryParse(controller.text) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            onSubmitted: (val) {
                              final doubleVal = double.tryParse(val) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                          ),
                        )
                      : Text(
                          displayQty,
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

          // Bottom Section: Product Name + READY button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Product Name Strip (Low opacity so food image shines through)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  color: Colors.black.withValues(alpha: 0.35),
                  child: SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        productName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          height: 1,
                          letterSpacing: 0.05,
                          shadows: [
                            Shadow(
                              color: Colors.black,
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),

                // Action Button: READY (Single Tap!)
                GestureDetector(
                  onTap: onAutoAction,
                  child: Container(
                    width: double.infinity,
                    color: (sent > 0)
                        ? Colors.green.shade700
                        : const Color(0xFFC62828),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        (sent > 0) ? 'SENT' : 'READY',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: AppGridSettings.columnCount.value == 3 ? 13 : 16,
                          letterSpacing: 1.0,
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
    );
  }

  Widget _buildSupervisorGridItem(Map<String, dynamic> entry) {
    if (entry['type'] != 'item') return const SizedBox.shrink();

    final productName = entry['productName'] as String;
    final sent = ((entry['sendingQty'] as num?) ?? 0).toDouble();
    final confirmedRaw = ((entry['confirmedQty'] as num?) ?? 0).toDouble();
    final confirmedDisplay = (confirmedRaw > 0) ? confirmedRaw : sent;

    // Image Handling
    final imageUrl = _resolveItemImageUrl(entry);

    final statuses = (entry['statuses'] as Set?) ?? {};
    final isLocked =
        statuses.contains('confirmed') ||
        statuses.contains('picked') ||
        confirmedRaw > 0;

    final key = 'supervisor_grid_${entry['productId']}';
    if (!_controllers.containsKey(key)) {
      _controllers[key] = TextEditingController(
        text: _formatQty(confirmedDisplay),
      );
    }
    final controller = _controllers[key]!;

    final displayQty = (entry['val_local'] != null)
        ? _formatQty(entry['val_local'])
        : _formatQty(confirmedDisplay);

    // Unified Interaction Logic (Single Tap to Confirm & Remove)
    void onAutoAction() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (sent == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nothing sent by Chef. Cannot confirm.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (isLocked && confirmedRaw == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is already confirmed/picked. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (confirmedRaw > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item already CONFIRMED.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }

      double valToSave = confirmedDisplay;
      if (entry['isTyping'] == true) {
        valToSave = double.tryParse(controller.text) ?? confirmedDisplay;
      } else if (entry['val_local'] != null) {
        valToSave = entry['val_local'];
      }

      // Optimistic update and instant removal from list
      setState(() {
        entry['confirmedQty'] = valToSave;
        entry['statuses'] = ((entry['statuses'] as Set?) ?? {})..add('confirmed');
        entry['val_local'] = null;
        entry['isTyping'] = false;
        _processStockOrders();
      });

      _saveManualConsolidatedConfirm(entry, valToSave);
    }

    void onManualEdit() {
      if (selectedBranchId == 'ALL') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot update when ALL Branches are selected. Please select a specific branch.',
            ),
            duration: Duration(milliseconds: 1500),
          ),
        );
        return;
      }
      if (sent == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nothing sent by Chef. Cannot confirm.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      if (isLocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item is already confirmed/picked. Cannot edit.'),
            duration: Duration(milliseconds: 1000),
          ),
        );
        return;
      }
      setState(() {
        entry['isTyping'] = true;
        controller.text = displayQty;
      });
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Background Image (Identical to KOT)
          Positioned.fill(
            child: GestureDetector(
              onTap: null,
              onDoubleTap: isLocked ? null : onAutoAction,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? Image.network(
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
                            size: 44,
                          ),
                        );
                      },
                    )
                  : Container(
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
                        size: 44,
                      ),
                    ),
            ),
          ),

          // Top Left: Sent Qty
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'SENT: ${_formatQty(sent)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Top Right: Price
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                _formatQty(entry['price']),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),

          // Middle: Quantity box (kitchen style)
          Positioned.fill(
            child: Align(
              alignment: const Alignment(0, -0.35),
              child: GestureDetector(
                onTap: isLocked ? null : onManualEdit,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: entry['isTyping'] == true
                      ? SizedBox(
                          width: 50,
                          height: 24,
                          child: TextField(
                            controller: controller,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              height: 1.0,
                            ),
                            cursorColor: Colors.white,
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              isCollapsed: true,
                            ),
                            textInputAction: TextInputAction.done,
                            onTapOutside: (event) {
                              final doubleVal =
                                  double.tryParse(controller.text) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            onSubmitted: (val) {
                              final doubleVal = double.tryParse(val) ?? 0;
                              setState(() {
                                entry['val_local'] = doubleVal;
                                entry['isTyping'] = false;
                              });
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                          ),
                        )
                      : Text(
                          displayQty,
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

          // Bottom Section: Product Name + CONFIRM button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Product Name Strip (Low opacity so food image shines through)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  color: Colors.black.withValues(alpha: 0.35),
                  child: SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        productName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          height: 1,
                          letterSpacing: 0.05,
                          shadows: [
                            Shadow(
                              color: Colors.black,
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),

                // Action Button: CONFIRM (Single Tap!)
                GestureDetector(
                  onTap: onAutoAction,
                  child: Container(
                    width: double.infinity,
                    color: (confirmedRaw > 0)
                        ? Colors.green.shade700
                        : (sent == 0
                            ? Colors.grey.shade700
                            : const Color(0xFFC62828)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        (confirmedRaw > 0) ? 'CONFIRMED' : 'CONFIRM',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 0.8,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_userRole == 'kitchen') {
      return Scaffold(
        appBar: AppBar(title: const Text('Stock Order Report')),
        body: const Center(
          child: Text(
            'No data available',
            style: TextStyle(color: Colors.grey, fontSize: 16),
          ),
        ),
      );
    }
    // Check if user is factory for consolidated view
    // Check if user is factory or supervisor for consolidated view
    final isStrictFactory = _userRole == 'factory';
    final isSupervisor = _userRole == 'supervisor' || isManager;
    // Chef View
    final isChef = _userRole == 'chef' || _userRole == 'kitchen';

    Widget mainContent = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildDateSelector(),
              const SizedBox(height: 8),
              _buildCategoryChips(),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : stockOrders.isEmpty
              ? const Center(child: Text('No stock orders found'))
              : (isStrictFactory && selectedBranchId == 'ALL')
              ? _buildFactoryConsolidatedView()
              : (isChef ||
                    isSupervisor ||
                    _userRole == 'driver' ||
                    isStrictFactory)
              ? _isReportView
                    ? _buildReportView()
                    : CustomScrollView(
                        slivers: [
                          ..._buildGridSlivers(),
                          // Removed Consolidated Header from bottom as requested
                        ],
                      )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  itemCount: _visibleStockOrders.length,
                  itemBuilder: (context, index) {
                    return _buildStockOrderCard(_visibleStockOrders[index]);
                  },
                ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(widget.onlyTodayOrdered ? 'Branch Orders' : 'Stock Orders'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.call_rounded, color: Colors.greenAccent),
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
          Center(
            child: Text(
              _userRole.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          if (isSupervisor &&
              selectedBranchId.isNotEmpty &&
              selectedBranchId != 'ALL')
            IconButton(
              icon: const Icon(Icons.receipt_long, color: Colors.amberAccent),
              tooltip: 'A4 Tax Invoice (Print / Download / Share)',
              onPressed: () {
                final branchObj = branches.cast<Map<String, String>?>().firstWhere(
                      (b) => b?['id'] == selectedBranchId,
                      orElse: () => null,
                    );
                StockInvoiceHelper.openInvoiceActionsSheet(
                  context,
                  branchId: selectedBranchId,
                  branchName: branchObj?['name'],
                  fromDate: fromDate,
                  toDate: toDate,
                );
              },
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _handleFullRefresh,
          ),
          if (isChef || isSupervisor || isDriver)
            IconButton(
              icon: Icon(_isReportView ? Icons.grid_view : Icons.table_chart),
              onPressed: () {
                setState(() {
                  _isReportView = !_isReportView;
                });
              },
            ),
        ],
      ),
      body: mainContent,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildBillScrollBar(),
          _buildDepartmentFooter(), // Department Footer First
          _buildStatusFilterBar(), // Status Filter Second (Bottom)
        ],
      ),
    );
  }

  Widget _buildStatusFilterBar() {
    final isApproved = _statusFilter == 'APPROVED';
    final isNotApproved = _statusFilter == 'NOT_APPROVED';

    // Fixed Backgrounds - distinct from Department Footer (Black)
    final Color approvedBg = Colors.grey[900]!;
    final Color notApprovedBg = Colors.grey[900]!;

    return SizedBox(
      height: 40, // Reduced height
      width: double.infinity,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _statusFilter = isApproved ? 'ALL' : 'APPROVED';
                  _processStockOrders();
                });
              },
              child: Container(
                color: approvedBg,
                alignment: Alignment.center,
                child: Text(
                  'APPROVED',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    // Active: Green, Inactive: White
                    // If Not Approved is active, this one is dim white
                    color: isApproved
                        ? Colors.greenAccent
                        : (isNotApproved
                              ? Colors.white.withValues(alpha: 0.3)
                              : Colors.white),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _statusFilter = isNotApproved ? 'ALL' : 'NOT_APPROVED';
                  _processStockOrders();
                });
              },
              child: Container(
                color: notApprovedBg,
                alignment: Alignment.center,
                child: Text(
                  'NOT APPROVED',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    // Active: Red, Inactive: White
                    // If Approved is active, this one is dim white
                    color: isNotApproved
                        ? Colors.redAccent
                        : (isApproved
                              ? Colors.white.withValues(alpha: 0.3)
                              : Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDepartmentFooter() {
    if (_availableDepartments.isEmpty || _availableDepartments.length <= 1) {
      return const SizedBox.shrink();
    }

    final sortedDepts = _availableDepartments.toList()..sort();
    // Ensure ALL is first
    if (sortedDepts.contains('ALL')) {
      sortedDepts.remove('ALL');
      sortedDepts.insert(0, 'ALL');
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
          final isSelected = _selectedDepartmentFilter == dept;
          return ChoiceChip(
            label: Text(dept),
            selected: isSelected,
            onSelected: (selected) {
              if (selected) {
                setState(() {
                  _selectedDepartmentFilter = dept;
                  _selectedCategoryFilter =
                      'ALL'; // Reset category on department change
                  _processStockOrders();
                });
              }
            },
            selectedColor: Colors.white,
            labelStyle: TextStyle(
              color: isSelected ? Colors.black : Colors.white,
              fontWeight: FontWeight.bold,
            ),
            backgroundColor: Colors.grey.shade900,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: const BorderSide(color: Colors.transparent),
            ),
          );
        },
      ),
    );
  }

  bool _matchesCategory(dynamic item) {
    if (widget.categoryId == null) return true;

    final product = item['product'];
    final pMap = product is Map ? product : {};
    dynamic catObj = pMap['category'];
    String cId = '';
    if (catObj is Map) {
      cId = catObj['id'] ?? catObj['_id'] ?? '';
    } else if (catObj is String) {
      cId = catObj;
    }

    return cId == widget.categoryId;
  }

  Widget _buildReportView() {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _consolidatedItemsReport.length,
      separatorBuilder: (context, index) {
        final type = _consolidatedItemsReport[index]['type'];
        if (type == 'header_dept' || type == 'header_cat') {
          return const SizedBox.shrink();
        }
        return const Divider(height: 1);
      },
      itemBuilder: (context, index) {
        final item = _consolidatedItemsReport[index]; // Map<String, dynamic>
        final type = item['type'];

        if (type == 'header_dept') {
          return Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      (item['title'] ?? '').toString().toUpperCase(),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.blueGrey,
                      ),
                    ),
                    _buildTotalsText(item['totals']),
                  ],
                ),
                const Divider(color: Colors.blueGrey, thickness: 2),
              ],
            ),
          );
        } else if (type == 'header_cat') {
          return Container(
            margin: const EdgeInsets.only(top: 12, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  (item['title'] ?? '').toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                _buildTotalsText(item['totals']),
              ],
            ),
          );
        }

        return _buildReportItem(item);
      },
    );
  }

  Widget _buildTotalsText(dynamic totalsRaw) {
    if (totalsRaw == null) return const SizedBox.shrink();
    final totals = totalsRaw as Map<String, dynamic>;

    String p1Label = '', p1Val = '';
    String p2Label = '', p2Val = '';
    String diffVal = '';

    if (isChef) {
      final req = (totals['req'] ?? 0) as double;
      final sent = (totals['sent'] ?? 0) as double;
      p1Label = 'Ord:';
      p1Val = _formatQty(req);
      p2Label = 'Snt:';
      p2Val = _formatQty(sent);
      diffVal = _formatQty(req - sent);
    } else if (isSupervisor) {
      final sent = (totals['sent'] ?? 0) as double;
      final conf = (totals['conf'] ?? 0) as double;
      p1Label = 'Snt:';
      p1Val = _formatQty(sent);
      p2Label = 'Con:';
      p2Val = _formatQty(conf);
      diffVal = _formatQty(sent - conf);
    } else if (isDriver) {
      final conf = (totals['conf'] ?? 0) as double;
      final pick = (totals['pick'] ?? 0) as double;
      p1Label = 'Con:';
      p1Val = _formatQty(conf);
      p2Label = 'Pic:';
      p2Val = _formatQty(pick);
      diffVal = _formatQty(conf - pick);
    }

    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Colors.blueGrey[800],
        ),
        children: [
          TextSpan(text: '$p1Label $p1Val   '),
          TextSpan(text: '$p2Label $p2Val   '),
          TextSpan(
            text: 'Dif: $diffVal',
            style: const TextStyle(color: Colors.red), // Red Color for Dif
          ),
        ],
      ),
    );
  }

  Widget _buildReportItem(Map<String, dynamic> item) {
    if (item['type'] != 'item') return const SizedBox.shrink();

    final pName = item['productName'] ?? 'Unknown';
    final price = item['price'];
    final unit = item['unit'];
    String priceStr = '';
    if (price != null) {
      priceStr = '${_formatQty(price)} $unit';
    }

    // Determine Status
    final statuses = (item['statuses'] as Set?) ?? {};
    String statusStr = '';
    if (statuses.contains('picked')) {
      statusStr = ' - picked';
    } else if (statuses.contains('received')) {
      statusStr = ' - received';
    } else if (statuses.contains('confirmed')) {
      statusStr = ' - confirmed';
    } else if (statuses.contains('sending')) {
      statusStr = ' - sending';
    } else {
      statusStr = ' - ordered';
    }

    // Columns based on Role
    Widget col1 = const SizedBox.shrink();
    Widget col2 = const SizedBox.shrink();

    if (isChef) {
      // Ordered | Sending
      final ord = ((item['requiredQty'] as num?) ?? 0).toDouble();
      final sent = ((item['sendingQty'] as num?) ?? 0).toDouble();

      col1 = _buildReportCol('Ordered', ord, Colors.red);
      col2 = _buildReportCol('Sending', sent, Colors.green);
    } else if (isSupervisor) {
      // Sent | Confirmed
      final sent = ((item['sendingQty'] as num?) ?? 0).toDouble();
      final conf = ((item['confirmedQty'] as num?) ?? 0).toDouble();

      col1 = _buildReportCol('Sent', sent, Colors.red);
      col2 = _buildReportCol('Confirmed', conf, Colors.green);
    } else if (isDriver) {
      // Confirmed | Picked
      final conf = ((item['confirmedQty'] as num?) ?? 0).toDouble();
      final pick = ((item['pickedQty'] as num?) ?? 0).toDouble();

      col1 = _buildReportCol('Confirmed', conf, Colors.red);
      col2 = _buildReportCol('Picked', pick, Colors.green);
    }

    // Determine Approval Status for Background Color (Role-Specific)
    final sentRaw = ((item['sendingQty'] as num?) ?? 0).toDouble();
    final confRaw = ((item['confirmedQty'] as num?) ?? 0).toDouble();
    final pickRaw = ((item['pickedQty'] as num?) ?? 0).toDouble();
    bool isCurrentRoleUpdated = false;
    if (isChef) {
      isCurrentRoleUpdated = sentRaw > 0;
    } else if (isSupervisor) {
      isCurrentRoleUpdated = confRaw > 0;
    } else if (isDriver) {
      isCurrentRoleUpdated = pickRaw > 0;
    } else {
      isCurrentRoleUpdated = sentRaw > 0 || confRaw > 0 || pickRaw > 0;
    }

    final bgColor = isCurrentRoleUpdated
        ? Colors.green.shade50
        : Colors.red.shade50;

    return Container(
      color: bgColor,
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4),
      margin: const EdgeInsets.only(bottom: 1), // Separation
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                if (priceStr.isNotEmpty)
                  Text(
                    '$priceStr $statusStr'.trim(),
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
              ],
            ),
          ),
          Expanded(flex: 2, child: col1),
          Expanded(flex: 2, child: col2),
        ],
      ),
    );
  }

  Widget _buildReportCol(String label, double val, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(
          _formatQty(val),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: val > 0 ? color : Colors.grey.shade400,
          ),
        ),
      ],
    );
  }
}
