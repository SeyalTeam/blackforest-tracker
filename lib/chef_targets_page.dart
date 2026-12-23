import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'api_service.dart';
import 'attendance_flow_pages.dart';

class ChefTargetsPage extends StatefulWidget {
  final String mode; // 'stock' | 'kitchen' | 'all'
  final List<String> categoryIds;

  const ChefTargetsPage({
    super.key,
    this.mode = 'all',
    this.categoryIds = const [],
  });

  @override
  State<ChefTargetsPage> createState() => _ChefTargetsPageState();
}

class _ChefTargetsPageState extends State<ChefTargetsPage> {
  bool _isLoading = true;
  String? _error;
  String _planTitle = 'Target';
  String? _startDate;
  String? _endDate;
  int _assignedCategoryCount = 0;
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _items = [];
  String _selectedCategoryId = 'ALL';

  @override
  void initState() {
    super.initState();
    _loadTargets();
  }

  Future<void> _loadTargets() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final res = await ApiService.instance.fetchChefTargets(
        mode: widget.mode,
        categoryIds: widget.categoryIds,
      );
      if (!mounted) return;
      if (res['success'] == false) {
        setState(() {
          _error = 'Unable to load targets. Pull to retry.';
          _isLoading = false;
        });
        return;
      }

      final rawItems = (res['items'] as List<dynamic>?) ?? const [];
      final parsedItems = rawItems
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => ((e['targetQty'] as num?) ?? 0) > 0)
          .toList();

      final rawCats = (res['categories'] as List<dynamic>?) ?? const [];
      final parsedCats = rawCats
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      setState(() {
        _planTitle = (res['planTitle'] ?? 'Target').toString().trim();
        _startDate = res['targetStartDate']?.toString();
        _endDate = res['targetEndDate']?.toString();
        _assignedCategoryCount =
            (res['assignedCategoryCount'] as num?)?.toInt() ??
                widget.categoryIds.length;
        _categories = parsedCats;
        _items = parsedItems;
        if (_selectedCategoryId != 'ALL' &&
            !_categories.any((c) => c['id']?.toString() == _selectedCategoryId)) {
          _selectedCategoryId = 'ALL';
        }
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error loading targets: $e';
        _isLoading = false;
      });
    }
  }

  String _fmtQty(num val) {
    if (val % 1 == 0) {
      return NumberFormat.decimalPattern('en_IN').format(val.toInt());
    }
    return NumberFormat('#,##0.##', 'en_IN').format(val);
  }

  String _fmtDateRange() {
    String fmtOne(String? ymd) {
      if (ymd == null || ymd.isEmpty) return '';
      final parsed = DateTime.tryParse(ymd);
      if (parsed == null) return ymd;
      return DateFormat('dd MMM yyyy').format(parsed);
    }

    final s = fmtOne(_startDate);
    final e = fmtOne(_endDate);
    if (s.isNotEmpty && e.isNotEmpty) return '$s – $e';
    if (s.isNotEmpty) return 'From $s';
    if (e.isNotEmpty) return 'Up to $e';
    return 'Current Target Plan';
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _selectedCategoryId == 'ALL'
        ? _items
        : _items
            .where((x) => x['categoryId']?.toString() == _selectedCategoryId)
            .toList();

    final double totalTarget = visibleItems.fold<double>(
      0,
      (sum, x) => sum + ((x['targetQty'] as num?)?.toDouble() ?? 0),
    );
    final double totalPrepared = visibleItems.fold<double>(
      0,
      (sum, x) => sum + ((x['producedQty'] as num?)?.toDouble() ?? 0),
    );
    final double totalRemaining =
        (totalTarget - totalPrepared) > 0 ? (totalTarget - totalPrepared) : 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'TARGET',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 18,
            letterSpacing: 0.6,
          ),
        ),
        centerTitle: true,
        backgroundColor: AttendanceFlowTheme.bgTop,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Targets',
            onPressed: _loadTargets,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadTargets,
        color: AttendanceFlowTheme.magenta,
        child: _isLoading
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 140),
                  Center(child: CircularProgressIndicator()),
                  SizedBox(height: 14),
                  Center(
                    child: Text(
                      'Loading assigned product targets...',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : _error != null
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 80),
                      Icon(Icons.error_outline_rounded,
                          size: 54, color: Colors.red.shade300),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: ElevatedButton.icon(
                          onPressed: _loadTargets,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AttendanceFlowTheme.bgTop,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildPlanHeaderCard(
                        totalTarget: totalTarget,
                        totalPrepared: totalPrepared,
                        totalRemaining: totalRemaining,
                        productCount: visibleItems.length,
                      ),
                      if (_categories.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              if (_categories.length > 1)
                                _buildCatChip('ALL', 'All (${_items.length})'),
                              ..._categories.map((c) {
                                final cid = (c['id'] ?? '').toString();
                                final cname = (c['name'] ?? '').toString();
                                final catItems = _items
                                    .where((x) =>
                                        x['categoryId']?.toString() == cid)
                                    .toList();
                                final double catTarget = catItems.fold<double>(
                                  0,
                                  (s, x) =>
                                      s +
                                      ((x['targetQty'] as num?)?.toDouble() ??
                                          0),
                                );
                                return _buildCatChip(
                                  _categories.length > 1 ? cid : 'ALL',
                                  '$cname (${catItems.length} • T:${_fmtQty(catTarget)})',
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (visibleItems.isEmpty)
                        _buildEmptyState()
                      else
                        _buildTargetTableCard(visibleItems),
                    ],
                  ),
      ),
    );
  }

  Widget _buildCatChip(String id, String label) {
    final isSelected = _selectedCategoryId == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : const Color(0xFF334155),
          ),
        ),
        selected: isSelected,
        selectedColor: AttendanceFlowTheme.magenta,
        backgroundColor: Colors.white,
        side: BorderSide(
          color: isSelected
              ? AttendanceFlowTheme.magenta
              : const Color(0xFFE2E8F0),
        ),
        onSelected: (_) => setState(() => _selectedCategoryId = id),
      ),
    );
  }

  Widget _buildPlanHeaderCard({
    required double totalTarget,
    required double totalPrepared,
    required double totalRemaining,
    required int productCount,
  }) {
    final pct = totalTarget > 0
        ? ((totalPrepared / totalTarget) * 100).clamp(0.0, 100.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E224F), Color(0xFF6A118E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E224F).withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.track_changes_rounded,
                  color: Color(0xFFFDE047),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _planTitle.isNotEmpty ? _planTitle : 'Active Target Plan',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _fmtDateRange(),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$productCount Items',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _buildMetricPill('TARGET QTY', _fmtQty(totalTarget)),
              const SizedBox(width: 8),
              _buildMetricPill('PREPARED', _fmtQty(totalPrepared)),
              const SizedBox(width: 8),
              _buildMetricPill('REMAINING', _fmtQty(totalRemaining)),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (pct / 100).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: 0.2),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Color(0xFF4ADE80)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${pct.toStringAsFixed(1)}% achieved so far',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricPill(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTargetTableCard(List<Map<String, dynamic>> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: const BoxDecoration(
              color: Color(0xFFF1F5F9),
              borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'PRODUCT',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF475569),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'TARGET',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF475569),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'PREPARED',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF475569),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: items.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
            itemBuilder: (context, idx) {
              final row = items[idx];
              final pName = (row['productName'] ?? '').toString();
              final cName = (row['categoryName'] ?? '').toString();
              final targetQty = (row['targetQty'] as num?) ?? 0;
              final producedQty = (row['producedQty'] as num?) ?? 0;
              final overallProduced = (row['overallProducedQty'] as num?) ?? 0;
              final remaining = (row['remainingQty'] as num?) ?? 0;
              final pct = ((row['progressPercent'] as num?) ?? 0).toDouble();

              final Color statusColor = pct >= 100
                  ? const Color(0xFF16A34A)
                  : pct >= 60
                      ? const Color(0xFF2563EB)
                      : pct > 0
                          ? const Color(0xFFD97706)
                          : const Color(0xFF64748B);

              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pName,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              if (cName.isNotEmpty && cName != '-') ...[
                                const SizedBox(height: 2),
                                Text(
                                  cName,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            _fmtQty(targetQty),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _fmtQty(producedQty),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: statusColor,
                                ),
                              ),
                              Text(
                                remaining > 0
                                    ? 'Bal: ${_fmtQty(remaining)}'
                                    : 'Done ✓',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: remaining > 0
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF16A34A),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (pct / 100).clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFF1F5F9),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(statusColor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${pct.toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: statusColor,
                          ),
                        ),
                        if (overallProduced > producedQty) ...[
                          const SizedBox(width: 8),
                          Text(
                            '• All: ${_fmtQty(overallProduced)}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.track_changes_rounded,
            size: 52,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 12),
          Text(
            _assignedCategoryCount == 0
                ? 'No categories assigned yet'
                : 'No targets set for your assigned categories',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Only products with non-zero targets configured for your assigned categories appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
