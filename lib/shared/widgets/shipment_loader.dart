import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import 'partner_widgets.dart';

/// Gives [builder] a shipment that was already opened, or loads it first.
class ShipmentLoader extends StatefulWidget {
  final String id;
  final Widget Function(BuildContext, Shipment) builder;
  const ShipmentLoader({super.key, required this.id, required this.builder});

  @override
  State<ShipmentLoader> createState() => _ShipmentLoaderState();
}

class _ShipmentLoaderState extends State<ShipmentLoader> {
  late final _app = AppScope.of(context);
  late Shipment? _shipment = _app.shipments[widget.id];
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (_shipment == null) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = await _app.repository.getShipment(widget.id);
      _app.shipments.remember(s);
      if (mounted) setState(() => _shipment = s);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_shipment != null) return widget.builder(context, _shipment!);
    return Scaffold(
      appBar: AppBar(),
      body: _error == null
          ? const Center(child: CircularProgressIndicator())
          : CenterMessage(
              icon: Icons.cloud_off_rounded,
              title: 'Could not load',
              text: messageOf(_error!),
              onRetry: _load,
            ),
    );
  }
}
