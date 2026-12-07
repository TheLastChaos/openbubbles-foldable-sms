import 'package:bluebubbles/app/layouts/settings/widgets/default_sms_app_tile.dart';
import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('SMS role changes require consent and reflect the Android role',
      (tester) async {
    ss.settings = Settings();
    const channel = MethodChannel('com.bluebubbles.messaging/sms_role');
    final messenger = tester.binding.defaultBinaryMessenger;
    var role = 'available';
    var grantInPicker = false;
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'notificationsBlocked') return false;
      if (call.method == 'request') {
        requests++;
        if (grantInPicker) role = 'held';
      } else {
        expect(call.method, 'status');
      }
      return role;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: DefaultSmsAppTile()),
    ));
    await tester.pumpAndSettle();
    final tile = find.text('Default SMS app');
    Future<void> tapAndSettle(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(requests, 0);
    await tapAndSettle(tile);
    expect(find.textContaining('RCS chats'), findsOneWidget);
    await tapAndSettle(find.text('Keep current default'));
    expect(requests, 0);

    await tapAndSettle(tile);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(requests, 0);

    await tapAndSettle(tile);
    await tapAndSettle(find.text('Set as default'));
    expect(requests, 1);
    expect(find.textContaining('Use OpenBubbles for SMS shortcuts'), findsOneWidget);

    grantInPicker = true;
    await tapAndSettle(tile);
    await tapAndSettle(find.text('Set as default'));
    expect(requests, 2);
    expect(find.textContaining('OpenBubbles is your default'), findsOneWidget);

    role = 'available';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('Use OpenBubbles for SMS shortcuts'), findsOneWidget);
    expect(requests, 2);
  });

  testWidgets('a default SMS app with blocked alerts opens notification settings on tap',
      (tester) async {
    ss.settings = Settings();
    const channel = MethodChannel('com.bluebubbles.messaging/sms_role');
    final messenger = tester.binding.defaultBinaryMessenger;
    var blocked = true;
    var settingsOpens = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return 'held';
        case 'notificationsBlocked':
          return blocked;
        case 'openNotificationSettings':
          settingsOpens++;
          return null;
        default:
          fail('Unexpected ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DefaultSmsAppTile())));
    await tester.pumpAndSettle();
    expect(find.textContaining('SMS notifications are off'), findsOneWidget);
    expect(settingsOpens, 0);
    await tester.tap(find.text('Default SMS app'));
    await tester.pumpAndSettle();
    expect(settingsOpens, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    blocked = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('SMS notifications are off'), findsNothing);
    expect(find.textContaining('OpenBubbles is your default'), findsOneWidget);
    expect(settingsOpens, 1);
  });
}
