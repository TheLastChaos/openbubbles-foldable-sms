/// A request to open an editable, single-recipient SMS draft.
class SmsComposeRequest {
  const SmsComposeRequest._(this.address, this.body);

  final String address;
  final String? body;

  factory SmsComposeRequest.parse(String? data, {Map<dynamic, dynamic>? extras}) {
    final uri = Uri.tryParse(data ?? '');
    if (uri == null) throw const FormatException('Invalid SMS link.');
    if (uri.scheme == 'mms' || uri.scheme == 'mmsto' ||
        extras?['android.intent.extra.STREAM'] != null ||
        extras?['android.intent.extra.SUBJECT'] != null ||
        extras?['subject'] != null) {
      throw const FormatException('MMS is disabled in OpenBubbles.');
    }
    if ((uri.scheme != 'sms' && uri.scheme != 'smsto') ||
        uri.hasFragment) {
      throw const FormatException('Invalid SMS link.');
    }

    // Chrome intent links can put the number in the authority (sms://+420...).
    final String address;
    if (uri.hasAuthority) {
      address = Uri.decodeComponent(uri.authority);
      if ((uri.path.isNotEmpty && uri.path != '/') ||
          (address.isNotEmpty && !RegExp(r'^\+?[0-9]+$').hasMatch(address))) {
        throw const FormatException('Invalid SMS link.');
      }
    } else {
      address = Uri.decodeComponent(uri.path).trim();
    }
    if (RegExp(r'[,;/\x00-\x1f]').hasMatch(address)) {
      throw const FormatException('Choose one SMS recipient.');
    }
    // SMS URIs use percent encoding. A literal plus in the body is text.
    final query = Uri.splitQueryString(uri.query.replaceAll('+', '%2B'));
    if (query.containsKey('subject')) {
      throw const FormatException('MMS is disabled in OpenBubbles.');
    }
    final smsBody = extras?['sms_body'];
    final extraText = extras?['android.intent.extra.TEXT'];
    final body = smsBody is String ? smsBody : extraText is String ? extraText : query['body'];
    return SmsComposeRequest._(address, body);
  }
}
