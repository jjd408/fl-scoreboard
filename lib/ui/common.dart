import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/day.dart';
import 'help.dart';

/// Tells the user something, with an OK button.
Future<void> showInfo(BuildContext context, String title, String message) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );

/// Asks the user a question. Returns true if they pick [yes].
Future<bool> confirm(BuildContext context, String title, String message,
        {String yes = 'OK', String no = 'Cancel', Widget? extra}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(message),
          if (extra != null) ...[const SizedBox(height: 12), extra],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(no)),
        ],
      ),
    ) ??
    false;

/// Shows an error message: what went wrong, and the error's own details.
Future<void> showError(BuildContext context, String message, Object e) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: SelectableText('$message\n\n$e'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );

/// Runs [work]. If it breaks one of the data's rules, tells the user why
/// under [title]; if it fails some other way, shows [failure] and the error.
/// Returns whether it finished.
Future<bool> attempt(BuildContext context, String title, String failure, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } on RuleError catch (e) {
    if (context.mounted) await showInfo(context, title, e.message);
  } catch (e) {
    if (context.mounted) await showError(context, failure, e);
  }
  return false;
}

/// Reads a date typed as YYYY-MM-DD, or tells the user it isn't valid and returns null.
Future<DateTime?> readDate(BuildContext context, TextEditingController field, String title) async {
  final date = parseDay(field.text);
  if (date == null) {
    await showInfo(context, title,
        '"${field.text.trim()}" isn\'t a date. Please use YYYY-MM-DD, such as ${showDay(today())}.');
  }
  return date;
}

/// A text field for a date typed as YYYY-MM-DD, with a button that picks one from a calendar.
class DateField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  const DateField({super.key, required this.controller, this.enabled = true, this.onChanged});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 170,
        child: TextField(
          controller: controller,
          enabled: enabled,
          onChanged: onChanged,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'YYYY-MM-DD',
            suffixIcon: IconButton(
              icon: const Icon(Icons.calendar_today, size: 18),
              tooltip: 'Pick a date',
              onPressed: !enabled
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: parseDay(controller.text) ?? today(),
                        firstDate: DateTime.utc(1850),
                        lastDate: DateTime.utc(2200),
                      );
                      if (picked != null) {
                        controller.text = showDay(DateTime.utc(picked.year, picked.month, picked.day));
                        onChanged?.call(controller.text);
                      }
                    },
            ),
          ),
        ),
      );
}

/// A dialog holding a form: its fields as labeled rows, then OK, Cancel and Help.
class FormDialog extends StatelessWidget {
  final String title;
  final HelpTopic help;
  final List<(String, Widget)> rows;

  /// Anything shown below the rows.
  final List<Widget> below;
  final VoidCallback onOk;

  const FormDialog(
      {super.key, required this.title, required this.help, required this.rows, this.below = const [], required this.onOk});

  @override
  Widget build(BuildContext context) => HelpKey(
        topic: help,
        child: AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  for (final (label, field) in rows)
                    TableRow(children: [
                      Padding(padding: const EdgeInsets.only(right: 12, top: 6, bottom: 6), child: Text(label)),
                      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: field),
                    ]),
                ],
              ),
              ...below,
            ]),
          ),
          actions: [
            helpButton(context, help),
            TextButton(onPressed: onOk, child: const Text('OK')),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ],
        ),
      );
}

/// A dropdown of choices given as (value, label) pairs.
Widget choiceField<T>(List<(T, String)> choices, T value, ValueChanged<T> onChanged,
        {bool enabled = true, double width = 260}) =>
    SizedBox(
      width: width,
      child: DropdownButton<T>(
        isExpanded: true,
        value: choices.any((c) => c.$1 == value) ? value : choices.first.$1,
        items: [for (final (v, label) in choices) DropdownMenuItem(value: v, child: Text(label, overflow: TextOverflow.ellipsis))],
        onChanged: enabled ? (v) => onChanged(v as T) : null,
      ),
    );

/// A number field with buttons to step it up and down within [min] and [max].
class NumberField extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  const NumberField({super.key, required this.value, required this.min, required this.max, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            icon: const Icon(Icons.remove, size: 18),
            onPressed: value > min ? () => onChanged(value - 1) : null,
            visualDensity: VisualDensity.compact),
        SizedBox(width: 32, child: Text('$value', textAlign: TextAlign.center)),
        IconButton(
            icon: const Icon(Icons.add, size: 18),
            onPressed: value < max ? () => onChanged(value + 1) : null,
            visualDensity: VisualDensity.compact),
      ]);
}
