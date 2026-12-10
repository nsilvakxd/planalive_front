import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

// flutter_quill exposes these Markdown hooks as experimental in 11.6.0.
// ignore: experimental_member_use
SpaceShortcutEvent _asteriskBulletShortcut() => SpaceShortcutEvent(
  character: '*',
  handler: (_, controller) {
    final offset = controller.selection.baseOffset;
    if (offset < 1) return false;

    controller.replaceText(offset - 1, 1, '\n', null);
    final selection = controller.selection;
    final cursor = selection.baseOffset - 1;
    controller.updateSelection(
      selection.copyWith(baseOffset: cursor, extentOffset: cursor),
      ChangeSource.local,
    );
    controller
      ..formatSelection(Attribute.ul)
      ..replaceText(controller.selection.baseOffset + 1, 1, '', null);
    return true;
  },
);

class RichBlockField extends StatefulWidget {
  const RichBlockField({
    super.key,
    required this.value,
    required this.placeholder,
    required this.onChanged,
    required this.onFocus,
    this.minHeight = 96,
    this.onBnccTrigger,
  });

  final String value;
  final String placeholder;
  final ValueChanged<String> onChanged;
  final ValueChanged<QuillController> onFocus;
  final double minHeight;
  final Future<void> Function(QuillController controller, int offset)?
  onBnccTrigger;

  @override
  State<RichBlockField> createState() => _RichBlockFieldState();
}

class _RichBlockFieldState extends State<RichBlockField> {
  late final QuillController _controller;
  late final FocusNode _focusNode;
  late StreamSubscription<DocChange> _changes;
  String? _reportedValue;
  bool _bnccPromptOpen = false;

  @override
  void initState() {
    super.initState();
    final controller = QuillController.basic();
    controller.document = _documentFrom(widget.value);
    _controller = controller;
    _focusNode = FocusNode()..addListener(_handleFocus);
    _changes = _controller.changes.listen(_handleChange);
  }

  Document _documentFrom(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return Document.fromJson(decoded);
    } catch (_) {
      // Older saved blocks contain plain text, not Quill Delta JSON.
    }
    final document = Document();
    if (raw.isNotEmpty) document.insert(0, raw);
    return document;
  }

  void _handleChange(DocChange change) {
    final serialized = jsonEncode(_controller.document.toDelta().toJson());
    if (_reportedValue != serialized) {
      _reportedValue = serialized;
      widget.onChanged(serialized);
    }
    final trigger = widget.onBnccTrigger;
    if (trigger == null ||
        _bnccPromptOpen ||
        change.source != ChangeSource.local ||
        !change.change.toList().any(
          (operation) =>
              operation.isInsert &&
              switch (operation.data) {
                String text => text.contains('('),
                _ => false,
              },
        )) {
      return;
    }
    final offset = _controller.selection.baseOffset;
    final text = _controller.document.toPlainText();
    if (offset > 0 && offset <= text.length && text[offset - 1] == '(') {
      _bnccPromptOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          await trigger(_controller, offset);
        } finally {
          _bnccPromptOpen = false;
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _handleFocus() {
    if (!_focusNode.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.hasFocus) widget.onFocus(_controller);
    });
  }

  DefaultStyles _wordStyles(BuildContext context) {
    final base = DefaultStyles.getInstance(context);
    final paragraph = base.paragraph!;
    final bodyStyle = paragraph.style.copyWith(
      fontFamily: 'Calibri',
      fontSize: 14.6667,
      height: 1.2,
    );
    return DefaultStyles(
      h1: base.h1,
      h2: base.h2,
      h3: base.h3,
      h4: base.h4,
      h5: base.h5,
      h6: base.h6,
      paragraph: paragraph.copyWith(style: bodyStyle),
      lineHeightNormal: base.lineHeightNormal,
      lineHeightTight: base.lineHeightTight,
      lineHeightOneAndHalf: base.lineHeightOneAndHalf,
      lineHeightDouble: base.lineHeightDouble,
      bold: base.bold,
      subscript: base.subscript,
      superscript: base.superscript,
      italic: base.italic,
      small: base.small,
      underline: base.underline,
      strikeThrough: base.strikeThrough,
      inlineCode: base.inlineCode,
      link: base.link,
      color: base.color,
      placeHolder: base.placeHolder,
      lists: base.lists?.copyWith(style: bodyStyle),
      quote: base.quote?.copyWith(style: bodyStyle),
      code: base.code?.copyWith(style: bodyStyle),
      indent: base.indent?.copyWith(style: bodyStyle),
      align: base.align?.copyWith(style: bodyStyle),
      leading: base.leading?.copyWith(style: bodyStyle),
      sizeSmall: base.sizeSmall,
      sizeLarge: base.sizeLarge,
      sizeHuge: base.sizeHuge,
      palette: base.palette,
    );
  }

  @override
  void didUpdateWidget(covariant RichBlockField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _reportedValue != widget.value) {
      try {
        final document = _documentFrom(widget.value);
        unawaited(_changes.cancel());
        _controller.document = document;
        _reportedValue = widget.value;
        _changes = _controller.changes.listen(_handleChange);
      } catch (_) {
        // Keep the active editor state if a remote update is malformed.
      }
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_handleFocus)
      ..dispose();
    unawaited(_changes.cancel());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.minHeight.clamp(80, 480).toDouble(),
    child: QuillEditor.basic(
      controller: _controller,
      focusNode: _focusNode,
      config: QuillEditorConfig(
        scrollable: true,
        placeholder: widget.placeholder,
        padding: const EdgeInsets.all(10),
        customStyles: _wordStyles(context),
        // ignore: experimental_member_use
        characterShortcutEvents: standardCharactersShortcutEvents,
        // ignore: experimental_member_use
        spaceShortcutEvents: [
          ...standardSpaceShorcutEvents,
          _asteriskBulletShortcut(),
        ],
      ),
    ),
  );
}
