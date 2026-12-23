import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';
import '../../core/data/partner_exception.dart';
import '../../core/data/sample_partner_repository.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../core/theme/inter.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/shipment_loader.dart';

/// Receiver's code, name, remarks and photo. The shipment is shown as delivered
/// only after the server has accepted all of it.
class DeliveryScreen extends StatelessWidget {
  final String shipmentId;
  const DeliveryScreen({super.key, required this.shipmentId});

  @override
  Widget build(BuildContext context) => ShipmentLoader(
    id: shipmentId,
    builder: (_, shipment) => _DeliveryForm(shipment: shipment),
  );
}

class _DeliveryForm extends StatefulWidget {
  final Shipment shipment;
  const _DeliveryForm({required this.shipment});

  @override
  State<_DeliveryForm> createState() => _DeliveryFormState();
}

class _DeliveryFormState extends State<_DeliveryForm> {
  late final _app = AppScope.of(context);
  late Shipment _shipment = widget.shipment;
  final _requestCode = SendAction();
  final _upload = SendAction();
  final _complete = SendAction();
  final _otp = TextEditingController();
  late final _receiver = TextEditingController(
    text: widget.shipment.receiver.name,
  );
  final _remarks = TextEditingController();
  DateTime? _codeExpires;
  Uint8List? _photo;
  String? _photoPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final a in [_requestCode, _upload, _complete]) {
      a.dispose();
    }
    for (final c in [_otp, _receiver, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _id => widget.shipment.id;

  /// What still stops the delivery from being completed, or null.
  String? get _missing {
    if (_app.scans.waitingFor(_id, ScanStage.delivery).isNotEmpty) {
      return 'Some scans are still waiting to send.';
    }
    if (_shipment.deliveredCount < _shipment.packages) {
      return 'Scan every package first.';
    }
    if (_codeExpires == null) return 'Send the code to the receiver.';
    if (_otp.text.trim().length != 6) {
      return 'Enter the 6-digit code from the receiver.';
    }
    if (_receiver.text.trim().isEmpty) return "Enter the receiver's name.";
    if (_photo == null) return 'Take a photo of the delivered goods.';
    return null;
  }

  Future<void> _sendCode() async {
    setState(() => _error = null);
    try {
      final expires = await _requestCode.run(
        _id,
        (key) => _app.repository.requestDeliveryOtp(shipmentId: _id, key: key),
      );
      if (expires != null && mounted) setState(() => _codeExpires = expires);
    } on PartnerException catch (e) {
      await _failed(e);
    }
  }

  Future<void> _takePhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        imageQuality: 60,
      );
      if (file != null) _usePhoto(await file.readAsBytes());
    } on PlatformException {
      if (mounted) {
        showMessage(
          context,
          'The camera is not available. Allow it in your phone settings.',
        );
      }
    }
  }

  Future<void> _useSamplePhoto() async {
    final data = await rootBundle.load('assets/images/logo_fleet1.png');
    _usePhoto(data.buffer.asUint8List());
  }

  void _usePhoto(Uint8List bytes) {
    if (!mounted) return;
    setState(() {
      _photo = bytes;
      _photoPath = null;
    });
  }

  Future<void> _submit() async {
    final missing = _missing;
    if (_busy) return;
    if (missing != null) return setState(() => _error = missing);
    setState(() {
      _busy = true;
      _error = null;
    });
    final otp = _otp.text.trim();
    final receivedBy = _receiver.text.trim();
    final remarks = _remarks.text.trim();
    try {
      // Uploaded once; a later retry of the delivery uses the same file.
      final photo = _photo!;
      _photoPath ??= await _upload.run(
        '${identityHashCode(photo)}',
        (key) => _app.repository.uploadDeliveryPhoto(
          shipmentId: _id,
          jpeg: photo,
          key: key,
        ),
      );
      final path = _photoPath!;
      final result = await _complete.run(
        '$otp|$receivedBy|$remarks|$path',
        (key) => _app.repository.completeDelivery(
          shipmentId: _id,
          otp: otp,
          receivedBy: receivedBy,
          remarks: remarks,
          photoPath: path,
          key: key,
        ),
      );
      if (result != null) _accepted(result);
    } on PartnerException catch (e) {
      await _failed(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _accepted(Shipment s) {
    _app.shipments.changed(s);
    if (mounted) setState(() => _shipment = s);
  }

  /// The status may show that an earlier try did reach the server.
  Future<void> _failed(PartnerException e) async {
    if (!mounted) return;
    setState(() => _error = e.message);
    if (e.code != ErrorCode.invalidStatus && e.code != ErrorCode.unknown) {
      return;
    }
    try {
      _accepted(await _app.repository.getShipment(_id));
    } on PartnerException {
      // The message above already asks the driver to try again.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_shipment.status == ShipmentStatus.delivered) return _done();
    return Scaffold(
      appBar: AppBar(title: Text('Deliver ${_shipment.code}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Step(
            number: 1,
            title: 'Packages',
            done: _shipment.deliveredCount >= _shipment.packages,
            child: Text(
              '${_shipment.deliveredCount} of ${_shipment.packages} scanned '
              'at delivery',
              style: inter(fontSize: 14),
            ),
          ),
          _Step(
            number: 2,
            title: "Receiver's code",
            done: _otp.text.trim().length == 6,
            child: _codeFields(),
          ),
          _Step(
            number: 3,
            title: 'Receiver',
            done: _receiver.text.trim().isNotEmpty,
            child: Column(
              children: [
                TextField(
                  controller: _receiver,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Received by'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _remarks,
                  enabled: !_busy,
                  maxLength: 300,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Remarks, such as damage (optional)',
                  ),
                ),
              ],
            ),
          ),
          _Step(
            number: 4,
            title: 'Photo of the goods',
            done: _photo != null,
            child: _photoFields(),
          ),
        ],
      ),
      bottomNavigationBar: Material(
        color: AppColors.white,
        child: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                Notice(_error!, kind: NoticeKind.error),
                const SizedBox(height: 10),
              ],
              PrimaryButton(
                label: 'Complete delivery',
                icon: Icons.verified_rounded,
                loading: _busy,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _codeFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        _codeExpires == null
            ? 'The code goes to ${_shipment.receiver.name}. Ask them for it.'
            : 'Code sent to the receiver. Valid until '
                  '${formatTime(_codeExpires!)}.',
        style: inter(fontSize: 14, height: 1.4),
      ),
      const SizedBox(height: 10),
      ListenableBuilder(
        listenable: _requestCode,
        builder: (_, _) => OutlinedButton(
          onPressed: _requestCode.sending || _busy ? null : _sendCode,
          child: Text(
            _requestCode.sending
                ? 'Sending…'
                : _codeExpires == null
                ? 'Send code to receiver'
                : 'Send a new code',
          ),
        ),
      ),
      if (_codeExpires != null) ...[
        if (_app.sample != null) ...[
          const SizedBox(height: 10),
          const Notice(
            'Sample mode: no message was sent. The test code is '
            '${SamplePartnerRepository.testOtp}. With real shipments only the '
            'receiver sees the code.',
            kind: NoticeKind.warning,
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _otp,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: '6-digit code'),
        ),
      ],
    ],
  );

  Widget _photoFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_photo != null) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            _photo!,
            height: 160,
            fit: BoxFit.cover,
            semanticLabel: 'Delivery photo',
          ),
        ),
        const SizedBox(height: 10),
      ],
      OutlinedButton.icon(
        icon: const Icon(Icons.photo_camera_rounded, size: 20),
        label: Text(_photo == null ? 'Take photo' : 'Take again'),
        onPressed: _busy ? null : _takePhoto,
      ),
      if (_app.sample != null)
        TextButton(
          onPressed: _busy ? null : _useSamplePhoto,
          child: const Text('Sample mode only: use a test picture'),
        ),
    ],
  );

  Widget _done() => Scaffold(
    appBar: AppBar(
      title: Text(_shipment.code),
      automaticallyImplyLeading: false,
    ),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 72,
              color: AppColors.supportGreen,
            ),
            const SizedBox(height: 16),
            Text(
              'Delivered',
              style: inter(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              '${_shipment.packages} packages handed to '
              '${_shipment.proof?.receivedBy ?? _shipment.receiver.name} in '
              '${_shipment.receiver.city}.',
              textAlign: TextAlign.center,
              style: inter(
                fontSize: 15,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              label: 'Back to my jobs',
              onPressed: () => context.go('/d/jobs'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Step extends StatelessWidget {
  final int number;
  final String title;
  final bool done;
  final Widget child;
  const _Step({
    required this.number,
    required this.title,
    required this.done,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              done
                  ? const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.supportGreen,
                      size: 26,
                      semanticLabel: 'Done',
                    )
                  : CircleAvatar(
                      radius: 13,
                      backgroundColor: AppColors.navyLight,
                      child: Text(
                        '$number',
                        style: inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryNavy,
                        ),
                      ),
                    ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: inter(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}
