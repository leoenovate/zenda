import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'attendee/attendee_home_screen.dart';
import 'parent_dashboard_screen.dart';
import 'school_admin_dashboard.dart';
import 'system_owner_dashboard.dart';
import 'teacher_dashboard_screen.dart';
import '../services/auth_service.dart';
import '../services/auth_storage_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../widgets/app_update/update_overlay.dart';
import '../widgets/theme/theme_switcher.dart';
import '../widgets/zenda_logo.dart';

export '../services/auth_service.dart' show UserRole;

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberUser = true;

  @override
  void initState() {
    super.initState();
    _loadRememberedUser();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadRememberedUser() async {
    final identifier = await AuthStorageService.getLastLoginIdentifier();
    if (!mounted || identifier == null || identifier.isEmpty) return;
    setState(() {
      _emailController.text = identifier;
    });
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final emailOrStudentNumber = _emailController.text.trim();
      final password = _passwordController.text;

      AuthSession session;
      if (_isStudentNumber(emailOrStudentNumber)) {
        // ID + 4–6 digit PIN = attendee; otherwise (or if no such attendee)
        // it is a family sign-in by member number.
        AuthSession? attendee;
        if (AuthService.looksLikePin(password)) {
          try {
            attendee = await AuthService.signInAsAttendee(
              idNumber: emailOrStudentNumber,
              pin: password,
            );
          } catch (e) {
            if (!e.toString().contains('No one found')) rethrow;
          }
        }
        session = attendee ??
            await AuthService.signInAsParent(
              studentNumber: emailOrStudentNumber,
              password: password,
            );
      } else {
        session = await AuthService.signInWithEmail(
          email: emailOrStudentNumber,
          password: password,
        );
      }

      if (_rememberUser) {
        await AuthStorageService.saveLastLoginIdentifier(emailOrStudentNumber);
      } else {
        await AuthStorageService.clearLastLoginIdentifier();
      }

      await AuthStorageService.saveSession(
        role: session.role,
        email: session.email,
        uid: session.uid,
        schoolId: session.schoolId,
        studentNumber: session.studentNumber,
        personKind: session.personKind,
      );

      if (!mounted) return;

      Widget target;
      switch (session.role) {
        case UserRole.parent:
          target = ParentDashboardScreen(
            phoneNumber:
                session.students.isNotEmpty
                    ? (session.students.first.fatherPhone ??
                        session.students.first.motherPhone ??
                        '')
                    : '',
            students: session.students,
          );
          break;
        case UserRole.systemOwner:
          target = const SystemOwnerDashboard();
          break;
        case UserRole.schoolAdmin:
          target = const SchoolAdminDashboard();
          break;
        case UserRole.teacher:
          target = const TeacherDashboardScreen();
          break;
        case UserRole.attendee:
          target = const AttendeeHomeScreen();
          break;
      }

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

  bool _isStudentNumber(String value) => !value.contains('@');

  void _fillDemo(String username, String password) {
    setState(() {
      _emailController.text = username;
      _passwordController.text = password;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The vocabulary loads asynchronously at start-up; rebuild when it lands.
    return ListenableBuilder(
      listenable: T.instance,
      builder:
          (context, _) => ZendaAuthShell(
            lead: 'Attendance that',
            accent: 'never',
            tail: ' sleeps.',
            subtitle: 'Fingerprint attendance for your team.',
            card: _buildLoginForm(),
          ),
    );
  }

  Widget _buildLoginForm() {
    final colorScheme = Theme.of(context).colorScheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const ZendaCardTitle(title: 'Sign in'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email or ID',
              prefixIcon: Icon(Icons.alternate_email_rounded, size: 20),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Required';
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
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(56, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: Text(_obscurePassword ? 'Show' : 'Hide'),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Required';
              }
              // An ID number + 4–6 digit PIN is an attendee sign-in.
              final isId = _isStudentNumber(_emailController.text.trim());
              if (isId && AuthService.looksLikePin(value)) return null;
              if (value.length < 6) {
                return isId && RegExp(r'^\d+$').hasMatch(value)
                    ? 'PIN is 4 to 6 digits'
                    : 'At least 6 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 6),
          CheckboxListTile(
            value: _rememberUser,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            visualDensity: VisualDensity.compact,
            title: Text(
              'Remember me',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            onChanged:
                _isLoading
                    ? null
                    : (value) {
                      setState(() {
                        _rememberUser = value ?? true;
                      });
                    },
          ),
          const SizedBox(height: 10),
          ZendaSubmitButton(
            label: 'Sign in',
            loading: _isLoading,
            onPressed: _login,
          ),
          const SizedBox(height: 16),
          _buildDemoCredentials(),
        ],
      ),
    );
  }

  Widget _buildDemoCredentials() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            child: Text(
              'Demo',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          _buildDemoCredential('Owner', 'owner@school.com', 'owner123'),
          _buildDemoCredential(T.v.admin, 'admin@school.com', 'admin123'),
          _buildDemoCredential(T.v.lead, 'supervisor@zenda.rw', 'supervisor123'),
          _buildDemoCredential(T.v.contact, 'STD001', 'parent123'),
          _buildDemoCredential(T.v.worker, 'W-001', '1234'),
        ],
      ),
    );
  }

  Widget _buildDemoCredential(String role, String username, String password) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _isLoading ? null : () => _fillDemo(username, password),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.mono(
                        fontSize: 12.5,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      password,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.mono(
                        fontSize: 11.5,
                        color: zMeta(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Vocabulary labels vary in length ("Manager", "Next of kin",
              // "Emergency contact"), so the role sits on the right and
              // ellipsises instead of pushing the credentials around.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 132),
                child: Text(
                  role,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared sign-in building blocks (also used by AdminLoginScreen and
// ParentLoginScreen).
// ---------------------------------------------------------------------------

/// Sign-in layout: a basalt top bar (wordmark + theme switcher), a plain
/// headline, one short line and the form card on the concrete ground. On wide
/// screens a static sample of the shift board sits beside the form.
class ZendaAuthShell extends StatelessWidget {
  /// Kept for older call sites; not shown (no labels above titles).
  final String eyebrow;
  final String lead;
  final String accent;
  final String tail;
  final String subtitle;
  final Widget card;

  const ZendaAuthShell({
    super.key,
    this.eyebrow = '',
    required this.lead,
    required this.accent,
    required this.tail,
    required this.subtitle,
    required this.card,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 980;
    final compact = width < 640;
    final hPad = compact ? 16.0 : (wide ? 48.0 : 32.0);
    final canPop = Navigator.of(context).canPop();
    final headlineSize = wide ? 34.0 : (width < 400 ? 26.0 : 30.0);
    final shell = theme.appBarTheme.backgroundColor ?? AppColors.ink;

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ZendaHeadline(
            lead: lead,
            accent: accent,
            tail: tail,
            size: headlineSize,
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            subtitle,
            style: TextStyle(
              fontSize: compact ? 14.5 : 15,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(height: compact ? 16 : 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ZCard(
            padding: EdgeInsets.all(compact ? 16 : 20),
            child: card,
          ),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '©2025 Zenda',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: zMeta(context)),
                ),
              ),
              AppVersionTag(color: zMeta(context), compact: true),
            ],
          ),
        ),
      ],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons on the basalt bar (navigation bar untouched).
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: Column(
          children: [
            Material(
              color: shell,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    canPop ? hPad - 8 : hPad,
                    8,
                    hPad,
                    8,
                  ),
                  child: Row(
                    children: [
                      if (canPop) ...[
                        IconButton(
                          tooltip: 'Back',
                          color: AppColors.cream,
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 2),
                      ],
                      const Flexible(
                        child: ZendaWordmark(
                          size: 24,
                          textColor: AppColors.cream,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Spacer(),
                      ThemeSwitcher(onAppBar: true, compact: compact),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final vPad = compact ? 16.0 : 28.0;
                    final minHeight =
                        constraints.maxHeight.isFinite
                            ? (constraints.maxHeight - vPad * 2).clamp(
                              0.0,
                              double.infinity,
                            )
                            : 0.0;
                    return SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: hPad,
                        vertical: vPad,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minHeight),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child:
                                wide
                                    ? Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Expanded(flex: 5, child: left),
                                        const SizedBox(width: 56),
                                        Expanded(
                                          flex: 5,
                                          child: Align(
                                            alignment: Alignment.center,
                                            child: ConstrainedBox(
                                              constraints:
                                                  const BoxConstraints(
                                                    maxWidth: 440,
                                                  ),
                                              // Keyed by vocabulary so the
                                              // sample copy refreshes.
                                              child: ZendaAuthVisual(
                                                key: ValueKey(T.v.type),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                    : Align(
                                      alignment: Alignment.topLeft,
                                      child: left,
                                    ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plain sentence-case Plex headline: "Attendance that never sleeps."
/// ([accent] is joined in as ordinary text — no italic word, no underline.)
class ZendaHeadline extends StatelessWidget {
  final String lead;
  final String accent;
  final String tail;
  final double size;

  const ZendaHeadline({
    super.key,
    required this.lead,
    required this.accent,
    required this.tail,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Text(
      '$lead $accent$tail',
      style: TextStyle(
        fontSize: size,
        height: 1.15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: colorScheme.onSurface,
      ),
    );
  }
}

/// Title + subtitle at the top of the sign-in card.
class ZendaCardTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  const ZendaCardTitle({super.key, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
            color: colorScheme.onSurface,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// Full-width primary (orange) button; spinner while [loading].
class ZendaSubmitButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onPressed;
  const ZendaSubmitButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ElevatedButton(
      onPressed: loading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      child:
          loading
              ? SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    colorScheme.primary,
                  ),
                ),
              )
              : Text(label),
    );
  }
}

/// Wide-screen visual: a static sample of the shift board — the current
/// shift's counts, the shift rail (a tick per clock-in, late zone hatched,
/// hi-vis "now" line) and three roster rows.
class ZendaAuthVisual extends StatelessWidget {
  const ZendaAuthVisual({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  'Day ${T.v.l(T.v.shift)} · 06:00–14:00',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: s.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('+22 min', style: AppTheme.mono(fontSize: 12, color: meta)),
            ],
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Expanded(
                child: _SampleCount(
                  value: '38',
                  label: 'On site',
                  tone: ZTone.good,
                ),
              ),
              SizedBox(width: 6),
              Expanded(
                child: _SampleCount(value: '4', label: 'Late', tone: ZTone.warn),
              ),
              SizedBox(width: 6),
              Expanded(
                child: _SampleCount(value: '6', label: 'Not in', tone: ZTone.bad),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const SizedBox(height: 72, child: _SampleShiftRail()),
          Row(
            children: [
              _legend(context, s.onSurface, 'On time'),
              const SizedBox(width: 14),
              _legend(context, AppColors.orangeAction, 'Late'),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: s.outlineVariant),
          _SampleRow(
            name: 'Emeline Umutoni',
            meta: '${T.v.group} A · ${T.v.lead}',
            time: '05:41',
            tag: 'On site',
            tone: ZTone.good,
          ),
          Divider(height: 1, color: s.outlineVariant),
          _SampleRow(
            name: 'Giselle Imaniranzi',
            meta: '${T.v.group} C · ${T.v.member}',
            time: '06:14',
            tag: '+4 min',
            tone: ZTone.warn,
          ),
          Divider(height: 1, color: s.outlineVariant),
          _SampleRow(
            name: 'Jean Claude Habimana',
            meta: '${T.v.group} B · ${T.v.member}',
            time: '—',
            tag: 'Not in',
            tone: ZTone.bad,
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 12, color: zMeta(context))),
      ],
    );
  }
}

/// One of the three shift counts (on site / late / not in), single hue.
class _SampleCount extends StatelessWidget {
  final String value;
  final String label;
  final ZTone tone;
  const _SampleCount({
    required this.value,
    required this.label,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final t = ZToneColors.of(context, tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 7),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: AppTheme.mono(
              fontSize: 20,
              color: t.fg,
            ).copyWith(fontWeight: FontWeight.w600, height: 1.1),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: t.fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Roster row: avatar · name / meta · clock-in time + status tag.
class _SampleRow extends StatelessWidget {
  final String name;
  final String meta;
  final String time;
  final String tag;
  final ZTone tone;
  const _SampleRow({
    required this.name,
    required this.meta,
    required this.time,
    required this.tag,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          ZAvatar(name, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: s.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: zMeta(context)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(time, style: AppTheme.mono(fontSize: 13, color: s.onSurface)),
              const SizedBox(height: 2),
              ZTag(tag, tone: tone),
            ],
          ),
        ],
      ),
    );
  }
}

/// The shift rail with sample clock-ins between 05:30 and 06:30.
class _SampleShiftRail extends StatelessWidget {
  const _SampleShiftRail();

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    return CustomPaint(
      size: Size.infinite,
      painter: _ShiftRailPainter(
        track: s.outlineVariant,
        onTime: s.onSurface,
        late: AppColors.orangeAction,
        now: AppColors.hivis,
        nowLabel: dark ? s.onPrimaryContainer : AppColors.orangeDeep,
        label: zMeta(context),
      ),
    );
  }
}

class _ShiftRailPainter extends CustomPainter {
  final Color track;
  final Color onTime;
  final Color late;
  final Color now;
  final Color nowLabel;
  final Color label;

  _ShiftRailPainter({
    required this.track,
    required this.onTime,
    required this.late,
    required this.now,
    required this.nowLabel,
    required this.label,
  });

  // Minutes after 05:30 (window = 60 min).
  static const _window = 60.0;
  static const _lateAt = 40.0; // 06:10
  static const _now = 52.0; // 06:22
  static const List<double> _onTime = [
    6, 8, 9.5, 11, 12.5, 14, 15, 16.5, 18, 19, 20.5, 22, //
    23, 24.5, 26, 27, 28.5, 30, 31.5, 33, 34.5, 36, 37.5, 39,
  ];
  static const List<double> _late = [42, 44, 47, 49];
  static const Map<int, String> _labels = {0: '05:30', 20: '05:50', 40: '06:10', 60: '06:30'};

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    double x(double m) => m / _window * w;

    // Track.
    canvas.drawRect(Rect.fromLTWH(0, 34, w, 2), Paint()..color = track);

    // Late zone: hatched, dashed left edge.
    final lx = x(_lateAt);
    final zone = Rect.fromLTWH(lx, 22, w - lx, 26);
    canvas.save();
    canvas.clipRect(zone);
    final hatch =
        Paint()
          ..color = late.withValues(alpha: 0.14)
          ..strokeWidth = 4;
    for (var d = -zone.height; d < zone.width + zone.height; d += 10) {
      canvas.drawLine(
        Offset(zone.left + d, zone.bottom),
        Offset(zone.left + d + zone.height, zone.top),
        hatch,
      );
    }
    canvas.restore();
    final dash =
        Paint()
          ..color = late
          ..strokeWidth = 1.5;
    for (var y = zone.top; y < zone.bottom; y += 6) {
      final y2 = y + 3 > zone.bottom ? zone.bottom : y + 3;
      canvas.drawLine(Offset(lx, y), Offset(lx, y2), dash);
    }

    // Clock-in ticks.
    void tick(double m, Color c) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x(m) - 1.5, 26, 3, 18),
          const Radius.circular(1.5),
        ),
        Paint()..color = c,
      );
    }

    for (final m in _onTime) {
      tick(m, onTime);
    }
    for (final m in _late) {
      tick(m, late);
    }

    // "Now" line.
    final nx = x(_now);
    canvas.drawRect(Rect.fromLTWH(nx - 1, 14, 2, 40), Paint()..color = now);
    _text(canvas, 'now', nx, 0, w, nowLabel, bold: true);

    // Time labels.
    _labels.forEach((m, t) => _text(canvas, t, x(m.toDouble()), 57, w, label));
  }

  void _text(
    Canvas canvas,
    String text,
    double cx,
    double y,
    double maxW,
    Color color, {
    bool bold = false,
  }) {
    final style = AppTheme.mono(fontSize: 10.5, color: color);
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: bold ? style.copyWith(fontWeight: FontWeight.w600) : style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final left = (cx - tp.width / 2).clamp(0.0, (maxW - tp.width).clamp(0.0, maxW));
    tp.paint(canvas, Offset(left, y));
  }

  @override
  bool shouldRepaint(covariant _ShiftRailPainter old) =>
      old.track != track ||
      old.onTime != onTime ||
      old.late != late ||
      old.now != now ||
      old.nowLabel != nowLabel ||
      old.label != label;
}
