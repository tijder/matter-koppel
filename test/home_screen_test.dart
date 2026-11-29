import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/main.dart';
import 'package:matter_koppel/src/pairing/pairing_controller.dart';
import 'package:matter_koppel/src/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester, {String serverUrl = ''}) async {
    SharedPreferences.setMockInitialValues({'server_url': serverUrl});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          bleBackendProvider.overrideWithValue(FakeBleBackend()),
          channelOpenerProvider.overrideWithValue((uri) async => throw 'Connection refused'),
        ],
        child: const MatterKoppelApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an invalid code is refused before anything is contacted', (tester) async {
    await pumpApp(tester, serverUrl: 'ws://server:5580');
    await tester.enterText(find.byKey(const Key('code')), '1234');
    await tester.tap(find.byKey(const Key('pair')));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a Matter pairing code'), findsOneWidget);
    expect(find.text('Bluetooth ready'), findsNothing);
  });

  testWidgets('an unreachable server shows the step that failed and the reason', (tester) async {
    await pumpApp(tester, serverUrl: 'ws://server:5580');
    await tester.enterText(find.byKey(const Key('code')), '3497-011-2332');
    await tester.tap(find.byKey(const Key('pair')));
    await tester.pumpAndSettle();
    expect(find.text('The Matter server cannot be reached.'), findsOneWidget);
    expect(find.text('Connection refused'), findsOneWidget);
    expect(find.text('Bluetooth ready'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });

  testWidgets('the server address is saved from the settings', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('serverUrl')), 'not a url');
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    expect(find.text('Not a valid address'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('serverUrl')), 'host:5580');
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(MatterKoppelApp)));
    expect('${container.read(settingsProvider).serverUri}', 'ws://host:5580');
  });

  testWidgets('every screen builds in Dutch', (tester) async {
    // material_ui needs its own localization delegate for anything but English.
    tester.platformDispatcher.localesTestValue = const [Locale('nl')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pumpApp(tester);
    expect(find.text('Koppelen'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Geen login ingesteld.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Geen login ingesteld.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
