import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/app_scope.dart';
import '../../shared/actions.dart';
import 'terms_page.dart';

const _manager = [
  (
    'You are responsible for the goods you carry',
    'From loading until delivery, your company answers for all loss, theft or '
        'shortage, and for goods **damaged during the trip**, also when your '
        'driver causes it.',
  ),
  (
    'Goods already damaged when loaded are not your loss',
    'The business that sends them bears that loss. Make sure your driver '
        'reports it with photos before leaving.',
  ),
  (
    'FLEET1 is not responsible for any loss',
    'Your company settles claims for lost or damaged goods. FLEET1 does not '
        'pay for them.',
  ),
  (
    'Insure the goods you carry',
    'The motor insurance of a truck is not meant for the goods of a customer. '
        'We recommend separate cover.',
  ),
  (
    'Keep papers valid and never overload',
    'The permit, fitness, insurance and pollution papers, and the licence of '
        'the driver, must be valid on every trip.',
  ),
];

const _driver = [
  (
    'Your transport company is responsible for the goods',
    'From loading until delivery, it answers for all loss, theft or shortage, '
        'and for goods **damaged during the trip**. FLEET1 is not responsible for any loss.',
  ),
  (
    'Check before you load',
    'Count the packages. If goods are already damaged, take photos and tell '
        'the sender and your company before you leave. The business that sends '
        'them bears that loss.',
  ),
  (
    'Ask for the delivery code only at the destination',
    'First let the receiver count and check the goods. Note any damage and '
        'take the photo.',
  ),
  (
    'Drive safely and never overload',
    'Carry your licence and the papers of the truck on every trip.',
  ),
];

/// In the words of terms.html, for what this person does.
class PartnerTerms extends StatelessWidget {
  const PartnerTerms({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final driver = session.account?.isDriver ?? false;
    return TermsPage(
      points: driver ? _driver : _manager,
      // A driver agrees for themself only.
      company: driver ? '' : session.account?.organisationName ?? '',
      onTerms: () => openTerms(context),
      onPrivacy: () => openPrivacyPolicy(context),
      onAgree: () async {
        try {
          await session.agreeToTerms();
          return null;
        } on PartnerException catch (e) {
          return e.message;
        }
      },
      onHelp: () => context.push(driver ? '/d/support/new' : '/t/support/new'),
    );
  }
}
