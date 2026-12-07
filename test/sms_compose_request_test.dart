import 'package:bluebubbles/services/backend/java_dart_interop/sms_compose_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Contacts shortcut preserves a local number for SIM-based normalization', () {
    final draft = SmsComposeRequest.parse('smsto:777123456');
    expect(draft.address, '777123456');
    expect(draft.body, isNull);
  });

  test('accepts a text draft for a number or a blank composer', () {
    final draft = SmsComposeRequest.parse('sms:%2B420777123456?body=A+B%20%26%20C');
    expect(draft.address, '+420777123456');
    expect(draft.body, 'A+B & C');
    expect(SmsComposeRequest.parse('smsto:?body=hello').address, isEmpty);
  });

  test('opens Chrome SMS intent links with one phone-number authority', () {
    final draft = SmsComposeRequest.parse('sms://+420777123456/?body=Meet%20at%2010');
    expect(draft.address, '+420777123456');
    expect(draft.body, 'Meet at 10');
    expect(SmsComposeRequest.parse('smsto://012345678').address, '012345678');
    for (final data in ['sms://example.org', 'sms://me@123', 'sms://123:80',
      'sms://123/456', 'sms://123%2C456']) {
      expect(() => SmsComposeRequest.parse(data), throwsFormatException, reason: data);
    }
  });

  test('reads typed Android extras before the URI body', () {
    const data = 'sms:123?body=query';
    expect(SmsComposeRequest.parse(data, extras: {'sms_body': 'extra'}).body, 'extra');
    expect(SmsComposeRequest.parse(data, extras: {'android.intent.extra.TEXT': 'text'}).body, 'text');
    expect(SmsComposeRequest.parse(data, extras: {'sms_body': 10}).body, 'query');
  });

  test('preserves an existing alphanumeric sender for a notification tap', () {
    expect(SmsComposeRequest.parse('smsto:My%20Bank').address, 'My Bank');
  });

  test('rejects groups, MMS, attachments and unrelated URI schemes', () {
    for (final data in ['smsto:123,456', 'sms:123%3B456', 'mmsto:123', 'mms:123',
      'sms:123?subject=photo', 'https://example.com', 'sms://host/123']) {
      expect(() => SmsComposeRequest.parse(data), throwsFormatException, reason: data);
    }
    expect(() => SmsComposeRequest.parse('smsto:123', extras: {
      'android.intent.extra.STREAM': 'content://photo/1',
    }), throwsFormatException);
  });
}
