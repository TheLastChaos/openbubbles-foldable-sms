import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    ss.prefs = await SharedPreferences.getInstance();
  });

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await ss.prefs.clear();
    ss.settings = Settings();
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('fresh and previously unconfigured phones get the same physical swipe defaults', () {
    final oldDefaults = {
      'swipableConversationTiles': false,
      'materialRightAction': MaterialSwipeAction.pin.index,
      'materialLeftAction': MaterialSwipeAction.archive.index,
    };
    for (final settings in [Settings(), Settings.fromMap({}), Settings.fromMap(oldDefaults)]) {
      expect(settings.swipableConversationTiles.value, isTrue);
      expect(settings.materialRightAction.value, MaterialSwipeAction.delete);
      expect(settings.materialLeftAction.value, MaterialSwipeAction.mark_read);
    }
  });

  test('restoring customized legacy swipes preserves both mappings and their enabled state', () async {
    for (final enabled in [true, false]) {
      await Settings.updateFromMap({
        'swipableConversationTiles': enabled,
        'materialRightAction': MaterialSwipeAction.alerts.index,
        'materialLeftAction': MaterialSwipeAction.pin.index,
      });
      final reloaded = Settings.getSettings();
      expect(reloaded.swipableConversationTiles.value, enabled);
      expect(reloaded.materialRightAction.value, MaterialSwipeAction.alerts);
      expect(reloaded.materialLeftAction.value, MaterialSwipeAction.pin);
    }
  });

  test('explicitly disabling swipes survives a save even with the legacy action pair', () async {
    ss.settings.swipableConversationTiles.value = false;
    ss.settings.materialRightAction.value = MaterialSwipeAction.pin;
    ss.settings.materialLeftAction.value = MaterialSwipeAction.archive;
    await ss.settings.saveAsync();

    final reloaded = Settings.getSettings();
    expect(reloaded.swipableConversationTiles.value, isFalse);
    expect(reloaded.materialRightAction.value, MaterialSwipeAction.pin);
    expect(reloaded.materialLeftAction.value, MaterialSwipeAction.archive);
  });
}
