import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

/// Searchable list of archived and 7-day soft-deleted notes inside the `...` sheet.
class ArchiveView extends ConsumerStatefulWidget {
  const ArchiveView({
    super.key,
    required this.onNoteRestored,
  });

  final ValueChanged<NoteModel> onNoteRestored;

  @override
  ConsumerState<ArchiveView> createState() => _ArchiveViewState();
}

class _ArchiveViewState extends ConsumerState<ArchiveView> {
  late final TextEditingController _searchController;
  bool _isActionInFlight = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(historySearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.odotTheme;
    final fontStyle = ref.watch(fontStyleProvider);
    final caps = ref.watch(deviceCapabilitiesProvider);
    final historyAsync = ref.watch(historyNotesStreamProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search field rendered as a nested blur-free glass row
        OdotGlassSurface(
          borderRadius: BorderRadius.circular(14),
          enableBlur: false,
          capabilities: caps,
          gradientColors: [
            theme.buttonFrostTopLeft,
            theme.buttonFrostBottomRight,
          ],
          borderColors: [
            theme.buttonBorderTopLeft,
            theme.buttonBorderBottomRight,
          ],
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 18,
                color: theme.secondaryInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    ref.read(historySearchQueryProvider.notifier).state = value;
                  },
                  style: TextStyle(
                    fontSize: 14,
                    color: theme.primaryInk,
                    fontFamily: fontStyle.fontFamily,
                    fontFamilyFallback: fontStyle.fontFamilyFallback,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search archive & trash...',
                    hintStyle: TextStyle(
                      fontSize: 14,
                      color: theme.placeholderInk,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) {
                  if (value.text.isEmpty) return const SizedBox.shrink();
                  return GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      ref.read(historySearchQueryProvider.notifier).state = '';
                    },
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: theme.secondaryInk,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        historyAsync.when(
          loading: () => Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.secondaryInk,
                ),
              ),
            ),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Unable to load archive.',
              style: TextStyle(color: theme.secondaryInk, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
          data: (notes) {
            if (notes.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Text(
                  _searchController.text.trim().isEmpty
                      ? 'No archived notes yet.'
                      : 'No matching notes.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: theme.secondaryInk,
                  ),
                  textAlign: TextAlign.center,
                ),
              );
            }

            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: notes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final note = notes[index];
                return _ArchiveRow(
                  note: note,
                  theme: theme,
                  fontStyle: fontStyle,
                  capabilities: caps,
                  onRestore: () async {
                    if (_isActionInFlight) return;
                    _isActionInFlight = true;
                    try {
                      final restored = await ref
                          .read(noteActionsProvider)
                          .restoreNote(note.id);
                      if (!mounted) return;
                      if (restored != null) {
                        widget.onNoteRestored(restored);
                      }
                    } finally {
                      _isActionInFlight = false;
                    }
                  },
                  onDelete: () async {
                    if (_isActionInFlight) return;
                    _isActionInFlight = true;
                    try {
                      await ref
                          .read(noteActionsProvider)
                          .deletePermanently(note.id);
                    } finally {
                      _isActionInFlight = false;
                    }
                  },
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _ArchiveRow extends StatelessWidget {
  const _ArchiveRow({
    required this.note,
    required this.theme,
    required this.fontStyle,
    required this.capabilities,
    required this.onRestore,
    required this.onDelete,
  });

  final NoteModel note;
  final OdotThemeExtension theme;
  final OdotFontStyle fontStyle;
  final DeviceCapabilities capabilities;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isTrashed = note.status == NoteStatus.deleted;
    final daysRemaining = (7 - DateTime.now().difference(note.updatedAt).inDays)
        .clamp(0, 7);
    final timestamp = DateFormat('MMM d • HH:mm').format(note.updatedAt);

    return OdotGlassSurface(
      borderRadius: BorderRadius.circular(16),
      enableBlur: false,
      capabilities: capabilities,
      gradientColors: [
        theme.cardGradientTopLeft,
        theme.cardGradientBottomRight,
      ],
      borderColors: [
        theme.cardBorderTopLeft.withValues(alpha: 0.20),
        isTrashed
            ? OdotGlassPalette.studioCrimson.withValues(alpha: 0.28)
            : theme.cardBorderBottomRight,
      ],
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note.content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.35,
                    color: theme.primaryInk,
                    fontFamily: fontStyle.fontFamily,
                    fontFamilyFallback: fontStyle.fontFamilyFallback,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      timestamp,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.secondaryInk,
                      ),
                    ),
                    if (isTrashed) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Trash • ${daysRemaining}d left',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: OdotGlassPalette.studioCrimson
                              .withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Restore note to active card',
            child: InkWell(
              onTap: onRestore,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.restore_rounded,
                  size: 19,
                  color: theme.primaryInk,
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Delete note permanently',
            child: InkWell(
              onTap: onDelete,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.delete_forever_rounded,
                  size: 19,
                  color: theme.secondaryInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
