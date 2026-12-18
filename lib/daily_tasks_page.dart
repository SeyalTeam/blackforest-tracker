import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'api_service.dart';
import 'attendance_flow_pages.dart';
import 'chef_cleaning_audit_dialog.dart';

class DailyTasksPage extends StatefulWidget {
  final String? attendanceId;
  final bool isMandatoryPunchOutGate;
  const DailyTasksPage({
    super.key,
    this.attendanceId,
    this.isMandatoryPunchOutGate = false,
  });

  @override
  State<DailyTasksPage> createState() => _DailyTasksPageState();
}

class _DailyTasksPageState extends State<DailyTasksPage> {
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = true;
  String? _attendanceId;
  List<Map<String, dynamic>> _tasks = [];
  final Set<String> _togglingTaskIds = {};
  String _filter = 'all'; // 'all' | 'pending' | 'completed'

  @override
  void initState() {
    super.initState();
    _attendanceId = widget.attendanceId;
    _fetchTasks();
  }

  Future<void> _fetchTasks() async {
    setState(() => _isLoading = true);
    try {
      final res = await ApiService.instance.fetchMyDailyTasks();
      if (res['success'] == true && res['tasks'] is List) {
        if (mounted) {
          setState(() {
            if (res['attendanceId'] != null) {
              _attendanceId = res['attendanceId'].toString();
            }
            _tasks = List<Map<String, dynamic>>.from(
              (res['tasks'] as List)
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .where(
                    (t) =>
                        (t['frequency']?.toString() ?? '').toLowerCase().trim() !=
                        'random',
                  ),
            );
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading daily tasks: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load tasks: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _isTaskYes(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    if (status == 'yes') return true;
    if (status == null && task['completed'] == true) return true;
    return false;
  }

  bool _isTaskNo(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    return status == 'no';
  }

  bool _isTaskNoComplaint(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    return status == 'no_complaint';
  }

  bool _isTaskAnswered(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    if (status != null && status.isNotEmpty) return true;
    if (task['completed'] == true) return true;
    return false;
  }

  Widget _buildTaskIconWidget(Map<String, dynamic> task) {
    final title = task['title']?.toString() ?? '';
    final desc = task['description']?.toString() ?? '';
    final iconField = task['icon']?.toString().trim() ?? '';

    String emoji = '';
    if (iconField.isNotEmpty) {
      switch (iconField) {
        case 'smile':
          final lowerCase = '$title $desc'.toLowerCase();
          if (lowerCase.contains('தயாரா') || lowerCase.contains('ready') || lowerCase.contains('smile') || lowerCase.contains('மனநிலை')) {
            emoji = '😊';
          }
          break;
        case 'brain':
          emoji = '🧠';
          break;
        case 'cleaning':
          emoji = '🧹';
          break;
        case 'settings':
          emoji = '⚙️';
          break;
        case 'complaint':
          emoji = '💬';
          break;
        case 'team':
          emoji = '👥';
          break;
        case 'checklist':
          emoji = '📋';
          break;
        case 'hygiene':
          emoji = '🧼';
          break;
        case 'cash':
          emoji = '💰';
          break;
        case 'inventory':
          emoji = '📦';
          break;
        case 'time':
          emoji = '⏰';
          break;
        case 'uniform':
          emoji = '⭐';
          break;
        case 'food':
          emoji = '🍲';
          break;
        case 'cake':
          emoji = '🎂';
          break;
        default:
          emoji = iconField;
      }
    }

    if (emoji.isEmpty) {
      final lower = '$title $desc'.toLowerCase();
      if (lower.contains('தயாரா') || lower.contains('ready') || lower.contains('work') || lower.contains('வேலைக்கு')) {
        emoji = '😊';
      } else if (lower.contains('மனநிலை') || lower.contains('mind') || lower.contains('mental') || lower.contains('brain')) {
        emoji = '🧠';
      } else if (lower.contains('complaint') || lower.contains('புகார்') || lower.contains('customer') || lower.contains('வாடிக்கையாளர்')) {
        emoji = '💬';
      } else if (lower.contains('clean') || lower.contains('neat') || lower.contains('sweep') || lower.contains('தூய்மை') || lower.contains('சுத்தம்')) {
        emoji = '🧹';
      } else if (lower.contains('equipment') || lower.contains('machine') || lower.contains('கருவி') || lower.contains('maintain')) {
        emoji = '⚙️';
      } else if (lower.contains('team') || lower.contains('support') || lower.contains('குழு') || lower.contains('உதவி')) {
        emoji = '👥';
      } else if (lower.contains('stock') || lower.contains('inventory') || lower.contains('பொருட்கள்')) {
        emoji = '📦';
      } else if (lower.contains('cash') || lower.contains('bill') || lower.contains('money') || lower.contains('பணம்')) {
        emoji = '💰';
      } else if (lower.contains('kitchen') || lower.contains('food') || lower.contains('cake') || lower.contains('சமையல்')) {
        emoji = '🍲';
      } else {
        emoji = '📋';
      }
    }

    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFE5D4FF)),
      ),
      alignment: Alignment.center,
      child: Text(
        emoji,
        style: const TextStyle(fontSize: 18),
      ),
    );
  }

  Future<void> _handleTaskAction(Map<String, dynamic> task, String targetStatus) async {
    final taskId = task['id']?.toString() ?? '';
    final currentStatus = task['status']?.toString();
    final requiresPhoto = task['requiresPhoto'] == true;

    if (currentStatus == targetStatus) {
      return;
    }

    if (targetStatus == 'yes') {
      if (requiresPhoto) {
        final freq = (task['frequency']?.toString() ?? '').toLowerCase().trim();
        final isMultiple = task['allowMultiplePhotos'] == true;
        if (freq == 'random' || isMultiple) {
          ChefCleaningAuditDialog.show(
            context,
            task: task,
            onCompleted: _fetchTasks,
          );
        } else {
          _showPhotoProofSheet(task);
        }
      } else {
        await _updateTaskStatus(taskId, 'yes');
      }
    } else if (targetStatus == 'no') {
      // Direct update to 'no' - no photo required!
      await _updateTaskStatus(taskId, 'no');
    } else if (targetStatus == 'no_complaint') {
      await _updateTaskStatus(taskId, 'no_complaint');
    }
  }

  Future<void> _updateTaskStatus(
    String taskId,
    String targetStatus, {
    String? photoId,
    String? photoUrl,
    String? notes,
  }) async {
    if (_togglingTaskIds.contains(taskId)) return;

    final index = _tasks.indexWhere((t) => t['id']?.toString() == taskId);
    if (index == -1) return;

    final previousStatus = _tasks[index]['status']?.toString();
    final previousCompleted = _tasks[index]['completed'] == true;
    final previousCompletedAt = _tasks[index]['completedAt'];
    final previousPhotoUrl = _tasks[index]['photoUrl'];

    final bool targetCompleted = targetStatus == 'yes' || targetStatus == 'no_complaint';

    // Optimistic UI update
    setState(() {
      _togglingTaskIds.add(taskId);
      _tasks[index]['status'] = targetStatus;
      _tasks[index]['completed'] = targetCompleted;
      _tasks[index]['completedAt'] = DateTime.now().toIso8601String();
      if (photoId != null) _tasks[index]['photo'] = photoId;
      if (photoUrl != null) _tasks[index]['photoUrl'] = photoUrl;
      if (notes != null) _tasks[index]['notes'] = notes;
    });

    try {
      final res = await ApiService.instance.toggleDailyTask(
        taskId: taskId,
        status: targetStatus,
        completed: targetCompleted,
        photoId: photoId,
        photoUrl: photoUrl,
        notes: notes,
      );

      if (res['success'] != true) {
        // Revert on failure
        if (mounted) {
          setState(() {
            final idx = _tasks.indexWhere((t) => t['id']?.toString() == taskId);
            if (idx != -1) {
              _tasks[idx]['status'] = previousStatus;
              _tasks[idx]['completed'] = previousCompleted;
              _tasks[idx]['completedAt'] = previousCompletedAt;
              _tasks[idx]['photoUrl'] = previousPhotoUrl;
            }
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to update task status in database.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error updating task: $e');
      if (mounted) {
        setState(() {
          final idx = _tasks.indexWhere((t) => t['id']?.toString() == taskId);
          if (idx != -1) {
            _tasks[idx]['status'] = previousStatus;
            _tasks[idx]['completed'] = previousCompleted;
            _tasks[idx]['completedAt'] = previousCompletedAt;
            _tasks[idx]['photoUrl'] = previousPhotoUrl;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update task: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _togglingTaskIds.remove(taskId);
        });
      }
    }
  }

  void _showPhotoProofSheet(Map<String, dynamic> task) {
    final taskId = task['id']?.toString() ?? '';
    final title = task['title']?.toString() ?? 'Task';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        File? capturedImage;
        bool isSubmitting = false;
        final notesController = TextEditingController();

        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> pickImage(ImageSource source) async {
              try {
                final XFile? file = await _picker.pickImage(
                  source: source,
                  imageQuality: 80,
                  maxWidth: 1600,
                );
                if (file != null) {
                  setSheetState(() {
                    capturedImage = File(file.path);
                  });
                }
              } catch (e) {
                debugPrint('Error capturing photo: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Could not access camera/gallery: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            }

            Future<void> submit() async {
              if (capturedImage == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Please take a photo before completing this task.'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }

              setSheetState(() => isSubmitting = true);
              try {
                // 1. Upload photo to media collection
                final uploadRes = await ApiService.instance.uploadTaskProofImage(capturedImage!);
                final photoId = uploadRes['id']?.toString();
                final photoUrl = uploadRes['url']?.toString();

                // 2. Toggle task complete with photo proof
                final res = await ApiService.instance.toggleDailyTask(
                  taskId: taskId,
                  status: 'yes',
                  completed: true,
                  photoId: photoId,
                  photoUrl: photoUrl,
                  notes: notesController.text.trim().isNotEmpty ? notesController.text.trim() : null,
                );

                if (res['success'] == true) {
                  if (mounted) {
                    setState(() {
                      final idx = _tasks.indexWhere((t) => t['id']?.toString() == taskId);
                      if (idx != -1) {
                        _tasks[idx]['status'] = 'yes';
                        _tasks[idx]['completed'] = true;
                        _tasks[idx]['completedAt'] = DateTime.now().toIso8601String();
                        _tasks[idx]['photo'] = photoId;
                        _tasks[idx]['photoUrl'] = photoUrl;
                        if (notesController.text.trim().isNotEmpty) {
                          _tasks[idx]['notes'] = notesController.text.trim();
                        }
                      }
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Row(
                          children: [
                            const Icon(Icons.check_circle, color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Task "$title" completed with photo proof!')),
                          ],
                        ),
                        backgroundColor: Colors.green[700],
                      ),
                    );
                  }
                } else {
                  throw Exception(res['message'] ?? 'Failed to update task completion');
                }
              } catch (e) {
                debugPrint('Error uploading task photo: $e');
                if (context.mounted) {
                  setSheetState(() => isSubmitting = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Upload failed: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            }

            final bottomInset = MediaQuery.of(context).viewInsets.bottom;

            return Container(
              padding: EdgeInsets.only(
                top: 20,
                left: 20,
                right: 20,
                bottom: 20 + bottomInset,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Handle bar
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Header
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.camera_alt_rounded,
                            color: Colors.amber,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Photo Proof Required',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[700],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Photo Area
                    if (capturedImage != null) ...[
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.file(
                              capturedImage!,
                              height: 220,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: CircleAvatar(
                              backgroundColor: Colors.black54,
                              radius: 18,
                              child: IconButton(
                                icon: const Icon(Icons.delete, color: Colors.white, size: 18),
                                padding: EdgeInsets.zero,
                                onPressed: isSubmitting
                                    ? null
                                    : () => setSheetState(() => capturedImage = null),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: isSubmitting ? null : () => pickImage(ImageSource.camera),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Retake with Camera'),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: isSubmitting ? null : () => pickImage(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library, size: 16),
                            label: const Text('Gallery'),
                          ),
                        ],
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AttendanceFlowTheme.magenta.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.add_a_photo_rounded,
                                size: 36,
                                color: AttendanceFlowTheme.magenta,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Take photo proof of completed work',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Camera capture is required to verify this task.',
                              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => pickImage(ImageSource.camera),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AttendanceFlowTheme.magenta,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    elevation: 0,
                                  ),
                                  icon: const Icon(Icons.camera_alt, size: 18),
                                  label: const Text(
                                    'Open Camera',
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                OutlinedButton.icon(
                                  onPressed: () => pickImage(ImageSource.gallery),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.photo_library, size: 18),
                                  label: const Text('Gallery'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Notes (optional)
                    TextField(
                      controller: notesController,
                      enabled: !isSubmitting,
                      decoration: InputDecoration(
                        hintText: 'Notes / Remarks (optional)',
                        hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        filled: true,
                        fillColor: Colors.grey[50],
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Submit button
                    ElevatedButton(
                      onPressed: (capturedImage == null || isSubmitting) ? null : submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green[700],
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey[300],
                        disabledForegroundColor: Colors.grey[500],
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Verify & Mark Completed',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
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

  void _showImagePreviewDialog(String imageUrl, String title) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.photo, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
              child: Container(
                color: Colors.black,
                constraints: const BoxConstraints(maxHeight: 500),
                child: InteractiveViewer(
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return const SizedBox(
                        height: 250,
                        child: Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) => const SizedBox(
                      height: 200,
                      child: Center(
                        child: Text(
                          'Failed to load image',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalCount = _tasks.length;
    final answeredCount = _tasks.where(_isTaskAnswered).length;
    final yesCount = _tasks.where(_isTaskYes).length;
    final noCount = _tasks.where(_isTaskNo).length;
    final pendingCount = totalCount - answeredCount;

    List<Map<String, dynamic>> displayedTasks = _tasks;
    if (_filter == 'pending') {
      displayedTasks = displayedTasks.where((t) => !_isTaskAnswered(t)).toList();
    } else if (_filter == 'yes' || _filter == 'completed') {
      displayedTasks = displayedTasks.where(_isTaskYes).toList();
    } else if (_filter == 'no') {
      displayedTasks = displayedTasks.where(_isTaskNo).toList();
    }

    final todayFormatted = DateFormat('EEEE, d MMMM yyyy').format(DateTime.now());

    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgTop,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IFoodzBrandTitle(fontSize: 21),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: AttendanceFlowTheme.magenta.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                ),
              ),
              child: const Text(
                'My Tasks',
                style: TextStyle(
                  color: Color(0xFFFBCFE8),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        centerTitle: false,
        backgroundColor: AttendanceFlowTheme.bgTop,
        foregroundColor: Colors.white,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.2),
          ),
        ),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AttendanceFlowTheme.pinkGlow,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _fetchTasks,
            tooltip: 'Refresh tasks',
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: AttendanceFlowTheme.pageGradient,
        child: RefreshIndicator(
          color: AttendanceFlowTheme.pinkGlow,
          onRefresh: _fetchTasks,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.isMandatoryPunchOutGate) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: pendingCount > 0
                          ? const Color(0xFFFFF7ED)
                          : const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: pendingCount > 0
                            ? const Color(0xFFFB923C)
                            : const Color(0xFF34D399),
                        width: 1.4,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              pendingCount > 0
                                  ? Icons.assignment_late_rounded
                                  : Icons.check_circle_rounded,
                              color: pendingCount > 0
                                  ? const Color(0xFFEA580C)
                                  : const Color(0xFF059669),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                pendingCount > 0
                                    ? 'Tasks Required Before Punch Out'
                                    : 'All Tasks Completed!',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: pendingCount > 0
                                      ? const Color(0xFF9A3412)
                                      : const Color(0xFF065F46),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          pendingCount > 0
                              ? 'Complete all $pendingCount pending task(s) below, then return and tap Punch Out again to finish your work.'
                              : 'You have answered all tasks. Return to your profile and tap Punch Out again to complete your duty.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: pendingCount > 0
                                ? const Color(0xFF7C2D12)
                                : const Color(0xFF047857),
                          ),
                        ),
                        if (pendingCount == 0 && !_isLoading) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => Navigator.pop(context, true),
                              icon: const Icon(Icons.logout_rounded, size: 18),
                              label: const Text(
                                'Return & Tap Punch Out',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // 1. DATE & SUMMARY HERO CARD
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF4C0E6E), Color(0xFFD90479)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.55),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                      BoxShadow(
                        color: AttendanceFlowTheme.magenta.withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_rounded,
                            color: Color(0xFFFDE047),
                            size: 13,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              todayFormatted,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  totalCount == 0
                                      ? 'Daily Tasks'
                                      : '$yesCount Yes • $noCount No • $pendingCount Pending',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  totalCount == 0
                                      ? '0 Tasks'
                                      : (answeredCount == totalCount
                                          ? 'All $totalCount Answered ✓'
                                          : '$answeredCount / $totalCount Answered'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              totalCount == 0
                                  ? '0%'
                                  : '${((answeredCount / totalCount) * 100).round()}%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: totalCount > 0 ? (answeredCount / totalCount) : 0.0,
                          minHeight: 6,
                          backgroundColor: Colors.white.withValues(alpha: 0.22),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFFFACC15),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 2. FILTER TABS (All | Pending | Yes | No)
                if (totalCount > 0) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('All', 'all', totalCount),
                        const SizedBox(width: 8),
                        _buildFilterChip('Pending', 'pending', pendingCount),
                        const SizedBox(width: 8),
                        _buildFilterChip('Yes', 'yes', yesCount),
                        const SizedBox(width: 8),
                        _buildFilterChip('No', 'no', noCount),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else
                  const SizedBox(height: 4),

                // 3. TASK LIST OR EMPTY STATE
                if (_isLoading && _tasks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AttendanceFlowTheme.pinkGlow,
                      ),
                    ),
                  )
                else if (_tasks.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 38,
                      horizontal: 20,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFFFFF), Color(0xFFF5EEFF)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE5D4FF)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.32),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AttendanceFlowTheme.magenta.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.task_alt_rounded,
                            size: 40,
                            color: AttendanceFlowTheme.magenta,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'No Tasks Found',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF210A3A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'There are no active tasks assigned to your role or profile today.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF5B4378),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (displayedTasks.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFFFFF), Color(0xFFF5EEFF)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE5D4FF)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'No $_filter tasks',
                        style: const TextStyle(
                          color: Color(0xFF4C356A),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: displayedTasks.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final task = displayedTasks[index];
                      final taskId = task['id']?.toString() ?? '';
                      final isYes = _isTaskYes(task);
                      final isNo = _isTaskNo(task);
                      final isNoComplaint = _isTaskNoComplaint(task);
                      final isAnswered = _isTaskAnswered(task);
                      final isToggling = _togglingTaskIds.contains(taskId);
                      final title = task['title']?.toString() ?? 'Task';
                      final desc = task['description']?.toString() ?? '';
                      final hasComplaintOption =
                          title.toLowerCase().contains('complaint') ||
                          title.contains('புகார்') ||
                          desc.toLowerCase().contains('complaint') ||
                          desc.contains('புகார்');
                      final customYes = task['yesText']?.toString().trim();
                      final yesButtonText =
                          (customYes != null && customYes.isNotEmpty && customYes.length <= 8)
                              ? customYes
                              : 'Yes';

                      final List<Color> cardGradientColors = isYes
                          ? const [Color(0xFFFFFFFF), Color(0xFFECFDF5)]
                          : (isNo
                              ? const [Color(0xFFFFFFFF), Color(0xFFFFF1F2)]
                              : (isNoComplaint
                                  ? const [Color(0xFFFFFFFF), Color(0xFFF0F9FF)]
                                  : const [Color(0xFFFFFFFF), Color(0xFFF5EEFF)]));

                      final Color cardBorderColor = isYes
                          ? const Color(0xFF6EE7B7)
                          : (isNo
                              ? const Color(0xFFFDA4AF)
                              : (isNoComplaint
                                  ? const Color(0xFF7DD3FC)
                                  : const Color(0xFFE5D4FF)));

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: cardGradientColors,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.12),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                          border: Border.all(
                            color: cardBorderColor,
                            width: isAnswered ? 1.5 : 1.1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _buildTaskIconWidget(task),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: isYes
                                          ? const Color(0xFF15803D)
                                          : (isNo
                                              ? const Color(0xFFB91C1C)
                                              : const Color(0xFF210A3A)),
                                      height: 1.25,
                                    ),
                                  ),
                                  if (desc.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      desc,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF5B4378),
                                        height: 1.25,
                                      ),
                                    ),
                                  ],
                                  if (task['requiresPhoto'] == true) ...[
                                    const SizedBox(height: 3),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.camera_alt_rounded,
                                          size: 10,
                                          color: Color(0xFFEA580C),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          task['allowMultiplePhotos'] == true
                                              ? 'பல புகைப்படங்கள்'
                                              : 'புகைப்படம்',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFFEA580C),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Right-aligned single-line Yes / No controls
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isYes &&
                                    task['photoUrl'] != null &&
                                    task['photoUrl'].toString().isNotEmpty) ...[
                                  IconButton(
                                    icon: const Icon(
                                      Icons.photo_camera_rounded,
                                      size: 18,
                                      color: Color(0xFF16A34A),
                                    ),
                                    tooltip: 'View Photo Proof',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    onPressed: () => _showImagePreviewDialog(
                                      task['photoUrl'].toString(),
                                      title,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                _buildActionPillButton(
                                  label: yesButtonText,
                                  isSelected: isYes,
                                  isMuted: isNo,
                                  isLoading: isToggling && isYes,
                                  activeBg: const Color(0xFF16A34A),
                                  mutedBg: const Color(0xFFDCFCE7),
                                  mutedFg: const Color(0xFF15803D),
                                  mutedBorder: const Color(0xFF86EFAC),
                                  onTap: isToggling
                                      ? null
                                      : () => _handleTaskAction(task, 'yes'),
                                ),
                                const SizedBox(width: 5),
                                _buildActionPillButton(
                                  label: 'No',
                                  isSelected: isNo,
                                  isMuted: !isNo,
                                  isLoading: isToggling && isNo,
                                  activeBg: const Color(0xFFDC2626),
                                  mutedBg: const Color(0xFFFEE2E2),
                                  mutedFg: const Color(0xFFDC2626),
                                  mutedBorder: const Color(0xFFFECACA),
                                  onTap: isToggling
                                      ? null
                                      : () => _handleTaskAction(task, 'no'),
                                ),
                                if (hasComplaintOption) ...[
                                  const SizedBox(width: 5),
                                  _buildActionPillButton(
                                    label: 'None',
                                    isSelected: isNoComplaint,
                                    isMuted: !isNoComplaint,
                                    isLoading: isToggling && isNoComplaint,
                                    activeBg: const Color(0xFF0284C7),
                                    mutedBg: const Color(0xFFE0F2FE),
                                    mutedFg: const Color(0xFF0284C7),
                                    mutedBorder: const Color(0xFFBAE6FD),
                                    fontSize: 11,
                                    onTap: isToggling
                                        ? null
                                        : () => _handleTaskAction(
                                              task,
                                              'no_complaint',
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
          ),
        ),
      ),
    );
  }

  Widget _buildActionPillButton({
    required String label,
    required bool isSelected,
    required bool isMuted,
    required bool isLoading,
    required Color activeBg,
    required Color mutedBg,
    required Color mutedFg,
    required Color mutedBorder,
    required VoidCallback? onTap,
    double fontSize = 11.5,
  }) {
    final bool fillSolid = !isMuted || isSelected;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: fillSolid ? activeBg : mutedBg,
            borderRadius: BorderRadius.circular(8),
            border: fillSolid ? null : Border.all(color: mutedBorder, width: 1),
            boxShadow: fillSolid
                ? [
                    BoxShadow(
                      color: activeBg.withValues(alpha: 0.22),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              isLoading
                  ? const SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: fillSolid ? Colors.white : mutedFg,
                        fontWeight: FontWeight.w800,
                        fontSize: fontSize,
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, int count) {
    final isSelected = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: isSelected
              ? const LinearGradient(
                  colors: [Color(0xFFC0066E), Color(0xFFEC1D8B)],
                )
              : const LinearGradient(
                  colors: [Color(0xFFFFFFFF), Color(0xFFF5EEFF)],
                ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? AttendanceFlowTheme.pinkGlow
                : const Color(0xFFE5D4FF),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.35)
                  : Colors.black.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : const Color(0xFF210A3A),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.24)
                    : const Color(0xFFE9D8FD),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? Colors.white : const Color(0xFF4C1D95),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

