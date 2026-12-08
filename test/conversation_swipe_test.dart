import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_swipe.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tileKey = ValueKey('test conversation');

  Widget list({
    required TextDirection direction,
    required Future<void> Function(MaterialSwipeAction) onAction,
    MaterialSwipeAction leftToRight = MaterialSwipeAction.delete,
    MaterialSwipeAction rightToLeft = MaterialSwipeAction.mark_read,
  }) {
    return MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: 320,
            height: 72,
            child: ConversationSwipe(
              key: tileKey,
              leftToRight: leftToRight,
              rightToLeft: rightToLeft,
              onAction: onAction,
              backgroundBuilder: (action, alignment) => Align(
                alignment: alignment,
                child: Text(action.name),
              ),
              child: const ColoredBox(color: Colors.white, child: Text('Conversation')),
            ),
          ),
        ),
      ),
    );
  }

  for (final direction in TextDirection.values) {
    testWidgets('physical swipe directions and a retained row in ${direction.name}', (tester) async {
      final actions = <MaterialSwipeAction>[];
      await tester.pumpWidget(list(
        direction: direction,
        onAction: (action) async { actions.add(action); },
      ));
      final tile = find.byKey(tileKey);
      final origin = tester.getCenter(find.text('Conversation'));

      await tester.drag(tile, const Offset(-240, 0));
      await tester.pumpAndSettle();
      expect(actions, [MaterialSwipeAction.mark_read]);
      expect(tester.getCenter(find.text('Conversation')), origin);

      await tester.drag(tile, const Offset(240, 0));
      await tester.pumpAndSettle();
      expect(actions, [MaterialSwipeAction.mark_read, MaterialSwipeAction.delete]);
      expect(tester.getCenter(find.text('Conversation')), origin);
    });
  }

  testWidgets('short drags do nothing and a configured pin runs once', (tester) async {
    final actions = <MaterialSwipeAction>[];
    final pending = Completer<void>();
    await tester.pumpWidget(list(
      direction: TextDirection.ltr,
      leftToRight: MaterialSwipeAction.pin,
      onAction: (action) {
        actions.add(action);
        return pending.future;
      },
    ));
    final tile = find.byKey(tileKey);
    await tester.timedDrag(tile, const Offset(34, 0), const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(actions, isEmpty);

    await tester.drag(tile, const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(actions, [MaterialSwipeAction.pin]);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Conversation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
