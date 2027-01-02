import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design/design.dart';
import '../../features/auth/set_password_screen.dart';
import '../../features/auth/sign_in_screen.dart';
import '../../features/auth/opening/opening.dart';
import '../../features/driver/delivery_screen.dart';
import '../../features/driver/jobs_screen.dart';
import '../../features/driver/pickup_screen.dart';
import '../../features/driver/scan_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/shipment/shipment_screen.dart';
import '../../features/support/support_screens.dart';
import '../../features/transporter/assign_screen.dart';
import '../../features/transporter/assignments_screen.dart';
import '../../features/transporter/fleet_screen.dart';
import '../../features/transporter/home_screen.dart';
import '../../features/transporter/many_assign_screen.dart';
import '../../features/terms/partner_terms.dart';
import '../data/partner_exception.dart';
import '../models/account.dart';
import '../models/shipment.dart';
import '../state/app_scope.dart';
import '../state/session.dart';
import '../utils/idempotency.dart';
import '../errors/error_report.dart';

/// Sends each person to their own screens, and keeps them out of the others.
/// This is for a clear screen only: the server enforces what each role may do.
String? redirectFor(
  SessionStatus status,
  PartnerRole? role,
  String path, {
  bool coldStart = true,
  bool agreed = true,
}) {
  switch (status) {
    case SessionStatus.starting || SessionStatus.startFailed:
      return path == '/' ? null : '/';
    case SessionStatus.signedOut:
      if (coldStart && path == '/') return '/intro';
      if (coldStart && path == '/intro') return null;
      return path.startsWith('/login') ? null : '/login';
    // Only the terms and the help pages.
    case SessionStatus.signedIn when !agreed:
      final help = role == PartnerRole.driver ? '/d/support' : '/t/support';
      return path == '/terms' || path == help || path.startsWith('$help/')
          ? null
          : '/terms';
    case SessionStatus.signedIn:
      final (prefix, home) = role == PartnerRole.driver
          ? ('/d/', '/d/jobs')
          : ('/t/', '/t/home');
      return path.startsWith(prefix) ? null : home;
  }
}

/// The server names a page without the role: `/shipment/<id>`, `/support/<id>`.
/// News about many shipments opens `/assign` (manager) or `/pickup` (driver).
String? newsPage(PartnerRole? role, String? route) =>
    role == null ||
        route == null ||
        !(route.startsWith(RegExp('/(shipment|support)/')) ||
            route == (role == PartnerRole.driver ? '/pickup' : '/assign'))
    ? null
    : '${role == PartnerRole.driver ? '/d' : '/t'}$route';

List<GoRoute> _help(String home) => supportRoutes(home, (context) {
  final app = AppScope.of(context);
  return SupportKit(
    desk: app.repository.support,
    home: home,
    newKey: newKey,
    errorText: messageOf,
    fresh: app.resumed,
    person: app.session.account?.userId ?? '',
    signedInAs: [
      ?app.session.account?.name,
      ?app.session.account?.organisationName,
    ].join(', '),
    email: app.session.account?.email ?? '',
    agreed: app.session.account?.terms.agreed ?? true,
  );
});

GoRouterRedirect _redirect(Session session) {
  // A restore can complete before the first frame. Keep this decision for
  // this router's lifetime, including refreshes and later sign-outs.
  var coldStart = true;
  return (_, state) {
    final path = state.uri.path;
    if (session.status == SessionStatus.signedIn ||
        (session.status == SessionStatus.signedOut &&
            path.startsWith('/login'))) {
      coldStart = false;
    }
    return redirectFor(
      session.status,
      session.account?.role,
      path,
      coldStart: coldStart,
      agreed: session.account?.terms.agreed ?? true,
    );
  };
}

GoRouter buildRouter(Session session) => GoRouter(
  initialLocation: '/',
  refreshListenable: session,
  // An address that is no page, for example from an old notification.
  onException: (_, state, router) {
    noteError(
      state.error ?? StateError('No page'),
      what: 'open_page',
      code: 'NO_PAGE',
    );
    router.go('/');
  },
  redirect: _redirect(session),
  routes: [
    GoRoute(path: '/', pageBuilder: (_, _) => const OpeningPage(StartScreen())),
    GoRoute(
      path: '/intro',
      pageBuilder: (_, _) => const OpeningPage(StartScreen(welcome: true)),
    ),
    GoRoute(path: '/terms', builder: (_, _) => const PartnerTerms()),
    GoRoute(
      path: '/login',
      pageBuilder: (_, _) =>
          const OpeningPage(StartScreen(login: SignInScreen())),
      routes: [
        GoRoute(path: 'password', builder: (_, _) => const SetPasswordScreen()),
      ],
    ),
    _tabs(
      const [
        (F1Icons.home, 'Home'),
        (F1Icons.shipments, 'Assigned'),
        (F1Icons.driver, 'Drivers'),
        (F1Icons.fullTruck, 'Fleet'),
        (F1Icons.profile, 'Profile'),
      ],
      [
        GoRoute(path: '/t/home', builder: (_, _) => const HomeScreen()),
        GoRoute(
          path: '/t/assignments',
          builder: (_, _) => const AssignmentsScreen(),
        ),
        GoRoute(path: '/t/drivers', builder: (_, _) => const DriversScreen()),
        GoRoute(path: '/t/fleet', builder: (_, _) => const FleetScreen()),
        GoRoute(path: '/t/profile', builder: (_, _) => const ProfileScreen()),
      ],
    ),
    GoRoute(
      path: '/t/shipment/:id',
      builder: (_, s) => ShipmentScreen(id: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'assign',
          builder: (_, s) => AssignScreen(shipmentId: s.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(path: '/t/assign', builder: (_, _) => const ManyAssignScreen()),
    GoRoute(
      path: '/d/pickup',
      builder: (_, s) => PickupScreen(first: s.uri.queryParameters['first']),
    ),
    ..._help('/t'),
    ..._help('/d'),
    _tabs(
      const [(F1Icons.shipments, 'Jobs'), (F1Icons.profile, 'Profile')],
      [
        GoRoute(path: '/d/jobs', builder: (_, _) => const JobsScreen()),
        GoRoute(path: '/d/profile', builder: (_, _) => const ProfileScreen()),
      ],
    ),
    GoRoute(
      path: '/d/shipment/:id',
      builder: (_, s) => ShipmentScreen(id: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'scan/:stage',
          builder: (_, s) => ScanScreen(
            shipmentId: s.pathParameters['id']!,
            stage: ScanStage.parse(s.pathParameters['stage']),
          ),
        ),
        GoRoute(
          path: 'deliver',
          builder: (_, s) =>
              DeliveryScreen(shipmentId: s.pathParameters['id']!),
        ),
      ],
    ),
  ],
);

StatefulShellRoute _tabs(
  List<(F1Icons, String)> items,
  List<RouteBase> screens,
) => StatefulShellRoute.indexedStack(
  branches: [
    for (final screen in screens) StatefulShellBranch(routes: [screen]),
  ],
  builder: (_, _, shell) => Scaffold(
    body: shell,
    bottomNavigationBar: F1TabBar(
      index: shell.currentIndex,
      tabs: [
        for (final (icon, label) in items)
          (icon: icon, label: label, isAction: false),
      ],
      onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
    ),
  ),
);

/// The page that is open, for error reports: `/d/shipment/:id`, without ids.
String openPage(GoRouter router) {
  final list = router.routerDelegate.currentConfiguration;
  final top = list.lastOrNull;
  return top is ImperativeRouteMatch ? top.matches.fullPath : list.fullPath;
}
