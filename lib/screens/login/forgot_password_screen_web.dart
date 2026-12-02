import 'package:skillsense_ai/constants/adaptive_colors.dart';
import '../../widgets/pre_auth_button_style.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../services/auth_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/web_auth_left_panel.dart';

class ForgotPasswordScreenWeb extends StatefulWidget {
  final VoidCallback onBack;
  final void Function(String email) onSend;

  const ForgotPasswordScreenWeb({
    super.key,
    required this.onBack,
    required this.onSend,
  });

  @override
  State<ForgotPasswordScreenWeb> createState() =>
      _ForgotPasswordScreenWebState();
}

class _ForgotPasswordScreenWebState extends State<ForgotPasswordScreenWeb> {
  final TextEditingController _emailController = TextEditingController();
  final FocusNode _emailFocus = FocusNode();
  bool _isLoading = false;
  String? _errorMessage;

  bool _isValidEmail(String value) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  }

  @override
  void initState() {
    super.initState();
    _emailFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      setState(
        () => _errorMessage = 'Enter the email address on your account.',
      );
      return;
    }
    if (!_isValidEmail(email)) {
      setState(() => _errorMessage = 'Enter a valid email address.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await AuthService.requestPasswordReset(email);
      if (mounted) widget.onSend(email);
    } catch (e) {
      if (mounted) {
        final error = e.toString().toLowerCase();
        final accountNotFound =
            error.contains('form_identifier_not_found') ||
            error.contains("couldn't find your account") ||
            error.contains("couldn't find an account");
        setState(() {
          _errorMessage = accountNotFound
              ? "Couldn't find an account with that email address. Please check and try again."
              : 'Unable to send the reset code. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.themeCanvas(Colors.white),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final showLeftPanel = constraints.maxWidth >= Responsive.mobileMax;
          final double horizontalPadding = Responsive.getSpacing(
            context,
            mobile: 24,
            tablet: 32,
            desktop: 32,
          );

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Stack(
                  children: [
                    // ── BACKGROUND ─────────────────────────────────────────
                    if (showLeftPanel)
                      const Positioned.fill(child: WebAuthBackground()),

                    // ── CONTENT ────────────────────────────────────────────
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: Responsive.webLayoutMaxWidth,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // LEFT PANEL (shared widget)
                            if (showLeftPanel)
                              WebAuthLeftPanel(
                                eyebrow: AppConstants.forgotWebEyebrow,
                                headline: AppConstants.forgotWebHeadline,
                                body: AppConstants.forgotWebBody,
                                point1: AppConstants.forgotWebPoint1,
                                point2: AppConstants.forgotWebPoint2,
                                point3: AppConstants.forgotWebPoint3,
                              ),

                            // RIGHT PANEL
                            Expanded(
                              flex: 1,
                              child: Center(
                                child: SingleChildScrollView(
                                  physics: const ClampingScrollPhysics(),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: 40,
                                      horizontal: horizontalPadding,
                                    ),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: Responsive
                                            .rightPanelContentMaxWidth,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            AppConstants.forgotWebRightTitle,
                                            style: GoogleFonts.inter(
                                              fontSize: showLeftPanel ? 32 : 28,
                                              fontWeight: FontWeight.w800,
                                              color: context.themeForeground(
                                                const Color(0xFF0F172A),
                                              ),
                                              letterSpacing: -0.01,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            AppConstants.forgotWebRightSubtitle,
                                            style: GoogleFonts.inter(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w400,
                                              color: context.themeForeground(
                                                const Color(0xFF64748B),
                                              ),
                                              height: 1.5,
                                            ),
                                          ),
                                          const SizedBox(height: 32),

                                          // Email field
                                          WebAuthFieldLabel(
                                            label: AppConstants
                                                .forgotWebEmailLabel,
                                          ),
                                          const SizedBox(height: 8),
                                          WebAuthTextField(
                                            controller: _emailController,
                                            focusNode: _emailFocus,
                                            hintText:
                                                AppConstants.forgotWebEmailHint,
                                            keyboardType:
                                                TextInputType.emailAddress,
                                          ),
                                          if (_errorMessage != null) ...[
                                            const SizedBox(height: 10),
                                            Text(
                                              _errorMessage!,
                                              textAlign: TextAlign.start,
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                                color: context.themeForeground(
                                                  const Color(0xFFDC2626),
                                                ),
                                                height: 1.5,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 28),

                                          // Send button
                                          SizedBox(
                                            width: double.infinity,
                                            height: 50,
                                            child: ElevatedButton(
                                              onPressed: _isLoading
                                                  ? null
                                                  : _submit,
                                              style: PreAuthButtonStyle.active(
                                                ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      AppColors.webLoginButton,
                                                  foregroundColor: Colors.white,
                                                  elevation: 0,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          25,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                              child: _isLoading
                                                  ? const SizedBox(
                                                      width: 20,
                                                      height: 20,
                                                      child:
                                                          CircularProgressIndicator(
                                                            color: Colors.white,
                                                            strokeWidth: 2,
                                                          ),
                                                    )
                                                  : Text(
                                                      AppConstants
                                                          .forgotWebButton,
                                                      style: GoogleFonts.inter(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(height: 20),

                                          // Back link
                                          Center(
                                            child: TextButton(
                                              onPressed: widget.onBack,
                                              child: Text.rich(
                                                TextSpan(
                                                  style: GoogleFonts.inter(
                                                    fontSize: 13,
                                                    color: context
                                                        .themeForeground(
                                                          const Color(
                                                            0xFF64748B,
                                                          ),
                                                        ),
                                                  ),
                                                  children: [
                                                    TextSpan(
                                                      text: AppConstants
                                                          .forgotWebRemembered,
                                                    ),
                                                    TextSpan(
                                                      text: AppConstants
                                                          .forgotWebBackLink,
                                                      style: GoogleFonts.inter(
                                                        color: context
                                                            .themeForeground(
                                                              AppColors
                                                                  .webLoginButton,
                                                            ),
                                                        decoration:
                                                            TextDecoration.underline,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
