import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'app_http.dart' as http;
import 'common_scaffold.dart';

class ChefQrPrintingPage extends StatefulWidget {
  final List<String> categoryIds;

  const ChefQrPrintingPage({
    super.key,
    required this.categoryIds,
  });

  @override
  State<ChefQrPrintingPage> createState() => _ChefQrPrintingPageState();
}

class _ChefQrPrintingPageState extends State<ChefQrPrintingPage> {
  static const _storage = FlutterSecureStorage();
  static const _appKey = 'bf_pos_9f8d7e6c5b4a3210';
  static const _appSecret = 'bf_pos_9f8d7e6c5b4a3210';

  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  bool _printing = false;
  String? _error;

  List<Map<String, dynamic>> _preparedItems = [];
  List<Map<String, dynamic>> _allCatalogItems = [];
  List<Map<String, String>> _categories = [];
  String _selectedCategoryId = 'ALL';
  bool _showAllProducts = false;

  String? _btMac;
  String? _btName;
  String _connType = 'bluetooth'; // 'bluetooth' or 'wifi'
  String _wifiIp = '';
  int _wifiPort = 9100;
  String _printerProtocol = 'tspl'; // 'tspl' (label) or 'escpos' (receipt)
  String _labelSize = '3up_35x22'; // '3up_35x22', '50x30', '50x25', '40x25', '38x25'
  String _labelStyle = 'barcode'; // 'barcode' (Blackforest sticker) or 'qr'

  @override
  void initState() {
    super.initState();
    _loadPrinterPrefs();
    _fetchPreparedItems();
  }

  Future<void> _loadPrinterPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final defaultConn = prefs.getString('printer_connection_type');
    final defaultWifiIp = (prefs.getString('printerIp') ??
            prefs.getString('printer_ip') ??
            prefs.getString('accountant_printer_ip') ??
            prefs.getString('wifi_printer_ip') ??
            '')
        .trim();
    final savedBtMac =
        prefs.getString('label_bt_mac') ?? prefs.getString('bt_printer_mac');
    final savedBtName =
        prefs.getString('label_bt_name') ?? prefs.getString('bt_printer_name');
    final savedConn = prefs.getString('label_conn_type') ??
        defaultConn ??
        (defaultWifiIp.isNotEmpty ? 'wifi' : 'bluetooth');

    setState(() {
      _btMac = savedBtMac;
      _btName = savedBtName;
      _connType = savedConn;
      _wifiIp = (prefs.getString('label_wifi_ip') ?? defaultWifiIp).trim();
      _wifiPort = prefs.getInt('label_wifi_port') ?? 9100;
      _printerProtocol = prefs.getString('label_protocol') ?? 'tspl';
      _labelSize = prefs.getString('label_size') ?? '3up_35x22';
      _labelStyle = prefs.getString('label_style') ?? 'barcode';
    });
  }

  String _extractId(dynamic raw) {
    if (raw == null) return '';
    if (raw is Map) return (raw['id'] ?? raw['_id'] ?? '').toString();
    return raw.toString();
  }

  Future<void> _fetchPreparedItems() async {
    final allowedCats =
        widget.categoryIds.where((e) => e.trim().isNotEmpty).toSet();
    if (allowedCats.isEmpty) {
      setState(() {
        _preparedItems = [];
        _allCatalogItems = [];
        _categories = [];
        _selectedCategoryId = 'ALL';
        _loading = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _storage.read(key: 'token');
      final headers = {
        'Accept': 'application/json',
        'x-app-key': _appKey,
        'x-app-secret': _appSecret,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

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
          'depth': '2',
          'where[deliveryDate][greater_than_equal]': startIso,
          'where[deliveryDate][less_than_equal]': endIso,
        },
      );

      final productsUri = Uri.parse('${ApiService.baseUrl}/products').replace(
        queryParameters: {
          'limit': '1000',
          'depth': '1',
        },
      );

      final responses = await Future.wait([
        http.get(ordersUri, headers: headers).timeout(const Duration(seconds: 25)),
        http.get(productsUri, headers: headers).timeout(const Duration(seconds: 25)),
      ]);

      final res = responses[0];
      final prodRes = responses[1];
      if (res.statusCode != 200) {
        throw Exception('Failed to load prepared items (${res.statusCode})');
      }

      final Map<String, Map<String, dynamic>> productCatalog = {};
      final Map<String, String> catMap = {};

      if (prodRes.statusCode == 200) {
        final prodDecoded = jsonDecode(prodRes.body) as Map;
        final prodDocs = (prodDecoded['docs'] as List?) ?? [];
        for (final rawProd in prodDocs) {
          if (rawProd is! Map) continue;
          final pid = _extractId(rawProd);
          if (pid.isEmpty) continue;
          final cat = rawProd['category'];
          final catId = _extractId(cat);
          if (!allowedCats.contains(catId)) {
            continue;
          }
          final catName =
              cat is Map ? (cat['name'] ?? 'General').toString() : 'General';
          if (catId.isNotEmpty) {
            catMap[catId] = catName;
          }
          final pName = (rawProd['name'] ?? 'Product').toString();
          final expiryDays = ((rawProd['expiryDays'] ?? 0) as num).toInt();
          final rawPrice = rawProd['defaultPriceDetails'] is Map
              ? ((rawProd['defaultPriceDetails']['price'] ?? 0) as num)
                  .toDouble()
              : 0.0;
          final upc = (rawProd['upc'] ?? '').toString().trim();
          final weightVal = rawProd['weight'];
          final unitVal = (rawProd['unit'] ??
                  rawProd['defaultPriceDetails']?['unit'] ??
                  '')
              .toString()
              .trim();
          final netWt = (weightVal != null && '$weightVal'.isNotEmpty)
              ? '${_fmtQty(weightVal)}${unitVal.isNotEmpty ? ' $unitVal' : ''}'
              : '';

          productCatalog[pid] = {
            'productId': pid,
            'productName': pName,
            'categoryId': catId,
            'categoryName': catName,
            'expiryDays': expiryDays,
            'price': rawPrice,
            'upc': upc,
            'netWt': netWt,
            'preparedQty': 0.0,
          };
        }
      }

      final decoded = jsonDecode(res.body) as Map;
      final orders = (decoded['docs'] as List?) ?? [];

      final Map<String, Map<String, dynamic>> byProduct = {};

      for (final rawOrder in orders) {
        final order = rawOrder as Map;
        final items = (order['items'] as List?) ?? [];
        for (final rawItem in items) {
          final item = rawItem as Map;
          final sendingQty = ((item['sendingQty'] ?? 0) as num).toDouble();
          if (sendingQty <= 0) continue;

          final prod = item['product'];
          final pid = _extractId(prod);
          if (pid.isEmpty) continue;

          final catProd = productCatalog[pid];
          final pName = catProd != null
              ? catProd['productName'].toString()
              : (prod is Map
                  ? (prod['name'] ?? item['name'] ?? 'Product').toString()
                  : (item['name'] ?? 'Product').toString());

          final cat = prod is Map ? prod['category'] : null;
          final catId =
              catProd != null ? catProd['categoryId'].toString() : _extractId(cat);
          final catName = catProd != null
              ? catProd['categoryName'].toString()
              : (cat is Map
                  ? (cat['name'] ?? 'General').toString()
                  : 'General');
          final expiryDays = catProd != null
              ? (catProd['expiryDays'] as int)
              : (prod is Map ? ((prod['expiryDays'] ?? 0) as num).toInt() : 0);
          final rawPrice = catProd != null
              ? (catProd['price'] as double)
              : (prod is Map && prod['defaultPriceDetails'] is Map
                  ? ((prod['defaultPriceDetails']['price'] ?? 0) as num)
                      .toDouble()
                  : ((item['unitPrice'] ?? 0) as num).toDouble());
          final upc = catProd != null
              ? catProd['upc'].toString()
              : (prod is Map ? (prod['upc'] ?? '').toString().trim() : '');
          final netWt = catProd != null
              ? catProd['netWt'].toString()
              : (() {
                  final weightVal = prod is Map ? prod['weight'] : null;
                  final unitVal = prod is Map
                      ? (prod['unit'] ?? prod['defaultPriceDetails']?['unit'] ?? '')
                          .toString()
                          .trim()
                      : '';
                  return (weightVal != null && '$weightVal'.isNotEmpty)
                      ? '${_fmtQty(weightVal)}${unitVal.isNotEmpty ? ' $unitVal' : ''}'
                      : '';
                })();

          if (!allowedCats.contains(catId)) {
            continue;
          }

          if (catId.isNotEmpty) {
            catMap[catId] = catName;
          }

          final existing = byProduct[pid];
          if (existing != null) {
            existing['preparedQty'] =
                (existing['preparedQty'] as double) + sendingQty;
          } else {
            byProduct[pid] = {
              'productId': pid,
              'productName': pName,
              'categoryId': catId,
              'categoryName': catName,
              'expiryDays': expiryDays,
              'price': rawPrice,
              'upc': upc,
              'netWt': netWt,
              'preparedQty': sendingQty,
            };
          }
          if (catProd != null) {
            catProd['preparedQty'] =
                (catProd['preparedQty'] as double) + sendingQty;
          }
        }
      }

      final list = byProduct.values.toList()
        ..sort((a, b) => (a['productName'] as String)
            .compareTo(b['productName'] as String));

      final allList = productCatalog.values.toList()
        ..sort((a, b) => (a['productName'] as String)
            .compareTo(b['productName'] as String));

      final cats = catMap.entries
          .map((e) => {'id': e.key, 'name': e.value})
          .toList()
        ..sort((a, b) => a['name']!.compareTo(b['name']!));

      if (!mounted) return;
      setState(() {
        _preparedItems = list;
        _allCatalogItems = allList;
        _categories = cats;
        if (_selectedCategoryId != 'ALL' &&
            !cats.any((c) => c['id'] == _selectedCategoryId)) {
          _selectedCategoryId = 'ALL';
        }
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

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 7)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
      _fetchPreparedItems();
    }
  }

  String _fmtQty(dynamic val) {
    final n = val is num ? val.toDouble() : double.tryParse('$val') ?? 0;
    if (n == n.roundToDouble()) return n.toInt().toString();
    return n.toStringAsFixed(2);
  }

  String _buildQrPayload(Map<String, dynamic> item) {
    final name = (item['productName'] ?? '').toString();
    final qty = _fmtQty(item['preparedQty']);
    final price = _fmtQty(item['price'] ?? 0);
    final pkdStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final expDays = ((item['expiryDays'] ?? 0) as num).toInt();
    final expStr = expDays > 0
        ? DateFormat('yyyy-MM-dd')
            .format(_selectedDate.add(Duration(days: expDays)))
        : pkdStr;
    return jsonEncode({
      'productId': item['productId'],
      'name': name,
      'price': price,
      'preparedQty': qty,
      'pkd': pkdStr,
      'exp': expStr,
      'expiryDays': expDays,
    });
  }

  List<int> _buildTsplLabelBytes(
    Map<String, dynamic> item, {
    int copies = 1,
  }) {
    final name = (item['productName'] ?? 'Product')
        .toString()
        .toUpperCase()
        .replaceAll('"', "'")
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .trim();
    final priceNum = (item['price'] is num)
        ? (item['price'] as num).toDouble()
        : double.tryParse('${item['price']}') ?? 0.0;
    final priceFixed = priceNum.toStringAsFixed(2);
    final priceShort = _fmtQty(priceNum);
    final pkdDot = DateFormat('dd.MM.yyyy').format(_selectedDate);
    final pkdSlash = DateFormat('dd/MM/yyyy').format(_selectedDate);
    final expDays = ((item['expiryDays'] ?? 0) as num).toInt();
    final expDate =
        _selectedDate.add(Duration(days: expDays > 0 ? expDays : 0));
    final expDot = DateFormat('dd.MM.yyyy').format(expDate);
    final expSlash = DateFormat('dd/MM/yyyy').format(expDate);
    final netWt = (item['netWt'] ?? '').toString().trim();
    final rawCode = (item['upc'] ?? '').toString().trim();
    final barcodeVal = (rawCode.isNotEmpty ? rawCode : '${item['productId']}')
        .replaceAll('"', '')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '');
    final qrData = _buildQrPayload(item).replaceAll('"', "'");

    final is3Up = _labelSize == '3up_35x22';
    if (is3Up) {
      // 3-across 35x22mm stickers on 105mm roll (203 dpi: 1mm = 8 dots => 840x176 dots)
      final cmd = StringBuffer()
        ..writeln('SIZE 105 mm,22 mm')
        ..writeln('GAP 2 mm,0 mm')
        ..writeln('SPEED 4')
        ..writeln('DENSITY 12')
        ..writeln('DIRECTION 0')
        ..writeln('REFERENCE 0,0');
      final rows = (copies / 3).ceil();
      int remaining = copies;
      const colXs = [16, 296, 576];

      for (int r = 0; r < rows; r++) {
        cmd.writeln('CLS');
        final colsInRow = remaining >= 3 ? 3 : remaining;
        for (int c = 0; c < colsInRow; c++) {
          final x = colXs[c];
          if (_labelStyle == 'qr') {
            final shortName =
                name.length > 13 ? '${name.substring(0, 12)}.' : name;
            cmd
              ..writeln('QRCODE $x,18,M,3,A,0,"$qrData"')
              ..writeln('TEXT ${x + 124},14,"1",0,1,1,"$shortName"')
              ..writeln('TEXT ${x + 124},42,"2",0,1,1,"Rs.$priceShort"')
              ..writeln('TEXT ${x + 124},76,"1",0,1,1,"PKD:$pkdDot"')
              ..writeln('TEXT ${x + 124},102,"1",0,1,1,"EXP:$expDot"');
          } else {
            final shortName =
                name.length > 20 ? '${name.substring(0, 19)}.' : name;
            cmd
              ..writeln('TEXT $x,8,"1",0,1,1,"BLACKFOREST CAKES"')
              ..writeln('BARCODE $x,24,"128",28,0,0,1,2,"$barcodeVal"')
              ..writeln('TEXT $x,58,"2",0,1,1,"$shortName"')
              ..writeln('TEXT $x,84,"1",0,1,1,"NET WT : $netWt"')
              ..writeln('TEXT $x,102,"1",0,1,1,"PKD : $pkdDot"')
              ..writeln('TEXT $x,120,"1",0,1,1,"EXP : $expDot"')
              ..writeln('TEXT $x,138,"3",0,1,1,"Rs.$priceFixed"');
          }
        }
        cmd.writeln('PRINT 1,1');
        remaining -= colsInRow;
      }
      return List<int>.from(utf8.encode(cmd.toString().replaceAll('\n', '\r\n')));
    }

    final parts = _labelSize.split('x');
    final wMm = int.tryParse(parts.first) ?? 50;
    final hMm = parts.length > 1 ? (int.tryParse(parts[1]) ?? 30) : 30;
    final compact = wMm < 45 || hMm < 28;
    final cmd = StringBuffer()
      ..writeln('SIZE $wMm mm,$hMm mm')
      ..writeln('GAP 2 mm,0 mm')
      ..writeln('SPEED 4')
      ..writeln('DENSITY 12')
      ..writeln('DIRECTION 0')
      ..writeln('REFERENCE 0,0')
      ..writeln('CLS');

    if (_labelStyle == 'qr') {
      final qrCell = compact ? 3 : 4;
      final textX = compact ? 156 : 196;
      final maxChars = compact ? 13 : 16;
      final line1 =
          name.length > maxChars ? '${name.substring(0, maxChars - 1)}.' : name;
      final yName = compact ? 14 : 20;
      final yPrice = compact ? 48 : 62;
      final yPkd = compact ? 88 : 112;
      final yExp = compact ? 120 : 148;
      cmd
        ..writeln('QRCODE 14,${compact ? 16 : 24},M,$qrCell,A,0,"$qrData"')
        ..writeln('TEXT $textX,$yName,"2",0,1,1,"$line1"')
        ..writeln('TEXT $textX,$yPrice,"3",0,1,1,"Rs.$priceShort"')
        ..writeln('TEXT $textX,$yPkd,"2",0,1,1,"PKD:$pkdSlash"')
        ..writeln('TEXT $textX,$yExp,"2",0,1,1,"EXP:$expSlash"');
    } else {
      final maxChars = compact ? 20 : 24;
      final line1 =
          name.length > maxChars ? '${name.substring(0, maxChars - 1)}.' : name;
      cmd
        ..writeln('TEXT 16,10,"2",0,1,1,"BLACKFOREST CAKES"')
        ..writeln('BARCODE 16,36,"128",28,0,0,2,2,"$barcodeVal"')
        ..writeln('TEXT 16,72,"2",0,1,1,"$line1"')
        ..writeln('TEXT 16,98,"1",0,1,1,"NET WT : $netWt"')
        ..writeln('TEXT 16,118,"1",0,1,1,"PKD : $pkdDot"')
        ..writeln('TEXT 16,138,"1",0,1,1,"EXP : $expDot"')
        ..writeln('TEXT 16,160,"3",0,1,1,"Rs.$priceFixed"');
    }
    cmd.writeln('PRINT $copies,1');

    return List<int>.from(utf8.encode(cmd.toString().replaceAll('\n', '\r\n')));
  }

  List<int> _buildCpclLabelBytes(
    Map<String, dynamic> item, {
    int copies = 1,
  }) {
    final name = (item['productName'] ?? 'Product')
        .toString()
        .toUpperCase()
        .replaceAll('"', "'")
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .trim();
    final priceNum = (item['price'] is num)
        ? (item['price'] as num).toDouble()
        : double.tryParse('${item['price']}') ?? 0.0;
    final priceFixed = priceNum.toStringAsFixed(2);
    final pkdDot = DateFormat('dd.MM.yyyy').format(_selectedDate);
    final expDays = ((item['expiryDays'] ?? 0) as num).toInt();
    final expDate =
        _selectedDate.add(Duration(days: expDays > 0 ? expDays : 0));
    final expDot = DateFormat('dd.MM.yyyy').format(expDate);
    final netWt = (item['netWt'] ?? '').toString().trim();
    final rawCode = (item['upc'] ?? '').toString().trim();
    final barcodeVal = (rawCode.isNotEmpty ? rawCode : '${item['productId']}')
        .replaceAll('"', '')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '');
    final qrData = _buildQrPayload(item).replaceAll('"', "'");

    final is3Up = _labelSize == '3up_35x22';
    final parts = _labelSize.split('x');
    final wMm = is3Up ? 105 : (int.tryParse(parts.first) ?? 50);
    final hMm = is3Up ? 22 : (parts.length > 1 ? (int.tryParse(parts[1]) ?? 30) : 30);
    final wDots = wMm * 8;
    final hDots = hMm * 8;

    final cmd = StringBuffer();
    if (is3Up) {
      final rows = (copies / 3).ceil();
      int remaining = copies;
      const colXs = [16, 296, 576];
      for (int r = 0; r < rows; r++) {
        cmd.writeln('! 0 200 200 $hDots 1');
        cmd.writeln('PAGE-WIDTH $wDots');
        final colsInRow = remaining >= 3 ? 3 : remaining;
        for (int c = 0; c < colsInRow; c++) {
          final x = colXs[c];
          if (_labelStyle == 'qr') {
            final shortName =
                name.length > 13 ? '${name.substring(0, 12)}.' : name;
            cmd
              ..writeln('B QR $x 16 M 2 U 3')
              ..writeln('MA,$qrData')
              ..writeln('ENDQR')
              ..writeln('TEXT 7 0 ${x + 124} 14 $shortName')
              ..writeln('TEXT 7 0 ${x + 124} 42 Rs.$priceFixed')
              ..writeln('TEXT 7 0 ${x + 124} 74 PKD:$pkdDot')
              ..writeln('TEXT 7 0 ${x + 124} 100 EXP:$expDot');
          } else {
            final shortName =
                name.length > 20 ? '${name.substring(0, 19)}.' : name;
            cmd
              ..writeln('TEXT 7 0 $x 8 BLACKFOREST CAKES')
              ..writeln('BARCODE 128 1 1 26 $x 26 $barcodeVal')
              ..writeln('TEXT 7 0 $x 58 $shortName')
              ..writeln('TEXT 7 0 $x 84 NET WT : $netWt')
              ..writeln('TEXT 7 0 $x 104 PKD : $pkdDot')
              ..writeln('TEXT 7 0 $x 124 EXP : $expDot')
              ..writeln('TEXT 4 0 $x 144 Rs.$priceFixed');
          }
        }
        cmd.writeln('GAP-SENSE');
        cmd.writeln('FORM');
        cmd.writeln('PRINT');
        remaining -= colsInRow;
      }
    } else {
      cmd.writeln('! 0 200 200 $hDots $copies');
      cmd.writeln('PAGE-WIDTH $wDots');
      if (_labelStyle == 'qr') {
        cmd
          ..writeln('B QR 14 16 M 2 U 4')
          ..writeln('MA,$qrData')
          ..writeln('ENDQR')
          ..writeln('TEXT 7 0 170 20 $name')
          ..writeln('TEXT 4 0 170 54 Rs.$priceFixed')
          ..writeln('TEXT 7 0 170 96 PKD:$pkdDot')
          ..writeln('TEXT 7 0 170 124 EXP:$expDot');
      } else {
        cmd
          ..writeln('TEXT 7 0 16 10 BLACKFOREST CAKES')
          ..writeln('BARCODE 128 1 1 28 16 34 $barcodeVal')
          ..writeln('TEXT 7 0 16 68 $name')
          ..writeln('TEXT 7 0 16 96 NET WT : $netWt')
          ..writeln('TEXT 7 0 16 118 PKD : $pkdDot')
          ..writeln('TEXT 7 0 16 140 EXP : $expDot')
          ..writeln('TEXT 4 0 16 162 Rs.$priceFixed');
      }
      cmd.writeln('GAP-SENSE');
      cmd.writeln('FORM');
      cmd.writeln('PRINT');
    }
    return List<int>.from(
        utf8.encode(cmd.toString().replaceAll('\n', '\r\n')));
  }

  List<int> _buildEscPosBytes(
    Map<String, dynamic> item, {
    int copies = 1,
  }) {
    final name = (item['productName'] ?? 'Product')
        .toString()
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .trim();
    final priceStr = _fmtQty(item['price'] ?? 0);
    final pkdStr = DateFormat('dd/MM/yyyy').format(_selectedDate);
    final expDays = ((item['expiryDays'] ?? 0) as num).toInt();
    final expStr = DateFormat('dd/MM/yyyy')
        .format(_selectedDate.add(Duration(days: expDays > 0 ? expDays : 0)));
    final qrData = _buildQrPayload(item);
    final qrBytes = utf8.encode(qrData);
    final pL = (qrBytes.length + 3) % 256;
    final pH = (qrBytes.length + 3) ~/ 256;

    final List<int> single = [];
    single.addAll([27, 64]); // ESC @
    single.addAll([27, 97, 1]); // Center
    single.addAll([27, 69, 1]); // Bold on
    single.addAll(utf8.encode('$name\n'));
    single.addAll(utf8.encode('Price: Rs.$priceStr\n'));
    single.addAll([27, 69, 0]); // Bold off
    single.addAll(utf8.encode('PKD: $pkdStr  |  EXP: $expStr\n'));

    // ESC/POS QR Code
    single.addAll([29, 40, 107, 4, 0, 49, 65, 50, 0]); // Model 2
    single.addAll([29, 40, 107, 3, 0, 49, 67, 6]); // Module size 6
    single.addAll([29, 40, 107, 3, 0, 49, 69, 48]); // Error correction L
    single.addAll([29, 40, 107, pL, pH, 49, 80, 48]); // Store data
    single.addAll(qrBytes);
    single.addAll([29, 40, 107, 3, 0, 49, 81, 48]); // Print QR
    single.addAll(utf8.encode('\n\n'));
    single.addAll([27, 100, 3]);
    single.addAll([29, 86, 66, 3]);

    final List<int> out = [];
    for (int i = 0; i < copies; i++) {
      out.addAll(single);
    }
    return out;
  }

  Future<void> _openSeznikPrinterSheet() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();

    List<BluetoothInfo> devices = [];
    bool btOn = false;
    try {
      btOn = await PrintBluetoothThermal.bluetoothEnabled;
      if (btOn) {
        devices = await PrintBluetoothThermal.pairedBluetooths
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {}

    final ipCtrl = TextEditingController(text: _wifiIp);
    final portCtrl = TextEditingController(text: '$_wifiPort');
    bool showLabelOptions = false;
    String? modalMsg;
    bool modalError = false;

    String labelSizeName(String sz) {
      switch (sz) {
        case '3up_35x22':
          return '3-Up (35×22 mm × 3)';
        default:
          return '$sz mm';
      }
    }

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.print_rounded,
                          color: Color(0xFF0F172A), size: 20),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Printer Settings',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Uses app default printer or customize below',
                            style: TextStyle(fontSize: 11.5, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.print_outlined, size: 16),
                      label: const Text(
                        'Test',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: _printing
                          ? null
                          : () => _printSampleLabel(
                                overrideWifiIp: ipCtrl.text.trim(),
                                overrideWifiPort:
                                    int.tryParse(portCtrl.text.trim()),
                                onStatus: (msg, {isError = false}) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      modalMsg = msg;
                                      modalError = isError;
                                    });
                                  }
                                },
                              ),
                    ),
                  ],
                ),
                if (modalMsg != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: modalError
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      modalMsg!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: modalError
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF15803D),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CONNECTION',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('Bluetooth')),
                              selected: _connType == 'bluetooth',
                              onSelected: (_) async {
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setString(
                                    'label_conn_type', 'bluetooth');
                                setState(() => _connType = 'bluetooth');
                                setModalState(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('Wi-Fi (IP)')),
                              selected: _connType == 'wifi',
                              onSelected: (_) async {
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setString(
                                    'label_conn_type', 'wifi');
                                setState(() => _connType = 'wifi');
                                setModalState(() {});
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setModalState(
                            () => showLabelOptions = !showLabelOptions),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                          child: Row(
                            children: [
                              const Icon(Icons.tune_rounded,
                                  size: 18, color: Color(0xFF0F172A)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Label & Print Options',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _printerProtocol == 'escpos'
                                          ? 'Receipt (ESC/POS)'
                                          : '${_printerProtocol == 'cpcl' ? 'Label (CPCL)' : 'Label (TSPL)'} • ${_labelStyle == 'barcode' ? 'Barcode' : 'QR'} • ${labelSizeName(_labelSize)}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                showLabelOptions
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: const Color(0xFF64748B),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (showLabelOptions) ...[
                        const Divider(height: 1, color: Color(0xFFE2E8F0)),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'MODE',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ChoiceChip(
                                    label: const Text('Label Sticker (TSPL)'),
                                    selected: _printerProtocol == 'tspl',
                                    onSelected: (_) async {
                                      final prefs =
                                          await SharedPreferences.getInstance();
                                      await prefs.setString(
                                          'label_protocol', 'tspl');
                                      setState(() => _printerProtocol = 'tspl');
                                      setModalState(() {});
                                    },
                                  ),
                                  ChoiceChip(
                                    label: const Text('Label (CPCL)'),
                                    selected: _printerProtocol == 'cpcl',
                                    onSelected: (_) async {
                                      final prefs =
                                          await SharedPreferences.getInstance();
                                      await prefs.setString(
                                          'label_protocol', 'cpcl');
                                      setState(() => _printerProtocol = 'cpcl');
                                      setModalState(() {});
                                    },
                                  ),
                                  ChoiceChip(
                                    label: const Text('Receipt (ESC/POS)'),
                                    selected: _printerProtocol == 'escpos',
                                    onSelected: (_) async {
                                      final prefs =
                                          await SharedPreferences.getInstance();
                                      await prefs.setString(
                                          'label_protocol', 'escpos');
                                      setState(
                                          () => _printerProtocol = 'escpos');
                                      setModalState(() {});
                                    },
                                  ),
                                ],
                              ),
                              if (_printerProtocol == 'tspl' ||
                                  _printerProtocol == 'cpcl') ...[
                                const SizedBox(height: 12),
                                const Text(
                                  'LABEL STYLE',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Blackforest Barcode'),
                                      selected: _labelStyle == 'barcode',
                                      onSelected: (_) async {
                                        final prefs = await SharedPreferences
                                            .getInstance();
                                        await prefs.setString(
                                            'label_style', 'barcode');
                                        setState(() => _labelStyle = 'barcode');
                                        setModalState(() {});
                                      },
                                    ),
                                    ChoiceChip(
                                      label: const Text('QR + Details'),
                                      selected: _labelStyle == 'qr',
                                      onSelected: (_) async {
                                        final prefs = await SharedPreferences
                                            .getInstance();
                                        await prefs.setString(
                                            'label_style', 'qr');
                                        setState(() => _labelStyle = 'qr');
                                        setModalState(() {});
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'STICKER SIZE',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    ChoiceChip(
                                      label:
                                          const Text('3-Up (35×22 mm × 3)'),
                                      selected: _labelSize == '3up_35x22',
                                      onSelected: (_) async {
                                        final prefs = await SharedPreferences
                                            .getInstance();
                                        await prefs.setString(
                                            'label_size', '3up_35x22');
                                        setState(
                                            () => _labelSize = '3up_35x22');
                                        setModalState(() {});
                                      },
                                    ),
                                    for (final sz in const [
                                      '50x30',
                                      '50x25',
                                      '40x25',
                                      '38x25'
                                    ])
                                      ChoiceChip(
                                        label: Text('$sz mm'),
                                        selected: _labelSize == sz,
                                        onSelected: (_) async {
                                          final prefs = await SharedPreferences
                                              .getInstance();
                                          await prefs.setString(
                                              'label_size', sz);
                                          setState(() => _labelSize = sz);
                                          setModalState(() {});
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_connType == 'wifi') ...[
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: ipCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Printer IP Address',
                            hintText: '192.168.1.100',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: portCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Port',
                            hintText: '9100',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.wifi),
                      label: const Text('Test & Save Wi-Fi Printer'),
                      onPressed: () async {
                        final ip = ipCtrl.text.trim();
                        final port = int.tryParse(portCtrl.text.trim()) ?? 9100;
                        if (ip.isEmpty) return;
                        try {
                          final socket = await Socket.connect(
                            ip,
                            port,
                            timeout: const Duration(seconds: 3),
                          );
                          await socket.close();
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString('label_wifi_ip', ip);
                          await prefs.setInt('label_wifi_port', port);
                          if (mounted) {
                            setState(() {
                              _wifiIp = ip;
                              _wifiPort = port;
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Connected to Wi-Fi printer $ip:$port'),
                                backgroundColor: Colors.green[700],
                              ),
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Cannot reach $ip:$port ($e)'),
                                backgroundColor: Colors.red[700],
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ] else if (!btOn)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Bluetooth is OFF. Turn on Bluetooth and pair your printer in phone settings.',
                      style: TextStyle(color: Colors.red),
                    ),
                  )
                else if (devices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No paired Bluetooth devices found. Pair your printer in phone Bluetooth settings first.',
                    ),
                  )
                else if (_connType == 'bluetooth')
                  ...devices.map((d) {
                    final selected = _btMac == d.macAdress;
                    return ListTile(
                      leading: Icon(
                        Icons.print_rounded,
                        color: selected ? Colors.green[700] : Colors.grey[700],
                      ),
                      title: Text(d.name),
                      subtitle: Text(d.macAdress),
                      trailing: selected
                          ? const Icon(Icons.check_circle, color: Colors.green)
                          : const Text('Connect'),
                      onTap: () async {
                        setModalState(() {
                          modalMsg = 'Connecting to ${d.name}...';
                          modalError = false;
                        });
                        await PrintBluetoothThermal.disconnect;
                        await Future.delayed(const Duration(milliseconds: 500));
                        final ok = await PrintBluetoothThermal.connect(
                          macPrinterAddress: d.macAdress,
                        );
                        if (ok) {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString('label_bt_mac', d.macAdress);
                          await prefs.setString('label_bt_name', d.name);
                          await prefs.setString('bt_printer_mac', d.macAdress);
                          await prefs.setString('bt_printer_name', d.name);
                          await prefs.setString('label_conn_type', 'bluetooth');
                          if (mounted) {
                            setState(() {
                              _btMac = d.macAdress;
                              _btName = d.name;
                              _connType = 'bluetooth';
                            });
                          }
                          if (ctx.mounted) {
                            setModalState(() {
                              modalMsg =
                                  'Connected to ${d.name}. Tap Sample to test!';
                              modalError = false;
                            });
                          }
                        } else if (ctx.mounted) {
                          setModalState(() {
                            modalMsg =
                                'Could not connect to ${d.name}. Check printer power.';
                            modalError = true;
                          });
                        }
                      },
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<int?> _askCopies(Map<String, dynamic> item) async {
    final prep = ((item['preparedQty'] ?? 1) as num).ceil();
    int copies = prep > 0 ? prep : 1;
    final ctrl = TextEditingController(text: '$copies');
    return showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            'Print ${item['productName']}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Number of stickers to print:'),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: copies > 1
                        ? () {
                            setDlg(() {
                              copies--;
                              ctrl.text = '$copies';
                            });
                          }
                        : null,
                  ),
                  SizedBox(
                    width: 72,
                    child: TextField(
                      controller: ctrl,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n != null && n > 0) copies = n;
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () {
                      setDlg(() {
                        copies++;
                        ctrl.text = '$copies';
                      });
                    },
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text('Print ($copies)'),
              onPressed: () {
                final n = int.tryParse(ctrl.text.trim()) ?? copies;
                Navigator.pop(ctx, n > 0 ? n : 1);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _writeBtBytesWithReconnect(List<int> bytes) async {
    final plainBytes = List<int>.from(bytes);
    Future<bool> sendChunked() async {
      const chunkSize = 512;
      if (plainBytes.length <= chunkSize) {
        return PrintBluetoothThermal.writeBytes(plainBytes);
      }
      for (int i = 0; i < plainBytes.length; i += chunkSize) {
        final end =
            (i + chunkSize < plainBytes.length) ? i + chunkSize : plainBytes.length;
        final ok = await PrintBluetoothThermal.writeBytes(
          List<int>.from(plainBytes.sublist(i, end)),
        );
        if (!ok) return false;
        await Future.delayed(const Duration(milliseconds: 30));
      }
      return true;
    }

    var connected = await PrintBluetoothThermal.connectionStatus;
    if (!connected && (_btMac ?? '').isNotEmpty) {
      connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: _btMac!,
      );
    }

    bool ok = connected ? await sendChunked() : false;
    if (!ok && (_btMac ?? '').isNotEmpty) {
      // Recover stale RFCOMM socket by forcing a fresh reconnect
      try {
        await PrintBluetoothThermal.disconnect;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 500));
      connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: _btMac!,
      );
      if (connected) {
        ok = await sendChunked();
      }
    }

    if (!connected) {
      throw Exception(
        'Could not connect to printer (${_btName ?? _btMac}). Ensure it is ON.',
      );
    }
    if (!ok) {
      throw Exception('Failed to write bytes to printer.');
    }
  }

  Future<void> _printSampleLabel({
    String? overrideWifiIp,
    int? overrideWifiPort,
    void Function(String msg, {bool isError})? onStatus,
  }) async {
    if (_printing) return;
    final sampleItem = <String, dynamic>{
      'productId': 'sample-001',
      'productName': 'RICH PLUM CAKE',
      'price': 400.0,
      'upc': '8901234567890',
      'netWt': '500 g',
      'expiryDays': 14,
      'preparedQty': 1,
    };
    final effectiveIp = (overrideWifiIp ?? _wifiIp).trim();
    final effectivePort = overrideWifiPort ?? _wifiPort;

    void report(String msg, {bool isError = false}) {
      onStatus?.call(msg, isError: isError);
      if (onStatus == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: isError ? Colors.red[700] : Colors.green[700],
          ),
        );
      }
    }

    bool btAlreadyConnected = false;
    try {
      btAlreadyConnected = await PrintBluetoothThermal.connectionStatus;
    } catch (_) {}

    final useWifi = _connType == 'wifi' &&
        (effectiveIp.isNotEmpty || !btAlreadyConnected);

    if (useWifi && effectiveIp.isEmpty) {
      report('Enter a Wi-Fi printer IP first.', isError: true);
      return;
    }
    if (!useWifi && !btAlreadyConnected && (_btMac ?? '').isEmpty) {
      report('Select a Bluetooth printer first.', isError: true);
      return;
    }

    setState(() => _printing = true);
    onStatus?.call('Sending sample print...', isError: false);
    try {
      final bytes = _printerProtocol == 'escpos'
          ? _buildEscPosBytes(sampleItem, copies: 1)
          : _printerProtocol == 'cpcl'
              ? _buildCpclLabelBytes(sampleItem, copies: 1)
              : _buildTsplLabelBytes(sampleItem, copies: 1);

      if (useWifi) {
        final socket = await Socket.connect(
          effectiveIp,
          effectivePort,
          timeout: const Duration(seconds: 5),
        );
        socket.add(bytes);
        await socket.flush();
        await socket.close();
      } else {
        await _writeBtBytesWithReconnect(bytes);
      }
      report('Sample sticker printed!');
    } catch (e) {
      report(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _printQrForItem(Map<String, dynamic> item) async {
    if (_printing) return;
    if (_connType == 'wifi' && _wifiIp.isEmpty) {
      await _openSeznikPrinterSheet();
      if (_wifiIp.isEmpty) return;
    } else if (_connType == 'bluetooth' && (_btMac ?? '').isEmpty) {
      await _openSeznikPrinterSheet();
      if ((_btMac ?? '').isEmpty) return;
    }

    final copies = await _askCopies(item);
    if (copies == null || copies <= 0) return;

    setState(() => _printing = true);
    try {
      final bytes = _printerProtocol == 'escpos'
          ? _buildEscPosBytes(item, copies: copies)
          : _printerProtocol == 'cpcl'
              ? _buildCpclLabelBytes(item, copies: copies)
              : _buildTsplLabelBytes(item, copies: copies);

      if (_connType == 'wifi') {
        final socket = await Socket.connect(
          _wifiIp,
          _wifiPort,
          timeout: const Duration(seconds: 5),
        );
        socket.add(bytes);
        await socket.flush();
        await socket.close();
      } else {
        await _writeBtBytesWithReconnect(bytes);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Printed $copies sticker(s): ${item['productName']}',
          ),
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
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourceItems = _showAllProducts ? _allCatalogItems : _preparedItems;
    final visibleItems = _selectedCategoryId == 'ALL'
        ? sourceItems
        : sourceItems
            .where((it) => it['categoryId'] == _selectedCategoryId)
            .toList();

    return CommonScaffold(
      title: 'QR Printing',
      actions: [
                IconButton(
                  icon: Icon(
                    _connType == 'wifi'
                        ? Icons.wifi
                        : Icons.bluetooth_connected,
                    color: (_connType == 'wifi'
                            ? _wifiIp.isNotEmpty
                            : (_btMac ?? '').isNotEmpty)
                        ? Colors.greenAccent
                        : Colors.white,
                  ),
                  tooltip: 'Printer Settings',
                  onPressed: _openSeznikPrinterSheet,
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
          onPressed: _fetchPreparedItems,
        ),
      ],
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (_connType == 'wifi'
                                  ? _wifiIp.isNotEmpty
                                  : (_btMac ?? '').isNotEmpty)
                              ? Colors.greenAccent
                              : Colors.orangeAccent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _connType == 'wifi'
                              ? (_wifiIp.isNotEmpty
                                  ? 'Wi-Fi: $_wifiIp:$_wifiPort • $_labelSize'
                                  : 'Wi-Fi: Tap icon to configure')
                              : ((_btName ?? '').isNotEmpty
                                  ? 'BT: $_btName • $_labelSize'
                                  : 'BT: Tap icon to connect printer'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () =>
                          setState(() => _showAllProducts = !_showAllProducts),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _showAllProducts
                              ? Colors.blueAccent.withValues(alpha: 0.25)
                              : Colors.white12,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _showAllProducts
                                ? Colors.lightBlueAccent
                                : Colors.white24,
                          ),
                        ),
                        child: Text(
                          _showAllProducts ? 'All Products' : 'Prepared',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${visibleItems.length} Items',
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_categories.isNotEmpty)
            Container(
              height: 48,
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('All'),
                      selected: _selectedCategoryId == 'ALL',
                      onSelected: (_) =>
                          setState(() => _selectedCategoryId = 'ALL'),
                    ),
                  ),
                  ..._categories.map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(c['name'] ?? ''),
                        selected: _selectedCategoryId == c['id'],
                        onSelected: (_) => setState(
                          () => _selectedCategoryId = c['id'] ?? 'ALL',
                        ),
                      ),
                    ),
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
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            _error!,
                            style: TextStyle(color: Colors.red[700]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : visibleItems.isEmpty
                        ? Center(
                            child: Text(
                              widget.categoryIds
                                      .where((e) => e.trim().isNotEmpty)
                                      .isEmpty
                                  ? 'No categories assigned to your chef account.'
                                  : 'No prepared items found for your categories on this date.',
                              style: const TextStyle(color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchPreparedItems,
                            child: ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: visibleItems.length,
                              itemBuilder: (context, index) {
                                final item = visibleItems[index];
                                final pName =
                                    (item['productName'] ?? '').toString();
                                final catName =
                                    (item['categoryName'] ?? '').toString();
                                final qtyStr = _fmtQty(item['preparedQty']);
                                final qrPayload = _buildQrPayload(item);

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF0F172A)
                                            .withValues(alpha: 0.04),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 62,
                                          height: 62,
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF8FAFC),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: const Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          child: CustomPaint(
                                            painter: _QrCodePainter(qrPayload),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                pName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF0F172A),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                [
                                                  catName,
                                                  if ((item['netWt'] ?? '')
                                                      .toString()
                                                      .isNotEmpty)
                                                    'WT: ${item['netWt']}',
                                                ].join(' • '),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: Colors.grey[600],
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  if ((item['preparedQty'] ?? 0) >
                                                      0)
                                                    Container(
                                                      padding:
                                                          const EdgeInsets
                                                              .symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                            0xFFDCFCE7),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Text(
                                                        'Qty: $qtyStr',
                                                        style: const TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              Color(0xFF15803D),
                                                        ),
                                                      ),
                                                    ),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFFE0F2FE),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      '₹${_fmtQty(item['price'] ?? 0)}',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            Color(0xFF0369A1),
                                                      ),
                                                    ),
                                                  ),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFFFEF3C7),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      'EXP: ${DateFormat('dd MMM').format(_selectedDate.add(Duration(days: ((item['expiryDays'] ?? 0) as num).toInt())))}',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            Color(0xFFB45309),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF0F172A),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          onPressed: _printing
                                              ? null
                                              : () => _printQrForItem(item),
                                          icon: const Icon(
                                            Icons.print_outlined,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            'Print',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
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
          ),
        ],
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  final String data;

  _QrCodePainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.L,
    );
    final qrImage = QrImage(qrCode);
    final count = qrImage.moduleCount;
    final cell = size.width / count;
    final paint = Paint()..color = Colors.black;

    for (int r = 0; r < count; r++) {
      for (int c = 0; c < count; c++) {
        if (qrImage.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell, cell),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) =>
      oldDelegate.data != data;
}
