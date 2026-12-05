import 'dart:async';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';

class ChatLifecycleManager {
  late Chat chat;
  late final StreamSubscription sub;
  late final StreamSubscription sub2;

  bool isActive = false;
  bool isAlive = false;
  ConversationViewController? controller;

  ChatLifecycleManager(this.chat) {
    if (!kIsWeb) {
      final chatQuery = Database.chats.query(Chat_.guid.equals(chat.guid)).watch();
      sub = chatQuery.listen((Query<Chat> query) async{
        final _chat = await runAsync(() {
          return Database.chats.get(chat.id!);
        });
        if (_chat != null) {
          bool shouldSort = chat.latestMessage.dateCreated != _chat.latestMessage.dateCreated;
          chats.updateChat(_chat, shouldSort: shouldSort);
          chat = _chat.merge(chat);
        }
      });
      // Keep participants cached by the list and the active conversation in sync.
      eventDispatcher.stream.listen((event) {
        final changes = event.item2;
        if (event.item1 != 'update-contacts' || changes == null || changes.isEmpty) return;
        var updated = false;
        for (final handle in chat.participants) {
          if (changes.last.contains(handle.id)) {
            handle.contactRelation.target = Database.handles.get(handle.id!)?.contact;
            updated = true;
          } else if (changes.first.contains(handle.contactRelation.targetId)) {
            handle.contactRelation.target = Database.contacts.get(handle.contactRelation.targetId);
            updated = true;
          }
        }
        if (updated) {
          chat.getTitle();
          chats.updateChat(chat, override: true);
        }
      });
    } else {
      sub = WebListeners.chatUpdate.listen((_chat) {
        chats.updateChat(_chat, shouldSort: false);
        chat = _chat.merge(chat);
      });
      sub2 = WebListeners.newMessage.listen((tuple) {
        final message = tuple.item1;
        final _chat = tuple.item2;
        if (_chat?.guid == chat.guid &&
            (chat.latestMessage.dateCreated!.millisecondsSinceEpoch == 0 || message.dateCreated!.isAfter(chat.latestMessage.dateCreated!))) {
          chats.updateChat(_chat!, shouldSort: true);
          chat = _chat.merge(chat);
          chat.latestMessage = message;
        }
      });
    }
  }
}
