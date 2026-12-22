import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'common_scaffold.dart';
import 'api_service.dart';
import 'kitchen_footer.dart';
import 'stock_footer.dart';
import 'supervisor_invoice_page.dart';
import 'smooth_navigation.dart';
import 'home.dart';
import 'chat_page.dart';
import 'tracker_realtime_service.dart';

class ReviewListScreen extends StatefulWidget {
  final bool showKitchenFooter;
  final VoidCallback? onKotTap;
  final VoidCallback? onStockTap;
  final int stockBadgeCount;
  final int liveBadgeCount;
  final int reviewBadgeCount;
  final int chatBadgeCount;
  final String footerMode; // 'KITCHEN' or 'STOCK'
  final String? branchId;
  final List<String>? companyIds;
  final List<String>? categoryIds;
  final String? userRole;

  const ReviewListScreen({
    super.key,
    this.showKitchenFooter = false,
    this.onKotTap,
    this.onStockTap,
    this.stockBadgeCount = 0,
    this.liveBadgeCount = 0,
    this.reviewBadgeCount = 0,
    this.chatBadgeCount = 0,
    this.footerMode = 'KITCHEN',
    this.branchId,
    this.companyIds,
    this.categoryIds,
    this.userRole,
  });

  @override
  State<ReviewListScreen> createState() => _ReviewListScreenState();
}

class _ReviewListScreenState extends State<ReviewListScreen> {
  final _storage = const FlutterSecureStorage();
  bool _isLoading = true;
  List<Map<String, dynamic>> _reviews = []; // Flattened list of review items
  List<String> _assignedCategoryIds = [];
  Map<String, String> _categoryNamesMap = {};
  String _userRole = '';
  bool _isChefUser = false;
  String? _selectedCategoryFilter;
  StreamSubscription? _categoryUpdateSubscription;

  @override
  void initState() {
    super.initState();
    _categoryUpdateSubscription = TrackerRealtimeService.instance.onCategoryUpdated.listen(_handleRealtimeCategoryUpdate);
    _initData();
  }

  @override
  void dispose() {
    _categoryUpdateSubscription?.cancel();
    super.dispose();
  }

  void _handleRealtimeCategoryUpdate(Map<String, dynamic> data) async {
    await _loadUserPermissions();
    if (mounted) {
      _fetchReviews();
    }
  }

  Future<void> _initData() async {
    await _loadUserPermissions();
    await _fetchReviews();
  }

  Future<void> _loadUserPermissions() async {
    String? role = widget.userRole;
    List<String>? catIds = widget.categoryIds;

    if (role == null || role.isEmpty) {
      role = await _storage.read(key: 'userRole');
    }
    _userRole = (role ?? '').toLowerCase();
    _isChefUser = _userRole == 'chef' || _userRole == 'kitchen';

    if (catIds == null || catIds.isEmpty) {
      final values = await Future.wait([
        _storage.read(key: 'userKitchenCategoryIds'),
        _storage.read(key: 'userStockCategoryIds'),
      ]);
      final kCats = values[0]?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList() ?? [];
      final sCats = values[1]?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList() ?? [];
      _assignedCategoryIds = <String>{...kCats, ...sCats}.toList();
    } else {
      _assignedCategoryIds = catIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }

    try {
      final allCats = await ApiService.instance.fetchCategories();
      final map = <String, String>{};
      for (var c in allCats) {
        final id = (c is Map ? (c['id'] ?? c['_id']) : c)?.toString().trim() ?? '';
        final name = (c is Map ? (c['name'] ?? c['title']) : null)?.toString().trim() ?? '';
        if (id.isNotEmpty && name.isNotEmpty) {
          map[id] = name;
        }
      }
      _categoryNamesMap = map;
    } catch (e) {
      debugPrint('Error loading category names in review screen: $e');
    }
  }

  String _extractCategoryId(Map<String, dynamic> item) {
    final prod = item['product'];
    if (prod is Map) {
      final cat = prod['category'];
      if (cat is Map) {
        return (cat['id'] ?? cat['_id'] ?? cat['value'])?.toString().trim() ?? '';
      } else if (cat != null) {
        return cat.toString().trim();
      }
    } else if (prod != null && prod is String) {
      final cat = item['category'];
      if (cat is Map) {
        return (cat['id'] ?? cat['_id'] ?? cat['value'])?.toString().trim() ?? '';
      } else if (cat != null) {
        return cat.toString().trim();
      }
    }
    return '';
  }

  String _extractCategoryName(Map<String, dynamic> item) {
    final prod = item['product'];
    if (prod is Map) {
      final cat = prod['category'];
      if (cat is Map) {
        final name = (cat['name'] ?? cat['title'])?.toString().trim() ?? '';
        if (name.isNotEmpty) return name;
      }
    }
    final cId = _extractCategoryId(item);
    if (cId.isNotEmpty && _categoryNamesMap.containsKey(cId)) {
      return _categoryNamesMap[cId]!;
    }
    return '';
  }

  Future<void> _fetchReviews() async {
    try {
      if (mounted) setState(() => _isLoading = true);
      // Fetch all (recent 100) reviews with depth=2 to populate products & categories
      final docs = await ApiService.instance.fetchReviews(
        branchId: widget.branchId,
        companyIds: widget.companyIds,
      );

      // Flatten the structure: Review -> Items -> Item
      final List<Map<String, dynamic>> flattened = [];

      for (var review in docs) {
        final items = (review['items'] as List?) ?? [];
        final da =
            DateTime.tryParse(review['createdAt'] ?? '') ?? DateTime.now();
        final customerName = review['customerName'] ?? 'Customer';
        final reviewId = review['id'] ?? review['_id'];

        for (var item in items) {
          // Clone item to avoid mutation issues and add parent info
          final flatItem = Map<String, dynamic>.from(item as Map);
          flatItem['parentReviewId'] = reviewId;
          flatItem['customerName'] = customerName;
          flatItem['createdAt'] = da; // Using review creation time for sorting

          final cId = _extractCategoryId(flatItem);
          final cName = _extractCategoryName(flatItem);
          flatItem['categoryId'] = cId;
          flatItem['categoryName'] = cName;

          // CHEF CATEGORY ISOLATION:
          // If the user is a chef with assigned categories, show ONLY reviews for
          // their assigned categories so they can update and reply to their reviews only!
          if (_isChefUser && _assignedCategoryIds.isNotEmpty) {
            if (cId.isEmpty || !_assignedCategoryIds.contains(cId)) {
              continue;
            }
          }

          flattened.add(flatItem);
        }
      }

      // Sort by latest first
      flattened.sort(
        (a, b) =>
            (b['createdAt'] as DateTime).compareTo(a['createdAt'] as DateTime),
      );

      if (mounted) {
        setState(() {
          _reviews = flattened;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading reviews: $e')));
      }
    }
  }

  Future<void> _showReplyDialog(Map<String, dynamic> item) async {
    final TextEditingController controller = TextEditingController(
      text: item['chefReply'] ?? '',
    );

    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text(
            'Reply to Customer',
            style: TextStyle(color: Colors.white),
          ),
          content: TextField(
            controller: controller,
            style: const TextStyle(color: Colors.white),
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Enter your reply...',
              hintStyle: TextStyle(color: Colors.grey),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Colors.white54),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Colors.white),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                final reply = controller.text.trim();
                if (reply.isNotEmpty) {
                  Navigator.pop(context);
                  await _submitReply(item, reply);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
              child: const Text(
                'Send Reply',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _submitReply(Map<String, dynamic> item, String reply) async {
    try {
      // Optimistic Update UI
      setState(() {
        item['chefReply'] = reply;
        item['status'] = 'replied'; // Optimistically update status
      });

      final reviewId = item['parentReviewId'];
      final itemId = item['id'] ?? item['_id']; // Item ID within the array

      await ApiService.instance.replyToReview(reviewId, itemId, reply);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reply sent successfully!')),
        );
        // Refresh to get official state/timestamps
        _fetchReviews();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to send reply: $e')));
      }
      _fetchReviews(); // Revert on error
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveRole = _userRole.isNotEmpty
        ? _userRole
        : (widget.userRole ?? '').trim();
    final normalizedRole = effectiveRole
        .trim()
        .replaceAll(' ', '')
        .replaceAll('_', '')
        .toLowerCase();

    return DefaultTabController(
      length: 3,
      child: CommonScaffold(
        title: 'Customer Reviews',
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchReviews),
        ],
        bottomNavigationBar: widget.showKitchenFooter
            ? (widget.footerMode == 'STOCK'
                  ? StockFooter(
                      selectedTab: StockFooterTab.review,
                      onSelected: _handleStockFooterSelection,
                      stockBadgeCount: widget.stockBadgeCount,
                      liveBadgeCount: widget.liveBadgeCount,
                      reviewBadgeCount: widget.reviewBadgeCount,
                      chatBadgeCount: widget.chatBadgeCount,
                      isChef: normalizedRole == 'chef',
                      isDriver: normalizedRole == 'driver',
                      isManager: normalizedRole == 'manager',
                      userRole: effectiveRole,
                    )
                  : KitchenFooter(
                      selectedTab: KitchenFooterTab.review,
                      onSelected: _handleKitchenFooterSelection,
                      stockBadgeCount: widget.stockBadgeCount,
                      liveBadgeCount: widget.liveBadgeCount,
                      reviewBadgeCount: widget.reviewBadgeCount,
                      chatBadgeCount: widget.chatBadgeCount,
                      isDriver: normalizedRole == 'driver',
                      isStoreKeeper: normalizedRole == 'storekeeper',
                      userRole: effectiveRole,
                    ))
            : null,
        body: Column(
          children: [
            Container(
              color: Colors.black, // Dark background for tabs
              child: const TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.grey,
                indicatorColor: Colors.amber,
                indicatorWeight: 3,
                tabs: [
                  Tab(text: 'WAITING'),
                  Tab(text: 'REPLIED'),
                  Tab(text: 'APPROVED'),
                ],
              ),
            ),
            _buildCategoryFilterBar(),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        _buildReviewList(status: 'waiting'),
                        _buildReviewList(status: 'replied'),
                        _buildReviewList(status: 'approved'),
                      ],
                    ),
            ),
          ],
        ),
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
        if (widget.onKotTap != null) {
          widget.onKotTap!();
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        break;
      case StockFooterTab.stock:
        if (widget.onStockTap != null) {
          widget.onStockTap!();
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        break;
      case StockFooterTab.invoice:
        Navigator.pushReplacement(
          context,
          smoothPageRoute(
            SupervisorInvoicePage(
              userRole: _userRole.isNotEmpty
                  ? _userRole
                  : (widget.userRole ?? 'supervisor'),
              stockBadgeCount: widget.stockBadgeCount,
              liveBadgeCount: widget.liveBadgeCount,
              chatBadgeCount: widget.chatBadgeCount,
            ),
          ),
        );
        break;
      case StockFooterTab.review:
        break;
      case StockFooterTab.chat:
        final effectiveRole = _userRole.isNotEmpty
            ? _userRole
            : (widget.userRole ?? '').trim();
        final normalizedRole = effectiveRole
            .replaceAll(' ', '')
            .replaceAll('_', '')
            .toLowerCase();
        Navigator.pushReplacement(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: widget.onKotTap,
              onStockTap: widget.onStockTap,
              stockBadgeCount: widget.stockBadgeCount,
              liveBadgeCount: widget.liveBadgeCount,
              reviewBadgeCount: widget.reviewBadgeCount,
              chatBadgeCount: widget.chatBadgeCount,
              footerMode: 'STOCK',
              isStoreKeeper: normalizedRole == 'storekeeper',
              branchId: widget.branchId,
              userRole: effectiveRole,
            ),
          ),
        );
        break;
    }
  }

  void _handleKitchenFooterSelection(KitchenFooterTab tab) {
    switch (tab) {
      case KitchenFooterTab.home:
        Navigator.of(context).popUntil((route) => route.isFirst);
        break;
      case KitchenFooterTab.kot:
        if (widget.onKotTap != null) {
          widget.onKotTap!();
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        break;
      case KitchenFooterTab.stock:
        if (widget.onStockTap != null) {
          widget.onStockTap!();
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        break;
      case KitchenFooterTab.review:
        break;
      case KitchenFooterTab.chat:
        final effectiveRole = _userRole.isNotEmpty
            ? _userRole
            : (widget.userRole ?? '').trim();
        final normalizedRole = effectiveRole
            .replaceAll(' ', '')
            .replaceAll('_', '')
            .toLowerCase();
        Navigator.pushReplacement(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: widget.onKotTap,
              onStockTap: widget.onStockTap,
              stockBadgeCount: widget.stockBadgeCount,
              liveBadgeCount: widget.liveBadgeCount,
              reviewBadgeCount: widget.reviewBadgeCount,
              chatBadgeCount: widget.chatBadgeCount,
              footerMode: 'KITCHEN',
              isStoreKeeper: normalizedRole == 'storekeeper',
              branchId: widget.branchId,
              userRole: effectiveRole,
            ),
          ),
        );
        break;
    }
  }

  Widget _buildCategoryFilterBar() {
    final Map<String, String> filterCats = {};
    if (_isChefUser) {
      for (var cId in _assignedCategoryIds) {
        filterCats[cId] = _categoryNamesMap[cId] ?? 'Category';
      }
    }
    for (var r in _reviews) {
      final cId = r['categoryId']?.toString() ?? '';
      final cName = r['categoryName']?.toString() ?? '';
      if (cId.isNotEmpty && !filterCats.containsKey(cId)) {
        filterCats[cId] = cName.isNotEmpty ? cName : (_categoryNamesMap[cId] ?? 'Category');
      }
    }

    if (filterCats.isEmpty) return const SizedBox.shrink();

    // If only 1 category, show an informative banner
    if (filterCats.length == 1) {
      final singleName = filterCats.values.first;
      return Container(
        width: double.infinity,
        color: const Color(0xFF161616),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.restaurant_menu, size: 16, color: Colors.amber[400]),
            const SizedBox(width: 8),
            Text(
              'Your Category: ',
              style: TextStyle(color: Colors.grey[400], fontSize: 13),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
              ),
              child: Text(
                singleName.toUpperCase(),
                style: TextStyle(
                  color: Colors.amber[300],
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // If multiple categories, show interactive filter chips!
    return Container(
      height: 48,
      color: const Color(0xFF161616),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          FilterChip(
            label: Text(
              _isChefUser
                  ? 'All My Categories (${_reviews.length})'
                  : 'All Categories (${_reviews.length})',
              style: TextStyle(
                color: _selectedCategoryFilter == null ? Colors.black : Colors.white70,
                fontWeight: _selectedCategoryFilter == null ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
            ),
            selected: _selectedCategoryFilter == null,
            selectedColor: Colors.amber,
            backgroundColor: const Color(0xFF252525),
            showCheckmark: false,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            onSelected: (_) => setState(() => _selectedCategoryFilter = null),
          ),
          const SizedBox(width: 8),
          ...filterCats.entries.map((entry) {
            final isSelected = _selectedCategoryFilter == entry.key;
            final count = _reviews.where((r) => r['categoryId'] == entry.key).length;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(
                  '${entry.value} ($count)',
                  style: TextStyle(
                    color: isSelected ? Colors.black : Colors.white70,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
                selected: isSelected,
                selectedColor: Colors.amber,
                backgroundColor: const Color(0xFF252525),
                showCheckmark: false,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                onSelected: (_) => setState(() {
                  _selectedCategoryFilter = isSelected ? null : entry.key;
                }),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildReviewList({required String status}) {
    // Filter reviews based on status and selected category
    final filtered = _reviews.where((item) {
      if (_selectedCategoryFilter != null &&
          item['categoryId'] != _selectedCategoryFilter) {
        return false;
      }
      final itemStatus = item['status'] ?? 'waiting';
      final hasReply = (item['chefReply'] as String?)?.isNotEmpty ?? false;

      if (status == 'waiting') {
        // Show if status is waiting AND no reply (just in case status isn't updated)
        return itemStatus == 'waiting' && !hasReply;
      } else if (status == 'replied') {
        return itemStatus == 'replied' ||
            hasReply; // Fallback if status not set but reply exists
      } else if (status == 'approved') {
        return itemStatus == 'approved';
      }
      return false;
    }).toList();

    if (filtered.isEmpty) {
      if (_isChefUser && _assignedCategoryIds.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.category_outlined, size: 56, color: Colors.amber.withValues(alpha: 0.8)),
                const SizedBox(height: 16),
                const Text(
                  'No Categories Assigned',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'You do not have any assigned categories yet. Please select your categories in Category Management to view and reply to customer reviews.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[400], fontSize: 14),
                ),
              ],
            ),
          ),
        );
      }

      final filterLabel = _selectedCategoryFilter != null
          ? (_categoryNamesMap[_selectedCategoryFilter] ?? 'this category')
          : (_isChefUser ? 'your assigned categories' : 'this branch');

      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox, size: 48, color: Colors.grey[700]),
            const SizedBox(height: 16),
            Text(
              'No $status reviews for $filterLabel',
              style: TextStyle(color: Colors.grey[600], fontSize: 15),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        return _buildReviewCard(filtered[index]);
      },
    );
  }

  Widget _buildReviewCard(Map<String, dynamic> item) {
    final rating = (item['rating'] as num?)?.toInt() ?? 0;
    final feedback = item['feedback'] ?? '';
    final chefReply = item['chefReply'];
    final productName =
        (item['product'] is Map ? item['product']['name'] : 'Product') ??
        'Unknown Product';
    final categoryName = item['categoryName']?.toString() ?? '';
    final customerName = item['customerName'] ?? 'Guest'; // Default to Guest
    final dateRaw = item['createdAt'];
    final date = dateRaw is DateTime
        ? DateFormat('MMM dd, yyyy • hh:mm a').format(dateRaw)
        : '';

    // Generate initials
    String initials = 'G';
    if (customerName.isNotEmpty) {
      initials = customerName
          .trim()
          .split(' ')
          .take(2)
          .map((e) => e.isNotEmpty ? e[0].toUpperCase() : '')
          .join();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E), // Premium dark card
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.indigoAccent,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        customerName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        date,
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.star, color: Colors.amber, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        rating.toString(),
                        style: const TextStyle(
                          color: Colors.amber,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: Colors.white10),

          // Content
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.restaurant_menu,
                      size: 16,
                      color: Colors.grey[400],
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        productName,
                        style: TextStyle(
                          color: Colors.grey[300],
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    if (categoryName.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          categoryName.toUpperCase(),
                          style: TextStyle(
                            color: Colors.amber[300],
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  feedback,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),

          // Footer / Reply Section
          if (chefReply != null && (chefReply as String).isNotEmpty) ...[
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(16),
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: Colors.blue[400],
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Replied by Chef',
                        style: TextStyle(
                          color: Colors.blue[400],
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => _showReplyDialog(item),
                        child: const Text(
                          'Edit',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    chefReply,
                    style: TextStyle(
                      color: Colors.grey[300],
                      fontStyle: FontStyle.italic,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showReplyDialog(item),
                  icon: const Icon(Icons.reply, size: 18, color: Colors.white),
                  label: const Text(
                    'Reply Now',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[700],
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
