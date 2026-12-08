import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';

enum RecipientTransport { iMessage, sms, ask, unavailable }

Future<RecipientTransport> resolveRecipientTransport(
  String number, {
  required Future<bool> Function(String) checkIMessage,
  required bool hasIMessageChat,
}) async {
  try {
    final available = await checkIMessage(number).timeout(const Duration(seconds: 10));
    return available ? RecipientTransport.iMessage : RecipientTransport.sms;
  } catch (_) {
    return hasIMessageChat ? RecipientTransport.iMessage : RecipientTransport.ask;
  }
}

Chat? directIMessageForRecipient(Iterable<Chat> chats, Set<String> addresses, {bool includeDeleted = false}) {
  for (final chat in chats) {
    if ((includeDeleted || chat.dateDeleted == null) && chat.isIMessage && !chat.isRoutingStub && !chat.isGroup &&
        chat.participants.length == 1 && addresses.contains(chat.participants.single.address)) {
      return chat;
    }
  }
  return null;
}

Chat? findDirectIMessage(String raw, String number, {bool includeDeleted = false}) {
  final addresses = {number, raw, raw.replaceAll(RegExp(r'[ ().-]'), '')};
  final query = (Database.chats.query(includeDeleted ? null : Chat_.dateDeleted.isNull())
        ..linkMany(Chat_.handles, Handle_.address.oneOf(addresses.toList()))
        ..order(Chat_.dbOnlyLatestMessageDate, flags: Order.descending))
      .build();
  try {
    return directIMessageForRecipient(query.find(), addresses, includeDeleted: includeDeleted);
  } finally {
    query.close();
  }
}

RecipientTransport? composerTransport(Iterable<bool?> registration, {required bool singlePhone}) {
  if (registration.isEmpty) return null;
  if (registration.contains(null)) return RecipientTransport.ask;
  if (registration.contains(false)) {
    return singlePhone ? RecipientTransport.sms : RecipientTransport.unavailable;
  }
  return RecipientTransport.iMessage;
}
