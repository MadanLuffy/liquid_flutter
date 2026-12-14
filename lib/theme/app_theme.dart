import 'package:flutter/material.dart';

class IssueTagSpec {
  final String id;
  final String label;
  final Color color;
  final String hint;

  const IssueTagSpec({
    required this.id,
    required this.label,
    required this.color,
    required this.hint,
  });
}

class AppTheme {
  // Brand Colors (Matching liquidtt/src/styles/base.css)
  static const Color brand = Color(0xFF2563EB); // --brand
  static const Color brandStrong = Color(0xFF1D4ED8); // --brand-strong
  static const Color brandLight = Color(0xFF5B8DEF); // dark --brand
  static const Color brandSoft = Color(0xFFEAF1FF); // --brand-soft
  static const Color violet = Color(0xFF7C3AED); // --grad-brand end
  static const Color indigo = Color(0xFF4F46E5); // --grad-brand mid
  static const Color sky = Color(0xFF0EA5E9); // --brand-3

  // Aliases
  static const Color primary = brand;
  static const Color primaryLight = brandLight;
  static const Color primaryDark = brandStrong;
  static const Color secondary = Color(0xFF16A34A);
  static const Color teal = Color(0xFF0F766E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFB42318);

  // Light Theme Palette (base.css + dashboard.css)
  static const Color lightBg = Color(0xFFF1F4F9);
  static const Color lightDashBg = Color(0xFFEEF1F6);
  static const Color lightSidebar = Colors.white;
  static const Color lightSurface = Colors.white;
  static const Color lightSurfaceLight = Color(0xFFF8FAFC);
  static const Color lightSurfaceHover = Color(0xFFF1F5FB);
  static const Color lightBorder = Color(0xFFE2E7EF); // --rule
  static const Color lightBorderStrong = Color(0xFFCFD6E2); // --rule-strong
  static const Color lightText = Color(0xFF0F1B33); // --ink
  static const Color lightTextSoft = Color(0xFF4B5870); // --ink-soft
  static const Color lightTextMuted = Color(0xFF6B7486); // --ink-muted
  static const Color lightActiveBg = Color(0x1AEAF1FF);

  // Dark Theme Palette (base.css + dashboard-2.css)
  static const Color darkBg = Color(0xFF0B1120);
  static const Color darkDashBg = Color(0xFF0E1624);
  static const Color darkSidebar = Color(0xFF131C2C);
  static const Color darkSurface = Color(0xFF131C2C);
  static const Color darkCard = Color(0xFF18233A);
  static const Color darkSurfaceLight = Color(0xFF0F1728);
  static const Color darkSurfaceHover = Color(0xFF18233B);
  static const Color darkBorder = Color(0xFF223048);
  static const Color darkBorderStrong = Color(0xFF263449);
  static const Color darkText = Color(0xFFE8EEF8);
  static const Color darkTextSoft = Color(0xFFAEBAD0);
  static const Color darkTextMuted = Color(0xFF8D9AB3);
  static const Color darkActiveBg = Color(0x332F7DE1);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF3B82F6), Color(0xFF4F46E5), Color(0xFF7C3AED)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient textGradient = LinearGradient(
    colors: [Color(0xFF1D4ED8), Color(0xFF6D28D9), Color(0xFF0EA5E9)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient darkTextGradient = LinearGradient(
    colors: [Color(0xFF93C5FD), Color(0xFFC4B5FD), Color(0xFF67E8F9)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient softGradient = LinearGradient(
    colors: [Color(0xFFEEF5FF), Color(0xFFF8FBFF)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  // Exact ISSUE_TAGS from liquidtt/src/lib/tags.ts
  static const List<IssueTagSpec> issueTags = [
    IssueTagSpec(id: 'hot', label: 'Hot', color: Color(0xFFC45C26), hint: 'High-value or damaging'),
    IssueTagSpec(id: 'privilege', label: 'Privilege', color: Color(0xFF6B3FA0), hint: 'Work product / privilege'),
    IssueTagSpec(id: 'key-fact', label: 'Key fact', color: Color(0xFF2C6E4F), hint: 'Material fact'),
    IssueTagSpec(id: 'contradiction', label: 'Contradiction', color: Color(0xFFA33B3B), hint: 'Conflicts another source'),
    IssueTagSpec(id: 'to-do', label: 'Follow up', color: Color(0xFF3D6EA8), hint: 'Needs action'),
    IssueTagSpec(id: 'statute', label: 'Authority', color: Color(0xFF1F4E79), hint: 'Statute or rule'),
    IssueTagSpec(id: 'precedent', label: 'Precedent', color: Color(0xFF8A6D3B), hint: 'Case law'),
    IssueTagSpec(id: 'exhibit', label: 'Exhibit', color: Color(0xFF4A5568), hint: 'Trial exhibit'),
    IssueTagSpec(id: 'evidence', label: 'Evidence', color: Color(0xFF0F766E), hint: 'Record evidence'),
    IssueTagSpec(id: 'issue', label: 'Issue', color: Color(0xFF1D4ED8), hint: 'Legal or factual issue'),
    IssueTagSpec(id: 'admission', label: 'Admission', color: Color(0xFF047857), hint: 'Party admission'),
    IssueTagSpec(id: 'denial', label: 'Denial', color: Color(0xFFB45309), hint: 'Denial of a fact'),
    IssueTagSpec(id: 'obligation', label: 'Obligation', color: Color(0xFF4338CA), hint: 'Duty or covenant'),
    IssueTagSpec(id: 'breach', label: 'Breach', color: Color(0xFF9F1239), hint: 'Alleged breach'),
    IssueTagSpec(id: 'risk', label: 'Risk', color: Color(0xFFC2410C), hint: 'Exposure or risk'),
    IssueTagSpec(id: 'important-date', label: 'Date', color: Color(0xFF0369A1), hint: 'Material date'),
    IssueTagSpec(id: 'important-person', label: 'Person', color: Color(0xFF6D28D9), hint: 'Material person'),
    IssueTagSpec(id: 'important-amount', label: 'Amount', color: Color(0xFF0F766E), hint: 'Money figure'),
    IssueTagSpec(id: 'confidential', label: 'Confidential', color: Color(0xFF7C3AED), hint: 'Confidential'),
    IssueTagSpec(id: 'work-product', label: 'Work product', color: Color(0xFF6B21A8), hint: 'Work product'),
  ];

  static IssueTagSpec tagSpec(String? id) {
    if (id == null) return issueTags[2]; // key-fact
    for (final t in issueTags) {
      if (t.id == id) return t;
    }
    return issueTags[2];
  }

  // Exact HIGHLIGHT_COLOR_PRESETS from liquidtt/src/lib/tags.ts
  static const List<Color> highlightPresets = [
    Color(0xFFFFE566),
    Color(0xFF86EFAC),
    Color(0xFF93C5FD),
    Color(0xFFF9A8D4),
    Color(0xFFFDBA74),
    Color(0xFFD8B4FE),
    Color(0xFFFCA5A5),
    Color(0xFFE5E7EB),
  ];

  // Exact CARD_COLOR_PRESETS from liquidtt/src/lib/tags.ts
  static const List<Color> cardColorPresets = [
    Color(0xFFFFF3BF),
    Color(0xFFD0EBFF),
    Color(0xFFD3F9D8),
    Color(0xFFFFDEEB),
    Color(0xFFFFE8CC),
    Color(0xFFE5DBFF),
    Color(0xFFFFE3E3),
    Color(0xFFE9ECEF),
  ];

  static const List<Color> notePalette = cardColorPresets;

  static const List<Color> inkPalette = [
    Color(0xFF152238),
    Color(0xFF2563EB),
    Color(0xFF0F766E),
    Color(0xFFD97706),
    Color(0xFFDC2626),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
    Color(0xFF475569),
  ];

  static const List<Color> excerptPalette = highlightPresets;

  static const List<Color> notebookCovers = [
    Color(0xFFF59E0B), // amber
    Color(0xFF2563EB), // blue
    Color(0xFF7C3AED), // violet
    Color(0xFF10B981), // emerald
    Color(0xFFEC4899), // pink
    Color(0xFF0EA5E9), // sky
    Color(0xFFEF4444), // red
    Color(0xFF475569), // slate
  ];

  static ThemeData get lightTheme => _build(Brightness.light);
  static ThemeData get darkTheme => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? darkBg : lightBg;
    final surface = isDark ? darkSurface : lightSurface;
    final border = isDark ? darkBorder : lightBorder;
    final text = isDark ? darkText : lightText;
    final textSoft = isDark ? darkTextSoft : lightTextSoft;
    final muted = isDark ? darkTextMuted : lightTextMuted;

    final scheme = isDark
        ? const ColorScheme.dark(
            primary: brandLight,
            onPrimary: Colors.white,
            secondary: secondary,
            surface: darkSurface,
            onSurface: darkText,
            outline: darkBorder,
            error: error,
          )
        : const ColorScheme.light(
            primary: brand,
            onPrimary: Colors.white,
            secondary: secondary,
            surface: lightSurface,
            onSurface: lightText,
            outline: lightBorder,
            error: error,
          );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      fontFamily: 'Inter',
      colorScheme: scheme,
      splashFactory: InkSparkle.splashFactory,
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
          color: text,
        ),
        headlineMedium: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 23,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          color: text,
        ),
        headlineSmall: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: text,
        ),
        titleLarge: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: text,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        bodyLarge: TextStyle(fontSize: 15, color: textSoft),
        bodyMedium: TextStyle(fontSize: 13.5, color: textSoft),
        bodySmall: TextStyle(fontSize: 12, color: muted),
        labelLarge: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: border)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: text,
        ),
        contentTextStyle: TextStyle(fontSize: 13.5, color: textSoft, height: 1.45),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFF0F1B33),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? darkSurfaceLight : Colors.white,
        hintStyle: TextStyle(fontSize: 13, color: muted),
        labelStyle: TextStyle(fontSize: 13, color: textSoft),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: inputBorder(border),
        enabledBorder: inputBorder(border),
        focusedBorder: inputBorder(isDark ? brandLight : brand, 1.5),
        errorBorder: inputBorder(error),
        focusedErrorBorder: inputBorder(error, 1.5),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? brandLight : brand,
          foregroundColor: Colors.white,
          elevation: 0,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: border),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isDark ? brandLight : brand,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: textSoft,
          highlightColor: scheme.primary.withValues(alpha: 0.1),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF263449) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 11.5),
        waitDuration: const Duration(milliseconds: 500),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border),
        ),
        textStyle: TextStyle(fontSize: 13, color: text),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          (isDark ? Colors.white : Colors.black).withValues(alpha: 0.22),
        ),
        radius: const Radius.circular(999),
        thickness: const WidgetStatePropertyAll(7),
      ),
    );
  }
}

extension ThemeContextX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get bg => isDark ? AppTheme.darkBg : AppTheme.lightBg;
  Color get dashBg => isDark ? AppTheme.darkDashBg : AppTheme.lightDashBg;
  Color get surface => isDark ? AppTheme.darkSurface : AppTheme.lightSurface;
  Color get cardBg => isDark ? AppTheme.darkCard : AppTheme.lightSurface;
  Color get surface2 => isDark ? AppTheme.darkSurfaceLight : AppTheme.lightSurfaceLight;
  Color get surfaceHover => isDark ? AppTheme.darkSurfaceHover : AppTheme.lightSurfaceHover;
  Color get border => isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
  Color get borderStrong => isDark ? AppTheme.darkBorderStrong : AppTheme.lightBorderStrong;
  Color get textPrimary => isDark ? AppTheme.darkText : AppTheme.lightText;
  Color get textSoft => isDark ? AppTheme.darkTextSoft : AppTheme.lightTextSoft;
  Color get textMuted => isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted;
  Color get activeBg => isDark ? AppTheme.darkActiveBg : AppTheme.lightActiveBg;
  Color get accent => isDark ? AppTheme.brandLight : AppTheme.brand;
}
