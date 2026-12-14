import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'help.dart';

/// A button a list adds below its New, Delete, Edit and Close buttons.
class ListAction<T> {
  final String label;

  /// Whether it's only enabled while a row is selected.
  final bool needsSelection;

  /// Runs it, on the selected row's item (null if none). Returns the id of a
  /// row to select afterwards, or null.
  final Future<int?> Function(BuildContext context, T? item) run;

  const ListAction(this.label, this.run, {this.needsSelection = false});
}

/// A dialog listing one kind of data object in a table, with New, Delete,
/// Edit and Close buttons down the right side. Double-clicking a row edits it,
/// and clicking a column heading sorts by that column.
class ListDialog<T> extends StatefulWidget {
  final String title;
  final HelpTopic help;
  final List<String> columns;

  /// How much of the table's width each column gets, relative to the others.
  final List<int> flex;
  final Size size;
  final Future<List<T>> Function() load;

  /// What each column shows for an item. Numbers and dates sort as such.
  final List<Object?> Function(T item) cells;
  final int Function(T item) idOf;

  /// Makes a new item; returns its id, to select it, or null if none was made.
  final Future<int?> Function(BuildContext context) onNew;
  final Future<void> Function(BuildContext context, T item) onEdit;
  final Future<void> Function(BuildContext context, T item) onDelete;
  final List<ListAction<T>> actions;

  const ListDialog({
    super.key,
    required this.title,
    required this.help,
    required this.columns,
    required this.flex,
    required this.load,
    required this.cells,
    required this.idOf,
    required this.onNew,
    required this.onEdit,
    required this.onDelete,
    this.actions = const [],
    this.size = const Size(560, 400),
  });

  @override
  State<ListDialog<T>> createState() => _ListDialogState<T>();
}

class _ListDialogState<T> extends State<ListDialog<T>> {
  List<T> _items = [];
  int? _selectedId;
  int? _sortColumn;
  bool _ascending = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  T? get _selected {
    for (final item in _items) {
      if (widget.idOf(item) == _selectedId) return item;
    }
    return null;
  }

  /// Reloads the rows, keeping the selection if possible, or selecting [select].
  Future<void> _reload([int? select]) async {
    try {
      final items = await widget.load();
      if (!mounted) return;
      setState(() {
        _items = items;
        if (select != null) _selectedId = select;
        _sort();
      });
    } catch (e) {
      if (mounted) await showError(context, 'Could not load ${widget.title.toLowerCase()}.', e);
    }
  }

  void _sort() {
    final c = _sortColumn;
    if (c == null) return;
    int compare(Object? a, Object? b) {
      if (a == null || a == '') return b == null || b == '' ? 0 : 1;
      if (b == null || b == '') return -1;
      if (a is num && b is num) return a.compareTo(b);
      if (a is DateTime && b is DateTime) return a.compareTo(b);
      return _show(a).toLowerCase().compareTo(_show(b).toLowerCase());
    }

    _items.sort((x, y) {
      final r = compare(widget.cells(x)[c], widget.cells(y)[c]);
      return _ascending ? r : -r;
    });
  }

  static String _show(Object? v) => switch (v) {
        null => '',
        DateTime d => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}',
        _ => '$v',
      };

  /// Runs one of the buttons' work, one at a time, then reloads.
  Future<void> _run(Future<int?> Function() work) async {
    if (_busy) return;
    _busy = true;
    try {
      final select = await work();
      if (mounted) await _reload(select);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final theme = Theme.of(context);
    Widget button(String label, VoidCallback? onPressed) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: OutlinedButton(onPressed: onPressed, child: Text(label)),
        );
    return HelpKey(
      topic: widget.help,
      child: Dialog(
        child: SizedBox(
          width: widget.size.width,
          height: widget.size.height,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(border: Border.all(color: theme.dividerColor)),
                      child: Column(children: [
                        _header(theme),
                        Expanded(
                          child: ListView.builder(
                            itemCount: _items.length,
                            itemBuilder: (context, i) => _row(theme, _items[i]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IntrinsicWidth(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      button('New', () => _run(() => widget.onNew(context))),
                      button(
                          'Delete',
                          selected == null
                              ? null
                              : () => _run(() async {
                                    await widget.onDelete(context, selected);
                                    return null;
                                  })),
                      button('Edit', selected == null ? null : () => _edit(selected)),
                      button('Close', () => Navigator.pop(context)),
                      for (final a in widget.actions)
                        button(a.label,
                            a.needsSelection && selected == null ? null : () => _run(() => a.run(context, selected))),
                      const Spacer(),
                      helpButton(context, widget.help),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _edit(T item) => _run(() async {
        await widget.onEdit(context, item);
        return null;
      });

  Widget _header(ThemeData theme) => Container(
        color: theme.colorScheme.surfaceContainerHigh,
        child: Row(children: [
          for (var c = 0; c < widget.columns.length; c++)
            Expanded(
              flex: widget.flex[c],
              child: InkWell(
                onTap: () => setState(() {
                  _ascending = _sortColumn == c ? !_ascending : true;
                  _sortColumn = c;
                  _sort();
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(children: [
                    Flexible(
                        child: Text(widget.columns[c],
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
                    if (_sortColumn == c) Icon(_ascending ? Icons.arrow_drop_up : Icons.arrow_drop_down, size: 16),
                  ]),
                ),
              ),
            ),
        ]),
      );

  Widget _row(ThemeData theme, T item) {
    final id = widget.idOf(item);
    final cells = widget.cells(item);
    return Material(
      color: id == _selectedId ? theme.colorScheme.primaryContainer : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedId = id),
        onDoubleTap: () {
          setState(() => _selectedId = id);
          _edit(item);
        },
        child: Row(children: [
          for (var c = 0; c < cells.length; c++)
            Expanded(
              flex: widget.flex[c],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                child: Text(_show(cells[c]),
                    overflow: TextOverflow.ellipsis, textAlign: cells[c] is num ? TextAlign.end : TextAlign.start),
              ),
            ),
        ]),
      ),
    );
  }
}
