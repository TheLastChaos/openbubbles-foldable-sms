import 'package:bluebubbles/app/layouts/settings/widgets/content/next_button.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class DefaultSmsAppTile extends StatefulWidget {
  const DefaultSmsAppTile({super.key});

  @override
  State<DefaultSmsAppTile> createState() => _DefaultSmsAppTileState();
}

class _DefaultSmsAppTileState extends State<DefaultSmsAppTile> {
  static const _channel = MethodChannel('com.bluebubbles.messaging/sms_role');
  late Future<String?> _status;
  late final AppLifecycleListener _lifecycle;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    _status = _channel.invokeMethod<String>('status');
    _lifecycle = AppLifecycleListener(onResume: () {
      if (!_requesting) _refresh();
    });
  }

  void _refresh() {
    final status = _channel.invokeMethod<String>('status');
    setState(() {
      _status = status;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Use OpenBubbles as your default SMS app?'),
          content: const Text(
            'OpenBubbles will open SMS links from Contacts and other apps, save '
            'incoming texts, and show SMS notifications.\n\n'
            'Carrier sending is limited to plain-text SMS. Incoming MMS appear '
            'as notices only. Keep Google Messages as your default if you use '
            'its RCS chats.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep current default'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Set as default'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final status = await _channel.invokeMethod<String>('request');
      if (mounted && status == 'held' && (fs.androidInfo?.version.sdkInt ?? 0) >= 33) {
        if (await Permission.notification.isDenied && mounted) {
          await Permission.notification.request();
        }
      }
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.message ?? 'Please check Android’s default app settings.'),
        ));
      }
    } finally {
      if (mounted) {
        _requesting = false;
        _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _status,
      builder: (context, snapshot) {
        final held = snapshot.data == 'held';
        final available = snapshot.data == 'available';
        final checking = snapshot.connectionState != ConnectionState.done;
        final subtitle = switch (snapshot.data) {
          'held' => 'OpenBubbles is your default. Change it in Android’s default app settings.',
          'available' => 'Use OpenBubbles for SMS shortcuts and incoming texts',
          'unavailable' => 'Unavailable on this device',
          _ when checking => 'Checking Android’s default SMS app…',
          _ => 'Couldn’t check the default SMS app. Tap to retry.',
        };
        final action = switch (snapshot.data) {
          'available' => _request,
          'held' || 'unavailable' => null,
          _ => _refresh,
        };
        return SettingsTile(
          title: 'Default SMS app',
          subtitle: subtitle,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.chat_bubble_text_fill,
            materialIcon: Icons.sms_outlined,
            containerColor: Colors.green,
          ),
          trailing: held ? const Icon(Icons.check) : (available ? const NextButton() : null),
          onTap: _requesting || checking ? null : action,
        );
      },
    );
  }
}
