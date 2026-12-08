import 'package:flutter/material.dart';
import 'attendance_flow_pages.dart';
import 'manager_dashboard.dart';
import 'manager_closing_report.dart';
import 'manager_attendance_report.dart';
import 'manager_dealer_report.dart';
import 'manager_stock_order_report.dart';
import 'manager_expense_report.dart';
import 'manager_return_order_report.dart';
import 'manager_product_time_report.dart';
import 'manager_employee_list.dart';
import 'manager_closing_control.dart';
import 'manager_cash_drawer_control.dart';
import 'manager_cctv_reports.dart';
import 'rank_card_page.dart';

class ManagerHomeGrid extends StatelessWidget {
  final List<String> managerCompanyIds;

  const ManagerHomeGrid({super.key, required this.managerCompanyIds});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: AttendanceFlowTheme.pinkGlow,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Manager Features',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 3,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.92,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildGridItem(
                context,
                title: 'Billing',
                icon: Icons.receipt_long,
                color: Colors.blue,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerBillingReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Closing Entry',
                icon: Icons.account_balance_wallet,
                color: Colors.green,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerClosingReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Attendance Report',
                icon: Icons.people_alt,
                color: Colors.orange,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerAttendanceReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Dealer Report',
                icon: Icons.local_shipping,
                color: Colors.purple,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerDealerReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Stock Order Report',
                icon: Icons.inventory,
                color: Colors.brown,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerStockOrderReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Expense Report',
                icon: Icons.receipt_long,
                color: Colors.red,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerExpenseReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Return Order Report',
                icon: Icons.assignment_return,
                color: Colors.teal,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerReturnOrderReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Product Time Report',
                icon: Icons.timer,
                color: Colors.indigo,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerProductTimeReportScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),

              _buildGridItem(
                context,
                title: 'Manage Employees',
                icon: Icons.people,
                color: Colors.blueGrey,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ManagerEmployeeListScreen(),
                    ),
                  );
                },
              ),

              _buildGridItem(
                context,
                title: 'Closing Entry Access',
                icon: Icons.lock_open,
                color: Colors.deepOrange,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerClosingControlScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Cash Drawer Access',
                icon: Icons.account_balance_wallet,
                color: Colors.brown,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerCashDrawerControlScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'CCTV Reports',
                icon: Icons.videocam_rounded,
                color: Colors.redAccent,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ManagerCctvReportsScreen(
                        managerCompanyIds: managerCompanyIds,
                      ),
                    ),
                  );
                },
              ),
              _buildGridItem(
                context,
                title: 'Rank Card',
                icon: Icons.military_tech,
                color: Colors.amber.shade800,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const RankCardPage(),
                    ),
                  );
                },
              ),
              // More features can be added here step by step
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGridItem(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return IFoodzGlassFeatureTile(
      title: title,
      icon: icon,
      color: color,
      onTap: onTap,
      iconSize: 24,
      fontSize: 12.5,
      maxLines: 2,
    );
  }
}
