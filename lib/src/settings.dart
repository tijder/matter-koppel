import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'server/addresses.dart';

export 'server/addresses.dart';

const _serverUrlKey = 'server_url';
const _oidcIssuerKey = 'oidc_issuer';
const _oidcClientIdKey = 'oidc_client_id';
const _trustedCaKey = 'trusted_ca';

/// Overridden in `main` with the loaded instance.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider is overridden in main()'),
);

class Settings {
  const Settings({
    required this.serverUrl,
    this.oidcIssuer = '',
    this.oidcClientId = '',
    this.trustedCa = '',
  });

  /// As typed; empty when not set yet.
  final String serverUrl;

  /// The OpenID Connect issuer to log in at; empty when the server needs no token.
  final String oidcIssuer;
  final String oidcClientId;

  /// Certificate authorities (PEM) accepted for the server next to the system's;
  /// empty for none.
  final String trustedCa;

  Uri? get serverUri => parseServerUrl(serverUrl);
  Uri? get oidcIssuerUri => parseIssuerUrl(oidcIssuer);
}

class SettingsNotifier extends Notifier<Settings> {
  @override
  Settings build() {
    final preferences = ref.watch(sharedPreferencesProvider);
    return Settings(
      serverUrl: preferences.getString(_serverUrlKey) ?? '',
      oidcIssuer: preferences.getString(_oidcIssuerKey) ?? '',
      oidcClientId: preferences.getString(_oidcClientIdKey) ?? '',
      trustedCa: preferences.getString(_trustedCaKey) ?? '',
    );
  }

  Future<void> save({
    required String serverUrl,
    required String oidcIssuer,
    required String oidcClientId,
    required String trustedCa,
  }) async {
    final next = Settings(
      serverUrl: serverUrl.trim(),
      oidcIssuer: oidcIssuer.trim(),
      oidcClientId: oidcClientId.trim(),
      trustedCa: normalizePem(trustedCa) ?? '',
    );
    final preferences = ref.read(sharedPreferencesProvider);
    await preferences.setString(_serverUrlKey, next.serverUrl);
    await preferences.setString(_oidcIssuerKey, next.oidcIssuer);
    await preferences.setString(_oidcClientIdKey, next.oidcClientId);
    await preferences.setString(_trustedCaKey, next.trustedCa);
    // Unchanged login settings must not restart the login state.
    if (next.serverUrl != state.serverUrl ||
        next.oidcIssuer != state.oidcIssuer ||
        next.oidcClientId != state.oidcClientId ||
        next.trustedCa != state.trustedCa) {
      state = next;
    }
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);
