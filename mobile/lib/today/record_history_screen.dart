import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';

class RecordHistoryScreen extends StatefulWidget {
  const RecordHistoryScreen({
    required this.habit,
    required this.ledgerRepository,
    required this.onRecordsChanged,
    super.key,
  });

  final FirstHabit habit;
  final LocalLedgerRepository ledgerRepository;
  final Future<void> Function() onRecordsChanged;

  @override
  State<RecordHistoryScreen> createState() => _RecordHistoryScreenState();
}

class _RecordHistoryScreenState extends State<RecordHistoryScreen> {
  List<LocalActivityRecord> _records = [];
  Set<String> _conflictedRecordIds = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await widget.ledgerRepository.loadHistoryForHabit(
        widget.habit.id,
      );
      final conflicts = await widget.ledgerRepository.loadConflicts();
      if (!mounted) return;
      setState(() {
        _records = records;
        _conflictedRecordIds = conflicts
            .map((conflict) => conflict.recordId)
            .toSet();
        _loading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Record history could not be loaded.';
      });
    }
  }

  Future<void> _editRecord(LocalActivityRecord record) async {
    final quantity = await showDialog<double>(
      context: context,
      builder: (_) => _EditQuantityDialog(
        initialQuantity: record.quantity,
        unit: record.unit,
      ),
    );
    if (quantity == null || quantity == record.quantity) return;

    try {
      final updated = await widget.ledgerRepository.editQuantity(
        recordId: record.id,
        habit: widget.habit,
        quantity: quantity,
      );
      await widget.ledgerRepository.queueEdit(updated);
      await _loadRecords();
      await widget.onRecordsChanged();
    } on LocalLedgerException catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errorMessage(exception))));
    }
  }

  Future<void> _voidRecord(LocalActivityRecord record) async {
    try {
      final updated = await widget.ledgerRepository.voidRecord(record.id);
      await widget.ledgerRepository.queueVoid(updated);
      await _loadRecords();
      await widget.onRecordsChanged();
    } on LocalLedgerException catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errorMessage(exception))));
    }
  }

  String _errorMessage(LocalLedgerException exception) =>
      switch (exception.code) {
        'invalid_quantity' => 'Enter a valid quantity.',
        'invalid_unit' => 'This habit has no valid unit.',
        'record_not_found' => 'The record could not be found.',
        'record_not_active' => 'Voided records cannot be edited.',
        'record_conflicted' =>
          'Resolve the sync conflict before changing this record.',
        _ => 'The record could not be updated.',
      };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.habit.name} · History')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!),
            ),
          )
        : _records.isEmpty
        ? const Center(child: Text('No activity records yet.'))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final record in _records) _buildRecordCard(context, record),
            ],
          ),
  );

  Widget _buildRecordCard(BuildContext context, LocalActivityRecord record) {
    final isVoided = record.status == LocalActivityStatus.voided;
    final hasConflict = _conflictedRecordIds.contains(record.id);
    final amount = _formatQuantity(record.quantity);
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(DateTime.parse(record.localActivityDate));
    final time = _formatInstant(context, record.occurrenceInstant);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: ValueKey('record-${record.id}'),
        title: Text(
          '$amount ${record.unit}',
          style: TextStyle(
            decoration: isVoided ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          '$date · $time · Manual · ${_statusLabel(record)}'
          '${record.isQualifying ? '' : ' · Non-qualifying'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Source'),
            subtitle: const Text('Manual · User-reported'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Status'),
            subtitle: Text(
              '${_statusLabel(record)}'
              '${record.isQualifying ? '' : ' · Non-qualifying'}',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Recorded'),
            subtitle: Text(_formatInstant(context, record.recordedInstant)),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Changes',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final entry in record.modificationHistory)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_historyLabel(entry, record.unit)),
              subtitle: Text(
                '${_formatInstant(context, entry.changeInstant)} · '
                '${entry.actor == record.accountId ? 'You' : 'System'}',
              ),
            ),
          if (hasConflict)
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Sync conflict'),
              subtitle: Text(
                'Resolve this conflict before changing the record.',
              ),
            ),
          if (!isVoided && !hasConflict) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.habit.measurementType !=
                    HabitMeasurementType.booleanValue)
                  OutlinedButton.icon(
                    key: ValueKey('edit-record-${record.id}'),
                    onPressed: () => _editRecord(record),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit quantity'),
                  ),
                FilledButton.tonalIcon(
                  key: ValueKey('void-record-${record.id}'),
                  onPressed: () => _voidRecord(record),
                  icon: const Icon(Icons.remove_circle_outline),
                  label: const Text('Void record'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _statusLabel(LocalActivityRecord record) =>
      record.status == LocalActivityStatus.active ? 'Active' : 'Voided';

  String _historyLabel(LocalModificationEntry entry, String unit) {
    final resulting = '${_formatQuantity(entry.resultingValue)} $unit';
    final statusChange =
        entry.previousStatus != null &&
            entry.resultingStatus != null &&
            entry.previousStatus != entry.resultingStatus
        ? ' · ${_statusName(entry.previousStatus!)} → '
              '${_statusName(entry.resultingStatus!)}'
        : '';
    return switch (entry.changeType) {
      'CREATED' => 'Created · $resulting',
      'EDITED' =>
        'Edited · ${_formatQuantity(entry.previousValue ?? 0)} $unit → $resulting',
      'VOIDED' => 'Voided$statusChange',
      'RESTORED' =>
        'Restored · ${_formatQuantity(entry.previousValue ?? 0)} $unit → $resulting',
      _ => entry.changeType,
    };
  }

  String _statusName(String value) => switch (value) {
    'ACTIVE' => 'Active',
    'VOIDED' => 'Voided',
    _ => value,
  };

  String _formatInstant(BuildContext context, String value) {
    final instant = DateTime.parse(value).toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(instant);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(instant));
    return '$date · $time';
  }

  String _formatQuantity(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();
}

class _EditQuantityDialog extends StatefulWidget {
  const _EditQuantityDialog({
    required this.initialQuantity,
    required this.unit,
  });

  final double initialQuantity;
  final String unit;

  @override
  State<_EditQuantityDialog> createState() => _EditQuantityDialogState();
}

class _EditQuantityDialogState extends State<_EditQuantityDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialQuantity == widget.initialQuantity.roundToDouble()
          ? widget.initialQuantity.toInt().toString()
          : widget.initialQuantity.toString(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final quantity = double.tryParse(_controller.text.trim());
    if (quantity == null ||
        quantity.isNaN ||
        quantity.isInfinite ||
        quantity < 0) {
      setState(() => _error = 'Enter a valid quantity.');
      return;
    }
    Navigator.of(context).pop(quantity);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit record'),
    content: TextField(
      key: const ValueKey('record-quantity-input'),
      controller: _controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Quantity (${widget.unit})',
        errorText: _error,
      ),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('save-record-edit'),
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );
}
