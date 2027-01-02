import 'package:flutter/material.dart';

import '../../core/models/truck_types.dart';
import '../../core/models/weight_limits.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'truck_picture.dart';

/// A type from the list, or "Other" with what the transporter typed.
typedef PickedType = ({String type, String? other});

/// Opens the whole list. Null when the transporter goes back.
Future<PickedType?> pickTruckType(BuildContext context, PickedType? now) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<PickedType>(builder: (_) => TruckTypeScreen(now: now)),
    );

/// Every truck type with its picture, length and most weight.
class TruckTypeScreen extends StatefulWidget {
  /// Chosen already: shown first, and marked.
  final PickedType? now;
  const TruckTypeScreen({super.key, this.now});

  @override
  State<TruckTypeScreen> createState() => _TruckTypeScreenState();
}

class _TruckTypeScreenState extends State<TruckTypeScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  TruckKind? _kind;
  late List<Object> _rows = _build();

  @override
  void initState() {
    super.initState();
    _search.addListener(_changed);
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _last = '';
  void _changed() {
    if (_search.text == _last) return;
    _last = _search.text;
    // A search looks through every kind, so nothing is hidden by a filter.
    if (_last.trim().isNotEmpty) _kind = null;
    _show();
  }

  void _show() {
    setState(() => _rows = _build());
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// A [String] is a heading, a [PickedType] one truck, null-safe and flat, so
  /// that only the rows on the screen are built.
  List<Object> _build() {
    final text = _search.text.trim();
    final found = findTruckTypes(text, kind: _kind);
    final now = widget.now;
    final rows = <Object>[];
    if (text.isEmpty && _kind == null) {
      if (now != null) rows.addAll(['Chosen now', now]);
      rows.add(const _About());
    }
    if (found.isEmpty) rows.add(const _Nothing());
    TruckKind? kind;
    for (final t in found) {
      if (t.kind != kind) rows.add((kind = t.kind).label);
      rows.add((type: t.id, other: null));
    }
    return rows..addAll(['Not in the list?', const _Other()]);
  }

  void _pick(PickedType type) => Navigator.pop(context, type);

  Future<void> _other() async {
    final now = widget.now;
    final picked = await showF1Sheet<PickedType>(
      context,
      title: 'Other truck',
      builder: (_) => _OtherForm(
        // What was searched for and not found is most likely its name.
        text: isOtherType(now?.type)
            ? now!.other ?? ''
            : _rows.any((r) => r is _Nothing)
            ? _search.text.trim()
            : '',
        trailer: now?.type == otherTrailer,
      ),
    );
    if (picked != null && mounted) _pick(picked);
  }

  Widget _row(BuildContext context, Object row) => switch (row) {
    String() => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: F1ListHead(row),
    ),
    PickedType() => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TruckTypeCard(
        row,
        selected: row == widget.now,
        onTap: () => isOtherType(row.type) ? _other() : _pick(row),
      ),
    ),
    _About() => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        '“Goods” is what goes on the truck. “Total” is the truck and its '
        'goods together. What your own truck may carry always comes from '
        'its RC.',
        style: F1Text.sub,
      ),
    ),
    _Nothing() => const Padding(
      padding: EdgeInsets.only(top: 8, bottom: 12),
      child: F1Empty(
        icon: F1Icons.fullTruck,
        title: 'No such truck in the list',
        body: 'Try the length, the wheels or the name. Or choose Other below.',
      ),
    ),
    _ => TruckTypeCard(
      (type: otherTruck, other: 'Other'),
      note: 'Write the kind of truck yourself',
      selected: false,
      onTap: _other,
    ),
  };

  @override
  Widget build(BuildContext context) => PartnerPage(
    title: 'Truck type',
    header: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
          child: F1Search(
            placeholder: 'Length, wheels or name',
            controller: _search,
            trailing: ListenableBuilder(
              listenable: _search,
              builder: (_, _) => _search.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const F1Icon(F1Icons.close, color: F1Colors.ink2),
                      onPressed: _search.clear,
                    ),
            ),
          ),
        ),
        F1Chips<TruckKind?>(
          chips: [
            (value: null, label: 'All', count: null),
            for (final k in TruckKind.values)
              (value: k, label: k.label, count: null),
          ],
          selected: _kind,
          onSelected: (kind) {
            _kind = kind;
            if (_search.text.isEmpty) return _show();
            _last = '';
            _search.clear();
            _show();
          },
        ),
      ],
    ),
    body: ListView.builder(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        F1Space.gutter,
        12,
        F1Space.gutter,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: _rows.length,
      itemBuilder: (context, i) => _row(context, _rows[i]),
    ),
  );
}

class _About {
  const _About();
}

class _Nothing {
  const _Nothing();
}

class _Other {
  const _Other();
}

/// One type: picture, name, length, and the most weight with what it means.
class TruckTypeCard extends StatelessWidget {
  final PickedType picked;
  final bool selected;

  /// In place of the weight.
  final String? note;

  /// At the right edge, when it is not a choice in the list.
  final Widget? trailing;
  final VoidCallback onTap;
  const TruckTypeCard(
    this.picked, {
    super.key,
    required this.selected,
    required this.onTap,
    this.note,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final type = truckTypeOf(picked.type);
    final (figure, meaning) = _weight(type);
    final size = [
      ?type?.length,
      if (type?.wheels != null) '${type!.wheels} tyres',
    ].join(' · ');
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: AppCard(
          selected: selected,
          onTap: onTap,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            spacing: 12,
            children: [
              TruckPicture(picked.type, width: large ? 72 : 108),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type?.name ?? truckTypeLabel(picked.type, picked.other),
                      style: F1Text.rowName,
                    ),
                    if (size.isNotEmpty) Text(size, style: F1Text.sub),
                    const SizedBox(height: 4),
                    if (note == null) ...[
                      Text(
                        figure,
                        style: F1Text.label.copyWith(color: F1Colors.navy),
                      ),
                      Text(meaning, style: F1Text.sub),
                    ] else
                      Text(note!, style: F1Text.sub),
                  ],
                ),
              ),
              if (selected)
                const F1Icon(F1Icons.check, color: F1Colors.navy)
              else
                ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  static (String, String) _weight(TruckType? t) => switch (t?.from) {
    WeightFrom.fleet1 => (
      'Goods up to ${kg(t!.weightKg!)}',
      'FLEET1 plans with this',
    ),
    WeightFrom.maker => ('Goods up to ${kg(t!.weightKg!)}', 'Says the maker'),
    WeightFrom.law => (
      'Total up to ${kg(t!.weightKg!)}',
      'Legal limit, ${t.axles} axles',
    ),
    _ => ('Weight from your RC', 'It differs from truck to truck'),
  };
}

/// The typed name of a truck that is not in the list.
class _OtherForm extends StatefulWidget {
  final String text;
  final bool trailer;
  const _OtherForm({required this.text, required this.trailer});

  @override
  State<_OtherForm> createState() => _OtherFormState();
}

class _OtherFormState extends State<_OtherForm> {
  late final _text = TextEditingController(text: widget.text);
  late bool _trailer = widget.trailer;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _use() {
    final problem = otherTypeProblem(_text.text);
    if (problem != null) return setState(() => _error = problem);
    Navigator.pop<PickedType>(context, (
      type: _trailer ? otherTrailer : otherTruck,
      other: cleanOtherType(_text.text),
    ));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      F1Field(
        label: 'What kind of truck is it?',
        placeholder: 'For example: Milk van',
        controller: _text,
        error: _error,
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _use(),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text('How is it built?', style: F1Text.label),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (trailer, label) in const [
                (false, 'One truck'),
                (true, 'Front part pulls a trailer'),
              ])
                F1ChoicePill(
                  label: label,
                  selected: _trailer == trailer,
                  onTap: () => setState(() => _trailer = trailer),
                ),
            ],
          ),
          Text(
            'The legal weight limit is different for a trailer.',
            style: F1Text.sub,
          ),
        ],
      ),
      F1Button('Use this type', onPressed: _use),
    ],
  );
}
