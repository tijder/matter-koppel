import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matter_koppel/src/auth/auth_controller.dart';
import 'package:matter_koppel/src/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const issuer = 'https://login.test/realms/home';

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.value]);

  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> clear() async => value = null;
}

void main() {
  late List<Map<String, String>> tokenRequests;
  late List<(int, Map<String, Object?>)> tokenAnswers;

  MockClient provider() => MockClient((request) async {
    http.Response json(int status, Object body) => http.Response(jsonEncode(body), status);
    if (request.url.path.endsWith('openid-configuration')) {
      return json(200, {
        'issuer': issuer,
        'token_endpoint': '$issuer/token',
        'device_authorization_endpoint': '$issuer/device',
      });
    }
    tokenRequests.add(request.bodyFields);
    final (status, body) = tokenAnswers.removeAt(0);
    return json(status, body);
  });

  Future<ProviderContainer> container(
    TokenStore store, {
    String issuerSetting = issuer,
    String clientId = 'app',
  }) async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'wss://matter.test',
      'oidc_issuer': issuerSetting,
      'oidc_client_id': clientId,
    });
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        tokenStoreProvider.overrideWithValue(store),
        oidcHttpClientProvider.overrideWithValue(provider),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  String stored(String refreshToken, {String identity = '$issuer|app'}) =>
      jsonEncode({'identity': identity, 'refresh_token': refreshToken});

  setUp(() {
    tokenRequests = [];
    tokenAnswers = [];
  });

  test('without an issuer there is no login and no token', () async {
    final c = await container(MemoryTokenStore(), issuerSetting: '');
    expect(c.read(authProvider).status, AuthStatus.disabled);
    expect(await c.read(authProvider.notifier).accessToken(), isNull);
  });

  test('a stored login is refreshed once for simultaneous callers', () async {
    final store = MemoryTokenStore(stored('rt-1'));
    final c = await container(store);
    tokenAnswers.add((200, {'access_token': 'at', 'refresh_token': 'rt-2', 'expires_in': 300}));

    final auth = c.read(authProvider.notifier);
    final tokens = await Future.wait([auth.accessToken(), auth.accessToken()]);
    expect(tokens, ['at', 'at']);
    expect(tokenRequests.single['refresh_token'], 'rt-1');
    expect(c.read(authProvider).status, AuthStatus.signedIn);
    // The rotated refresh token is what the next run starts with.
    expect(store.value, stored('rt-2'));
    // Still valid: no second request.
    expect(await auth.accessToken(), 'at');
    expect(tokenRequests, hasLength(1));
  });

  test('a refresh token the provider rejects ends the login', () async {
    final store = MemoryTokenStore(stored('rt-1'));
    final c = await container(store);
    tokenAnswers.add((400, {'error': 'invalid_grant'}));

    await expectLater(c.read(authProvider.notifier).accessToken(), throwsA(isA<LoginRequired>()));
    expect(c.read(authProvider).status, AuthStatus.signedOut);
    expect(store.value, isNull);
  });

  test('a login stored for another provider or client is not used', () async {
    final c = await container(MemoryTokenStore(stored('rt-1', identity: '$issuer|other')));
    await expectLater(c.read(authProvider.notifier).accessToken(), throwsA(isA<LoginRequired>()));
    expect(tokenRequests, isEmpty);
  });

  test('a token only goes to a TLS server or to this machine', () {
    expect(tokenSafe(Uri.parse('wss://matter.test/ws')), isTrue);
    expect(tokenSafe(Uri.parse('ws://127.0.0.1:5580/ws')), isTrue);
    expect(tokenSafe(Uri.parse('ws://matter.test:5580/ws')), isFalse);
    expect(parseIssuerUrl('http://login.test/realms/home'), isNull);
    expect(parseIssuerUrl(issuer), Uri.parse(issuer));
  });

  test('a CA certificate is accepted as PEM or as one line of base64', () {
    final body = 'MIIB${'A' * 124}';
    final pem = normalizePem(body)!;
    expect(pem, startsWith('-----BEGIN CERTIFICATE-----\nMIIB'));
    expect(pem.trim().split('\n'), hasLength(4));
    // Already PEM, twice over, with Windows line endings: both certificates survive.
    final twice = normalizePem('${pem.replaceAll('\n', '\r\n')}$pem')!;
    expect('BEGIN CERTIFICATE'.allMatches(twice), hasLength(2));
    expect(normalizePem('hello'), isNull);
    expect(normalizePem('-----BEGIN PRIVATE KEY-----\n$body\n-----END PRIVATE KEY-----'), isNull);
    expect(normalizePem(''), isNull);
  });
}
