import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

// =============================================================================
// TRIDETA DESIGN TOKENS — "Soft Pastel" redesign (Dec 2026)
//
// White pages, near-black ink, soft pastel cards with 28 px corners, white
// icon chips, black pill buttons, grey pill inputs. Dark mode mirrors it:
// near-black pages, light ink, deep-tinted pastels, white pill buttons.
//
// The school's brand colour is NOT part of the app chrome any more. It is
// only used on ID cards, report cards and receipts (see [schoolBrand]).
// =============================================================================

class TD {
  TD._();

  // ---- Base ----
  static Color bg(bool d) => d ? const Color(0xFF0B0B0C) : Colors.white;
  static Color ink(bool d) => d ? const Color(0xFFF5F5F7) : const Color(0xFF0B0B0C);

  /// Text/icons that sit on an [ink]-filled surface (pill buttons, selected nav).
  static Color onInk(bool d) => d ? const Color(0xFF0B0B0C) : Colors.white;
  static Color muted(bool d) => d ? const Color(0xFF9A9EA6) : const Color(0xFF666B73);
  static Color faint(bool d) => d ? const Color(0xFF5E6168) : const Color(0xFFA3A7AE);
  static Color line(bool d) => d ? const Color(0xFF26262A) : const Color(0xFFE6E7EA);

  /// Grey card / input fill (#F5F5F7 in the design).
  static Color card(bool d) => d ? const Color(0xFF18181B) : const Color(0xFFF5F5F7);

  /// A raised surface on top of [card] (dialogs, sheets, menus).
  static Color surface(bool d) => d ? const Color(0xFF161618) : Colors.white;

  /// The white rounded square behind an icon inside a pastel card.
  static Color chip(bool d) => d ? const Color(0x14FFFFFF) : Colors.white;

  // ---- Pastels (card fills) ----
  static Color mint(bool d) => d ? const Color(0xFF0E2925) : const Color(0xFFE6FFFA);
  static Color yellow(bool d) => d ? const Color(0xFF2A2413) : const Color(0xFFFFF7E1);
  static Color blue(bool d) => d ? const Color(0xFF191D33) : const Color(0xFFEEF2FF);
  static Color purple(bool d) => d ? const Color(0xFF291A30) : const Color(0xFFFBEEFF);
  static Color red(bool d) => d ? const Color(0xFF331A1C) : const Color(0xFFFFEDEE);
  static Color grey(bool d) => card(d);

  /// Pastel fills in a fixed order, for lists of cards that should vary.
  static Color pastel(int i, bool d) {
    switch (i % 5) {
      case 0:
        return mint(d);
      case 1:
        return yellow(d);
      case 2:
        return blue(d);
      case 3:
        return purple(d);
      default:
        return red(d);
    }
  }

  // ---- Status ----
  /// Trideta's own accent (logo, "Operational" dot). Not the school brand.
  static const Color accent = Color(0xFF2FBF0B);
  static Color success(bool d) => d ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
  static Color warning(bool d) => d ? const Color(0xFFF6C453) : const Color(0xFFB7791F);
  static Color danger(bool d) => d ? const Color(0xFFFF6B70) : const Color(0xFFD93A3F);
  static Color info(bool d) => d ? const Color(0xFF8EA2FF) : const Color(0xFF4F5BD5);

  /// Legacy "primaryColor" for older screen code. Works as an accent on the
  /// page AND behind white text in both modes.
  static Color legacyPrimary(bool d) => d ? const Color(0xFF85888F) : const Color(0xFF0B0B0C);

  // ---- Shape ----
  static const double rCard = 28;
  static const double rChip = 16;
  static const double rPill = 28;
  static const double rInput = 26;
  static BorderRadius get cardRadius => BorderRadius.circular(rCard);

  // ---- Type ----
  /// Poppins semibold, used for titles, numbers and buttons.
  static TextStyle h(bool d, {double size = 22, Color? color, FontWeight weight = FontWeight.w600}) =>
      GoogleFonts.poppins(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: -0.5,
        height: 1.2,
        color: color ?? ink(d),
      );

  /// Card title (16 / medium).
  static TextStyle t(bool d, {Color? color}) =>
      TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: color ?? ink(d));

  /// Secondary line (14 / muted).
  static TextStyle u(bool d, {Color? color, double size = 14}) =>
      TextStyle(fontSize: size, height: 1.35, color: color ?? muted(d));

  /// Upper-case section label ("MANAGE").
  static TextStyle label(bool d) => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 1,
    color: muted(d),
  );

  static TextStyle button({Color? color}) =>
      GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: color);

  static bool dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// Parses a "#RRGGBB" school brand colour (falls back to Trideta blue).
  static Color parseHex(String? hex, {Color fallback = const Color(0xFF007ACC)}) {
    if (hex == null) return fallback;
    var h = hex.replaceAll('#', '').trim();
    if (h.length == 6) h = 'FF$h';
    final v = int.tryParse(h, radix: 16);
    return v == null ? fallback : Color(v);
  }
}

/// The signed-in school's brand colour. Only for ID cards, report cards and
/// receipts; set at sign-in from schools.brand_color.
final ValueNotifier<Color> schoolBrand = ValueNotifier(const Color(0xFF007ACC));
