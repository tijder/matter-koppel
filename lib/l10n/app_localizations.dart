import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_nl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('nl')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Matter Koppel'**
  String get appTitle;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @pairingCode.
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairingCode;

  /// No description provided for @pairingCodeHint.
  ///
  /// In en, this message translates to:
  /// **'11 or 21 digits, or the QR text (MT:…)'**
  String get pairingCodeHint;

  /// No description provided for @scanQr.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanQr;

  /// No description provided for @scanQrHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the Matter QR code'**
  String get scanQrHint;

  /// No description provided for @cameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera cannot be used. Type the code instead.'**
  String get cameraUnavailable;

  /// No description provided for @pair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get pair;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @again.
  ///
  /// In en, this message translates to:
  /// **'Pair another device'**
  String get again;

  /// No description provided for @intro.
  ///
  /// In en, this message translates to:
  /// **'Put the device in pairing mode and keep it within a few metres until pairing is done.'**
  String get intro;

  /// No description provided for @stepBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth ready'**
  String get stepBluetooth;

  /// No description provided for @stepServer.
  ///
  /// In en, this message translates to:
  /// **'Connected to the Matter server'**
  String get stepServer;

  /// No description provided for @stepScanning.
  ///
  /// In en, this message translates to:
  /// **'Searching for the device'**
  String get stepScanning;

  /// No description provided for @stepDeviceFound.
  ///
  /// In en, this message translates to:
  /// **'Device found'**
  String get stepDeviceFound;

  /// No description provided for @stepConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected over Bluetooth'**
  String get stepConnected;

  /// No description provided for @stepCommissioning.
  ///
  /// In en, this message translates to:
  /// **'Commissioning (this can take a few minutes)'**
  String get stepCommissioning;

  /// No description provided for @success.
  ///
  /// In en, this message translates to:
  /// **'Paired: node {nodeId}'**
  String success(String nodeId);

  /// No description provided for @successHint.
  ///
  /// In en, this message translates to:
  /// **'The device shows up in Home Assistant by itself.'**
  String get successHint;

  /// No description provided for @log.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get log;

  /// No description provided for @copyLog.
  ///
  /// In en, this message translates to:
  /// **'Copy log'**
  String get copyLog;

  /// No description provided for @logCopied.
  ///
  /// In en, this message translates to:
  /// **'Log copied'**
  String get logCopied;

  /// No description provided for @errorInvalidCode.
  ///
  /// In en, this message translates to:
  /// **'That is not a Matter pairing code. Enter 11 or 21 digits, or the QR text starting with MT:.'**
  String get errorInvalidCode;

  /// No description provided for @errorNoServer.
  ///
  /// In en, this message translates to:
  /// **'No server address set. Open the settings first.'**
  String get errorNoServer;

  /// No description provided for @errorBluetoothPermission.
  ///
  /// In en, this message translates to:
  /// **'The app is not allowed to use Bluetooth. Grant the permission in the system settings.'**
  String get errorBluetoothPermission;

  /// No description provided for @errorBluetoothOff.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth is off.'**
  String get errorBluetoothOff;

  /// No description provided for @errorBluetoothUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device has no usable Bluetooth adapter.'**
  String get errorBluetoothUnsupported;

  /// No description provided for @errorServerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The Matter server cannot be reached.'**
  String get errorServerUnreachable;

  /// No description provided for @errorProxyDisabled.
  ///
  /// In en, this message translates to:
  /// **'The server does not offer a BLE proxy. Start it with BLE_PROXY=true.'**
  String get errorProxyDisabled;

  /// No description provided for @errorCommissionFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed.'**
  String get errorCommissionFailed;

  /// No description provided for @errorCancelled.
  ///
  /// In en, this message translates to:
  /// **'Pairing cancelled.'**
  String get errorCancelled;

  /// No description provided for @warningNoThreadDataset.
  ///
  /// In en, this message translates to:
  /// **'The server has no Thread dataset. A Thread device cannot join the network without it; set it in the settings.'**
  String get warningNoThreadDataset;

  /// No description provided for @warningIdentityMismatch.
  ///
  /// In en, this message translates to:
  /// **'{device} answers to this code but advertises vendor:product {advertised}, where the code names {expected}. The server ignores it and keeps searching.'**
  String warningIdentityMismatch(String device, String advertised, String expected);

  /// No description provided for @identityMismatchHint.
  ///
  /// In en, this message translates to:
  /// **'Cancel and enter the 11-digit code of the device instead: it names no vendor or product.'**
  String get identityMismatchHint;

  /// No description provided for @serverUrl.
  ///
  /// In en, this message translates to:
  /// **'Matter server address'**
  String get serverUrl;

  /// No description provided for @serverUrlHint.
  ///
  /// In en, this message translates to:
  /// **'ws://host:5580'**
  String get serverUrlHint;

  /// No description provided for @serverUrlInvalid.
  ///
  /// In en, this message translates to:
  /// **'Not a valid address'**
  String get serverUrlInvalid;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get saved;

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get testConnection;

  /// No description provided for @serverVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get serverVersion;

  /// No description provided for @serverBleProxy.
  ///
  /// In en, this message translates to:
  /// **'BLE proxy'**
  String get serverBleProxy;

  /// No description provided for @serverThreadDataset.
  ///
  /// In en, this message translates to:
  /// **'Thread dataset'**
  String get serverThreadDataset;

  /// No description provided for @yes.
  ///
  /// In en, this message translates to:
  /// **'yes'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In en, this message translates to:
  /// **'no'**
  String get no;

  /// No description provided for @threadDataset.
  ///
  /// In en, this message translates to:
  /// **'Thread dataset'**
  String get threadDataset;

  /// No description provided for @threadDatasetHelp.
  ///
  /// In en, this message translates to:
  /// **'Only needed once: the server keeps it. Paste the active dataset as hex (ot-ctl dataset active -x). It is sent to the server and not stored in this app.'**
  String get threadDatasetHelp;

  /// No description provided for @threadDatasetHint.
  ///
  /// In en, this message translates to:
  /// **'Hex TLVs'**
  String get threadDatasetHint;

  /// No description provided for @threadDatasetInvalid.
  ///
  /// In en, this message translates to:
  /// **'Expected an even number of hex characters'**
  String get threadDatasetInvalid;

  /// No description provided for @sendDataset.
  ///
  /// In en, this message translates to:
  /// **'Send to server'**
  String get sendDataset;

  /// No description provided for @datasetSent.
  ///
  /// In en, this message translates to:
  /// **'Thread dataset stored on the server'**
  String get datasetSent;

  /// No description provided for @errorLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Log in first, under Login in the settings.'**
  String get errorLoginRequired;

  /// No description provided for @login.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get login;

  /// No description provided for @loginHelp.
  ///
  /// In en, this message translates to:
  /// **'Only for a server behind an OpenID Connect login. Leave both empty for a server that is reached directly.'**
  String get loginHelp;

  /// No description provided for @oidcIssuer.
  ///
  /// In en, this message translates to:
  /// **'Issuer'**
  String get oidcIssuer;

  /// No description provided for @oidcIssuerHint.
  ///
  /// In en, this message translates to:
  /// **'https://login.example/realms/name'**
  String get oidcIssuerHint;

  /// No description provided for @oidcIssuerInvalid.
  ///
  /// In en, this message translates to:
  /// **'Expected an https address'**
  String get oidcIssuerInvalid;

  /// No description provided for @oidcClientId.
  ///
  /// In en, this message translates to:
  /// **'Client ID'**
  String get oidcClientId;

  /// No description provided for @oidcClientIdMissing.
  ///
  /// In en, this message translates to:
  /// **'Required with an issuer'**
  String get oidcClientIdMissing;

  /// No description provided for @loginDisabled.
  ///
  /// In en, this message translates to:
  /// **'No login configured.'**
  String get loginDisabled;

  /// No description provided for @loginSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Not logged in.'**
  String get loginSignedOut;

  /// No description provided for @loginSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Logged in.'**
  String get loginSignedIn;

  /// No description provided for @loginWaiting.
  ///
  /// In en, this message translates to:
  /// **'Finish the login in the browser and confirm this code:'**
  String get loginWaiting;

  /// No description provided for @loginFailed.
  ///
  /// In en, this message translates to:
  /// **'Login failed.'**
  String get loginFailed;

  /// No description provided for @openLoginPage.
  ///
  /// In en, this message translates to:
  /// **'Open login page'**
  String get openLoginPage;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyCode;

  /// No description provided for @logIn.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get logIn;

  /// No description provided for @logOut.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get logOut;

  /// No description provided for @successAfterError.
  ///
  /// In en, this message translates to:
  /// **'The server reported an error, but the device was added.'**
  String get successAfterError;

  /// No description provided for @trustedCa.
  ///
  /// In en, this message translates to:
  /// **'Certificate authority (optional)'**
  String get trustedCa;

  /// No description provided for @trustedCaHelp.
  ///
  /// In en, this message translates to:
  /// **'Only for a wss:// server with a certificate from a private CA: paste the CA certificate (PEM). Android\'s own list of installed certificates is not used.'**
  String get trustedCaHelp;

  /// No description provided for @trustedCaInvalid.
  ///
  /// In en, this message translates to:
  /// **'Not a PEM certificate'**
  String get trustedCaInvalid;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'nl'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'nl':
      return AppLocalizationsNl();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
