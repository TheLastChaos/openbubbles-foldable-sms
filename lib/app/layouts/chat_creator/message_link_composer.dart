import 'package:bluebubbles/app/layouts/chat_creator/chat_creator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/conversation_view.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/ui/ui_helpers.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/sms_compose_request.dart';
import 'package:bluebubbles/services/local_sms_service.dart';
import 'package:bluebubbles/services/network/backend_service.dart';
import 'package:bluebubbles/services/rustpush/rustpush_service.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:telephony_plus/telephony_plus.dart' show TelephonyPlus;

enum MessageLinkTransport { iMessage, sms, ask }

Future<MessageLinkTransport> resolveMessageLink(
  String number, {
  required Future<bool> Function(String) checkIMessage,
  required bool hasIMessageChat,
}) async {
  try {
    final available = await checkIMessage(number).timeout(const Duration(seconds: 10));
    return available ? MessageLinkTransport.iMessage : MessageLinkTransport.sms;
  } catch (_) {
    return hasIMessageChat ? MessageLinkTransport.iMessage : MessageLinkTransport.ask;
  }
}

Chat? directIMessageForLink(Iterable<Chat> chats, Set<String> addresses) {
  for (final chat in chats) {
    if (chat.dateDeleted == null && chat.isIMessage && !chat.isRoutingStub && !chat.isGroup &&
        chat.participants.length == 1 && addresses.contains(chat.participants.single.address)) {
      return chat;
    }
  }
  return null;
}

/// Resolves the external recipient before entering the ordinary conversation UI.
class MessageLinkComposer extends StatefulWidget {
  const MessageLinkComposer({super.key, required this.draft, required this.isCurrent});

  final SmsComposeRequest draft;
  final bool Function() isCurrent;

  @override
  State<MessageLinkComposer> createState() => _MessageLinkComposerState();
}

class _MessageLinkComposerState extends State<MessageLinkComposer> {
  static final _creating = <String, Future<Chat>>{};
  late Future<Widget?> _result = _resolve();
  bool get _active => mounted && widget.isCurrent();

  Chat? _directIMessage(String number) {
    final raw = widget.draft.address;
    final addresses = {number, raw, raw.replaceAll(RegExp(r'[ ().-]'), '')};
    final query = (Database.chats.query(Chat_.dateDeleted.isNull())
          ..linkMany(Chat_.handles, Handle_.address.oneOf(addresses.toList()))
          ..order(Chat_.dbOnlyLatestMessageDate, flags: Order.descending))
        .build();
    try {
      return directIMessageForLink(query.find(), addresses);
    } finally {
      query.close();
    }
  }

  Future<Widget?> _resolve({bool chooseSms = false}) async {
    final draft = widget.draft;
    final number = await TelephonyPlus().normalizeSmsAddress(draft.address);
    if (!RegExp(r'^\+?[0-9]+$').hasMatch(number)) {
      throw const FormatException('Choose one phone number to start a conversation.');
    }
    if (!_active) return null;
    Chat? chat;
    var switchedFromIMessage = false;
    if (!chooseSms) {
      chat = _directIMessage(number);
      final transport = await resolveMessageLink(number,
          checkIMessage: backend.handleiMessageState, hasIMessageChat: chat != null);
      if (!_active) return null;
      if (transport == MessageLinkTransport.ask) return null;
      if (transport == MessageLinkTransport.sms) {
        switchedFromIMessage = chat != null;
        chooseSms = true;
      } else if (chat == null) {
        // The HTTP backend may require the first message to create its thread.
        if (backend is! RustPushBackend) {
          return ChatCreator(
            initialSelected: [SelectedContact(displayName: number, address: number, isIMessage: true)],
            initialText: draft.body,
          );
        }
        // Two launches for the same recipient can finish their lookups together.
        chat = _directIMessage(number) ?? await _creating.putIfAbsent(number, () =>
            backend.createChat([number], null, 'iMessage').whenComplete(() { _creating.remove(number); }));
      }
    }
    if (chooseSms) chat = await localSms.startConversation(number);
    if (!_active) return null;
    final conversation = Chat.findOne(guid: chat!.guid) ?? chat;
    return ConversationView(
      chat: conversation,
      onInit: () {
        if (!_active) return;
        if (switchedFromIMessage) {
          showSnackbar('SMS', 'The current lookup could not confirm iMessage for this number.');
        }
        final body = draft.body;
        if (body == null || body.isEmpty) return;
        final view = cvc(conversation);
        final controller = view.textController;
        final savedDraft = conversation.textFieldText;
        if (controller.text.isEmpty && savedDraft != null && savedDraft.isNotEmpty) {
          final annotations = conversation.textFieldAnnotations;
          if (annotations == null) {
            controller.text = savedDraft;
          } else {
            controller.restoreAnnotations(savedDraft, annotations);
          }
        }
        if (controller.text == body) return;
        controller.insert(
          TextSelection.collapsed(offset: controller.text.length),
          controller.text.isEmpty ? body : '\n$body',
          moveCursor: 0,
        );
        view.chat.textFieldText = controller.text;
        view.chat.textFieldAnnotations = controller.saveAnnotations();
        view.chat.save(updateTextFieldText: true, updateTextFieldAnnotations: true);
      },
    );
  }

  void _retry({bool chooseSms = false}) {
    final next = _resolve(chooseSms: chooseSms);
    setState(() {
      _result = next;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget?>(
    future: _result,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) return snapshot.data!;
      final checking = snapshot.connectionState != ConnectionState.done;
      final error = snapshot.error;
      final status = switch (error) {
        FormatException() => error.message,
        null => 'Couldn’t check iMessage availability for this number.',
        _ => 'Could not open this conversation. Check your connection and permissions.',
      };
      return Scaffold(
        appBar: AppBar(title: Text(widget.draft.address)),
        body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (checking) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              const Text('Opening conversation…'),
            ] else ...[
              Text(status),
              if (error is! FormatException) Wrap(spacing: 12, children: [
                TextButton(onPressed: () => _retry(), child: const Text('Retry')),
                TextButton(onPressed: () => _retry(chooseSms: true), child: const Text('Use SMS')),
              ]),
            ],
          ]),
        )),
      );
    },
  );
}
