import 'dart:async';

import 'package:flutter/material.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';

/// Renders the active card's todo content in either distraction-free text mode
/// (`showCheckboxes == false`) or interactive round-checkbox list mode
/// (`showCheckboxes == true`), supporting both View and Edit modes.
class TodoCardBody extends StatefulWidget {
  const TodoCardBody({
    super.key,
    required this.profileId,
    required this.isEditMode,
    required this.showCheckboxes,
    required this.todos,
    required this.theme,
    required this.fontStyle,
    required this.textController,
    required this.focusNode,
    required this.onTextChanged,
    required this.onEnterEditMode,
    required this.onToggleTodo,
    required this.onDeleteTodo,
    required this.onUpdateTodoText,
    required this.onAddTodo,
    required this.onRegisterFlushPendingEdits,
    this.onOpenTimePicker,
  });

  final int profileId;
  final bool isEditMode;
  final bool showCheckboxes;
  final List<TodoItemModel> todos;
  final OdotThemeExtension theme;
  final OdotFontStyle fontStyle;
  final TextEditingController textController;
  final FocusNode focusNode;
  final ValueChanged<String> onTextChanged;
  final VoidCallback onEnterEditMode;
  final ValueChanged<int> onToggleTodo;
  final ValueChanged<int> onDeleteTodo;
  final Future<void> Function(int todoId, String content) onUpdateTodoText;
  final Future<TodoItemModel> Function(String content) onAddTodo;
  final ValueChanged<Future<void> Function()?> onRegisterFlushPendingEdits;
  final ValueChanged<TodoItemModel>? onOpenTimePicker;

  @override
  State<TodoCardBody> createState() => _TodoCardBodyState();
}

class _TodoCardBodyState extends State<TodoCardBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reorderController;
  final Map<int, int> _previousIndices = {};
  final Map<int, double> _slideDeltas = {};

  final Map<int, TextEditingController> _rowControllers = {};
  final Map<int, FocusNode> _rowFocusNodes = {};
  final Map<int, Timer> _rowDebouncers = {};
  int? _pendingFocusTodoId;

  @override
  void initState() {
    super.initState();
    _reorderController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..value = 1.0;
    _indexTodos(widget.todos);
    _syncRowControllers(widget.todos);
    widget.onRegisterFlushPendingEdits(_flushPendingEdits);
  }

  @override
  void didUpdateWidget(covariant TodoCardBody oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.profileId != widget.profileId) {
      _disposeAllRowControllers();
      _previousIndices.clear();
      _slideDeltas.clear();
      _pendingFocusTodoId = null;
      _reorderController.value = 1.0;
    }

    if (oldWidget.onRegisterFlushPendingEdits !=
        widget.onRegisterFlushPendingEdits) {
      widget.onRegisterFlushPendingEdits(_flushPendingEdits);
    }

    // Track position deltas for smooth vertical glide on check/uncheck.
    final nextDeltas = <int, double>{};
    for (var i = 0; i < widget.todos.length; i++) {
      final id = widget.todos[i].id;
      final prevIdx = _previousIndices[id];
      if (prevIdx != null && prevIdx != i) {
        nextDeltas[id] = (prevIdx - i).toDouble().clamp(-6.0, 6.0);
      }
    }
    _indexTodos(widget.todos);
    _syncRowControllers(widget.todos);

    if (nextDeltas.isNotEmpty &&
        oldWidget.profileId == widget.profileId &&
        !MediaQuery.disableAnimationsOf(context)) {
      _slideDeltas
        ..clear()
        ..addAll(nextDeltas);
      _reorderController.forward(from: 0.0);
    } else if (nextDeltas.isEmpty) {
      _slideDeltas.clear();
    }

    if (_pendingFocusTodoId != null &&
        _rowFocusNodes.containsKey(_pendingFocusTodoId)) {
      final focusId = _pendingFocusTodoId!;
      _pendingFocusTodoId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _rowFocusNodes[focusId]?.requestFocus();
      });
    }

    // When entering Edit mode with checkboxes enabled and existing todos, focus
    // the last unchecked (or last) todo row if nothing else is focused.
    if (!oldWidget.isEditMode &&
        widget.isEditMode &&
        widget.showCheckboxes &&
        widget.todos.isNotEmpty) {
      final target = widget.todos.lastWhere(
        (t) => !t.isCompleted,
        orElse: () => widget.todos.last,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final node = _rowFocusNodes[target.id];
        final controller = _rowControllers[target.id];
        if (node != null && controller != null) {
          controller.selection = TextSelection.collapsed(
            offset: controller.text.length,
          );
          node.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    widget.onRegisterFlushPendingEdits(null);
    _disposeAllRowControllers();
    _reorderController.dispose();
    super.dispose();
  }

  void _disposeAllRowControllers() {
    for (final timer in _rowDebouncers.values) {
      timer.cancel();
    }
    _rowDebouncers.clear();
    for (final controller in _rowControllers.values) {
      controller.dispose();
    }
    _rowControllers.clear();
    for (final node in _rowFocusNodes.values) {
      node.dispose();
    }
    _rowFocusNodes.clear();
  }

  void _indexTodos(List<TodoItemModel> todos) {
    _previousIndices.clear();
    for (var i = 0; i < todos.length; i++) {
      _previousIndices[todos[i].id] = i;
    }
  }

  void _syncRowControllers(List<TodoItemModel> todos) {
    final activeIds = todos.map((t) => t.id).toSet();
    final staleIds =
        _rowControllers.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in staleIds) {
      _rowDebouncers.remove(id)?.cancel();
      _rowControllers.remove(id)?.dispose();
      _rowFocusNodes.remove(id)?.dispose();
    }

    for (final todo in todos) {
      final existingController = _rowControllers[todo.id];
      final existingNode = _rowFocusNodes[todo.id];
      if (existingController == null || existingNode == null) {
        _rowControllers[todo.id] = TextEditingController(text: todo.content);
        _rowFocusNodes[todo.id] = FocusNode();
      } else if (!existingNode.hasFocus &&
          existingController.text != todo.content &&
          !(_rowDebouncers[todo.id]?.isActive ?? false)) {
        existingController.text = todo.content;
      }
    }
  }

  Future<void> _flushPendingEdits() async {
    final pendingIds = _rowDebouncers.keys.toList();
    for (final id in pendingIds) {
      _rowDebouncers.remove(id)?.cancel();
      final controller = _rowControllers[id];
      if (controller != null) {
        await widget.onUpdateTodoText(id, controller.text);
      }
    }
    _syncMirrorTextController();
  }

  void _syncMirrorTextController() {
    if (!widget.showCheckboxes) return;
    final joined = widget.todos
        .map((t) => _rowControllers[t.id]?.text ?? t.content)
        .where((line) => line.trim().isNotEmpty)
        .join('\n');
    if (widget.textController.text != joined) {
      widget.textController.text = joined;
    }
  }

  void _handleRowTextChanged(TodoItemModel todo, String value) {
    if (value.contains('\n')) {
      final parts = value.split('\n');
      final head = parts.first;
      final tail = parts.skip(1).join(' ').trimLeft();
      final controller = _rowControllers[todo.id];
      if (controller != null && controller.text != head) {
        controller.value = TextEditingValue(
          text: head,
          selection: TextSelection.collapsed(offset: head.length),
        );
      }
      _rowDebouncers.remove(todo.id)?.cancel();
      unawaited(_submitAndCreateNext(todo.id, head, nextInitialText: tail));
      return;
    }

    _syncMirrorTextController();
    _rowDebouncers[todo.id]?.cancel();
    _rowDebouncers[todo.id] = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      unawaited(widget.onUpdateTodoText(todo.id, value));
    });
  }

  Future<void> _submitAndCreateNext(
    int todoId,
    String currentText, {
    String nextInitialText = '',
  }) async {
    _rowDebouncers.remove(todoId)?.cancel();
    await widget.onUpdateTodoText(todoId, currentText);
    final created = await widget.onAddTodo(nextInitialText);
    if (!mounted) return;
    setState(() {
      _pendingFocusTodoId = created.id;
    });
    if (_rowFocusNodes.containsKey(created.id)) {
      _pendingFocusTodoId = null;
      _rowFocusNodes[created.id]?.requestFocus();
    }
  }

  Future<void> _handleStarterNewline(String value) async {
    final parts = value.split('\n');
    final head = parts.first.trim();
    final tail = parts.skip(1).join(' ').trim();
    widget.textController.clear();
    if (head.isNotEmpty) {
      await widget.onAddTodo(head);
    }
    final next = await widget.onAddTodo(tail);
    if (!mounted) return;
    setState(() {
      _pendingFocusTodoId = next.id;
    });
    if (_rowFocusNodes.containsKey(next.id)) {
      _pendingFocusTodoId = null;
      _rowFocusNodes[next.id]?.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textColor = widget.theme.isLight
        ? widget.theme.primaryInk
        : OdotGlassPalette.pureFrostWhite;
    final placeholderColor = widget.theme.isLight
        ? widget.theme.placeholderInk
        : OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.44);

    final textStyle = TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: textColor,
      fontFamily: widget.fontStyle.fontFamily,
      fontFamilyFallback: widget.fontStyle.fontFamilyFallback,
    );

    final showTimedTodoRows =
        !widget.isEditMode && widget.todos.any((t) => t.hasScheduledTime);
    if (!widget.showCheckboxes && !showTimedTodoRows) {
      return _buildPlainTextBody(textStyle, placeholderColor);
    }

    return _buildCheckboxListBody(textStyle, placeholderColor);
  }

  Widget _buildPlainTextBody(TextStyle textStyle, Color placeholderColor) {
    if (widget.isEditMode) {
      return TextField(
        key: const ValueKey('note_text_field'),
        controller: widget.textController,
        focusNode: widget.focusNode,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        textCapitalization: TextCapitalization.sentences,
        cursorColor: OdotGlassPalette.orchidMagenta,
        style: textStyle,
        onChanged: widget.onTextChanged,
        decoration: InputDecoration(
          hintText: 'Start typing...',
          hintStyle: textStyle.copyWith(color: placeholderColor),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.only(top: 4),
        ),
      );
    }

    return Semantics(
      button: true,
      label: 'Edit active note',
      child: GestureDetector(
        key: const ValueKey('committed_note_tap_target'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onEnterEditMode,
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(),
            child: Text(
              widget.textController.text,
              style: textStyle,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCheckboxListBody(TextStyle textStyle, Color placeholderColor) {
    if (widget.isEditMode && widget.todos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 10),
              child: _RoundCheckbox(
                checked: false,
                theme: widget.theme,
                onTap: null,
              ),
            ),
            Expanded(
              child: TextField(
                key: const ValueKey('note_text_field'),
                controller: widget.textController,
                focusNode: widget.focusNode,
                maxLines: null,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: OdotGlassPalette.orchidMagenta,
                style: textStyle,
                onChanged: (value) {
                  if (value.contains('\n')) {
                    unawaited(_handleStarterNewline(value));
                    return;
                  }
                  widget.onTextChanged(value);
                },
                onSubmitted: (value) {
                  unawaited(_handleStarterNewline(value));
                },
                decoration: InputDecoration(
                  hintText: 'Start typing...',
                  hintStyle: textStyle.copyWith(color: placeholderColor),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      key: const ValueKey('todo_items_scroll_view'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(top: 4),
      child: AnimatedBuilder(
        animation: _reorderController,
        builder: (context, _) {
          final curveT =
              Curves.easeOutCubic.transform(_reorderController.value);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final todo in widget.todos)
                _buildAnimatedTodoRow(todo, textStyle, placeholderColor, curveT),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAnimatedTodoRow(
    TodoItemModel todo,
    TextStyle baseStyle,
    Color placeholderColor,
    double curveT,
  ) {
    final deltaY = (_slideDeltas[todo.id] ?? 0.0) * (1.0 - curveT);
    final rowWidget = _TodoItemRow(
      key: ValueKey('todo_row_${todo.id}'),
      todo: todo,
      isEditMode: widget.isEditMode,
      showCheckbox: widget.showCheckboxes,
      theme: widget.theme,
      baseStyle: baseStyle,
      placeholderColor: placeholderColor,
      controller: _rowControllers[todo.id],
      focusNode: _rowFocusNodes[todo.id],
      onToggle: () => widget.onToggleTodo(todo.id),
      onDelete: () => widget.onDeleteTodo(todo.id),
      onOpenTimePicker: widget.onOpenTimePicker == null
          ? null
          : () => widget.onOpenTimePicker!(todo),
      onEnterEditMode: widget.onEnterEditMode,
      onChanged: (val) => _handleRowTextChanged(todo, val),
      onSubmitted: (val) => unawaited(_submitAndCreateNext(todo.id, val)),
    );

    if (deltaY.abs() < 0.001) {
      return rowWidget;
    }

    return FractionalTranslation(
      key: ValueKey('todo_slide_${todo.id}'),
      translation: Offset(0, deltaY),
      child: rowWidget,
    );
  }
}

class _TodoItemRow extends StatelessWidget {
  const _TodoItemRow({
    super.key,
    required this.todo,
    required this.isEditMode,
    required this.showCheckbox,
    required this.theme,
    required this.baseStyle,
    required this.placeholderColor,
    required this.controller,
    required this.focusNode,
    required this.onToggle,
    required this.onDelete,
    required this.onEnterEditMode,
    required this.onChanged,
    required this.onSubmitted,
    this.onOpenTimePicker,
  });

  final TodoItemModel todo;
  final bool isEditMode;
  final bool showCheckbox;
  final OdotThemeExtension theme;
  final TextStyle baseStyle;
  final Color placeholderColor;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback? onOpenTimePicker;
  final VoidCallback onEnterEditMode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final completed = todo.isCompleted;
    final rowStyle = baseStyle.copyWith(
      decoration: completed ? TextDecoration.lineThrough : TextDecoration.none,
      decorationColor: baseStyle.color?.withValues(alpha: 0.55),
      color: completed
          ? baseStyle.color?.withValues(alpha: 0.55)
          : baseStyle.color,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showCheckbox)
            GestureDetector(
              key: ValueKey('todo_checkbox_${todo.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                child: _RoundCheckbox(
                  checked: completed,
                  theme: theme,
                  onTap: onToggle,
                ),
              ),
            ),
          Expanded(
            child: isEditMode && controller != null && focusNode != null
                ? TextField(
                    key: ValueKey('todo_input_${todo.id}'),
                    controller: controller,
                    focusNode: focusNode,
                    maxLines: null,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: OdotGlassPalette.orchidMagenta,
                    style: rowStyle,
                    onChanged: onChanged,
                    onSubmitted: onSubmitted,
                    decoration: InputDecoration(
                      hintText: 'Todo...',
                      hintStyle: baseStyle.copyWith(color: placeholderColor),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                    ),
                  )
                : GestureDetector(
                    key: ValueKey('todo_text_${todo.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onEnterEditMode,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: rowStyle,
                        child: Text(todo.content),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 4),
          _TodoClockButton(
            todo: todo,
            theme: theme,
            onTap: onOpenTimePicker,
          ),
          if (completed)
            Semantics(
              button: true,
              label: 'Delete completed todo',
              child: GestureDetector(
                key: ValueKey('todo_delete_${todo.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: onDelete,
                child: const SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: OdotGlassPalette.studioCrimson,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TodoClockButton extends StatelessWidget {
  const _TodoClockButton({
    required this.todo,
    required this.theme,
    required this.onTap,
  });

  final TodoItemModel todo;
  final OdotThemeExtension theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final baseInk =
        theme.isLight ? theme.primaryInk : OdotGlassPalette.pureFrostWhite;
    final formatted = todo.formattedScheduledTime;

    return Semantics(
      button: true,
      label: formatted == null
          ? 'Set reminder time'
          : 'Reminder set for $formatted',
      child: GestureDetector(
        key: ValueKey('todo_clock_button_${todo.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: formatted == null
            ? SizedBox(
                width: 32,
                height: 32,
                child: Center(
                  child: Icon(
                    Icons.access_time_rounded,
                    size: 13,
                    color: baseInk.withValues(alpha: 0.42),
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: baseInk.withValues(alpha: 0.10),
                    border: Border.all(
                      color: baseInk.withValues(alpha: 0.18),
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.access_time_rounded,
                        size: 11,
                        color: baseInk.withValues(alpha: 0.82),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        formatted,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: baseInk.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _RoundCheckbox extends StatelessWidget {
  const _RoundCheckbox({
    required this.checked,
    required this.theme,
    required this.onTap,
  });

  final bool checked;
  final OdotThemeExtension theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final uncheckedRingColor = theme.isLight
        ? theme.primaryInk.withValues(alpha: 0.45)
        : OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.55);

    return Semantics(
      checked: checked,
      button: onTap != null,
      label: checked ? 'Completed todo' : 'Incomplete todo',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: checked
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    OdotGlassPalette.royalPurple,
                    OdotGlassPalette.orchidMagenta,
                  ],
                )
              : null,
          border: checked
              ? null
              : Border.all(
                  color: uncheckedRingColor,
                  width: 1.5,
                ),
        ),
        child: checked
            ? const Center(
                child: Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: OdotGlassPalette.pureFrostWhite,
                ),
              )
            : null,
      ),
    );
  }
}
