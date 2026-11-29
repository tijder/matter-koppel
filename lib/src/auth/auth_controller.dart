import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../settings.dart';
import 'oidc.dart';

/// Where the refresh token is kept between runs.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

/// The Android keystore, or the desktop keyring (libsecret) on Linux.
class SecureTokenStore implements TokenStore {
  static const _key = 'oidc_login';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Replaced in tests.
final oidcHttpClientProvider = Provider<http.Client Function()>((ref) => http.Client.new);

/// Thrown where a token is needed and there is no valid login.
class LoginRequired implements Exception {
  const LoginRequired();

  @override
  String toString() => 'Login required';
}

enum AuthStatus {
  /// No issuer configured: the server is used without a token.
  disabled,

  /// The stored login is still being read.
  loading,
  signedOut,

  /// The person has to finish the login in the browser.
  awaitingUser,
  signedIn,
}

class AuthState {
  const AuthState(this.status, {this.authorization, this.error});

  final AuthStatus status;

  /// Set while [status] is [AuthStatus.awaitingUser].
  final DeviceAuthorization? authorization;

  /// The untranslated reason the last login attempt failed.
  final String? error;
}

/// Logs in at the configured OpenID Connect provider and hands out access tokens.
class AuthController extends Notifier<AuthState> {
  OidcClient? _client;
  String? _refreshToken;
  OidcTokens? _tokens;
  Future<void>? _loaded;
  Future<String>? _refreshing;

  /// A login or logout invalidates whatever an earlier one still has running.
  int _generation = 0;

  @override
  AuthState build() {
    // Only the login settings: another server address must not restart the login.
    ref.watch(settingsProvider.select((s) => (s.oidcIssuer, s.oidcClientId)));
    final settings = ref.read(settingsProvider);
    final issuer = settings.oidcIssuerUri;
    _generation++;
    _client?.close();
    _client = null;
    _tokens = null;
    _refreshToken = null;
    _refreshing = null;
    ref.onDispose(() => _client?.close());
    if (issuer == null || settings.oidcClientId.isEmpty) {
      _loaded = null;
      return const AuthState(AuthStatus.disabled);
    }
    _client = OidcClient(
      issuer: issuer,
      clientId: settings.oidcClientId,
      httpClient: ref.read(oidcHttpClientProvider)(),
    );
    _loaded = _load(_generation, _identity(settings));
    return const AuthState(AuthStatus.loading);
  }

  /// A stored login only counts for the provider and client it was made with.
  String _identity(Settings settings) => '${settings.oidcIssuer}|${settings.oidcClientId}';

  Future<void> _load(int generation, String identity) async {
    String? refreshToken;
    try {
      final stored = await ref.read(tokenStoreProvider).read();
      final decoded = stored == null ? null : jsonDecode(stored);
      if (decoded is Map && decoded['identity'] == identity) {
        refreshToken = decoded['refresh_token'] as String?;
      }
    } catch (_) {
      // An unreadable store is the same as no login.
    }
    if (generation != _generation) return;
    _refreshToken = refreshToken;
    state = AuthState(refreshToken == null ? AuthStatus.signedOut : AuthStatus.signedIn);
  }

  Future<void> _remember(OidcTokens tokens) async {
    _tokens = tokens;
    _refreshToken = tokens.refreshToken;
    final refreshToken = tokens.refreshToken;
    if (refreshToken == null) return;
    await ref
        .read(tokenStoreProvider)
        .write(
          jsonEncode({
            'identity': _identity(ref.read(settingsProvider)),
            'refresh_token': refreshToken,
          }),
        );
  }

  /// Starts a login: [state] turns to [AuthStatus.awaitingUser] with the code
  /// and the page to open, and to [AuthStatus.signedIn] once that is done.
  Future<void> signIn() async {
    final client = _client;
    if (client == null || state.status == AuthStatus.awaitingUser) return;
    final generation = ++_generation;
    try {
      final authorization = await client.startDeviceAuthorization();
      if (generation != _generation) return;
      state = AuthState(AuthStatus.awaitingUser, authorization: authorization);
      final tokens = await client.waitForTokens(
        authorization,
        cancelled: () => generation != _generation,
      );
      if (generation != _generation) return;
      await _remember(tokens);
      state = const AuthState(AuthStatus.signedIn);
    } catch (error) {
      if (generation != _generation) return;
      state = AuthState(AuthStatus.signedOut, error: '$error');
    }
  }

  /// Gives up a login that is waiting for the browser.
  void cancelSignIn() {
    if (state.status != AuthStatus.awaitingUser) return;
    _generation++;
    state = AuthState(_refreshToken == null ? AuthStatus.signedOut : AuthStatus.signedIn);
  }

  Future<void> signOut() async {
    if (_client == null) return;
    _generation++;
    _tokens = null;
    _refreshToken = null;
    _refreshing = null;
    state = const AuthState(AuthStatus.signedOut);
    await ref.read(tokenStoreProvider).clear();
  }

  /// A token to present to the server, or null when no login is configured.
  ///
  /// Throws [LoginRequired] when there is no login or it is no longer accepted.
  Future<String?> accessToken() async {
    final client = _client;
    if (client == null) return null;
    await _loaded;
    final tokens = _tokens;
    if (tokens != null &&
        tokens.expiresAt.isAfter(DateTime.now().add(const Duration(seconds: 30)))) {
      return tokens.accessToken;
    }
    final refreshToken = _refreshToken;
    if (refreshToken == null) throw const LoginRequired();
    // Both sockets of a pairing ask at the same moment; a rotating refresh
    // token may only be used once.
    return _refreshing ??= _refresh(client, refreshToken).whenComplete(() => _refreshing = null);
  }

  Future<String> _refresh(OidcClient client, String refreshToken) async {
    final generation = _generation;
    try {
      final tokens = await client.refresh(refreshToken);
      if (generation == _generation) await _remember(tokens);
      return tokens.accessToken;
    } on OidcException catch (error) {
      if (!error.loginRequired) rethrow;
      if (generation == _generation) await signOut();
      throw const LoginRequired();
    }
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);
