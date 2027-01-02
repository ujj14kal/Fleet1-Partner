import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/fleet.dart';
import '../../core/models/truck_types.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/pick_one.dart';
import 'truck_type_screen.dart';

/// Adds a truck, or changes and deactivates [truck].
class TruckScreen extends StatefulWidget {
  final Truck? truck;
  const TruckScreen({super.key, this.truck});

  @override
  State<TruckScreen> createState() => _TruckScreenState();
}

class _TruckScreenState extends State<TruckScreen> {
  late final _app = AppScope.of(context);
  final _save = SendAction();
  final _setActive = SendAction();
  late final _number = TextEditingController(text: widget.truck?.number);
  late final _gross = TextEditingController(
    text: widget.truck?.grossKg?.toString(),
  );
  late final _unladen = TextEditingController(
    text: widget.truck?.unladenKg?.toString(),
  );
  late int? _axles = widget.truck?.axles;
  late PickedType? _type = switch (widget.truck) {
    Truck(:final type, :final typeOther) when type.isNotEmpty => (
      type: type,
      other: typeOther,
    ),
    _ => null,
  };
  final _noType = TextEditingController();
  final _axlesText = TextEditingController();
  String? _error;

  /// The refusal is about weight, so the link to the rule is shown with it.
  bool _tooHeavy = false;

  @override
  void initState() {
    super.initState();
    _showPicked();
  }

  @override
  void dispose() {
    _noType.dispose();
    _axlesText.dispose();
    _save.dispose();
    _setActive.dispose();
    _number.dispose();
    _gross.dispose();
    _unladen.dispose();
    super.dispose();
  }

  Future<void> _send(String done, Future<Truck?> Function() action) async {
    setState(() {
      _error = null;
      _tooHeavy = false;
    });
    try {
      final truck = await action();
      if (truck == null) return;
      _app.fleetVersion.value++;
      if (!mounted) return;
      showMessage(context, '${truck.number} $done');
      Navigator.pop(context);
    } on PartnerException catch (e) {
      if (e.code == ErrorCode.invalidStatus) _app.fleetVersion.value++;
      if (mounted) _fail(e.message, tooHeavy: e.code == ErrorCode.overWeight);
    }
  }

  void _submit() {
    final number = _number.text.trim().toUpperCase();
    final axles = _axles;
    final gross = int.tryParse(_gross.text) ?? 0;
    final unladen = int.tryParse(_unladen.text) ?? 0;
    final type = _type?.type, other = _type?.other;
    if (number.isEmpty) return _fail('Enter the truck number.');
    if (type == null) return _fail('Choose the truck type.');
    if (axles == null) return _fail('Choose the number of axles.');
    if (gross <= 0) return _fail('Enter the total weight from the RC.');
    if (unladen <= 0) return _fail('Enter the empty weight from the RC.');
    if (gross <= unladen) {
      return _fail('The total weight must be more than the empty weight.');
    }
    final old = widget.truck;
    // FLEET1 staff may have allowed a higher figure for this truck already.
    final unchanged =
        old != null &&
        (old.type, old.axles, old.grossKg) == (type, axles, gross);
    final tooMuch = grossWeightProblem(type, axles, gross);
    if (tooMuch != null && !unchanged) return _fail(tooMuch, tooHeavy: true);
    _send(
      'saved',
      () => _save.run(
        '$number|$type|$other|$axles|$gross|$unladen',
        (key) => _app.repository.saveTruck(
          id: widget.truck?.id,
          number: number,
          type: type,
          typeOther: other,
          axles: axles,
          grossKg: gross,
          unladenKg: unladen,
          key: key,
        ),
      ),
    );
  }

  void _fail(String text, {bool tooHeavy = false}) => setState(() {
    _error = text;
    _tooHeavy = tooHeavy;
  });

  Future<void> _toggle(Truck truck) async {
    final active = !truck.isActive;
    if (!active &&
        !await confirm(
          context,
          title: 'Stop using ${truck.number}?',
          text:
              'It can no longer be chosen for shipments. You can bring it '
              'back later.',
          action: 'Deactivate',
          danger: true,
        )) {
      return;
    }
    await _send(
      active ? 'is in use again' : 'deactivated',
      () => _setActive.run(
        '$active',
        (key) => _app.repository.setTruckActive(
          truckId: truck.id,
          active: active,
          key: key,
        ),
      ),
    );
  }

  Future<void> _pickType() async {
    final picked = await pickTruckType(context, _type);
    if (picked == null || !mounted) return;
    setState(() {
      _type = picked;
      final type = truckTypeOf(picked.type);
      // Known by its tyres, so its axles are known too.
      if (type?.wheels != null) _axles = type!.axles;
      if (!axleLimits(picked.type).containsKey(_axles)) _axles = null;
      _showPicked();
    });
  }

  Future<void> _pickAxles() async {
    // 2 axles is no choice for a trailer.
    final limits = axleLimits(_type?.type ?? '');
    final axles = await pickOne(
      context,
      title: 'Number of axles',
      items: [...limits.keys],
      name: (n) => '$n axles',
      sub: (n) => 'Up to ${kg(limits[n]!)} total',
      selected: _axles,
    );
    if (axles == null || !mounted) return;
    setState(() {
      _axles = axles;
      _showPicked();
    });
  }

  void _showPicked() {
    _axlesText.text = _axles == null ? '' : '$_axles axles';
  }

  Widget _weightField(TextEditingController controller, String label) =>
      F1Field(
        label: label,
        controller: controller,
        unit: 'kg',
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(5),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final truck = widget.truck;
    return PartnerPage(
      title: truck == null ? 'Add truck' : 'Edit truck',
      body: ListenableBuilder(
        listenable: Listenable.merge([_save, _setActive]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(F1Space.gutter),
          children: [
            F1Field(
              label: 'Truck number',
              placeholder: 'HR 55 AB 1234',
              controller: _number,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
            ),
            const SizedBox(height: 16),
            if (_type case final type?) ...[
              Text('Truck type', style: F1Text.label),
              const SizedBox(height: 8),
              TruckTypeCard(
                type,
                selected: false,
                onTap: _pickType,
                trailing: const F1Icon(
                  F1Icons.chevron,
                  size: 18,
                  color: F1Colors.ink3,
                ),
              ),
            ] else
              PickField(
                label: 'Truck type',
                placeholder: 'Choose the type',
                controller: _noType,
                onTap: _pickType,
              ),
            const SizedBox(height: 16),
            PickField(
              label: 'Number of axles',
              placeholder: 'Choose the axles',
              controller: _axlesText,
              onTap: _pickAxles,
            ),
            const SizedBox(height: 16),
            _weightField(_gross, 'Total weight on the RC (kg)'),
            const SizedBox(height: 16),
            _weightField(_unladen, 'Empty weight on the RC (kg)'),
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: Listenable.merge([_gross, _unladen]),
              builder: (context, _) {
                final load =
                    (int.tryParse(_gross.text) ?? 0) -
                    (int.tryParse(_unladen.text) ?? 0);
                return Notice(
                  load > 0 && _unladen.text.isNotEmpty
                      ? 'This truck can legally carry ${kg(load)}.'
                      : 'The RC calls these gross (laden) and unladen weight. '
                            'The difference is what the truck may carry.',
                  actionLabel: weightRuleLabel,
                  onAction: () => openWeightRule(context),
                );
              },
            ),
            const SizedBox(height: 12),
            Notice(
              truck?.hasGps == true
                  ? 'A GPS device is fitted. FLEET1 staff manage it.'
                  : 'FLEET1 staff connect the GPS device. Contact them once it '
                        'is fitted.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Notice(
                _error!,
                kind: NoticeKind.error,
                actionLabel: _tooHeavy ? weightRuleLabel : null,
                onAction: _tooHeavy ? () => openWeightRule(context) : null,
              ),
            ],
            const SizedBox(height: 20),
            F1Button(
              truck == null ? 'Add truck' : 'Save changes',
              loading: _save.sending,
              onPressed: _setActive.sending ? null : _submit,
            ),
            if (truck != null) ...[
              const SizedBox(height: 12),
              F1Button(
                truck.isActive ? 'Deactivate truck' : 'Use again',
                kind: truck.isActive ? F1ButtonKind.danger : F1ButtonKind.ghost,
                onPressed:
                    _save.sending ||
                        _setActive.sending ||
                        (truck.isActive && truck.activeTrips > 0)
                    ? null
                    : () => _toggle(truck),
              ),
              if (truck.isActive && truck.activeTrips > 0) ...[
                const SizedBox(height: 12),
                Notice(
                  'It has ${truck.activeTrips} unfinished '
                  'shipment${truck.activeTrips == 1 ? '' : 's'}, so it cannot '
                  'be deactivated yet.',
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
