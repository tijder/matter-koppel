import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matter_koppel/src/auth/oidc.dart';

const issuer = 'https://login.test/realms/home';

/// A provider that answers the token endpoint from [tokenAnswers], in order.
MockClient provider(
  List<(int, Map<String, Object?>)> tokenAnswers, {
  List<Map<String, String>>? requests,
  String advertisedIssuer = issuer,
}) {
  var next = 0;
  return MockClient((request) async {
    http.Response json(int status, Object body) =>
        http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
    switch (request.url.path) {
      case '/realms/home/.well-known/openid-configuration':
        return json(200, {
          'issuer': advertisedIssuer,
          'token_endpoint': '$issuer/token',
          'device_authorization_endpoint': '$issuer/device',
        });
      case '/realms/home/device':
        requests?.add(request.bodyFields);
        return json(200, {
          'device_code': 'dev-1',
          'user_code': 'ABCD-EFGH',
          'verification_uri': '$issuer/device-login',
          'verification_uri_complete': '$issuer/device-login?user_code=ABCD-EFGH',
          'expires_in': 600,
          'interval': 5,
        });
      case '/realms/home/token':
        requests?.add(request.bodyFields);
        final (status, body) = tokenAnswers[next++];
        if (status == 0) throw http.ClientException('Failed host lookup');
        return json(status, body);
    }
    return http.Response('not found', 404);
  });
}

void main() {
  final delays = <Duration>[];
  var now = DateTime.utc(2026, 1, 1);

  OidcClient client(MockClient httpClient) => OidcClient(
    issuer: Uri.parse(issuer),
    clientId: 'app',
    httpClient: httpClient,
    now: () => now,
    delay: (duration) async {
      delays.add(duration);
      now = now.add(duration);
    },
  );

  setUp(() {
    delays.clear();
    now = DateTime.utc(2026, 1, 1);
  });

  test('the device grant polls until the person has logged in', () async {
    final requests = <Map<String, String>>[];
    final oidc = client(
      provider([
        (400, {'error': 'authorization_pending'}),
        (400, {'error': 'slow_down'}),
        (200, {'access_token': 'at', 'refresh_token': 'rt', 'expires_in': 300}),
      ], requests: requests),
    );

    final authorization = await oidc.startDeviceAuthorization();
    expect(authorization.userCode, 'ABCD-EFGH');
    expect('${authorization.browserUri}', contains('user_code=ABCD-EFGH'));
    expect(requests.single['client_id'], 'app');
    expect(requests.single['scope'], 'openid offline_access');
    expect(requests.single['code_challenge_method'], 'S256');

    final tokens = await oidc.waitForTokens(authorization);
    expect(tokens.accessToken, 'at');
    expect(tokens.refreshToken, 'rt');
    expect(tokens.expiresAt, now.add(const Duration(seconds: 300)));
    // slow_down adds five seconds to every later wait.
    expect(delays.map((d) => d.inSeconds), [5, 5, 10]);
    expect(requests.last['grant_type'], 'urn:ietf:params:oauth:grant-type:device_code');
    expect(requests.last['device_code'], 'dev-1');
    // PKCE: the verifier sent now hashes to the challenge sent at the start.
    final verifier = requests.last['code_verifier']!;
    expect(
      base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', ''),
      requests.first['code_challenge'],
    );
  });

  test('a network error while waiting does not end the login', () async {
    final oidc = client(
      provider([
        (0, {}),
        (200, {'access_token': 'at', 'expires_in': 300}),
      ]),
    );
    final tokens = await oidc.waitForTokens(await oidc.startDeviceAuthorization());
    expect(tokens.accessToken, 'at');
  });

  test('a refused or expired login ends the polling', () async {
    final denied = client(
      provider([
        (400, {'error': 'access_denied', 'error_description': 'no'}),
      ]),
    );
    await expectLater(
      denied.waitForTokens(await denied.startDeviceAuthorization()),
      throwsA(isA<OidcException>().having((e) => e.code, 'code', 'access_denied')),
    );

    final slow = client(provider(List.filled(200, (400, {'error': 'authorization_pending'}))));
    await expectLater(
      slow.waitForTokens(await slow.startDeviceAuthorization()),
      throwsA(isA<OidcException>().having((e) => e.code, 'code', 'expired_token')),
    );
  });

  test('refresh keeps the old refresh token when none is returned', () async {
    final oidc = client(
      provider([
        (200, {'access_token': 'at2', 'expires_in': 60}),
        (400, {'error': 'invalid_grant'}),
      ]),
    );
    expect((await oidc.refresh('rt')).refreshToken, 'rt');
    await expectLater(
      oidc.refresh('rt'),
      throwsA(isA<OidcException>().having((e) => e.loginRequired, 'loginRequired', true)),
    );
  });

  test('a discovery document of another issuer is refused', () async {
    final oidc = client(provider([], advertisedIssuer: 'https://elsewhere.test/realms/home'));
    await expectLater(
      oidc.startDeviceAuthorization(),
      throwsA(isA<OidcException>().having((e) => e.code, 'code', 'discovery_failed')),
    );
  });
}
