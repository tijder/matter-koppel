# Matter Koppel

Commission a Matter device through a [matter.js server](https://github.com/matter-js/matterjs-server)
that has no Bluetooth of its own, using the Bluetooth adapter of your phone or desktop.
Android and Linux, and no Google Play services anywhere: Bluetooth goes through the
platform API (BlueZ on Linux) and the QR code is decoded in Dart.

The app does two things, the same two as the `matter-ble-proxy` command line client that
comes with the server:

1. it logs in on the server's `/ble` WebSocket as a **BLE proxy** and executes whatever
   the server asks of the adapter (scan, connect, read, write, subscribe);
2. it sends `commission_with_code` on `/ws` and waits for the node id.

All Matter logic stays in the server. After commissioning the device talks to the server
over Thread or Wi-Fi and the app is no longer involved.

## Requirements

- A matter.js server started with `BLE_PROXY=true`, reachable from the device running the
  app. **Its WebSocket has no authentication**: whoever reaches it controls the fabric.
  Put a gateway in front that checks a token (see "Login") before exposing it to a phone.
- For Thread devices the server needs the Thread dataset. It keeps it once set; the
  settings screen can send it (`ot-ctl dataset active -x`), and shows whether it is there.
- The Matter device in pairing mode, within Bluetooth range until pairing is done.

During a pairing the app keeps the screen on (Android stops an unfiltered scan when the
screen goes dark) and asks to switch Bluetooth on when it is off.

## Use

Set the server address in the settings (`ws://host:5580`; `host:5580`, `wss://…` and a
trailing `/ws` are accepted), enter the 11- or 21-digit code or the QR text (`MT:…`), and
press *Pair*. On Android the code can be scanned with the camera.

### Login

For a server behind a gateway that wants an OpenID Connect access token, fill in the
issuer and client ID in the settings and press *Log in*. The app uses the **device
authorization grant** (RFC 8628): it shows a code, opens the provider's page in the
browser, and polls until the login is done. That needs no redirect back into the app, so
it is the same on Android and Linux. The token goes along as `Authorization: Bearer` when
the two WebSockets are opened; the gateway validates it (for instance an Envoy Gateway
`SecurityPolicy` with `jwt` and an `authorization` rule on the `azp` claim).

- The provider needs a **public client with the device authorization grant enabled**.
- The scope is `openid offline_access`, so a login survives the browser session. The
  refresh token is kept in the Android keystore or the desktop keyring (libsecret).
- With a login configured the server address must be `wss://` (or loopback): a token is
  never sent in the clear.
- For a server whose certificate comes from a private CA, paste the CA certificate in the
  settings. Dart ignores the certificates a person installs on Android, so the system
  setting does not help. The CA is trusted for the Matter server only, not for the login.

On a desktop that reaches the server only through Kubernetes:

```bash
kubectl -n thread port-forward deploy/matter-server 5580:5580
# server address: ws://127.0.0.1:5580
```

## Build

```bash
flutter pub get
flutter test
flutter build apk          # Android
flutter build linux        # Linux desktop
```

`tool/smoke.dart` checks both handshakes against a real server without touching
Bluetooth or the fabric: `dart run tool/smoke.dart ws://127.0.0.1:5580`.

## Release

```bash
flutter build apk --release --split-per-abi   # build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
flutter build linux --release                 # build/linux/x64/release/bundle/
```

A release APK is signed with the key that `android/key.properties` names; the file is
not in git. Without it the build falls back to the debug key, so `flutter run --release`
and builds from forks keep working, but such an APK cannot update a real release. Its
four lines (`storeFile` is relative to `android/app/`, or absolute):

```properties
storeFile=/absolute/path/to/release.jks
storePassword=…
keyAlias=matter-koppel
keyPassword=…
```

Android only installs an update that is signed with the same key, so **losing the
keystore or its password means uninstalling the app on every device** before a new build
can be installed. Keep a copy of both somewhere safe.

### CI

`.github/workflows/workflow.yml` analyzes, tests and builds Linux and Android on every
push and pull request, and fails when the APK contains Google Play services classes.
`release.yml` runs nightly: when `main` has new, green commits it derives the next
version from the conventional commits since the last tag, builds signed split APKs and a
Linux tarball, and publishes them as a GitHub release. It signs with these repository
secrets; without them it warns and uses the debug key:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_B64` | `base64 -w0 release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` |
| `ANDROID_KEY_ALIAS` | `keyAlias` |
| `ANDROID_KEY_PASSWORD` | `keyPassword` (optional when equal to the store password) |

The app's data is excluded from Android's backups and device transfers: the login is
tied to the keystore of the device it was made on.

## Layout

| Path | What |
|---|---|
| `lib/src/proxy/protocol.dart` | constants and codec of the BLE proxy protocol (version 1) |
| `lib/src/proxy/ble_proxy.dart` | the protocol client: commands in, adapter calls out |
| `lib/src/proxy/ble_backend.dart` | the adapter as the proxy sees it; faked in the tests |
| `lib/src/proxy/universal_ble_backend.dart` | that interface on the `universal_ble` plugin |
| `lib/src/server/matter_client.dart` | the `/ws` API: server info and commands |
| `lib/src/server/connection.dart` | opens the WebSockets: bearer token, bundled CA, keep-alive pings |
| `lib/src/auth/oidc.dart` | device authorization grant and refresh, plain Dart |
| `lib/src/auth/auth_controller.dart` | login state and token storage, as a Riverpod notifier |
| `lib/src/pairing/pairing_controller.dart` | one commissioning attempt, as a Riverpod notifier |
| `lib/src/ui/` | home, settings and QR screens; `qr_decoder.dart` is the pure-Dart decoder |

The protocol was ported from the `matter-ble-proxy` Python client (1.6.1) and checked
against the server's `@matter-server/ble-proxy` sources. Three things in it are easy to
get wrong:

- **Messages are handled one at a time, in order.** BTP segments arrive as binary frames
  and must reach the peripheral in sequence.
- **Binary writes are ATT Write Requests** (with response). Matter's C1 does not offer
  write-without-response; such a write is dropped and the session stalls.
- **No platform scan filter.** A Matter advertisement carries `0xFFF6` only as a
  service-data key, which a service-UUID filter does not match; the proxy filters itself.

## QR scanner: why zxing2 and camera

- `mobile_scanner` pulls in `play-services-mlkit-barcode-scanning`, also in its "bundled"
  mode.
- `flutter_zxing` 4.0 compiles zxing-cpp in a build hook, which needs `libstdc++-static`
  on the build machine and then also breaks `flutter test` and the Linux build without it.

## Verified, and not yet

On a Pixel 9 (GrapheneOS, Android 17) on 29-11-2026: the app starts, reaches a server,
passes both handshakes and scans. The scan runs in low-latency mode; Android's default
listens a tenth of the time. Two Thread lamps were commissioned with it through an Envoy gateway with a Keycloak
login (21 seconds each, ATT MTU 247). Still unproven on real hardware:

- the `universal_ble` backend on BlueZ (on Linux the plugin returns BlueZ's MTU minus 3,
  which is added back), and on Android below 12 (location permission for scanning);
- a Wi-Fi device, and pairing by QR code;
- the camera scanner on a phone (the decoder itself is tested).

**An error answer is checked against the node list.** With matter-server 1.6.1 and two
devices in pairing mode at once, a device was commissioned and online while
`commission_with_code` ended minutes later in "No device could be commissioned". The
cause was not found. The app therefore asks for the node list before it starts and, on
an error after the Bluetooth connection was made, once more: exactly one new node means
the pairing succeeded, and the screen says so.

`material_ui` has its own `MaterialLocalizations` type: the delegates gen-l10n lists are
those of `flutter_localizations` and leave every non-English locale without one. `main.dart`
adds `GlobalMaterialLocalizations.delegates` from `material_ui`; a widget test in Dutch
guards it.

## Licence

GPL-3.0-or-later, see [LICENSE](LICENSE). Contributing: see [CONTRIBUTING.md](CONTRIBUTING.md).

`lib/src/proxy/` is a Dart port of the `matter-ble-proxy` client from
[matter-js/matterjs-server](https://github.com/matter-js/matterjs-server/tree/main/python_ble_proxy),
which is licensed under Apache-2.0.
