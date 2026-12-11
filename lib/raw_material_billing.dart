import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tracker/common_scaffold.dart';
import 'package:tracker/api_service.dart';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img_lib;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http_parser/http_parser.dart';
import 'package:tracker/camera_page.dart';

class _PhotoSlot {
  final String label;
  final String prefix;
  File? file;
  String? mediaId;
  String? url;

  _PhotoSlot({required this.label, required this.prefix});

  bool get hasPhoto =>
      (file != null && file!.existsSync()) ||
      (mediaId != null && mediaId!.isNotEmpty);
}

class _ProductPhotoEntry {
  File? file;
  String? mediaId;
  String? url;

  _ProductPhotoEntry({this.file, this.mediaId, this.url});

  bool get hasPhoto =>
      (file != null && file!.existsSync()) ||
      (mediaId != null && mediaId!.isNotEmpty);
}

class RawMaterialBillingPage extends StatefulWidget {
  final String? initialDealerId;
  final String? existingBillId;
  final Map<String, dynamic>? existingBill;
  final String? rejectionReason;
  final String? rejectedByLabel;

  const RawMaterialBillingPage({
    super.key,
    this.initialDealerId,
    this.existingBillId,
    this.existingBill,
    this.rejectionReason,
    this.rejectedByLabel,
  });

  @override
  State<RawMaterialBillingPage> createState() => _RawMaterialBillingPageState();
}

class _RawMaterialBillingPageState extends State<RawMaterialBillingPage> {
  final _formKey = GlobalKey<FormState>();
  
  List<Map<String, dynamic>> _dealers = [];
  String? _selectedDealerId;
  bool _isLoadingDealers = false;
  bool _isLoadingExistingBill = false;
  bool _isSubmitting = false;

  Map<String, dynamic>? _loadedExistingBill;
  String? _resolvedRejectionReason;
  String? _resolvedRejectedByLabel;

  final List<TextEditingController> _billControllers = [];
  final List<TextEditingController> _invoiceNumberControllers = [];

  List<Map<String, dynamic>> _products = [];
  List<String> _selectedProductIds = [];
  Map<String, Map<String, dynamic>> _selectedRawMaterialQuantities = {};
  bool _isLoadingProducts = false;

  late final _PhotoSlot _billCopySlot;
  late final _PhotoSlot _deliveryPersonSlot;
  final List<_ProductPhotoEntry> _productPhotos = [];

  bool get _isEditMode =>
      (widget.existingBillId != null && widget.existingBillId!.trim().isNotEmpty) ||
      widget.existingBill != null;

  String? _normalizeRoleOnly(String? raw) {
    if (raw == null) return null;
    final lower = raw.toLowerCase();
    if (lower.contains('manager')) return 'Manager';
    if (lower.contains('watcher')) return 'Watcher';
    if (lower.contains('accountant')) return 'Accountant';
    final stripped = raw.split('(').first.trim();
    return stripped.isEmpty ? null : stripped;
  }

  String _formatVerificationStatus(String? rawStatus) {
    switch ((rawStatus ?? '').toLowerCase().trim()) {
      case 'verified':
      case 'approved':
        return 'Approved';
      case 'rejected':
        return 'Rejected';
      case 'skipped':
        return 'Skipped';
      case 'pending':
      default:
        return 'Pending';
    }
  }

  bool get _isBillCurrentlyRejected {
    if (!_isEditMode || _loadedExistingBill == null) return true;
    final ver = _loadedExistingBill?['verification'];
    if (ver is! Map) return false;
    if (ver['overallStatus']?.toString().toLowerCase() == 'rejected') {
      return true;
    }
    for (final key in const ['manager', 'watcher', 'accountant']) {
      final step = ver[key];
      if (step is Map && step['status']?.toString().toLowerCase() == 'rejected') {
        return true;
      }
    }
    return false;
  }

  String get _liveTargetStatusLabel {
    final ver = _loadedExistingBill?['verification'];
    if (ver is! Map) return 'Pending';
    final roleLower = (_resolvedRejectedByLabel ?? '').toLowerCase();
    for (final key in const ['manager', 'watcher', 'accountant']) {
      if (roleLower.contains(key)) {
        final step = ver[key];
        if (step is Map) {
          return _formatVerificationStatus(step['status']?.toString());
        }
      }
    }
    return _formatVerificationStatus(ver['overallStatus']?.toString());
  }

  @override
  void initState() {
    super.initState();
    _selectedDealerId = widget.initialDealerId;
    _resolvedRejectionReason = widget.rejectionReason;
    _resolvedRejectedByLabel = _normalizeRoleOnly(widget.rejectedByLabel);
    _billCopySlot = _PhotoSlot(label: 'Dealer Bill Copy', prefix: 'dealerbill');
    _deliveryPersonSlot = _PhotoSlot(label: 'Delivery Person Photo', prefix: 'deliveryperson');
    if (widget.existingBill != null) {
      _hydrateFromExistingBill(widget.existingBill!);
      _fetchDealers();
    } else if (widget.existingBillId != null && widget.existingBillId!.trim().isNotEmpty) {
      _loadExistingBillAndDealers();
    } else {
      _addBillField(); // Start with one field
      _fetchDealers();
    }
  }

  String? _extractRelId(dynamic value) {
    if (value == null) return null;
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is Map) {
      final id = (value['id'] ?? value['_id'])?.toString().trim();
      return (id == null || id.isEmpty) ? null : id;
    }
    return null;
  }

  String? _resolveMediaUrl(dynamic mediaObj) {
    if (mediaObj == null) return null;
    String? rawUrl;
    if (mediaObj is Map) {
      rawUrl = mediaObj['url']?.toString();
    } else if (mediaObj is String && mediaObj.contains('/')) {
      rawUrl = mediaObj;
    }
    if (rawUrl == null || rawUrl.trim().isEmpty) return null;
    final clean = rawUrl.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    final root = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return '$root${clean.startsWith('/') ? '' : '/'}$clean';
  }

  Future<void> _loadExistingBillAndDealers() async {
    setState(() => _isLoadingExistingBill = true);
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      if (token == null) throw Exception('No token found');

      final res = await http.get(
        Uri.parse('${ApiService.baseUrl}/raw-material-billings/${widget.existingBillId!.trim()}?depth=2'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode != 200) {
        throw Exception('Failed to load bill details (${res.statusCode})');
      }

      final decoded = jsonDecode(res.body);
      final billMap = decoded is Map<String, dynamic>
          ? (decoded['doc'] is Map<String, dynamic>
              ? decoded['doc'] as Map<String, dynamic>
              : decoded)
          : null;
      if (billMap == null) {
        throw Exception('Invalid bill response');
      }
      if (!mounted) return;
      _hydrateFromExistingBill(billMap);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading bill: $e'), backgroundColor: Colors.red),
        );
      }
      if (_billControllers.isEmpty) {
        _addBillField();
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingExistingBill = false);
      }
      _fetchDealers();
    }
  }

  void _hydrateFromExistingBill(Map<String, dynamic> bill) {
    _loadedExistingBill = bill;

    for (final c in _billControllers) {
      c.dispose();
    }
    for (final c in _invoiceNumberControllers) {
      c.dispose();
    }
    _billControllers.clear();
    _invoiceNumberControllers.clear();

    final dealerObj = bill['dealer'];
    final dealerId = _extractRelId(dealerObj);
    if (dealerId != null) {
      _selectedDealerId = dealerId;
      if (dealerObj is Map && !_dealers.any((d) => d['id'] == dealerId)) {
        final dName = dealerObj['companyName']?.toString() ??
            dealerObj['name']?.toString() ??
            'Selected Dealer';
        _dealers = [..._dealers, {'id': dealerId, 'name': dName}];
      }
    }

    final billsList = bill['bills'];
    if (billsList is List && billsList.isNotEmpty) {
      for (final b in billsList) {
        if (b is! Map) continue;
        final amountCtrl = TextEditingController(
          text: b['amount'] != null ? b['amount'].toString() : '',
        );
        amountCtrl.addListener(() {
          if (mounted) setState(() {});
        });
        _billControllers.add(amountCtrl);
        _invoiceNumberControllers.add(
          TextEditingController(text: b['invoiceNumber']?.toString() ?? ''),
        );
      }
    }
    if (_billControllers.isEmpty) {
      _addBillField();
    }

    _billCopySlot.file = null;
    _billCopySlot.mediaId = _extractRelId(bill['billCopyPhoto']);
    _billCopySlot.url = _resolveMediaUrl(bill['billCopyPhoto']);

    _deliveryPersonSlot.file = null;
    _deliveryPersonSlot.mediaId = _extractRelId(bill['deliveryPersonPhoto']);
    _deliveryPersonSlot.url = _resolveMediaUrl(bill['deliveryPersonPhoto']);

    _productPhotos.clear();
    final rawProdPhotos = bill['productsPhoto'];
    if (rawProdPhotos is List) {
      for (final p in rawProdPhotos) {
        final pId = _extractRelId(p);
        final pUrl = _resolveMediaUrl(p);
        if (pId != null) {
          _productPhotos.add(_ProductPhotoEntry(mediaId: pId, url: pUrl));
        }
      }
    }

    _selectedRawMaterialQuantities = {};
    _selectedProductIds = [];
    final rawList = bill['rawMaterialsList'];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is! Map) continue;
        final rmObj = item['rawMaterial'];
        final rmId = _extractRelId(rmObj);
        if (rmId == null) continue;
        final qty = (item['quantity'] is num)
            ? (item['quantity'] as num).toDouble()
            : double.tryParse(item['quantity']?.toString() ?? '') ?? 0.0;
        final amt = (item['totalAmount'] is num)
            ? (item['totalAmount'] as num).toDouble()
            : double.tryParse(item['totalAmount']?.toString() ?? '') ?? 0.0;
        final photoObj = item['photo'];
        final photoId = _extractRelId(photoObj);
        final photoUrl = _resolveMediaUrl(photoObj);
        final rmName = rmObj is Map ? rmObj['name']?.toString() : null;

        _selectedProductIds.add(rmId);
        _selectedRawMaterialQuantities[rmId] = {
          'quantity': qty,
          'totalAmount': amt,
          if (photoId != null) 'existingPhotoId': photoId,
          if (photoUrl != null) 'existingPhotoUrl': photoUrl,
          if (rmName != null && rmName.isNotEmpty) 'name': rmName,
        };
      }
    }

    final ver = bill['verification'];
    if (ver is Map) {
      for (final entry in const [
        ['manager', 'Manager'],
        ['watcher', 'Watcher'],
        ['accountant', 'Accountant'],
      ]) {
        final step = ver[entry[0]];
        if (step is Map && step['status']?.toString() == 'rejected') {
          final note = step['notes']?.toString().trim();
          if ((_resolvedRejectionReason == null || _resolvedRejectionReason!.trim().isEmpty) &&
              note != null &&
              note.isNotEmpty) {
            _resolvedRejectionReason = note;
          }
          _resolvedRejectedByLabel = entry[1];
          break;
        }
      }
      if ((_resolvedRejectionReason == null || _resolvedRejectionReason!.trim().isEmpty) &&
          _resolvedRejectedByLabel != null) {
        final key = _resolvedRejectedByLabel!.toLowerCase();
        final step = ver[key];
        if (step is Map) {
          final note = step['notes']?.toString().trim();
          if (note != null && note.isNotEmpty) {
            _resolvedRejectionReason = note;
          }
        }
      }
    }

    if (mounted) {
      setState(() {});
    }
    if (_selectedDealerId != null && _selectedDealerId!.isNotEmpty) {
      _fetchProducts(_selectedDealerId!);
    }
  }

  @override
  void dispose() {
    for (var controller in _billControllers) {
      controller.dispose();
    }
    for (var controller in _invoiceNumberControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addBillField() {
    setState(() {
      final controller = TextEditingController();
      controller.addListener(() {
        setState(() {}); // Recalculate total dynamically
      });
      _billControllers.add(controller);
      _invoiceNumberControllers.add(TextEditingController());
    });
  }

  void _removeBillField(int index) {
    if (_billControllers.length > 1 && _invoiceNumberControllers.length > index) {
      setState(() {
        _billControllers[index].dispose();
        _billControllers.removeAt(index);
        _invoiceNumberControllers[index].dispose();
        _invoiceNumberControllers.removeAt(index);
      });
    }
  }

  double _calculateTotal() {
    double total = 0.0;
    for (var controller in _billControllers) {
      total += double.tryParse(controller.text) ?? 0.0;
    }
    return total;
  }

  Future<void> _fetchDealers() async {
    setState(() => _isLoadingDealers = true);
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      if (token == null) throw Exception('No token found');

      final skCompaniesStr = await storage.read(key: 'userStorekeeperCompanies');
      List<String> companyIds = [];
      if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
        companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
      }

      if (companyIds.isEmpty) {
        final branchId = await storage.read(key: 'userBranchId');
        if (branchId != null && branchId.isNotEmpty) {
          final branches = await ApiService.instance.fetchBranches();
          final currentBranch = branches.firstWhere(
            (b) => b['id']?.toString() == branchId,
            orElse: () => null,
          );
          if (currentBranch != null) {
            final companyObj = currentBranch['company'];
            String? defaultCompanyId;
            if (companyObj is Map) {
              defaultCompanyId = companyObj['id']?.toString();
            } else if (companyObj is String) {
              defaultCompanyId = companyObj;
            }
            if (defaultCompanyId != null) {
              companyIds.add(defaultCompanyId);
            }
          }
        }
      }

      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final response = await http.get(
        Uri.parse('${ApiService.baseUrl}/raw-material-dealers?limit=200&depth=1'),
        headers: headers,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> body = jsonDecode(response.body);
        final List<dynamic> docs = body['docs'] ?? [];
        final List<Map<String, dynamic>> loadedDealers = [];
        for (var doc in docs) {
          final allowedComps = doc['allowedCompanies'];
          bool isAllowed = false;
          if (allowedComps is List) {
            isAllowed = allowedComps.any((comp) {
              String? compId;
              if (comp is Map) {
                compId = comp['id']?.toString();
              } else if (comp is String) {
                compId = comp;
              }
              return compId != null && companyIds.contains(compId);
            });
          }

          if (isAllowed) {
            final id = doc['id']?.toString() ?? '';
            final name = doc['companyName']?.toString() ??
                doc['name']?.toString() ??
                'Unknown Dealer';
            loadedDealers.add({'id': id, 'name': name});
          }
        }
        // Sort alphabetically by name
        loadedDealers.sort((a, b) => a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase()));
        final existingDealerObj = _loadedExistingBill?['dealer'];
        if (_selectedDealerId != null &&
            _selectedDealerId!.isNotEmpty &&
            !loadedDealers.any((d) => d['id'] == _selectedDealerId)) {
          final fallbackName = existingDealerObj is Map
              ? (existingDealerObj['companyName']?.toString() ??
                  existingDealerObj['name']?.toString() ??
                  'Selected Dealer')
              : 'Selected Dealer';
          loadedDealers.insert(0, {'id': _selectedDealerId!, 'name': fallbackName});
        }
        setState(() {
          _dealers = loadedDealers;
        });

        if (_selectedDealerId != null && _selectedDealerId!.isNotEmpty) {
          _fetchProducts(_selectedDealerId!);
        }
      } else {
        throw Exception('Failed to load dealers: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error fetching dealers: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      setState(() => _isLoadingDealers = false);
    }
  }

  Future<void> _fetchProducts(String dealerId) async {
    setState(() => _isLoadingProducts = true);
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      if (token == null) throw Exception('No token found');

      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final response = await http.get(
        Uri.parse('${ApiService.baseUrl}/raw-materials?where[dealer][equals]=$dealerId&limit=500&depth=0'),
        headers: headers,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> body = jsonDecode(response.body);
        final List<dynamic> docs = body['docs'] ?? [];
        final List<Map<String, dynamic>> loadedProducts = [];
        for (var doc in docs) {
          final id = doc['id']?.toString() ?? '';
          final name = doc['name']?.toString() ?? 'Unknown Raw Material';
          loadedProducts.add({'id': id, 'name': name});
        }
        loadedProducts.sort((a, b) => a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase()));
        setState(() {
          _products = loadedProducts;
        });
      } else {
        throw Exception('Failed to load raw materials: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error fetching raw materials: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      setState(() => _isLoadingProducts = false);
    }
  }

  Future<void> _capturePhoto(_PhotoSlot slot) async {
    if (await Permission.camera.request().isDenied) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera permission required')),
        );
      }
      return;
    }
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No camera found')),
        );
      }
      return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final XFile? photo = await Navigator.push<XFile>(
      context,
      MaterialPageRoute(
        builder: (context) => CameraPage(cameras: cameras),
        fullscreenDialog: true,
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    if (photo == null) return;

    final bytes = await photo.readAsBytes();
    final image = img_lib.decodeImage(bytes);
    if (image == null) return;
    final compressed = img_lib.encodeJpg(image, quality: 70);

    final tempDir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final tempFile = File('${tempDir.path}/${slot.prefix}_$timestamp.jpg');
    await tempFile.writeAsBytes(compressed);

    setState(() {
      slot.file = tempFile;
      slot.mediaId = null;
      slot.url = null;
    });
  }

  void _removePhoto(_PhotoSlot slot) {
    setState(() {
      if (slot.file != null && slot.file!.existsSync()) {
        try {
          slot.file!.deleteSync();
        } catch (_) {}
      }
      slot.file = null;
      slot.mediaId = null;
      slot.url = null;
    });
  }

  Future<void> _captureProductPhoto() async {
    if (await Permission.camera.request().isDenied) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera permission required')),
        );
      }
      return;
    }
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No camera found')),
        );
      }
      return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final XFile? photo = await Navigator.push<XFile>(
      context,
      MaterialPageRoute(
        builder: (context) => CameraPage(cameras: cameras),
        fullscreenDialog: true,
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    if (photo == null) return;

    final bytes = await photo.readAsBytes();
    final image = img_lib.decodeImage(bytes);
    if (image == null) return;
    final compressed = img_lib.encodeJpg(image, quality: 70);

    final tempDir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final tempFile = File('${tempDir.path}/dealerproducts_$timestamp.jpg');
    await tempFile.writeAsBytes(compressed);

    setState(() {
      _productPhotos.add(_ProductPhotoEntry(file: tempFile));
    });
  }

  Widget _buildProductPhotosWidget() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Products Photos (Take one or more)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_productPhotos.length} taken',
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_productPhotos.isNotEmpty) ...[
              SizedBox(
                height: 100,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _productPhotos.length,
                  itemBuilder: (context, index) {
                    final entry = _productPhotos[index];
                    return Stack(
                      children: [
                        Container(
                          margin: const EdgeInsets.only(right: 12),
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: entry.file != null
                                ? Image.file(
                                    entry.file!,
                                    fit: BoxFit.cover,
                                  )
                                : (entry.url != null
                                    ? Image.network(
                                        entry.url!,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const Center(
                                          child: Icon(Icons.image, color: Colors.grey),
                                        ),
                                      )
                                    : const Center(
                                        child: Icon(Icons.image, color: Colors.grey),
                                      )),
                          ),
                        ),
                        Positioned(
                          right: 4,
                          top: -4,
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: Colors.red.withValues(alpha: 0.9),
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close, size: 14, color: Colors.white),
                              onPressed: () {
                                setState(() {
                                  try {
                                    entry.file?.deleteSync();
                                  } catch (_) {}
                                  _productPhotos.removeAt(index);
                                });
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            OutlinedButton.icon(
              onPressed: _captureProductPhoto,
              icon: const Icon(Icons.add_a_photo),
              label: const Text('Add Product Photo'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 45),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _uploadPhoto(File file, String altText, String prefix) async {
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      if (token == null) return null;

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiService.baseUrl}/media?prefix=$prefix'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['alt'] = altText;
      request.files.add(http.MultipartFile(
        'file',
        file.readAsBytes().asStream(),
        file.lengthSync(),
        filename: file.path.split('/').last,
        contentType: MediaType('image', 'jpeg'),
      ));

      final response = await request.send();
      if (response.statusCode == 201 || response.statusCode == 200) {
        final body = await response.stream.bytesToString();
        final data = jsonDecode(body);
        return data['doc']['id'];
      } else {
        final body = await response.stream.bytesToString();
        debugPrint('Upload error: ${response.statusCode} - $body');
      }
    } catch (e) {
      debugPrint('Upload exception: $e');
    }
    return null;
  }

  Future<void> _submitBilling() async {
    if (_isEditMode && !_isBillCurrentlyRejected) {
      final role = _resolvedRejectedByLabel ?? 'Verifier';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Already re-updated ($role: $_liveTargetStatusLabel). Further edits are not allowed.',
          ),
          backgroundColor: Colors.orange.shade800,
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_selectedDealerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a dealer'), backgroundColor: Colors.red),
      );
      return;
    }
    if (!_billCopySlot.hasPhoto) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dealer Bill Copy photo is required'), backgroundColor: Colors.red),
      );
      return;
    }
    if (!_deliveryPersonSlot.hasPhoto) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Delivery Person photo is required'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_productPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one Dealer Product photo is required'), backgroundColor: Colors.red),
      );
      return;
    }

    // Individual product image is mandatory for every selected raw material
    for (var entry in _selectedRawMaterialQuantities.entries) {
      final id = entry.key;
      final data = entry.value;
      final File? itemPhotoFile = data['photoFile'] as File?;
      final String? existingItemPhotoId = data['existingPhotoId']?.toString();
      final bool hasNewPhoto = itemPhotoFile != null && itemPhotoFile.existsSync();
      final bool hasExistingPhoto = existingItemPhotoId != null && existingItemPhotoId.isNotEmpty;
      if (!hasNewPhoto && !hasExistingPhoto) {
        final prod = _products.firstWhere((p) => p['id'] == id, orElse: () => {'name': data['name'] ?? 'Raw Material'});
        final prodName = prod['name'] ?? 'Selected Item';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Individual product photo is mandatory for "$prodName". Please take a photo.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    setState(() => _isSubmitting = true);

    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'token');
      final userId = await storage.read(key: 'userId');
      final userName = await storage.read(key: 'userName');
      final userRole = await storage.read(key: 'userRole');
      if (token == null) throw Exception('No session token found. Please login again.');

      // Resolve Company ID
      String? companyId = _extractRelId(_loadedExistingBill?['company']);
      if (companyId == null) {
        final skCompaniesStr = await storage.read(key: 'userStorekeeperCompanies');
        List<String> companyIds = [];
        if (skCompaniesStr != null && skCompaniesStr.isNotEmpty) {
          companyIds = skCompaniesStr.split(',').where((id) => id.isNotEmpty).toList();
        }

        if (companyIds.isEmpty) {
          final branchId = await storage.read(key: 'userBranchId');
          if (branchId != null && branchId.isNotEmpty) {
            final branches = await ApiService.instance.fetchBranches();
            final currentBranch = branches.firstWhere(
              (b) => b['id']?.toString() == branchId,
              orElse: () => null,
            );
            if (currentBranch != null) {
              final companyObj = currentBranch['company'];
              String? defaultCompanyId;
              if (companyObj is Map) {
                defaultCompanyId = companyObj['id']?.toString();
              } else if (companyObj is String) {
                defaultCompanyId = companyObj;
              }
              if (defaultCompanyId != null) {
                companyIds.add(defaultCompanyId);
              }
            }
          }
        }

        if (companyIds.isEmpty) {
          throw Exception('No company code associated with your account.');
        }
        companyId = companyIds.first;
      }

      // 1. Upload or reuse Bill Copy Photo
      String? billCopyId = _billCopySlot.mediaId;
      if (_billCopySlot.file != null) {
        final billCopyAlt = 'Dealer Bill Copy for dealer $_selectedDealerId';
        billCopyId = await _uploadPhoto(_billCopySlot.file!, billCopyAlt, 'dealerbill');
      }
      if (billCopyId == null) throw Exception('Failed to upload Dealer Bill Copy photo.');

      // 2. Upload or reuse Delivery Person Photo
      String? deliveryPersonId = _deliveryPersonSlot.mediaId;
      if (_deliveryPersonSlot.file != null) {
        final deliveryPersonAlt = 'Delivery Person for dealer $_selectedDealerId';
        deliveryPersonId = await _uploadPhoto(_deliveryPersonSlot.file!, deliveryPersonAlt, 'deliveryperson');
      }
      if (deliveryPersonId == null) throw Exception('Failed to upload Delivery Person photo.');

      // 3. Upload or reuse Multiple Product Photos
      final List<String> productsPhotoIds = [];
      for (var i = 0; i < _productPhotos.length; i++) {
        final entry = _productPhotos[i];
        if (entry.file != null) {
          final productsAlt = 'Dealer Product Photo ${i + 1} for dealer $_selectedDealerId';
          final id = await _uploadPhoto(entry.file!, productsAlt, 'dealerproducts');
          if (id == null) throw Exception('Failed to upload Dealer Product Photo ${i + 1}.');
          productsPhotoIds.add(id);
        } else if (entry.mediaId != null && entry.mediaId!.isNotEmpty) {
          productsPhotoIds.add(entry.mediaId!);
        }
      }

      // 4. Compile Bills list
      final List<Map<String, dynamic>> billsData = [];
      for (var i = 0; i < _billControllers.length; i++) {
        final val = double.tryParse(_billControllers[i].text) ?? 0.0;
        final invNum = _invoiceNumberControllers[i].text.trim();
        billsData.add({
          'amount': val,
          'invoiceNumber': invNum,
        });
      }

      // 5. Compile Raw Materials List
      final List<Map<String, dynamic>> rawMaterialsListData = [];
      for (var entry in _selectedRawMaterialQuantities.entries) {
        final id = entry.key;
        final data = entry.value;

        String? itemPhotoMediaId = data['existingPhotoId']?.toString();
        final File? itemPhotoFile = data['photoFile'] as File?;
        if (itemPhotoFile != null && itemPhotoFile.existsSync()) {
          final altText = 'Raw Material Item Photo for product $id';
          itemPhotoMediaId = await _uploadPhoto(itemPhotoFile, altText, 'rawmaterialitem');
        }

        final itemMap = <String, dynamic>{
          'rawMaterial': id,
          'quantity': data['quantity'] ?? 0.0,
          'totalAmount': data['totalAmount'] ?? 0.0,
        };
        if (itemPhotoMediaId != null && itemPhotoMediaId.isNotEmpty) {
          itemMap['photo'] = itemPhotoMediaId;
        }

        rawMaterialsListData.add(itemMap);
      }

      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final String? editBillId = _isEditMode
          ? (widget.existingBillId?.trim().isNotEmpty == true
              ? widget.existingBillId!.trim()
              : _extractRelId(_loadedExistingBill))
          : null;

      late final http.Response response;
      if (editBillId != null) {
        final Map<String, dynamic> patchPayload = {
          'dealer': _selectedDealerId,
          'bills': billsData,
          'total': _calculateTotal(),
          'billCopyPhoto': billCopyId,
          'deliveryPersonPhoto': deliveryPersonId,
          'productsPhoto': productsPhotoIds,
          'rawMaterialsList': rawMaterialsListData,
        };

        final existingVer = _loadedExistingBill?['verification'];
        if (existingVer is Map) {
          final updatedVer = Map<String, dynamic>.from(existingVer);
          for (final stepKey in ['manager', 'watcher', 'accountant']) {
            final stepVal = updatedVer[stepKey];
            if (stepVal is Map && stepVal['status']?.toString() == 'rejected') {
              final stepCopy = Map<String, dynamic>.from(stepVal);
              stepCopy['status'] = 'pending';
              updatedVer[stepKey] = stepCopy;
            }
          }
          updatedVer['overallStatus'] = 'pending';
          patchPayload['verification'] = updatedVer;
        }

        response = await http.patch(
          Uri.parse('${ApiService.baseUrl}/raw-material-billings/$editBillId'),
          headers: headers,
          body: jsonEncode(patchPayload),
        );
      } else {
        final payload = {
          'dealer': _selectedDealerId,
          'company': companyId,
          'bills': billsData,
          'total': _calculateTotal(),
          'billCopyPhoto': billCopyId,
          'deliveryPersonPhoto': deliveryPersonId,
          'productsPhoto': productsPhotoIds,
          'rawMaterialsList': rawMaterialsListData,
          'date': DateTime.now().toUtc().toIso8601String(),
          'createdBy': userId,
          'createdByName': userName ?? 'Unknown',
          'createdByRole': userRole ?? 'storekeeper',
        };

        response = await http.post(
          Uri.parse('${ApiService.baseUrl}/raw-material-billings'),
          headers: headers,
          body: jsonEncode(payload),
        );
      }

      if (response.statusCode == 201 || response.statusCode == 200) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                editBillId != null
                    ? 'Raw Material Bill updated & resubmitted!'
                    : 'Raw Material Billing submitted successfully!',
              ),
              backgroundColor: Colors.green,
            ),
          );
          Navigator.pop(context, true);
        }
      } else {
        throw Exception('Server returned ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Submission failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      setState(() => _isSubmitting = false);
    }
  }

  Widget _buildPhotoSlotWidget(_PhotoSlot slot) {
    final hasPhoto = slot.hasPhoto;
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              slot.label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: hasPhoto
                      ? Container(
                          height: 120,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: slot.file != null
                                ? Image.file(
                                    slot.file!,
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                  )
                                : (slot.url != null
                                    ? Image.network(
                                        slot.url!,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        errorBuilder: (_, __, ___) => const Center(
                                          child: Icon(Icons.image, color: Colors.grey, size: 36),
                                        ),
                                      )
                                    : const Center(
                                        child: Icon(Icons.check_circle_outline, color: Colors.teal, size: 36),
                                      )),
                          ),
                        )
                      : OutlinedButton.icon(
                          onPressed: () => _capturePhoto(slot),
                          icon: const Icon(Icons.camera_alt),
                          label: Text('Take ${slot.label}'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                ),
                if (hasPhoto) ...[
                  const SizedBox(width: 12),
                  Column(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.refresh, color: Colors.blue),
                        onPressed: () => _capturePhoto(slot),
                        tooltip: 'Retake',
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                        onPressed: () => _removePhoto(slot),
                        tooltip: 'Remove',
                      ),
                    ],
                  )
                ]
              ],
            )
          ],
        ),
      ),
    );
  }

  Future<void> _navigateToRawMaterialSelection() async {
    final Map<String, Map<String, dynamic>>? result = await Navigator.push<Map<String, Map<String, dynamic>>>(
      context,
      MaterialPageRoute(
        builder: (context) => RawMaterialSelectionPage(
          products: _products,
          initialData: _selectedRawMaterialQuantities,
        ),
      ),
    );
    if (result != null) {
      setState(() {
        _selectedRawMaterialQuantities = result;
        _selectedProductIds = result.keys.toList();
      });
    }
  }

  Widget _buildProductSelector() {
    if (_selectedDealerId == null) {
      return const SizedBox.shrink();
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Raw Materials',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            if (_isLoadingProducts)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(8.0),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_products.isEmpty)
              const Text(
                'No raw materials associated with this dealer.',
                style: TextStyle(color: Colors.grey, fontSize: 14),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: _navigateToRawMaterialSelection,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _selectedProductIds.isEmpty
                                  ? 'Select raw materials'
                                  : '${_selectedProductIds.length} raw materials selected',
                              style: TextStyle(
                                color: _selectedProductIds.isEmpty ? Colors.grey : Colors.black87,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down, color: Colors.grey),
                        ],
                      ),
                    ),
                  ),
                  if (_selectedProductIds.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 52,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _selectedProductIds.map((id) {
                            final data = _selectedRawMaterialQuantities[id];
                            final product = _products.firstWhere(
                              (p) => p['id'] == id,
                              orElse: () => {'name': data?['name'] ?? 'Raw Material'},
                            );
                            final qty = data?['quantity'] ?? 0.0;
                            final amt = data?['totalAmount'] ?? 0.0;
                            final hasItemPhoto = data?['photoFile'] != null ||
                                (data?['existingPhotoId'] != null &&
                                    data!['existingPhotoId'].toString().isNotEmpty);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8.0),
                              child: Chip(
                                avatar: hasItemPhoto ? const Icon(Icons.camera_alt, size: 16, color: Colors.teal) : null,
                                label: Text('${product['name']} (Qty: $qty, ₹$amt)'),
                                onDeleted: () {
                                  setState(() {
                                    _selectedProductIds.remove(id);
                                    _selectedRawMaterialQuantities.remove(id);
                                  });
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isReupdateLocked =
        _isEditMode && _loadedExistingBill != null && !_isBillCurrentlyRejected;
    final String liveStatus = _liveTargetStatusLabel;
    final String targetRole = _resolvedRejectedByLabel ?? 'Verification';
    final bool isApproved = liveStatus == 'Approved';

    return CommonScaffold(
      title: _isEditMode
          ? (isReupdateLocked ? 'Raw Material Bill ($liveStatus)' : 'Update Raw Material Bill')
          : 'Raw Material Billing',
      body: _isLoadingExistingBill
          ? const Center(child: CircularProgressIndicator())
          : Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AbsorbPointer(
              absorbing: isReupdateLocked,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isReupdateLocked)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isApproved
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isApproved
                                ? const Color(0xFF6EE7B7)
                                : const Color(0xFFFCD34D),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isApproved
                                  ? Icons.verified_rounded
                                  : Icons.hourglass_top_rounded,
                              color: isApproved
                                  ? const Color(0xFF047857)
                                  : const Color(0xFFB45309),
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$targetRole Status: $liveStatus',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: isApproved
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF92400E),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    'Already re-updated by user. Re-opening or editing again is locked.',
                                    style: TextStyle(
                                      color: Color(0xFF374151),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_isEditMode &&
                        !isReupdateLocked &&
                        (_resolvedRejectionReason != null &&
                            _resolvedRejectionReason!.trim().isNotEmpty))
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFCA5A5), width: 1.2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _resolvedRejectedByLabel != null &&
                                          _resolvedRejectedByLabel!.trim().isNotEmpty
                                      ? 'Rejected by ${_resolvedRejectedByLabel!}'
                                      : 'Bill Rejected — Please Review & Update',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF991B1B),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _resolvedRejectionReason!,
                            style: const TextStyle(
                              color: Color(0xFF1F2937),
                              fontSize: 13.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  // Dealer Dropdown card
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Select Raw Material Dealer',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            key: ValueKey(_selectedDealerId),
                            initialValue: _selectedDealerId,
                            isExpanded: true,
                            hint: _isLoadingDealers
                                ? const Text('Loading dealers...', overflow: TextOverflow.ellipsis)
                                : const Text('Select a raw material dealer', overflow: TextOverflow.ellipsis),
                            items: _dealers.map((dealer) {
                              return DropdownMenuItem<String>(
                                value: dealer['id'],
                                child: Text(
                                  dealer['name'],
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: _isLoadingDealers
                                ? null
                                : (val) {
                                    setState(() {
                                      _selectedDealerId = val;
                                      _selectedProductIds = [];
                                      _selectedRawMaterialQuantities = {};
                                      _products = [];
                                    });
                                    if (val != null) {
                                      _fetchProducts(val);
                                    }
                                  },
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.business_outlined),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            ),
                            validator: (val) => val == null ? 'Raw material dealer selection is required' : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  _selectedDealerId == null ? const SizedBox.shrink() : const SizedBox(height: 16),
                  _buildProductSelector(),
                  const SizedBox(height: 16),

                  // Bill copy entries card
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Bill Amount Entries',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                              TextButton.icon(
                                onPressed: _addBillField,
                                icon: const Icon(Icons.add),
                                label: const Text('Add Bill'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _billControllers.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              return Row(
                                children: [
                                  Expanded(
                                    flex: 1,
                                    child: TextFormField(
                                      controller: _invoiceNumberControllers[index],
                                      decoration: InputDecoration(
                                        labelText: 'Inv No.',
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                      ),
                                      validator: (val) {
                                        if (val == null || val.trim().isEmpty) return 'Required';
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 1,
                                    child: TextFormField(
                                      controller: _billControllers[index],
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: 'Amount',
                                        prefixText: '₹ ',
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                      ),
                                      validator: (val) {
                                        if (val == null || val.isEmpty) return 'Required';
                                        final num = double.tryParse(val);
                                        if (num == null) return 'Invalid';
                                        if (num <= 0) return 'Must be > 0';
                                        return null;
                                      },
                                    ),
                                  ),
                                  if (_billControllers.length > 1) ...[
                                    const SizedBox(width: 4),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      onPressed: () => _removeBillField(index),
                                      tooltip: 'Remove entry',
                                    )
                                  ]
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Photo slots
                  _buildPhotoSlotWidget(_billCopySlot),
                  const SizedBox(height: 16),
                  _buildPhotoSlotWidget(_deliveryPersonSlot),
                  const SizedBox(height: 16),
                  _buildProductPhotosWidget(),
                  const SizedBox(height: 24),

                  // Total amount and submit card
                  Card(
                    elevation: 4,
                    color: Colors.teal.shade50,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  'Total Billing Amount:',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.black54),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '₹ ${_calculateTotal().toStringAsFixed(2)}',
                                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.teal.shade900),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.teal.shade700,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: isReupdateLocked ? null : _submitBilling,
                              child: Text(
                                isReupdateLocked
                                    ? 'ALREADY RE-UPDATED ($targetRole: $liveStatus)'
                                    : (_isEditMode
                                        ? 'UPDATE & RESUBMIT BILL'
                                        : 'SUBMIT RAW MATERIAL BILLING'),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
          if (_isSubmitting)
            Container(
              color: Colors.black45,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(
                          'Uploading files & submitting...',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class RawMaterialSelectionPage extends StatefulWidget {
  final List<dynamic> products;
  final Map<String, Map<String, dynamic>> initialData;

  const RawMaterialSelectionPage({
    super.key,
    required this.products,
    required this.initialData,
  });

  @override
  State<RawMaterialSelectionPage> createState() => _RawMaterialSelectionPageState();
}

class _RawMaterialSelectionPageState extends State<RawMaterialSelectionPage> {
  final Map<String, double> _quantities = {};
  final Map<String, double> _amounts = {};
  final Map<String, File?> _productPhotoFiles = {};
  final Map<String, String?> _existingPhotoIds = {};
  final Map<String, String?> _existingPhotoUrls = {};
  final Map<String, TextEditingController> _qtyControllers = {};
  final Map<String, TextEditingController> _amtControllers = {};
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    // Restore previously selected data
    for (var entry in widget.initialData.entries) {
      final id = entry.key;
      final data = entry.value;
      _quantities[id] = (data['quantity'] is num) ? (data['quantity'] as num).toDouble() : 0.0;
      _amounts[id] = (data['totalAmount'] is num) ? (data['totalAmount'] as num).toDouble() : 0.0;
      if (data['photoFile'] is File) {
        _productPhotoFiles[id] = data['photoFile'] as File;
      }
      if (data['existingPhotoId'] != null && data['existingPhotoId'].toString().isNotEmpty) {
        _existingPhotoIds[id] = data['existingPhotoId'].toString();
      }
      if (data['existingPhotoUrl'] != null && data['existingPhotoUrl'].toString().isNotEmpty) {
        _existingPhotoUrls[id] = data['existingPhotoUrl'].toString();
      }
    }
    // Create controllers for all products
    for (var p in widget.products) {
      final id = p['id'] as String;
      final qty = _quantities[id];
      final amt = _amounts[id];
      _qtyControllers[id] = TextEditingController(text: qty != null && qty > 0 ? qty.toString() : '');
      _amtControllers[id] = TextEditingController(text: amt != null && amt > 0 ? amt.toString() : '');
    }
  }

  @override
  void dispose() {
    for (var ctrl in _qtyControllers.values) {
      ctrl.dispose();
    }
    for (var ctrl in _amtControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _capturePhotoForProduct(String id) async {
    if (await Permission.camera.request().isDenied) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera permission required')),
        );
      }
      return;
    }
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No camera found')),
        );
      }
      return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final XFile? photo = await Navigator.push<XFile>(
      context,
      MaterialPageRoute(
        builder: (context) => CameraPage(cameras: cameras),
        fullscreenDialog: true,
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    if (photo == null) return;

    final bytes = await photo.readAsBytes();
    final image = img_lib.decodeImage(bytes);
    if (image == null) return;
    final compressed = img_lib.encodeJpg(image, quality: 70);

    final tempDir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final tempFile = File('${tempDir.path}/rawmat_${id}_$timestamp.jpg');
    await tempFile.writeAsBytes(compressed);

    setState(() {
      _productPhotoFiles[id] = tempFile;
      _existingPhotoIds.remove(id);
      _existingPhotoUrls.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.products.where((p) {
      final name = p['name'].toString().toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Raw Materials'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              final result = <String, Map<String, dynamic>>{};
              bool hasInvalid = false;
              String? missingPhotoName;

              _quantities.forEach((id, qty) {
                final amt = _amounts[id] ?? 0.0;
                final hasLocalPhoto = _productPhotoFiles[id] != null && _productPhotoFiles[id]!.existsSync();
                final hasExistingPhoto = _existingPhotoIds[id] != null && _existingPhotoIds[id]!.isNotEmpty;
                if (qty <= 0.0) {
                  hasInvalid = true;
                } else if (!hasLocalPhoto && !hasExistingPhoto) {
                  final prod = widget.products.firstWhere((p) => p['id'] == id, orElse: () => {'name': 'Raw Material'});
                  missingPhotoName ??= prod['name']?.toString() ?? 'Product';
                } else {
                  result[id] = {
                    'quantity': qty,
                    'totalAmount': amt,
                    if (_productPhotoFiles[id] != null) 'photoFile': _productPhotoFiles[id],
                    if (_existingPhotoIds[id] != null) 'existingPhotoId': _existingPhotoIds[id],
                    if (_existingPhotoUrls[id] != null) 'existingPhotoUrl': _existingPhotoUrls[id],
                  };
                }
              });

              if (hasInvalid) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Please enter a quantity greater than 0 for all selected items.'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }

              if (missingPhotoName != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Photo is mandatory for "$missingPhotoName". Please capture a photo.'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }

              Navigator.pop(context, result);
            },
          )
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search raw materials...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(10.0)),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _searchQuery = val;
                });
              },
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No raw materials found'))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final product = filtered[index];
                      final id = product['id'] as String;
                      final isSelected = _quantities.containsKey(id);

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8.0),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Checkbox(
                                  value: isSelected,
                                  onChanged: (bool? checked) {
                                    setState(() {
                                      if (checked == true) {
                                        _quantities[id] = 0.0;
                                        _amounts[id] = 0.0;
                                        _qtyControllers[id]?.text = '';
                                        _amtControllers[id]?.text = '';
                                      } else {
                                        _quantities.remove(id);
                                        _amounts.remove(id);
                                        _productPhotoFiles.remove(id);
                                        _existingPhotoIds.remove(id);
                                        _existingPhotoUrls.remove(id);
                                        _qtyControllers[id]?.clear();
                                        _amtControllers[id]?.clear();
                                      }
                                    });
                                  },
                                ),
                                Expanded(
                                  child: Text(
                                    product['name'],
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                            if (isSelected)
                              Padding(
                                padding: const EdgeInsets.only(left: 12.0, right: 8.0, top: 4.0, bottom: 4.0),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 100,
                                        child: TextField(
                                          controller: _qtyControllers[id],
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: 'Qty',
                                            labelText: 'Quantity',
                                            isDense: true,
                                            border: OutlineInputBorder(),
                                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                          ),
                                          onChanged: (val) {
                                            final qty = double.tryParse(val) ?? 0.0;
                                            setState(() {
                                              _quantities[id] = qty;
                                            });
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 110,
                                        child: TextField(
                                          controller: _amtControllers[id],
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: 'Amount',
                                            labelText: 'Total Amount',
                                            isDense: true,
                                            prefixText: '₹ ',
                                            border: OutlineInputBorder(),
                                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                          ),
                                          onChanged: (val) {
                                            final amt = double.tryParse(val) ?? 0.0;
                                            setState(() {
                                              _amounts[id] = amt;
                                            });
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (_productPhotoFiles[id] != null ||
                                          (_existingPhotoIds[id] != null &&
                                              _existingPhotoIds[id]!.isNotEmpty)) ...[
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            GestureDetector(
                                              onTap: () => _capturePhotoForProduct(id),
                                              child: Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  border: Border.all(color: Colors.grey.shade400),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: ClipRRect(
                                                  borderRadius: BorderRadius.circular(8),
                                                  child: _productPhotoFiles[id] != null
                                                      ? Image.file(
                                                          _productPhotoFiles[id]!,
                                                          fit: BoxFit.cover,
                                                        )
                                                      : (_existingPhotoUrls[id] != null
                                                          ? Image.network(
                                                              _existingPhotoUrls[id]!,
                                                              fit: BoxFit.cover,
                                                              errorBuilder: (_, __, ___) => const Icon(
                                                                Icons.image,
                                                                size: 18,
                                                                color: Colors.teal,
                                                              ),
                                                            )
                                                          : const Icon(
                                                              Icons.check_circle,
                                                              size: 18,
                                                              color: Colors.teal,
                                                            )),
                                                ),
                                              ),
                                            ),
                                            Positioned(
                                              right: -6,
                                              top: -6,
                                              child: GestureDetector(
                                                onTap: () {
                                                  setState(() {
                                                    try {
                                                      _productPhotoFiles[id]?.deleteSync();
                                                    } catch (_) {}
                                                    _productPhotoFiles.remove(id);
                                                    _existingPhotoIds.remove(id);
                                                    _existingPhotoUrls.remove(id);
                                                  });
                                                },
                                                child: CircleAvatar(
                                                  radius: 9,
                                                  backgroundColor: Colors.red.withValues(alpha: 0.9),
                                                  child: const Icon(Icons.close, size: 10, color: Colors.white),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ] else ...[
                                        InkWell(
                                          onTap: () => _capturePhotoForProduct(id),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            height: 40,
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                            decoration: BoxDecoration(
                                              border: Border.all(color: Colors.red.shade400),
                                              borderRadius: BorderRadius.circular(8),
                                              color: Colors.red.shade50,
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.camera_alt, size: 18, color: Colors.red),
                                                SizedBox(width: 4),
                                                Text(
                                                  'Photo *',
                                                  style: TextStyle(fontSize: 11, color: Colors.red, fontWeight: FontWeight.bold),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
