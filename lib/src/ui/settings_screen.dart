import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../auth/auth_controller.dart';
import '../pairing/pairing_controller.dart';
import '../server/matter_client.dart';
import '../settings.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final _url = TextEditingController(text: ref.read(settingsProvider).serverUrl);
  late final _issuer = TextEditingController(text: ref.read(settingsProvider).oidcIssuer);
  late final _clientId = TextEditingController(text: ref.read(settingsProvider).oidcClientId);
  late final _ca = TextEditingController(text: ref.read(settingsProvider).trustedCa);
  final _dataset = TextEditingController();
  String? _urlError;
  String? _issuerError;
  String? _clientIdError;
  String? _caError;
  String? _datasetError;
  bool _busy = false;
  ServerInfo? _info;
  String? _serverError;

  @override
  void dispose() {
    _url.dispose();
    _issuer.dispose();
    _clientId.dispose();
    _ca.dispose();
    _dataset.dispose();
    super.dispose();
  }

  /// Saves the settings when they parse; returns the parsed server address.
  Future<Uri?> _save() async {
    final l10n = AppLocalizations.of(context);
    final uri = parseServerUrl(_url.text);
    final issuer = _issuer.text.trim();
    final clientId = _clientId.text.trim();
    final issuerError = issuer.isNotEmpty && parseIssuerUrl(issuer) == null
        ? l10n.oidcIssuerInvalid
        : null;
    // Half a login configuration would silently mean no login at all.
    final clientIdError = issuer.isNotEmpty && clientId.isEmpty ? l10n.oidcClientIdMissing : null;
    final caError = _ca.text.trim().isNotEmpty && normalizePem(_ca.text) == null
        ? l10n.trustedCaInvalid
        : null;
    setState(() {
      _caError = caError;
      _urlError = uri == null ? l10n.serverUrlInvalid : null;
      _issuerError = issuerError;
      _clientIdError = clientIdError;
    });
    if (uri == null || issuerError != null || clientIdError != null || caError != null) {
      return null;
    }
    await ref
        .read(settingsProvider.notifier)
        .save(
          serverUrl: _url.text,
          oidcIssuer: issuer,
          oidcClientId: clientId,
          trustedCa: _ca.text,
        );
    return uri;
  }

  Future<void> _signIn() async {
    if (await _save() == null) return;
    final auth = ref.read(authProvider.notifier);
    unawaited(auth.signIn());
  }

  Future<void> _openLoginPage(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // The address stays on screen to open by hand.
    }
  }

  Future<void> _run(Future<void> Function(Uri base) action) async {
    final base = await _save();
    if (base == null) return;
    setState(() {
      _busy = true;
      _serverError = null;
    });
    try {
      await action(base);
    } on LoginRequired {
      if (mounted) setState(() => _serverError = AppLocalizations.of(context).errorLoginRequired);
    } catch (error) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        setState(() => _serverError = '${l10n.errorServerUnreachable}\n$error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() => _run((base) async {
    final info = await ref.read(serverActionsProvider).info(base);
    if (mounted) setState(() => _info = info);
  });

  Future<void> _sendDataset() async {
    final l10n = AppLocalizations.of(context);
    final dataset = _dataset.text.replaceAll(RegExp(r'\s'), '');
    final valid =
        dataset.isNotEmpty && dataset.length.isEven && RegExp(r'^[0-9a-fA-F]+$').hasMatch(dataset);
    setState(() => _datasetError = valid ? null : l10n.threadDatasetInvalid);
    if (!valid) return;
    await _run((base) async {
      final actions = ref.read(serverActionsProvider);
      await actions.setThreadDataset(base, dataset);
      final info = await actions.info(base);
      if (!mounted) return;
      // The dataset holds the network key: do not keep it on screen.
      _dataset.clear();
      setState(() => _info = info);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.datasetSent)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final info = _info;
    final auth = ref.watch(authProvider);
    // The browser opens by itself once, when the provider has issued the code.
    ref.listen(authProvider, (previous, next) {
      final authorization = next.authorization;
      if (authorization != null && previous?.authorization == null) {
        unawaited(_openLoginPage(authorization.browserUri));
      }
    });
    String flag(bool value) => value ? l10n.yes : l10n.no;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  key: const Key('serverUrl'),
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.serverUrl,
                    hintText: l10n.serverUrlHint,
                    errorText: _urlError,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('trustedCa'),
                  controller: _ca,
                  minLines: 1,
                  maxLines: 4,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.trustedCa,
                    helperText: l10n.trustedCaHelp,
                    helperMaxLines: 3,
                    errorText: _caError,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('save'),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _save() == null || !context.mounted) return;
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(SnackBar(content: Text(l10n.saved)));
                            },
                      child: Text(l10n.save),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _test,
                      child: Text(l10n.testConnection),
                    ),
                  ],
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (_serverError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SelectableText(
                      _serverError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                if (info != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      '${l10n.serverVersion}: ${info.sdkVersion}\n'
                      '${l10n.serverBleProxy}: ${flag(info.bleProxyEnabled)}\n'
                      '${l10n.serverThreadDataset}: ${flag(info.threadCredentialsSet)}',
                    ),
                  ),
                const Divider(height: 40),
                Text(l10n.login, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(l10n.loginHelp),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('oidcIssuer'),
                  controller: _issuer,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.oidcIssuer,
                    hintText: l10n.oidcIssuerHint,
                    errorText: _issuerError,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('oidcClientId'),
                  controller: _clientId,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.oidcClientId,
                    errorText: _clientIdError,
                  ),
                ),
                const SizedBox(height: 12),
                _Login(auth: auth, onSignIn: _signIn, onOpen: _openLoginPage),
                const Divider(height: 40),
                Text(l10n.threadDataset, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(l10n.threadDatasetHelp),
                const SizedBox(height: 12),
                TextField(
                  controller: _dataset,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.threadDatasetHint,
                    errorText: _datasetError,
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: _busy ? null : _sendDataset,
                    child: Text(l10n.sendDataset),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The login status with the one action that fits it.
class _Login extends ConsumerWidget {
  const _Login({required this.auth, required this.onSignIn, required this.onOpen});

  final AuthState auth;
  final VoidCallback onSignIn;
  final void Function(Uri uri) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final controller = ref.read(authProvider.notifier);
    final authorization = auth.authorization;

    if (auth.status == AuthStatus.awaitingUser && authorization != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.loginWaiting),
          const SizedBox(height: 8),
          Row(
            children: [
              SelectableText(
                authorization.userCode,
                key: const Key('userCode'),
                style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 2),
              ),
              IconButton(
                tooltip: l10n.copyCode,
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: authorization.userCode)),
              ),
            ],
          ),
          SelectableText('${authorization.verificationUri}'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => onOpen(authorization.browserUri),
                child: Text(l10n.openLoginPage),
              ),
              OutlinedButton(onPressed: controller.cancelSignIn, child: Text(l10n.cancel)),
            ],
          ),
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
        ],
      );
    }

    final error = auth.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (auth.status) {
          AuthStatus.signedIn => l10n.loginSignedIn,
          AuthStatus.disabled => l10n.loginDisabled,
          _ => l10n.loginSignedOut,
        }, key: const Key('loginStatus')),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(
              '${l10n.loginFailed}\n$error',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 12),
        if (auth.status == AuthStatus.signedIn)
          OutlinedButton(onPressed: controller.signOut, child: Text(l10n.logOut))
        else
          OutlinedButton(key: const Key('logIn'), onPressed: onSignIn, child: Text(l10n.logIn)),
      ],
    );
  }
}
