import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/library_service.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/download_app_modal.dart';
import 'auth_screen.dart';
import 'workspace_screen.dart';

class LandingScreen extends StatefulWidget {
  const LandingScreen({super.key});

  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _howKey = GlobalKey();
  final GlobalKey _featuresKey = GlobalKey();
  bool _busyDemo = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        alignment: 0.05,
      );
    }
  }

  void _openAuth({bool register = false}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AuthScreen(initialRegister: register)),
    );
  }

  Future<void> _openDemoMatter() async {
    if (_busyDemo) return;
    setState(() => _busyDemo = true);
    try {
      await AuthService.instance.continueAsGuest();
      await LibraryService.instance.ensureSeedForCurrentOwner();
      final matters = LibraryService.instance.visibleMatters;
      if (mounted && matters.isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => WorkspaceScreen(matter: matters.first),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyDemo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final bg = isDark ? const Color(0xFF0B1120) : const Color(0xFFF5F7FB);
    final ink = isDark ? const Color(0xFFEEF2FB) : const Color(0xFF0F1B33);
    final soft = isDark ? const Color(0xFFB3BFD4) : const Color(0xFF475569);
    final muted = isDark ? const Color(0xFF8B98B1) : const Color(0xFF536176);
    final card = isDark ? const Color(0xB2111A2E) : const Color(0xC7FFFFFF);
    final cardSolid = isDark ? const Color(0xFF111A2E) : Colors.white;
    final border = isDark ? const Color(0x2494A3B8) : const Color(0x140F172A);
    final borderStrong = isDark
        ? const Color(0x3D94A3B8)
        : const Color(0x240F172A);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          // Aurora backdrop image + subtle 56px grid matching landing.css
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 920,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black, Colors.black, Colors.transparent],
                      stops: [0.0, 0.55, 1.0],
                    ).createShader(rect),
                    blendMode: BlendMode.dstIn,
                    child: Image.asset(
                      isDark
                          ? 'assets/bg/aurora-dark.jpg'
                          : 'assets/bg/aurora-light.jpg',
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                  CustomPaint(
                    painter: _LandingGridPainter(
                      color: isDark
                          ? const Color(0x0F94A3B8)
                          : const Color(0x0D0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 960;
                return SingleChildScrollView(
                  controller: _scroll,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 24 : 16,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildNav(wide, ink, soft, card, border),
                            SizedBox(height: wide ? 44 : 28),
                            _buildHero(
                              wide,
                              ink,
                              soft,
                              muted,
                              card,
                              cardSolid,
                              border,
                              borderStrong,
                              isDark,
                            ),
                            SizedBox(height: wide ? 76 : 48),
                            _buildHow(wide, ink, soft, card, border, isDark),
                            SizedBox(height: wide ? 80 : 52),
                            _buildFeatures(
                              wide,
                              ink,
                              soft,
                              card,
                              border,
                              isDark,
                            ),
                            SizedBox(height: wide ? 64 : 44),
                            _buildBottomCta(wide),
                            const SizedBox(height: 44),
                            _buildFooter(ink, soft, border),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNav(bool wide, Color ink, Color soft, Color card, Color border) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 10, wide ? 12 : 10, 10),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.12),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Keep the nav on one line on phones: shorten labels and trim
              // padding instead of overflowing on narrow screens.
              final compact = constraints.maxWidth < 520;
              final micro = constraints.maxWidth < 340;
              return Row(
                children: [
                  BrandMark(size: compact ? 30 : 34),
                  SizedBox(width: compact ? 8 : 10),
                  if (!micro)
                    Text(
                      'Briefly',
                      style: TextStyle(
                        fontFamily: 'Plus Jakarta Sans',
                        fontSize: compact ? 17 : 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ink,
                      ),
                    ),
                  if (wide) ...[
                    const SizedBox(width: 16),
                    TextButton(
                      onPressed: () => _scrollTo(_howKey),
                      child: Text(
                        'How it works',
                        style: TextStyle(
                          color: soft,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _scrollTo(_featuresKey),
                      child: Text(
                        'Features',
                        style: TextStyle(
                          color: soft,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    tooltip: context.isDark
                        ? 'Switch to light mode'
                        : 'Switch to dark mode',
                    onPressed: () => ThemeController.instance.toggle(),
                    padding: compact ? EdgeInsets.zero : null,
                    constraints: compact
                        ? const BoxConstraints.tightFor(width: 36, height: 36)
                        : null,
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: border),
                      ),
                    ),
                    icon: Icon(
                      context.isDark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                      size: 18,
                      color: soft,
                    ),
                  ),
                  SizedBox(width: compact ? 2 : 6),
                  DownloadAppButton(compact: compact, iconOnly: compact),
                  SizedBox(width: compact ? 2 : 6),
                  TextButton(
                    onPressed: () => _openAuth(),
                    style: compact
                        ? TextButton.styleFrom(
                            minimumSize: const Size(44, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          )
                        : null,
                    child: Text(
                      'Sign in',
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w600,
                        fontSize: compact ? 13 : 14,
                      ),
                    ),
                  ),
                  SizedBox(width: compact ? 4 : 6),
                  _GradientButton(
                    onTap: () => _openAuth(register: true),
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 11 : 16,
                      vertical: compact ? 9 : 10,
                    ),
                    borderRadius: 12,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          compact ? 'Sign up' : 'Create account',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: compact ? 13 : 13.5,
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHero(
    bool wide,
    Color ink,
    Color soft,
    Color muted,
    Color card,
    Color cardSolid,
    Color border,
    Color borderStrong,
    bool isDark,
  ) {
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF22C55E).withValues(alpha: 0.4),
                      blurRadius: 6,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'New · Pinch search for every matter',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: soft,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          'Read the record.\nMap the case.',
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            fontSize: wide ? 58 : 38,
            height: 1.04,
            letterSpacing: -2.2,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        ShaderMask(
          shaderCallback: (bounds) =>
              (isDark ? AppTheme.darkTextGradient : AppTheme.textGradient)
                  .createShader(bounds),
          child: Text(
            'Keep the cite.',
            style: TextStyle(
              fontFamily: 'Plus Jakarta Sans',
              fontSize: wide ? 58 : 38,
              height: 1.06,
              letterSpacing: -2.2,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Text(
            'Open PDFs beside an infinite workspace. Clip the passages that matter, tag them, and jump back to the page. Share the whole matter with co-counsel when you are ready.',
            style: TextStyle(fontSize: 17, height: 1.62, color: soft),
          ),
        ),
        const SizedBox(height: 28),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _GradientButton(
              onTap: () => _openAuth(register: true),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              borderRadius: 14,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Get started free',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: _busyDemo ? null : _openDemoMatter,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppTheme.brandGradient,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _busyDemo ? 'Opening demo…' : 'Try the demo',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: () => AuthService.instance.continueAsGuest(),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Continue on this device without an account',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: soft,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.arrow_forward_rounded, size: 14, color: soft),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            for (final item in const [
              'No install',
              'Works offline',
              'Private by default',
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: Color(0xFF22C55E),
                  ),
                  const SizedBox(width: 6),
                  Text(item, style: TextStyle(fontSize: 13, color: muted)),
                ],
              ),
          ],
        ),
      ],
    );

    final preview = _buildPreviewCard(
      ink,
      soft,
      muted,
      card,
      cardSolid,
      border,
      borderStrong,
      isDark,
    );

    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [copy, const SizedBox(height: 40), preview],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 10, child: copy),
          const SizedBox(width: 48),
          Expanded(flex: 10, child: preview),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(
    Color ink,
    Color soft,
    Color muted,
    Color card,
    Color cardSolid,
    Color border,
    Color borderStrong,
    bool isDark,
  ) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            color: cardSolid,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderStrong),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.65)
                    : const Color(0xFF1E2963).withValues(alpha: 0.24),
                blurRadius: 60,
                offset: const Offset(0, 26),
              ),
              BoxShadow(
                color: isDark
                    ? const Color(0x0F94A3B8)
                    : Colors.white.withValues(alpha: 0.45),
                spreadRadius: 8,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: border)),
                  ),
                  child: Row(
                    children: [
                      _dot(const Color(0xFFF87171)),
                      const SizedBox(width: 6),
                      _dot(const Color(0xFFFBBF24)),
                      const SizedBox(width: 6),
                      _dot(const Color(0xFF34D399)),
                      const SizedBox(width: 12),
                      Text(
                        'Smith v. Apex · matter',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: soft,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'p. 14 of 86',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 11,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            border: Border(right: BorderSide(color: border)),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                isDark
                                    ? const Color(0x990F1728)
                                    : const Color(0xB3F8FAFC),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SUPPLY AGREEMENT · §9.1',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: context.accent,
                                ),
                              ),
                              const SizedBox(height: 12),
                              RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    fontFamily: 'Source Serif 4',
                                    fontSize: 14.5,
                                    height: 1.6,
                                    color: ink,
                                  ),
                                  children: [
                                    const TextSpan(
                                      text: 'Indemnity shall not exceed the fees paid in the twelve months preceding the claim, except in cases of ',
                                    ),
                                    TextSpan(
                                      text: 'gross negligence or willful misconduct',
                                      style: TextStyle(
                                        backgroundColor: isDark
                                            ? const Color(0x73FACC15)
                                            : const Color(0xFFFDE047),
                                      ),
                                    ),
                                    const TextSpan(text: '.'),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _skelLine(0.9),
                              const SizedBox(height: 9),
                              _skelLine(0.75),
                              const SizedBox(height: 9),
                              _skelLine(0.82),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 10,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _PreviewConnectorPainter(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _previewNoteCard(
                                    tag: 'HOT',
                                    tagColor: isDark
                                        ? const Color(0xFFFDBA74)
                                        : const Color(0xFFC2410C),
                                    accent: const Color(0xFFF97316),
                                    body: 'Cap does not apply to willful misconduct.',
                                    bg: cardSolid,
                                    ink: ink,
                                    border: border,
                                  ),
                                  const SizedBox(height: 20),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 18),
                                    child: _previewNoteCard(
                                      tag: 'FOLLOW UP',
                                      tagColor: isDark
                                          ? const Color(0xFFA5B4FC)
                                          : const Color(0xFF4F46E5),
                                      accent: const Color(0xFF6366F1),
                                      body: 'Confirm notice period in §12.4 against the complaint.',
                                      bg: cardSolid,
                                      ink: ink,
                                      border: border,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: -16,
          right: 22,
          child: _floatingChip(
            Icons.unfold_less_rounded,
            '4 matches · 2 pages',
            card,
            borderStrong,
            ink,
          ),
        ),
        Positioned(
          bottom: -16,
          left: -12,
          child: _floatingChip(
            Icons.link_rounded,
            'Linked passage',
            card,
            borderStrong,
            ink,
          ),
        ),
      ],
    );
  }

  Widget _dot(Color c) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );

  Widget _skelLine(double factor) => FractionallySizedBox(
    widthFactor: factor,
    child: Container(
      height: 8,
      decoration: BoxDecoration(
        color: const Color(0x2864748B),
        borderRadius: BorderRadius.circular(999),
      ),
    ),
  );

  Widget _previewNoteCard({
    required String tag,
    required Color tagColor,
    required Color accent,
    required String body,
    required Color bg,
    required Color ink,
    required Color border,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tag,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: tagColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(body, style: TextStyle(fontSize: 13, height: 1.45, color: ink)),
        ],
      ),
    );
  }

  Widget _floatingChip(
    IconData icon,
    String label,
    Color card,
    Color borderStrong,
    Color ink,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderStrong),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: context.accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHow(
    bool wide,
    Color ink,
    Color soft,
    Color card,
    Color border,
    bool isDark,
  ) {
    const steps = [
      (
        '1',
        'Open the PDF',
        'Drop in a complaint, contract, or production. Read it like a document, not a gallery.',
      ),
      (
        '2',
        'Clip what matters',
        'Select text, choose a color, drop a card on the canvas. The page stays one click away.',
      ),
      (
        '3',
        'Share the matter',
        'Send the workspace to a colleague with a Briefly account. They see it as you left it.',
      ),
    ];
    return Column(
      key: _howKey,
      children: [
        _kicker('How it works', isDark),
        const SizedBox(height: 12),
        Text(
          'From the record to the brief in three moves',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            fontSize: wide ? 36 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.1,
            color: ink,
          ),
        ),
        const SizedBox(height: 36),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                Expanded(child: _stepCard(steps[i], ink, soft, card, border)),
                if (i < steps.length - 1) const SizedBox(width: 18),
              ],
            ],
          )
        else
          Column(
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                _stepCard(steps[i], ink, soft, card, border),
                if (i < steps.length - 1) const SizedBox(height: 14),
              ],
            ],
          ),
      ],
    );
  }

  Widget _stepCard(
    (String, String, String) step,
    Color ink,
    Color soft,
    Color card,
    Color border,
  ) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppTheme.brandGradient,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.brand.withValues(alpha: 0.4),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Text(
              step.$1,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            step.$2,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.$3,
            style: TextStyle(fontSize: 14.5, height: 1.6, color: soft),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatures(
    bool wide,
    Color ink,
    Color soft,
    Color card,
    Color border,
    bool isDark,
  ) {
    const features = [
      (
        Icons.content_paste_search_rounded,
        'Clip from the record',
        'Select text in the PDF and pin excerpts to the workspace, each with a live link back to its page.',
        true,
      ),
      (
        Icons.unfold_less_rounded,
        'Pinch search',
        'Squeeze a document down to every match. The rest folds away like paper.',
        false,
      ),
      (
        Icons.edit_note_rounded,
        'Think on the canvas',
        'Notes, ink and cards so the theory of the case sits next to the evidence.',
        false,
      ),
      (
        Icons.link_rounded,
        'Linked passages',
        'Connect testimony to the contract and open both side by side in one click.',
        false,
      ),
      (
        Icons.document_scanner_outlined,
        'Searchable scans',
        'OCR turns scanned productions into text you can search, clip and cite.',
        false,
      ),
      (
        Icons.file_download_outlined,
        'Export the brief',
        'Print your notes, download Word, or burn highlights into an annotated PDF.',
        true,
      ),
    ];

    return Column(
      key: _featuresKey,
      children: [
        _kicker('Features', isDark),
        const SizedBox(height: 12),
        Text(
          'Built for briefing, not browsing',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            fontSize: wide ? 36 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.1,
            color: ink,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'The pieces you need between discovery and the first draft.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: soft),
        ),
        const SizedBox(height: 36),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900
                ? 3
                : (constraints.maxWidth >= 600 ? 2 : 1);
            final w = (constraints.maxWidth - (cols - 1) * 16) / cols;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final f in features)
                  SizedBox(
                    width: f.$4 && cols > 1 ? w * 2 + 16 : w,
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0x246366F1)
                                  : const Color(0x144F46E5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              f.$1,
                              size: 20,
                              color: isDark
                                  ? const Color(0xFFA5B4FC)
                                  : AppTheme.indigo,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            f.$2,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            f.$3,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.6,
                              color: soft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildBottomCta(bool wide) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 48 : 24,
        vertical: wide ? 48 : 32,
      ),
      decoration: BoxDecoration(
        gradient: AppTheme.brandGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppTheme.indigo.withValues(alpha: 0.38),
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        children: [
          const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 24),
          const SizedBox(height: 12),
          const Text(
            'Open your first matter',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Plus Jakarta Sans',
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.9,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              'Create an account to share with your team, or start on this device and sign in later.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: () => _openAuth(register: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppTheme.brandStrong,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Text(
                  'Create account',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                label: const Icon(Icons.arrow_forward_rounded, size: 17),
              ),
              OutlinedButton(
                onPressed: _busyDemo ? null : _openDemoMatter,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Explore the sample case',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(Color ink, Color soft, Color border) {
    return Container(
      padding: const EdgeInsets.only(top: 22),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: border)),
      ),
      child: Wrap(
        spacing: 24,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandMark(size: 22),
              const SizedBox(width: 8),
              Text(
                'Briefly',
                style: TextStyle(fontWeight: FontWeight.w700, color: ink),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_user_outlined, size: 14, color: soft),
              const SizedBox(width: 6),
              Text(
                'Your work stays on this device until you sign in.',
                style: TextStyle(fontSize: 13, color: soft),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.share_outlined, size: 14, color: soft),
              const SizedBox(width: 6),
              Text(
                'Share when you are ready.',
                style: TextStyle(fontSize: 13, color: soft),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kicker(String text, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0x29818CF8) : const Color(0x1A4F46E5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
          color: isDark ? const Color(0xFFA5B4FC) : AppTheme.indigo,
        ),
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const _GradientButton({
    required this.onTap,
    required this.child,
    required this.padding,
    this.borderRadius = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(borderRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: Ink(
          padding: padding,
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(borderRadius),
            boxShadow: [
              BoxShadow(
                color: AppTheme.brand.withValues(alpha: 0.45),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _LandingGridPainter extends CustomPainter {
  final Color color;
  _LandingGridPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    const step = 56.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _LandingGridPainter old) => old.color != color;
}

class _PreviewConnectorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF6366F1)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(size.width * 0.25, size.height * 0.38)
      ..cubicTo(
        size.width * 0.45,
        size.height * 0.42,
        size.width * 0.55,
        size.height * 0.62,
        size.width * 0.72,
        size.height * 0.62,
      );
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
