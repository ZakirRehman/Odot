import 'package:flutter/foundation.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';

/// Result produced by a [LogicalNoteProcessor] from a raw voice transcript.
@immutable
class CleanedNoteResult {
  const CleanedNoteResult({
    required this.cleanedText,
    required this.triggerGoLive,
    required this.rawText,
  });

  final String cleanedText;
  final bool triggerGoLive;
  final String rawText;

  bool get isEmpty => cleanedText.isEmpty;
}

/// Strategy interface for turning raw spoken transcripts into concise notes.
///
/// Paired with [DeviceCapabilities] so Tier-1 deterministic NLP runs instantly
/// (`< 5ms`, `0 MB`) on all devices while Tier-2 on-device SLMs can attach on
/// high-RAM (`4 GB+`) devices.
abstract interface class LogicalNoteProcessor {
  static const int maxCardCharacters = 280;

  CleanedNoteResult clean(String rawTranscript);

  static LogicalNoteProcessor resolve(
    DeviceCapabilities capabilities, {
    LogicalNoteProcessor? tier2SlmProcessor,
  }) {
    if (capabilities.supportsTier2Slm && tier2SlmProcessor != null) {
      return tier2SlmProcessor;
    }
    return const DeterministicLogicalNoteProcessor();
  }
}

/// Zero-dependency, `< 5ms` deterministic pure-Dart NLP cleaner.
class DeterministicLogicalNoteProcessor implements LogicalNoteProcessor {
  const DeterministicLogicalNoteProcessor();

  static final RegExp _multiSpace = RegExp(r'\s+');

  /// Leading wake-words and phonetic misrecognitions (`o dot`, `oh dot`, `audit`).
  static final RegExp _leadingWakeOrFiller = RegExp(
    r'^(?:'
    r'(?:hey|hi|hello|ok|okay|yo)\s+(?:odot|o\s*[.-]?\s*dot|oh\s*[.-]?\s*dot|audit)'
    r'|(?:odot|o\s*[.-]?\s*dot|oh\s*[.-]?\s*dot|audit)'
    r'|(?:um+|uh+|er+|erm+|ah+|hmm+|you\s+know|basically|actually|literally|sort\s+of|kind\s+of|like|so|well|hey|hi|hello|please)'
    r')(?:\s+[,.:;-]*\s*|[,.:;]+\s*|$)',
    caseSensitive: false,
  );

  /// Conversational command openers stripped iteratively from the start.
  static final RegExp _leadingCommandPrefix = RegExp(
    r'^(?:'
    r'(?:can|could|would|will)\s+you(?:\s+please)?'
    r'|please'
    r'|just'
    r'|note\s+to\s+self(?:\s+to|\s+that)?'
    r'|(?:make|add|take|write|create|save|set)\s+(?:a\s+|my\s+)?note(?:\s+(?:in\s+(?:odot|o\s*[.-]?\s*dot|oh\s*[.-]?\s*dot)|on\s+(?:odot|o\s*[.-]?\s*dot|oh\s*[.-]?\s*dot)))?(?:\s+to|\s+that)?'
    r'|set\s+my\s+note(?:\s+to|\s+that)?'
    r'|write\s+down(?:\s+to|\s+that)?'
    r'|remind\s+me(?:\s+to|\s+that)?'
    r'|(?:don\x27t|do\s+not)\s+let\s+me\s+forget(?:\s+to|\s+that)?'
    r'|(?:don\x27t|do\s+not)\s+forget(?:\s+to|\s+that)?'
    r'|remember\s+to'
    r'|i\x27ve\s+got\s+to'
    r'|i\s+(?:need|have|want|gotta|got)\s+to'
    r'|i\s+should'
    r'|i\x27d\s+like\s+to'
    r')(?:\s+[,.:;-]*\s*|[,.:;]+\s*|$)',
    caseSensitive: false,
  );

  /// Inline spoken hesitation fillers (`uh`, `um`, `er`, `you know`, etc.).
  static final RegExp _inlineFillers = RegExp(
    r'\b(?:um+|uh+|er+|erm+|ah+|you\s+know|basically|actually|literally)\b',
    caseSensitive: false,
  );

  /// Hedging "like" inside infinitive/filler contexts (`to like buy`, `, like,`).
  static final RegExp _inlineHedgeLike = RegExp(
    r'(?:,\s*like\s*,|\bto\s+like\b)',
    caseSensitive: false,
  );

  /// Trailing Lock Screen / Go Live voice trigger commands.
  static final RegExp _trailingLiveTrigger = RegExp(
    r'(?:[,.;!\s]+|\b)(?:and\s+)?(?:'
    r'go\s+live(?:\s+now)?'
    r'|(?:put|pin|show|keep)\s+(?:this|it)\s+on\s+(?:my\s+)?(?:the\s+)?lock\s*screen'
    r'|pin\s+to\s+(?:my\s+)?(?:the\s+)?lock\s*screen'
    r'|make\s+(?:this|it)\s+live'
    r')[.!?,\s]*$',
    caseSensitive: false,
  );

  /// Trailing conversational politeness/urgency fillers.
  static final RegExp _trailingFillers = RegExp(
    r'(?:[,.;!\s]+|\b)(?:please|thank\s+you|thanks|right\s+now|uh+|um+)[.!?,\s]*$',
    caseSensitive: false,
  );

  /// Adjacent duplicated stuttered words (`to to` -> `to`).
  static final RegExp _duplicateWords = RegExp(
    r'\b([a-zA-Z0-9\x27]+)\s+\1\b',
    caseSensitive: false,
  );

  static final RegExp _spaceBeforePunct = RegExp(r'\s+([,.;!?])');
  static final RegExp _repeatedPunct = RegExp(r'([,.;!?])(?:\s*\1)+');
  static final RegExp _commaBeforeTerminalPunct = RegExp(r'\s*,\s*([.!?])');
  static final RegExp _leadingPunct = RegExp(r'^[\s,.:;\-]+');
  static final RegExp _trailingLoosePunct = RegExp(r'[\s,;:\-]+$');
  static final RegExp _hasWordContent = RegExp(r'[\p{L}\p{N}]', unicode: true);

  @override
  CleanedNoteResult clean(String rawTranscript) {
    final trimmedRaw = rawTranscript.trim();
    if (trimmedRaw.isEmpty) {
      return CleanedNoteResult(
        cleanedText: '',
        triggerGoLive: false,
        rawText: rawTranscript,
      );
    }

    var text = trimmedRaw.replaceAll(_multiSpace, ' ');
    var triggerGoLive = false;

    // 0. Collapse early stuttered duplicates (`i need to to` -> `i need to`).
    text = _collapseDuplicates(text);

    // 1. Detect and strip trailing Go Live / Lock Screen voice commands.
    while (_trailingLiveTrigger.hasMatch(text)) {
      triggerGoLive = true;
      text = text.replaceFirst(_trailingLiveTrigger, '').trim();
    }

    // 2. Strip leading wake-words, fillers, and command openers iteratively.
    var changed = true;
    while (changed && text.isNotEmpty) {
      changed = false;
      final afterWake = text.replaceFirst(_leadingWakeOrFiller, '').trim();
      if (afterWake != text) {
        text = afterWake;
        changed = true;
        continue;
      }
      final afterCmd = text.replaceFirst(_leadingCommandPrefix, '').trim();
      if (afterCmd != text) {
        text = afterCmd;
        changed = true;
      }
    }

    // 3. Remove inline hesitation fillers and hedging "like".
    text = text.replaceAllMapped(_inlineHedgeLike, (m) {
      final match = m.group(0)!.toLowerCase();
      return match.startsWith('to') ? 'to' : ' ';
    });
    text = text.replaceAll(_inlineFillers, ' ');
    text = text.replaceAll(_multiSpace, ' ').trim();

    // 4. Re-run leading strip in case inline filler removal exposed a prefix.
    changed = true;
    while (changed && text.isNotEmpty) {
      changed = false;
      final afterWake = text.replaceFirst(_leadingWakeOrFiller, '').trim();
      if (afterWake != text) {
        text = afterWake;
        changed = true;
        continue;
      }
      final afterCmd = text.replaceFirst(_leadingCommandPrefix, '').trim();
      if (afterCmd != text) {
        text = afterCmd;
        changed = true;
      }
    }

    // 5. Trim trailing politeness/urgency fillers (and re-check live trigger).
    var trailingChanged = true;
    while (trailingChanged && text.isNotEmpty) {
      trailingChanged = false;
      if (_trailingLiveTrigger.hasMatch(text)) {
        triggerGoLive = true;
        text = text.replaceFirst(_trailingLiveTrigger, '').trim();
        trailingChanged = true;
        continue;
      }
      if (_trailingFillers.hasMatch(text)) {
        text = text.replaceFirst(_trailingFillers, '').trim();
        trailingChanged = true;
      }
    }

    // 6. Collapse any newly exposed duplicated words.
    text = _collapseDuplicates(text);

    // 7. Normalize spacing & punctuation.
    text = text
        .replaceAll(_multiSpace, ' ')
        .replaceAllMapped(_spaceBeforePunct, (m) => m.group(1)!)
        .replaceAllMapped(_repeatedPunct, (m) => m.group(1)!)
        .replaceAllMapped(_commaBeforeTerminalPunct, (m) => m.group(1)!)
        .replaceAll(_leadingPunct, '')
        .replaceAll(_trailingLoosePunct, '')
        .trim();

    if (text.isEmpty || !_hasWordContent.hasMatch(text)) {
      return CleanedNoteResult(
        cleanedText: '',
        triggerGoLive: triggerGoLive,
        rawText: rawTranscript,
      );
    }

    // 8. Capitalize first alphabetical/char position (preserving surrogate pairs).
    final firstRune = text.runes.first;
    final firstChar = String.fromCharCode(firstRune);
    text = firstChar.toUpperCase() + text.substring(firstChar.length);

    // 9. Enforce 280-character card limit cleanly on a word boundary when possible.
    if (text.length > LogicalNoteProcessor.maxCardCharacters) {
      text = _clampToWordBoundary(text, LogicalNoteProcessor.maxCardCharacters);
    }

    return CleanedNoteResult(
      cleanedText: text,
      triggerGoLive: triggerGoLive,
      rawText: rawTranscript,
    );
  }

  static String _collapseDuplicates(String input) {
    var text = input;
    var prev = '';
    while (prev != text) {
      prev = text;
      text = text.replaceAllMapped(_duplicateWords, (m) => m.group(1)!);
    }
    return text;
  }

  static String _clampToWordBoundary(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    var end = maxLength;
    if (end > 0 && end < text.length) {
      final prevUnit = text.codeUnitAt(end - 1);
      final nextUnit = text.codeUnitAt(end);
      if (prevUnit >= 0xD800 &&
          prevUnit <= 0xDBFF &&
          nextUnit >= 0xDC00 &&
          nextUnit <= 0xDFFF) {
        end -= 1;
      }
    }
    final slice = text.substring(0, end);
    final lastSpace = slice.lastIndexOf(' ');
    if (lastSpace > (end * 0.6).floor()) {
      return slice.substring(0, lastSpace).replaceAll(_trailingLoosePunct, '').trim();
    }
    return slice.replaceAll(_trailingLoosePunct, '').trim();
  }
}
