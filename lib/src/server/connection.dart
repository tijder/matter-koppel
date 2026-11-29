import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/io.dart';

import '../auth/auth_controller.dart';
import '../settings.dart';

typedef ChannelOpener = Future<StreamChannel<dynamic>> Function(Uri uri);

/// Thrown instead of sending a token where it could be read along.
class InsecureServerException implements Exception {
  const InsecureServerException();

  @override
  String toString() => 'A login is configured, so the server address must be wss://';
}

/// Opens the WebSockets to the Matter server, with the access token when a
/// login is configured.
final channelOpenerProvider = Provider<ChannelOpener>((ref) {
  // Dart does not use the certificates a person installs on Android, so a server
  // behind a private CA is only reachable when its CA is set in the app.
  final ca = ref.watch(settingsProvider.select((settings) => settings.trustedCa));
  return (uri) async {
    final token = await ref.read(authProvider.notifier).accessToken();
    if (token != null && !tokenSafe(uri)) throw const InsecureServerException();

    final context = SecurityContext(withTrustedRoots: true);
    if (ca.isNotEmpty) context.setTrustedCertificatesBytes(utf8.encode(ca));
    final channel = IOWebSocketChannel.connect(
      uri,
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
      // A gateway in between closes a stream that stays silent for minutes, and
      // the command socket is silent for as long as commissioning takes.
      pingInterval: const Duration(seconds: 20),
      connectTimeout: const Duration(seconds: 10),
      customClient: HttpClient(context: context),
    );
    await channel.ready;
    return channel;
  };
});
