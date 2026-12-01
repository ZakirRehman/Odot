import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

void main() {
  testWidgets('ODOT app boots into single-card Edit Mode', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(db),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
          hasSeenSplashOverrideProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('odot'), findsOneWidget);
    expect(find.text('Start typing...'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(db.close);
  });
}
