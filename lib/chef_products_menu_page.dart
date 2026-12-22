import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

import 'api_service.dart';
import 'attendance_flow_pages.dart';

const List<String> _ingredientUnits = [
  'bag',
  'bottle',
  'box',
  'cup',
  'g',
  'kg',
  'l',
  'ml',
  'pack',
  'pcs',
  'pinch',
  'tbsp',
  'tin',
  'tsp',
];

const List<String> _yieldUnits = [
  'box',
  'g',
  'kg',
  'l',
  'ml',
  'pack',
  'pcs',
  'plate',
];

String _relId(dynamic val) {
  if (val == null) return '';
  if (val is Map) {
    return (val['id'] ?? val['_id'] ?? val['value'] ?? '').toString().trim();
  }
  return val.toString().trim();
}

List<String> _relIds(dynamic val) {
  if (val == null) return const [];
  if (val is List) {
    return val
        .map(_relId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
  }
  final single = _relId(val);
  return single.isNotEmpty ? [single] : const [];
}

double? _computeConvertedUnitCost({
  required double? ratePerPurchaseUnit,
  required String purchaseUnit,
  required String recipeUnit,
  double packSize = 0,
}) {
  if (ratePerPurchaseUnit == null || ratePerPurchaseUnit <= 0) return null;
  final pUnit = purchaseUnit.trim().toLowerCase();
  final rUnit = recipeUnit.trim().toLowerCase();
  if (pUnit.isEmpty || rUnit.isEmpty || pUnit == rUnit) {
    return ratePerPurchaseUnit;
  }

  const massToGrams = <String, double>{'g': 1.0, 'kg': 1000.0};
  const volumeToMl = <String, double>{
    'ml': 1.0,
    'l': 1000.0,
    'tsp': 5.0,
    'tbsp': 15.0,
    'cup': 240.0,
  };
  const containerUnits = <String>{
    'bag',
    'tin',
    'box',
    'pack',
    'bottle',
    'can',
    'drum',
    'carton',
  };

  if (massToGrams.containsKey(pUnit) && massToGrams.containsKey(rUnit)) {
    return ratePerPurchaseUnit * (massToGrams[rUnit]! / massToGrams[pUnit]!);
  }
  if (volumeToMl.containsKey(pUnit) && volumeToMl.containsKey(rUnit)) {
    return ratePerPurchaseUnit * (volumeToMl[rUnit]! / volumeToMl[pUnit]!);
  }
  if (containerUnits.contains(pUnit) && packSize > 0) {
    // Container packSize represents kg or L (e.g. 25 kg bag or 15 L tin).
    if (massToGrams.containsKey(rUnit)) {
      return ratePerPurchaseUnit * (massToGrams[rUnit]! / (packSize * 1000.0));
    }
    if (volumeToMl.containsKey(rUnit)) {
      return ratePerPurchaseUnit * (volumeToMl[rUnit]! / (packSize * 1000.0));
    }
  }
  return null;
}

String _resolveImageUrl(dynamic product) {
  if (product is! Map) return '';
  final images = product['images'];
  if (images is List && images.isNotEmpty) {
    final first = images.first;
    final imgObj = first is Map ? (first['image'] ?? first) : first;
    if (imgObj is Map) {
      final raw = (imgObj['thumbnailURL'] ??
              imgObj['thumbnailUrl'] ??
              imgObj['url'] ??
              '')
          .toString()
          .trim();
      if (raw.isNotEmpty) {
        return raw.startsWith('http')
            ? raw
            : 'https://bfc.theblackforestcakes.com$raw';
      }
    }
  }
  return '';
}

double _toDouble(dynamic val, [double fallback = 0]) {
  if (val is num) return val.toDouble();
  if (val is String) return double.tryParse(val.trim()) ?? fallback;
  return fallback;
}

class MyProductsMenuPage extends StatefulWidget {
  final String userRole;
  final List<String> kitchenCategoryIds;
  final List<String> stockCategoryIds;

  const MyProductsMenuPage({
    super.key,
    required this.userRole,
    required this.kitchenCategoryIds,
    required this.stockCategoryIds,
  });

  @override
  State<MyProductsMenuPage> createState() => _MyProductsMenuPageState();
}

class _MyProductsMenuPageState extends State<MyProductsMenuPage> {
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  bool _recipesBackendReady = true;
  String? _error;

  String _scope = 'all'; // 'all' | 'kitchen' | 'stock'
  String _statusTab = 'all'; // 'all' | 'my_added' | 'pending'
  String _selectedCategoryId = 'ALL';
  String _searchQuery = '';

  List<String> _kitchenCatIds = [];
  List<String> _stockCatIds = [];
  List<String> _companyIds = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _rawMaterials = [];
  int _allCount = 0;
  int _myAddedCount = 0;
  int _pendingCount = 0;

  @override
  void initState() {
    super.initState();
    _kitchenCatIds = List<String>.from(widget.kitchenCategoryIds);
    _stockCatIds = List<String>.from(widget.stockCategoryIds);
    _searchController.addListener(() {
      if (!mounted) return;
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<String>> _resolveUserCompanyIds() async {
    const storage = FlutterSecureStorage();
    final companyIds = <String>{};
    try {
      final storedBranchId = (await storage.read(key: 'userBranchId'))?.trim() ?? '';
      final results = await Future.wait([
        ApiService.instance.fetchUserProfile().catchError((_) => <String, dynamic>{}),
        ApiService.instance.fetchBranches().catchError((_) => <dynamic>[]),
      ]);
      final profile = results[0] as Map<String, dynamic>;
      final branches = results[1] as List<dynamic>;

      String activeBranchId = storedBranchId;
      if (activeBranchId.isEmpty) {
        activeBranchId = _relId(profile['lastLoginBranch']);
      }
      if (activeBranchId.isEmpty) {
        activeBranchId = _relId(profile['branch']);
      }
      if (activeBranchId.isEmpty) {
        final kBranches = _relIds(profile['kitchenBranches']);
        if (kBranches.isNotEmpty) activeBranchId = kBranches.first;
      }

      if (activeBranchId.isNotEmpty) {
        for (final b in branches) {
          if (b is Map && _relId(b) == activeBranchId) {
            companyIds.addAll(_relIds(b['company']));
            break;
          }
        }
      }

      if (companyIds.isEmpty) {
        companyIds.addAll(_relIds(profile['company']));
      }
    } catch (e) {
      debugPrint('Failed resolving user companyIds: $e');
    }
    return companyIds.toList();
  }

  bool _rawMaterialBelongsToCompanies(
    Map<String, dynamic> rm,
    Set<String> targetCompanies,
  ) {
    if (targetCompanies.isEmpty) return true;
    final directCompanies = _relIds(rm['company']);
    if (directCompanies.isNotEmpty) {
      return directCompanies.any(targetCompanies.contains);
    }
    final variants = rm['variants'];
    if (variants is List && variants.isNotEmpty) {
      final variantCompanies = <String>[];
      for (final v in variants) {
        if (v is Map) variantCompanies.addAll(_relIds(v['company']));
      }
      if (variantCompanies.isNotEmpty) {
        return variantCompanies.any(targetCompanies.contains);
      }
    }
    final cat = rm['category'];
    if (cat is Map) {
      final catCompanies = _relIds(cat['company']);
      if (catCompanies.isNotEmpty) {
        return catCompanies.any(targetCompanies.contains);
      }
    }
    return false;
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        ApiService.instance.fetchChefProductsAndMenu(
          scope: _scope,
          kitchenCategoryIds: _kitchenCatIds,
          stockCategoryIds: _stockCatIds,
        ),
        ApiService.instance.fetchRawMaterials(depth: 2).catchError((_) => <dynamic>[]),
        _resolveUserCompanyIds(),
      ]);

      final data = results[0] as Map<String, dynamic>;
      final rawMats = results[1] as List<dynamic>;
      final resolvedCompanies = (results[2] as List<String>).toSet();

      if (!mounted) return;
      final serverK = (data['kitchenCategoryIds'] as List?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          [];
      final serverS = (data['stockCategoryIds'] as List?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          [];
      final counts = (data['counts'] as Map?) ?? const {};

      final scopedRawMats = rawMats
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((rm) => _rawMaterialBelongsToCompanies(rm, resolvedCompanies))
          .toList();

      setState(() {
        if (serverK.isNotEmpty) _kitchenCatIds = serverK;
        if (serverS.isNotEmpty) _stockCatIds = serverS;
        _companyIds = resolvedCompanies.toList();
        _recipesBackendReady = data['recipesBackendReady'] != false;
        _categories = ((data['categories'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _products = ((data['products'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _rawMaterials = scopedRawMats;
        _allCount = (counts['all'] as num?)?.toInt() ?? _products.length;
        _myAddedCount = (counts['myAdded'] as num?)?.toInt() ?? 0;
        _pendingCount = (counts['pending'] as num?)?.toInt() ?? 0;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  String _categoryTypeLabel(String catId) {
    final inK = _kitchenCatIds.contains(catId);
    final inS = _stockCatIds.contains(catId);
    if (inK && inS) return 'Kitchen & Stock';
    if (inK) return 'Kitchen';
    if (inS) return 'Stock';
    return 'Menu';
  }

  List<Map<String, dynamic>> get _filteredProducts {
    return _products.where((prod) {
      final catId = _relId(prod['category']);
      if (_selectedCategoryId != 'ALL' && catId != _selectedCategoryId) {
        return false;
      }
      if (_statusTab == 'my_added' && prod['isMyAdded'] != true) {
        return false;
      }
      if (_statusTab == 'pending' &&
          (prod['recipeStatus'] ?? 'none').toString() != 'pending') {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final name = (prod['name'] ?? '').toString().toLowerCase();
        final catName = (prod['category'] is Map
                ? (prod['category']['name'] ?? '')
                : '')
            .toString()
            .toLowerCase();
        if (!name.contains(_searchQuery) && !catName.contains(_searchQuery)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Future<void> _openProductRecipe(Map<String, dynamic> product) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductRecipeDetailPage(
          product: product,
          userRole: widget.userRole,
          rawMaterials: _rawMaterials,
          companyIds: _companyIds,
        ),
      ),
    );
    if (changed == true) {
      _loadData();
    }
  }

  Future<void> _openAddNewProduct() async {
    if (_categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No categories assigned to your chef profile yet.'),
        ),
      );
      return;
    }

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddNewProductSheet(
        categories: _categories,
        kitchenCatIds: _kitchenCatIds,
        stockCatIds: _stockCatIds,
      ),
    );

    if (result != null) {
      await _loadData();
      if (result['openRecipe'] == true && result['product'] is Map && mounted) {
        final createdProd = Map<String, dynamic>.from(result['product'] as Map);
        await _openProductRecipe(createdProd);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasKitchen = _kitchenCatIds.isNotEmpty;
    final hasStock = _stockCatIds.isNotEmpty;
    final showScopeBar = hasKitchen && hasStock;
    final filtered = _filteredProducts;

    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgTop,
      appBar: AppBar(
        backgroundColor: AttendanceFlowTheme.bgTop,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Recipe Manager',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Refresh',
            onPressed: _loadData,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.2),
          ),
        ),
      ),
      body: Container(
        decoration: AttendanceFlowTheme.pageGradient,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_recipesBackendReady)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                        ),
                      ),
                      child: const Text(
                        'Showing your assigned products. Deploy backend update to enable saving Recipes, Ingredients, Video & Approval.',
                        style: TextStyle(
                          color: Color(0xFFFDE68A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (showScopeBar) ...[
                    Row(
                      children: [
                        _buildScopeChip('all', 'All Chef'),
                        const SizedBox(width: 8),
                        _buildScopeChip('kitchen', 'Kitchen Chef'),
                        const SizedBox(width: 8),
                        _buildScopeChip('stock', 'Stock Chef'),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  // Status tabs: All | My Added | Pending
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F0A36),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      children: [
                        _buildStatusTab('all', 'All ($_allCount)'),
                        _buildStatusTab('my_added', 'My Added ($_myAddedCount)'),
                        _buildStatusTab('pending', 'Pending ($_pendingCount)'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Search field
                  TextField(
                    controller: _searchController,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search product or category...',
                      hintStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 13.5,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.clear_rounded,
                                color: Colors.white70,
                                size: 18,
                              ),
                              onPressed: () => _searchController.clear(),
                            )
                          : null,
                      filled: true,
                      fillColor: const Color(0xFF230B38),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.3),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: AttendanceFlowTheme.pinkGlow,
                        ),
                      ),
                    ),
                  ),
                  if (_categories.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _categories.length + 1,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, index) {
                          if (index == 0) {
                            return _buildCategoryFilterChip(
                              'ALL',
                              'All Categories',
                            );
                          }
                          final cat = _categories[index - 1];
                          final cid = _relId(cat);
                          final cname = (cat['name'] ?? 'Category').toString();
                          return _buildCategoryFilterChip(cid, cname);
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AttendanceFlowTheme.pinkGlow,
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton(
                                  onPressed: _loadData,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                _categories.isEmpty
                                    ? 'No Kitchen or Stock categories assigned.'
                                    : 'No products found in this view.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : RefreshIndicator(
                              color: AttendanceFlowTheme.pinkGlow,
                              onRefresh: _loadData,
                              child: ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 92),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, index) =>
                                    _buildProductCard(filtered[index]),
                              ),
                            ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        color: AttendanceFlowTheme.bgBottom,
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          MediaQuery.of(context).padding.bottom + 12,
        ),
        child: GlowingPrimaryButton(
          label: '+ ADD NEW PRODUCT',
          icon: Icons.add_circle_outline_rounded,
          onPressed: _openAddNewProduct,
        ),
      ),
    );
  }

  Widget _buildScopeChip(String scopeKey, String label) {
    final selected = _scope == scopeKey;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_scope == scopeKey) return;
          setState(() {
            _scope = scopeKey;
            _selectedCategoryId = 'ALL';
          });
          _loadData();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AttendanceFlowTheme.magenta
                : const Color(0xFF230B38),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AttendanceFlowTheme.pinkGlow
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusTab(String key, String label) {
    final selected = _statusTab == key;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _statusTab = key),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AttendanceFlowTheme.magenta : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                label,
                style: TextStyle(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.72),
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryFilterChip(String catId, String label) {
    final selected = _selectedCategoryId == catId;
    return GestureDetector(
      onTap: () => setState(() => _selectedCategoryId = catId),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AttendanceFlowTheme.magenta
              : const Color(0xFF230B38),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? const Color(0xFFFF79C6)
                : Colors.white.withValues(alpha: 0.18),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(Map<String, dynamic> product) {
    final name = (product['name'] ?? 'Product').toString();
    final catObj = product['category'];
    final catId = _relId(catObj);
    final catName =
        catObj is Map ? (catObj['name'] ?? 'Category').toString() : 'Category';
    final price = _toDouble(product['defaultPriceDetails']?['price']);
    final imgUrl = _resolveImageUrl(product);
    final status = (product['recipeStatus'] ?? 'none').toString();
    final recipe = product['recipe'];
    final ingCount =
        recipe is Map && recipe['ingredients'] is List
            ? (recipe['ingredients'] as List).length
            : 0;

    late final Color statusColor;
    late final String statusLabel;
    switch (status) {
      case 'approved':
        statusColor = const Color(0xFF15803D);
        statusLabel = 'Standard Recipe';
        break;
      case 'pending':
        statusColor = const Color(0xFFB45309);
        statusLabel = 'Pending Approval';
        break;
      case 'send_back':
        statusColor = const Color(0xFFBE123C);
        statusLabel = 'Send Back';
        break;
      case 'draft':
        statusColor = const Color(0xFF6D28D9);
        statusLabel = 'Trial Draft';
        break;
      default:
        statusColor = const Color(0xFF475569);
        statusLabel = 'Add Recipe';
        break;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openProductRecipe(product),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE6DAFA), Color(0xFFD3C0F2)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFC0A5EE), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 56,
                  height: 56,
                  color: const Color(0xFF2B0D49),
                  child: imgUrl.isNotEmpty
                      ? Image.network(
                          imgUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.fastfood_rounded,
                            color: Colors.white70,
                            size: 26,
                          ),
                        )
                      : const Icon(
                          Icons.fastfood_rounded,
                          color: Colors.white70,
                          size: 26,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF210A3A),
                        fontWeight: FontWeight.w900,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '$catName • ${_categoryTypeLabel(catId)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF5B4378),
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        if (ingCount > 0) ...[
                          const Text(
                            ' • ',
                            style: TextStyle(color: Color(0xFF5B4378)),
                          ),
                          Text(
                            '$ingCount items',
                            style: const TextStyle(
                              color: Color(0xFF6A118E),
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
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
                    '₹${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)}',
                    style: const TextStyle(
                      color: Color(0xFF210A3A),
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF6A118E),
                    size: 22,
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

class _AddNewProductSheet extends StatefulWidget {
  final List<Map<String, dynamic>> categories;
  final List<String> kitchenCatIds;
  final List<String> stockCatIds;

  const _AddNewProductSheet({
    required this.categories,
    required this.kitchenCatIds,
    required this.stockCatIds,
  });

  @override
  State<_AddNewProductSheet> createState() => _AddNewProductSheetState();
}

class _AddNewProductSheetState extends State<_AddNewProductSheet> {
  final _nameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _picker = ImagePicker();

  String _selectedCatId = '';
  String _selectedUnit = 'pcs';
  bool _isVeg = false;
  bool _openRecipeAfterSave = true;
  bool _isSaving = false;
  File? _pickedImage;

  @override
  void initState() {
    super.initState();
    if (widget.categories.isNotEmpty) {
      _selectedCatId = _relId(widget.categories.first);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final x = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (x != null && mounted) {
      setState(() => _pickedImage = File(x.path));
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim());
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a product name.')),
      );
      return;
    }
    if (_selectedCatId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a category.')),
      );
      return;
    }
    if (price == null || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid selling price.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      String? imageId;
      if (_pickedImage != null) {
        final mediaDoc = await ApiService.instance.uploadMediaWithPrefix(
          _pickedImage!,
          prefix: 'products',
        );
        imageId = _relId(mediaDoc);
      }

      final isStockCat = widget.stockCatIds.contains(_selectedCatId);
      final payload = <String, dynamic>{
        'name': name,
        'category': _selectedCatId,
        'isVeg': _isVeg,
        'isAvailable': true,
        'isStock': isStockCat,
        'isOutOfStock': false,
        'recipeStatus': 'none',
        if (imageId != null && imageId.isNotEmpty)
          'images': [
            {'image': imageId},
          ],
        'defaultPriceDetails': {
          'price': price,
          'rate': price,
          'quantity': 1,
          'unit': _selectedUnit,
          'gst': '0',
        },
      };

      final created = await ApiService.instance.createChefProduct(payload);
      if (!mounted) return;
      Navigator.pop(context, {
        'product': created,
        'openRecipe': _openRecipeAfterSave,
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create product: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(18, 12, 18, bottomInset + 24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2B0D49), Color(0xFF160728)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Add New Product',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                GestureDetector(
                  onTap: _pickImage,
                  child: Container(
                    width: 82,
                    height: 82,
                    decoration: BoxDecoration(
                      color: const Color(0xFF230B38),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                      ),
                    ),
                    child: _pickedImage != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(13),
                            child: Image.file(
                              _pickedImage!,
                              fit: BoxFit.cover,
                            ),
                          )
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.camera_alt_rounded,
                                color: Color(0xFFF472B6),
                                size: 24,
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Photo',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: _darkInputDeco('Product Name *'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(color: Colors.white),
                        decoration: _darkInputDeco('Selling Price (₹) *'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedCatId.isNotEmpty ? _selectedCatId : null,
              dropdownColor: const Color(0xFF230B38),
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: _darkInputDeco('Category *'),
              items: widget.categories.map((c) {
                final cid = _relId(c);
                final cname = (c['name'] ?? 'Category').toString();
                final tag = widget.kitchenCatIds.contains(cid)
                    ? 'Kitchen'
                    : (widget.stockCatIds.contains(cid) ? 'Stock' : 'Menu');
                return DropdownMenuItem(
                  value: cid,
                  child: Text(
                    '$cname ($tag)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (val) => setState(() => _selectedCatId = val ?? ''),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedUnit,
                    dropdownColor: const Color(0xFF230B38),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: _darkInputDeco('Base Unit'),
                    items: _yieldUnits
                        .map(
                          (u) => DropdownMenuItem(
                            value: u,
                            child: Text(
                              u,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) =>
                        setState(() => _selectedUnit = val ?? 'pcs'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _isVeg,
                    activeColor: const Color(0xFF22C55E),
                    title: const Text(
                      'Veg',
                      style: TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                    onChanged: (v) => setState(() => _isVeg = v == true),
                  ),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _openRecipeAfterSave,
              activeThumbColor: AttendanceFlowTheme.pinkGlow,
              title: const Text(
                'Add Recipe & Ingredients next',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onChanged: (v) => setState(() => _openRecipeAfterSave = v),
            ),
            const SizedBox(height: 10),
            GlowingPrimaryButton(
              label: _isSaving ? 'SAVING...' : 'SAVE & CONTINUE',
              icon: Icons.send_rounded,
              isLoading: _isSaving,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class ProductRecipeDetailPage extends StatefulWidget {
  final Map<String, dynamic> product;
  final String userRole;
  final List<Map<String, dynamic>> rawMaterials;
  final List<String> companyIds;

  const ProductRecipeDetailPage({
    super.key,
    required this.product,
    required this.userRole,
    required this.rawMaterials,
    this.companyIds = const [],
  });

  @override
  State<ProductRecipeDetailPage> createState() =>
      _ProductRecipeDetailPageState();
}

class _ProductRecipeDetailPageState extends State<ProductRecipeDetailPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _picker = ImagePicker();

  final _yieldQtyCtrl = TextEditingController(text: '10');
  final _prepTimeCtrl = TextEditingController(text: '15');
  final _cookTimeCtrl = TextEditingController(text: '20');
  final _otherCostCtrl = TextEditingController(text: '0');
  final _sellingPriceCtrl = TextEditingController(text: '0');
  final _sopCtrl = TextEditingController();
  final _officeRemarksCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasChanges = false;
  String? _recipeId;
  String _recipeType = 'trial'; // 'standard' | 'trial'
  String _status = 'pending'; // 'draft' | 'pending' | 'approved' | 'send_back'
  String _yieldUnit = 'pcs';

  List<Map<String, dynamic>> _ingredients = [];
  List<Map<String, dynamic>> _steps = [];
  List<Map<String, dynamic>> _videos = [];

  bool get _isApprover {
    final norm = widget.userRole
        .trim()
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('_', '');
    return const {'superadmin', 'admin', 'company', 'manager'}.contains(norm);
  }

  bool get _isLockedStandard => _status == 'approved' && !_isApprover;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    final defaultPrice = _toDouble(widget.product['defaultPriceDetails']?['price']);
    _sellingPriceCtrl.text =
        defaultPrice.toStringAsFixed(defaultPrice % 1 == 0 ? 0 : 2);
    _otherCostCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _sellingPriceCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _yieldQtyCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _loadExistingRecipe();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _yieldQtyCtrl.dispose();
    _prepTimeCtrl.dispose();
    _cookTimeCtrl.dispose();
    _otherCostCtrl.dispose();
    _sellingPriceCtrl.dispose();
    _sopCtrl.dispose();
    _officeRemarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingRecipe() async {
    final initial = widget.product['recipe'];
    if (initial is Map) {
      _applyRecipeDoc(Map<String, dynamic>.from(initial));
    }
    try {
      final pid = _relId(widget.product);
      if (pid.isNotEmpty) {
        final docs = await ApiService.instance.fetchRecipesForProduct(pid);
        if (docs.isNotEmpty && mounted) {
          final preferred = docs.firstWhere(
            (d) => d['status'] == 'approved',
            orElse: () => docs.first,
          );
          _applyRecipeDoc(preferred);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  void _applyRecipeDoc(Map<String, dynamic> doc) {
    _recipeId = _relId(doc);
    _recipeType = (doc['recipeType'] ?? 'trial').toString();
    _status = (doc['status'] ?? 'pending').toString();
    _yieldUnit = (doc['yieldUnit'] ?? 'pcs').toString();
    if (!_yieldUnits.contains(_yieldUnit)) _yieldUnit = 'pcs';
    _yieldQtyCtrl.text = _fmtNum(_toDouble(doc['yieldQuantity'], 10));
    _prepTimeCtrl.text = _fmtNum(_toDouble(doc['prepTimeMinutes'], 15));
    _cookTimeCtrl.text = _fmtNum(_toDouble(doc['cookingTimeMinutes'], 20));
    _sopCtrl.text = (doc['sopNotes'] ?? '').toString();
    _officeRemarksCtrl.text = (doc['officeRemarks'] ?? '').toString();

    final costing = (doc['costing'] is Map) ? doc['costing'] as Map : const {};
    _otherCostCtrl.text = _fmtNum(_toDouble(costing['otherCost'], 0));
    final sp = _toDouble(
      costing['sellingPrice'],
      _toDouble(widget.product['defaultPriceDetails']?['price'], 0),
    );
    _sellingPriceCtrl.text = _fmtNum(sp);

    _ingredients = ((doc['ingredients'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _steps = ((doc['steps'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _videos = ((doc['videos'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  String _fmtNum(double v) =>
      v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double get _totalIngredientCost {
    double sum = 0;
    for (final ing in _ingredients) {
      final qty = _toDouble(ing['quantity']);
      final unitCost = _toDouble(ing['unitCost']);
      final rowTotal = _toDouble(ing['totalCost']);
      sum += rowTotal > 0 ? rowTotal : (qty * unitCost);
    }
    return sum;
  }

  double get _yieldQty =>
      (_toDouble(_yieldQtyCtrl.text, 1) <= 0 ? 1 : _toDouble(_yieldQtyCtrl.text, 1));

  double get _otherCost => _toDouble(_otherCostCtrl.text, 0);

  double get _totalCostPerUnit =>
      (_totalIngredientCost + _otherCost) / _yieldQty;

  double get _sellingPrice => _toDouble(_sellingPriceCtrl.text, 0);

  double get _grossProfit =>
      _sellingPrice > 0 ? (_sellingPrice - _totalCostPerUnit) : 0;

  double get _profitPercent =>
      _sellingPrice > 0 ? ((_grossProfit / _sellingPrice) * 100) : 0;

  Future<void> _saveRecipe({required String targetStatus}) async {
    if (_ingredients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one ingredient.')),
      );
      _tabController.animateTo(0);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final productId = _relId(widget.product);
      final categoryId = _relId(widget.product['category']);
      final cleanIngredients = _ingredients.map((ing) {
        final qty = _toDouble(ing['quantity']);
        final unitCost = _toDouble(ing['unitCost']);
        final rawId = _relId(ing['rawMaterial']);
        return {
          if (rawId.isNotEmpty) 'rawMaterial': rawId,
          'name': (ing['name'] ?? '').toString().trim(),
          'quantity': qty,
          'unit': (ing['unit'] ?? 'g').toString(),
          'unitCost': unitCost,
          'totalCost': double.parse((qty * unitCost).toStringAsFixed(2)),
          if ((ing['notes'] ?? '').toString().trim().isNotEmpty)
            'notes': ing['notes'].toString().trim(),
        };
      }).toList();

      final cleanSteps = <Map<String, dynamic>>[];
      for (int i = 0; i < _steps.length; i++) {
        final s = _steps[i];
        cleanSteps.add({
          'stepNumber': i + 1,
          if ((s['title'] ?? '').toString().trim().isNotEmpty)
            'title': s['title'].toString().trim(),
          'instruction': (s['instruction'] ?? '').toString().trim(),
          if (_toDouble(s['durationMinutes']) > 0)
            'durationMinutes': _toDouble(s['durationMinutes']),
        });
      }

      final cleanVideos = _videos.map((v) {
        final vidRel = _relId(v['video']);
        return {
          'title': (v['title'] ?? 'Recipe Step Video').toString().trim(),
          if (vidRel.isNotEmpty) 'video': vidRel,
          if ((v['videoUrl'] ?? '').toString().trim().isNotEmpty)
            'videoUrl': v['videoUrl'].toString().trim(),
          if ((v['durationLabel'] ?? '').toString().trim().isNotEmpty)
            'durationLabel': v['durationLabel'].toString().trim(),
        };
      }).toList();

      final payload = <String, dynamic>{
        'product': productId,
        if (categoryId.isNotEmpty) 'category': categoryId,
        'recipeType': targetStatus == 'approved' ? 'standard' : 'trial',
        'status': targetStatus,
        'yieldQuantity': _yieldQty,
        'yieldUnit': _yieldUnit,
        'prepTimeMinutes': _toDouble(_prepTimeCtrl.text, 0),
        'cookingTimeMinutes': _toDouble(_cookTimeCtrl.text, 0),
        'ingredients': cleanIngredients,
        'steps': cleanSteps,
        'sopNotes': _sopCtrl.text.trim(),
        'videos': cleanVideos,
        'costing': {
          'ingredientCost':
              double.parse(_totalIngredientCost.toStringAsFixed(2)),
          'otherCost': double.parse(_otherCost.toStringAsFixed(2)),
          'totalCostPerUnit':
              double.parse(_totalCostPerUnit.toStringAsFixed(2)),
          'sellingPrice': double.parse(_sellingPrice.toStringAsFixed(2)),
          'grossProfit': double.parse(_grossProfit.toStringAsFixed(2)),
          'profitPercent': double.parse(_profitPercent.toStringAsFixed(1)),
        },
      };

      final saved = await ApiService.instance.saveRecipe(
        recipeId: _recipeId,
        payload: payload,
      );
      if (!mounted) return;
      _hasChanges = true;
      _applyRecipeDoc(saved);
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF15803D),
          content: Text(
            targetStatus == 'draft'
                ? 'Saved as Draft!'
                : 'Submitted for Approval!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text('Failed to save recipe: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _reviewRecipe(String action) async {
    if (_recipeId == null || _recipeId!.isEmpty) {
      await _saveRecipe(
        targetStatus: action == 'approve' ? 'approved' : 'send_back',
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      final res = await ApiService.instance.reviewRecipe(
        recipeId: _recipeId!,
        action: action,
        otherCost: _otherCost,
        sellingPrice: _sellingPrice,
        officeRemarks: _officeRemarksCtrl.text.trim(),
      );
      if (!mounted) return;
      _hasChanges = true;
      if (res['recipe'] is Map) {
        _applyRecipeDoc(Map<String, dynamic>.from(res['recipe'] as Map));
      }
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor:
              action == 'approve' ? const Color(0xFF15803D) : Colors.redAccent,
          content: Text(
            action == 'approve'
                ? 'Approved as Standard Recipe!'
                : 'Sent Back to Chef for modification.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: Colors.redAccent, content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  List<Map<String, dynamic>> _sortedRawMaterials([String query = '']) {
    final q = query.trim().toLowerCase();
    final filtered = widget.rawMaterials.where((rm) {
      if (q.isEmpty) return true;
      final n = (rm['name'] ?? '').toString().toLowerCase();
      final u = (rm['unit'] ?? '').toString().toLowerCase();
      return n.contains(q) || u.contains(q);
    }).toList();
    filtered.sort((a, b) {
      final an = (a['name'] ?? '').toString().trim().toUpperCase();
      final bn = (b['name'] ?? '').toString().trim().toUpperCase();
      return an.compareTo(bn);
    });
    return filtered;
  }

  Future<Map<String, dynamic>?> _showSearchableRawMaterialSheet(
    String currentSelectedId,
  ) async {
    final searchCtrl = TextEditingController();
    const alphabet = <String>[
      'A',
      'B',
      'C',
      'D',
      'E',
      'F',
      'G',
      'H',
      'I',
      'J',
      'K',
      'L',
      'M',
      'N',
      'O',
      'P',
      'Q',
      'R',
      'S',
      'T',
      'U',
      'V',
      'W',
      'X',
      'Y',
      'Z',
    ];
    String query = '';
    String? selectedLetter;

    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final allSorted = _sortedRawMaterials(query);
            final availableLetters = <String>{};
            for (final rm in allSorted) {
              final rawName = (rm['name'] ?? '').toString().trim().toUpperCase();
              if (rawName.isNotEmpty && RegExp(r'[A-Z]').hasMatch(rawName[0])) {
                availableLetters.add(rawName[0]);
              }
            }

            final items = selectedLetter == null
                ? allSorted
                : allSorted.where((rm) {
                    final rawName = (rm['name'] ?? '').toString().trim().toUpperCase();
                    return rawName.startsWith(selectedLetter!);
                  }).toList();

            final Map<String, List<Map<String, dynamic>>> grouped = {};
            for (final rm in items) {
              final rawName = (rm['name'] ?? '').toString().trim().toUpperCase();
              final firstChar = rawName.isNotEmpty ? rawName[0] : '#';
              final letter = RegExp(r'[A-Z]').hasMatch(firstChar) ? firstChar : '#';
              grouped.putIfAbsent(letter, () => []).add(rm);
            }
            final letters = grouped.keys.toList()..sort();

            return DraggableScrollableSheet(
              initialChildSize: 0.82,
              minChildSize: 0.55,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) => Container(
                padding: EdgeInsets.fromLTRB(
                  14,
                  14,
                  10,
                  MediaQuery.of(ctx).viewInsets.bottom + 14,
                ),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF2B0D49), Color(0xFF160728)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            selectedLetter == null
                                ? 'INGREDIENTS (${items.length})'
                                : 'INGREDIENTS "$selectedLetter" (${items.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        if (selectedLetter != null)
                          TextButton(
                            onPressed: () =>
                                setSheetState(() => selectedLetter = null),
                            child: const Text(
                              'SHOW ALL',
                              style: TextStyle(
                                color: Color(0xFFF472B6),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchCtrl,
                      textCapitalization: TextCapitalization.characters,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                      decoration: _darkInputDeco('SEARCH INGREDIENT BY NAME...').copyWith(
                        prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70),
                        suffixIcon: query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, color: Colors.white70),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setSheetState(() => query = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: items.isEmpty
                                ? Center(
                                    child: Text(
                                      selectedLetter != null
                                          ? 'NO INGREDIENTS STARTING WITH "$selectedLetter"'
                                          : 'NO COMPANY INGREDIENTS FOUND',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.68),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  )
                                : ListView.builder(
                                    controller: scrollCtrl,
                                    itemCount: letters.length,
                                    itemBuilder: (_, idx) {
                                      final letter = letters[idx];
                                      final groupItems = grouped[letter]!;
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          Container(
                                            margin: const EdgeInsets.only(top: 6, bottom: 4),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AttendanceFlowTheme.magenta.withValues(alpha: 0.25),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(
                                                color: AttendanceFlowTheme.magenta.withValues(alpha: 0.6),
                                              ),
                                            ),
                                            child: Text(
                                              letter,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 1.0,
                                              ),
                                            ),
                                          ),
                                          ...groupItems.map((rm) {
                                            final id = _relId(rm);
                                            final n = (rm['name'] ?? '').toString().trim().toUpperCase();
                                            final u = (rm['unit'] ?? '').toString().trim().toUpperCase();
                                            final isSelected = id == currentSelectedId;
                                            return InkWell(
                                              onTap: () => Navigator.pop(ctx, rm),
                                              borderRadius: BorderRadius.circular(10),
                                              child: Container(
                                                margin: const EdgeInsets.symmetric(vertical: 2.5),
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 11,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isSelected
                                                      ? AttendanceFlowTheme.magenta.withValues(alpha: 0.24)
                                                      : Colors.white.withValues(alpha: 0.06),
                                                  borderRadius: BorderRadius.circular(10),
                                                  border: isSelected
                                                      ? Border.all(color: AttendanceFlowTheme.magenta)
                                                      : null,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        n,
                                                        maxLines: 2,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 15.5,
                                                          fontWeight: FontWeight.w800,
                                                          letterSpacing: 0.4,
                                                        ),
                                                      ),
                                                    ),
                                                    if (u.isNotEmpty) ...[
                                                      const SizedBox(width: 8),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 3,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white.withValues(alpha: 0.14),
                                                          borderRadius: BorderRadius.circular(6),
                                                        ),
                                                        child: Text(
                                                          u,
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 13.5,
                                                            fontWeight: FontWeight.w900,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            );
                                          }),
                                        ],
                                      );
                                    },
                                  ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 34,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GestureDetector(
                                    onTap: () => setSheetState(() => selectedLetter = null),
                                    child: Container(
                                      width: 28,
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      margin: const EdgeInsets.symmetric(vertical: 1),
                                      decoration: BoxDecoration(
                                        color: selectedLetter == null
                                            ? AttendanceFlowTheme.magenta
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'ALL',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                  ...alphabet.map((letter) {
                                    final isActive = selectedLetter == letter;
                                    final hasItems = availableLetters.contains(letter);
                                    return GestureDetector(
                                      onTap: () => setSheetState(() {
                                        selectedLetter = isActive ? null : letter;
                                      }),
                                      child: Container(
                                        width: 26,
                                        padding: const EdgeInsets.symmetric(vertical: 2.5),
                                        margin: const EdgeInsets.symmetric(vertical: 0.5),
                                        decoration: BoxDecoration(
                                          color: isActive
                                              ? AttendanceFlowTheme.magenta
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          letter,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: isActive
                                                ? Colors.white
                                                : (hasItems
                                                    ? Colors.white
                                                    : Colors.white.withValues(alpha: 0.28)),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ],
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
      },
    );
  }

  Future<void> _showAddIngredientDialog([int? editIndex]) async {
    final existing = editIndex != null ? _ingredients[editIndex] : null;
    final nameCtrl = TextEditingController(
      text: (existing?['name'] ?? '').toString().toUpperCase(),
    );
    final qtyCtrl = TextEditingController(
      text: existing != null ? _fmtNum(_toDouble(existing['quantity'])) : '',
    );
    final initialQty = _toDouble(existing?['quantity']);
    final initialUnitCost = _toDouble(existing?['unitCost']);
    final initialTotalCost = _toDouble(existing?['totalCost']) > 0
        ? _toDouble(existing?['totalCost'])
        : (initialQty * initialUnitCost);
    final costCtrl = TextEditingController(
      text: existing != null ? initialTotalCost.toStringAsFixed(2) : '0',
    );
    final noteCtrl =
        TextEditingController(text: (existing?['notes'] ?? '').toString());
    String selectedUnit = (existing?['unit'] ?? 'g').toString().toLowerCase();
    if (!_ingredientUnits.contains(selectedUnit)) selectedUnit = 'g';
    String selectedRawMatId = _relId(existing?['rawMaterial']);

    double? latestBillTotal;
    double? latestBillQty;
    double? latestRatePerPurchaseUnit;
    String purchaseUnit = '';
    double purchasePackSize = 0;
    String latestBillDate = '';
    bool isLoadingRate = false;
    bool didInitFetchRate = false;
    bool manualCostEdited = existing != null && initialTotalCost > 0;
    double computedUnitCost = initialUnitCost;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          final matchedRaw = selectedRawMatId.isEmpty
              ? <String, dynamic>{}
              : widget.rawMaterials.firstWhere(
                  (r) => _relId(r) == selectedRawMatId,
                  orElse: () => <String, dynamic>{},
                );
          if (matchedRaw.isNotEmpty && purchaseUnit.isEmpty) {
            purchaseUnit = (matchedRaw['unit'] ?? '').toString().trim().toLowerCase();
            purchasePackSize = _toDouble(matchedRaw['packSize']);
          }
          final selectedRawLabel = matchedRaw.isNotEmpty
              ? '${(matchedRaw['name'] ?? '').toString().trim().toUpperCase()} (${(matchedRaw['unit'] ?? '').toString().trim().toUpperCase()})'
              : '';
          final typedQuery = nameCtrl.text.trim();
          final quickSuggestions =
              (widget.rawMaterials.isNotEmpty && typedQuery.isNotEmpty && selectedRawMatId.isEmpty)
                  ? _sortedRawMaterials(typedQuery).take(6).toList()
                  : <Map<String, dynamic>>[];

          void recalculateAutoCost() {
            final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
            final converted = _computeConvertedUnitCost(
              ratePerPurchaseUnit: latestRatePerPurchaseUnit,
              purchaseUnit: purchaseUnit,
              recipeUnit: selectedUnit,
              packSize: purchasePackSize,
            );
            if (converted != null && converted > 0) {
              computedUnitCost = converted;
              if (!manualCostEdited) {
                final total = q > 0 ? (q * converted) : 0.0;
                costCtrl.text = total.toStringAsFixed(2);
              }
            }
          }

          Future<void> loadMarketRate(String rmId, {bool overrideManual = false}) async {
            if (rmId.isEmpty) return;
            setModalState(() {
              isLoadingRate = true;
              if (overrideManual) manualCostEdited = false;
            });
            final rateData = await ApiService.instance.fetchLatestRawMaterialBillRate(
              rawMaterialId: rmId,
              companyIds: widget.companyIds,
            );
            if (!ctx.mounted) return;
            setModalState(() {
              isLoadingRate = false;
              if (rateData != null) {
                latestBillQty = _toDouble(rateData['quantity']);
                latestBillTotal = _toDouble(rateData['totalAmount']);
                latestRatePerPurchaseUnit = _toDouble(rateData['ratePerPurchaseUnit']);
                final rawDate = (rateData['date'] ?? '').toString();
                latestBillDate = rawDate.length >= 10 ? rawDate.substring(0, 10) : rawDate;
                recalculateAutoCost();
              } else {
                latestBillQty = null;
                latestBillTotal = null;
                latestRatePerPurchaseUnit = null;
                latestBillDate = '';
              }
            });
          }

          if (!didInitFetchRate && selectedRawMatId.isNotEmpty) {
            didInitFetchRate = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) {
                loadMarketRate(selectedRawMatId, overrideManual: false);
              }
            });
          }

          void applyRawMaterial(Map<String, dynamic> match) {
            final rmId = _relId(match);
            setModalState(() {
              selectedRawMatId = rmId;
              nameCtrl.text = (match['name'] ?? '').toString().trim().toUpperCase();
              nameCtrl.selection = TextSelection.collapsed(offset: nameCtrl.text.length);
              purchaseUnit = (match['unit'] ?? '').toString().trim().toLowerCase();
              purchasePackSize = _toDouble(match['packSize']);
              if (_ingredientUnits.contains(purchaseUnit)) {
                selectedUnit = purchaseUnit;
              }
              manualCostEdited = false;
            });
            loadMarketRate(rmId, overrideManual: true);
          }

          final currentConvertedUnitRate = _computeConvertedUnitCost(
            ratePerPurchaseUnit: latestRatePerPurchaseUnit,
            purchaseUnit: purchaseUnit,
            recipeUnit: selectedUnit,
            packSize: purchasePackSize,
          );

          return Container(
            padding: EdgeInsets.fromLTRB(18, 14, 18, bottomInset + 22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF2B0D49), Color(0xFF160728)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editIndex == null ? 'ADD INGREDIENT' : 'EDIT INGREDIENT',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (widget.rawMaterials.isNotEmpty) ...[
                    InkWell(
                      onTap: () async {
                        final picked = await _showSearchableRawMaterialSheet(
                          selectedRawMatId,
                        );
                        if (picked != null) {
                          applyRawMaterial(picked);
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selectedRawLabel.isNotEmpty
                                ? AttendanceFlowTheme.magenta
                                : Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              color: Colors.white70,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                selectedRawLabel.isNotEmpty
                                    ? selectedRawLabel
                                    : 'SEARCH & PICK INGREDIENT (A - Z)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selectedRawLabel.isNotEmpty
                                      ? Colors.white
                                      : Colors.white70,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            if (selectedRawMatId.isNotEmpty)
                              GestureDetector(
                                onTap: () => setModalState(() {
                                  selectedRawMatId = '';
                                  latestRatePerPurchaseUnit = null;
                                  latestBillQty = null;
                                  latestBillTotal = null;
                                  latestBillDate = '';
                                  purchaseUnit = '';
                                  purchasePackSize = 0;
                                }),
                                child: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white70,
                                  size: 18,
                                ),
                              )
                            else
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.white70,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                    decoration: _darkInputDeco(
                      'INGREDIENT NAME * (TYPE TO SEARCH)',
                    ),
                    onChanged: (_) => setModalState(() {
                      if (selectedRawMatId.isNotEmpty) {
                        selectedRawMatId = '';
                        latestRatePerPurchaseUnit = null;
                        latestBillQty = null;
                        latestBillTotal = null;
                        latestBillDate = '';
                        purchaseUnit = '';
                        purchasePackSize = 0;
                      }
                    }),
                  ),
                  if (quickSuggestions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 165),
                      decoration: BoxDecoration(
                        color: const Color(0xFF230B38),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AttendanceFlowTheme.magenta.withValues(alpha: 0.45),
                        ),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: quickSuggestions.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                        itemBuilder: (_, idx) {
                          final rm = quickSuggestions[idx];
                          final n = (rm['name'] ?? '').toString().trim().toUpperCase();
                          final u = (rm['unit'] ?? '').toString().trim().toUpperCase();
                          return InkWell(
                            onTap: () => applyRawMaterial(rm),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      n,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ),
                                  if (u.isNotEmpty)
                                    Text(
                                      u,
                                      style: const TextStyle(
                                        color: Color(0xFFF472B6),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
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
                  if (selectedRawMatId.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F0A35),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AttendanceFlowTheme.magenta.withValues(alpha: 0.45),
                        ),
                      ),
                      child: isLoadingRate
                          ? const Row(
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFF472B6),
                                  ),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'FETCHING LATEST MARKET BILL RATE...',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              latestRatePerPurchaseUnit != null
                                  ? 'LATEST BILL (${latestBillDate.isNotEmpty ? latestBillDate : "RECENT"}): '
                                      '${_fmtNum(latestBillQty ?? 0)} ${purchaseUnit.toUpperCase()} = '
                                      '₹${_fmtNum(latestBillTotal ?? 0)} '
                                      '(₹${latestRatePerPurchaseUnit!.toStringAsFixed(2)}/${purchaseUnit.toUpperCase()})'
                                  : 'NO RECENT BILL RATE FOUND — ENTER COST MANUALLY',
                              style: TextStyle(
                                color: latestRatePerPurchaseUnit != null
                                    ? const Color(0xFFF9A8D4)
                                    : Colors.white70,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Single Row: Quantity + Unit + Cost
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                          decoration: _darkInputDeco('QTY *'),
                          onChanged: (_) => setModalState(() {
                            manualCostEdited = false;
                            recalculateAutoCost();
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: selectedUnit,
                          dropdownColor: const Color(0xFF230B38),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                          decoration: _darkInputDeco('UNIT *'),
                          items: _ingredientUnits
                              .map(
                                (u) => DropdownMenuItem(
                                  value: u,
                                  child: Text(
                                    u.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setModalState(() {
                            selectedUnit = v ?? 'g';
                            manualCostEdited = false;
                            recalculateAutoCost();
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                          decoration: _darkInputDeco('COST (₹)'),
                          onChanged: (_) => setModalState(() {
                            manualCostEdited = true;
                            final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                            final tc = double.tryParse(costCtrl.text.trim()) ?? 0;
                            computedUnitCost = q > 0 ? (tc / q) : 0;
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (currentConvertedUnitRate != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      'AUTO UNIT RATE: ₹${currentConvertedUnitRate.toStringAsFixed(currentConvertedUnitRate < 1 ? 4 : 2)} / ${selectedUnit.toUpperCase()}',
                      style: const TextStyle(
                        color: Color(0xFFDDD6FE),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ] else if (latestRatePerPurchaseUnit != null && purchaseUnit.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      'UNIT CONVERSION ${purchaseUnit.toUpperCase()} → ${selectedUnit.toUpperCase()} NOT DIRECT — CHECK COST',
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Separate Row: Notes
                  TextField(
                    controller: noteCtrl,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: _darkInputDeco('NOTE (OPTIONAL)'),
                  ),
                  const SizedBox(height: 14),
                  GlowingPrimaryButton(
                    label: editIndex == null
                        ? 'ADD INGREDIENT'
                        : 'UPDATE INGREDIENT',
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: () {
                      final n = nameCtrl.text.trim();
                      final q = double.tryParse(qtyCtrl.text.trim());
                      final totalEntered = double.tryParse(costCtrl.text.trim()) ?? 0;
                      if (n.isEmpty || q == null || q <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Enter valid ingredient name and quantity.',
                            ),
                          ),
                        );
                        return;
                      }
                      final uc = q > 0
                          ? double.parse((totalEntered / q).toStringAsFixed(4))
                          : computedUnitCost;
                      final entry = <String, dynamic>{
                        if (selectedRawMatId.isNotEmpty)
                          'rawMaterial': selectedRawMatId,
                        'name': n.toUpperCase(),
                        'quantity': q,
                        'unit': selectedUnit,
                        'unitCost': uc,
                        'totalCost': double.parse(totalEntered.toStringAsFixed(2)),
                        if (noteCtrl.text.trim().isNotEmpty)
                          'notes': noteCtrl.text.trim(),
                      };
                      setState(() {
                        if (editIndex != null) {
                          _ingredients[editIndex] = entry;
                        } else {
                          _ingredients.add(entry);
                        }
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showAddStepDialog() async {
    final titleCtrl = TextEditingController();
    final durationCtrl = TextEditingController(text: '5');
    final instCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF2B0D49), Color(0xFF160728)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Add Process Step',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: titleCtrl,
                      style: const TextStyle(color: Colors.white),
                      decoration: _darkInputDeco('Step Title (e.g. Filling Prep)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: durationCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white),
                      decoration: _darkInputDeco('Min'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instCtrl,
                maxLines: 3,
                style: const TextStyle(color: Colors.white),
                decoration: _darkInputDeco('Step Instructions *'),
              ),
              const SizedBox(height: 14),
              GlowingPrimaryButton(
                label: 'ADD STEP',
                icon: Icons.add_task_rounded,
                onPressed: () {
                  final inst = instCtrl.text.trim();
                  if (inst.isEmpty) return;
                  setState(() {
                    _steps.add({
                      'stepNumber': _steps.length + 1,
                      'title': titleCtrl.text.trim(),
                      'durationMinutes':
                          double.tryParse(durationCtrl.text.trim()) ?? 0,
                      'instruction': inst,
                    });
                  });
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddVideoDialog() async {
    final titleCtrl = TextEditingController();
    final durationCtrl = TextEditingController(text: '01:30');
    final urlCtrl = TextEditingController();
    File? pickedVideo;
    bool uploading = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF2B0D49), Color(0xFF160728)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Add Recipe / SOP Video',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: _darkInputDeco(
                    'Chapter Title * (e.g. 1. Filling Preparation)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(
                            color: AttendanceFlowTheme.pinkGlow,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.video_library_rounded),
                        label: Text(
                          pickedVideo == null
                              ? 'Pick Video File'
                              : pickedVideo!.path.split('/').last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () async {
                          final x = await _picker.pickVideo(
                            source: ImageSource.gallery,
                          );
                          if (x != null) {
                            setModalState(() => pickedVideo = File(x.path));
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 96,
                      child: TextField(
                        controller: durationCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: _darkInputDeco('Duration'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: _darkInputDeco('Or Video URL (Optional)'),
                ),
                const SizedBox(height: 14),
                GlowingPrimaryButton(
                  label: uploading ? 'UPLOADING...' : 'ADD VIDEO CHAPTER',
                  icon: Icons.cloud_upload_rounded,
                  isLoading: uploading,
                  onPressed: () async {
                    final t = titleCtrl.text.trim().isEmpty
                        ? 'Video Chapter ${_videos.length + 1}'
                        : titleCtrl.text.trim();
                    final urlText = urlCtrl.text.trim();
                    if (pickedVideo == null && urlText.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Pick a video file or enter a URL.'),
                        ),
                      );
                      return;
                    }
                    setModalState(() => uploading = true);
                    try {
                      String? uploadedId;
                      String? uploadedUrl;
                      if (pickedVideo != null) {
                        final doc = await ApiService.instance.uploadRecipeVideo(
                          pickedVideo!,
                          title: t,
                          durationLabel: durationCtrl.text.trim(),
                        );
                        uploadedId = _relId(doc);
                        uploadedUrl = doc['url']?.toString();
                      }
                      setState(() {
                        _videos.add({
                          'title': t,
                          if (uploadedId != null && uploadedId.isNotEmpty)
                            'video': uploadedId,
                          'videoUrl': uploadedUrl ?? urlText,
                          'durationLabel': durationCtrl.text.trim(),
                        });
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (e) {
                      setModalState(() => uploading = false);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Colors.redAccent,
                            content: Text('Upload failed: $e'),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prodName = (widget.product['name'] ?? 'Product').toString();
    final catName = widget.product['category'] is Map
        ? (widget.product['category']['name'] ?? '').toString()
        : '';
    final imgUrl = _resolveImageUrl(widget.product);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _hasChanges);
      },
      child: Scaffold(
        backgroundColor: AttendanceFlowTheme.bgTop,
        appBar: AppBar(
          backgroundColor: AttendanceFlowTheme.bgTop,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context, _hasChanges),
          ),
          title: Text(
            'Recipe – $prodName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: AttendanceFlowTheme.pinkGlow,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            tabs: const [
              Tab(text: 'Recipe'),
              Tab(text: 'Costing'),
              Tab(text: 'Video'),
              Tab(text: 'SOP'),
            ],
          ),
        ),
        body: Container(
          decoration: AttendanceFlowTheme.pageGradient,
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(
                    color: AttendanceFlowTheme.pinkGlow,
                  ),
                )
              : Column(
                  children: [
                    // Product + Type Header Strip
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6A118E), Color(0xFFBF066E)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 44,
                              height: 44,
                              color: const Color(0xFF230B38),
                              child: imgUrl.isNotEmpty
                                  ? Image.network(imgUrl, fit: BoxFit.cover)
                                  : const Icon(
                                      Icons.restaurant_menu_rounded,
                                      color: Colors.white70,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  prodName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14.5,
                                  ),
                                ),
                                if (catName.isNotEmpty)
                                  Text(
                                    catName,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.8),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _status == 'approved'
                                  ? const Color(0xFF22C55E)
                                  : Colors.black.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _status == 'approved'
                                  ? 'STANDARD RECIPE'
                                  : (_recipeType == 'standard'
                                      ? 'STANDARD'
                                      : _status.toUpperCase()),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildRecipeTab(),
                          _buildCostingTab(),
                          _buildVideoTab(),
                          _buildSopTab(),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        bottomNavigationBar: _isLockedStandard
            ? null
            : Container(
                color: AttendanceFlowTheme.bgBottom,
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  MediaQuery.of(context).padding.bottom + 12,
                ),
                child: _isApprover
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFF8A98),
                                side: const BorderSide(
                                  color: Color(0xFFFF2E43),
                                  width: 1.4,
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _isSaving
                                  ? null
                                  : () => _reviewRecipe('send_back'),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              label: const Text(
                                'Send Back',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _isSaving
                                  ? null
                                  : () => _reviewRecipe('approve'),
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: const Text(
                                'Approve (Standard)',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.4),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _isSaving
                                  ? null
                                  : () => _saveRecipe(targetStatus: 'draft'),
                              child: const Text(
                                'Save Draft',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: GlowingPrimaryButton(
                              label: _isSaving
                                  ? 'SAVING...'
                                  : 'SAVE & SUBMIT',
                              icon: Icons.send_rounded,
                              isLoading: _isSaving,
                              onPressed: () =>
                                  _saveRecipe(targetStatus: 'pending'),
                            ),
                          ),
                        ],
                      ),
              ),
      ),
    );
  }

  Widget _buildRecipeTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Yield & Timing Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _lavenderCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BATCH YIELD & TIMING',
                  style: TextStyle(
                    color: Color(0xFF6A118E),
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _yieldQtyCtrl,
                        enabled: !_isLockedStandard,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: _lightInputDeco('Yield Qty'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _yieldUnit,
                        decoration: _lightInputDeco('Unit'),
                        items: _yieldUnits
                            .map(
                              (u) => DropdownMenuItem(
                                value: u,
                                child: Text(
                                  u,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _isLockedStandard
                            ? null
                            : (v) => setState(() => _yieldUnit = v ?? 'pcs'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _cookTimeCtrl,
                        enabled: !_isLockedStandard,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: _lightInputDeco('Cook (m)'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Ingredients Table Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _lavenderCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'INGREDIENTS (for ${_yieldQtyCtrl.text.trim()} $_yieldUnit)',
                        style: const TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (!_isLockedStandard)
                      TextButton.icon(
                        onPressed: () => _showAddIngredientDialog(),
                        icon: const Icon(
                          Icons.add_circle_rounded,
                          color: AttendanceFlowTheme.magenta,
                          size: 18,
                        ),
                        label: const Text(
                          'Add Item',
                          style: TextStyle(
                            color: AttendanceFlowTheme.magenta,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const Divider(height: 14, color: Color(0xFFC0A5EE)),
                if (_ingredients.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No ingredients added yet.\nTap "Add Item" to enter Name, Quantity & Unit (g / kg / ml / pcs).',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: const Color(0xFF210A3A).withValues(alpha: 0.65),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else ...[
                  const Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text(
                          'INGREDIENT',
                          style: TextStyle(
                            color: Color(0xFF5B4378),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'QTY / UNIT',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: Color(0xFF5B4378),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      SizedBox(width: 28),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ..._ingredients.asMap().entries.map((entry) {
                    final i = entry.key;
                    final ing = entry.value;
                    final q = _fmtNum(_toDouble(ing['quantity']));
                    final u = (ing['unit'] ?? 'g').toString();
                    return InkWell(
                      onTap: _isLockedStandard
                          ? null
                          : () => _showAddIngredientDialog(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Color(0xFFCBB8EE), width: 0.7),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: Text(
                                (ing['name'] ?? '').toString().toUpperCase(),
                                style: const TextStyle(
                                  color: Color(0xFF210A3A),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                '$q ${u.toUpperCase()}',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  color: Color(0xFF6A118E),
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            if (!_isLockedStandard)
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Color(0xFFBE123C),
                                  size: 18,
                                ),
                                onPressed: () {
                                  setState(() => _ingredients.removeAt(i));
                                },
                              )
                            else
                              const SizedBox(width: 28),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Process (Step by Step)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _lavenderCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'PROCESS (STEP BY STEP)',
                        style: TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (!_isLockedStandard)
                      TextButton.icon(
                        onPressed: _showAddStepDialog,
                        icon: const Icon(
                          Icons.add_circle_rounded,
                          color: AttendanceFlowTheme.magenta,
                          size: 18,
                        ),
                        label: const Text(
                          'Add Step',
                          style: TextStyle(
                            color: AttendanceFlowTheme.magenta,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const Divider(height: 14, color: Color(0xFFC0A5EE)),
                if (_steps.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        'No cooking steps added yet.',
                        style: TextStyle(
                          color: Color(0xFF5B4378),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else
                  ..._steps.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final s = entry.value;
                    final title = (s['title'] ?? '').toString().trim();
                    final inst = (s['instruction'] ?? '').toString().trim();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 12,
                            backgroundColor: AttendanceFlowTheme.magenta,
                            child: Text(
                              '${idx + 1}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title.isNotEmpty)
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      color: Color(0xFF210A3A),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                Text(
                                  inst,
                                  style: const TextStyle(
                                    color: Color(0xFF3E196B),
                                    fontSize: 12.5,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!_isLockedStandard)
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 26,
                                minHeight: 26,
                              ),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: Color(0xFFBE123C),
                              ),
                              onPressed: () =>
                                  setState(() => _steps.removeAt(idx)),
                            ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCostingTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _lavenderCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'COSTING DETAILS (PER UNIT)',
                  style: TextStyle(
                    color: Color(0xFF6A118E),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 12),
                _costRow(
                  'Total Ingredient Cost (Batch)',
                  '₹${_totalIngredientCost.toStringAsFixed(2)}',
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Other Cost (Gas, Power, etc.)',
                        style: TextStyle(
                          color: Color(0xFF3E196B),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _otherCostCtrl,
                        enabled: !_isLockedStandard,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w900,
                        ),
                        decoration: _lightInputDeco('₹'),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20, color: Color(0xFFC0A5EE)),
                _costRow(
                  'Total Cost / Unit',
                  '₹${_totalCostPerUnit.toStringAsFixed(2)}',
                  bold: true,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Selling Price (₹)',
                        style: TextStyle(
                          color: Color(0xFF3E196B),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _sellingPriceCtrl,
                        enabled: !_isLockedStandard,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w900,
                        ),
                        decoration: _lightInputDeco('₹'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _costRow(
                  'Gross Profit / Unit',
                  '₹${_grossProfit.toStringAsFixed(2)}',
                  bold: true,
                  valueColor: _grossProfit >= 0
                      ? const Color(0xFF15803D)
                      : const Color(0xFFBE123C),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _profitPercent >= 0
                        ? const Color(0xFF16A34A).withValues(alpha: 0.14)
                        : const Color(0xFFBE123C).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Profit %',
                        style: TextStyle(
                          color: Color(0xFF210A3A),
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        '${_profitPercent.toStringAsFixed(1)}%',
                        style: TextStyle(
                          color: _profitPercent >= 0
                              ? const Color(0xFF15803D)
                              : const Color(0xFFBE123C),
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_isApprover || _officeRemarksCtrl.text.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: _lavenderCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'OFFICE APPROVAL REMARKS',
                    style: TextStyle(
                      color: Color(0xFF6A118E),
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _officeRemarksCtrl,
                    enabled: _isApprover,
                    maxLines: 3,
                    style: const TextStyle(color: Color(0xFF210A3A)),
                    decoration: _lightInputDeco(
                      'Remarks for chef (e.g. Verified portion & costing)',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _costRow(
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: const Color(0xFF210A3A),
            fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
            fontSize: bold ? 14 : 13,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? const Color(0xFF210A3A),
            fontWeight: FontWeight.w900,
            fontSize: bold ? 15 : 13.5,
          ),
        ),
      ],
    );
  }

  Widget _buildVideoTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_isLockedStandard)
            GlowingPrimaryButton(
              label: 'ADD RECIPE / TRAINING VIDEO',
              icon: Icons.video_call_rounded,
              onPressed: _showAddVideoDialog,
            ),
          const SizedBox(height: 12),
          if (_videos.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: _lavenderCardDecoration(),
              child: const Column(
                children: [
                  Icon(
                    Icons.ondemand_video_rounded,
                    size: 42,
                    color: Color(0xFF6A118E),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'No recipe videos uploaded yet.\nAdd step-by-step preparation & training video chapters.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF3E196B),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            )
          else
            ..._videos.asMap().entries.map((entry) {
              final idx = entry.key;
              final v = entry.value;
              final title = (v['title'] ?? 'Video Chapter').toString();
              final dur = (v['durationLabel'] ?? '').toString();
              final vidObj = v['video'];
              final url = (v['videoUrl'] ??
                      (vidObj is Map ? vidObj['url'] : '') ??
                      '')
                  .toString();

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: _lavenderCardDecoration(),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6A118E), Color(0xFFD90479)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Color(0xFF210A3A),
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                          if (dur.isNotEmpty)
                            Text(
                              'Duration: $dur',
                              style: const TextStyle(
                                color: Color(0xFF5B4378),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if (url.isNotEmpty)
                            Text(
                              url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF6A118E),
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!_isLockedStandard)
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Color(0xFFBE123C),
                        ),
                        onPressed: () => setState(() => _videos.removeAt(idx)),
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildSopTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _lavenderCardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SOP & STANDARDIZATION NOTES',
              style: TextStyle(
                color: Color(0xFF6A118E),
                fontWeight: FontWeight.w900,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _sopCtrl,
              enabled: !_isLockedStandard,
              maxLines: 8,
              style: const TextStyle(
                color: Color(0xFF210A3A),
                fontSize: 13.5,
                height: 1.4,
              ),
              decoration: _lightInputDeco(
                'Enter SOP instructions: temperature, plating, hygiene, shelf-life & portioning standards...',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration _lavenderCardDecoration() => BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFFE6DAFA), Color(0xFFD3C0F2)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFC0A5EE), width: 1.2),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.3),
          blurRadius: 12,
          offset: const Offset(0, 5),
        ),
      ],
    );

InputDecoration _darkInputDeco(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
      filled: true,
      fillColor: const Color(0xFF230B38),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AttendanceFlowTheme.pinkGlow),
      ),
    );

InputDecoration _lightInputDeco(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF5B4378), fontSize: 12.5),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFC0A5EE)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFC0A5EE)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AttendanceFlowTheme.magenta),
      ),
    );
