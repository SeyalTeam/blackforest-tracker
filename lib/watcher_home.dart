import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'api_service.dart';
import 'attendance_flow_pages.dart';
import 'chat_page.dart';
import 'profile_page.dart';
import 'smooth_navigation.dart';
import 'watcher_report_detail.dart';
import 'watcher_upload_page.dart';
import 'tracker_contact_book_page.dart';
import 'rank_card_page.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Watcher Footer
// ─────────────────────────────────────────────────────────────────────────────

enum WatcherFooterTab { home, chat }

class _WatcherFooter extends StatelessWidget {
  final WatcherFooterTab selectedTab;
  final ValueChanged<WatcherFooterTab> onSelected;
  final int chatBadgeCount;

  const _WatcherFooter({
    required this.selectedTab,
    required this.onSelected,
    this.chatBadgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ChatPage.unreadChatNotifier,
      builder: (_, unread, __) {
        final totalUnread = unread > 0 ? unread : chatBadgeCount;
        return ValueListenableBuilder<String?>(
          valueListenable: ChatPage.latestUnreadMessageNotifier,
          builder: (_, latestMsg, __) {
            return IFoodzFooterContainer(
              bubbleUnreadCount:
                  selectedTab == WatcherFooterTab.chat ? 0 : totalUnread,
              bubbleMessage: latestMsg,
              bubbleSenderName: resolveRoleAvatarName('watcher'),
              onBubbleTap: selectedTab == WatcherFooterTab.chat
                  ? null
                  : () => onSelected(WatcherFooterTab.chat),
              children: [
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.home_rounded,
                    inactiveIcon: Icons.home_outlined,
                    label: 'HOME',
                    isSelected: selectedTab == WatcherFooterTab.home,
                    onTap: () => onSelected(WatcherFooterTab.home),
                  ),
                ),
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.forum_rounded,
                    inactiveIcon: Icons.forum_outlined,
                    label: resolveRoleChatLabel('watcher', uppercase: true),
                    avatarAsset: resolveRoleAvatarAsset('watcher'),
                    isSelected: selectedTab == WatcherFooterTab.chat,
                    onTap: () => onSelected(WatcherFooterTab.chat),
                    badgeCount: totalUnread,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Watcher Home Screen
// ─────────────────────────────────────────────────────────────────────────────

class WatcherHome extends StatefulWidget {
  final String profilePhotoUrl;

  const WatcherHome({super.key, this.profilePhotoUrl = ''});

  @override
  State<WatcherHome> createState() => _WatcherHomeState();
}

class _WatcherHomeState extends State<WatcherHome> {
  WatcherFooterTab _tab = WatcherFooterTab.home;
  bool _isLoading = true;
  List<Map<String, dynamic>> _reports = [];
  List<Map<String, dynamic>> _branches = [];
  int _chatUnread = 0;
  Timer? _pollTimer;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _loadAll();
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      _fetchReports(showLoader: false);
      _fetchChatUnread();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  // ── Data ──────────────────────────────────────────────────────────────────

  Future<void> _loadAll() async {
    await Future.wait([
      _fetchReports(),
      _fetchBranches(),
      _fetchChatUnread(),
    ]);
  }

  Future<void> _fetchReports({bool showLoader = true}) async {
    if (showLoader && mounted) setState(() => _isLoading = true);
    try {
      final reports = await ApiService.instance.fetchCctvReports();
      if (mounted) {
        setState(() {
          _reports = reports;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('WatcherHome: fetchReports error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchBranches() async {
    try {
      final raw = await ApiService.instance.fetchBranches();
      if (mounted) {
        setState(() {
          _branches = raw.cast<Map<String, dynamic>>();
          _branches.sort((a, b) =>
              (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
        });
      }
    } catch (e) {
      debugPrint('WatcherHome: fetchBranches error: $e');
    }
  }

  Future<void> _fetchChatUnread() async {
    try {
      final count = await ChatPage.checkUnreadChatCount();
      if (mounted) setState(() => _chatUnread = count);
    } catch (_) {}
  }

  // ── Navigation ────────────────────────────────────────────────────────────

  void _handleFooter(WatcherFooterTab tab) {
    if (tab == WatcherFooterTab.chat) {
      _openChat();
      return;
    }
    setState(() => _tab = tab);
  }

  void _openChat() {
    Navigator.push(
      context,
      smoothPageRoute(
        ChatPage(
          footerMode: 'STOCK',
          chatBadgeCount: _chatUnread,
          userRole: 'watcher',
        ),
      ),
    ).then((_) => _fetchChatUnread());
  }

  void _openUpload() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WatcherUploadPage(branches: _branches),
      ),
    );
    if (result == true) _fetchReports();
  }

  void _openDetail(Map<String, dynamic> report) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WatcherReportDetail(report: report),
      ),
    ).then((_) => _fetchReports(showLoader: false));
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfilePage()),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static Color _colorForStatus(String? status) {
    switch (status) {
      case 'pending':     return const Color(0xFFF59E0B);
      case 'closed':
      case 'mng_replied': return const Color(0xFF10B981);
      default:            return Colors.grey;
    }
  }

  static String _labelForStatus(String? status) {
    switch (status) {
      case 'pending':     return 'Pending';
      case 'closed':
      case 'mng_replied': return 'Closed';
      default:            return status ?? '—';
    }
  }

  String _resolveImageUrl(dynamic screenshot) {
    if (screenshot == null) return '';
    String raw = '';
    if (screenshot is Map) {
      raw = screenshot['thumbnailURL']?.toString() ??
          screenshot['thumbnailUrl']?.toString() ??
          screenshot['url']?.toString() ??
          '';
      if (raw.isEmpty && screenshot['filename'] != null) {
        final filename = screenshot['filename'].toString();
        final prefix = screenshot['prefix']?.toString() ?? '';
        raw = prefix.isNotEmpty ? '/media/file/$prefix/$filename' : '/media/file/$filename';
      }
    } else if (screenshot is String) {
      if (!screenshot.contains('/') && !screenshot.contains('.')) {
        return '';
      }
      raw = screenshot;
    }
    if (raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    return '${ApiService.baseUrl.replaceFirst('/api', '')}$raw';
  }

  String _branchName(dynamic branch) {
    if (branch is Map) return branch['name']?.toString() ?? '—';
    return branch?.toString() ?? '—';
  }

  String _formattedDate(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgTop,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IFoodzBrandTitle(fontSize: 22),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AttendanceFlowTheme.magenta.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.5),
                ),
              ),
              child: const Text(
                'CCTV Watch',
                style: TextStyle(
                  color: Color(0xFFFBCFE8),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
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
            icon: const Icon(Icons.speed_rounded, color: Color(0xFFFDE047)),
            tooltip: 'My Score / Report Card',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const RankCardPage(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.call_rounded, color: Color(0xFF4ADE80)),
            tooltip: 'Live Contacts & Call History',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const TrackerContactBookPage(),
                ),
              );
            },
          ),
          GestureDetector(
            onTap: _openProfile,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: Colors.white24,
                backgroundImage:
                    widget.profilePhotoUrl.isNotEmpty
                        ? NetworkImage(widget.profilePhotoUrl)
                        : null,
                child: widget.profilePhotoUrl.isEmpty
                    ? const Icon(Icons.person, size: 20, color: Colors.white)
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: AttendanceFlowTheme.pageGradient,
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(
                  color: AttendanceFlowTheme.pinkGlow,
                ),
              )
            : RefreshIndicator(
                color: AttendanceFlowTheme.pinkGlow,
                onRefresh: () => _fetchReports(),
                child: _reports.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _reports.length,
                        itemBuilder: (_, i) => _buildReportCard(_reports[i]),
                      ),
              ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openUpload,
        backgroundColor: AttendanceFlowTheme.magenta,
        foregroundColor: Colors.white,
        tooltip: 'New CCTV Report',
        child: const Icon(Icons.add_a_photo_rounded),
      ),
      bottomNavigationBar: _WatcherFooter(
        selectedTab: _tab,
        onSelected: _handleFooter,
        chatBadgeCount: _chatUnread,
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.25),
        Center(
          child: Column(
            children: [
              Icon(
                Icons.videocam_off_rounded,
                size: 72,
                color: Colors.white.withValues(alpha: 0.25),
              ),
              const SizedBox(height: 16),
              const Text(
                'No reports yet',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tap + to submit a new CCTV report',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.white.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReportCard(Map<String, dynamic> report) {
    final status = report['status']?.toString() ?? 'pending';
    final imgUrl = _resolveImageUrl(report['screenshot']);
    final branch = _branchName(report['branch']);
    final message = report['message']?.toString() ?? '';
    final date = _formattedDate(report['createdAt']?.toString());
    final color = _colorForStatus(status);

    return GestureDetector(
      onTap: () => _openDetail(report),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFFFFFF), Color(0xFFF6F0FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFFE5D4FF),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: AttendanceFlowTheme.pinkGlow.withValues(alpha: 0.12),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Thumbnail ────────────────────────────────────────────────
            ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                bottomLeft: Radius.circular(18),
              ),
              child: SizedBox(
                width: 100,
                height: 100,
                child: imgUrl.isNotEmpty
                    ? Image.network(
                        imgUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _thumbPlaceholder(),
                      )
                    : _thumbPlaceholder(),
              ),
            ),

            // ── Content ──────────────────────────────────────────────────
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Branch + status
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            branch,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: Color(0xFF210A3A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: color.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            _labelForStatus(status),
                            style: TextStyle(
                              color: Color.lerp(color, Colors.black, 0.15) ?? color,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Message excerpt
                    Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF4C356A),
                        height: 1.4,
                      ),
                    ),
                    Builder(builder: (context) {
                      final mngReply = report['managerMessage']?.toString() ?? '';
                      final mngProof = _resolveImageUrl(report['proofPhoto'] ?? report['managerScreenshot']);
                      final hasMngReply = mngReply.isNotEmpty || mngProof.isNotEmpty;
                      if (!hasMngReply) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Icon(Icons.reply_rounded, size: 13, color: Colors.blue.shade700),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                mngProof.isNotEmpty
                                    ? (mngReply.isNotEmpty ? 'Manager: $mngReply 📷' : 'Manager: 📷 Proof attached')
                                    : 'Manager: $mngReply',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.blue.shade800,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    // Date
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 12,
                          color: Color(0xFF7B6399),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          date,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF7B6399),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF7B6399),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumbPlaceholder() {
    return Container(
      color: const Color(0xFFF1E8FF),
      child: const Icon(
        Icons.videocam_rounded,
        color: Color(0xFF8B6BB3),
        size: 32,
      ),
    );
  }
}
