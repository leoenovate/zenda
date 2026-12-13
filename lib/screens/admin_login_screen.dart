import 'package:flutter/material.dart';
import 'login_screen.dart'
    show ZendaAuthShell, ZendaCardTitle, ZendaSubmitButton;
import 'school_admin_dashboard.dart';
import 'system_owner_dashboard.dart';
import 'teacher_dashboard_screen.dart';
import '../services/auth_service.dart';
import '../services/auth_storage_service.dart';
import '../theme/app_colors.dart';
import '../theme/terms.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final session = await AuthService.signInWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      await AuthStorageService.saveSession(
        role: session.role,
        email: session.email,
        uid: session.uid,
        schoolId: session.schoolId,
      );

      if (!mounted) return;
      final target = _dashboardForRole(session.role);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => target),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Widget _dashboardForRole(UserRole? role) {
    switch (role) {
      case UserRole.systemOwner:
        return const SystemOwnerDashboard();
      case UserRole.teacher:
        return const TeacherDashboardScreen();
      case UserRole.schoolAdmin:
      case UserRole.parent:
      case UserRole.attendee:
      case null:
        return const SchoolAdminDashboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    // The vocabulary loads asynchronously at start-up; rebuild when it lands.
    return ListenableBuilder(
      listenable: T.instance,
      builder: (context, _) => _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    return ZendaAuthShell(
      lead: 'Every scan,',
      accent: 'accounted',
      tail: ' for.',
      subtitle: '${T.v.admin} sign-in.',
      card: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const ZendaCardTitle(title: 'Sign in'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Work email',
                prefixIcon: Icon(Icons.alternate_email_rounded, size: 20),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Required';
                }
                if (!value.contains('@')) {
                  return 'Invalid email';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              onFieldSubmitted: (_) {
                if (!_isLoading) _login();
              },
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Required';
                }
                if (value.length < 6) {
                  return 'At least 6 characters';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            ZendaSubmitButton(
              label: 'Sign in',
              loading: _isLoading,
              onPressed: _login,
            ),
          ],
        ),
      ),
    );
  }
}
