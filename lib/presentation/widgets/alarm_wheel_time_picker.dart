import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';

/// Result returned by [showAlarmWheelTimePicker].
sealed class AlarmTimePickerResult {
  const AlarmTimePickerResult();
}

class AlarmTimeSet extends AlarmTimePickerResult {
  const AlarmTimeSet({required this.hour, required this.minute});

  final int hour;
  final int minute;
}

class AlarmTimeCleared extends AlarmTimePickerResult {
  const AlarmTimeCleared();
}

/// Opens a translucent frosted-glass bottom sheet containing an iPhone
/// Alarm-style rolling wheel time picker with Clear and Set controls.
Future<AlarmTimePickerResult?> showAlarmWheelTimePicker(
  BuildContext context, {
  int? initialHour,
  int? initialMinute,
  required OdotThemeExtension theme,
  required DeviceCapabilities capabilities,
}) {
  return showModalBottomSheet<AlarmTimePickerResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _AlarmWheelTimePickerSheet(
      initialHour: initialHour,
      initialMinute: initialMinute,
      theme: theme,
      capabilities: capabilities,
    ),
  );
}

class _AlarmWheelTimePickerSheet extends StatefulWidget {
  const _AlarmWheelTimePickerSheet({
    required this.initialHour,
    required this.initialMinute,
    required this.theme,
    required this.capabilities,
  });

  final int? initialHour;
  final int? initialMinute;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;

  @override
  State<_AlarmWheelTimePickerSheet> createState() =>
      _AlarmWheelTimePickerSheetState();
}

class _AlarmWheelTimePickerSheetState
    extends State<_AlarmWheelTimePickerSheet> {
  late DateTime _selectedDateTime;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDateTime = DateTime(
      now.year,
      now.month,
      now.day,
      widget.initialHour ?? now.hour,
      widget.initialMinute ?? now.minute,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final caps = widget.capabilities;
    final wheelInk =
        theme.isLight ? theme.primaryInk : OdotGlassPalette.pureFrostWhite;

    return SafeArea(
      top: false,
      child: OdotGlassSurface(
        key: const ValueKey('alarm_wheel_sheet'),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        blurSigma: 24,
        borderWidth: 1.2,
        capabilities: caps,
        baseTint: theme.sheetBackgroundTint,
        gradientColors: [
          theme.cardGradientTopLeft,
          theme.cardGradientBottomRight,
        ],
        legacyFallbackColors: [
          theme.sheetBackgroundTint,
          theme.sheetBackgroundTint,
        ],
        borderColors: [
          theme.cardBorderTopLeft,
          theme.sheetBorderColor,
        ],
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: theme.secondaryInk.withValues(alpha: 0.40),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                TextButton(
                  key: const ValueKey('alarm_picker_clear_button'),
                  onPressed: () =>
                      Navigator.of(context).pop(const AlarmTimeCleared()),
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: theme.secondaryInk,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Reminder Time',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryInk,
                    ),
                  ),
                ),
                GestureDetector(
                  key: const ValueKey('alarm_picker_set_button'),
                  onTap: () => Navigator.of(context).pop(
                    AlarmTimeSet(
                      hour: _selectedDateTime.hour,
                      minute: _selectedDateTime.minute,
                    ),
                  ),
                  child: OdotGlassSurface(
                    borderRadius: BorderRadius.circular(999),
                    enableBlur: false,
                    capabilities: caps,
                    baseTint: theme.donePillBaseTint,
                    gradientColors: [
                      theme.donePillTopLeft,
                      theme.donePillBottomRight,
                    ],
                    borderColors: [
                      theme.donePillBorderTopLeft,
                      theme.donePillBorderBottomRight,
                    ],
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(
                      'Set',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: theme.buttonInk,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 216,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  IgnorePointer(
                    child: Container(
                      height: 36,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: OdotGlassPalette.electricViolet
                            .withValues(alpha: 0.22),
                        border: Border.all(
                          color: OdotGlassPalette.orchidMagenta
                              .withValues(alpha: 0.38),
                          width: 1.0,
                        ),
                      ),
                    ),
                  ),
                  CupertinoTheme(
                    data: CupertinoThemeData(
                      brightness: theme.brightness,
                      textTheme: CupertinoTextThemeData(
                        dateTimePickerTextStyle: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w500,
                          color: wheelInk,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    child: CupertinoDatePicker(
                      key: const ValueKey('alarm_wheel_picker'),
                      mode: CupertinoDatePickerMode.time,
                      use24hFormat: false,
                      initialDateTime: _selectedDateTime,
                      selectionOverlayBuilder:
                          (context, {required columnCount, required selectedIndex}) =>
                              const SizedBox.shrink(),
                      onDateTimeChanged: (value) {
                        _selectedDateTime = value;
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
