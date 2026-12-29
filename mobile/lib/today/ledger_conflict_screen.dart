import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';

class LedgerConflictScreen extends StatefulWidget {
  const LedgerConflictScreen({
    required this.ledgerRepository,
    required this.onResolutionQueued,
    required this.onRetrySync,
    super.key,
  });

  final LocalLedgerRepository ledgerRepository;
  final Future<void> Function() onResolutionQueued;
  final Future<void> Function() onRetrySync;

  @override
  State<LedgerConflictScreen> createState() => _LedgerConflictScreenState();
}

class _LedgerConflictScreenState extends State<LedgerConflictScreen> {
  List<LocalLedgerConflict> _conflicts = [];
  bool _loading = true;
  String? _error;
  String? _resolvingConflictId;

  @override
  void initState() {
    super.initState();
    _loadConflicts();
  }

  Future<void> _loadConflicts() async {
    try {
      final conflicts = await widget.ledgerRepository.loadConflicts();
      if (!mounted) return;
      setState(() {
        _conflicts = conflicts;
        _loading = false;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Conflicts could not be loaded.';
      });
    }
  }

  Future<void> _resolve(LocalLedgerConflict conflict, bool keepLocal) async {
    setState(() => _resolvingConflictId = conflict.id);
    try {
      await widget.ledgerRepository.queueConflictResolution(
        conflictId: conflict.id,
        keepLocal: keepLocal,
      );
      await widget.onResolutionQueued();
      await _loadConflicts();
    } on LocalLedgerException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The resolution could not be saved.')),
      );
    } finally {
      if (mounted) setState(() => _resolvingConflictId = null);
    }
  }

  Map<String, dynamic> _displayedSnapshot(
    LocalLedgerConflict conflict,
    bool local,
  ) => local ? conflict.localRecord : conflict.remoteRecord;

  String _summary(Map<String, dynamic> record) {
    final quantity = (record['quantity'] as num).toDouble();
    final amount = quantity == quantity.roundToDouble()
        ? quantity.toInt().toString()
        : quantity.toString();
    final status = record['status'] == 'VOIDED' ? 'Voided' : 'Active';
    return '$amount ${record['unit']} · $status';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sync conflicts')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : _conflicts.isEmpty
        ? const Center(child: Text('No unresolved conflicts.'))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'The same record changed on more than one device. Choose which version to keep; neither was silently discarded.',
              ),
              const SizedBox(height: 12),
              for (final conflict in _conflicts)
                _buildConflict(context, conflict),
            ],
          ),
  );

  Widget _buildConflict(BuildContext context, LocalLedgerConflict conflict) {
    final busy = _resolvingConflictId == conflict.id;
    return Card(
      key: ValueKey('ledger-conflict-${conflict.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Record ${conflict.recordId}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'This device: ${_summary(_displayedSnapshot(conflict, true))}',
            ),
            Text('Server: ${_summary(_displayedSnapshot(conflict, false))}'),
            const SizedBox(height: 12),
            if (conflict.resolving)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Resolution is waiting to sync.'),
                  OutlinedButton(
                    onPressed: busy ? null : widget.onRetrySync,
                    child: const Text('Retry sync'),
                  ),
                ],
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: busy ? null : () => _resolve(conflict, true),
                    child: const Text('Keep this device'),
                  ),
                  FilledButton.tonal(
                    onPressed: busy ? null : () => _resolve(conflict, false),
                    child: const Text('Use server version'),
                  ),
                ],
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
