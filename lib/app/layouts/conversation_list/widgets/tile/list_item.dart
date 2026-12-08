import 'package:bluebubbles/app/layouts/conversation_list/pages/conversation_list.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_swipe.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/pinned_conversation_tile.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ListItem extends StatelessWidget {
  const ListItem({
    super.key,
    required this.chat,
    required this.controller,
    required this.showDeleted,
    this.autofocus = false,
    this.pinnedCard = false,
  });

  final Chat chat;
  final ConversationListController controller;
  final bool autofocus;
  final bool showDeleted;
  final bool pinnedCard;

  Future<void> _act(BuildContext context, MaterialSwipeAction action) async {
    if (showDeleted || controller.selectedChats.isNotEmpty) return;
    switch (action) {
      case MaterialSwipeAction.pin:
        chat.togglePin(!(chat.isPinned ?? false));
        break;
      case MaterialSwipeAction.mark_read:
        chat.toggleLastReceivedReadLocally();
        break;
      case MaterialSwipeAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete conversation?'),
            content: Text(chat.isLocalSms
                ? 'Move this SMS conversation to Recently Deleted in OpenBubbles?'
                : 'Move this conversation to Recently Deleted on your synced devices?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
            ],
          ),
        );
        if (confirmed != true) return;
        final current = chats.chats.firstWhereOrNull((item) => item.guid == chat.guid);
        if (current != null) {
          chats.removeChat(current);
          Chat.softDelete(current);
        }
        break;
      case MaterialSwipeAction.alerts:
        chat.toggleMute(chat.muteType != 'mute');
        break;
      case MaterialSwipeAction.archive:
        chat.toggleArchived(!(chat.isArchived ?? false));
        break;
    }
  }

  Widget _background(MaterialSwipeAction action, Alignment alignment) {
    final (label, icon, color) = switch (action) {
      MaterialSwipeAction.pin => (chat.isPinned == true ? 'Unpin' : 'Pin', Icons.push_pin_outlined, Colors.amber.shade900),
      MaterialSwipeAction.mark_read => GlobalChatService.unreadState(chat.guid).value
          ? ('Mark read', Icons.mark_chat_read, Colors.blue.shade700)
          : ('Mark unread', Icons.mark_chat_unread, Colors.blue.shade700),
      MaterialSwipeAction.delete => ('Delete', Icons.delete_outline, Colors.red.shade700),
      MaterialSwipeAction.alerts => GlobalChatService.muteState(chat.guid).value == 'mute'
          ? ('Show alerts', Icons.notifications_active, Colors.purple.shade700)
          : ('Hide alerts', Icons.notifications_off, Colors.purple.shade700),
      MaterialSwipeAction.archive => chat.isArchived == true
          ? ('Unarchive', Icons.unarchive, Colors.teal.shade700)
          : ('Archive', Icons.archive, Colors.teal.shade700),
    };
    return ColoredBox(
      color: color,
      child: LayoutBuilder(builder: (context, constraints) {
        return Align(
          alignment: alignment,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: Colors.white, semanticLabel: constraints.maxWidth < 125 ? label : null),
              if (constraints.maxWidth >= 125) ...[
                const SizedBox(width: 6),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
              ],
            ]),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tile = pinnedCard
        ? PinnedConversationTile(key: ValueKey(chat.guid), chat: chat, controller: controller)
        : ConversationTile(
            key: ValueKey(chat.guid),
            chat: chat,
            controller: controller,
            deletedMode: showDeleted,
            autofocus: autofocus,
            onSelect: (isSelected) {
              if (isSelected) {
                controller.selectedChats.add(chat);
              } else {
                controller.selectedChats.removeWhere((item) => item.guid == chat.guid);
              }
              controller.updateSelectedChats();
            },
          );
    if (showDeleted) return tile;
    return Obx(() {
      if (!ss.settings.swipableConversationTiles.value || controller.selectedChats.isNotEmpty) return tile;
      final leftToRight = ss.settings.materialRightAction.value;
      final rightToLeft = ss.settings.materialLeftAction.value;
      final leftBackground = _background(leftToRight, Alignment.centerLeft);
      final rightBackground = _background(rightToLeft, Alignment.centerRight);
      return ConversationSwipe(
        key: ValueKey(chat.guid),
        leftToRight: leftToRight,
        rightToLeft: rightToLeft,
        onAction: (action) => _act(context, action),
        backgroundBuilder: (_, alignment) => alignment == Alignment.centerLeft ? leftBackground : rightBackground,
        child: tile,
      );
    });
  }
}
