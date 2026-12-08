import 'package:flutter/material.dart';
import 'attendance_flow_pages.dart';
import 'chat_page.dart';

enum KitchenFooterTab { home, kot, stock, review, chat }

class KitchenFooter extends StatelessWidget {
  final KitchenFooterTab selectedTab;
  final ValueChanged<KitchenFooterTab> onSelected;
  final int stockBadgeCount;
  final int liveBadgeCount;
  final int reviewBadgeCount;
  final int chatBadgeCount;
  final bool isDriver;
  final bool isStoreKeeper;
  final String? userRole;

  const KitchenFooter({
    super.key,
    required this.selectedTab,
    required this.onSelected,
    this.stockBadgeCount = 0,
    this.liveBadgeCount = 0,
    this.reviewBadgeCount = 0,
    this.chatBadgeCount = 0,
    this.isDriver = false,
    this.isStoreKeeper = false,
    this.userRole,
  });

  @override
  Widget build(BuildContext context) {
    final normalizedRole = (userRole ?? '')
        .trim()
        .replaceAll(' ', '')
        .replaceAll('_', '')
        .toLowerCase();
    final effectiveIsDriver = isDriver || normalizedRole == 'driver';
    final effectiveIsStoreKeeper =
        isStoreKeeper || normalizedRole == 'storekeeper';
    final resolvedRole = (userRole != null && userRole!.trim().isNotEmpty)
        ? userRole!
        : ((!effectiveIsDriver && !effectiveIsStoreKeeper)
              ? 'chef'
              : 'staff');
    final avatarAsset = resolveRoleAvatarAsset(resolvedRole);
    final chatLabel = resolveRoleChatLabel(resolvedRole);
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
                  selectedTab == KitchenFooterTab.chat ? 0 : totalUnread,
              bubbleMessage: latestMsg,
              bubbleSenderName: senderName,
              onBubbleTap: selectedTab == KitchenFooterTab.chat
                  ? null
                  : () => onSelected(KitchenFooterTab.chat),
              children: [
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.home_rounded,
                    inactiveIcon: Icons.home_outlined,
                    label: 'Home',
                    isSelected: selectedTab == KitchenFooterTab.home,
                    onTap: () => onSelected(KitchenFooterTab.home),
                  ),
                ),
                if (!effectiveIsStoreKeeper)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.receipt_long_rounded,
                      inactiveIcon: Icons.receipt_long_outlined,
                      label: 'KOT',
                      isSelected: selectedTab == KitchenFooterTab.kot,
                      onTap: () => onSelected(KitchenFooterTab.kot),
                      badgeCount: liveBadgeCount,
                    ),
                  ),
                if (!effectiveIsDriver && !effectiveIsStoreKeeper)
                  Expanded(
                    child: IFoodzFooterCardItem(
                      activeIcon: Icons.reviews_rounded,
                      inactiveIcon: Icons.reviews_outlined,
                      label: 'Review',
                      isSelected: selectedTab == KitchenFooterTab.review,
                      onTap: () => onSelected(KitchenFooterTab.review),
                      badgeCount: reviewBadgeCount,
                    ),
                  ),
                Expanded(
                  child: IFoodzFooterCardItem(
                    activeIcon: Icons.forum_rounded,
                    inactiveIcon: Icons.forum_outlined,
                    label: chatLabel,
                    avatarAsset: avatarAsset,
                    isSelected: selectedTab == KitchenFooterTab.chat,
                    onTap: () => onSelected(KitchenFooterTab.chat),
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
