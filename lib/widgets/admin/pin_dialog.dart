import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/zenda_ui.dart';

/// Manager dialog to set, reset or remove a person's sign-in PIN (attendees
/// sign in with their ID number + this PIN).
///
/// [kind] is `worker` / `teacher` / `student`; [personId] is the person's
/// document id. [hasPin] offers "Remove PIN"; pass `null` when it is unknown
/// (the person models don't read `pinHash` yet) — removing a PIN that isn't
/// there is a harmless no-op.
///
/// Resolves to `true` when a PIN was set, `false` when it was removed and
/// `null` when the dialog was cancelled.
Future<bool?> showSetPinDialog(
  BuildContext context, {
  required String kind,
  required String personId,
  required String name,
  bool? hasPin,
}) {
  return showDialog<bool>(
    context: context,
    builder:
        (_) => _PinDialog(
          kind: kind,
          personId: personId,
          name: name,
          canRemove: hasPin ?? true,
          messenger: ScaffoldMessenger.maybeOf(context),
        ),
  );
}

class _PinDialog extends StatefulWidget {
  final String kind;
  final String personId;
  final String name;
  final bool canRemove;
  final ScaffoldMessengerState? messenger;

  const _PinDialog({
    required this.kind,
    required this.personId,
    required this.name,
    required this.canRemove,
    required this.messenger,
  });

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _pinError;
  String? _confirmError;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _toast(String text) {
    widget.messenger?.showSnackBar(SnackBar(content: Text(text)));
  }

  String _errorText(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _save() async {
    if (_busy) return;
    final pin = _pin.text.trim();
    setState(() {
      _pinError = AuthService.looksLikePin(pin) ? null : '4 to 6 digits';
      _confirmError =
          _pinError == null && _confirm.text.trim() != pin
              ? "PINs don't match"
              : null;
    });
    if (_pinError != null || _confirmError != null) return;

    setState(() => _busy = true);
    try {
      await AuthService.setAttendeePin(
        kind: widget.kind,
        personId: widget.personId,
        pin: pin,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
      _toast('PIN set');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(_errorText(e));
    }
  }

  Future<void> _remove() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AuthService.clearAttendeePin(
        kind: widget.kind,
        personId: widget.personId,
      );
      if (!mounted) return;
      Navigator.pop(context, false);
      _toast('PIN removed');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(_errorText(e));
    }
  }

  InputDecoration _decoration(String label, String? error, {Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      errorText: error,
      suffixIcon: suffix,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final digits = AppTheme.mono(
      fontSize: 16,
      color: s.onSurface,
    ).copyWith(letterSpacing: 2);
    final formatters = <TextInputFormatter>[
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];

    return AlertDialog(
      title: Text(
        'Sign-in PIN · ${widget.name}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'They sign in with their ID and this PIN.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: zMeta(context),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _pin,
                autofocus: true,
                enabled: !_busy,
                obscureText: _obscure,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: formatters,
                style: digits,
                decoration: _decoration(
                  'PIN',
                  _pinError,
                  suffix: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(56, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                      child: Text(_obscure ? 'Show' : 'Hide'),
                    ),
                  ),
                ),
                onChanged: (_) {
                  if (_pinError != null) setState(() => _pinError = null);
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _confirm,
                enabled: !_busy,
                obscureText: _obscure,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: formatters,
                style: digits,
                decoration: _decoration('Confirm PIN', _confirmError),
                onChanged: (_) {
                  if (_confirmError != null) {
                    setState(() => _confirmError = null);
                  }
                },
                onSubmitted: (_) => _save(),
              ),
              if (widget.canRemove) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _busy ? null : _remove,
                    style: TextButton.styleFrom(
                      foregroundColor: s.error,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('Remove PIN'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving…' : 'Save'),
        ),
      ],
    );
  }
}
