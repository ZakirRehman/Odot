import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/widgets/odot_fanned_card_deck.dart';

double _extractZRotation(Transform transform) {
  final m = transform.transform;
  return math.atan2(m.entry(1, 0), m.entry(0, 0));
}

void main() {
  final sampleProfiles = [
    ProfileModel(
      id: 1,
      name: 'Personal',
      themePreset: OdotThemePreset.studioObsidian,
      createdAt: DateTime.utc(2026, 12, 1),
    ),
    ProfileModel(
      id: 2,
      name: 'Work',
      themePreset: OdotThemePreset.studioObsidian,
      createdAt: DateTime.utc(2026, 12, 1),
    ),
    ProfileModel(
      id: 3,
      name: 'Ideas',
      themePreset: OdotThemePreset.studioObsidian,
      createdAt: DateTime.utc(2026, 12, 1),
    ),
    ProfileModel(
      id: 4,
      name: 'Travel',
      themePreset: OdotThemePreset.studioObsidian,
      createdAt: DateTime.utc(2026, 12, 1),
    ),
  ];

  testWidgets(
      'OdotFannedCardDeck renders 4 fanned cards with top-left corner pips and ghost silhouette',
      (tester) async {
    final controller = TextEditingController(text: 'Buy coffee');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    // Multi-profile: renders 4 real layered cards and all corner pips.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 460,
            child: OdotFannedCardDeck(
              profiles: sampleProfiles,
              activeProfile: sampleProfiles.first,
              liveProfileIds: const {2},
              mode: OdotCardMode.action,
              theme: OdotThemeExtension.studioObsidian(),
              capabilities: const DeviceCapabilities.modern(),
              fontStyle: OdotFontStyle.sans,
              isLive: false,
              isFocused: false,
              textController: controller,
              focusNode: focusNode,
              onTextChanged: (_) {},
              onEnterEditMode: () {},
              onSelectProfile: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fanned_card_deck')), findsOneWidget);
    expect(find.byKey(const ValueKey('hero_note_card')), findsOneWidget);
    for (var slot = 1; slot <= 3; slot++) {
      expect(find.byKey(ValueKey('fanned_card_slot_$slot')), findsOneWidget);
    }
    for (final p in sampleProfiles) {
      expect(find.byKey(ValueKey('deck_corner_pip_${p.id}')), findsOneWidget);
      expect(find.text(p.name), findsOneWidget);
    }

    // Single-profile: still renders 3 ghost backing cards for fanned silhouette.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 460,
            child: OdotFannedCardDeck(
              profiles: [sampleProfiles.first],
              activeProfile: sampleProfiles.first,
              liveProfileIds: const <int>{},
              mode: OdotCardMode.action,
              theme: OdotThemeExtension.studioObsidian(),
              capabilities: const DeviceCapabilities.modern(),
              fontStyle: OdotFontStyle.sans,
              isLive: false,
              isFocused: false,
              textController: controller,
              focusNode: focusNode,
              onTextChanged: (_) {},
              onEnterEditMode: () {},
              onSelectProfile: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (var slot = 1; slot <= 3; slot++) {
      expect(find.byKey(ValueKey('fanned_card_slot_$slot')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('deck_corner_pip_1')), findsOneWidget);
  });

  testWidgets(
      'Sliding right advances to next profile, sliding left requests delete, and sub-threshold drag springs back',
      (tester) async {
    final controller = TextEditingController(text: 'Card note');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    var active = sampleProfiles[0];
    var thresholdHaptics = 0;
    var deleteRequests = 0;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 460,
                child: OdotFannedCardDeck(
                  profiles: sampleProfiles,
                  activeProfile: active,
                  liveProfileIds: const <int>{},
                  mode: OdotCardMode.action,
                  theme: OdotThemeExtension.studioObsidian(),
                  capabilities: const DeviceCapabilities.modern(),
                  fontStyle: OdotFontStyle.sans,
                  isLive: false,
                  isFocused: false,
                  textController: controller,
                  focusNode: focusNode,
                  onTextChanged: (_) {},
                  onEnterEditMode: () {},
                  onFlapThresholdCrossed: () => thresholdHaptics++,
                  onSlideLeftDeleteProfile: () => deleteRequests++,
                  onSelectProfile: (id) {
                    setState(() {
                      active = sampleProfiles.firstWhere((p) => p.id == id);
                    });
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    // Sub-threshold drag (40px < 72px) should spring back without switching or deleting.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(40, 0),
    );
    await tester.pumpAndSettle();
    expect(active.id, 1);
    expect(deleteRequests, 0);

    // Slide right past threshold -> advances to profile 2 (Work).
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(140, 0),
    );
    await tester.pumpAndSettle();
    expect(active.id, 2);
    expect(thresholdHaptics, greaterThanOrEqualTo(1));

    // Slide left past threshold -> requests delete on current profile.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(-140, 0),
    );
    await tester.pumpAndSettle();
    expect(deleteRequests, 1);
  });

  testWidgets(
      'Tapping a peeking background card corner pip brings it to the front',
      (tester) async {
    final controller = TextEditingController(text: 'Active note');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    var active = sampleProfiles[0];

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 460,
                child: OdotFannedCardDeck(
                  profiles: sampleProfiles,
                  activeProfile: active,
                  liveProfileIds: const <int>{},
                  mode: OdotCardMode.action,
                  theme: OdotThemeExtension.studioObsidian(),
                  capabilities: const DeviceCapabilities.modern(),
                  fontStyle: OdotFontStyle.sans,
                  isLive: false,
                  isFocused: false,
                  textController: controller,
                  focusNode: focusNode,
                  onTextChanged: (_) {},
                  onEnterEditMode: () {},
                  onSelectProfile: (id) {
                    setState(() {
                      active = sampleProfiles.firstWhere((p) => p.id == id);
                    });
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    // Tap the peeking corner pip for profile 3 (Ideas).
    await tester.tap(find.byKey(const ValueKey('deck_corner_pip_3')));
    await tester.pumpAndSettle();
    expect(active.id, 3);
  });

  testWidgets(
      'Front card rests at +2.2 deg in Action mode and straightens to 0 deg in Edit mode',
      (tester) async {
    final controller = TextEditingController(text: 'Level test note');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    var mode = OdotCardMode.action;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 460,
                child: OdotFannedCardDeck(
                  profiles: sampleProfiles,
                  activeProfile: sampleProfiles.first,
                  liveProfileIds: const <int>{},
                  mode: mode,
                  theme: OdotThemeExtension.studioObsidian(),
                  capabilities: const DeviceCapabilities.modern(),
                  fontStyle: OdotFontStyle.sans,
                  isLive: false,
                  isFocused: mode == OdotCardMode.edit,
                  textController: controller,
                  focusNode: focusNode,
                  onTextChanged: (_) {},
                  onEnterEditMode: () {
                    setState(() => mode = OdotCardMode.edit);
                  },
                  onSelectProfile: (_) {},
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    final actionTransform = tester.widget<Transform>(
      find.byKey(const ValueKey('fanned_front_card_transform')),
    );
    expect(
      _extractZRotation(actionTransform),
      closeTo(OdotFannedCardDeck.frontRestingAngleRadians, 0.001),
    );

    // Tap card body -> enters Edit mode and straightens cleanly to 0.0 rad.
    await tester.tap(find.byKey(const ValueKey('committed_note_tap_target')));
    await tester.pumpAndSettle();
    expect(mode, OdotCardMode.edit);

    final editTransform = tester.widget<Transform>(
      find.byKey(const ValueKey('fanned_front_card_transform')),
    );
    expect(_extractZRotation(editTransform), closeTo(0.0, 0.001));
  });

  testWidgets(
      'Full OdotApp integrates fanned deck profile cycling across Drift profiles',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final lockService = StubLockScreenService(
      capabilities: const DeviceCapabilities.modern(),
    );
    final widgetService = StubHomeWidgetService();

    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.upsertActiveNote(1, 'Personal task');
      final work = await repo.createProfile('Work');
      await repo.upsertActiveNote(work.id, 'Work task');
      await repo.setActiveProfile(1);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(db),
          lockScreenServiceProvider.overrideWithValue(lockService),
          homeWidgetServiceProvider.overrideWithValue(widgetService),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
          hasSeenSplashOverrideProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Personal task'), findsOneWidget);

    // Slide right -> switches active profile to Work and loads Work task.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(140, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('Work task'), findsOneWidget);
    expect(find.text('Personal task'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(db.close);
  });
}
