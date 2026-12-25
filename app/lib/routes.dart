import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/activate_screen.dart';
import 'screens/register_screen.dart';
import 'screens/home_screen.dart';
import 'screens/holmium_screen.dart';
import 'screens/subjects_screen.dart';
import 'screens/subject_detail_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/agenda_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/document_viewer_screen.dart';
import 'screens/app_download_screen.dart';
import 'screens/staff/staff_hub_screen.dart';
import 'services/app_auth.dart';
import 'services/room_catalog.dart';
import 'services/material_files.dart';
import 'services/home_feed.dart';
import 'widgets/bottom_nav.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');
final GlobalKey<NavigatorState> _shellNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'shell');

FutureOr<String?> _authRedirect(BuildContext context, GoRouterState state) {
  final isPublicRoute = state.matchedLocation == '/' ||
      state.matchedLocation == '/login' ||
      state.matchedLocation == '/register' ||
      state.matchedLocation == '/activate' ||
      state.matchedLocation == '/forgot-password' ||
      state.matchedLocation == '/download' ||
      state.matchedLocation == '/downloads';
  if (!AppAuth.isSignedIn && !isPublicRoute) return '/login';
  if (AppAuth.isSignedIn &&
      (state.matchedLocation == '/login' ||
          state.matchedLocation == '/register' ||
          state.matchedLocation == '/activate' ||
          state.matchedLocation == '/forgot-password')) {
    return '/home';
  }
  if (state.matchedLocation == '/staff') {
    if (AppAuth.canAccessStaffHub) return null;
    return AppAuth.discoverStaffRoles().then((_) {
      if (!AppAuth.canAccessStaffHub) return '/home';
      return null;
    }).catchError((_) => '/home');
  }
  return null;
}

CustomTransitionPage<void> _tabTransition(
    BuildContext context, GoRouterState state, Widget child) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration:
        reduced ? Duration.zero : const Duration(milliseconds: 180),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reduced) return child;
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

final GoRouter appRouter = GoRouter(
  refreshListenable: AppAuth.changes,
  redirect: _authRedirect,
  navigatorKey: _rootNavigatorKey,
  initialLocation: '/',
  routes: [
    // Splash
    GoRoute(
      path: '/',
      builder: (context, state) => const SplashScreen(),
    ),
    // Login
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/register',
      builder: (context, state) => RegisterScreen(
        onNavigateToLogin: () => context.go('/login'),
      ),
    ),
    // Password recovery
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) => const ForgotPasswordScreen(),
    ),
    // Activate
    GoRoute(
      path: '/activate',
      builder: (context, state) => const ActivateScreen(),
    ),
    // Shell route with bottom nav
    ShellRoute(
      navigatorKey: _shellNavigatorKey,
      builder: (context, state, child) {
        return _ScaffoldWithNav(child: child);
      },
      routes: [
        GoRoute(
          path: '/home',
          pageBuilder: (context, state) => _tabTransition(
            context,
            state,
            const HomeScreen(
                loadRooms: RoomCatalog.rooms, loadFeed: HomeFeed.load),
          ),
        ),
        GoRoute(
          path: '/subjects',
          pageBuilder: (context, state) => _tabTransition(
            context,
            state,
            const SubjectsScreen(
              classroomId: '',
              loadRooms: RoomCatalog.rooms,
              loadRoom: RoomCatalog.room,
              loadSubjects: RoomCatalog.subjects,
            ),
          ),
        ),
        GoRoute(
          path: '/agenda',
          pageBuilder: (context, state) =>
              _tabTransition(context, state, const AgendaScreen()),
        ),
        GoRoute(
          path: '/notices',
          redirect: (context, state) => '/subjects',
        ),
        GoRoute(
          path: '/download',
          pageBuilder: (context, state) =>
              _tabTransition(context, state, const AppDownloadScreen()),
        ),
        GoRoute(
          path: '/downloads',
          redirect: (context, state) => '/download',
        ),
        GoRoute(
          path: '/profile',
          pageBuilder: (context, state) =>
              _tabTransition(context, state, const ProfileScreen()),
        ),
      ],
    ),
    GoRoute(
      path: '/holmium',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const HolmiumScreen(),
    ),
    GoRoute(
      path: '/settings',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const SettingsScreen(),
    ),
    GoRoute(
      path: '/home/attendance',
      redirect: (_, __) => '/attendance',
    ),
    GoRoute(
      path: '/attendance',
      builder: (context, state) => AttendanceScreen(
        onBackWithoutHistory: () => context.go('/home'),
      ),
    ),
    // Full-screen routes (outside shell)
    GoRoute(
      path: '/subjects/:classroomId',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) {
        final classroomId = state.pathParameters['classroomId']!;
        return SubjectsScreen(
          classroomId: classroomId,
          loadRoom: RoomCatalog.room,
          loadSubjects: RoomCatalog.subjects,
        );
      },
    ),
    GoRoute(
      path: '/subjects/:classroomId/notices',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => SubjectsScreen(
          classroomId: state.pathParameters['classroomId']!,
          initialNotices: true,
          loadRoom: RoomCatalog.room,
          loadSubjects: RoomCatalog.subjects),
    ),
    GoRoute(
      path: '/subject/:subjectId',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) {
        final subjectId = state.pathParameters['subjectId']!;
        final roomId = state.uri.queryParameters['roomId'] ??
            (state.extra is Map
                ? (state.extra as Map)['roomId'] as String?
                : null);
        return SubjectDetailScreen(
          subjectId: subjectId,
          roomId: roomId,
          loadSubject: RoomCatalog.subject,
          resolveRoomId: RoomCatalog.roomIdForSubject,
        );
      },
    ),
    GoRoute(
      path: '/staff',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const StaffHubScreen(),
    ),
    GoRoute(
      path: '/document',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return DocumentViewerScreen(
          title: extra['title'] as String? ?? 'Documento Acadêmico',
          subjectName: extra['subjectName'] as String? ?? '2 Química',
          kind: extra['kind'] as String? ?? 'PDF',
          uploadDate: extra['uploadDate'] as String? ?? '',
          fileSize: extra['fileSize'] as String? ?? '',
          fileUrl: extra['url'] as String?,
          fileRef: extra['fileRef'] as MaterialFileRef?,
        );
      },
    ),
  ],
);

class _ScaffoldWithNav extends StatelessWidget {
  final Widget child;

  const _ScaffoldWithNav({required this.child});

  static int _calculateSelectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    if (location.startsWith('/home')) return 0;
    if (location.startsWith('/subjects')) return 1;
    if (location.startsWith('/agenda')) return 2;
    if (kIsWeb) {
      if (location.startsWith('/download')) return 3;
      if (location.startsWith('/profile')) return 4;
    } else {
      if (location.startsWith('/profile')) return 3;
    }
    return 0;
  }

  static void _onItemTapped(int index, BuildContext context) {
    if (kIsWeb) {
      switch (index) {
        case 0:
          context.go('/home');
          break;
        case 1:
          context.go('/subjects');
          break;
        case 2:
          context.go('/agenda');
          break;
        case 3:
          context.go('/download');
          break;
        case 4:
          context.go('/profile');
          break;
      }
    } else {
      switch (index) {
        case 0:
          context.go('/home');
          break;
        case 1:
          context.go('/subjects');
          break;
        case 2:
          context.go('/agenda');
          break;
        case 3:
          context.go('/profile');
          break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _calculateSelectedIndex(context);

    return Scaffold(
      body: child,
      bottomNavigationBar: BottomNav(
        currentIndex: selectedIndex,
        onTap: (index) => _onItemTapped(index, context),
      ),
    );
  }
}
