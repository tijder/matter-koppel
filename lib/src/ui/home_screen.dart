import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../pairing/pairing_controller.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (code != null) _code.text = code;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pairing = ref.watch(pairingProvider);
    final running = pairing.phase == PairingPhase.running;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            tooltip: l10n.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: running
                ? null
                : () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(l10n.intro),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('code'),
                  controller: _code,
                  enabled: !running,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: l10n.pairingCode,
                    helperText: l10n.pairingCodeHint,
                    // The camera scanner only exists on Android.
                    suffixIcon: Platform.isAndroid
                        ? IconButton(
                            tooltip: l10n.scanQr,
                            icon: const Icon(Icons.qr_code_scanner),
                            onPressed: running ? null : _scan,
                          )
                        : null,
                  ),
                  onSubmitted: running
                      ? null
                      : (value) => ref.read(pairingProvider.notifier).start(value),
                ),
                const SizedBox(height: 16),
                if (running)
                  OutlinedButton(
                    onPressed: () => ref.read(pairingProvider.notifier).cancel(),
                    child: Text(l10n.cancel),
                  )
                else
                  FilledButton(
                    key: const Key('pair'),
                    onPressed: () => ref.read(pairingProvider.notifier).start(_code.text),
                    child: Text(pairing.phase == PairingPhase.success ? l10n.again : l10n.pair),
                  ),
                const SizedBox(height: 16),
                if (pairing.threadDatasetMissing)
                  _Notice(
                    icon: Icons.warning_amber_outlined,
                    text: l10n.warningNoThreadDataset,
                    color: Theme.of(context).colorScheme.tertiaryContainer,
                    onColor: Theme.of(context).colorScheme.onTertiaryContainer,
                  ),
                if (pairing.identityMismatch case final mismatch?)
                  _Notice(
                    icon: Icons.warning_amber_outlined,
                    text: l10n.warningIdentityMismatch(
                      mismatch.device,
                      mismatch.advertised,
                      mismatch.expected,
                    ),
                    detail: l10n.identityMismatchHint,
                    color: Theme.of(context).colorScheme.tertiaryContainer,
                    onColor: Theme.of(context).colorScheme.onTertiaryContainer,
                  ),
                if (pairing.phase == PairingPhase.failure)
                  _Notice(
                    icon: Icons.error_outline,
                    text: _failureText(l10n, pairing.failure),
                    detail: pairing.failureDetail,
                    color: Theme.of(context).colorScheme.errorContainer,
                    onColor: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                if (pairing.phase == PairingPhase.success)
                  _Notice(
                    icon: Icons.check_circle_outline,
                    text: l10n.success(pairing.nodeId ?? '?'),
                    detail: pairing.confirmedAfterError
                        ? '${l10n.successAfterError}\n${l10n.successHint}'
                        : l10n.successHint,
                    color: Theme.of(context).colorScheme.primaryContainer,
                    onColor: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                if (pairing.phase != PairingPhase.idle &&
                    pairing.failure != PairingFailure.invalidCode &&
                    pairing.failure != PairingFailure.noServer)
                  _Steps(pairing),
                if (pairing.log.isNotEmpty) _Log(pairing.log),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _failureText(AppLocalizations l10n, PairingFailure? failure) => switch (failure) {
  PairingFailure.invalidCode => l10n.errorInvalidCode,
  PairingFailure.noServer => l10n.errorNoServer,
  PairingFailure.bluetoothPermission => l10n.errorBluetoothPermission,
  PairingFailure.bluetoothOff => l10n.errorBluetoothOff,
  PairingFailure.bluetoothUnsupported => l10n.errorBluetoothUnsupported,
  PairingFailure.serverUnreachable => l10n.errorServerUnreachable,
  PairingFailure.loginRequired => l10n.errorLoginRequired,
  PairingFailure.proxyDisabled => l10n.errorProxyDisabled,
  PairingFailure.cancelled => l10n.errorCancelled,
  PairingFailure.commissionFailed || null => l10n.errorCommissionFailed,
};

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    required this.color,
    required this.onColor,
    this.detail,
  });

  final IconData icon;
  final String text;
  final String? detail;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Card(
      color: color,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: onColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: theme.bodyLarge?.copyWith(color: onColor)),
                  if (detail != null) ...[
                    const SizedBox(height: 4),
                    SelectableText(detail!, style: theme.bodySmall?.copyWith(color: onColor)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps(this.pairing);

  final PairingState pairing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final labels = {
      PairingStep.bluetooth: l10n.stepBluetooth,
      PairingStep.server: l10n.stepServer,
      PairingStep.scanning: l10n.stepScanning,
      PairingStep.deviceFound: l10n.stepDeviceFound,
      PairingStep.connected: l10n.stepConnected,
      PairingStep.commissioning: l10n.stepCommissioning,
    };
    final succeeded = pairing.phase == PairingPhase.success;

    return Column(
      children: [
        for (final step in PairingStep.values)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: SizedBox.square(
              dimension: 24,
              child: switch ((
                done: succeeded || step.index < pairing.step.index,
                current: step == pairing.step,
              )) {
                (done: true, current: _) => Icon(Icons.check, color: colors.primary),
                (done: false, current: true) when pairing.phase == PairingPhase.running =>
                  const Padding(
                    padding: EdgeInsets.all(3),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                (done: false, current: true) => Icon(Icons.close, color: colors.error),
                _ => Icon(Icons.circle_outlined, size: 16, color: colors.outlineVariant),
              },
            ),
            title: Text(labels[step]!),
          ),
      ],
    );
  }
}

class _Log extends StatelessWidget {
  const _Log(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(l10n.log),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          lines.join('\n'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: Text(l10n.copyLog),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: lines.join('\n')));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.logCopied)));
            },
          ),
        ),
      ],
    );
  }
}
