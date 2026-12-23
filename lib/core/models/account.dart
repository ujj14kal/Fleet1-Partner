/// The two kinds of people who use this app.
enum PartnerRole { manager, driver }

class Account {
  final String userId;
  final String name;
  final String? phone;
  final String organisationName;
  final PartnerRole role;

  const Account({
    required this.userId,
    required this.name,
    required this.organisationName,
    required this.role,
    this.phone,
  });

  bool get isDriver => role == PartnerRole.driver;
  String get roleLabel => isDriver ? 'Driver' : 'Transporter manager';

  String get initials => name
      .split(' ')
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();
}
