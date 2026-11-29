import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Refresh tokens that outlive the browser session, so a login lasts.
const _scope = 'openid offline_access';

const _deviceGrant = 'urn:ietf:params:oauth:grant-type:device_code';

/// An error answer of the provider, or an answer that cannot be used.
class OidcException implements Exception {
  OidcException(this.code, [this.description]);

  /// The OAuth error code (`invalid_grant`, `access_denied`, …) or a local one.
  final String code;
  final String? description;

  /// The refresh token is no longer accepted: only a new login helps.
  bool get loginRequired => code == 'invalid_grant' || code == 'invalid_token';

  @override
  String toString() => description == null ? code : '$code: $description';
}

/// What the provider wants shown to the person logging in (RFC 8628).
class DeviceAuthorization {
  const DeviceAuthorization({
    required this.deviceCode,
    required this.codeVerifier,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresAt,
    required this.interval,
  });

  final String deviceCode;

  /// PKCE: proves at the token endpoint that the same app started this login.
  final String codeVerifier;
  final String userCode;
  final Uri verificationUri;

  /// [verificationUri] with the code filled in, when the provider offers it.
  final Uri? verificationUriComplete;
  final DateTime expiresAt;
  final Duration interval;

  Uri get browserUri => verificationUriComplete ?? verificationUri;
}

class OidcTokens {
  const OidcTokens({required this.accessToken, required this.expiresAt, this.refreshToken});

  final String accessToken;
  final DateTime expiresAt;
  final String? refreshToken;
}

/// The two grants this app needs from an OpenID Connect provider: the device
/// authorization grant to log in, and refresh.
///
/// The device grant needs no redirect back into the app, so it is the same on
/// Android and on a Linux desktop: the person logs in in whatever browser they
/// have and the app polls for the result.
class OidcClient {
  OidcClient({
    required this.issuer,
    required this.clientId,
    http.Client? httpClient,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  }) : _http = httpClient ?? http.Client(),
       _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed;

  final Uri issuer;
  final String clientId;
  final http.Client _http;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;

  Uri? _deviceEndpoint;
  Uri? _tokenEndpoint;

  Future<void> _discover() async {
    if (_tokenEndpoint != null) return;
    final base = issuer.toString().replaceFirst(RegExp(r'/+$'), '');
    final response = await _http.get(Uri.parse('$base/.well-known/openid-configuration'));
    if (response.statusCode != 200) {
      throw OidcException('discovery_failed', 'HTTP ${response.statusCode} from the issuer');
    }
    final document = _object(response.body);
    // A document that names another issuer is not the one that was asked for.
    if ('${document['issuer']}'.replaceFirst(RegExp(r'/+$'), '') != base) {
      throw OidcException('discovery_failed', 'The issuer in the discovery document differs');
    }
    final token = Uri.tryParse('${document['token_endpoint'] ?? ''}');
    final device = Uri.tryParse('${document['device_authorization_endpoint'] ?? ''}');
    if (token == null || !token.hasScheme) {
      throw OidcException('discovery_failed', 'No token endpoint');
    }
    if (device == null || !device.hasScheme) {
      throw OidcException('discovery_failed', 'The provider offers no device authorization');
    }
    _tokenEndpoint = token;
    _deviceEndpoint = device;
  }

  Map<String, dynamic> _object(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Falls through.
    }
    throw OidcException('invalid_response', 'The provider did not answer with JSON');
  }

  Future<Map<String, dynamic>> _post(Uri endpoint, Map<String, String> form) async {
    final response = await _http.post(endpoint, body: {'client_id': clientId, ...form});
    final answer = _object(response.body);
    if (response.statusCode != 200) {
      throw OidcException(
        '${answer['error'] ?? 'http_${response.statusCode}'}',
        answer['error_description'] as String?,
      );
    }
    return answer;
  }

  OidcTokens _tokens(Map<String, dynamic> answer, {String? previousRefreshToken}) {
    final access = answer['access_token'];
    if (access is! String || access.isEmpty) {
      throw OidcException('invalid_response', 'No access token in the answer');
    }
    final lifetime = answer['expires_in'];
    return OidcTokens(
      accessToken: access,
      expiresAt: _now().add(Duration(seconds: lifetime is num ? lifetime.toInt() : 60)),
      // A provider that does not rotate refresh tokens leaves it out.
      refreshToken: answer['refresh_token'] as String? ?? previousRefreshToken,
    );
  }

  Future<DeviceAuthorization> startDeviceAuthorization() async {
    await _discover();
    // PKCE (RFC 7636). A provider that does not ask for it ignores it.
    final random = Random.secure();
    final codeVerifier = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(codeVerifier)).bytes)
        .replaceAll('=', '');
    final answer = await _post(_deviceEndpoint!, {
      'scope': _scope,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
    });
    final deviceCode = answer['device_code'];
    final userCode = answer['user_code'];
    final verification = Uri.tryParse('${answer['verification_uri'] ?? ''}');
    if (deviceCode is! String || userCode is! String || verification == null) {
      throw OidcException('invalid_response', 'Incomplete device authorization');
    }
    if (verification.scheme != 'https') {
      throw OidcException('invalid_response', 'The login page is not https');
    }
    final complete = Uri.tryParse('${answer['verification_uri_complete'] ?? ''}');
    final lifetime = answer['expires_in'];
    final interval = answer['interval'];
    return DeviceAuthorization(
      deviceCode: deviceCode,
      codeVerifier: codeVerifier,
      userCode: userCode,
      verificationUri: verification,
      verificationUriComplete: complete != null && complete.scheme == 'https' ? complete : null,
      expiresAt: _now().add(Duration(seconds: lifetime is num ? lifetime.toInt() : 600)),
      interval: Duration(seconds: interval is num ? interval.toInt() : 5),
    );
  }

  /// Polls until the person has logged in.
  ///
  /// Throws [OidcException] with `access_denied`, `expired_token` or, when
  /// [cancelled] turns true, `cancelled`.
  Future<OidcTokens> waitForTokens(
    DeviceAuthorization authorization, {
    bool Function()? cancelled,
  }) async {
    await _discover();
    var interval = authorization.interval;
    while (true) {
      await _delay(interval);
      if (cancelled?.call() ?? false) throw OidcException('cancelled');
      if (!_now().isBefore(authorization.expiresAt)) throw OidcException('expired_token');
      try {
        return _tokens(
          await _post(_tokenEndpoint!, {
            'grant_type': _deviceGrant,
            'device_code': authorization.deviceCode,
            'code_verifier': authorization.codeVerifier,
          }),
        );
      } on OidcException catch (error) {
        switch (error.code) {
          case 'authorization_pending':
            continue;
          case 'slow_down':
            interval += const Duration(seconds: 5);
          default:
            rethrow;
        }
      } on Exception {
        // The network: while the browser is in front, Android may cut a
        // background app off for a moment. The next round tries again.
        continue;
      }
    }
  }

  Future<OidcTokens> refresh(String refreshToken) async {
    await _discover();
    return _tokens(
      await _post(_tokenEndpoint!, {'grant_type': 'refresh_token', 'refresh_token': refreshToken}),
      previousRefreshToken: refreshToken,
    );
  }

  void close() => _http.close();
}
