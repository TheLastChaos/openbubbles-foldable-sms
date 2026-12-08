import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/ui/ui_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:telephony_plus/telephony_plus.dart' as telephony;

final localSms = LocalSmsService();

class LocalSmsService with WidgetsBindingObserver {
  final _telephony = telephony.TelephonyPlus();
  static final _phoneNumber = RegExp(r'^\+?[0-9]+$');

  bool _started = false;
  StreamSubscription<void>? _changes;
  Timer? _debounce;
  DateTime? _lastQueryAt;
  Future<void> _sync = Future.value();

  bool get available => !kIsWeb && Platform.isAndroid;

  Future<void> start() async {
    if (!available || ls.isBubble) return;
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    await _refresh(full: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh(full: true));
    }
  }

  Future<bool> _hasPermission({bool forSending = false}) async =>
      await mcs.invokeMethod(forSending ? 'can-send-local-sms' : 'can-read-local-sms') == true;

  Future<bool> ensureAccess({bool forSending = false}) async {
    if (!available) return false;
    final alreadyGranted = await _hasPermission(forSending: forSending);
    if (!alreadyGranted) {
      // The permission plugin returns one status for SMS, MMS and WAP together.
      await _telephony.requestPermissions();
      if (!await _hasPermission(forSending: forSending)) return false;
    }
    if (forSending) return true;
    if (!_started && !ls.isBubble) {
      await start();
    } else if (!alreadyGranted || _lastQueryAt == null) {
      await _refresh(full: true);
    }
    return true;
  }

  Future<Chat> startConversation(String address, {bool allowExistingSender = false}) async {
    if (!await ensureAccess()) {
      throw StateError('Allow SMS permission to send messages and read SMS history.');
    }
    final normalized = (await _telephony.normalizeSmsAddress(address)).trim();
    Chat? chat;
    if (_phoneNumber.hasMatch(normalized)) {
      chat = _chatForAddress(normalized);
    } else if (allowExistingSender) {
      // Notifications from alphanumeric senders open their read-only history.
      await _refresh();
      chat = Chat.findOne(guid: _guidForAddress(normalized));
    }
    if (chat == null) throw ArgumentError('SMS requires one phone number.');
    if (chat.dateDeleted != null) {
      chat.dateDeleted = null;
      chat.save(updateDateDeleted: true);
    }
    await _showChat(chat);
    return chat;
  }

  Future<void> send(Chat chat, String text) async {
    if (!chat.isLocalSms || chat.participants.length != 1 || text.trim().isEmpty) {
      throw ArgumentError('SMS requires text and one phone number.');
    }
    final address = chat.participants.single.address;
    if (!_phoneNumber.hasMatch(address)) {
      throw ArgumentError('This SMS sender cannot receive replies.');
    }
    if (!await ensureAccess(forSending: true)) {
      throw StateError('Allow SMS permission to send messages.');
    }
    final status = await _telephony.sendSMS(
      address: address,
      message: text,
      onHistorySaveFailed: () => showSnackbar('SMS sent', 'Android could not update this conversation’s sent history.'),
    );
    if (status != -1) {
      if (status == 99999999) {
        throw StateError('Android did not confirm the SMS send. Check the conversation before retrying.');
      }
      throw StateError('Android could not send the SMS (status $status).');
    }
    await _refresh();
  }

  Future<void> markRead(Message through) => _updateRead(through);

  Future<void> markMessageRead(Message message, {required bool read}) => _updateRead(message, messageRead: read);

  Future<void> _updateRead(Message message, {bool? messageRead}) async {
    const prefix = 'local-sms-message:';
    final guid = message.guid;
    if (!available || guid == null || !guid.startsWith(prefix)) return;
    final id = int.tryParse(guid.substring(prefix.length));
    if (id == null) return;
    try {
      await mcs.invokeMethod('mark-local-sms-read', {'id': id, if (messageRead != null) 'read': messageRead});
    } catch (error, stack) {
      Logger.warn('Could not update Android SMS read state', error: error, trace: stack);
    }
  }

  bool _isVisible(Chat chat) =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed && cm.isChatActive(chat.guid);

  Future<void> _refresh({bool full = false}) {
    _sync = _sync.then((_) async {
      if (!await _hasPermission()) {
        await _changes?.cancel();
        _changes = null;
        _lastQueryAt = null;
        return;
      }

      _changes ??= _telephony.smsChanges.listen((_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 250), () => unawaited(_refresh()));
      }, onError: (Object error, StackTrace stack) {
        Logger.warn('Could not watch Android SMS changes', error: error, trace: stack);
      });

      final queriedAt = DateTime.now();
      // A row already in the provider can change from outbox to sent.
      final since = full ? null : _lastQueryAt?.subtract(const Duration(minutes: 5));
      final rows = await _telephony.querySmsMessages(since: since);
      await _import(rows);
      _lastQueryAt = queriedAt;

      if (full) {
        await _restoreListMembership();
      }
    }).catchError((Object error, StackTrace stack) {
      Logger.warn('Could not read Android SMS history', error: error, trace: stack);
    });
    return _sync;
  }

  String _guidForAddress(String address) => '${Chat.localSmsGuidPrefix}${Uri.encodeComponent(address)}';

  Chat _chatForAddress(String address) {
    final guid = _guidForAddress(address);
    return Chat.findOne(guid: guid) ??
        Chat(
          guid: guid,
          participants: [Handle(address: address, service: 'SMS')],
        ).save();
  }

  Future<void> _showChat(Chat chat) async {
    if (chat.dateDeleted == null && !chats.updateChat(chat, shouldSort: true)) {
      await chats.addChat(chat);
    }
  }

  Future<void> _restoreListMembership() async {
    final query = Database.chats
        .query(Chat_.guid.startsWith(Chat.localSmsGuidPrefix).and(Chat_.dateDeleted.isNull()))
        .build();
    try {
      final listed = chats.chats.map((chat) => chat.guid).toSet();
      // The main chat loader can replace the displayed list during startup.
      for (final chat in query.find()) {
        if (!listed.contains(chat.guid)) {
          await _showChat(chat);
        }
      }
    } finally {
      query.close();
    }
  }

  Future<void> _import(List<telephony.SmsMessage> rows) async {
    const batchSize = 500;
    for (var offset = 0; offset < rows.length; offset += batchSize) {
      final group = rows.skip(offset).take(batchSize);
      final changed = Database.runInTransaction(TxMode.write, () {
        final candidates = <String, telephony.SmsMessage>{
          for (final row in group)
            if ((row.normalizedAddress ?? '').isNotEmpty && row.body != null && row.date != null)
              'local-sms-message:${row.id}': row,
        };
        if (candidates.isEmpty) return <Chat>[];

        final query = Database.messages.query(Message_.guid.oneOf(candidates.keys.toList())).build();
        try {
          for (final existing in query.find()) {
            candidates.remove(existing.guid);
          }
        } finally {
          query.close();
        }

        final byAddress = <String, List<Message>>{};
        final unreadByAddress = <String, bool>{};
        for (final entry in candidates.entries) {
          final row = entry.value;
          final address = row.normalizedAddress!;
          final fromMe = row.type == telephony.MessageType.sent;
          final body = row.body!;
          byAddress.putIfAbsent(address, () => []).add(
                Message(
                  guid: entry.key,
                  dateCreated: row.date,
                  isFromMe: fromMe,
                  text: body,
                  attributedBody: [AttributedBody.raw(body)],
                ),
              );
          unreadByAddress[address] = !fromMe && !row.read;
        }

        final changed = <Chat>[];
        for (final entry in byAddress.entries) {
          final chat = _chatForAddress(entry.key);
          final previous = chat.latestMessage;
          final newest = entry.value.last;
          final isNewest = !newest.dateCreated!.isBefore(previous.dateCreated!);
          for (final message in entry.value) {
            message.chat.target = chat;
          }
          Database.messages.putMany(entry.value);
          final visible = _isVisible(chat);
          final newerMessages = entry.value.where((m) => !m.dateCreated!.isBefore(previous.dateCreated!));
          final updateUnread = isNewest && (visible || !chat.keepsLocalReadMark(newerMessages));
          if (isNewest) {
            chat.latestMessage = newest;
            if (updateUnread) chat.hasUnreadMessage = unreadByAddress[entry.key]! && !visible;
            chat.dateDeleted = null;
          }
          chat.save(updateHasUnreadMessage: updateUnread, updateDateDeleted: isNewest);
          changed.add(chat);
        }
        return changed;
      });

      for (final chat in changed) {
        await _showChat(chat);
        if (_isVisible(chat)) await markRead(chat.latestMessage);
      }
    }
  }
}
