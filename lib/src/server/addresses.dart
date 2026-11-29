/// Turns what a person types into the base WebSocket URL of a matter-server.
///
/// Accepts `host:5580`, `ws://…`, `wss://…`, `http(s)://…` and a trailing `/ws`
/// or `/ble`. Returns null when no host can be made out.
Uri? parseServerUrl(String input) {
  var text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  if (!text.contains('://')) text = 'ws://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final scheme = switch (uri.scheme) {
    'ws' || 'http' => 'ws',
    'wss' || 'https' => 'wss',
    _ => null,
  };
  if (scheme == null) return null;
  var path = uri.path;
  for (final suffix in const ['/ws', '/ble']) {
    if (path.endsWith(suffix)) path = path.substring(0, path.length - suffix.length);
  }
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return Uri(
    scheme: scheme,
    userInfo: uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  );
}

/// The OpenID Connect issuer as typed, or null when it is not an https URL.
///
/// Tokens and the login itself go there, so plain http is refused.
Uri? parseIssuerUrl(String input) {
  final text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri;
}

/// One or more certificates as PEM, or null when [input] is not that.
///
/// Accepts PEM as it comes, and also the bare base64 of one certificate on a
/// single line: line breaks do not survive every way of getting text onto a phone.
String? normalizePem(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final blocks = RegExp(
    r'-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----',
    dotAll: true,
  ).allMatches(text).map((match) => match.group(1)!).toList();
  if (blocks.isEmpty) {
    if (text.contains('-----')) return null;
    blocks.add(text);
  }
  final out = StringBuffer();
  for (final block in blocks) {
    final body = block.replaceAll(RegExp(r'\s'), '');
    // A DER certificate is a SEQUENCE: base64 of 0x30 0x82 starts with "MII".
    if (!RegExp(r'^MI[A-Za-z0-9+/]{100,}={0,2}$').hasMatch(body) || body.length % 4 != 0) {
      return null;
    }
    out.writeln('-----BEGIN CERTIFICATE-----');
    for (var i = 0; i < body.length; i += 64) {
      out.writeln(body.substring(i, i + 64 > body.length ? body.length : i + 64));
    }
    out.writeln('-----END CERTIFICATE-----');
  }
  return out.toString();
}

/// Whether a bearer token may be sent to [uri]: over TLS, or to this machine.
bool tokenSafe(Uri uri) =>
    uri.scheme == 'wss' || const {'127.0.0.1', '::1', 'localhost'}.contains(uri.host);

/// The command endpoint of the server at [base].
Uri commandUri(Uri base) => base.replace(path: '${base.path}/ws');

/// The BLE proxy endpoint of the server at [base].
Uri bleProxyUri(Uri base) => base.replace(path: '${base.path}/ble');

/// Returns the code as the server wants it, or null when it is not a Matter code.
///
/// A manual code is 11 or 21 digits, usually printed with dashes or spaces; a
/// QR payload starts with `MT:`.
String? normalizePairingCode(String input) {
  final text = input.trim();
  if (text.toUpperCase().startsWith('MT:')) {
    final payload = text.substring(3).replaceAll(RegExp(r'\s'), '');
    return payload.length < 19 ? null : 'MT:$payload';
  }
  final digits = text.replaceAll(RegExp(r'[\s\-]'), '');
  if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
  return digits.length == 11 || digits.length == 21 ? digits : null;
}
