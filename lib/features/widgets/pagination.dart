import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Numbered pagination with lazy menus for pages hidden behind an ellipsis.
class Pagination extends StatefulWidget {
  const Pagination({
    super.key,
    required this.page,
    required this.totalPages,
    required this.onPageChanged,
    this.showPageJump = true,
    this.loading = false,
    this.hasNext = true,
    this.nextError = false,
    this.pageSize,
    this.pageSizes = const [],
    this.onPageSizeChanged,
  }) : assert(totalPages > 0),
       assert(page > 0 && page <= totalPages);

  final int page;
  final int totalPages;
  final ValueChanged<int> onPageChanged;

  /// Whether to show the direct page-number input.
  final bool showPageJump;
  final bool loading;
  final bool hasNext;
  final bool nextError;
  final int? pageSize;
  final List<int> pageSizes;
  final ValueChanged<int>? onPageSizeChanged;

  @override
  State<Pagination> createState() => _PaginationState();
}

class _PaginationState extends State<Pagination> {
  late final TextEditingController _input;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: '${widget.page}');
  }

  @override
  void didUpdateWidget(covariant Pagination oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page && !_focus.hasFocus) {
      _input.text = '${widget.page}';
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final page = int.tryParse(value);
    if (page != null &&
        page >= 1 &&
        page <= widget.totalPages &&
        !widget.loading) {
      widget.onPageChanged(page);
    } else {
      _input.text = '${widget.page}';
    }
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pages = <int>{1, widget.totalPages};
    for (var page = widget.page - 2; page <= widget.page + 2; page++) {
      if (page > 1 && page < widget.totalPages) pages.add(page);
    }
    final sorted = pages.toList()..sort();
    Widget button(int page) {
      final selected = page == widget.page;
      return SizedBox(
        width: 44,
        height: 40,
        child: Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: widget.loading || selected
                ? null
                : () => widget.onPageChanged(page),
            child: Container(
              width: 34,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: selected ? Border.all(color: scheme.primary) : null,
                borderRadius: BorderRadius.circular(4),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$page',
                  style: TextStyle(
                    color: selected ? scheme.primary : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.showPageJump) ...[
              const Text('跳至'),
              const SizedBox(width: 8),
              SizedBox(
                width: 54,
                height: 32,
                child: ListenableBuilder(
                  listenable: _focus,
                  builder: (context, _) => DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _focus.hasFocus
                            ? scheme.primary
                            : scheme.outline,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Center(
                        child: Transform.translate(
                          offset: const Offset(0, -1.5),
                          child: EditableText(
                            controller: _input,
                            focusNode: _focus,
                            readOnly: widget.loading,
                            style: DefaultTextStyle.of(context).style
                                .copyWith(color: scheme.onSurface),
                            cursorColor: scheme.primary,
                            backgroundCursorColor: scheme.onSurface,
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textInputAction: TextInputAction.go,
                            onSubmitted: _submit,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            _arrow(
              Icons.chevron_left_rounded,
              '上一页',
              !widget.loading && widget.page > 1
                  ? () => widget.onPageChanged(widget.page - 1)
                  : null,
            ),
            for (var i = 0; i < sorted.length; i++) ...[
              if (i > 0 && sorted[i] - sorted[i - 1] > 1)
                _PageGap(
                  first: sorted[i - 1] + 1,
                  last: sorted[i] - 1,
                  enabled: !widget.loading,
                  onSelected: widget.onPageChanged,
                ),
              button(sorted[i]),
            ],
            _arrow(
              widget.nextError
                  ? Icons.refresh_rounded
                  : Icons.chevron_right_rounded,
              widget.nextError ? '重试' : '下一页',
              !widget.loading &&
                      widget.page < widget.totalPages &&
                      widget.hasNext
                  ? () => widget.onPageChanged(widget.page + 1)
                  : null,
              loading: widget.loading,
            ),
            if (widget.pageSize != null &&
                widget.onPageSizeChanged != null &&
                widget.pageSizes.contains(widget.pageSize)) ...[
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: widget.pageSize,
                items: [
                  for (final size in widget.pageSizes)
                    DropdownMenuItem(value: size, child: Text('$size / 页')),
                ],
                onChanged: widget.loading
                    ? null
                    : (value) {
                        if (value != null) widget.onPageSizeChanged!(value);
                      },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _arrow(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed, {
    bool loading = false,
  }) => SizedBox(
    width: 40,
    height: 40,
    child: IconButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      icon: loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: '正在加载分页',
              ),
            )
          : Icon(icon, size: 20),
    ),
  );
}

class _PageGap extends StatefulWidget {
  const _PageGap({
    required this.first,
    required this.last,
    required this.enabled,
    required this.onSelected,
  });
  final int first;
  final int last;
  final bool enabled;
  final ValueChanged<int> onSelected;
  @override
  State<_PageGap> createState() => _PageGapState();
}

class _PageGapState extends State<_PageGap> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _overlay;
  Timer? _closeTimer;

  @override
  void didUpdateWidget(covariant _PageGap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled ||
        widget.first != oldWidget.first ||
        widget.last != oldWidget.last) {
      _close();
    }
  }

  void _close() {
    _closeTimer?.cancel();
    _overlay?.remove();
    _overlay?.dispose();
    _overlay = null;
  }

  void _scheduleClose() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 250), _close);
  }

  void _open() {
    _closeTimer?.cancel();
    if (!widget.enabled || _overlay != null) return;
    final box = context.findRenderObject()! as RenderBox;
    final screen = MediaQuery.sizeOf(context);
    final position = box.localToGlobal(Offset.zero);
    final height = (widget.last - widget.first + 1) * 40.0;
    final menuHeight = height.clamp(40.0, 240.0);
    final above =
        position.dy + box.size.height + menuHeight > screen.height &&
        position.dy >= menuHeight;
    _overlay = OverlayEntry(
      builder: (context) => Positioned.fill(
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          offset: Offset(0, above ? -menuHeight : box.size.height),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 100,
              height: menuHeight,
              child: MouseRegion(
                onEnter: (_) => _closeTimer?.cancel(),
                onExit: (_) => _scheduleClose(),
                child: Material(
                  elevation: 6,
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(6),
                  clipBehavior: Clip.antiAlias,
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemExtent: 40,
                    itemCount: widget.last - widget.first + 1,
                    itemBuilder: (context, index) {
                      final page = widget.first + index;
                      return InkWell(
                        onTap: () {
                          _close();
                          widget.onSelected(page);
                        },
                        child: Center(child: Text('$page')),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_overlay!);
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: MouseRegion(
      onEnter: (_) => _open(),
      onExit: (_) => _scheduleClose(),
      child: SizedBox(
        width: 44,
        height: 40,
        child: TextButton(
          onPressed: widget.enabled ? _open : null,
          child: const Text('…'),
        ),
      ),
    ),
  );
}
