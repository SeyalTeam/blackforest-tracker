import 'package:flutter/material.dart';
import 'tracker_contact_book_page.dart';
import 'app_grid_settings.dart';
import 'attendance_flow_pages.dart';

class CommonScaffold extends StatefulWidget {
  final Widget body;
  final String title;
  final List<Widget>? actions;
  final Widget? bottomNavigationBar;
  final Widget? persistentFooter;

  const CommonScaffold({
    super.key,
    required this.body,
    required this.title,
    this.actions,
    this.bottomNavigationBar,
    this.persistentFooter,
  });

  @override
  State<CommonScaffold> createState() => _CommonScaffoldState();
}

class _CommonScaffoldState extends State<CommonScaffold> {
  @override
  void initState() {
    super.initState();
    AppGridSettings.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AttendanceFlowTheme.bgBottom,
      appBar: AppBar(
        title: widget.title.trim().isEmpty
            ? const IFoodzBrandTitle(fontSize: 22)
            : Text(
                widget.title,
                style: const TextStyle(fontWeight: FontWeight.w800),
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
          ...?widget.actions,
        ],
      ),
      body: widget.body,
      bottomNavigationBar: widget.persistentFooter == null
          ? widget.bottomNavigationBar
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.bottomNavigationBar != null)
                  widget.bottomNavigationBar!,
                widget.persistentFooter!,
              ],
            ),
    );
  }
}
