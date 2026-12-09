import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Exact editorial light palette from expertwaveindia.site
class AppColors {
  static const Color bg = Color(0xFFFAFAFA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surface2 = Color(0xFFF2F3F8);
  static const Color ink = Color(0xFF0D0E12);
  static const Color muted = Color(0xFF5A6070);
  static const Color indigo = Color(0xFF5465FF);
  static const Color indigoDark = Color(0xFF3B4BE0);
  static const Color lime = Color(0xFFC4F135);
  static const Color border = Color(0xFF14151A);
  static const Color danger = Color(0xFFE11D48);
  static const Color success = Color(0xFF10B981);

  // Default exact Passport Blue (#006BFF) + curated studio swatches
  static const Color passportBlue = Color(0xFF006BFF);
  static const List<BgSwatch> bgSwatches = [
    BgSwatch('Passport Blue', Color(0xFF006BFF)),
    BgSwatch('Sky Blue', Color(0xFF2EA8FF)),
    BgSwatch('Royal Navy', Color(0xFF1E40AF)),
    BgSwatch('Pure White', Color(0xFFFFFFFF)),
    BgSwatch('Studio Grey', Color(0xFFE5E7EB)),
    BgSwatch('Maroon Red', Color(0xFFB91C1C)),
  ];
}

class BgSwatch {
  final String name;
  final Color color;
  const BgSwatch(this.name, this.color);
}

class AppTheme {
  static ThemeData light() {
    final baseText = GoogleFonts.spaceGroteskTextTheme();
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: const ColorScheme.light(
        primary: AppColors.indigo,
        secondary: AppColors.lime,
        surface: AppColors.surface,
        onPrimary: Colors.white,
        onSecondary: AppColors.ink,
        onSurface: AppColors.ink,
      ),
      textTheme: baseText.copyWith(
        headlineMedium: GoogleFonts.montserrat(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          letterSpacing: -0.5,
        ),
        titleMedium: GoogleFonts.montserrat(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
        ),
        bodyMedium: GoogleFonts.spaceGrotesk(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: AppColors.ink,
        ),
        bodySmall: GoogleFonts.spaceGrotesk(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.muted,
        ),
      ),
    );
  }

  /// Signature expertwaveindia.site editorial card decoration
  static BoxDecoration editorialCard({
    Color color = AppColors.surface,
    Color shadowColor = AppColors.indigo,
    double radius = 20,
    double shadowY = 6,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.border, width: 1.8),
      boxShadow: [
        BoxShadow(
          color: shadowColor,
          offset: Offset(0, shadowY),
          blurRadius: 0,
        ),
      ],
    );
  }
}
