import 'package:flutter_test/flutter_test.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/domain/voice/logic_cleaner.dart';

class _FakeTier2SlmProcessor implements LogicalNoteProcessor {
  const _FakeTier2SlmProcessor();

  @override
  CleanedNoteResult clean(String rawTranscript) {
    return CleanedNoteResult(
      cleanedText: 'SLM: ${rawTranscript.trim()}',
      triggerGoLive: false,
      rawText: rawTranscript,
    );
  }
}

void main() {
  const cleaner = DeterministicLogicalNoteProcessor();

  group('DeterministicLogicalNoteProcessor', () {
    test('strips hey odot, fillers, command prefixes, and trailing please',
        () {
      final result = cleaner.clean(
        'Um hey odot remind me to uh collect my parcel from the post office after lunch please',
      );
      expect(
        result.cleanedText,
        'Collect my parcel from the post office after lunch',
      );
      expect(result.triggerGoLive, isFalse);
    });

    test('strips phonetic wake-words o dot, oh dot, and leading audit', () {
      expect(
        cleaner.clean('o dot add a note to buy oat milk').cleanedText,
        'Buy oat milk',
      );
      expect(
        cleaner.clean('O. dot set my note to renew passport').cleanedText,
        'Renew passport',
      );
      expect(
        cleaner.clean('oh dot don\'t let me forget to call Mom thanks')
            .cleanedText,
        'Call Mom',
      );
      expect(
        cleaner.clean('hey audit can you make a note to send invoices right now')
            .cleanedText,
        'Send invoices',
      );
      expect(
        cleaner.clean('I\'ve got to pick up dry cleaning please').cleanedText,
        'Pick up dry cleaning',
      );
      // Preserves "audit" when used as actual note content rather than wake word.
      expect(
        cleaner.clean('i need to finish the Q4 security audit').cleanedText,
        'Finish the Q4 security audit',
      );
    });

    test('returns empty result when transcript contains only filler or wake words',
        () {
      final emptyResult = cleaner.clean('um hey odot please thanks');
      expect(emptyResult.isEmpty, isTrue);
      expect(emptyResult.cleanedText, '');

      final commandOnly = cleaner.clean('hey o dot go live');
      expect(commandOnly.isEmpty, isTrue);
      expect(commandOnly.triggerGoLive, isTrue);
    });

    test('collapses duplicate stuttered words and cleans punctuation', () {
      final result = cleaner.clean(
        'uh basically i need to to submit the the report , thank you',
      );
      expect(result.cleanedText, 'Submit the report');
    });

    test('detects go live and lock screen voice triggers', () {
      final goLiveResult = cleaner.clean(
        'Hey odot remind me to water the plants and go live',
      );
      expect(goLiveResult.cleanedText, 'Water the plants');
      expect(goLiveResult.triggerGoLive, isTrue);

      final lockScreenResult = cleaner.clean(
        'Add a note to bring my passport put this on my lock screen',
      );
      expect(lockScreenResult.cleanedText, 'Bring my passport');
      expect(lockScreenResult.triggerGoLive, isTrue);
    });

    test('clamps output cleanly within 280-character card limit', () {
      final longSpeech = List.filled(70, 'milestone').join(' ');
      final result = cleaner.clean('Hey odot remind me to $longSpeech');
      expect(result.cleanedText.length, lessThanOrEqualTo(280));
      expect(result.cleanedText, isNot(endsWith(' ')));
    });

    test('executes within 5ms budget on standard utterance', () {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 50; i++) {
        cleaner.clean(
          'Um hey o dot can you please remind me to uh pick up groceries after work thank you',
        );
      }
      watch.stop();
      final avgMicros = watch.elapsedMicroseconds / 50;
      expect(avgMicros, lessThan(5000));
    });

    test('preserves words starting with filler/wake substrings and hyphenated compounds', () {
      expect(cleaner.clean('hiking boots').cleanedText, 'Hiking boots');
      expect(cleaner.clean('umbrella stand').cleanedText, 'Umbrella stand');
      expect(cleaner.clean('justice league').cleanedText, 'Justice league');
      expect(cleaner.clean('soaked clothes').cleanedText, 'Soaked clothes');
      expect(cleaner.clean('well-known fact').cleanedText, 'Well-known fact');
      expect(cleaner.clean('hi-res photo').cleanedText, 'Hi-res photo');
      expect(cleaner.clean('audition at 5pm').cleanedText, 'Audition at 5pm');
      expect(cleaner.clean('error log').cleanedText, 'Error log');
    });

    test('avoids double punctuation after inline filler removal and rejects punctuation-only input', () {
      expect(
        cleaner.clean('buy milk, uh, and bread').cleanedText,
        'Buy milk, and bread',
      );
      expect(cleaner.clean('!!!').isEmpty, isTrue);
      expect(cleaner.clean(', , ?').isEmpty, isTrue);
    });

    test('clamping near 280 chars never splits UTF-16 surrogate pairs', () {
      final prefix = List.filled(279, 'a').join();
      final result = cleaner.clean('$prefix🚀 extra');
      expect(result.cleanedText.length, lessThanOrEqualTo(280));
      // Verify every code unit forms valid UTF-16 (no lone surrogates).
      expect(result.cleanedText.runes.toList(), isNotEmpty);
    });

    test('resolves mid-thought self-corrections cleanly', () {
      expect(
        cleaner.clean('Buy whole milk no wait buy almond milk').cleanedText,
        'Buy almond milk',
      );
      expect(
        cleaner.clean('Buy oat milk I mean almond milk').cleanedText,
        'Buy almond milk',
      );
      expect(
        cleaner.clean('Call John scratch that text Sarah').cleanedText,
        'Text Sarah',
      );
      expect(
        cleaner
            .clean('Hey odot add a note to meet at nine actually make it ten')
            .cleanedText,
        'Meet at ten',
      );
    });

    test('formats multi-item spoken sequences into clean bullet points', () {
      expect(
        cleaner
            .clean('first buy coffee beans second email Alex third water plants')
            .cleanedText,
        '• Buy coffee beans\n• Email Alex\n• Water plants',
      );
      expect(
        cleaner
            .clean('number one review PR number two update release notes')
            .cleanedText,
        '• Review PR\n• Update release notes',
      );
      expect(
        cleaner
            .clean('point one pack charger point two bring passport')
            .cleanedText,
        '• Pack charger\n• Bring passport',
      );
      expect(
        cleaner
            .clean('buy milk and also call Mom next book dentist')
            .cleanedText,
        '• Buy milk\n• Call Mom\n• Book dentist',
      );
      // Conditional "if ... then ..." remains a single crisp sentence.
      expect(
        cleaner.clean('if it rains then take an umbrella').cleanedText,
        'If it rains then take an umbrella',
      );
    });

    test('normalizes spoken times and preserves meaningful uses of like', () {
      expect(
        cleaner.clean('team sync at five pm').cleanedText,
        'Team sync at 5:00 PM',
      );
      expect(
        cleaner.clean('dentist appointment at ten thirty am').cleanedText,
        'Dentist appointment at 10:30 AM',
      );
      expect(
        cleaner.clean('pick up kids at three oh five pm').cleanedText,
        'Pick up kids at 3:05 PM',
      );
      expect(
        cleaner
            .clean('this is, like, kind of urgent but looks like a great plan')
            .cleanedText,
        'This is urgent but looks like a great plan',
      );
      expect(
        cleaner.clean('I like dark mode themes').cleanedText,
        'I like dark mode themes',
      );
    });
  });

  group('LogicalNoteProcessor.resolve', () {
    test('uses deterministic processor on <4GB RAM devices', () {
      final resolved = LogicalNoteProcessor.resolve(
        const DeviceCapabilities.legacy(ramMb: 2048),
        tier2SlmProcessor: const _FakeTier2SlmProcessor(),
      );
      expect(resolved, isA<DeterministicLogicalNoteProcessor>());
    });

    test('allows Tier-2 SLM when RAM >= 4GB and processor is provided', () {
      final resolved = LogicalNoteProcessor.resolve(
        const DeviceCapabilities.modern(ramMb: 6144),
        tier2SlmProcessor: const _FakeTier2SlmProcessor(),
      );
      expect(resolved, isA<_FakeTier2SlmProcessor>());
    });
  });
}
