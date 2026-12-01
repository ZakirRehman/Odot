import 'package:flutter/material.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/presentation/widgets/odot_logo_mark.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.title,
    required this.body,
    required this.icon,
    this.showLivePreview = false,
  });

  final String title;
  final String body;
  final IconData icon;
  final bool showLivePreview;
}

/// 3-card translucent frosted-glass onboarding tour rendered above the main
/// canvas on first launch (or when replayed from the `•••` menu).
class OnboardingGlassTour extends StatefulWidget {
  const OnboardingGlassTour({
    super.key,
    required this.theme,
    required this.capabilities,
    required this.onComplete,
    this.onTapFeedback,
  });

  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final VoidCallback onComplete;
  final VoidCallback? onTapFeedback;

  static const List<_OnboardingSlide> _slides = [
    _OnboardingSlide(
      title: 'Single-Canvas Focus',
      body:
          'One living card per profile. Write, tap Done, and keep your day uncluttered.',
      icon: Icons.crop_portrait_rounded,
    ),
    _OnboardingSlide(
      title: 'Pin to Lock Screen (● Live)',
      body:
          'Tap Go Live to pin your active note onto your Lock Screen and Home Screen.',
      icon: Icons.bolt_rounded,
      showLivePreview: true,
    ),
    _OnboardingSlide(
      title: 'Instant Logical Voice & 100% Local',
      body:
          'Launch voice from your Lock Screen or Quick Settings—spoken thoughts auto-clean into crisp notes, stored privately on your device.',
      icon: Icons.graphic_eq_rounded,
    ),
  ];

  @override
  State<OnboardingGlassTour> createState() => _OnboardingGlassTourState();
}

class _OnboardingGlassTourState extends State<OnboardingGlassTour> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextOrFinish() {
    widget.onTapFeedback?.call();
    if (_pageIndex < OnboardingGlassTour._slides.length - 1) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _pageController.jumpToPage(_pageIndex + 1);
      } else {
        _pageController.animateToPage(
          _pageIndex + 1,
          duration: const Duration(milliseconds: 360),
          curve: OdotSpringCurve(),
        );
      }
    } else {
      widget.onComplete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final caps = widget.capabilities;
    final isLast = _pageIndex == OnboardingGlassTour._slides.length - 1;

    return Positioned.fill(
      key: const ValueKey('onboarding_glass_tour'),
      child: Material(
        color: Colors.black.withValues(alpha: 0.42),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: OdotGlassSurface(
                  borderRadius: BorderRadius.circular(28),
                  blurSigma: 24,
                  borderWidth: 1.2,
                  capabilities: caps,
                  baseTint: theme.sheetBackgroundTint,
                  gradientColors: [
                    theme.cardGradientTopLeft,
                    theme.cardGradientBottomRight,
                  ],
                  legacyFallbackColors: [
                    theme.sheetBackgroundTint,
                    theme.sheetBackgroundTint,
                  ],
                  borderColors: [
                    theme.cardBorderTopLeft,
                    theme.sheetBorderColor,
                  ],
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top bar: OdotLogoMark + Skip pill
                      Row(
                        children: [
                          OdotLogoMark(
                            size: 24,
                            isLive: OnboardingGlassTour
                                ._slides[_pageIndex].showLivePreview,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Welcome to odot',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: theme.secondaryInk,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            key: const ValueKey('onboarding_skip_button'),
                            onTap: () {
                              widget.onTapFeedback?.call();
                              widget.onComplete();
                            },
                            child: OdotGlassSurface(
                              borderRadius: BorderRadius.circular(999),
                              enableBlur: false,
                              capabilities: caps,
                              gradientColors: [
                                theme.buttonFrostTopLeft,
                                theme.buttonFrostBottomRight,
                              ],
                              borderColors: [
                                theme.buttonBorderTopLeft,
                                theme.buttonBorderBottomRight,
                              ],
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: Text(
                                'Skip',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: theme.primaryInk,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // 3-card PageView
                      SizedBox(
                        height: 236,
                        child: PageView.builder(
                          controller: _pageController,
                          itemCount: OnboardingGlassTour._slides.length,
                          onPageChanged: (index) {
                            setState(() => _pageIndex = index);
                          },
                          itemBuilder: (context, index) {
                            final slide = OnboardingGlassTour._slides[index];
                            return Center(
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [
                                        OdotGlassPalette.royalPurple
                                            .withValues(alpha: 0.42),
                                        OdotGlassPalette.electricViolet
                                            .withValues(alpha: 0.30),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: slide.showLivePreview
                                          ? OdotGlassPalette.studioCrimson
                                              .withValues(alpha: 0.72)
                                          : theme.cardBorderTopLeft,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Icon(
                                    slide.icon,
                                    size: 24,
                                    color: slide.showLivePreview
                                        ? OdotGlassPalette.studioCrimson
                                        : theme.primaryInk,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  slide.title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: theme.primaryInk,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  slide.body,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.45,
                                    color: theme.secondaryInk,
                                  ),
                                ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Animated page dots echoing the 3 ascending ODOT dots
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List.generate(
                          OnboardingGlassTour._slides.length,
                          (index) {
                            final active = index == _pageIndex;
                            final baseDiameter = 6.0 + (index * 1.5);
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: OdotSpringCurve(),
                              margin: const EdgeInsets.symmetric(horizontal: 5),
                              width: active ? baseDiameter + 10 : baseDiameter,
                              height: baseDiameter,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                color: active
                                    ? (index == 2
                                        ? OdotGlassPalette.orchidMagenta
                                        : OdotGlassPalette.electricViolet)
                                    : theme.secondaryInk
                                        .withValues(alpha: 0.35),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Next / Start Writing CTA
                      GestureDetector(
                        key: const ValueKey('onboarding_next_button'),
                        onTap: _nextOrFinish,
                        child: OdotGlassSurface(
                          height: 48,
                          enableBlur: false,
                          capabilities: caps,
                          borderRadius: BorderRadius.circular(999),
                          baseTint: theme.donePillBaseTint,
                          gradientColors: [
                            theme.donePillTopLeft,
                            theme.donePillBottomRight,
                          ],
                          borderColors: [
                            theme.donePillBorderTopLeft,
                            theme.donePillBorderBottomRight,
                          ],
                          child: Center(
                            child: Text(
                              isLast ? 'Start Writing' : 'Next',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: theme.buttonInk,
                              ),
                            ),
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
      ),
    );
  }
}
