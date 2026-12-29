import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'api_service.dart';
import 'home.dart';

class IFoodzBrandTitle extends StatelessWidget {
  final double fontSize;

  const IFoodzBrandTitle({super.key, this.fontSize = 26});

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
          shadows: const [
            Shadow(
              color: Color(0x88000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        children: const [
          TextSpan(
            text: 'i',
            style: TextStyle(color: Color(0xFFFACC15)),
          ),
          TextSpan(
            text: 'Foodz',
            style: TextStyle(color: Color(0xFFFF2E43)),
          ),
        ],
      ),
    );
  }
}

String formatRoleLabel(String? role) {
  final normalized = (role ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('_', '');
  switch (normalized) {
    case 'chef':
      return 'Chef';
    case 'kitchen':
      return 'Kitchen';
    case 'supervisor':
      return 'Supervisor';
    case 'driver':
      return 'Driver';
    case 'manager':
      return 'Manager';
    case 'storekeeper':
      return 'Store Keeper';
    case 'account':
    case 'accountant':
      return 'Accountant';
    case 'watcher':
      return 'Watcher';
    default:
      final cleaned = (role ?? '').trim();
      return cleaned.isEmpty ? 'Staff' : cleaned.toUpperCase();
  }
}

String resolveRoleAvatarAsset(String? role) {
  final normalized = (role ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('_', '');
  if (normalized == 'chef' || normalized == 'kitchen') {
    return 'assets/images/lady_chef_welcome.png';
  }
  return 'assets/images/lady_staff_welcome.png';
}

String resolveRoleAvatarName(String? role) {
  final normalized = (role ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('_', '');
  if (normalized == 'chef' || normalized == 'kitchen') {
    return 'Maya';
  }
  return 'Sarah';
}

String resolveRoleChatLabel(String? role, {bool uppercase = false}) {
  final label = 'Ask ${resolveRoleAvatarName(role)}';
  return uppercase ? label.toUpperCase() : label;
}

String buildTimeBasedGreeting(String name, DateTime time) {
  final hour = time.hour;
  final displayName = name.trim().isNotEmpty ? name.trim() : 'Team Member';
  if (hour >= 5 && hour < 12) return 'Good Morning,\n$displayName!';
  if (hour >= 12 && hour < 17) return 'Good Afternoon,\n$displayName!';
  if (hour >= 17 && hour < 21) return 'Good Evening,\n$displayName!';
  return 'Good Night,\n$displayName!';
}

class AttendanceFlowTheme {
  static const Color bgTop = Color(0xFF120521);
  static const Color bgMid = Color(0xFF270A3E);
  static const Color bgBottom = Color(0xFF3F0C57);
  static const Color cardDark = Color(0xFF230B38);
  static const Color magenta = Color(0xFFD90479);
  static const Color pinkGlow = Color(0xFFEC4899);
  static const Color purpleBorder = Color(0xFF9333EA);
  static const Color emerald = Color(0xFF22C55E);

  static const BoxDecoration pageGradient = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [bgTop, bgMid, bgBottom],
    ),
  );
}

class GlowingPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool isLoading;
  final bool enabled;
  final VoidCallback? onPressed;

  const GlowingPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.isLoading = false,
    this.enabled = true,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final active = enabled && !isLoading && onPressed != null;
    return Container(
      width: double.infinity,
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: active
            ? const LinearGradient(
                colors: [Color(0xFFC0066E), Color(0xFFEC1D8B)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              )
            : null,
        color: active ? null : Colors.white.withValues(alpha: 0.14),
        border: Border.all(
          color: active
              ? const Color(0xFFFF79C6).withValues(alpha: 0.75)
              : Colors.white.withValues(alpha: 0.2),
          width: 1.3,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: const Color(0xFFEC1D8B).withValues(alpha: 0.45),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: active ? onPressed : null,
          child: Center(
            child: isLoading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.4,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(
                          icon,
                          color: active ? Colors.white : Colors.white54,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          color: active ? Colors.white : Colors.white54,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Step 2: Shown immediately after a successful manual Punch-In.
class AttendanceCompletedPage extends StatelessWidget {
  final String employeeName;
  final String employeeRole;
  final String branchName;
  final DateTime punchInTime;
  final String? attendanceId;
  final String? punchInMediaId;
  final bool needsStartWork;

  const AttendanceCompletedPage({
    super.key,
    required this.employeeName,
    this.employeeRole = '',
    required this.branchName,
    required this.punchInTime,
    this.attendanceId,
    this.punchInMediaId,
    this.needsStartWork = true,
  });

  @override
  Widget build(BuildContext context) {
    final greeting = buildTimeBasedGreeting(employeeName, punchInTime);
    final timeStr = DateFormat('hh:mm a').format(punchInTime);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: AttendanceFlowTheme.pageGradient,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
              child: Column(
                children: [
                  const IFoodzBrandTitle(),
                  const SizedBox(height: 12),
                  Container(
                    width: 82,
                    height: 82,
                    decoration: BoxDecoration(
                      color: AttendanceFlowTheme.emerald.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AttendanceFlowTheme.emerald.withValues(alpha: 0.45),
                          blurRadius: 20,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: AttendanceFlowTheme.emerald,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Attendance\nCompleted!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                      height: 1.12,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Image.asset(
                              resolveRoleAvatarAsset(employeeRole),
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomCenter,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.restaurant_rounded,
                                color: Colors.white70,
                                size: 80,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 5,
                          child: Center(
                            child: Text(
                              '$greeting 👋',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.calendar_month_rounded,
                              color: Colors.white.withValues(alpha: 0.9),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'You are punched in for today.',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (branchName.isNotEmpty) ...[
                          const Divider(height: 20, color: Colors.white24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                color: Color(0xFFFDE047),
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  branchName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const Divider(height: 20, color: Colors.white24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.access_time_filled_rounded,
                              color: Colors.white.withValues(alpha: 0.85),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Punch In: $timeStr',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AttendanceFlowTheme.emerald,
                              size: 20,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  GlowingPrimaryButton(
                    label: 'CONTINUE  →',
                    onPressed: () {
                      if (needsStartWork) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => StartMyWorkPage(
                              employeeName: employeeName,
                              employeeRole: employeeRole,
                              attendanceId: attendanceId,
                              punchInMediaId: punchInMediaId,
                            ),
                          ),
                        );
                      } else {
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(builder: (_) => const HomeScreen()),
                          (route) => false,
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Step 3: Work Readiness Check — Routine Yes/No checklist gating "START MY WORK".
class StartMyWorkPage extends StatefulWidget {
  final String employeeName;
  final String employeeRole;
  final String? attendanceId;
  final String? punchInMediaId;

  const StartMyWorkPage({
    super.key,
    required this.employeeName,
    this.employeeRole = '',
    this.attendanceId,
    this.punchInMediaId,
  });

  @override
  State<StartMyWorkPage> createState() => _StartMyWorkPageState();
}

class _StartMyWorkPageState extends State<StartMyWorkPage> {
  bool _isLoading = true;
  bool _isStartingWork = false;
  String? _attendanceId;
  List<Map<String, dynamic>> _routineTasks = [];
  final Set<String> _togglingTaskIds = {};

  @override
  void initState() {
    super.initState();
    _attendanceId = widget.attendanceId;
    _fetchRoutineTasks();
  }

  bool _isTaskYes(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    if (status == 'yes') return true;
    if (status == null && task['completed'] == true) return true;
    return false;
  }

  bool _isTaskNo(Map<String, dynamic> task) {
    return task['status']?.toString().toLowerCase().trim() == 'no';
  }

  bool _isTaskNoComplaint(Map<String, dynamic> task) {
    return task['status']?.toString().toLowerCase().trim() == 'no_complaint';
  }

  bool _isTaskAnswered(Map<String, dynamic> task) {
    return _isTaskYes(task) || _isTaskNo(task) || _isTaskNoComplaint(task);
  }

  bool get _allRoutineAnswered =>
      _routineTasks.isEmpty || _routineTasks.every(_isTaskAnswered);

  Future<void> _fetchRoutineTasks() async {
    setState(() => _isLoading = true);
    try {
      final res = await ApiService.instance.fetchMyDailyTasks();
      if (res['success'] == true && res['tasks'] is List) {
        final all = List<Map<String, dynamic>>.from(
          (res['tasks'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        if (mounted) {
          setState(() {
            if (res['attendanceId'] != null) {
              _attendanceId = res['attendanceId'].toString();
            }
            _routineTasks = all
                .where(
                  (t) =>
                      (t['frequency']?.toString() ?? '').toLowerCase().trim() !=
                          'random' &&
                      (t['taskTiming']?.toString() ?? 'after_punch_in')
                              .toLowerCase()
                              .trim() !=
                          'before_punch_out' &&
                      t['requiresPhoto'] != true,
                )
                .toList();
          });
        }
      }
    } catch (e) {
      debugPrint('StartMyWorkPage fetchRoutineTasks error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleTaskAction(
    Map<String, dynamic> task,
    String targetStatus,
  ) async {
    final taskId = task['id']?.toString() ?? '';
    final currentStatus = task['status']?.toString();
    if (currentStatus == targetStatus || _togglingTaskIds.contains(taskId)) {
      return;
    }

    final index = _routineTasks.indexWhere((t) => t['id']?.toString() == taskId);
    if (index == -1) return;

    final bool targetCompleted =
        targetStatus == 'yes' || targetStatus == 'no_complaint';

    setState(() {
      _togglingTaskIds.add(taskId);
      _routineTasks[index]['status'] = targetStatus;
      _routineTasks[index]['completed'] = targetCompleted;
      _routineTasks[index]['completedAt'] = DateTime.now().toIso8601String();
    });

    try {
      final res = await ApiService.instance.toggleDailyTask(
        taskId: taskId,
        status: targetStatus,
        completed: targetCompleted,
      );
      if (res['success'] != true && mounted) {
        setState(() {
          _routineTasks[index]['status'] = currentStatus;
          _routineTasks[index]['completed'] = currentStatus == 'yes';
        });
      }
    } catch (e) {
      debugPrint('StartMyWorkPage toggle error: $e');
      if (mounted) {
        setState(() {
          _routineTasks[index]['status'] = currentStatus;
          _routineTasks[index]['completed'] = currentStatus == 'yes';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _togglingTaskIds.remove(taskId));
      }
    }
  }

  Future<void> _handleStartMyWork() async {
    if (_isStartingWork || !_allRoutineAnswered) return;
    setState(() => _isStartingWork = true);

    try {
      final res = await ApiService.instance.startWork(
        attendanceId: _attendanceId,
        dutyStartPhoto: widget.punchInMediaId,
      );
      if (!mounted) return;
      if (res['success'] == true) {
        final startedAt = DateTime.tryParse(
              res['workStartTime']?.toString() ?? '',
            )?.toLocal() ??
            DateTime.now();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => WorkStartedSuccessPage(
              employeeName: widget.employeeName,
              employeeRole: widget.employeeRole,
              workStartTime: startedAt,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(res['message']?.toString() ?? 'Could not start work.'),
            backgroundColor: Colors.red[700],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error starting work: $e'),
            backgroundColor: Colors.red[700],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isStartingWork = false);
    }
  }

  String _resolveEmoji(Map<String, dynamic> task) {
    final title = task['title']?.toString() ?? '';
    final desc = task['description']?.toString() ?? '';
    final lower = '$title $desc'.toLowerCase();
    if (lower.contains('ready') || lower.contains('தயாரா')) return '🎯';
    if (lower.contains('fresh') || lower.contains('mind') || lower.contains('மனநிலை')) return '❤️';
    if (lower.contains('uniform') || lower.contains('groom')) return '👔';
    if (lower.contains('clean') || lower.contains('தூய்மை') || lower.contains('சுத்தம்')) return '🧹';
    if (lower.contains('team') || lower.contains('குழு')) return '👥';
    if (lower.contains('complaint') || lower.contains('புகார்')) return '💬';
    return '📋';
  }

  @override
  Widget build(BuildContext context) {
    final answeredCount = _routineTasks.where(_isTaskAnswered).length;
    final totalCount = _routineTasks.length;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: AttendanceFlowTheme.pageGradient,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      const SizedBox(width: 40),
                      const Expanded(
                        child: Text(
                          'Work Readiness Check',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: _isLoading ? null : _fetchRoutineTasks,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Image.asset(
                          resolveRoleAvatarAsset(widget.employeeRole),
                          height: 88,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.assignment_turned_in_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hi ${widget.employeeName.trim().isNotEmpty ? widget.employeeName.trim() : "there"},\nBefore we start, please confirm the following:',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                              ),
                              if (totalCount > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '$answeredCount of $totalCount answered',
                                  style: TextStyle(
                                    color: _allRoutineAnswered
                                        ? const Color(0xFF86EFAC)
                                        : Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: totalCount == 0
                              ? const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                      'No routine checks assigned for today.\nTap START MY WORK below to continue.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 14,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  itemCount: _routineTasks.length,
                                  separatorBuilder: (_, __) => const Divider(
                                    height: 16,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  itemBuilder: (context, index) {
                                    final task = _routineTasks[index];
                                    final taskId =
                                        task['id']?.toString() ?? '';
                                    final isYes = _isTaskYes(task);
                                    final isNo = _isTaskNo(task);
                                    final isNoComplaint =
                                        _isTaskNoComplaint(task);
                                    final isToggling =
                                        _togglingTaskIds.contains(taskId);
                                    final title = task['title']?.toString() ??
                                        'Routine Check';
                                    final desc =
                                        task['description']?.toString() ?? '';
                                    final hasComplaintOption = title
                                            .toLowerCase()
                                            .contains('complaint') ||
                                        title.contains('புகார்') ||
                                        desc
                                            .toLowerCase()
                                            .contains('complaint') ||
                                        desc.contains('புகார்');

                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          _resolveEmoji(task),
                                          style: const TextStyle(fontSize: 22),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF1E293B),
                                                  height: 1.25,
                                                ),
                                              ),
                                              if (desc.isNotEmpty) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  desc,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: Color(0xFF64748B),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Wrap(
                                          spacing: 6,
                                          children: [
                                            _TogglePill(
                                              label: 'Yes',
                                              selected: isYes,
                                              selectedBg:
                                                  const Color(0xFF16A34A),
                                              unselectedBg:
                                                  const Color(0xFFDCFCE7),
                                              unselectedFg:
                                                  const Color(0xFF15803D),
                                              loading: isToggling && isYes,
                                              onTap: isToggling
                                                  ? null
                                                  : () => _handleTaskAction(
                                                      task, 'yes'),
                                            ),
                                            _TogglePill(
                                              label: 'No',
                                              selected: isNo,
                                              selectedBg:
                                                  const Color(0xFFDC2626),
                                              unselectedBg:
                                                  const Color(0xFFFEE2E2),
                                              unselectedFg:
                                                  const Color(0xFFDC2626),
                                              loading: isToggling && isNo,
                                              onTap: isToggling
                                                  ? null
                                                  : () => _handleTaskAction(
                                                      task, 'no'),
                                            ),
                                            if (hasComplaintOption)
                                              _TogglePill(
                                                label: 'None',
                                                selected: isNoComplaint,
                                                selectedBg:
                                                    const Color(0xFF0284C7),
                                                unselectedBg:
                                                    const Color(0xFFE0F2FE),
                                                unselectedFg:
                                                    const Color(0xFF0284C7),
                                                loading: isToggling &&
                                                    isNoComplaint,
                                                onTap: isToggling
                                                    ? null
                                                    : () => _handleTaskAction(
                                                        task, 'no_complaint'),
                                              ),
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: GlowingPrimaryButton(
                    label: _isStartingWork
                        ? 'STARTING WORK...'
                        : (_allRoutineAnswered
                            ? '🚀  START MY WORK'
                            : 'ANSWER ALL CHECKS ($answeredCount/$totalCount)'),
                    isLoading: _isStartingWork,
                    enabled: _allRoutineAnswered,
                    onPressed: _handleStartMyWork,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Before Punch-Out Tasks Check — identical visual layout to StartMyWorkPage,
/// shown when employee clicks Punch Out and has unanswered "Before Punch-Out" tasks.
class BeforePunchOutTasksPage extends StatefulWidget {
  final String employeeName;
  final String employeeRole;
  final String? attendanceId;

  const BeforePunchOutTasksPage({
    super.key,
    required this.employeeName,
    this.employeeRole = '',
    this.attendanceId,
  });

  @override
  State<BeforePunchOutTasksPage> createState() =>
      _BeforePunchOutTasksPageState();
}

class _BeforePunchOutTasksPageState extends State<BeforePunchOutTasksPage> {
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = true;
  List<Map<String, dynamic>> _punchOutTasks = [];
  final Set<String> _togglingTaskIds = {};

  @override
  void initState() {
    super.initState();
    _fetchPunchOutTasks();
  }

  bool _isTaskYes(Map<String, dynamic> task) {
    final status = task['status']?.toString().toLowerCase().trim();
    if (status == 'yes') return true;
    if (status == null && task['completed'] == true) return true;
    return false;
  }

  bool _isTaskNo(Map<String, dynamic> task) {
    return task['status']?.toString().toLowerCase().trim() == 'no';
  }

  bool _isTaskNoComplaint(Map<String, dynamic> task) {
    return task['status']?.toString().toLowerCase().trim() == 'no_complaint';
  }

  bool _isTaskAnswered(Map<String, dynamic> task) {
    return _isTaskYes(task) || _isTaskNo(task) || _isTaskNoComplaint(task);
  }

  bool get _allTasksAnswered =>
      _punchOutTasks.isEmpty || _punchOutTasks.every(_isTaskAnswered);

  Future<void> _fetchPunchOutTasks() async {
    setState(() => _isLoading = true);
    try {
      final res = await ApiService.instance.fetchMyDailyTasks();
      if (res['success'] == true && res['tasks'] is List) {
        final all = List<Map<String, dynamic>>.from(
          (res['tasks'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        if (mounted) {
          setState(() {
            _punchOutTasks = all
                .where(
                  (t) =>
                      (t['frequency']?.toString() ?? '').toLowerCase().trim() !=
                          'random' &&
                      (t['taskTiming']?.toString() ?? 'after_punch_in')
                              .toLowerCase()
                              .trim() ==
                          'before_punch_out',
                )
                .toList();
          });
        }
      }
    } catch (e) {
      debugPrint('BeforePunchOutTasksPage fetch error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleTaskAction(
    Map<String, dynamic> task,
    String targetStatus,
  ) async {
    final taskId = task['id']?.toString() ?? '';
    final currentStatus = task['status']?.toString();
    if (currentStatus == targetStatus || _togglingTaskIds.contains(taskId)) {
      return;
    }

    if (targetStatus == 'yes' && task['requiresPhoto'] == true) {
      await _showPhotoProofSheet(task);
      return;
    }

    final index = _punchOutTasks.indexWhere((t) => t['id']?.toString() == taskId);
    if (index == -1) return;

    final bool targetCompleted =
        targetStatus == 'yes' || targetStatus == 'no_complaint';

    setState(() {
      _togglingTaskIds.add(taskId);
      _punchOutTasks[index]['status'] = targetStatus;
      _punchOutTasks[index]['completed'] = targetCompleted;
      _punchOutTasks[index]['completedAt'] = DateTime.now().toIso8601String();
    });

    try {
      final res = await ApiService.instance.toggleDailyTask(
        taskId: taskId,
        status: targetStatus,
        completed: targetCompleted,
      );
      if (res['success'] != true && mounted) {
        setState(() {
          _punchOutTasks[index]['status'] = currentStatus;
          _punchOutTasks[index]['completed'] = currentStatus == 'yes';
        });
      }
    } catch (e) {
      debugPrint('BeforePunchOutTasksPage toggle error: $e');
      if (mounted) {
        setState(() {
          _punchOutTasks[index]['status'] = currentStatus;
          _punchOutTasks[index]['completed'] = currentStatus == 'yes';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _togglingTaskIds.remove(taskId));
      }
    }
  }

  Future<void> _showPhotoProofSheet(Map<String, dynamic> task) async {
    final taskId = task['id']?.toString() ?? '';
    final title = task['title']?.toString() ?? 'Punch-Out Task';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        File? capturedImage;
        bool isSubmitting = false;

        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            Future<void> pickImage(ImageSource source) async {
              final XFile? file = await _picker.pickImage(
                source: source,
                imageQuality: 80,
                maxWidth: 1600,
              );
              if (file != null) {
                setSheetState(() => capturedImage = File(file.path));
              }
            }

            Future<void> submit() async {
              if (capturedImage == null) return;
              setSheetState(() => isSubmitting = true);
              try {
                final uploadRes =
                    await ApiService.instance.uploadTaskProofImage(capturedImage!);
                final photoId = uploadRes['id']?.toString();
                final photoUrl = uploadRes['url']?.toString();

                final res = await ApiService.instance.toggleDailyTask(
                  taskId: taskId,
                  status: 'yes',
                  completed: true,
                  photoId: photoId,
                  photoUrl: photoUrl,
                );
                if (res['success'] == true) {
                  if (mounted) {
                    setState(() {
                      final idx = _punchOutTasks
                          .indexWhere((t) => t['id']?.toString() == taskId);
                      if (idx != -1) {
                        _punchOutTasks[idx]['status'] = 'yes';
                        _punchOutTasks[idx]['completed'] = true;
                        _punchOutTasks[idx]['photoUrl'] = photoUrl;
                      }
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                } else {
                  setSheetState(() => isSubmitting = false);
                }
              } catch (e) {
                setSheetState(() => isSubmitting = false);
                if (sheetCtx.mounted) {
                  ScaffoldMessenger.of(sheetCtx).showSnackBar(
                    SnackBar(
                      content: Text('Photo upload failed: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            }

            return Container(
              padding: EdgeInsets.only(
                top: 20,
                left: 20,
                right: 20,
                bottom: 20 + MediaQuery.of(sheetCtx).viewInsets.bottom,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Photo Proof Required: $title',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (capturedImage != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        capturedImage!,
                        height: 190,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: const Text('Take Photo'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_rounded, size: 18),
                          label: const Text('Gallery'),
                        ),
                      ],
                    ),
                  if (capturedImage != null) ...[
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: isSubmitting ? null : submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Submit Photo & Mark Done',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _resolveEmoji(Map<String, dynamic> task) {
    final iconField = task['icon']?.toString().trim() ?? '';
    if (iconField.isNotEmpty && iconField != 'custom') {
      if (iconField.length <= 4) return iconField;
    }
    final title = task['title']?.toString() ?? '';
    final desc = task['description']?.toString() ?? '';
    final lower = '$title $desc'.toLowerCase();
    if (lower.contains('clean') ||
        lower.contains('தூய்மை') ||
        lower.contains('சுத்தம்')) {
      return '🧹';
    }
    if (lower.contains('stock') || lower.contains('inventory')) return '📦';
    if (lower.contains('cash') || lower.contains('bill')) return '💰';
    if (lower.contains('complaint') || lower.contains('புகார்')) return '💬';
    return '🌙';
  }

  @override
  Widget build(BuildContext context) {
    final answeredCount = _punchOutTasks.where(_isTaskAnswered).length;
    final totalCount = _punchOutTasks.length;

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: AttendanceFlowTheme.pageGradient,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white70,
                          size: 20,
                        ),
                        onPressed: () =>
                            Navigator.pop(context, _allTasksAnswered),
                      ),
                      const Expanded(
                        child: Text(
                          'Before Punch-Out Check',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: _isLoading ? null : _fetchPunchOutTasks,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Image.asset(
                          resolveRoleAvatarAsset(widget.employeeRole),
                          height: 88,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.assignment_turned_in_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hi ${widget.employeeName.trim().isNotEmpty ? widget.employeeName.trim() : "there"},\nBefore you punch out, please confirm the following:',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                              ),
                              if (totalCount > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '$answeredCount of $totalCount answered',
                                  style: TextStyle(
                                    color: _allTasksAnswered
                                        ? const Color(0xFF86EFAC)
                                        : Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: totalCount == 0
                              ? const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                      'No closing punch-out checks pending.\nTap RETURN TO PUNCH OUT below to finish your work.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 14,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  itemCount: _punchOutTasks.length,
                                  separatorBuilder: (_, __) => const Divider(
                                    height: 16,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  itemBuilder: (context, index) {
                                    final task = _punchOutTasks[index];
                                    final taskId =
                                        task['id']?.toString() ?? '';
                                    final isYes = _isTaskYes(task);
                                    final isNo = _isTaskNo(task);
                                    final isNoComplaint =
                                        _isTaskNoComplaint(task);
                                    final isToggling =
                                        _togglingTaskIds.contains(taskId);
                                    final title = task['title']?.toString() ??
                                        'Closing Check';
                                    final desc =
                                        task['description']?.toString() ?? '';
                                    final hasComplaintOption = title
                                            .toLowerCase()
                                            .contains('complaint') ||
                                        title.contains('புகார்') ||
                                        desc
                                            .toLowerCase()
                                            .contains('complaint') ||
                                        desc.contains('புகார்');

                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          _resolveEmoji(task),
                                          style: const TextStyle(fontSize: 22),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF1E293B),
                                                  height: 1.25,
                                                ),
                                              ),
                                              if (desc.isNotEmpty) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  desc,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: Color(0xFF64748B),
                                                  ),
                                                ),
                                              ],
                                              if (task['requiresPhoto'] ==
                                                  true) ...[
                                                const SizedBox(height: 2),
                                                const Text(
                                                  '📷 Photo proof required for Yes',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFFEA580C),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Wrap(
                                          spacing: 6,
                                          children: [
                                            _TogglePill(
                                              label: 'Yes',
                                              selected: isYes,
                                              selectedBg:
                                                  const Color(0xFF16A34A),
                                              unselectedBg:
                                                  const Color(0xFFDCFCE7),
                                              unselectedFg:
                                                  const Color(0xFF15803D),
                                              loading: isToggling && isYes,
                                              onTap: isToggling
                                                  ? null
                                                  : () => _handleTaskAction(
                                                      task, 'yes'),
                                            ),
                                            _TogglePill(
                                              label: 'No',
                                              selected: isNo,
                                              selectedBg:
                                                  const Color(0xFFDC2626),
                                              unselectedBg:
                                                  const Color(0xFFFEE2E2),
                                              unselectedFg:
                                                  const Color(0xFFDC2626),
                                              loading: isToggling && isNo,
                                              onTap: isToggling
                                                  ? null
                                                  : () => _handleTaskAction(
                                                      task, 'no'),
                                            ),
                                            if (hasComplaintOption)
                                              _TogglePill(
                                                label: 'None',
                                                selected: isNoComplaint,
                                                selectedBg:
                                                    const Color(0xFF0284C7),
                                                unselectedBg:
                                                    const Color(0xFFE0F2FE),
                                                unselectedFg:
                                                    const Color(0xFF0284C7),
                                                loading: isToggling &&
                                                    isNoComplaint,
                                                onTap: isToggling
                                                    ? null
                                                    : () => _handleTaskAction(
                                                        task, 'no_complaint'),
                                              ),
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: GlowingPrimaryButton(
                    label: _allTasksAnswered
                        ? '✅  DONE — TAP PUNCH OUT AGAIN'
                        : 'ANSWER ALL CHECKS ($answeredCount/$totalCount)',
                    enabled: _allTasksAnswered,
                    onPressed: () => Navigator.pop(context, true),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Step 4: Final motivational screen before entering the Home dashboard.
class WorkStartedSuccessPage extends StatelessWidget {
  final String employeeName;
  final String employeeRole;
  final DateTime workStartTime;

  const WorkStartedSuccessPage({
    super.key,
    required this.employeeName,
    this.employeeRole = '',
    required this.workStartTime,
  });

  @override
  Widget build(BuildContext context) {
    final displayName =
        employeeName.trim().isNotEmpty ? employeeName.trim() : 'Team Member';
    final timeStr = DateFormat('hh:mm a').format(workStartTime);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: AttendanceFlowTheme.pageGradient,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
              child: Column(
                children: [
                  const IFoodzBrandTitle(),
                  const SizedBox(height: 14),
                  Container(
                    width: 82,
                    height: 82,
                    decoration: BoxDecoration(
                      color: AttendanceFlowTheme.emerald.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AttendanceFlowTheme.emerald.withValues(alpha: 0.45),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: AttendanceFlowTheme.emerald,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Your Work Has\nStarted Successfully!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.6),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AttendanceFlowTheme.magenta.withValues(alpha: 0.28),
                          blurRadius: 20,
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$displayName,',
                          style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Today, we hope your work will be excellent and successful.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'We are expecting your best performance!',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color:
                                AttendanceFlowTheme.emerald.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: AttendanceFlowTheme.emerald
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            'Started at $timeStr',
                            style: const TextStyle(
                              color: Color(0xFF86EFAC),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: SizedBox(
                      width: double.infinity,
                      child: Image.asset(
                        resolveRoleAvatarAsset(employeeRole),
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  GlowingPrimaryButton(
                    label: 'GO TO HOME  →',
                    icon: Icons.home_rounded,
                    onPressed: () {
                      Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const HomeScreen()),
                        (route) => false,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TogglePill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color selectedBg;
  final Color unselectedBg;
  final Color unselectedFg;
  final bool loading;
  final VoidCallback? onTap;

  const _TogglePill({
    required this.label,
    required this.selected,
    required this.selectedBg,
    required this.unselectedBg,
    required this.unselectedFg,
    this.loading = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? selectedBg : unselectedBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: loading
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : unselectedFg,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Shared iFoodz dark-purple hero greeting banner for all role home screens.
class IFoodzHomeHeroCard extends StatelessWidget {
  final String userName;
  final String userRole;
  final String branchName;
  final VoidCallback? onTasksTap;
  final String tasksLabel;
  final VoidCallback? onReportTap;
  final String reportLabel;

  const IFoodzHomeHeroCard({
    super.key,
    required this.userName,
    required this.userRole,
    this.branchName = '',
    this.onTasksTap,
    this.tasksLabel = 'Tasks',
    this.onReportTap,
    this.reportLabel = 'My Score',
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = buildTimeBasedGreeting(
      userName,
      now,
    ).replaceAll('\n', ' ');
    final dateLabel = DateFormat('EEE, MMM d').format(now);
    final roleLabel = formatRoleLabel(userRole);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF6A118E),
            Color(0xFFD90479),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.62),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
          BoxShadow(
            color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.42),
            blurRadius: 18,
            spreadRadius: 1,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.85),
                width: 1.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                resolveRoleAvatarAsset(userRole),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.person_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Text(
                        roleLabel.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    Text(
                      branchName.trim().isNotEmpty
                          ? '$dateLabel • ${branchName.trim()}'
                          : dateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onTasksTap != null || onReportTap != null) ...[
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (onReportTap != null)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onReportTap,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.speed_rounded,
                              color: Color(0xFF6A118E),
                              size: 15,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              reportLabel,
                              style: const TextStyle(
                                color: Color(0xFF6A118E),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (onReportTap != null && onTasksTap != null)
                  const SizedBox(height: 6),
                if (onTasksTap != null)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onTasksTap,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.checklist_rounded,
                              color: AttendanceFlowTheme.magenta,
                              size: 15,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              tasksLabel,
                              style: const TextStyle(
                                color: AttendanceFlowTheme.magenta,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Shared glassmorphic dark-purple feature tile used across role grids.
class IFoodzGlassFeatureTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final int badgeCount;
  final double iconSize;
  final double fontSize;
  final int maxLines;

  const IFoodzGlassFeatureTile({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
    this.badgeCount = 0,
    this.iconSize = 22,
    this.fontSize = 13.5,
    this.maxLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: double.infinity,
              height: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFE6DAFA),
                    Color(0xFFD3C0F2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFFC0A5EE),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.40),
                    blurRadius: 14,
                    spreadRadius: 0.5,
                    offset: const Offset(0, 6),
                  ),
                  BoxShadow(
                    color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.14),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: color.withValues(alpha: 0.28),
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      icon,
                      color: Color.lerp(color, Colors.black, 0.14) ?? color,
                      size: iconSize,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Flexible(
                    child: Text(
                      title.toUpperCase(),
                      textAlign: TextAlign.center,
                      maxLines: maxLines,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.35,
                        color: const Color(0xFF210A3A),
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (badgeCount > 0)
              Positioned(
                top: -6,
                right: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF2E43),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AttendanceFlowTheme.bgTop,
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF2E43).withValues(alpha: 0.45),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                  child: Center(
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shared dark-purple footer shell displaying each tab in its own card row.
/// When [bubbleUnreadCount] > 0 and [onBubbleTap] is set, renders a cartoon
/// comic speech bubble above the right-most avatar card (Ask Maya / Ask Sarah).
class IFoodzFooterContainer extends StatelessWidget {
  final List<Widget> children;
  final int bubbleUnreadCount;
  final String? bubbleMessage;
  final String? bubbleSenderName;
  final VoidCallback? onBubbleTap;

  const IFoodzFooterContainer({
    super.key,
    required this.children,
    this.bubbleUnreadCount = 0,
    this.bubbleMessage,
    this.bubbleSenderName,
    this.onBubbleTap,
  });

  @override
  Widget build(BuildContext context) {
    final showBubble = bubbleUnreadCount > 0 && onBubbleTap != null;
    final sender = (bubbleSenderName != null && bubbleSenderName!.trim().isNotEmpty)
        ? bubbleSenderName!.trim()
        : 'Maya';
    final preview = (bubbleMessage != null && bubbleMessage!.trim().isNotEmpty)
        ? bubbleMessage!.trim()
        : 'You have $bubbleUnreadCount new message${bubbleUnreadCount > 1 ? 's' : ''}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBubble)
          Container(
            color: AttendanceFlowTheme.bgBottom,
            padding: const EdgeInsets.fromLTRB(14, 6, 12, 0),
            child: Align(
              alignment: Alignment.centerRight,
              child: GestureDetector(
                onTap: onBubbleTap,
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 255),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFFBF5), Color(0xFFF3E8FF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AttendanceFlowTheme.magenta,
                            width: 1.6,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.42),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: AttendanceFlowTheme.pinkGlow
                                  .withValues(alpha: 0.25),
                              blurRadius: 10,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: AttendanceFlowTheme.magenta,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  sender,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: AttendanceFlowTheme.magenta,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 10,
                                  color: AttendanceFlowTheme.magenta,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              preview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF210A3A),
                                height: 1.25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 26),
                      child: CustomPaint(
                        size: const Size(16, 8),
                        painter: _ComicBubbleTailPainter(
                          fillColor: const Color(0xFFF3E8FF),
                          borderColor: AttendanceFlowTheme.magenta,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF140625),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.10),
                width: 1,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: 18,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
              child: Row(children: children),
            ),
          ),
        ),
      ],
    );
  }
}

class _ComicBubbleTailPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _ComicBubbleTailPainter({
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPath = Path()
      ..moveTo(0, -1)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, -1)
      ..close();
    canvas.drawPath(fillPath, Paint()..color = fillColor);

    final strokePath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    canvas.drawPath(
      strokePath,
      Paint()
        ..color = borderColor
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _ComicBubbleTailPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}

/// Individual corporate footer card item with prominent BoxShadow when active.
/// If [avatarAsset] is provided, displays the role avatar instead of an icon.
class IFoodzFooterCardItem extends StatelessWidget {
  final IconData activeIcon;
  final IconData inactiveIcon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final int badgeCount;
  final String? avatarAsset;

  const IFoodzFooterCardItem({
    super.key,
    required this.activeIcon,
    required this.inactiveIcon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.badgeCount = 0,
    this.avatarAsset,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            decoration: BoxDecoration(
              gradient: isSelected
                  ? const LinearGradient(
                      colors: [Color(0xFF6A118E), Color(0xFFBF066E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [Color(0xFF220B3B), Color(0xFF19072E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFFFF79C6).withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.12),
                width: isSelected ? 1.4 : 1.0,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 10,
                        spreadRadius: 0.4,
                        offset: const Offset(0, 3),
                      ),
                      BoxShadow(
                        color: AttendanceFlowTheme.magenta.withValues(alpha: 0.30),
                        blurRadius: 10,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (avatarAsset != null)
                      Image.asset(
                        avatarAsset!,
                        width: 34,
                        height: 28,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomCenter,
                        errorBuilder: (_, __, ___) => Icon(
                          isSelected ? activeIcon : inactiveIcon,
                          color: isSelected
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.74),
                          size: 22,
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Icon(
                          isSelected ? activeIcon : inactiveIcon,
                          color: isSelected
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.74),
                          size: 22,
                        ),
                      ),
                    if (badgeCount > 0)
                      Positioned(
                        right: -9,
                        top: -5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF2E43),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.white
                                  : const Color(0xFF19072E),
                              width: 1.2,
                            ),
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 16,
                            minHeight: 16,
                          ),
                          child: Text(
                            badgeCount > 99 ? '99+' : '$badgeCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              height: 1.1,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.76),
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 10.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
