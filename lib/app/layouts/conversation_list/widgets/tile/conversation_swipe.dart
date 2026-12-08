import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:flutter/material.dart';

/// Runs a conversation action after a physical swipe and returns surviving rows to rest.
class ConversationSwipe extends StatelessWidget {
  const ConversationSwipe({
    required Key key,
    required this.child,
    required this.leftToRight,
    required this.rightToLeft,
    required this.onAction,
    required this.backgroundBuilder,
  }) : super(key: key);

  final Widget child;
  final MaterialSwipeAction leftToRight;
  final MaterialSwipeAction rightToLeft;
  final Future<void> Function(MaterialSwipeAction) onAction;
  final Widget Function(MaterialSwipeAction, Alignment) backgroundBuilder;

  @override
  Widget build(BuildContext context) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final startAction = ltr ? leftToRight : rightToLeft;
    final endAction = ltr ? rightToLeft : leftToRight;
    return Dismissible(
      key: ValueKey(key),
      background: backgroundBuilder(startAction, ltr ? Alignment.centerLeft : Alignment.centerRight),
      secondaryBackground: backgroundBuilder(endAction, ltr ? Alignment.centerRight : Alignment.centerLeft),
      confirmDismiss: (direction) async {
        await onAction(direction == DismissDirection.startToEnd ? startAction : endAction);
        // The chat list owns removal/reordering. A read toggle or cancelled delete keeps this row.
        return false;
      },
      child: child,
    );
  }
}
