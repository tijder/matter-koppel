// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Matter Koppel';

  @override
  String get settings => 'Settings';

  @override
  String get pairingCode => 'Pairing code';

  @override
  String get pairingCodeHint => '11 or 21 digits, or the QR text (MT:…)';

  @override
  String get scanQr => 'Scan QR code';

  @override
  String get scanQrHint => 'Point the camera at the Matter QR code';

  @override
  String get cameraUnavailable => 'The camera cannot be used. Type the code instead.';

  @override
  String get pair => 'Pair';

  @override
  String get cancel => 'Cancel';

  @override
  String get again => 'Pair another device';

  @override
  String get intro =>
      'Put the device in pairing mode and keep it within a few metres until pairing is done.';

  @override
  String get stepBluetooth => 'Bluetooth ready';

  @override
  String get stepServer => 'Connected to the Matter server';

  @override
  String get stepScanning => 'Searching for the device';

  @override
  String get stepDeviceFound => 'Device found';

  @override
  String get stepConnected => 'Connected over Bluetooth';

  @override
  String get stepCommissioning => 'Commissioning (this can take a few minutes)';

  @override
  String success(String nodeId) {
    return 'Paired: node $nodeId';
  }

  @override
  String get successHint => 'The device shows up in Home Assistant by itself.';

  @override
  String get log => 'Log';

  @override
  String get copyLog => 'Copy log';

  @override
  String get logCopied => 'Log copied';

  @override
  String get errorInvalidCode =>
      'That is not a Matter pairing code. Enter 11 or 21 digits, or the QR text starting with MT:.';

  @override
  String get errorNoServer => 'No server address set. Open the settings first.';

  @override
  String get errorBluetoothPermission =>
      'The app is not allowed to use Bluetooth. Grant the permission in the system settings.';

  @override
  String get errorBluetoothOff => 'Bluetooth is off.';

  @override
  String get errorBluetoothUnsupported => 'This device has no usable Bluetooth adapter.';

  @override
  String get errorServerUnreachable => 'The Matter server cannot be reached.';

  @override
  String get errorProxyDisabled =>
      'The server does not offer a BLE proxy. Start it with BLE_PROXY=true.';

  @override
  String get errorCommissionFailed => 'Pairing failed.';

  @override
  String get errorCancelled => 'Pairing cancelled.';

  @override
  String get warningNoThreadDataset =>
      'The server has no Thread dataset. A Thread device cannot join the network without it; set it in the settings.';

  @override
  String warningIdentityMismatch(String device, String advertised, String expected) {
    return '$device answers to this code but advertises vendor:product $advertised, where the code names $expected. The server ignores it and keeps searching.';
  }

  @override
  String get identityMismatchHint =>
      'Cancel and enter the 11-digit code of the device instead: it names no vendor or product.';

  @override
  String get serverUrl => 'Matter server address';

  @override
  String get serverUrlHint => 'ws://host:5580';

  @override
  String get serverUrlInvalid => 'Not a valid address';

  @override
  String get save => 'Save';

  @override
  String get saved => 'Saved';

  @override
  String get testConnection => 'Test connection';

  @override
  String get serverVersion => 'Version';

  @override
  String get serverBleProxy => 'BLE proxy';

  @override
  String get serverThreadDataset => 'Thread dataset';

  @override
  String get yes => 'yes';

  @override
  String get no => 'no';

  @override
  String get threadDataset => 'Thread dataset';

  @override
  String get threadDatasetHelp =>
      'Only needed once: the server keeps it. Paste the active dataset as hex (ot-ctl dataset active -x). It is sent to the server and not stored in this app.';

  @override
  String get threadDatasetHint => 'Hex TLVs';

  @override
  String get threadDatasetInvalid => 'Expected an even number of hex characters';

  @override
  String get sendDataset => 'Send to server';

  @override
  String get datasetSent => 'Thread dataset stored on the server';

  @override
  String get errorLoginRequired => 'Log in first, under Login in the settings.';

  @override
  String get login => 'Login';

  @override
  String get loginHelp =>
      'Only for a server behind an OpenID Connect login. Leave both empty for a server that is reached directly.';

  @override
  String get oidcIssuer => 'Issuer';

  @override
  String get oidcIssuerHint => 'https://login.example/realms/name';

  @override
  String get oidcIssuerInvalid => 'Expected an https address';

  @override
  String get oidcClientId => 'Client ID';

  @override
  String get oidcClientIdMissing => 'Required with an issuer';

  @override
  String get loginDisabled => 'No login configured.';

  @override
  String get loginSignedOut => 'Not logged in.';

  @override
  String get loginSignedIn => 'Logged in.';

  @override
  String get loginWaiting => 'Finish the login in the browser and confirm this code:';

  @override
  String get loginFailed => 'Login failed.';

  @override
  String get openLoginPage => 'Open login page';

  @override
  String get copyCode => 'Copy code';

  @override
  String get logIn => 'Log in';

  @override
  String get logOut => 'Log out';

  @override
  String get successAfterError => 'The server reported an error, but the device was added.';

  @override
  String get trustedCa => 'Certificate authority (optional)';

  @override
  String get trustedCaHelp =>
      'Only for a wss:// server with a certificate from a private CA: paste the CA certificate (PEM). Android\'s own list of installed certificates is not used.';

  @override
  String get trustedCaInvalid => 'Not a PEM certificate';
}
