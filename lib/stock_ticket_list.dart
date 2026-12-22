import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'common_scaffold.dart';
import 'api_service.dart';
import 'stockorder_report.dart';
import 'stock_footer.dart';
import 'review_list.dart';
import 'smooth_navigation.dart';
import 'home.dart';
import 'chat_page.dart';
import 'stock_invoice_helper.dart';
import 'supervisor_invoice_page.dart';

class StockTicketListScreen extends StatefulWidget {
  const StockTicketListScreen({super.key});

  @override
  State<StockTicketListScreen> createState() => _StockTicketListScreenState();
}

class _StockTicketListScreenState extends State<StockTicketListScreen> {
  // final ApiService _api = ApiService();
  final _storage = const FlutterSecureStorage();
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _branches = [];
  String _selectedDepartmentFilter = 'ALL';
  String _selectedBranch = 'ALL';
  List<dynamic> _recentOrders = [];
  bool _isLoading = true;
  String _userRole = '';
  int _chatUnreadCount = 0;
  DateTime _selectedDate = DateTime.now();
  int _stockCount = 0;
  int _branchCount = 0;
  int _reviewCount = 0;
  final Set<String> _stockAlertingProductIds = {};
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _initData();
    _startSyncTimer();
  }

  Future<void> _initData() async {
    await _fetchUserRole();
    await _fetchDepartments();
    // Cache Check logic same as Home
    await _fetchCounts();
    await _fetchBranches();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _fetchCounts(forceRefresh: false);
      _fetchReviewsCount();
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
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

  List<String> _userStockCategoryIds = [];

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

  Future<void> _fetchUserRole() async {
    final role = await _storage.read(key: 'userRole');
    final rawCats = (await _storage.read(key: 'userStockCategoryIds')) ??
        (await _storage.read(key: 'userKitchenCategoryIds'));
    final cats = rawCats != null && rawCats.isNotEmpty
        ? rawCats.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    if (mounted) {
      setState(() {
        _userRole = role?.toLowerCase() ?? '';
        _userStockCategoryIds = cats;
      });
    }
  }

  Future<void> _fetchCounts({bool forceRefresh = false}) async {
    try {
      if (_userRole == 'chef') {
        if (_userStockCategoryIds.isEmpty) {
          if (mounted) {
            setState(() {
              _recentOrders = [];
              _stockCount = 0;
              _branchCount = 0;
              _reviewCount = 0;
              _isLoading = false;
            });
          }
          return;
        }
      }

      // Only show global loading if we have no data or forced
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

      List<dynamic> validOrders = [];
      int stockCount = 0;
      int branchCount = 0;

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

          bool isLive = isOrderedOnFilterDate && isDeliveryOnFilterDate;

          int status = _getOrderStatus(o);

          // Role-Based Visibility Logic
          final items = (o['items'] as List?) ?? [];
          bool shouldShow = false;

          if (_userRole == 'chef') {
            shouldShow = items.any((item) {
              final catId = _resolveItemCategoryId(item);
              if (catId.isEmpty || !_userStockCategoryIds.contains(catId)) {
                return false;
              }
              final s = (item['status'] as String?)?.toLowerCase() ?? 'pending';
              return s == 'ordered' || s == 'pending' || s == 'sending';
            });
          } else if (_userRole == 'supervisor' || _userRole == 'manager') {
            shouldShow = true;
          } else if (_userRole == 'driver') {
            shouldShow = items.any((item) {
              final s =
                  (item['status'] as String?)?.toLowerCase() ?? 'confirmed';
              return s == 'confirmed' || s == 'picked';
            });
          }

          if (status == 2) {
            if (_userRole == 'chef') {
              shouldShow = items.any((item) {
                final catId = _resolveItemCategoryId(item);
                return catId.isNotEmpty && _userStockCategoryIds.contains(catId);
              });
            } else {
              shouldShow = true; // Still show completed orders for the day
            }
          }

          if (status < 2 && shouldShow) {
            if (isLive) {
              branchCount++;
            } else {
              stockCount++;
            }
          }

          // FILTER: ONLY SHOW STOCK ORDERS (Not Live)
          if (isLive) continue;

          if (shouldShow) {
            validOrders.add(o);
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
          _recentOrders = validOrders;
          _stockCount = stockCount;
          _branchCount = branchCount;
          _isLoading = false;
        });
        _fetchReviewsCount();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchReviewsCount() async {
    try {
      final reviews = await ApiService.instance.fetchReviews();
      int count = 0;
      final role = (await _storage.read(key: 'userRole'))?.toLowerCase() ?? '';
      final isChef = role == 'chef' || role == 'kitchen';
      final Set<String> chefCatIds = {};
      if (isChef) {
        final kCats = (await _storage.read(key: 'userKitchenCategoryIds'))
                ?.split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty) ??
            [];
        final sCats = (await _storage.read(key: 'userStockCategoryIds'))
                ?.split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty) ??
            [];
        chefCatIds.addAll(kCats);
        chefCatIds.addAll(sCats);
      }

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
      final chatCount = await ChatPage.checkUnreadChatCount();
      if (mounted) {
        setState(() {
          _reviewCount = count;
          _chatUnreadCount = chatCount;
        });
      }
    } catch (e) {
      debugPrint('Error fetching reviews: $e');
    }
  }

  Future<void> _fetchDepartments() async {
    try {
      final docs = await ApiService.instance.fetchDepartments();
      if (mounted) {
        setState(() {
          _departments = docs.cast<Map<String, dynamic>>();
          _departments.sort(
            (a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''),
          );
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
      badgeColor = Colors.yellow[700]!;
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
      } else if (_userRole == 'supervisor' || _userRole == 'manager') {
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

  @override
  Widget build(BuildContext context) {
    if (_userRole == 'kitchen') {
      return const CommonScaffold(
        title: 'Stock Tickets',
        body: Center(
          child: Text(
            'No data available',
            style: TextStyle(color: Colors.grey, fontSize: 16),
          ),
        ),
      );
    }
    final dateStr = DateFormat('MMM dd').format(_selectedDate).toUpperCase();

    // Calculate Counts
    int newCount = 0;
    int workingCount = 0;
    int completedCount = 0;

    for (var order in _recentOrders) {
      // Branch Filter Check
      if (_selectedBranch != 'ALL') {
        final bId =
            (order['branch'] is Map
                    ? (order['branch']['id'] ?? order['branch']['_id'])
                    : null)
                ?.toString() ??
            '';
        if (bId != _selectedBranch) continue;
      }

      final status = _getOrderStatus(order);
      if (status == 0) {
        newCount++;
      } else if (status == 1) {
        workingCount++;
      } else if (status == 2) {
        completedCount++;
      }
    }

    // Filter Logic
    final filteredOrders = _recentOrders.where((order) {
      if (_getOrderStatus(order) != _selectedTab) return false;

      if (_selectedBranch != 'ALL') {
        final bId =
            (order['branch'] is Map
                    ? (order['branch']['id'] ?? order['branch']['_id'])
                    : null)
                ?.toString() ??
            '';
        if (bId != _selectedBranch) return false;
      }

      if (_selectedDepartmentFilter != 'ALL') {
        return _doesOrderContainDepartment(order, _selectedDepartmentFilter);
      }
      return true;
    }).toList();

    return CommonScaffold(
      title: 'Stock Orders',
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: () {
            setState(() {
              _isLoading = true;
            });
            _fetchCounts(forceRefresh: true);
          },
        ),
      ],
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _fetchCounts(forceRefresh: true),
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  // Date & Branch Filter Row
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      children: [
                        // Date Picker
                        Expanded(
                          flex: 2,
                          child: InkWell(
                            onTap: _pickDate,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              height: 48,
                              alignment: Alignment.centerLeft,
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.calendar_today,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    dateStr,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.arrow_drop_down,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Branch Dropdown
                        Expanded(
                          flex: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            height: 48,
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedBranch,
                                dropdownColor: Colors.grey[900],
                                icon: const Icon(
                                  Icons.arrow_drop_down,
                                  color: Colors.white,
                                ),
                                isExpanded: true,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: 'ALL',
                                    child: Text('All Branches'),
                                  ),
                                  ..._branches.map((b) {
                                    return DropdownMenuItem(
                                      value: b['id'].toString(),
                                      child: Text(
                                        b['name'] ?? 'Unknown',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() {
                                      _selectedBranch = val;
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),
                  // TABS (Left Aligned)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      _buildChip('New', newCount, 0),
                      const SizedBox(width: 8),
                      _buildChip('PREPARING', workingCount, 1),
                      const SizedBox(width: 8),
                      _buildChip('Completed', completedCount, 2),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (filteredOrders.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32.0),
                      child: Center(
                        child: Text(
                          'No stock orders found.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    )
                  else
                    ...filteredOrders.map(_buildTicketItem),
                ],
              ),
            ),
      bottomNavigationBar: StockFooter(
        selectedTab: StockFooterTab.stock,
        onSelected: _handleStockFooterSelection,
        stockBadgeCount: _stockCount,
        liveBadgeCount: _branchCount,
        reviewBadgeCount: _reviewCount,
        chatBadgeCount: _chatUnreadCount,
        isChef: _userRole == 'chef',
        isDriver: _userRole == 'driver',
        isManager: _userRole == 'manager',
        userRole: _userRole,
      ),
    );
  }

  void _handleStockFooterSelection(StockFooterTab tab) {
    switch (tab) {
      case StockFooterTab.home:
        HomeScreen.activeStockTab = 2;
        Navigator.of(context).popUntil((route) => route.isFirst);
        break;
      case StockFooterTab.live:
        HomeScreen.activeStockTab = 1;
        Navigator.of(context).popUntil((route) => route.isFirst);
        break;
      case StockFooterTab.stock:
        // Already here
        break;
      case StockFooterTab.invoice:
        Navigator.pushReplacement(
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
              onKotTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
              onStockTap: () {
                Navigator.pop(context);
                // Already on stock tickets, but we could refresh
                _fetchCounts(forceRefresh: true);
              },
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'STOCK',
              userRole: _userRole,
            ),
          ),
        ).then((_) {
          _fetchReviewsCount();
        });
        break;
      case StockFooterTab.chat:
        Navigator.push(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
              onStockTap: () {
                Navigator.pop(context);
                _fetchCounts(forceRefresh: true);
              },
              stockBadgeCount: _stockCount,
              liveBadgeCount: _branchCount,
              reviewBadgeCount: _reviewCount,
              chatBadgeCount: _chatUnreadCount,
              footerMode: 'STOCK',
              userRole: _userRole,
            ),
          ),
        ).then((_) {
          _fetchReviewsCount();
        });
        break;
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
          return true;
        }
      } else if (deptId == 'OTHERS') {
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

    // Always Stock in this view
    // Always Stock in this view
    // bool isLive = false;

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

    if (billStatus == 'PENDING') billStatus = 'ORDERED';

    // Determine Amounts to Display based on Role
    String label1 = 'Ord';
    double val1 = totalOrdered;
    Color color1 = Colors.blueGrey;

    String label2 = 'Snt';
    double val2 = totalSending;
    Color color2 = Colors.green;

    if (_userRole == 'chef') {
      label1 = 'Ord';
      val1 = totalOrdered;
      label2 = 'Snt';
      val2 = totalSending;
    } else if (_userRole == 'supervisor' || _userRole == 'manager') {
      label1 = 'Snt';
      val1 = totalSending;
      color1 = Colors.red;
      label2 = 'Con';
      val2 = totalConfirmed;
      color2 = Colors.green;
    } else if (_userRole == 'driver') {
      label1 = 'Con';
      val1 = totalConfirmed;
      color1 = Colors.red;
      label2 = 'Pic';
      val2 = totalPicked;
      color2 = Colors.green;
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          // Role Check
          if ([
            'chef',
            'supervisor',
            'manager',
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
                  onlyTodayOrdered: false,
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
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    shortCode,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Stock',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    billStatus,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (cDate != null)
                        Text(
                          'Ord: ${dateFormat.format(cDate)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      if (dDate != null)
                        Text(
                          'Del: ${dateFormat.format(dDate)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Inv: $invoiceNo',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (_userRole == 'supervisor' ||
                              _userRole == 'manager') ...[
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                final bId = (order['branch'] is Map
                                        ? (order['branch']['id'] ??
                                            order['branch']['_id'])
                                        : null)
                                    ?.toString();
                                final bName = (order['branch'] is Map
                                        ? order['branch']['name']
                                        : null)
                                    ?.toString();
                                StockInvoiceHelper.openInvoiceActionsSheet(
                                  context,
                                  invoiceNumber: invoiceNo.toString(),
                                  branchId: bId,
                                  branchName: bName,
                                  fromDate: dDate ?? cDate,
                                  toDate: dDate ?? cDate,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.receipt_long,
                                      color: Colors.white,
                                      size: 12,
                                    ),
                                    SizedBox(width: 3),
                                    Text(
                                      'Invoice',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$label1: ${currencyFormat.format(val1)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: color1,
                        ),
                      ),
                      Text(
                        '$label2: ${currencyFormat.format(val2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: color2,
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
    );
  }
}
