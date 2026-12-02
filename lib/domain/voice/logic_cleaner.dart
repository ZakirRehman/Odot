import 'package:flutter/foundation.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';

/// Structured todo item extracted from a spoken transcript, optionally bound
/// to a parsed 24-hour reminder time (`scheduledHour`, `scheduledMinute`).
@immutable
class ParsedVoiceTodo {
  const ParsedVoiceTodo({
    required this.title,
    this.scheduledHour,
    this.scheduledMinute,
  });

  final String title;
  final int? scheduledHour;
  final int? scheduledMinute;

  bool get hasScheduledTime =>
      scheduledHour != null && scheduledMinute != null;
}

/// Result produced by a [LogicalNoteProcessor] from a raw voice transcript.
@immutable
class CleanedNoteResult {
  const CleanedNoteResult({
    required this.cleanedText,
    required this.triggerGoLive,
    required this.rawText,
    this.todos = const [],
  });

  final String cleanedText;
  final bool triggerGoLive;
  final String rawText;
  final List<ParsedVoiceTodo> todos;

  bool get isEmpty => cleanedText.isEmpty && todos.isEmpty;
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

/// Zero-dependency, `< 5ms` deterministic pure-Dart logical NLP processor.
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
    r'|new\s+note(?:\s+to|\s+that)?'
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

  /// Inline spoken hesitation fillers (`uh`, `um`, `er`, `you know`, `kind of`, `sort of`, etc.).
  static final RegExp _inlineFillers = RegExp(
    r'\b(?:um+|uh+|er+|erm+|ah+|hmm+|you\s+know|basically|actually|literally|sort\s+of|kind\s+of)\b',
    caseSensitive: false,
  );

  /// Pause-surrounded "like" (`um like`, `, like,`, `like,`) while keeping `looks like` / `I like`.
  static final RegExp _inlineHedgeLike = RegExp(
    r'(?:,\s*like\s*,|\bto\s+like\b|\blike\s*,|,\s*like\b)',
    caseSensitive: false,
  );

  /// Mid-thought self-correction pivots.
  static final RegExp _selfCorrectionPivot = RegExp(
    r'\s*(?:,?\s*\b(?:no\s*,?\s*wait|i\s+mean|scratch\s+that|actually\s+make\s+it)\b\s*,?)\s*',
    caseSensitive: false,
  );

  /// Explicit ordinal markers (`first ... second ...`, `number one ... number two ...`, `point one ... point two ...`).
  static final RegExp _ordinalSequenceMarker = RegExp(
    r'(?:^|(?<=[\s,.;]))(?:first(?:ly)?|second(?:ly)?|third(?:ly)?|fourth(?:ly)?|fifth|number\s+(?:one|two|three|four|five|[1-5])|point\s+(?:one|two|three|four|five|[1-5]))(?:\s*[:,.-]\s*|\s+)',
    caseSensitive: false,
  );

  /// Connector pivots for multi-task spoken sequences (`and also`, `and then`, `next`, `then`).
  static final RegExp _taskSequenceConnector = RegExp(
    r'(?:,\s*(?:and\s+also|and\s+then|next|then)\s+|\s+(?:and\s+also|and\s+then|next|then)\s+)',
    caseSensitive: false,
  );

  /// Spoken times like `"five pm"`, `"ten thirty am"`, `"three oh five pm"`, `"5 pm"`, `"5:30 p.m."`.
  static final RegExp _spokenTimeRegex = RegExp(
    r'\b(?:(twelve|eleven|ten|nine|eight|seven|six|five|four|three|two|one|1[0-2]|[1-9])(?:\s*:\s*([0-5]\d)|\s+(?:(oh|o\x27)\s*(nine|eight|seven|six|five|four|three|two|one|[1-9])|(fifty\s+five|fifty|forty\s+five|forty|thirty\s+five|thirty|twenty\s+five|twenty|fifteen|ten)))?)\s+(a\.?m\.?|p\.?m\.?)\b',
    caseSensitive: false,
  );

  /// Normalized 12-hour time phrase attached to a todo (optionally preceded by
  /// day/part-of-day hints such as `tomorrow morning at`, `tonight at`, `at`).
  static final RegExp _attachedTimeClauseRegex = RegExp(
    r'(?:^|\s)(?:(?:(?:today|tomorrow)\s+(?:morning|afternoon|evening|night)|tomorrow|today|tonight|this\s+(?:morning|afternoon|evening|night))\s+)?(?:(?:at|by|around|for)\s+)?(\b(?:1[0-2]|[1-9]):[0-5]\d\s*(?:AM|PM)\b)(?:\s+(?:(?:today|tomorrow)\s+(?:morning|afternoon|evening|night)|tomorrow|today|tonight|this\s+(?:morning|afternoon|evening|night)))?(?=$|\s|[,.;!?])',
    caseSensitive: false,
  );

  static final RegExp _trailingOrdinalJoiner = RegExp(
    r'(?:\s*,?\s*\b(?:and|also)\b)+\s*$',
    caseSensitive: false,
  );

  static const Map<String, int> _hourWords = {
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
  };

  static const Map<String, String> _ohMinuteDigits = {
    'one': '01',
    'two': '02',
    'three': '03',
    'four': '04',
    'five': '05',
    'six': '06',
    'seven': '07',
    'eight': '08',
    'nine': '09',
  };

  static const Map<String, String> _minuteWords = {
    'ten': '10',
    'fifteen': '15',
    'twenty': '20',
    'twenty five': '25',
    'thirty': '30',
    'thirty five': '35',
    'forty': '40',
    'forty five': '45',
    'fifty': '50',
    'fifty five': '55',
  };

  static const Set<String> _commonVerbs = {
    'add',
    'ask',
    'book',
    'bring',
    'build',
    'buy',
    'call',
    'cancel',
    'check',
    'clean',
    'collect',
    'confirm',
    'cook',
    'create',
    'deliver',
    'do',
    'download',
    'drop',
    'edit',
    'email',
    'file',
    'finish',
    'fix',
    'get',
    'give',
    'grab',
    'mail',
    'make',
    'meet',
    'message',
    'move',
    'order',
    'pack',
    'pay',
    'pick',
    'plan',
    'post',
    'prepare',
    'read',
    'renew',
    'reply',
    'review',
    'schedule',
    'send',
    'set',
    'ship',
    'sign',
    'start',
    'stop',
    'submit',
    'take',
    'text',
    'update',
    'upload',
    'visit',
    'water',
    'write',
  };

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
    text = _stripLeadingPrefixes(text);

    // 3. Resolve mid-thought self-corrections (`no wait`, `I mean`, `scratch that`, `actually make it`).
    text = _resolveSelfCorrections(text);

    // 4. Remove inline hesitation fillers and pause-surrounded "like".
    text = text.replaceAllMapped(_inlineHedgeLike, (m) {
      final match = m.group(0)!.toLowerCase();
      return match.startsWith('to') ? 'to' : ' ';
    });
    text = text.replaceAll(_inlineFillers, ' ');
    text = text.replaceAll(_multiSpace, ' ').trim();

    // 5. Re-run leading strip in case self-correction or filler removal exposed a prefix.
    text = _stripLeadingPrefixes(text);

    // 6. Trim trailing politeness/urgency fillers (and re-check live trigger).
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

    // 7. Collapse any newly exposed duplicated words.
    text = _collapseDuplicates(text);

    // 8. Normalize spoken times (`at five pm` -> `at 5:00 PM`).
    text = _normalizeSpokenTimes(text);

    // 9. Normalize spacing & punctuation.
    text = _cleanPunctuation(text);

    if (text.isEmpty || !_hasWordContent.hasMatch(text)) {
      return CleanedNoteResult(
        cleanedText: '',
        triggerGoLive: triggerGoLive,
        rawText: rawTranscript,
      );
    }

    // 10. Extract structured multi-todo items and format display text.
    final rawItems = _splitSequenceItems(text);
    final parsedTodos = rawItems
        .map(_extractParsedTodo)
        .where((t) => t.title.isNotEmpty)
        .toList(growable: false);

    if (rawItems.length >= 2) {
      text = rawItems.map((item) => '• ${_capitalizeFirst(item)}').join('\n');
    } else {
      text = _capitalizeFirst(rawItems.first);
    }

    // 11. Enforce 280-character card limit cleanly on a word boundary when possible.
    if (text.length > LogicalNoteProcessor.maxCardCharacters) {
      text = _clampToWordBoundary(text, LogicalNoteProcessor.maxCardCharacters);
    }

    return CleanedNoteResult(
      cleanedText: text,
      triggerGoLive: triggerGoLive,
      rawText: rawTranscript,
      todos: parsedTodos,
    );
  }

  static String _stripLeadingPrefixes(String input) {
    var text = input;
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
    return text;
  }

  static String _resolveSelfCorrections(String input) {
    var text = input;
    while (true) {
      final match = _selfCorrectionPivot.firstMatch(text);
      if (match == null) break;

      final left = text.substring(0, match.start).trim();
      final pivotRaw = match.group(0)!.toLowerCase();
      final right = text.substring(match.end).trim();

      if (left.isEmpty) {
        text = right;
        continue;
      }
      if (right.isEmpty) {
        text = left;
        continue;
      }

      // Preserve any earlier independent clause separated by punctuation or sequence marker.
      final boundaryIndex = left.lastIndexOf(RegExp(r'[,.;]'));
      final keptPrefix =
          boundaryIndex >= 0 ? left.substring(0, boundaryIndex + 1).trim() : '';
      final retractedClause = boundaryIndex >= 0
          ? left.substring(boundaryIndex + 1).trim()
          : left;

      final leftWords = retractedClause.split(_multiSpace);
      final rightWords = right.split(_multiSpace);
      final leftFirst = leftWords.first.toLowerCase();
      final rightFirst = rightWords.first.toLowerCase();

      final isFullClausePivot = pivotRaw.contains('scratch that') ||
          pivotRaw.contains('no wait') ||
          pivotRaw.contains('no, wait');
      final rightStartsWithVerbOrSameLead =
          rightFirst == leftFirst || _commonVerbs.contains(rightFirst);

      String mergedClause;
      if ((isFullClausePivot && (rightWords.length > 2 || rightStartsWithVerbOrSameLead)) ||
          rightStartsWithVerbOrSameLead ||
          rightWords.length >= leftWords.length) {
        mergedClause = right;
      } else {
        // Short tail swap, e.g. `"Buy whole milk I mean almond milk"` or `"at five actually make it six"`.
        final replaceCount = rightWords.length.clamp(1, leftWords.length);
        final prefixWords =
            leftWords.sublist(0, leftWords.length - replaceCount);
        mergedClause = prefixWords.isEmpty
            ? right
            : '${prefixWords.join(' ')} $right';
      }

      text = keptPrefix.isEmpty ? mergedClause : '$keptPrefix $mergedClause';
    }
    return text;
  }

  static String _normalizeSpokenTimes(String input) {
    return input.replaceAllMapped(_spokenTimeRegex, (m) {
      final rawHour = m.group(1)!.toLowerCase();
      final digitMinute = m.group(2);
      final hasOhPrefix = m.group(3) != null;
      final rawOhDigit = m.group(4)?.toLowerCase().trim();
      final rawWordMinute =
          m.group(5)?.toLowerCase().replaceAll(_multiSpace, ' ').trim();
      final rawMeridiem = m.group(6)!.toLowerCase();

      final hour = _hourWords[rawHour] ?? int.tryParse(rawHour);
      if (hour == null || hour < 1 || hour > 12) {
        return m.group(0)!;
      }

      String minutes = '00';
      if (digitMinute != null) {
        minutes = digitMinute.padLeft(2, '0');
      } else if (hasOhPrefix && rawOhDigit != null) {
        minutes = _ohMinuteDigits[rawOhDigit] ?? '0$rawOhDigit';
      } else if (rawWordMinute != null) {
        minutes = _minuteWords[rawWordMinute] ?? '00';
      }

      final meridiem = rawMeridiem.startsWith('p') ? 'PM' : 'AM';
      return '$hour:$minutes $meridiem';
    });
  }

  static List<String> _splitSequenceItems(String input) {
    // Pattern 1: Explicit ordinals (`first ... second ...`, `number one ...`, `point one ...`).
    final ordinalMatches = _ordinalSequenceMarker.allMatches(input).toList();
    if (ordinalMatches.length >= 2) {
      final items = <String>[];
      for (var i = 0; i < ordinalMatches.length; i++) {
        final start = ordinalMatches[i].end;
        final end = i + 1 < ordinalMatches.length
            ? ordinalMatches[i + 1].start
            : input.length;
        var segment = _cleanPunctuation(input.substring(start, end));
        segment = _cleanPunctuation(segment.replaceFirst(_trailingOrdinalJoiner, ''));
        if (segment.isNotEmpty && _hasWordContent.hasMatch(segment)) {
          items.add(segment);
        }
      }
      if (items.length >= 2) {
        return items;
      }
    }

    // Pattern 2: Multiple task clauses joined by `and also` / `and then` / `next` / `then`.
    final connectorMatches = _taskSequenceConnector.allMatches(input).toList();
    if (connectorMatches.isNotEmpty) {
      final items = <String>[];
      var cursor = 0;
      var aborted = false;
      for (final m in connectorMatches) {
        final connector = m.group(0)!.trim().toLowerCase();
        final segment = _cleanPunctuation(input.substring(cursor, m.start));
        cursor = m.end;
        if (connector == 'then' && segment.toLowerCase().startsWith('if ')) {
          aborted = true;
          break;
        }
        if (segment.isNotEmpty && _hasWordContent.hasMatch(segment)) {
          items.add(segment);
        }
      }
      if (!aborted) {
        final tail = _cleanPunctuation(input.substring(cursor));
        if (tail.isNotEmpty && _hasWordContent.hasMatch(tail)) {
          items.add(tail);
        }
        if (items.length >= 2) {
          return items;
        }
      }
    }

    return [input];
  }

  static ParsedVoiceTodo _extractParsedTodo(String item) {
    final match = _attachedTimeClauseRegex.firstMatch(item);
    if (match == null) {
      return ParsedVoiceTodo(title: _capitalizeFirst(item));
    }

    final timeStr = match.group(1)!;
    final parsed = _parseNormalizedTime12(timeStr);
    if (parsed == null) {
      return ParsedVoiceTodo(title: _capitalizeFirst(item));
    }

    final withoutTime = _cleanPunctuation(
      '${item.substring(0, match.start)} ${item.substring(match.end)}',
    );
    final title = withoutTime.isEmpty
        ? _capitalizeFirst(item)
        : _capitalizeFirst(withoutTime);

    return ParsedVoiceTodo(
      title: title,
      scheduledHour: parsed.$1,
      scheduledMinute: parsed.$2,
    );
  }

  static (int, int)? _parseNormalizedTime12(String timeText) {
    final m = RegExp(
      r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(timeText.trim());
    if (m == null) return null;
    final rawHour = int.tryParse(m.group(1)!);
    final rawMinute = int.tryParse(m.group(2)!);
    final period = m.group(3)!.toUpperCase();
    if (rawHour == null || rawMinute == null || rawHour < 1 || rawHour > 12) {
      return null;
    }
    var hour24 = rawHour % 12;
    if (period == 'PM') {
      hour24 += 12;
    }
    return (hour24, rawMinute);
  }

  static String _cleanPunctuation(String input) {
    return input
        .replaceAll(_multiSpace, ' ')
        .replaceAllMapped(_spaceBeforePunct, (m) => m.group(1)!)
        .replaceAllMapped(_repeatedPunct, (m) => m.group(1)!)
        .replaceAllMapped(_commaBeforeTerminalPunct, (m) => m.group(1)!)
        .replaceAll(_leadingPunct, '')
        .replaceAll(_trailingLoosePunct, '')
        .trim();
  }

  static String _capitalizeFirst(String input) {
    if (input.isEmpty) return input;
    final firstRune = input.runes.first;
    final firstChar = String.fromCharCode(firstRune);
    return firstChar.toUpperCase() + input.substring(firstChar.length);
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
    final lastSpace = slice.lastIndexOf(RegExp(r'[\s\n]'));
    if (lastSpace > (end * 0.6).floor()) {
      return slice.substring(0, lastSpace).replaceAll(_trailingLoosePunct, '').trim();
    }
    return slice.replaceAll(_trailingLoosePunct, '').trim();
  }
}
