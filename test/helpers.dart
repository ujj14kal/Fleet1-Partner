import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/package.dart';
import 'package:fleet1_driver/core/models/shipment.dart';

const managerEmail = SamplePartnerRepository.managerEmail;
const driverEmail = SamplePartnerRepository.driverEmail;

/// Sample shipments with a known part in the tests.
const needsTruck = 'sample-shipment-001';
const smallPickup = 'sample-shipment-003'; // 3 packages, sample driver
const largePickup = 'sample-shipment-004'; // 60 packages, 12 scanned
const arriving = 'sample-shipment-005'; // 4 packages, on the way to receiver
const atHub = 'sample-shipment-007';
const someoneElses = 'sample-shipment-008';
const handedToUs = 'sample-shipment-009'; // needs our truck and driver

SamplePartnerRepository instantRepository({bool? many}) => many == null
    ? SamplePartnerRepository(delay: Duration.zero)
    : SamplePartnerRepository(delay: Duration.zero, many: many);

/// What is printed under the QR, for example `ABCD-EFGH`.
String printedCode(SamplePartnerRepository repository, String packageCode) {
  final token = PackageQr.tryParse(repository.labelOf(packageCode))!.token;
  return '${token.substring(0, 4)}-${token.substring(4)}';
}

/// Scans every package of [id] at [stage].
Future<void> scanAll(
  SamplePartnerRepository repository,
  String id,
  ScanStage stage,
) async {
  for (final p in await repository.listPackages(id)) {
    await repository.scanPackage(
      qr: repository.labelOf(p.code),
      stage: stage,
      key: '${p.code}-${stage.id}',
    );
  }
}
