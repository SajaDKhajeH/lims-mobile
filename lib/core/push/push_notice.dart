import 'package:firebase_messaging/firebase_messaging.dart';

/// A push message received while the app is open.
class PushNotice {
  const PushNotice({required this.title, required this.body, this.openUri});

  final String title;
  final String body;

  /// Where a tap leads, or null when the message has no usable link.
  final Uri? openUri;

  /// Null for a data-only message: there is nothing to show.
  static PushNotice? fromMessage(RemoteMessage message) {
    final title = message.notification?.title?.trim() ?? '';
    final body = message.notification?.body?.trim() ?? '';
    if (title.isEmpty && body.isEmpty) return null;
    return PushNotice(title: title, body: body, openUri: callbackUriOf(message));
  }
}

/// The Messaging service puts the link in `data.callbackUrl`; the portal's web
/// push worker reads the same key. Like there, only https links are opened.
Uri? callbackUriOf(RemoteMessage message) {
  final raw = message.data['callbackUrl'];
  if (raw is! String) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri;
}
