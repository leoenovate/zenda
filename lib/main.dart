import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/attendee/attendee_home_screen.dart';
import 'screens/school_admin_dashboard.dart';
import 'screens/system_owner_dashboard.dart';
import 'screens/parent_dashboard_screen.dart';
import 'screens/teacher_dashboard_screen.dart';
import 'services/auth_service.dart';
import 'services/app_ready.dart';
import 'services/app_update/update_service.dart';
import 'services/auth_storage_service.dart';
import 'services/fast_read.dart';
import 'services/firebase_service.dart';
import 'models/student.dart';
import 'models/attendance.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'theme/terms.dart';
import 'utils/web_brand_sync.dart';
import 'widgets/app_update/update_overlay.dart';
import 'widgets/z_loading.dart';

// Synthetic student used when the demo parent (STD001) resumes a session but
// no matching student exists in Firestore. Kept in sync with the equivalent
// helper in `login_screen.dart` so the parent UI is usable end-to-end.
Student _buildDemoStudent() {
  final today = DateTime.now();
  return Student(
    id: 'demo-student-std001',
    name: 'Demo Student',
    sessionIds: const [],
    registrationNumber: 'STD001',
    gender: 'Male',
    birthdate: DateTime(today.year - 10, 1, 1).toIso8601String(),
    fatherName: 'Demo Father',
    fatherPhone: '0780000001',
    motherName: 'Demo Mother',
    motherPhone: '0780000002',
    country: 'Rwanda',
    province: 'Kigali',
    district: 'Gasabo',
    sector: 'Kimironko',
    cell: 'Kibagabaga',
    attendanceHistory: [
      Attendance(
        date: today.subtract(const Duration(days: 1)),
        status: AttendanceStatus.present,
      ),
      Attendance(
        date: today.subtract(const Duration(days: 2)),
        status: AttendanceStatus.late,
      ),
      Attendance(
        date: today.subtract(const Duration(days: 3)),
        status: AttendanceStatus.present,
      ),
    ],
  );
}

void main() async {
  try {
    // Ensure Flutter is initialized
    WidgetsFlutterBinding.ensureInitialized();

    // Keep the launch screen up until the first screen has its data.
    AppReady.hold();

    // Initialize Firebase with platform-specific options
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // Log successful initialization
    print('Firebase successfully initialized');

    // On-device cache + cache-first reads: screens show data instantly and
    // refresh in the background. Must run before any Firestore use.
    await FastRead.init();

    // Vocabulary (general / mining / business / school) from system/config.
    // Not awaited: the app starts in general wording and switches if needed.
    T.instance.load();

    runApp(_buildApp());
  } catch (e) {
    print('Error initializing Firebase: $e');
    runApp(_buildApp());
  }
}

Widget _buildApp() {
  // Over-the-air updates: checks Cloudflare for a newer build and switches to
  // it at start-up, on resume and on navigation (no-op in dev builds).
  UpdateService.instance.start();
  return ChangeNotifierProvider<ThemeController>(
    create: (_) => ThemeController()..load(),
    child: const MyApp(),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    // Rebuild the whole app when the organisation vocabulary changes.
    return ListenableBuilder(
      listenable: T.instance,
      builder: (context, _) => _buildMaterialApp(controller),
    );
  }

  Widget _buildMaterialApp(ThemeController controller) {
    return MaterialApp(
      title: 'Zenda Attendance',
      theme: AppTheme.light(primary: controller.primary),
      darkTheme: AppTheme.dark(primary: controller.primary),
      themeMode: controller.mode,
      initialRoute: '/',
      navigatorObservers: [UpdateService.instance.navigatorObserver],
      routes: {
        '/': (context) => const AuthWrapper(),
        '/login': (context) => const LoginScreen(),
      },
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        final scale = mediaQuery.textScaler.clamp(
          minScaleFactor: 0.8,
          maxScaleFactor: 1.35,
        );

        return MediaQuery(
          data: mediaQuery.copyWith(textScaler: scale),
          child: _WebBrandListener(
            primary: controller.primary,
            isDark: controller.isDarkResolved,
            child: UpdateOverlay(child: child!),
          ),
        );
      },
      debugShowCheckedModeBanner: false,
    );
  }
}

class _WebBrandListener extends StatefulWidget {
  const _WebBrandListener({
    required this.primary,
    required this.isDark,
    required this.child,
  });

  final AppPrimary primary;
  final bool isDark;
  final Widget child;

  @override
  State<_WebBrandListener> createState() => _WebBrandListenerState();
}

class _WebBrandListenerState extends State<_WebBrandListener> {
  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _WebBrandListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.primary != widget.primary ||
        oldWidget.isDark != widget.isDark) {
      _sync();
    }
  }

  void _sync() {
    syncWebBrand(primary: widget.primary, isDark: widget.isDark);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;
  Widget? _initialScreen;

  @override
  void initState() {
    super.initState();
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    try {
      // Restore the local Firestore-backed session cache.
      final stored = await AuthStorageService.getStoredSession();
      if (stored == null) {
        if (mounted) {
          setState(() {
            _initialScreen = const LoginScreen();
            _isLoading = false;
            AppReady.release();
          });
        }
        return;
      }

      final role = stored['role'] as UserRole;
      final uid = stored['uid'] as String?;
      final studentNumber = stored['studentNumber'] as String?;

      Widget? targetScreen;

      if (role == UserRole.parent && studentNumber != null) {
        final isDemoParent = studentNumber.trim().toUpperCase() == 'STD001';
        List<Student> students = [];
        try {
          students = await FirebaseService.getStudentsByStudentNumber(
            studentNumber,
          );
        } catch (e) {
          print('Error fetching students for parent: $e');
          if (!isDemoParent) {
            targetScreen = const LoginScreen();
          }
        }

        if (targetScreen == null) {
          if (students.isEmpty && isDemoParent) {
            students = [_buildDemoStudent()];
          }

          if (students.isNotEmpty) {
            AuthService.setSession(
              AuthSession(
                role: UserRole.parent,
                studentNumber: studentNumber,
                students: students,
              ),
            );
            final phone =
                students.first.fatherPhone ?? students.first.motherPhone ?? '';
            targetScreen = ParentDashboardScreen(
              phoneNumber: phone,
              students: students,
            );
          } else {
            targetScreen = const LoginScreen();
          }
        }
      } else if (uid != null && uid.isNotEmpty) {
        final restored = await AuthService.restoreSession();
        if (restored == null) {
          await AuthStorageService.clearStoredLogin();
          targetScreen = const LoginScreen();
        } else {
          switch (restored.role) {
            case UserRole.systemOwner:
              targetScreen = const SystemOwnerDashboard();
              break;
            case UserRole.schoolAdmin:
              targetScreen = const SchoolAdminDashboard();
              break;
            case UserRole.teacher:
              targetScreen = const TeacherDashboardScreen();
              break;
            case UserRole.parent:
              targetScreen = const LoginScreen();
              break;
            case UserRole.attendee:
              targetScreen = const AttendeeHomeScreen();
              break;
          }
        }
      } else {
        await AuthStorageService.clearStoredLogin();
        targetScreen = const LoginScreen();
      }

      if (mounted) {
        setState(() {
          _initialScreen = targetScreen ?? const LoginScreen();
          _isLoading = false;
        });
        // Dashboards release the launch screen after their first data load.
        if (_initialScreen is LoginScreen) AppReady.release();
      }
    } catch (e) {
      print('Error checking auth status: $e');
      if (mounted) {
        setState(() {
          _initialScreen = const LoginScreen();
          _isLoading = false;
          AppReady.release();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: ZLoading());
    }

    return _initialScreen ?? const LoginScreen();
  }
}
