import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';

class QuantityLogSheet extends StatefulWidget {
  const QuantityLogSheet({
    required this.habit,
    required this.timeZoneId,
    required this.onSave,
    super.key,
  });

  final FirstHabit habit;
  final String timeZoneId;
  final Future<void> Function(
    FirstHabit habit,
    double quantity,
    DateTime activityDate,
  )
  onSave;

  @override
  State<QuantityLogSheet> createState() => _QuantityLogSheetState();
}

class _QuantityLogSheetState extends State<QuantityLogSheet> {
  final _customController = TextEditingController();
  late DateTime _activityDate;
  String? _message;

  @override
  void initState() {
    super.initState();
    _activityDate = LedgerTimeZone.today(widget.timeZoneId);
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final today = LedgerTimeZone.today(widget.timeZoneId);
    final selected = await showDatePicker(
      context: context,
      initialDate: _activityDate,
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (selected != null && mounted) {
      setState(() {
        _activityDate = selected;
        _message = null;
      });
    }
  }

  Future<void> _savePreset(double quantity) async {
    await widget.onSave(widget.habit, quantity, _activityDate);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _saveCustom() async {
    final quantity = double.tryParse(_customController.text.trim());
    if (quantity == null ||
        quantity.isNaN ||
        quantity.isInfinite ||
        quantity <= 0) {
      setState(() => _message = 'Enter a quantity greater than zero.');
      return;
    }
    if (_activityDate.isAfter(LedgerTimeZone.today(widget.timeZoneId))) {
      setState(() => _message = 'The activity date cannot be in the future.');
      return;
    }
    await widget.onSave(widget.habit, quantity, _activityDate);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final durationWarning =
        widget.habit.measurementType == HabitMeasurementType.duration &&
        (double.tryParse(_customController.text) ?? 0) > 24;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 20,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Log ${widget.habit.name}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              Text('Presets', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final quantity in const [1.0, 5.0, 10.0])
                    ActionChip(
                      label: Text(
                        '$quantity ${widget.habit.unit}'.replaceAll('.0 ', ' '),
                      ),
                      onPressed: () => _savePreset(quantity),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('quantity-custom-value'),
                controller: _customController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Custom quantity (${widget.habit.unit})',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (durationWarning)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('This duration is over 24 hours in one day.'),
                ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _chooseDate,
                child: Text(
                  'Date: ${_activityDate.year.toString().padLeft(4, '0')}-'
                  '${_activityDate.month.toString().padLeft(2, '0')}-'
                  '${_activityDate.day.toString().padLeft(2, '0')}',
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('quantity-save'),
                onPressed: _saveCustom,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
