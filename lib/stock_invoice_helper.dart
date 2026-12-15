import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'api_service.dart';
import 'app_http.dart' as http;

class StockInvoiceHelper {
  static const _storage = FlutterSecureStorage();
  static const _appKey = 'bf_pos_9f8d7e6c5b4a3210';
  static const _appSecret = 'bf_pos_9f8d7e6c5b4a3210';

  static Future<void> openInvoiceActionsSheet(
    BuildContext context, {
    String? invoiceNumber,
    String? branchId,
    String? branchName,
    DateTime? fromDate,
    DateTime? toDate,
    String qtyBasis = 'confirmed',
  }) async {
    final cleanInv = (invoiceNumber ?? '').trim();
    final hasInvoice =
        cleanInv.isNotEmpty && cleanInv.toLowerCase() != 'no invoice';
    final cleanBranch = (branchId ?? '').trim();

    if (!hasInvoice && cleanBranch.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a branch or stock order invoice first.'),
        ),
      );
      return;
    }

    final queryParams = <String, String>{
      'qtyBasis': qtyBasis,
    };
    if (hasInvoice) {
      queryParams['invoice'] = cleanInv;
    } else {
      queryParams['branch'] = cleanBranch;
      final dateFmt = DateFormat('yyyy-MM-dd');
      if (fromDate != null) queryParams['startDate'] = dateFmt.format(fromDate);
      if (toDate != null) queryParams['endDate'] = dateFmt.format(toDate);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _StockOrderInvoiceBottomSheet(
        titleLabel: hasInvoice
            ? 'Invoice $cleanInv'
            : (branchName != null && branchName.trim().isNotEmpty
                ? '$branchName — Tax Invoice'
                : 'Stock Order Tax Invoice'),
        queryParams: queryParams,
      ),
    );
  }

  static Future<Map<String, String>> _buildHeaders({bool json = false}) async {
    final token = await _storage.read(key: 'token');
    return {
      'Accept': json ? 'application/json' : 'application/pdf',
      'x-app-key': _appKey,
      'x-app-secret': _appSecret,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<Map<String, dynamic>> fetchInvoiceJson(
    Map<String, String> queryParams,
  ) async {
    final uri = Uri.parse('${ApiService.baseUrl}/reports/stock-order/invoice')
        .replace(queryParameters: queryParams);
    final headers = await _buildHeaders(json: true);
    final res = await http.get(uri, headers: headers).timeout(
          const Duration(seconds: 25),
        );
    if (res.statusCode != 200) {
      String msg = 'Failed to load invoice (${res.statusCode})';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['message'] != null) {
          msg = decoded['message'].toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }
    return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
  }

  static Future<List<int>> fetchInvoicePdfBytes(
    Map<String, String> queryParams,
  ) async {
    final params = Map<String, String>.from(queryParams)..['format'] = 'pdf';
    final uri = Uri.parse('${ApiService.baseUrl}/reports/stock-order/invoice')
        .replace(queryParameters: params);
    final headers = await _buildHeaders(json: false);
    final res = await http.get(uri, headers: headers).timeout(
          const Duration(seconds: 30),
        );
    if (res.statusCode != 200) {
      String msg = 'Failed to download PDF (${res.statusCode})';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['message'] != null) {
          msg = decoded['message'].toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }
    return res.bodyBytes;
  }

  static Future<File> savePdfToDownloads(
    List<int> bytes,
    String invoiceNumber,
  ) async {
    final safeName = invoiceNumber.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName = '${safeName}_factory_invoice.pdf';

    Directory? targetDir;
    if (Platform.isAndroid) {
      final downloadsDir = Directory('/storage/emulated/0/Download');
      if (await downloadsDir.exists()) {
        try {
          final testFile = File('${downloadsDir.path}/$fileName');
          await testFile.writeAsBytes(bytes, flush: true);
          return testFile;
        } catch (_) {
          // Fall back to app documents directory if scoped storage blocks direct Download write
        }
      }
      targetDir = await getExternalStorageDirectory();
    }
    targetDir ??= await getApplicationDocumentsDirectory();
    final file = File('${targetDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> sharePdf(
    List<int> bytes,
    String invoiceNumber, {
    String? subject,
  }) async {
    final safeName = invoiceNumber.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}/${safeName}_factory_invoice.pdf');
    await tempFile.writeAsBytes(bytes, flush: true);

    await Share.shareXFiles(
      [XFile(tempFile.path, mimeType: 'application/pdf')],
      subject: subject ?? 'Factory Tax Invoice $invoiceNumber',
      text: 'Factory Tax Invoice: $invoiceNumber (A4 PDF)',
    );
  }
}

class _StockOrderInvoiceBottomSheet extends StatefulWidget {
  final String titleLabel;
  final Map<String, String> queryParams;

  const _StockOrderInvoiceBottomSheet({
    required this.titleLabel,
    required this.queryParams,
  });

  @override
  State<_StockOrderInvoiceBottomSheet> createState() =>
      _StockOrderInvoiceBottomSheetState();
}

class _StockOrderInvoiceBottomSheetState
    extends State<_StockOrderInvoiceBottomSheet> {
  bool _loading = true;
  bool _busyAction = false;
  String? _error;
  Map<String, dynamic>? _invoiceData;
  String _gstMode = 'auto';

  @override
  void initState() {
    super.initState();
    _loadInvoice();
  }

  Future<void> _loadInvoice() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final params = Map<String, String>.from(widget.queryParams);
      if (_gstMode != 'auto') {
        params['gstMode'] = _gstMode;
      }
      final data = await StockInvoiceHelper.fetchInvoiceJson(params);
      if (!mounted) return;
      setState(() {
        _invoiceData = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _handleDownload() async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final params = Map<String, String>.from(widget.queryParams);
      if (_gstMode != 'auto') params['gstMode'] = _gstMode;
      final bytes = await StockInvoiceHelper.fetchInvoicePdfBytes(params);
      final invNo =
          (_invoiceData?['invoiceNumber'] ?? 'invoice').toString();
      final savedFile =
          await StockInvoiceHelper.savePdfToDownloads(bytes, invNo);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('A4 Invoice PDF saved: ${savedFile.path}'),
          backgroundColor: Colors.green[700],
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red[700],
        ),
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _handleShareOrPrint({required bool forPrint}) async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final params = Map<String, String>.from(widget.queryParams);
      if (_gstMode != 'auto') params['gstMode'] = _gstMode;
      final bytes = await StockInvoiceHelper.fetchInvoicePdfBytes(params);
      final invNo =
          (_invoiceData?['invoiceNumber'] ?? 'invoice').toString();
      await StockInvoiceHelper.sharePdf(
        bytes,
        invNo,
        subject: forPrint
            ? 'Print A4 Tax Invoice $invNo'
            : 'Factory Tax Invoice $invNo',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red[700],
        ),
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  String _fmtMoney(dynamic val) {
    final numVal = val is num ? val.toDouble() : double.tryParse('$val') ?? 0;
    return NumberFormat('#,##0.00', 'en_IN').format(numVal);
  }

  @override
  Widget build(BuildContext context) {
    final totals = (_invoiceData?['totals'] as Map?) ?? {};
    final items = (_invoiceData?['items'] as List?) ?? [];
    final buyer = (_invoiceData?['buyer'] as Map?) ?? {};
    final invNo = (_invoiceData?['invoiceNumber'] ?? '').toString();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Row(
              children: [
                const Icon(Icons.receipt_long, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.titleLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (invNo.isNotEmpty)
                        Text(
                          'A4 Tax Invoice • $invNo',
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(36),
              child: CircularProgressIndicator(),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _error!,
                style: TextStyle(color: Colors.red[700], fontSize: 14),
                textAlign: TextAlign.center,
              ),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (buyer['name'] ?? 'Branch').toString(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              if ((buyer['address'] ?? '').toString().isNotEmpty)
                                Text(
                                  buyer['address'].toString(),
                                  style: TextStyle(
                                    color: Colors.grey[700],
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        DropdownButton<String>(
                          value: _gstMode,
                          items: const [
                            DropdownMenuItem(
                              value: 'auto',
                              child: Text('Branch Default GST'),
                            ),
                            DropdownMenuItem(
                              value: 'inclusive',
                              child: Text('Inclusive GST'),
                            ),
                            DropdownMenuItem(
                              value: 'exclusive',
                              child: Text('Exclusive (+ GST)'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            setState(() => _gstMode = val);
                            _loadInvoice();
                          },
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Text(
                      'Items (${items.length}) • Total Qty: ${totals['totalQty'] ?? 0}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...items.take(15).map((item) {
                      final m = item as Map;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                (m['productName'] ?? 'Item').toString(),
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              '${m['qty']} × ₹${_fmtMoney(m['discountedUnitPrice'])}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[700],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '₹${_fmtMoney(m['lineTotal'])}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    if (items.length > 15)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '+ ${items.length - 15} more items in A4 PDF...',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Taxable Amount',
                            style: TextStyle(fontSize: 13)),
                        Text('₹${_fmtMoney(totals['totalTaxableAmount'])}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total GST', style: TextStyle(fontSize: 13)),
                        Text('₹${_fmtMoney(totals['totalGstAmount'])}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Grand Total',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '₹${_fmtMoney(totals['grandTotal'])}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (!_loading && _error == null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busyAction
                            ? null
                            : () => _handleShareOrPrint(forPrint: true),
                        icon: const Icon(Icons.print_outlined, size: 18),
                        label: const Text('Print A4'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _busyAction ? null : _handleDownload,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Download'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _busyAction
                            ? null
                            : () => _handleShareOrPrint(forPrint: false),
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
