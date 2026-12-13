import 'package:flutter/material.dart';
import 'login_screen.dart'
    show ZendaAuthShell, ZendaCardTitle, ZendaSubmitButton;
import 'parent_dashboard_screen.dart';
import '../services/firebase_service.dart';
import '../models/student.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';

class ParentLoginScreen extends StatefulWidget {
  const ParentLoginScreen({super.key});

  @override
  State<ParentLoginScreen> createState() => _ParentLoginScreenState();
}

class _ParentLoginScreenState extends State<ParentLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loginWithPhone() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final phoneNumber = _phoneController.text.trim();
      final List<Student> students = await FirebaseService.getStudentsByParentPhone(
        phoneNumber,
      );

      if (!mounted) return;
      if (students.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No ${T.v.l(T.v.members)} found'),
            backgroundColor: Theme.of(context).colorScheme.secondary,
          ),
        );
        setState(() {
          _isLoading = false;
        });
        return;
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => ParentDashboardScreen(
            phoneNumber: phoneNumber,
            students: students,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: ${e.toString()}'),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
        ),
      );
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
    final colorScheme = Theme.of(context).colorScheme;
    return ZendaAuthShell(
      lead: 'Your family,',
      accent: 'safely',
      tail: ' checked in.',
      subtitle: '${T.v.contact} sign-in.',
      card: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const ZendaCardTitle(title: 'Sign in'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              style: AppTheme.mono(fontSize: 15, color: colorScheme.onSurface),
              onFieldSubmitted: (_) {
                if (!_isLoading) _loginWithPhone();
              },
              decoration: InputDecoration(
                labelText: 'Phone number',
                hintText: '0781234567',
                prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                prefixText: '+250 ',
                prefixStyle: AppTheme.mono(
                  fontSize: 15,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Required';
                }
                if (value.length < 9) {
                  return 'Invalid phone number';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            ZendaSubmitButton(
              label: 'Continue',
              loading: _isLoading,
              onPressed: _loginWithPhone,
            ),
          ],
        ),
      ),
    );
  }
}
