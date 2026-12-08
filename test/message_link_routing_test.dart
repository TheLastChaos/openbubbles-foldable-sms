import 'package:bluebubbles/app/layouts/chat_creator/recipient_transport.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the composer resolves a transport after recipient selection', () {
    expect(composerTransport([], singlePhone: false), isNull);
    expect(composerTransport([null], singlePhone: true), RecipientTransport.ask);
    expect(composerTransport([true], singlePhone: true), RecipientTransport.iMessage);
    expect(composerTransport([false], singlePhone: true), RecipientTransport.sms);
    expect(composerTransport([true, null], singlePhone: false), RecipientTransport.ask);
    expect(composerTransport([true, true], singlePhone: false), RecipientTransport.iMessage);
    expect(composerTransport([true, false], singlePhone: false), RecipientTransport.unavailable);
    expect(composerTransport([false], singlePhone: false), RecipientTransport.unavailable);
  });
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
    expect(directIMessageForRecipient(candidates, {target.address}), isNull);
    expect(directIMessageForRecipient([...candidates, direct], {target.address}), same(direct));
  });

  test('a fresh iMessage result takes precedence over past conversations', () async {
    const number = '+420777123456';
    for (final hasHistory in [false, true]) {
      for (final registered in [false, true]) {
        final checked = <String>[];
        final method = await resolveRecipientTransport(number, hasIMessageChat: hasHistory,
            checkIMessage: (recipient) async {
              checked.add(recipient);
              return registered;
            });
        expect(method, registered ? RecipientTransport.iMessage : RecipientTransport.sms);
        expect(checked, [number]);
      }
    }
  });

  test('an unavailable lookup reopens known iMessage history or asks for a choice', () async {
    for (final hasHistory in [false, true]) {
      final method = await resolveRecipientTransport('+420777123456', hasIMessageChat: hasHistory,
          checkIMessage: (_) async => throw StateError('offline'));
      expect(method, hasHistory ? RecipientTransport.iMessage : RecipientTransport.ask);
    }
  });
}
