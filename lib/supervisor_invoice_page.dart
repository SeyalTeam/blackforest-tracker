import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'api_service.dart';
import 'app_http.dart' as http;
import 'branch_list.dart';
import 'chat_page.dart';
import 'common_scaffold.dart';
import 'home.dart';
import 'smooth_navigation.dart';
import 'stock_footer.dart';
import 'stock_invoice_helper.dart';
import 'stock_ticket_list.dart';

class SupervisorInvoicePage extends StatefulWidget {
  final String userRole;
  final int stockBadgeCount;
  final int liveBadgeCount;
  final int chatBadgeCount;

  const SupervisorInvoicePage({
    super.key,
    this.userRole = 'supervisor',
    this.stockBadgeCount = 0,
    this.liveBadgeCount = 0,
    this.chatBadgeCount = 0,
  });

  @override
  State<SupervisorInvoicePage> createState() => _SupervisorInvoicePageState();
}

class _SupervisorInvoicePageState extends State<SupervisorInvoicePage>
    with SingleTickerProviderStateMixin {
  static const _storage = FlutterSecureStorage();
  static const _appKey = 'bf_pos_9f8d7e6c5b4a3210';
  static const _appSecret = 'bf_pos_9f8d7e6c5b4a3210';

  late TabController _tabController;
  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _branches = [];
  List<Map<String, dynamic>> _generatedInvoices = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchSummary();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'token');
    return {
      'Accept': 'application/json',
      'x-app-key': _appKey,
      'x-app-secret': _appSecret,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _fetchSummary() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    try {
      final headers = await _headers();
      final uri = Uri.parse(
        '${ApiService.baseUrl}/reports/stock-order/invoice/summary',
      ).replace(queryParameters: {
        'startDate': dateStr,
        'endDate': dateStr,
      });
      final res = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map;
        final bList = ((decoded['branches'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final gList = ((decoded['generatedInvoices'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (!mounted) return;
        setState(() {
          _branches = bList;
          _generatedInvoices = gList;
          _loading = false;
        });
        return;
      }

      if (res.statusCode == 404) {
        await _fetchSummaryFallback(dateStr, headers);
        return;
      }

      throw Exception('Failed to load invoice summary (${res.statusCode})');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _fetchSummaryFallback(
    String dateStr,
    Map<String, String> headers,
  ) async {
    final startIso = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    ).toUtc().toIso8601String();
    final endIso = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      23,
      59,
      59,
    ).toUtc().toIso8601String();

    final ordersUri = Uri.parse('${ApiService.baseUrl}/stock-orders').replace(
      queryParameters: {
        'limit': '500',
        'depth': '1',
        'where[deliveryDate][greater_than_equal]': startIso,
        'where[deliveryDate][less_than_equal]': endIso,
      },
    );
    final ordersRes = await http
        .get(ordersUri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (ordersRes.statusCode != 200) {
      throw Exception('Failed to load stock orders (${ordersRes.statusCode})');
    }
    final ordersJson = jsonDecode(ordersRes.body) as Map;
    final orders = (ordersJson['docs'] as List?) ?? [];

    final Map<String, Map<String, dynamic>> branchMap = {};
    for (final raw in orders) {
      final order = raw as Map;
      final bObj = order['branch'];
      final bId = bObj is Map
          ? (bObj['id'] ?? bObj['_id'] ?? '').toString()
          : (bObj ?? '').toString();
      if (bId.isEmpty) continue;
      final bName =
          bObj is Map ? (bObj['name'] ?? 'Branch').toString() : 'Branch';

      final entry = branchMap.putIfAbsent(
        bId,
        () => {
          'branchId': bId,
          'branchName': bName,
          'orderCount': 0,
          'preparedQty': 0.0,
          'preparedAmount': 0.0,
          'confirmedQty': 0.0,
          'confirmedAmount': 0.0,
          'lockedQty': 0.0,
          'remainingToBillQty': 0.0,
          'generatedInvoiceCount': 0,
        },
      );
      entry['orderCount'] = (entry['orderCount'] as int) + 1;
      final items = (order['items'] as List?) ?? [];
      for (final rawIt in items) {
        final it = rawIt as Map;
        final sQty = ((it['sendingQty'] ?? 0) as num).toDouble();
        final sAmt = ((it['sendingAmount'] ?? 0) as num).toDouble();
        final cQty = ((it['confirmedQty'] ?? 0) as num).toDouble();
        final cAmt = ((it['confirmedAmount'] ?? 0) as num).toDouble();
        entry['preparedQty'] = (entry['preparedQty'] as double) + sQty;
        entry['preparedAmount'] = (entry['preparedAmount'] as double) + sAmt;
        entry['confirmedQty'] = (entry['confirmedQty'] as double) + cQty;
        entry['confirmedAmount'] = (entry['confirmedAmount'] as double) + cAmt;
        entry['remainingToBillQty'] =
            (entry['remainingToBillQty'] as double) + cQty;
      }
    }

    if (!mounted) return;
    setState(() {
      _branches = branchMap.values.toList()
        ..sort((a, b) => (a['branchName'] as String)
            .compareTo(b['branchName'] as String));
      _generatedInvoices = [];
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 7)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
      _fetchSummary();
    }
  }

  String _fmtMoney(dynamic val) {
    final n = val is num ? val.toDouble() : double.tryParse('$val') ?? 0;
    return NumberFormat('#,##0.00', 'en_IN').format(n);
  }

  String _fmtQty(dynamic val) {
    final n = val is num ? val.toDouble() : double.tryParse('$val') ?? 0;
    if (n == n.roundToDouble()) return n.toInt().toString();
    return n.toStringAsFixed(2);
  }

  void _handleStockFooterSelection(StockFooterTab tab) {
    switch (tab) {
      case StockFooterTab.home:
        HomeScreen.activeStockTab = 2;
        Navigator.of(context).popUntil((route) => route.isFirst);
        break;
      case StockFooterTab.live:
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const BranchListPage()),
        );
        break;
      case StockFooterTab.stock:
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const StockTicketListScreen()),
        );
        break;
      case StockFooterTab.review:
      case StockFooterTab.invoice:
        // Already on Invoice page
        break;
      case StockFooterTab.chat:
        Navigator.push(
          context,
          smoothPageRoute(
            ChatPage(
              showKitchenFooter: true,
              onKotTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
              onStockTap: () => Navigator.pop(context),
              stockBadgeCount: widget.stockBadgeCount,
              liveBadgeCount: widget.liveBadgeCount,
              chatBadgeCount: widget.chatBadgeCount,
              footerMode: 'STOCK',
              userRole: widget.userRole,
            ),
          ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingBranches = _branches
        .where((b) => ((b['remainingToBillQty'] ?? 0) as num) > 0)
        .toList();
    final allBranchesToShow =
        pendingBranches.isNotEmpty ? pendingBranches : _branches;

    return CommonScaffold(
      title: 'Invoices',
      actions: [
        IconButton(
          icon: const Icon(Icons.qr_code_scanner),
          tooltip: 'Scan Invoice QR',
          onPressed: _openQrScanner,
        ),
        TextButton.icon(
          onPressed: _pickDate,
          icon: const Icon(Icons.calendar_today, size: 16, color: Colors.white),
          label: Text(
            DateFormat('dd MMM').format(_selectedDate),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _fetchSummary,
        ),
      ],
      body: Column(
        children: [
          Material(
            color: Colors.white,
            elevation: 1,
            child: TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF0F172A),
              unselectedLabelColor: Colors.grey[600],
              indicatorColor: const Color(0xFF0F172A),
              indicatorWeight: 3,
              tabs: [
                Tab(
                  text: 'Going to Generate (${pendingBranches.length})',
                ),
                Tab(
                  text: 'Generated (${_generatedInvoices.length})',
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _error!,
                            style: TextStyle(color: Colors.red[700]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildPendingTab(allBranchesToShow),
                          _buildGeneratedTab(),
                        ],
                      ),
          ),
        ],
      ),
      bottomNavigationBar: StockFooter(
        selectedTab: StockFooterTab.invoice,
        onSelected: _handleStockFooterSelection,
        stockBadgeCount: widget.stockBadgeCount,
        liveBadgeCount: widget.liveBadgeCount,
        chatBadgeCount: widget.chatBadgeCount,
        userRole: widget.userRole,
      ),
    );
  }

  Widget _buildPendingTab(List<Map<String, dynamic>> list) {
    if (list.isEmpty) {
      return const Center(
        child: Text(
          'No confirmed branch orders for this date.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _fetchSummary,
      child: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: list.length,
        itemBuilder: (context, index) {
          final b = list[index];
          final branchId = (b['branchId'] ?? '').toString();
          final branchName = (b['branchName'] ?? 'Branch').toString();
          final orderCount = b['orderCount'] ?? 0;
          final genCount = b['generatedInvoiceCount'] ?? 0;
          final remQty = ((b['remainingToBillQty'] ?? 0) as num).toDouble();
          final hasPending = remQty > 0;

          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasPending
                    ? const Color(0xFFE2E8F0)
                    : const Color(0xFFBBF7D0),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: hasPending
                        ? const Color(0xFF0F172A)
                        : const Color(0xFF14532D),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(13),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.confirmation_number_outlined,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              branchName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$orderCount Orders  •  $genCount Invoices Generated',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: hasPending
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF22C55E),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          hasPending ? 'TO BILL' : 'BILLED',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: _metricBox(
                          'Prepared',
                          '${_fmtQty(b['preparedQty'])} pcs',
                          '₹${_fmtMoney(b['preparedAmount'])}',
                          const Color(0xFF0369A1),
                          const Color(0xFFF0F9FF),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricBox(
                          'Confirmed',
                          '${_fmtQty(b['confirmedQty'])} pcs',
                          '₹${_fmtMoney(b['confirmedAmount'])}',
                          const Color(0xFF15803D),
                          const Color(0xFFF0FDF4),
                        ),
                      ),
                    ],
                  ),
                ),
                _buildTicketTearLine(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hasPending ? 'READY TO BILL' : 'STATUS',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hasPending
                                ? '${_fmtQty(remQty)} pcs pending'
                                : 'All confirmed invoiced',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: hasPending
                                  ? const Color(0xFFB45309)
                                  : const Color(0xFF15803D),
                            ),
                          ),
                        ],
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: hasPending
                              ? const Color(0xFF16A34A)
                              : Colors.grey[400],
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: hasPending
                            ? () async {
                                await StockInvoiceHelper
                                    .openInvoiceActionsSheet(
                                  context,
                                  branchId: branchId,
                                  branchName: branchName,
                                  fromDate: _selectedDate,
                                  toDate: _selectedDate,
                                );
                                if (mounted) _fetchSummary();
                              }
                            : null,
                        icon: const Icon(Icons.receipt_long, size: 17),
                        label: const Text(
                          'Generate Invoice',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTicketTearLine() {
    return SizedBox(
      height: 18,
      child: Row(
        children: [
          Container(
            width: 9,
            height: 18,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(9),
              ),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final dashCount = (constraints.maxWidth / 9).floor();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    dashCount,
                    (_) => Container(
                      width: 5,
                      height: 1.2,
                      color: const Color(0xFFCBD5E1),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            width: 9,
            height: 18,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(9),
              ),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox(
    String title,
    String qtyText,
    String amtText,
    Color textColor,
    Color bgColor,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$qtyText  •  $amtText',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeneratedTab() {
    if (_generatedInvoices.isEmpty) {
      return const Center(
        child: Text(
          'No invoices generated for this date yet.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _fetchSummary,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _generatedInvoices.length,
        itemBuilder: (context, index) {
          final inv = _generatedInvoices[index];
          final invNo = (inv['invoiceNumber'] ?? '').toString();
          final branchId = (inv['branchId'] ?? '').toString();
          final branchName = (inv['branchName'] ?? 'Branch').toString();
          final genAtRaw = (inv['generatedAt'] ?? '').toString();
          final dt = DateTime.tryParse(genAtRaw)?.toLocal();
          final timeStr =
              dt != null ? DateFormat('dd MMM, hh:mm a').format(dt) : '';
          final genBy = (inv['generatedByName'] ?? '').toString();

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.verified_outlined,
                  color: Color(0xFF15803D),
                ),
              ),
              title: Row(
                children: [
                  Text(
                    invNo,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      branchName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey[700],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${_fmtQty(inv['totalQty'])} pcs • ₹${_fmtMoney(inv['grandTotal'])}'
                  '${timeStr.isNotEmpty ? ' • $timeStr' : ''}'
                  '${genBy.isNotEmpty ? ' ($genBy)' : ''}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await StockInvoiceHelper.openInvoiceActionsSheet(
                  context,
                  initialBillNumber: invNo,
                  lockedOnly: true,
                  branchId: branchId,
                  branchName: branchName,
                  fromDate: _selectedDate,
                  toDate: _selectedDate,
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _openQrScanner() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const _InvoiceQrScannerPage(),
      ),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;

    String billNo = scanned.trim();
    final parsedUri = Uri.tryParse(billNo);
    if (parsedUri != null && parsedUri.queryParameters['bill'] != null) {
      billNo = parsedUri.queryParameters['bill']!.trim();
    }

    if (billNo.isEmpty) return;
    await _verifyAndShowQrResult(billNo);
  }

  Future<void> _verifyAndShowQrResult(String billNo) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final headers = await _headers();
      final uri = Uri.parse(
        '${ApiService.baseUrl}/reports/stock-order/invoice/verify',
      ).replace(queryParameters: {'bill': billNo, 'format': 'json'});
      final res = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      Navigator.pop(context);

      final decoded = jsonDecode(res.body) as Map;
      final found = decoded['found'] == true;
      final verified = decoded['verified'] == true;
      final branchName = (decoded['branchName'] ?? 'Branch').toString();
      final branchId = (decoded['branchId'] ?? '').toString();
      final totalQty = decoded['totalQty'] ?? 0;
      final grandTotal = decoded['grandTotal'] ?? 0;
      final steps = (decoded['steps'] as Map?) ?? {};

      Widget stepRow(String title, Map? s) {
        final ok = s?['ok'] == true;
        final by = (s?['by'] ?? '').toString().trim();
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    if (by.isNotEmpty)
                      Text(
                        'By: $by',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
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
                  color: ok
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  ok ? '✓ Verified' : '✕ Pending',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: ok
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB91C1C),
                  ),
                ),
              ),
            ],
          ),
        );
      }

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          contentPadding: const EdgeInsets.all(20),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                verified ? Icons.verified_rounded : Icons.cancel_rounded,
                size: 56,
                color: verified
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFDC2626),
              ),
              const SizedBox(height: 10),
              Text(
                verified ? 'VERIFIED INVOICE' : 'NOT VERIFIED',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: verified
                      ? const Color(0xFF15803D)
                      : const Color(0xFFB91C1C),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                !found
                    ? (decoded['message'] ?? 'Invoice not found').toString()
                    : (verified
                        ? 'All 3-step verifications completed'
                        : '3-step verification is incomplete'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
              ),
              if (found) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$billNo  •  $branchName',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_fmtQty(totalQty)} pcs  •  ₹${_fmtMoney(grandTotal)}',
                        style: const TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                stepRow('1. Supervisor', steps['supervisor'] as Map?),
                stepRow('2. Watcher', steps['watcher'] as Map?),
                stepRow('3. Manager', steps['manager'] as Map?),
              ],
            ],
          ),
          actions: [
            if (found)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  StockInvoiceHelper.openInvoiceActionsSheet(
                    context,
                    initialBillNumber: billNo,
                    lockedOnly: true,
                    branchId: branchId,
                    branchName: branchName,
                    fromDate: _selectedDate,
                    toDate: _selectedDate,
                  );
                },
                child: const Text('View Invoice'),
              ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Verification check failed: $e'),
          backgroundColor: Colors.red[700],
        ),
      );
    }
  }
}

class _InvoiceQrScannerPage extends StatefulWidget {
  const _InvoiceQrScannerPage();

  @override
  State<_InvoiceQrScannerPage> createState() => _InvoiceQrScannerPageState();
}

class _InvoiceQrScannerPageState extends State<_InvoiceQrScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Text('Scan Invoice QR'),
      ),
      body: Stack(
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, raw.trim());
                  return;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.greenAccent, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const Positioned(
            bottom: 36,
            left: 24,
            right: 24,
            child: Text(
              'Point camera at the invoice QR code to verify',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                backgroundColor: Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
