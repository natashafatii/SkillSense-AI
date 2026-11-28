import 'package:skillsense_ai/constants/adaptive_colors.dart';
import 'package:skillsense_ai/widgets/pre_auth_button_style.dart';
import 'package:skillsense_ai/widgets/pointer_gesture_detector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../utils/responsive.dart';

class RoleSelectionScreenMobile extends StatelessWidget {
  final String? selectedRole;
  final Function(String) onRoleSelected;
  final VoidCallback onContinue;
  final VoidCallback onSignUpTap;
  final Animation<double> fadeAnimation;
  final Animation<Offset> slideAnimation;
  final bool isSignUpFlow;
  final String? bottomPromptText;
  final String? bottomLinkText;

  const RoleSelectionScreenMobile({
    super.key,
    required this.selectedRole,
    required this.onRoleSelected,
    required this.onContinue,
    required this.onSignUpTap,
    required this.fadeAnimation,
    required this.slideAnimation,
    this.isSignUpFlow = false,
    this.bottomPromptText,
    this.bottomLinkText,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.themeCanvas(Colors.white),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final double horizontalPadding = Responsive.getSpacing(
            context,
            mobile: 24,
            tablet: 40,
          );

          return SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // --- HERO HEADER ---
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            context.themeSurface(AppColors.mobileHeaderBgStart),
                            context.themeSurface(AppColors.mobileHeaderBgEnd),
                          ],
                        ),
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(32),
                          bottomRight: Radius.circular(32),
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPadding,
                            vertical: 40,
                          ),
                          child: Column(
                            children: [
                              // Logo + Wordmark
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  SvgPicture.asset(
                                    'assets/images/logo.svg',
                                    height: 28,
                                    width: 28,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'SkillSense AI',
                                    style: GoogleFonts.inter(
                                      color: context.themeForeground(
                                        AppColors.textDark,
                                      ),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.01,
                                    ),
                                  ),
                                  // Balance the logo width to center the text perfectly
                                  const SizedBox(
                                    width: 38,
                                  ), // 28 (logo width) + 10 (gap)
                                ],
                              ),
                              const SizedBox(height: 32),
                              // Eyebrow
                              Text(
                                AppConstants.roleEyebrow,
                                style: const TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  color: AppColors.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 16),
                              // Headline
                              Text(
                                AppConstants.roleTitle,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  color: context.themeForeground(
                                    AppColors.hrTextDark,
                                  ),
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 12),
                              // Subcopy
                              Text(
                                AppConstants.roleSubtitle,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  color: context.themeForeground(
                                    AppColors.hrTextGrey,
                                  ),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // --- WHITE BODY SECTION ---
                    FadeTransition(
                      opacity: fadeAnimation,
                      child: SlideTransition(
                        position: slideAnimation,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPadding,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 32),
                              Text(
                                AppConstants.selectRoleLabel,
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  color: context.themeForeground(
                                    AppColors.hrTextLight,
                                  ),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 16),
                              _MobileRoleCard(
                                title: "I'm hiring",
                                description:
                                    'Post roles, screen with AI, run voice interviews and get explained scores.',
                                icon: Icons.videocam_outlined,
                                isSelected: selectedRole == 'recruiter',
                                isHr: true,
                                onTap: () => onRoleSelected('recruiter'),
                              ),
                              const SizedBox(height: 16),
                              _MobileRoleCard(
                                title: "I'm looking for a job",
                                description:
                                    'Apply with one resume, take AI interviews, see your own feedback.',
                                icon: Icons.track_changes_rounded,
                                isSelected: selectedRole == 'job_seeker',
                                isHr: false,
                                onTap: () => onRoleSelected('job_seeker'),
                              ),
                              const SizedBox(height: 24),
                              // Info Box
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: context.themeSurface(
                                    AppColors.mobileInfoBg,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: EdgeInsets.only(top: 2),
                                      child: Icon(
                                        Icons.info_outline,
                                        size: 16,
                                        color: context.themeForeground(
                                          const Color(0xFF94A3B8),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        'Choose the role registered for your account. Each account has one role.',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: context.themeForeground(
                                            AppColors.hrTextGrey,
                                          ),
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // --- BOTTOM SECTION ---
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        8,
                        horizontalPadding,
                        24,
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                              decoration: BoxDecoration(
                                color: selectedRole == null
                                    ? AppColors.primary.withValues(alpha: 0.4)
                                    : null,
                                gradient: selectedRole == null
                                    ? null
                                    : PreAuthButtonStyle.roleGradient(
                                        selectedRole,
                                      ),
                                boxShadow: selectedRole != null
                                    ? PreAuthButtonStyle.roleGlow(selectedRole)
                                    : null,
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(28),
                                  onTap: selectedRole != null
                                      ? onContinue
                                      : null,
                                  child: Center(
                                    child: Text(
                                      selectedRole == 'recruiter'
                                          ? AppConstants.continueAsRecruiter
                                          : AppConstants.continueAsCandidate,
                                      style: GoogleFonts.inter(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                        letterSpacing: 0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextButton(
                            onPressed: () =>
                                Navigator.of(context).pushNamed('/admin/login'),
                            child: const Text('Admin sign in'),
                          ),
                          PointerGestureDetector(
                            onTap: onSignUpTap,
                            child: RichText(
                              text: TextSpan(
                                style: GoogleFonts.inter(
                                  color: context.themeForeground(
                                    AppColors.hrTextGrey,
                                  ),
                                  fontSize: 13,
                                ),
                                children: [
                                  TextSpan(
                                    text: bottomPromptText != null
                                        ? "$bottomPromptText "
                                        : (isSignUpFlow
                                              ? "${AppConstants.welcomeWebHaveAccount} "
                                              : "${AppConstants.noAccount} "),
                                  ),
                                  TextSpan(
                                    text:
                                        bottomLinkText ??
                                        (isSignUpFlow
                                            ? AppConstants.welcomeWebLoginLink
                                                  .trim()
                                            : AppConstants.signUp),
                                    style: GoogleFonts.inter(
                                      color: PreAuthButtonStyle.blue,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Add a small safe area at the very bottom
                          SafeArea(
                            top: false,
                            child: const SizedBox(height: 8),
                          ),
                        ],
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

class _MobileRoleCard extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final bool isSelected;
  final bool isHr;
  final VoidCallback onTap;

  const _MobileRoleCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.isSelected,
    required this.isHr,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color iconBg = isHr
        ? context.themeSurface(AppColors.mobileIconBgHr)
        : context.themeSurface(AppColors.mobileIconBgCandidate);
    final Color iconColor = isHr
        ? AppColors.mobileIconHr
        : AppColors.mobileIconCandidate;
    final Color borderColor = isSelected
        ? (isHr ? AppColors.mobileIconHr : AppColors.webRoleCandidate)
        : context.themeOutline(AppColors.webCardBorderUnselected);

    return PointerGestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.themeSurface(Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.mobileIconHr.withValues(alpha: 0.1),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon Tile
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 24),
            ),
            const SizedBox(width: 16),
            // Text Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2),
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.themeForeground(AppColors.hrTextDark),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: context.themeForeground(AppColors.hrTextGrey),
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Radio Button
            Container(
              margin: const EdgeInsets.only(top: 8),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? (isHr
                            ? AppColors.mobileIconHr
                            : AppColors.webRoleCandidate)
                      : context.themeOutline(AppColors.webCardBorderUnselected),
                  width: isSelected ? 6 : 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
