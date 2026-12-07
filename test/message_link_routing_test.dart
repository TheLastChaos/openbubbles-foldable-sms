import 'package:bluebubbles/app/layouts/chat_creator/message_link_composer.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only an exact active one-to-one iMessage history is eligible', () {
    final target = Handle(address: '+420777123456');
    final direct = Chat(guid: 'direct', participants: [target]);
    final candidates = [
      Chat(guid: 'other-country', participants: [Handle(address: '+1420777123456')]),
      Chat(guid: 'local-sms:target', participants: [target]),
      Chat(guid: 'SMS-bridge', participants: [target]),
      Chat(guid: 'group', participants: [target, Handle(address: '+420111111111')]),
      Chat(guid: 'one-member-group', style: 43, participants: [target]),
      Chat(guid: 'stub', isRoutingStub: true, participants: [target]),
      Chat(guid: 'deleted', dateDeleted: DateTime(2020), participants: [target]),
    ];
    expect(directIMessageForLink(candidates, {target.address}), isNull);
    expect(directIMessageForLink([...candidates, direct], {target.address}), same(direct));
  });

  test('a fresh iMessage result takes precedence over past conversations', () async {
    const number = '+420777123456';
    for (final hasHistory in [false, true]) {
      for (final registered in [false, true]) {
        final checked = <String>[];
        final method = await resolveMessageLink(number, hasIMessageChat: hasHistory,
            checkIMessage: (recipient) async {
              checked.add(recipient);
              return registered;
            });
        expect(method, registered ? MessageLinkTransport.iMessage : MessageLinkTransport.sms);
        expect(checked, [number]);
      }
    }
  });

  test('an unavailable lookup reopens known iMessage history or asks for a choice', () async {
    for (final hasHistory in [false, true]) {
      final method = await resolveMessageLink('+420777123456', hasIMessageChat: hasHistory,
          checkIMessage: (_) async => throw StateError('offline'));
      expect(method, hasHistory ? MessageLinkTransport.iMessage : MessageLinkTransport.ask);
    }
  });
}
