import 'package:skillsense_ai/constants/adaptive_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../services/auth_service.dart';
import '../../services/role_home_route.dart';
import '../login/login_screen.dart';
import 'verification_error_message.dart';

/// Email verification code input screen.
///
/// Shown after signup to collect the 6-digit OTP that Clerk emailed.
/// Used by both native (clerk_flutter) and web (clerk-js) paths — the
/// [AuthService.verifySignUpCode] method delegates to the correct
/// platform backend.
class EmailVerificationScreen extends StatefulWidget {
  final String email;
  final String role;
  final bool isSignIn;
  final bool returnOnSuccess;

  const EmailVerificationScreen({
    super.key,
    required this.email,
    required this.role,
  }) : isSignIn = false,
       returnOnSuccess = false;

  const EmailVerificationScreen.signIn({
    super.key,
    required this.email,
    required this.role,
    this.returnOnSuccess = false,
  }) : isSignIn = true;

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen>
    with SingleTickerProviderStateMixin {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());
  bool _isLoading = false;
  bool _codeVerified = false;
  bool _isResending = false;
  String? _error;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  bool get _isRecruiter => widget.role.toUpperCase() == 'RECRUITER';
  Color get _accentColor =>
      _isRecruiter ? const Color(0xFF2563EB) : const Color(0xFF0FB89B);
  Color get _accentDarkColor =>
      _isRecruiter ? const Color(0xFF1D4ED8) : const Color(0xFF0D9F86);

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    // Auto-focus the first field.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[0].requestFocus();
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _code => _controllers.map((c) => c.text).join();

  Future<void> _verify() async {
    if (_isLoading || _isResending) return;
    final code = _code;
    if (!_codeVerified && code.length != 6) {
      setState(() => _error = 'Please enter the 6-digit code.');
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      if (_codeVerified) {
        // Retry backend provisioning without submitting an already-used code.
      } else if (widget.isSignIn) {
        await AuthService.verifySignInCode(code);
        _codeVerified = true;
      } else {
        await AuthService.verifySignUpCode(code);
        _codeVerified = true;
      }
      await AuthService.fetchCurrentUser();
      if (!mounted) return;
      if (widget.returnOnSuccess) {
        Navigator.of(context).pop(true);
        return;
      }
      _snack(
        widget.isSignIn
            ? 'Device verified. Signing you in…'
            : 'Email verified! Redirecting…',
      );
      // Navigate to the onboarding walkthrough for first-time users.
      // The onboarding flow will navigate to the dashboard/home on
      // completion and mark the user as onboarded.
      Navigator.of(context).pushNamedAndRemoveUntil(
        homeRouteForRole(AuthService.getUserRole()),
        (_) => false,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Email verification failed.');
      if (mounted) {
        if (widget.isSignIn && e is RoleMismatchException) {
          Navigator.of(context).pop(e);
          return;
        }
        setState(() {
          _error = verificationErrorMessage(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _resendCode() async {
    if (_isResending || _isLoading || _codeVerified) return;
    setState(() {
      _isResending = true;
      _error = null;
    });
    try {
      if (widget.isSignIn) {
        await AuthService.resendSignInCode();
      } else {
        await AuthService.resendSignUpCode();
      }
      if (!mounted) return;
      for (final controller in _controllers) {
        controller.clear();
      }
      _focusNodes.first.requestFocus();
      _snack('A new verification code has been sent.');
    } catch (e) {
      if (kDebugMode) debugPrint('Resend verification code failed.');
      if (mounted) {
        setState(() {
          _error = verificationErrorMessage(e);
        });
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: GoogleFonts.publicSans(fontWeight: FontWeight.w500),
        ),
        backgroundColor: _accentColor,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _onCodeChanged(int index, String value) {
    if (value.length == 1 && index < 5) {
      _focusNodes[index + 1].requestFocus();
    }
    if (_error != null) setState(() => _error = null);
  }

  // Navigation / special keys that have no meaning in a single-digit
  // text field but can trigger Flutter's editable.dart assertions on web.
  static final _ignoredKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.pageUp,
    LogicalKeyboardKey.pageDown,
    LogicalKeyboardKey.home,
    LogicalKeyboardKey.end,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  KeyEventResult _onKeyDown(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _controllers[index].text.isEmpty &&
        index > 0) {
      _focusNodes[index - 1].requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isWeb = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      backgroundColor: isWeb
          ? context.themeCanvas(const Color(0xFFF8FAFC))
          : context.themeCanvas(Colors.white),
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              padding: EdgeInsets.all(isWeb ? 32 : 12),
              decoration: BoxDecoration(
                color: context.themeSurface(Colors.white),
                borderRadius: BorderRadius.circular(20),
                boxShadow: isWeb
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Animated envelope icon ──────────────────────────
                  ScaleTransition(
                    scale: _pulseAnimation,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [_accentColor, _accentDarkColor],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: _accentColor.withValues(alpha: 0.3),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.mark_email_read_rounded,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),

                  // ── Title / Headline ────────────────────────────────
                  Text(
                    'Check your email',
                    style: GoogleFonts.publicSans(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: _accentColor,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // ── Subtitle ────────────────────────────────────────
                  RichText(
                    textAlign: TextAlign.center,
                    text: TextSpan(
                      style: GoogleFonts.publicSans(
                        fontSize: 14,
                        color: context.themeForeground(const Color(0xFF6B7280)),
                        height: 1.5,
                      ),
                      children: [
                        const TextSpan(
                          text: 'We sent a verification code to\n',
                        ),
                        TextSpan(
                          text: widget.email,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: _accentColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),

                  // ── 6-digit code input ──────────────────────────────
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final gap = constraints.maxWidth < 328 ? 6.0 : 8.0;
                      final width = ((constraints.maxWidth - 5 * gap) / 6)
                          .clamp(0.0, 48.0);
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(6, (i) {
                          return Container(
                            width: width,
                            height:
                                MediaQuery.textScalerOf(context).scale(22) + 24,
                            margin: EdgeInsets.only(right: i < 5 ? gap : 0),
                            child: Focus(
                              onKeyEvent: (node, e) {
                                // Swallow navigation keys to prevent the
                                // Flutter editable.dart assertion crash on web.
                                if (_ignoredKeys.contains(e.logicalKey)) {
                                  return KeyEventResult.handled;
                                }
                                return _onKeyDown(i, e);
                              },
                              child: TextField(
                                controller: _controllers[i],
                                focusNode: _focusNodes[i],
                                readOnly:
                                    _isLoading || _isResending || _codeVerified,
                                textInputAction: i == 5
                                    ? TextInputAction.done
                                    : TextInputAction.next,
                                onSubmitted: i == 5 ? (_) => _verify() : null,
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                maxLength: 1,
                                style: GoogleFonts.publicSans(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: context.themeForeground(
                                    const Color(0xFF1A1A2E),
                                  ),
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                  filled: true,
                                  fillColor: context.themeSurface(
                                    const Color(0xFFF3F4F6),
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: context.themeOutline(
                                        const Color(0xFFE5E7EB),
                                      ),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: context.themeOutline(
                                        const Color(0xFFE5E7EB),
                                      ),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: _accentColor,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                onChanged: (v) => _onCodeChanged(i, v),
                              ),
                            ),
                          );
                        }),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // ── Error message ───────────────────────────────────
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: context.themeSurface(const Color(0xFFFEE2E2)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: Color(0xFFDC2626),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _error!,
                              style: GoogleFonts.publicSans(
                                fontSize: 13,
                                color: const Color(0xFFDC2626),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 24),

                  // ── Verify button with gradient ─────────────────────
                  Container(
                    width: double.infinity,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [_accentColor, _accentDarkColor],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: _accentColor.withValues(alpha: 0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      onPressed: _isLoading || _isResending ? null : _verify,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(
                              widget.isSignIn
                                  ? 'Verify and Sign In'
                                  : 'Verify Email',
                              style: GoogleFonts.publicSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── Resend / back link ──────────────────────────────
                  TextButton(
                    onPressed: _isResending || _isLoading || _codeVerified
                        ? null
                        : _resendCode,
                    child: Text(
                      _isResending ? 'Sending…' : 'Resend code',
                      style: GoogleFonts.publicSans(
                        fontSize: 13,
                        color: _accentColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                          builder: (_) => LoginScreen(
                            selectedRole: widget.isSignIn
                                ? AuthService.expectedLoginRole
                                : widget.role,
                          ),
                        ),
                      );
                    },
                    child: Text(
                      'Back to Sign In',
                      style: GoogleFonts.publicSans(
                        fontSize: 13,
                        color: _accentColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
