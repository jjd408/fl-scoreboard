import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../platform/open_db.dart';
import 'common.dart';
import 'help.dart';

/// Shows where the data is kept in the web version, with buttons to export
/// it to a file and import one.
Future<void> showData(BuildContext context, ScoreDb db) =>
    showDialog<void>(context: context, builder: (context) => _DataDialog(db));

String _counts(DataSummary s) => '${_n(s.games, 'game')}, ${_n(s.teams, 'team')} and ${_n(s.players, 'player')}';
String _n(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

class _DataDialog extends StatefulWidget {
  final ScoreDb db;
  const _DataDialog(this.db);

  @override
  State<_DataDialog> createState() => _DataDialogState();
}

class _DataDialogState extends State<_DataDialog> {
  bool? _kept;
  DataSummary? _summary;

  @override
  void initState() {
    super.initState();
    keepData().then((kept) => mounted ? setState(() => _kept = kept) : null);
    widget.db.summary().then((s) => mounted ? setState(() => _summary = s) : null);
  }

  Future<void> _export() => attempt(context, 'Export', 'Could not export the data.', exportData);

  Future<void> _import() async {
    final bytes = await pickDataFile();
    if (bytes == null || !mounted) return;
    DataSummary? incoming;
    final checked = await attempt(context, 'Import', 'Could not read that file.', () async {
      incoming = await checkImport(bytes);
    });
    if (!checked || !mounted) return;
    final here = _summary ?? await widget.db.summary();
    final empty = here.games == 0 && here.teams == 0 && here.players == 0;
    if (!mounted) return;
    final ok = await confirm(
      context,
      'Replace the data here?',
      'The file has ${_counts(incoming!)}.\n\n'
          '${empty ? 'There is nothing here yet.' : 'The ${_counts(here)} here now will be replaced. Export them '
                    'first if you want to keep them.'}',
      yes: 'Replace',
    );
    if (!ok || !mounted) return;
    await attempt(context, 'Import', 'Could not import the data.', () => replaceData(widget.db));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kept = _kept;
    return HelpKey(
      topic: HelpTopic.data,
      child: AlertDialog(
        title: const Text('Your data'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Scorecard keeps your teams, players and games in this browser, on this device only. '
                'Nothing is sent anywhere.',
              ),
              const SizedBox(height: 12),
              if (_summary case final s?) Text('Here now: ${_counts(s)}.', style: theme.textTheme.titleSmall),
              const SizedBox(height: 12),
              if (kept != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      kept ? Icons.check_circle_outline : Icons.warning_amber,
                      size: 20,
                      color: kept ? Colors.green.shade700 : Colors.orange.shade800,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        kept
                            ? "This browser will keep it until you clear this site's data."
                            : 'This browser may clear it to free up space, or after a while without a visit. '
                                  'Export a copy now and then.',
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              const Text(
                'Export saves it all as one file: your backup, and the way to move it to another browser '
                'or computer, or to the desktop app. Import replaces the data here with such a file, or with the '
                'scorecard.db file of the Java or desktop app.',
              ),
            ],
          ),
        ),
        actions: [
          helpButton(context, HelpTopic.data),
          TextButton.icon(onPressed: _export, icon: const Icon(Icons.download, size: 18), label: const Text('Export')),
          TextButton.icon(onPressed: _import, icon: const Icon(Icons.upload, size: 18), label: const Text('Import')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }
}
