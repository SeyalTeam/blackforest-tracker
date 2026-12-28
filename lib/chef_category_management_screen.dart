import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api_service.dart';

enum ChefCategoryMode { kitchen, stock }

class ChefCategoryManagementScreen extends StatefulWidget {
  final ChefCategoryMode mode;
  final String? kitchenId;
  final String? kitchenName;

  const ChefCategoryManagementScreen({
    super.key,
    required this.mode,
    this.kitchenId,
    this.kitchenName,
  });

  @override
  State<ChefCategoryManagementScreen> createState() =>
      _ChefCategoryManagementScreenState();
}

class _ChefCategoryManagementScreenState
    extends State<ChefCategoryManagementScreen> {
  static const _storage = FlutterSecureStorage();

  bool _isLoading = true;
  bool _isSaving = false;
  String _errorMessage = '';

  String _userId = '';
  String _activeBranchId = '';
  String _activeBranchName = '';
  String _activeCompanyId = '';
  String _activeCompanyName = '';
  String _activeKitchenId = '';
  String _activeKitchenName = '';
  List<Map<String, dynamic>> _branchKitchens = [];

  List<Map<String, dynamic>> _allCategories = [];
  Set<String> _selectedCategoryIds = {};
  Map<String, List<String>> _categoryToOtherChefsMap = {};

  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      _userId = (await _storage.read(key: 'userId')) ??
          (await _storage.read(key: 'user_id')) ??
          '';

      if (widget.mode == ChefCategoryMode.kitchen) {
        await _loadKitchenModeData();
      } else {
        await _loadStockModeData();
      }
    } catch (e) {
      debugPrint('Error loading category management data: $e');
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadKitchenModeData() async {
    // 1. Resolve active attendance branch first, then live user profile, then storage fallback
    String bId = '';
    String kId = widget.kitchenId?.trim() ?? '';
    String kName = widget.kitchenName?.trim() ?? '';

    final storedBranchId = (await _storage.read(key: 'userBranchId'))?.trim() ?? '';
    if (kId.isEmpty) {
      kId = (await _storage.read(key: 'userKitchenId'))?.trim() ?? '';
    }
    if (kName.isEmpty) {
      kName = (await _storage.read(key: 'userKitchenName'))?.trim() ?? '';
    }

    try {
      final attDoc = await ApiService.instance.fetchTodayAttendanceDoc(
        userId: _userId.isNotEmpty ? _userId : null,
      );
      final attBranchId = _extractId(attDoc?['loginBranch']);
      if (attBranchId.isNotEmpty) {
        bId = attBranchId;
      }
    } catch (e) {
      debugPrint('Failed to resolve attendance branch in kitchen mode: $e');
    }

    try {
      final profile = await ApiService.instance.fetchUserProfile();
      if (_userId.isEmpty) {
        _userId = (profile['id'] ?? profile['_id'])?.toString() ?? '';
        if (_userId.isNotEmpty) {
          await _storage.write(key: 'userId', value: _userId);
        }
      }
      if (bId.isEmpty) {
        final bObj = profile['lastLoginBranch'] ?? profile['branch'];
        bId = (bObj is Map ? (bObj['id'] ?? bObj['_id']) : bObj)?.toString().trim() ?? '';
        if (bId.isEmpty && profile['kitchenBranches'] is List && (profile['kitchenBranches'] as List).isNotEmpty) {
          final firstKb = (profile['kitchenBranches'] as List).first;
          bId = (firstKb is Map ? (firstKb['id'] ?? firstKb['_id']) : firstKb)?.toString().trim() ?? '';
        }
      }
      if (bId.isNotEmpty && storedBranchId.isNotEmpty && bId != storedBranchId) {
        // Branch changed (e.g. moved from Vseyal to KMC): discard stale cached kitchen
        kId = '';
        kName = '';
        await _storage.write(key: 'userBranchId', value: bId);
        await _storage.delete(key: 'userKitchenId');
        await _storage.delete(key: 'userKitchenName');
      }
      if (kId.isEmpty) {
        final kitchenObj = profile['kitchen'];
        if (kitchenObj is List && kitchenObj.isNotEmpty) {
          final firstK = kitchenObj.first;
          if (firstK is Map) {
            kId = (firstK['id'] ?? firstK['_id'])?.toString() ?? '';
            if (kName.isEmpty && firstK['name'] != null) {
              kName = firstK['name'].toString();
            }
          } else if (firstK is String) {
            kId = firstK;
          }
        } else if (kitchenObj is Map) {
          kId = (kitchenObj['id'] ?? kitchenObj['_id'])?.toString() ?? '';
          if (kName.isEmpty && kitchenObj['name'] != null) {
            kName = kitchenObj['name'].toString();
          }
        } else if (kitchenObj is String) {
          kId = kitchenObj;
        }
      }
    } catch (e) {
      debugPrint('Failed to resolve profile in kitchen mode: $e');
    }

    if (bId.isEmpty) {
      bId = storedBranchId;
    }

    _activeBranchId = bId;

    // 2. Fetch available kitchens for the active branch so the chef can select/switch kitchen
    List<Map<String, dynamic>> branchKitchens = [];
    try {
      final allKitchens = await ApiService.instance.fetchKitchens();
      for (final k in allKitchens) {
        if (k is! Map) continue;
        final mapK = Map<String, dynamic>.from(k);
        if (_activeBranchId.isEmpty) {
          branchKitchens.add(mapK);
        } else {
          final kBranches = (mapK['branches'] as List?) ?? [];
          final matchesBranch = kBranches.any((b) {
            final id = (b is Map ? (b['id'] ?? b['_id']) : b)?.toString().trim() ?? '';
            return id == _activeBranchId;
          });
          if (matchesBranch) {
            branchKitchens.add(mapK);
          }
        }
      }
    } catch (e) {
      debugPrint('Failed to fetch kitchens for branch $_activeBranchId: $e');
    }

    _branchKitchens = branchKitchens;

    // Validate current kitchen against branch kitchens; auto-select if only 1 kitchen exists
    if (_branchKitchens.isNotEmpty) {
      final matching = _branchKitchens.where((k) {
        final id = (k['id'] ?? k['_id'])?.toString().trim() ?? '';
        return id == kId;
      }).toList();

      if (matching.isNotEmpty) {
        kName = (matching.first['name'] ?? kName).toString();
      } else if (_branchKitchens.length == 1) {
        kId = (_branchKitchens.first['id'] ?? _branchKitchens.first['_id'])?.toString().trim() ?? '';
        kName = (_branchKitchens.first['name'] ?? '').toString();
      } else {
        kId = '';
        kName = '';
      }
    }

    _activeKitchenId = kId;
    _activeKitchenName = kName;

    if (_activeKitchenId.isEmpty) {
      if (_branchKitchens.isEmpty) {
        if (mounted) {
          setState(() {
            _errorMessage =
                'No kitchen is configured for this branch. Please contact an administrator.';
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _allCategories = [];
            _selectedCategoryIds = {};
            _categoryToOtherChefsMap = {};
            _isLoading = false;
          });
        }
      }
      return;
    }

    await _loadCategoriesForActiveKitchen();
  }

  Future<void> _selectKitchen(String kitchenId, String kitchenName) async {
    if (kitchenId == _activeKitchenId) return;
    setState(() {
      _activeKitchenId = kitchenId;
      _activeKitchenName = kitchenName;
      _selectedCategoryIds = {};
      _isLoading = true;
      _errorMessage = '';
    });
    try {
      await _loadCategoriesForActiveKitchen();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadCategoriesForActiveKitchen() async {
    String kName = _activeKitchenName;

    // 2. Fetch Kitchen Details to get its assigned categories
    final kitchenDetails =
        await ApiService.instance.fetchKitchenDetails(_activeKitchenId);
    if (kName.isEmpty && kitchenDetails['name'] != null) {
      kName = kitchenDetails['name'].toString();
      _activeKitchenName = kName;
    }

    final rawKitchenCats = (kitchenDetails['categories'] as List?) ?? [];
    List<Map<String, dynamic>> resolvedCats = [];

    // Check if categories are populated objects or just IDs
    bool needsFullFetch = rawKitchenCats.any((c) => c is! Map || c['name'] == null);
    if (needsFullFetch) {
      final allCats = await ApiService.instance.fetchCategories(forceRefresh: true);
      final Set<String> kitchenCatIds = rawKitchenCats.map((c) {
        return (c is Map ? (c['id'] ?? c['_id']) : c)?.toString().trim() ?? '';
      }).where((id) => id.isNotEmpty).toSet();

      for (var cat in allCats) {
        final id = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString().trim() ?? '';
        if (kitchenCatIds.contains(id) && cat is Map) {
          resolvedCats.add(Map<String, dynamic>.from(cat));
        }
      }
    } else {
      for (var c in rawKitchenCats) {
        if (c is Map) {
          resolvedCats.add(Map<String, dynamic>.from(c));
        }
      }
    }

    // 3. Load Current Chef's Kitchen Category Selections
    final rawSaved = await _storage.read(key: 'userKitchenCategoryIds');
    final Set<String> savedSelected = rawSaved != null && rawSaved.isNotEmpty
        ? rawSaved.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet()
        : {};

    // 4. Fetch All Chefs to map who else in the SAME kitchen handles these categories
    final allChefs = await ApiService.instance.fetchChefs();
    final Map<String, List<String>> otherChefsMap = {};

    for (var cDoc in allChefs) {
      final chefId = (cDoc['id'] ?? cDoc['_id'])?.toString() ?? '';
      if (chefId == _userId) continue;

      final rawChefKitchens = cDoc['kitchen'];
      final List<String> chefKitchenIds = [];
      if (rawChefKitchens is List) {
        for (var k in rawChefKitchens) {
          final kId = (k is Map ? (k['id'] ?? k['_id']) : k)?.toString().trim() ?? '';
          if (kId.isNotEmpty) chefKitchenIds.add(kId);
        }
      } else if (rawChefKitchens is Map) {
        final kId = (rawChefKitchens['id'] ?? rawChefKitchens['_id'])?.toString().trim() ?? '';
        if (kId.isNotEmpty) chefKitchenIds.add(kId);
      } else if (rawChefKitchens != null) {
        final kId = rawChefKitchens.toString().trim();
        if (kId.isNotEmpty) chefKitchenIds.add(kId);
      }
      if (!chefKitchenIds.contains(_activeKitchenId)) continue;

      final chefName = (cDoc['name'] ?? cDoc['username'] ?? 'Chef').toString();
      final cCats = (cDoc['categories'] as List?) ?? [];
      for (var cat in cCats) {
        final catId = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString() ?? '';
        if (catId.isNotEmpty) {
          otherChefsMap.putIfAbsent(catId, () => []).add(chefName);
        }
      }
    }

    // Sort categories: assigned first (mine first, others next), unassigned after
    resolvedCats.sort((a, b) {
      final aId = (a['id'] ?? a['_id'])?.toString() ?? '';
      final bId = (b['id'] ?? b['_id'])?.toString() ?? '';

      final aMine = savedSelected.contains(aId);
      final bMine = savedSelected.contains(bId);

      final aOthers = otherChefsMap[aId]?.isNotEmpty ?? false;
      final bOthers = otherChefsMap[bId]?.isNotEmpty ?? false;

      final aPriority = aMine ? 0 : (aOthers ? 1 : 2);
      final bPriority = bMine ? 0 : (bOthers ? 1 : 2);

      if (aPriority != bPriority) return aPriority.compareTo(bPriority);

      return (a['name']?.toString() ?? '').toLowerCase().compareTo(
          (b['name']?.toString() ?? '').toLowerCase());
    });

    if (mounted) {
      setState(() {
        _allCategories = resolvedCats;
        _selectedCategoryIds = savedSelected;
        _categoryToOtherChefsMap = otherChefsMap;
        _isLoading = false;
      });
    }
  }

  String _extractId(dynamic raw) {
    if (raw == null) return '';
    if (raw is Map) return (raw['id'] ?? raw['_id'] ?? '').toString().trim();
    return raw.toString().trim();
  }

  List<String> _extractCompanyIds(dynamic rawCompany) {
    final ids = <String>[];
    if (rawCompany is List) {
      for (final c in rawCompany) {
        final id = _extractId(c);
        if (id.isNotEmpty) ids.add(id);
      }
    } else if (rawCompany != null) {
      final id = _extractId(rawCompany);
      if (id.isNotEmpty) ids.add(id);
    }
    return ids;
  }

  Future<void> _loadStockModeData() async {
    // 1. Resolve current active/attendance branch & its connected company
    String bId = '';
    String bName = '';
    String cId = '';
    String cName = '';

    // Prefer today's logged attendance branch (loginBranch)
    try {
      final attDoc = await ApiService.instance.fetchTodayAttendanceDoc(
        userId: _userId.isNotEmpty ? _userId : null,
      );
      final loginBranch = attDoc?['loginBranch'];
      final attBranchId = _extractId(loginBranch);
      if (attBranchId.isNotEmpty) {
        bId = attBranchId;
        if (loginBranch is Map) {
          bName = (loginBranch['name'] ?? '').toString();
          final compObj = loginBranch['company'];
          cId = _extractId(compObj);
          if (compObj is Map) {
            cName = (compObj['name'] ?? '').toString();
          }
        }
      }
    } catch (e) {
      debugPrint('Failed to resolve attendance branch in stock mode: $e');
    }

    // Fallback to user profile (lastLoginBranch / branch / company) and local storage
    if (bId.isEmpty || cId.isEmpty) {
      if (bId.isEmpty) {
        bId = (await _storage.read(key: 'userBranchId'))?.trim() ?? '';
        bName = (await _storage.read(key: 'branchName'))?.trim() ?? '';
      }
      try {
        final profile = await ApiService.instance.fetchUserProfile();
        if (_userId.isEmpty) {
          _userId = _extractId(profile);
          if (_userId.isNotEmpty) {
            await _storage.write(key: 'userId', value: _userId);
          }
        }
        if (bId.isEmpty) {
          final bObj = profile['lastLoginBranch'] ?? profile['branch'];
          final profileBranchId = _extractId(bObj);
          if (profileBranchId.isNotEmpty) {
            bId = profileBranchId;
            if (bObj is Map && (bObj['name'] ?? '').toString().isNotEmpty) {
              bName = bObj['name'].toString();
            }
            if (cId.isEmpty && bObj is Map && bObj['company'] != null) {
              cId = _extractId(bObj['company']);
              if (bObj['company'] is Map) {
                cName = (bObj['company']['name'] ?? '').toString();
              }
            }
          }
        }
        if (cId.isEmpty && bId.isEmpty && profile['company'] != null) {
          cId = _extractId(profile['company']);
          if (profile['company'] is Map) {
            cName = (profile['company']['name'] ?? '').toString();
          }
        }
      } catch (e) {
        debugPrint('Failed to resolve profile in stock mode: $e');
      }
    }

    if (bId.isNotEmpty && cId.isEmpty) {
      try {
        final branches =
            await ApiService.instance.fetchBranches(forceRefresh: true);
        for (final rawB in branches) {
          if (rawB is! Map) continue;
          if (_extractId(rawB) == bId) {
            if (bName.isEmpty) {
              bName = (rawB['name'] ?? '').toString();
            }
            final compObj = rawB['company'];
            cId = _extractId(compObj);
            if (compObj is Map) {
              cName = (compObj['name'] ?? '').toString();
            }
            break;
          }
        }
      } catch (e) {
        debugPrint('Failed to resolve company from branch $bId: $e');
      }
    }

    _activeBranchId = bId;
    _activeBranchName = bName;
    _activeCompanyId = cId;
    _activeCompanyName = cName;

    // 2. Fetch Stock Categories (isStock: true) and strictly filter by active branch's company
    final allCats = await ApiService.instance.fetchCategories(
      onlyStock: true,
      forceRefresh: true,
    );

    List<Map<String, dynamic>> resolvedCats = [];
    if (_activeCompanyId.isNotEmpty) {
      for (var cat in allCats) {
        if (cat is! Map) continue;
        final catCompanyIds = _extractCompanyIds(cat['company']);
        if (catCompanyIds.contains(_activeCompanyId)) {
          resolvedCats.add(Map<String, dynamic>.from(cat));
        }
      }
    } else if (_activeBranchId.isEmpty) {
      for (var cat in allCats) {
        if (cat is Map) {
          resolvedCats.add(Map<String, dynamic>.from(cat));
        }
      }
    }

    // 2. Load Current Chef's Stock Category Selections
    final rawSaved = await _storage.read(key: 'userStockCategoryIds');
    final Set<String> savedSelected = rawSaved != null && rawSaved.isNotEmpty
        ? rawSaved.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet()
        : {};

    // 3. Fetch All Chefs to map who handles these stock categories
    final allChefs = await ApiService.instance.fetchChefs();
    final Map<String, List<String>> otherChefsMap = {};

    for (var cDoc in allChefs) {
      final chefId = (cDoc['id'] ?? cDoc['_id'])?.toString() ?? '';
      if (chefId == _userId) continue;
      final chefName = (cDoc['name'] ?? cDoc['username'] ?? 'Chef').toString();
      final sCats = (cDoc['stockCategories'] as List?) ?? [];
      for (var cat in sCats) {
        final catId = (cat is Map ? (cat['id'] ?? cat['_id']) : cat)?.toString() ?? '';
        if (catId.isNotEmpty) {
          otherChefsMap.putIfAbsent(catId, () => []).add(chefName);
        }
      }
    }

    // Sort categories: assigned first (mine first, others next), unassigned after
    resolvedCats.sort((a, b) {
      final aId = (a['id'] ?? a['_id'])?.toString() ?? '';
      final bId = (b['id'] ?? b['_id'])?.toString() ?? '';

      final aMine = savedSelected.contains(aId);
      final bMine = savedSelected.contains(bId);

      final aOthers = otherChefsMap[aId]?.isNotEmpty ?? false;
      final bOthers = otherChefsMap[bId]?.isNotEmpty ?? false;

      final aPriority = aMine ? 0 : (aOthers ? 1 : 2);
      final bPriority = bMine ? 0 : (bOthers ? 1 : 2);

      if (aPriority != bPriority) return aPriority.compareTo(bPriority);

      return (a['name']?.toString() ?? '').toLowerCase().compareTo(
          (b['name']?.toString() ?? '').toLowerCase());
    });

    if (mounted) {
      setState(() {
        _allCategories = resolvedCats;
        _selectedCategoryIds = savedSelected;
        _categoryToOtherChefsMap = otherChefsMap;
        _isLoading = false;
      });
    }
  }

  Future<void> _saveAssignments() async {
    if (_userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error: User session not found. Please log in again.')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final selectedList = _selectedCategoryIds.toList();

      if (widget.mode == ChefCategoryMode.kitchen) {
        if (_activeKitchenId.isEmpty) {
          throw Exception('No kitchen ID found for KOT assignments');
        }

        await ApiService.instance.updateUserCategories(
          userId: _userId,
          kitchenId: _activeKitchenId,
          categoryIds: selectedList,
        );

        await _storage.write(key: 'userKitchenId', value: _activeKitchenId);
        await _storage.write(key: 'userKitchenName', value: _activeKitchenName);
        await _storage.write(key: 'userKitchenCategoryIds', value: selectedList.join(','));

        // Resolve names for profile & headers
        final selectedNames = _allCategories
            .where((cat) => selectedList.contains((cat['id'] ?? cat['_id'])?.toString()))
            .map((cat) => (cat['name'] ?? '').toString())
            .where((name) => name.isNotEmpty)
            .toList();

        await _storage.write(key: 'userKitchenCategoryNames', value: selectedNames.join(','));
        await _storage.write(key: 'userKitchenOnlyCategoryNames', value: selectedNames.join(','));
      } else {
        await ApiService.instance.updateUserStockCategories(
          userId: _userId,
          stockCategoryIds: selectedList,
        );

        await _storage.write(key: 'userStockCategoryIds', value: selectedList.join(','));

        final selectedNames = _allCategories
            .where((cat) => selectedList.contains((cat['id'] ?? cat['_id'])?.toString()))
            .map((cat) => (cat['name'] ?? '').toString())
            .where((name) => name.isNotEmpty)
            .toList();

        await _storage.write(key: 'userStockCategoryNames', value: selectedNames.join(','));
        await _storage.write(key: 'userStockOnlyCategoryNames', value: selectedNames.join(','));
      }

      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.mode == ChefCategoryMode.kitchen
                  ? 'KOT categories updated successfully!'
                  : 'Stock order categories updated successfully!',
            ),
            backgroundColor: Colors.green.shade700,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      debugPrint('Failed to save category assignments: $e');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save categories: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedCategoryIds.length == _allCategories.length) {
        _selectedCategoryIds.clear();
      } else {
        _selectedCategoryIds = _allCategories
            .map((c) => (c['id'] ?? c['_id'])?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isKitchen = widget.mode == ChefCategoryMode.kitchen;
    final primaryColor = isKitchen ? Colors.indigo : Colors.teal;

    final filteredCategories = _allCategories.where((cat) {
      if (_searchQuery.isEmpty) return true;
      final name = (cat['name']?.toString() ?? '').toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();

    // Group categories: assigned first (yours first, others next), unassigned after
    final assignedCategories = filteredCategories.where((cat) {
      final catId = (cat['id'] ?? cat['_id'])?.toString() ?? '';
      final isSelected = _selectedCategoryIds.contains(catId);
      final otherChefs = _categoryToOtherChefsMap[catId] ?? [];
      return isSelected || otherChefs.isNotEmpty;
    }).toList();

    final unassignedCategories = filteredCategories.where((cat) {
      final catId = (cat['id'] ?? cat['_id'])?.toString() ?? '';
      final isSelected = _selectedCategoryIds.contains(catId);
      final otherChefs = _categoryToOtherChefsMap[catId] ?? [];
      return !isSelected && otherChefs.isEmpty;
    }).toList();

    assignedCategories.sort((a, b) {
      final aId = (a['id'] ?? a['_id'])?.toString() ?? '';
      final bId = (b['id'] ?? b['_id'])?.toString() ?? '';
      final aMine = _selectedCategoryIds.contains(aId);
      final bMine = _selectedCategoryIds.contains(bId);
      if (aMine != bMine) return aMine ? -1 : 1;
      return (a['name']?.toString() ?? '').toLowerCase().compareTo(
          (b['name']?.toString() ?? '').toLowerCase());
    });

    unassignedCategories.sort((a, b) {
      return (a['name']?.toString() ?? '').toLowerCase().compareTo(
          (b['name']?.toString() ?? '').toLowerCase());
    });

    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: AppBar(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isKitchen ? 'KOT Categories' : 'Stock Order Categories',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(
              isKitchen
                  ? (_activeKitchenName.isNotEmpty
                      ? 'Kitchen: $_activeKitchenName'
                      : 'Kitchen Order Management')
                  : (_activeCompanyName.isNotEmpty
                      ? 'Branch: ${_activeBranchName.isNotEmpty ? _activeBranchName : '-'} • $_activeCompanyName'
                      : (_activeBranchName.isNotEmpty
                          ? 'Branch: $_activeBranchName'
                          : 'Stock Fulfillment Categories')),
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withOpacity(0.85),
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          if (!_isLoading && _allCategories.isNotEmpty)
            TextButton.icon(
              onPressed: _toggleSelectAll,
              icon: Icon(
                _selectedCategoryIds.length == _allCategories.length
                    ? Icons.deselect_rounded
                    : Icons.select_all_rounded,
                color: Colors.white,
                size: 18,
              ),
              label: Text(
                _selectedCategoryIds.length == _allCategories.length
                    ? 'Clear'
                    : 'Select All',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage.isNotEmpty
              ? _buildErrorView(primaryColor)
              : Column(
                  children: [
                    if (isKitchen && _branchKitchens.isNotEmpty)
                      _buildKitchenSelector(primaryColor),
                    if (_activeKitchenId.isNotEmpty || !isKitchen) ...[
                      _buildHeaderBanner(primaryColor),
                      _buildSearchBar(),
                    ],
                    Expanded(
                      child: _activeKitchenId.isEmpty && isKitchen
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24.0),
                                child: Text(
                                  'Select your kitchen above to view and choose categories.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.grey.shade700,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            )
                          : filteredCategories.isEmpty
                              ? _buildEmptyState()
                              : ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              children: [
                                if (assignedCategories.isNotEmpty) ...[
                                  _buildSectionHeader(
                                    'Assigned Categories',
                                    assignedCategories.length,
                                    primaryColor,
                                    Icons.check_circle_rounded,
                                  ),
                                  const SizedBox(height: 6),
                                  ...assignedCategories.map((cat) {
                                    final catId =
                                        (cat['id'] ?? cat['_id'])?.toString() ?? '';
                                    final catName =
                                        cat['name']?.toString() ?? 'Category';
                                    final isSelected =
                                        _selectedCategoryIds.contains(catId);
                                    final otherChefs =
                                        _categoryToOtherChefsMap[catId] ?? [];

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8.0),
                                      child: _buildCategoryCard(
                                        catId: catId,
                                        catName: catName,
                                        catData: cat,
                                        isSelected: isSelected,
                                        otherChefs: otherChefs,
                                        primaryColor: primaryColor,
                                      ),
                                    );
                                  }),
                                  const SizedBox(height: 12),
                                ],
                                if (unassignedCategories.isNotEmpty) ...[
                                  _buildSectionHeader(
                                    'Unassigned Categories',
                                    unassignedCategories.length,
                                    Colors.grey.shade700,
                                    Icons.remove_circle_outline_rounded,
                                  ),
                                  const SizedBox(height: 6),
                                  ...unassignedCategories.map((cat) {
                                    final catId =
                                        (cat['id'] ?? cat['_id'])?.toString() ?? '';
                                    final catName =
                                        cat['name']?.toString() ?? 'Category';
                                    final isSelected =
                                        _selectedCategoryIds.contains(catId);
                                    final otherChefs =
                                        _categoryToOtherChefsMap[catId] ?? [];

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8.0),
                                      child: _buildCategoryCard(
                                        catId: catId,
                                        catName: catName,
                                        catData: cat,
                                        isSelected: isSelected,
                                        otherChefs: otherChefs,
                                        primaryColor: primaryColor,
                                      ),
                                    );
                                  }),
                                ],
                              ],
                            ),
                    ),
                    _buildBottomBar(primaryColor),
                  ],
                ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    int count,
    Color color,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              count.toString(),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKitchenSelector(Color primaryColor) {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: DropdownButtonFormField<String>(
        initialValue: _activeKitchenId.isNotEmpty ? _activeKitchenId : null,
        decoration: InputDecoration(
          labelText: 'Select Kitchen',
          prefixIcon: Icon(Icons.kitchen_rounded, color: primaryColor),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        hint: const Text('Choose your kitchen'),
        items: _branchKitchens.map((k) {
          final id = (k['id'] ?? k['_id'])?.toString().trim() ?? '';
          final name = (k['name'] ?? 'Kitchen').toString();
          return DropdownMenuItem<String>(
            value: id,
            child: Text(name, overflow: TextOverflow.ellipsis),
          );
        }).toList(),
        onChanged: (val) {
          if (val == null || val.isEmpty) return;
          final matched = _branchKitchens.firstWhere(
            (k) => ((k['id'] ?? k['_id'])?.toString().trim() ?? '') == val,
            orElse: () => <String, dynamic>{},
          );
          final name = (matched['name'] ?? '').toString();
          _selectKitchen(val, name);
        },
      ),
    );
  }

  Widget _buildHeaderBanner(Color primaryColor) {
    final count = _selectedCategoryIds.length;
    final total = _allCategories.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: primaryColor.withOpacity(0.08),
        border: Border(
          bottom: BorderSide(color: primaryColor.withOpacity(0.15)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  widget.mode == ChefCategoryMode.kitchen
                      ? Icons.restaurant_rounded
                      : Icons.inventory_2_rounded,
                  color: primaryColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.mode == ChefCategoryMode.kitchen
                        ? 'Assigned Kitchen Categories'
                        : (_activeCompanyName.isNotEmpty
                            ? '$_activeCompanyName Stock Categories'
                            : 'Stock Categories'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: primaryColor.withOpacity(0.95),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: primaryColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$count of $total Selected',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: 'Search categories...',
          prefixIcon: const Icon(Icons.search, size: 20, color: Colors.grey),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
          filled: true,
          fillColor: Colors.grey.shade100,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: (val) {
          setState(() => _searchQuery = val.trim());
        },
      ),
    );
  }

  Widget _buildCategoryCard({
    required String catId,
    required String catName,
    required Map<String, dynamic> catData,
    required bool isSelected,
    required List<String> otherChefs,
    required Color primaryColor,
  }) {
    String chefAssignmentText;
    Color chefBadgeBg;
    Color chefBadgeText;
    IconData chefBadgeIcon;

    if (isSelected && otherChefs.isNotEmpty) {
      chefAssignmentText = 'Assigned to You & ${otherChefs.join(", ")}';
      chefBadgeBg = Colors.green.shade50;
      chefBadgeText = Colors.green.shade800;
      chefBadgeIcon = Icons.groups_rounded;
    } else if (isSelected) {
      chefAssignmentText = 'Assigned to You';
      chefBadgeBg = Colors.green.shade50;
      chefBadgeText = Colors.green.shade800;
      chefBadgeIcon = Icons.check_circle_rounded;
    } else if (otherChefs.isNotEmpty) {
      chefAssignmentText = 'Assigned to: ${otherChefs.join(", ")}';
      chefBadgeBg = Colors.orange.shade50;
      chefBadgeText = Colors.orange.shade900;
      chefBadgeIcon = Icons.person_rounded;
    } else {
      chefAssignmentText = 'Unassigned';
      chefBadgeBg = Colors.grey.shade100;
      chefBadgeText = Colors.grey.shade600;
      chefBadgeIcon = Icons.remove_circle_outline_rounded;
    }

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? primaryColor.withOpacity(0.5)
              : Colors.grey.shade200,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      color: isSelected ? primaryColor.withOpacity(0.02) : Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            if (isSelected) {
              _selectedCategoryIds.remove(catId);
            } else {
              _selectedCategoryIds.add(catId);
            }
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              // Checkbox indicator
              Checkbox(
                value: isSelected,
                activeColor: primaryColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedCategoryIds.add(catId);
                    } else {
                      _selectedCategoryIds.remove(catId);
                    }
                  });
                },
              ),
              const SizedBox(width: 8),
              // Category details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      catName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: isSelected ? primaryColor : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Chef handling badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: chefBadgeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(chefBadgeIcon, size: 12, color: chefBadgeText),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              chefAssignmentText,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: chefBadgeText,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              _searchQuery.isNotEmpty
                  ? 'No categories match "$_searchQuery"'
                  : 'No categories available.',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorView(Color primaryColor) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.warning_amber_rounded, size: 64, color: Colors.orange.shade700),
            const SizedBox(height: 16),
            Text(
              'Cannot Load Categories',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              onPressed: _loadData,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(Color primaryColor) {
    final count = _selectedCategoryIds.length;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            offset: const Offset(0, -3),
            blurRadius: 8,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            onPressed: _isSaving ? null : _saveAssignments,
            child: _isSaving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Text(
                    'Save Assignments ($count Selected)',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
