import '../../features/terms/terms_page.dart' show Terms;

/// The two kinds of people who use this app.
enum PartnerRole { manager, driver }

class Account {
  final String userId;
  final String name;
  final String? phone;

  /// Null for somebody who signs in with a number only.
  final String? email;
  final String organisationName;
  final PartnerRole role;

  /// Until they agreed, only the page with the terms opens.
  final Terms terms;

  const Account({
    required this.userId,
    required this.name,
    required this.organisationName,
    required this.role,
    this.phone,
    this.email,
    this.terms = const Terms(),
  });

  Account withTerms(Terms terms) => Account(
    userId: userId,
    name: name,
    phone: phone,
    email: email,
    organisationName: organisationName,
    role: role,
    terms: terms,
  );

  bool get isDriver => role == PartnerRole.driver;
  String get roleLabel => isDriver ? 'Driver' : 'Transporter manager';

  String get initials => name
      .split(' ')
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();
}
