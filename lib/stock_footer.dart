import 'package:flutter/material.dart';
import 'attendance_flow_pages.dart';
import 'chat_page.dart';

enum StockFooterTab { home, live, stock, review, invoice, chat }

class StockFooter extends StatelessWidget {
  final StockFooterTab selectedTab;
  final ValueChanged<StockFooterTab> onSelected;
  final int stockBadgeCount;
  final int liveBadgeCount;
  final int reviewBadgeCount;
  final int chatBadgeCount;
  final bool isChef;
  final bool isDriver;
  final bool isManager;
  final String? userRole;

  const StockFooter({
    super.key,
    required this.selectedTab,
    required this.onSelected,
    this.stockBadgeCount = 0,
    this.liveBadgeCount = 0,
    this.reviewBadgeCount = 0,
    this.chatBadgeCount = 0,
    this.isChef = false,
    this.isDriver = false,
    this.isManager = false,
    this.userRole,
  });

  @override
  Widget build(BuildContext context) {
    final normalizedRole = (userRole ?? '')
        .trim()
        .replaceAll(' ', '')
        .replaceAll('_', '')
        .toLowerCase();
    final effectiveIsChef = isChef || normalizedRole == 'chef';
    final effectiveIsDriver = isDriver || normalizedRole == 'driver';
    final effectiveIsManager = isManager || normalizedRole == 'manager';
    final effectiveIsSupervisor = normalizedRole == 'supervisor';
    final resolvedRole = (userRole != null && userRole!.trim().isNotEmpty)
        ? userRole!
        : (effectiveIsChef ? 'chef' : (effectiveIsDriver ? 'driver' : 'staff'));
    final avatarAsset = resolveRoleAvatarAsset(resolvedRole);
    final chatLabel = resolveRoleChatLabel(resolvedRole, uppercase: true);
    final senderName = resolveRoleAvatarName(resolvedRole);

    return ValueListenableBuilder<int>(
      valueListenable: ChatPage.unreadChatNotifier,
      builder: (context, unreadCount, _) {
        final totalUnread = unreadCount > 0 ? unreadCount : chatBadgeCount;
        return ValueListenableBuilder<String?>(
          valueListenable: ChatPage.latestUnreadMessageNotifier,
          builder: (context, latestMsg, _) {
            return IFoodzFooterContainer(
              bubbleUnreadCount:
                  selectedTab == StockFooterTab.chat ? 0 : totalUnread,
              bubbleMessage: latestMsg,
              bubbleSenderName: senderName,
              onBubbleTap: selectedTab == StockFooterTab.chat
                  ? null
                  : () => onSelected(StockFooterTab.chat),
              children: [
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.home_rounded,
                    inactiveIcon: Icons.home_outlined,
                    label: 'HOME',
                    isSelected: selectedTab == StockFooterTab.home,
                    onTap: () => onSelected(StockFooterTab.home),
                  ),
                ),
                if (!effectiveIsChef && !effectiveIsManager)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.receipt_long_rounded,
                      inactiveIcon: Icons.receipt_long_outlined,
                      label: 'LIVE',
                      isSelected: selectedTab == StockFooterTab.live,
                      onTap: () => onSelected(StockFooterTab.live),
                      badgeCount: liveBadgeCount,
                    ),
                  ),
                if (!effectiveIsChef && !effectiveIsManager)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.inventory_2_rounded,
                      inactiveIcon: Icons.inventory_2_outlined,
                      label: 'STOCK',
                      isSelected: selectedTab == StockFooterTab.stock,
                      onTap: () => onSelected(StockFooterTab.stock),
                      badgeCount: stockBadgeCount,
                    ),
                  ),
                if (effectiveIsSupervisor)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.request_quote_rounded,
                      inactiveIcon: Icons.request_quote_outlined,
                      label: 'INVOICE',
                      isSelected: selectedTab == StockFooterTab.invoice,
                      onTap: () => onSelected(StockFooterTab.invoice),
                    ),
                  )
                else if (!effectiveIsDriver)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.reviews_rounded,
                      inactiveIcon: Icons.reviews_outlined,
                      label: 'REVIEW',
                      isSelected: selectedTab == StockFooterTab.review,
                      onTap: () => onSelected(StockFooterTab.review),
                      badgeCount: reviewBadgeCount,
                    ),
                  ),
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.forum_rounded,
                    inactiveIcon: Icons.forum_outlined,
                    label: chatLabel,
                    avatarAsset: avatarAsset,
                    isSelected: selectedTab == StockFooterTab.chat,
                    onTap: () => onSelected(StockFooterTab.chat),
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
