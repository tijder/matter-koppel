// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Dutch Flemish (`nl`).
class AppLocalizationsNl extends AppLocalizations {
  AppLocalizationsNl([String locale = 'nl']) : super(locale);

  @override
  String get appTitle => 'Matter Koppel';

  @override
  String get settings => 'Instellingen';

  @override
  String get pairingCode => 'Koppelcode';

  @override
  String get pairingCodeHint => '11 of 21 cijfers, of de QR-tekst (MT:…)';

  @override
  String get scanQr => 'QR-code scannen';

  @override
  String get scanQrHint => 'Richt de camera op de Matter-QR-code';

  @override
  String get cameraUnavailable => 'De camera is niet te gebruiken. Typ de code in.';

  @override
  String get pair => 'Koppelen';

  @override
  String get cancel => 'Annuleren';

  @override
  String get again => 'Nog een apparaat koppelen';

  @override
  String get intro =>
      'Zet het apparaat in koppelstand en houd het binnen een paar meter tot het koppelen klaar is.';

  @override
  String get stepBluetooth => 'Bluetooth gereed';

  @override
  String get stepServer => 'Verbonden met de Matter-server';

  @override
  String get stepScanning => 'Zoeken naar het apparaat';

  @override
  String get stepDeviceFound => 'Apparaat gevonden';

  @override
  String get stepConnected => 'Verbonden via Bluetooth';

  @override
  String get stepCommissioning => 'Koppelen (dit kan een paar minuten duren)';

  @override
  String success(String nodeId) {
    return 'Gekoppeld: node $nodeId';
  }

  @override
  String get successHint => 'Het apparaat verschijnt vanzelf in Home Assistant.';

  @override
  String get log => 'Log';

  @override
  String get copyLog => 'Log kopiëren';

  @override
  String get logCopied => 'Log gekopieerd';

  @override
  String get errorInvalidCode =>
      'Dat is geen Matter-koppelcode. Vul 11 of 21 cijfers in, of de QR-tekst die met MT: begint.';

  @override
  String get errorNoServer => 'Er is geen serveradres ingesteld. Open eerst de instellingen.';

  @override
  String get errorBluetoothPermission =>
      'De app mag Bluetooth niet gebruiken. Geef de toestemming in de systeeminstellingen.';

  @override
  String get errorBluetoothOff => 'Bluetooth staat uit.';

  @override
  String get errorBluetoothUnsupported => 'Dit apparaat heeft geen bruikbare Bluetooth-adapter.';

  @override
  String get errorServerUnreachable => 'De Matter-server is niet bereikbaar.';

  @override
  String get errorProxyDisabled =>
      'De server biedt geen BLE-proxy aan. Start hem met BLE_PROXY=true.';

  @override
  String get errorCommissionFailed => 'Koppelen mislukt.';

  @override
  String get errorCancelled => 'Koppelen geannuleerd.';

  @override
  String get warningNoThreadDataset =>
      'De server heeft geen Thread-dataset. Een Thread-apparaat kan zonder niet op het netwerk; stel hem in bij de instellingen.';

  @override
  String warningIdentityMismatch(String device, String advertised, String expected) {
    return '$device hoort bij deze code, maar meldt zich als fabrikant:product $advertised, terwijl de code $expected noemt. De server slaat het over en zoekt door.';
  }

  @override
  String get identityMismatchHint =>
      'Annuleer en vul de 11-cijferige code van het apparaat in: daar staat geen fabrikant of product in.';

  @override
  String get serverUrl => 'Adres van de Matter-server';

  @override
  String get serverUrlHint => 'ws://host:5580';

  @override
  String get serverUrlInvalid => 'Geen geldig adres';

  @override
  String get save => 'Opslaan';

  @override
  String get saved => 'Opgeslagen';

  @override
  String get testConnection => 'Verbinding testen';

  @override
  String get serverVersion => 'Versie';

  @override
  String get serverBleProxy => 'BLE-proxy';

  @override
  String get serverThreadDataset => 'Thread-dataset';

  @override
  String get yes => 'ja';

  @override
  String get no => 'nee';

  @override
  String get threadDataset => 'Thread-dataset';

  @override
  String get threadDatasetHelp =>
      'Maar één keer nodig: de server onthoudt hem. Plak de actieve dataset als hex (ot-ctl dataset active -x). Hij gaat naar de server en wordt niet in deze app bewaard.';

  @override
  String get threadDatasetHint => 'Hex-TLV\'s';

  @override
  String get threadDatasetInvalid => 'Verwacht een even aantal hex-tekens';

  @override
  String get sendDataset => 'Naar de server sturen';

  @override
  String get datasetSent => 'Thread-dataset op de server opgeslagen';

  @override
  String get errorLoginRequired => 'Log eerst in, onder Inloggen in de instellingen.';

  @override
  String get login => 'Inloggen';

  @override
  String get loginHelp =>
      'Alleen voor een server achter een OpenID Connect-login. Laat beide leeg voor een server die je rechtstreeks bereikt.';

  @override
  String get oidcIssuer => 'Issuer';

  @override
  String get oidcIssuerHint => 'https://login.example/realms/naam';

  @override
  String get oidcIssuerInvalid => 'Verwacht een https-adres';

  @override
  String get oidcClientId => 'Client-ID';

  @override
  String get oidcClientIdMissing => 'Verplicht bij een issuer';

  @override
  String get loginDisabled => 'Geen login ingesteld.';

  @override
  String get loginSignedOut => 'Niet ingelogd.';

  @override
  String get loginSignedIn => 'Ingelogd.';

  @override
  String get loginWaiting => 'Rond het inloggen af in de browser en bevestig daar deze code:';

  @override
  String get loginFailed => 'Inloggen mislukt.';

  @override
  String get openLoginPage => 'Loginpagina openen';

  @override
  String get copyCode => 'Code kopiëren';

  @override
  String get logIn => 'Inloggen';

  @override
  String get logOut => 'Uitloggen';

  @override
  String get successAfterError => 'De server meldde een fout, maar het apparaat is toegevoegd.';

  @override
  String get trustedCa => 'Certificaatautoriteit (optioneel)';

  @override
  String get trustedCaHelp =>
      'Alleen voor een wss://-server met een certificaat van een eigen CA: plak het CA-certificaat (PEM). De lijst met geïnstalleerde certificaten van Android wordt niet gebruikt.';

  @override
  String get trustedCaInvalid => 'Geen PEM-certificaat';
}
