import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accountant_printer_settings_page.dart';
import 'api_service.dart';
import 'app_http.dart' as http;

class StockInvoiceHelper {
  static const _storage = FlutterSecureStorage();
  static const _appKey = 'bf_pos_9f8d7e6c5b4a3210';
  static const _appSecret = 'bf_pos_9f8d7e6c5b4a3210';

  static Future<void> openInvoiceActionsSheet(
    BuildContext context, {
    String? invoiceNumber,
    String? initialBillNumber,
    bool lockedOnly = false,
    String? branchId,
    String? branchName,
    DateTime? fromDate,
    DateTime? toDate,
    String qtyBasis = 'confirmed',
  }) async {
    final cleanInv = (invoiceNumber ?? '').trim();
    final cleanBill = (initialBillNumber ?? '').trim();
    final hasInvoice =
        cleanInv.isNotEmpty && cleanInv.toLowerCase() != 'no invoice';
    final cleanBranch = (branchId ?? '').trim();

    if (!hasInvoice && cleanBranch.isEmpty && cleanBill.isEmpty) {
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
        titleLabel: cleanBill.isNotEmpty
            ? 'Invoice $cleanBill'
            : (hasInvoice
                ? 'Invoice $cleanInv'
                : (branchName != null && branchName.trim().isNotEmpty
                    ? '$branchName — Tax Invoice'
                    : 'Stock Order Tax Invoice')),
        queryParams: queryParams,
        initialBillNumber: cleanBill,
        lockedOnly: lockedOnly || cleanBill.isNotEmpty,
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

  static Future<Map<String, dynamic>?> fetchFactorySettings() async {
    try {
      final uri = Uri.parse(
        '${ApiService.baseUrl}/globals/factory-settings?depth=1',
      );
      final headers = await _buildHeaders(json: true);
      final res = await http.get(uri, headers: headers).timeout(
            const Duration(seconds: 15),
          );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<Map<String, dynamic>> fetchInvoiceJson(
    Map<String, String> queryParams, {
    bool finalize = false,
  }) async {
    final finalParams = Map<String, String>.from(queryParams);
    if (finalize) {
      finalParams['finalize'] = 'true';
    }
    final uri = Uri.parse('${ApiService.baseUrl}/reports/stock-order/invoice')
        .replace(queryParameters: finalParams);
    final headers = await _buildHeaders(json: true);
    final results = await Future.wait([
      (finalize
              ? http.post(uri, headers: headers)
              : http.get(uri, headers: headers))
          .timeout(const Duration(seconds: 25)),
      fetchFactorySettings(),
    ]);
    final res = results[0] as dynamic;
    final factory = results[1] as Map<String, dynamic>?;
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
    final data = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    if (factory != null) {
      final factoryCompany = factory['company'] is Map
          ? Map<String, dynamic>.from(factory['company'] as Map)
          : <String, dynamic>{};
      final existingSeller = data['seller'] is Map
          ? Map<String, dynamic>.from(data['seller'] as Map)
          : <String, dynamic>{};

      String pick(dynamic a, dynamic b, [dynamic c]) {
        for (final v in [a, b, c]) {
          final s = (v ?? '').toString().trim();
          if (s.isNotEmpty) return s;
        }
        return '';
      }

      data['seller'] = {
        ...existingSeller,
        'name': pick(factory['name'], factoryCompany['name'], existingSeller['name']),
        'address': pick(
          factory['address'],
          factoryCompany['hqAddress'],
          existingSeller['address'],
        ),
        'gstin': pick(factory['gst'], factoryCompany['gst'], existingSeller['gstin']),
        'phone': pick(factory['phone'], existingSeller['phone']),
        'email': pick(factory['email'], existingSeller['email']),
        'fssaiNumber': pick(
          factory['fssaiNumber'],
          existingSeller['fssaiNumber'],
        ),
      };
    }
    return data;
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

  static Future<void> printPdf(
    List<int> bytes,
    String invoiceNumber,
  ) async {
    final safeName = invoiceNumber.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final pdfBytes = Uint8List.fromList(bytes);
    await Printing.layoutPdf(
      name: '${safeName}_factory_invoice.pdf',
      format: PdfPageFormat.a4,
      dynamicLayout: false,
      onLayout: (_) async => pdfBytes,
    );
  }

  static List<int> _buildThermalInvoiceEscPos(Map<String, dynamic> data) {
    final seller = (data['seller'] as Map?) ?? {};
    final buyer = (data['buyer'] as Map?) ?? {};
    final totals = (data['totals'] as Map?) ?? {};
    final items = (data['items'] as List?) ?? [];
    final invNo = (data['invoiceNumber'] ?? '').toString().trim();

    String fmt(dynamic v) {
      final n = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      return n.toStringAsFixed(2);
    }

    String clean(dynamic v) =>
        (v ?? '').toString().replaceAll(RegExp(r'[^\x20-\x7E]'), ' ').trim();

    final List<int> b = [];
    void line([String text = '']) => b.addAll(utf8.encode('$text\n'));

    // ESC @ (init)
    b.addAll([27, 64]);
    // Center
    b.addAll([27, 97, 1]);
    // Bold on
    b.addAll([27, 69, 1]);
    line(clean(seller['name']).isNotEmpty
        ? clean(seller['name'])
        : 'THE BLACK FOREST');
    b.addAll([27, 69, 0]);
    if (clean(seller['address']).isNotEmpty) line(clean(seller['address']));
    if (clean(seller['phone']).isNotEmpty) line('Ph: ${clean(seller['phone'])}');
    if (clean(seller['gstin']).isNotEmpty) {
      line('GSTIN: ${clean(seller['gstin'])}');
    }
    line('--------------------------------');
    b.addAll([27, 69, 1]);
    line('TAX INVOICE - FACTORY SUPPLY');
    b.addAll([27, 69, 0]);
    if (invNo.isNotEmpty) line('Inv: $invNo');
    line('--------------------------------');

    // Left align
    b.addAll([27, 97, 0]);
    line('To: ${clean(buyer['name'])}');
    if (clean(buyer['gstin']).isNotEmpty) {
      line('Branch GSTIN: ${clean(buyer['gstin'])}');
    }
    line('--------------------------------');
    for (final raw in items) {
      final m = raw as Map;
      final name = clean(m['productName']);
      final qty = m['qty'] ?? 0;
      final rate = fmt(m['discountedUnitPrice']);
      final total = fmt(m['lineTotal']);
      line(name);
      line('  $qty x Rs.$rate = Rs.$total');
    }
    line('--------------------------------');
    line('Taxable : Rs.${fmt(totals['totalTaxableAmount'])}');
    line('GST     : Rs.${fmt(totals['totalGstAmount'])}');
    b.addAll([27, 69, 1]);
    line('TOTAL   : Rs.${fmt(totals['grandTotal'])}');
    b.addAll([27, 69, 0]);
    line('--------------------------------');
    b.addAll([27, 97, 1]);
    line('Thank You!\n\n');
    // Feed 3 lines & partial cut (GS V 66 3)
    b.addAll([27, 100, 3]);
    b.addAll([29, 86, 66, 3]);
    return b;
  }

  static Future<String> printThermalInvoice(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final connType = prefs.getString('printer_connection_type') ?? 'wifi';
    final bytes = _buildThermalInvoiceEscPos(data);

    if (connType == 'bluetooth') {
      final mac = (prefs.getString('bt_printer_mac') ?? '').trim();
      final btName = (prefs.getString('bt_printer_name') ?? mac).trim();
      if (mac.isEmpty) {
        throw Exception(
          'No Bluetooth printer selected. Open Printer Settings to pair and select one.',
        );
      }
      var connected = await PrintBluetoothThermal.connectionStatus;
      if (!connected) {
        connected = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }
      if (!connected) {
        throw Exception(
          'Could not connect to Bluetooth printer ($btName). Ensure it is ON and paired.',
        );
      }
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      if (!ok) {
        throw Exception('Failed to send invoice to Bluetooth printer ($btName).');
      }
      return 'Printed to Bluetooth printer ($btName)';
    }

    final ip = (prefs.getString('printerIp') ??
            prefs.getString('printer_ip') ??
            prefs.getString('accountant_printer_ip') ??
            '')
        .trim();
    if (ip.isEmpty) {
      throw Exception(
        'No Wi-Fi printer IP configured. Open Printer Settings to enter the IP.',
      );
    }
    final socket = await Socket.connect(
      ip,
      9100,
      timeout: const Duration(seconds: 4),
    );
    socket.add(bytes);
    await socket.flush();
    await socket.close();
    return 'Printed to Wi-Fi printer ($ip:9100)';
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
  final String initialBillNumber;
  final bool lockedOnly;

  const _StockOrderInvoiceBottomSheet({
    required this.titleLabel,
    required this.queryParams,
    this.initialBillNumber = '',
    this.lockedOnly = false,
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
  final String _gstMode = 'auto';
  String _selectedBillNumber = '';

  @override
  void initState() {
    super.initState();
    _selectedBillNumber = widget.initialBillNumber;
    _loadInvoice();
  }

  Map<String, String> _buildCurrentParams() {
    final params = Map<String, String>.from(widget.queryParams);
    if (_gstMode != 'auto') {
      params['gstMode'] = _gstMode;
    }
    if (_selectedBillNumber.isNotEmpty) {
      params['billNumber'] = _selectedBillNumber;
    }
    return params;
  }

  Future<void> _loadInvoice() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data =
          await StockInvoiceHelper.fetchInvoiceJson(_buildCurrentParams());
      if (!mounted) return;
      final items = (data['items'] as List?) ?? [];
      final history = (data['history'] as List?) ?? [];
      if (_selectedBillNumber.isEmpty &&
          data['isPreview'] == true &&
          items.isEmpty &&
          history.isNotEmpty) {
        final latestBill =
            ((history.first as Map)['invoiceNumber'] ?? '').toString();
        if (latestBill.isNotEmpty) {
          _selectedBillNumber = latestBill;
          final lockedData = await StockInvoiceHelper.fetchInvoiceJson(
            _buildCurrentParams(),
          );
          if (!mounted) return;
          setState(() {
            _invoiceData = lockedData;
            _loading = false;
          });
          return;
        }
      }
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

  Future<Map<String, dynamic>?> _ensureFinalized() async {
    if (_invoiceData == null) return null;
    if (_invoiceData?['isPreview'] != true) return _invoiceData;
    final items = (_invoiceData?['items'] as List?) ?? [];
    if (items.isEmpty) {
      throw Exception(
        'All confirmed items are already locked into generated invoices.',
      );
    }
    final finalized = await StockInvoiceHelper.fetchInvoiceJson(
      _buildCurrentParams(),
      finalize: true,
    );
    if (mounted) {
      setState(() {
        _invoiceData = finalized;
        _selectedBillNumber =
            (finalized['invoiceNumber'] ?? '').toString();
      });
    }
    return finalized;
  }

  Future<void> _handleGenerateAndLock() async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final finalized = await _ensureFinalized();
      if (!mounted || finalized == null) return;
      final invNo = (finalized['invoiceNumber'] ?? '').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invoice $invNo generated and locked.'),
          backgroundColor: Colors.green[700],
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

  Future<void> _handleViewPdf() async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final finalized = await _ensureFinalized();
      if (finalized == null) return;
      final invNo = (finalized['invoiceNumber'] ?? 'invoice').toString();
      final params = _buildCurrentParams()..['billNumber'] = invNo;
      final bytes = await StockInvoiceHelper.fetchInvoicePdfBytes(params);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _InvoicePdfViewerPage(
            invoiceNumber: invNo,
            pdfBytes: Uint8List.fromList(bytes),
          ),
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

  Future<void> _handleDownload() async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final finalized = await _ensureFinalized();
      if (finalized == null) return;
      final invNo = (finalized['invoiceNumber'] ?? 'invoice').toString();
      final params = _buildCurrentParams()..['billNumber'] = invNo;
      final bytes = await StockInvoiceHelper.fetchInvoicePdfBytes(params);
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

  Future<void> _handlePrintMenu() async {
    if (_busyAction || _invoiceData == null) return;
    final prefs = await SharedPreferences.getInstance();
    final connType = prefs.getString('printer_connection_type') ?? 'wifi';
    final btName = (prefs.getString('bt_printer_name') ?? '').trim();
    final wifiIp = (prefs.getString('printerIp') ??
            prefs.getString('printer_ip') ??
            prefs.getString('accountant_printer_ip') ??
            '')
        .trim();
    final thermalSub = connType == 'bluetooth'
        ? (btName.isNotEmpty
            ? 'Bluetooth: $btName'
            : 'Bluetooth: Not configured')
        : (wifiIp.isNotEmpty
            ? 'Wi-Fi: $wifiIp:9100'
            : 'Wi-Fi IP: Not configured');

    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Select Printer',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: const Text('A4 Printer (System Print)'),
              subtitle: const Text('Choose Wi-Fi / network A4 printer'),
              onTap: () => Navigator.pop(ctx, 'a4'),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_outlined),
              title: const Text('Thermal Receipt Printer'),
              subtitle: Text(thermalSub),
              onTap: () => Navigator.pop(ctx, 'thermal'),
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Printer Settings (Wi-Fi / Bluetooth)'),
              subtitle: const Text('Configure IP or pair Bluetooth printer'),
              onTap: () => Navigator.pop(ctx, 'settings'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || choice == null) return;
    if (choice == 'settings') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const AccountantPrinterSettingsPage(),
        ),
      );
      return;
    }
    if (choice == 'thermal') {
      setState(() => _busyAction = true);
      try {
        final finalized = await _ensureFinalized();
        if (finalized == null) return;
        final msg =
            await StockInvoiceHelper.printThermalInvoice(finalized);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.green[700],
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
      return;
    }
    await _handleShareOrPrint(forPrint: true);
  }

  Future<void> _handleShareOrPrint({required bool forPrint}) async {
    if (_busyAction || _invoiceData == null) return;
    setState(() => _busyAction = true);
    try {
      final finalized = await _ensureFinalized();
      if (finalized == null) return;
      final invNo = (finalized['invoiceNumber'] ?? 'invoice').toString();
      final params = _buildCurrentParams()..['billNumber'] = invNo;
      final bytes = await StockInvoiceHelper.fetchInvoicePdfBytes(params);
      if (forPrint) {
        await StockInvoiceHelper.printPdf(bytes, invNo);
      } else {
        await StockInvoiceHelper.sharePdf(
          bytes,
          invNo,
          subject: 'Factory Tax Invoice $invNo',
        );
      }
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
    final seller = (_invoiceData?['seller'] as Map?) ?? {};
    final buyer = (_invoiceData?['buyer'] as Map?) ?? {};
    final invNo = (_invoiceData?['invoiceNumber'] ?? '').toString();

    final sellerName = (seller['name'] ?? '').toString().trim();
    final sellerAddress = (seller['address'] ?? '').toString().trim();
    final sellerPhone = (seller['phone'] ?? '').toString().trim();
    final sellerEmail = (seller['email'] ?? '').toString().trim();
    final sellerGstin = (seller['gstin'] ?? '').toString().trim();
    final sellerFssai = (seller['fssaiNumber'] ?? '').toString().trim();

    final sellerContactParts = <String>[
      if (sellerPhone.isNotEmpty) 'Ph: $sellerPhone',
      if (sellerEmail.isNotEmpty) 'Email: $sellerEmail',
    ];
    final sellerTaxParts = <String>[
      if (sellerGstin.isNotEmpty) 'GSTIN: $sellerGstin',
      if (sellerFssai.isNotEmpty) 'FSSAI: $sellerFssai',
    ];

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
                    if (sellerName.isNotEmpty ||
                        sellerAddress.isNotEmpty ||
                        sellerContactParts.isNotEmpty ||
                        sellerTaxParts.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'SUPPLIER',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            if (sellerName.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                sellerName.toLowerCase().contains('factory')
                                    ? sellerName
                                    : '$sellerName (Factory)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ],
                            if (sellerAddress.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                sellerAddress,
                                style: const TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            if (sellerContactParts.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                sellerContactParts.join('  |  '),
                                style: const TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                            if (sellerTaxParts.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                sellerTaxParts.join('  |  '),
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'BILL TO / SHIP TO (BRANCH)',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 3),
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
                              if ((buyer['gstin'] ?? '').toString().trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'GSTIN: ${buyer['gstin'].toString().trim()}',
                                    style: const TextStyle(
                                      color: Color(0xFF0F172A),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    if (((_invoiceData?['history'] as List?) ?? []).isNotEmpty) ...[
                      const Text(
                        'INVOICE HISTORY (LOCKED CHALLANS)',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (!widget.lockedOnly)
                              ChoiceChip(
                                label: const Text('New Challan (Unbilled)'),
                                selected: _selectedBillNumber.isEmpty,
                                onSelected: (_) {
                                  if (_selectedBillNumber.isEmpty) return;
                                  setState(() => _selectedBillNumber = '');
                                  _loadInvoice();
                                },
                              ),
                            ...((_invoiceData?['history'] as List?) ?? [])
                                .map((raw) {
                              final h = raw as Map;
                              final bNo = (h['invoiceNumber'] ?? '').toString();
                              final q = h['totalQty'] ?? 0;
                              return Padding(
                                padding: EdgeInsets.only(
                                  left: widget.lockedOnly ? 0 : 6,
                                  right: widget.lockedOnly ? 6 : 0,
                                ),
                                child: ChoiceChip(
                                  label: Text('$bNo ($q qty)'),
                                  selected: _selectedBillNumber == bNo,
                                  onSelected: (_) {
                                    if (_selectedBillNumber == bNo) return;
                                    setState(() => _selectedBillNumber = bNo);
                                    _loadInvoice();
                                  },
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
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
                    if (((_invoiceData?['discountPercentage'] ?? 0) as num) > 0 ||
                        ((totals['totalDiscountAmount'] ?? 0) as num) > 0) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Branch Discount (${_invoiceData?['discountPercentage'] ?? 0}%)',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF15803D),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '- ₹${_fmtMoney(totals['totalDiscountAmount'])}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF15803D),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_invoiceData?['isPreview'] == true && items.isNotEmpty) ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed:
                              _busyAction ? null : _handleGenerateAndLock,
                          icon: const Icon(Icons.lock_outline, size: 18),
                          label: Text(
                            _busyAction ? 'Locking...' : 'Generate & Lock',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: 'View Invoice PDF',
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _busyAction ? null : _handleViewPdf,
                          child: const Icon(Icons.visibility_outlined, size: 22),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Print A4',
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _busyAction ? null : _handlePrintMenu,
                          child: const Icon(Icons.print_outlined, size: 22),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Download PDF',
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 46),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _busyAction ? null : _handleDownload,
                          child: const Icon(Icons.download_rounded, size: 22),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Share PDF',
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 46),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _busyAction
                              ? null
                              : () => _handleShareOrPrint(forPrint: false),
                          child: const Icon(Icons.share_rounded, size: 22),
                        ),
                      ),
                    ),
                  ],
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

class _InvoicePdfViewerPage extends StatelessWidget {
  final String invoiceNumber;
  final Uint8List pdfBytes;

  const _InvoicePdfViewerPage({
    required this.invoiceNumber,
    required this.pdfBytes,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: Text('Invoice $invoiceNumber'),
      ),
      body: PdfPreview(
        build: (_) async => pdfBytes,
        canChangeOrientation: false,
        canChangePageFormat: false,
        allowPrinting: true,
        allowSharing: false,
        pdfFileName: '${invoiceNumber}_factory_invoice.pdf',
      ),
    );
  }
}
