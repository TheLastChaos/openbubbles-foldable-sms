import 'package:bluebubbles/database/models.dart';
// The generated ObjectBox binding writes this format, including on machines without its native library.
// ignore: depend_on_referenced_packages
import 'package:flat_buffers/flat_buffers.dart' as fb;
import 'package:flutter_test/flutter_test.dart';
import 'package:objectbox/internal.dart' show EntityDefinition;

void main() {
  Message message(String guid, int minute, {bool outgoing = false}) =>
      Message(guid: guid, dateCreated: DateTime.utc(2026, 1, 1, 0, minute), isFromMe: outgoing);

  test('a local mark identifies the incoming message even after an outgoing reply', () {
    final received = message('incoming', 1);
    final outgoing = message('outgoing', 2, outgoing: true);
    for (final guid in ['iMessage;-;test', 'local-sms:test']) {
      final chat = Chat(guid: guid, latestMessage: outgoing, hasUnreadMessage: true, lastReadMessageGuid: 'cloud-cursor');

      expect(chat.toggleLocalReadFor(received), isTrue);
      expect(chat.hasUnreadMessage, isFalse);
      expect(chat.locallyMarkedMessageGuid, received.guid);
      expect(chat.keepsLocalReadMark([outgoing]), isTrue);
      expect(chat.toggleLocalReadFor(received), isFalse);
      expect(chat.hasUnreadMessage, isTrue);
      expect(chat.locallyMarkedMessageGuid, received.guid);

      // Apple’s receipt and synced scroll position are separate from this mark.
      expect(received.dateRead, isNull);
      expect(outgoing.dateRead, isNull);
      expect(chat.lastReadMessageGuid, 'cloud-cursor');
    }
  });

  test('a new incoming message takes over the usual unread status, including a mixed SMS batch', () {
    final chat = Chat(guid: 'thread', hasUnreadMessage: false);
    final first = message('first', 1);
    final second = message('second', 2);
    final sent = message('out', 3, outgoing: true);
    chat.toggleLocalReadFor(first);
    expect(chat.keepsLocalReadMark([second]), isFalse);
    expect(chat.keepsLocalReadMark([second, sent]), isFalse);
    expect(chat.toggleLocalReadFor(second), isTrue);
    expect(chat.locallyMarkedMessageGuid, second.guid);
  });

  test('empty, sent-only and deleted messages cannot acquire a local unread mark', () {
    final chat = Chat(guid: 'empty');
    chat.toggleLastReceivedReadLocally();
    expect(chat.toggleLocalReadFor(message('sent', 1, outgoing: true)), isNull);
    expect(chat.toggleLocalReadFor(message('deleted', 2)..dateDeleted = DateTime.utc(2026)), isNull);
    expect(chat.hasUnreadMessage, isFalse);
    expect(chat.locallyMarkedMessageGuid, isNull);
    expect(chat.keepsLocalReadMark([message('sent', 1, outgoing: true)]), isFalse);
  });

  test('the local mark is persisted by ObjectBox and is optional for existing records', () {
    final binding = getObjectBoxModel().bindings[Chat]! as EntityDefinition<Chat>;
    final property = binding.model.properties.singleWhere((p) => p.name == 'locallyMarkedMessageGuid');
    String? storedMark(Chat chat) {
      final builder = fb.Builder();
      binding.objectToFB(chat, builder);
      final buffer = fb.BufferContext.fromBytes(builder.buffer);
      return const fb.StringReader().vTableGetNullable(buffer, buffer.derefObject(0), 2 + 2 * property.id.id);
    }

    final chat = Chat(guid: 'existing');
    expect(storedMark(chat), isNull);
    chat.toggleLocalReadFor(message('locally-marked', 1));
    expect(storedMark(chat), 'locally-marked');
    expect(chat.toMap().containsKey('locallyMarkedMessageGuid'), isFalse);
  });

  test('pinned carrier and iMessage conversations stay above newer unpinned activity', () {
    final sms = Chat(guid: 'local-sms:test', isPinned: true, pinnedIndex: 1, latestMessage: message('sms', 1));
    final im = Chat(guid: 'iMessage;-;test', isPinned: true, pinnedIndex: 0, latestMessage: message('im', 2));
    final recent = Chat(guid: 'other', latestMessage: message('other-message', 3));
    final chats = [recent, sms, im]..sort(Chat.sort);
    expect(chats, [im, sms, recent]);
    sms.isPinned = false;
    chats.sort(Chat.sort);
    expect(chats, [im, recent, sms]);
  });
}
