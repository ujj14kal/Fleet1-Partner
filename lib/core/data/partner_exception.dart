import '../errors/error_report.dart';

/// Error codes of section 5 of the contract, plus the two that happen before an
/// answer arrives.
enum ErrorCode {
  notAllowed('NOT_ALLOWED', 'You are not allowed to do this.'),
  notFound('NOT_FOUND', 'This was not found.'),
  invalidInput('INVALID_INPUT', 'Some details are missing or wrong.'),
  invalidStatus(
    'INVALID_STATUS',
    'This shipment has already moved on. Its latest status is now shown.',
  ),
  wrongCode('WRONG_CODE', 'That code is not correct.'),
  tooManyAttempts(
    'TOO_MANY_ATTEMPTS',
    'Too many wrong codes. Send a new code to the receiver.',
  ),
  keyReused('KEY_REUSED', 'Please try again.'),

  /// More than the truck may legally carry. Shown with the link to the rule.
  overWeight('OVER_WEIGHT', 'This load is too heavy for this truck.'),

  /// No answer: offline, timed out or the connection dropped. The server may or
  /// may not have done the work, so a retry must reuse the same key.
  network('', 'No connection. Check your network and try again.'),

  /// The server answered with something the contract does not describe.
  unknown('', 'Something went wrong. Please try again.');

  final String id, message;
  const ErrorCode(this.id, this.message);

  static ErrorCode parse(String? id) => values.firstWhere(
    (c) => c.id.isNotEmpty && c.id == id,
    orElse: () => unknown,
  );
}

class PartnerException implements Exception {
  final ErrorCode code;
  final String? detail;
  const PartnerException(this.code, [this.detail]);

  /// True when the same request, with the same key, should be sent again.
  bool get canRetry => code == ErrorCode.network || code == ErrorCode.unknown;

  String get message => detail?.isNotEmpty == true ? detail! : code.message;

  @override
  String toString() => message;
}

/// What a page tells the person. A fault that nobody wrote down yet, such as an
/// answer the app cannot read, is written down here.
String messageOf(Object error) {
  noteError(error);
  return error is PartnerException ? error.message : ErrorCode.unknown.message;
}
