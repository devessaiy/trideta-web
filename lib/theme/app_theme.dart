import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';

/// The app-wide theme for the Soft Pastel redesign. Every standard widget
/// (buttons, fields, dialogs, sheets, menus, snackbars, tabs, chips, pickers)
/// picks this up, so screens and popups match without per-screen styling.
class AppTheme {
  AppTheme._();

  static ThemeData? _light;
  static ThemeData? _dark;
  static ThemeData light() => _light ??= _build(false);
  static ThemeData dark() => _dark ??= _build(true);

  /// Status bar transparent (the app draws behind it); the navigation bar
  /// takes the page colour, so 3-button navigation blends in with the app.
  static SystemUiOverlayStyle overlay(bool d) => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: d ? Brightness.light : Brightness.dark,
    statusBarBrightness: d ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: TD.bg(d),
    systemNavigationBarDividerColor: TD.bg(d),
    systemNavigationBarIconBrightness: d ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  );

  static ThemeData _build(bool d) {
    final ink = TD.ink(d);
    final onInk = TD.onInk(d);
    final bg = TD.bg(d);
    final card = TD.card(d);
    final muted = TD.muted(d);
    final poppins = GoogleFonts.poppins(fontWeight: FontWeight.w600).fontFamily;

    final scheme = ColorScheme(
      brightness: d ? Brightness.dark : Brightness.light,
      primary: ink,
      onPrimary: onInk,
      primaryContainer: TD.blue(d),
      onPrimaryContainer: ink,
      secondary: ink,
      onSecondary: onInk,
      secondaryContainer: card,
      onSecondaryContainer: ink,
      tertiary: TD.accent,
      onTertiary: Colors.white,
      error: TD.danger(d),
      onError: Colors.white,
      errorContainer: TD.red(d),
      onErrorContainer: TD.danger(d),
      surface: bg,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerLowest: bg,
      surfaceContainerLow: card,
      surfaceContainer: card,
      surfaceContainerHigh: card,
      surfaceContainerHighest: card,
      surfaceTint: Colors.transparent,
      outline: TD.line(d),
      outlineVariant: TD.line(d),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: ink,
      onInverseSurface: onInk,
      inversePrimary: onInk,
    );

    TextStyle head(double s) => TextStyle(
      fontFamily: poppins,
      fontSize: s,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.5,
      color: ink,
      height: 1.2,
    );

    final pill = WidgetStateProperty.all<OutlinedBorder>(const StadiumBorder());
    final btnText = WidgetStateProperty.all<TextStyle>(
      TextStyle(fontFamily: poppins, fontSize: 16, fontWeight: FontWeight.w600),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(TD.rInput),
      borderSide: BorderSide.none,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: d ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      primaryColor: TD.legacyPrimary(d),
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: card,
      dividerColor: TD.line(d),
      hintColor: muted,
      disabledColor: TD.faint(d),
      splashFactory: InkSparkle.splashFactory,
      textTheme: TextTheme(
        displayLarge: head(48),
        displayMedium: head(40),
        displaySmall: head(34),
        headlineLarge: head(30),
        headlineMedium: head(26),
        headlineSmall: head(22),
        titleLarge: head(20),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: ink),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: ink),
        bodyLarge: TextStyle(fontSize: 16, color: ink),
        bodyMedium: TextStyle(fontSize: 14, color: ink),
        bodySmall: TextStyle(fontSize: 12, color: muted),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink),
        labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: muted),
        labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: muted),
      ),
      iconTheme: IconThemeData(color: ink, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleSpacing: 8,
        leadingWidth: 64,
        toolbarHeight: 64,
        iconTheme: IconThemeData(color: ink),
        actionsIconTheme: IconThemeData(color: ink),
        titleTextStyle: head(18),
        systemOverlayStyle: overlay(d),
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) => _RoundIcon(icon: Icons.arrow_back_rounded, d: d),
        closeButtonIconBuilder: (context) => _RoundIcon(icon: Icons.close_rounded, d: d),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? TD.line(d) : ink,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? TD.faint(d) : onInk,
          ),
          minimumSize: WidgetStateProperty.all(const Size(64, 52)),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 24)),
          shape: pill,
          elevation: WidgetStateProperty.all(0),
          textStyle: btnText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? TD.line(d) : ink,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? TD.faint(d) : onInk,
          ),
          iconColor: WidgetStateProperty.all(onInk),
          minimumSize: WidgetStateProperty.all(const Size(64, 52)),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 24)),
          shape: pill,
          elevation: WidgetStateProperty.all(0),
          shadowColor: WidgetStateProperty.all(Colors.transparent),
          textStyle: btnText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.all(ink),
          backgroundColor: WidgetStateProperty.all(card),
          minimumSize: WidgetStateProperty.all(const Size(64, 52)),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 24)),
          side: WidgetStateProperty.all(BorderSide.none),
          shape: pill,
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.all(ink),
          shape: pill,
          minimumSize: WidgetStateProperty.all(const Size(48, 44)),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 16)),
          textStyle: WidgetStateProperty.all(
            TextStyle(fontFamily: poppins, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(foregroundColor: WidgetStateProperty.all(ink)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: ink,
        foregroundColor: onInk,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
        extendedTextStyle: TextStyle(fontFamily: poppins, fontSize: 15, fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: ink, width: 1.4)),
        errorBorder: inputBorder.copyWith(borderSide: BorderSide(color: TD.danger(d), width: 1.2)),
        focusedErrorBorder: inputBorder.copyWith(borderSide: BorderSide(color: TD.danger(d), width: 1.4)),
        hintStyle: TextStyle(color: muted, fontSize: 15),
        labelStyle: TextStyle(color: muted, fontSize: 15),
        floatingLabelStyle: TextStyle(color: ink, fontWeight: FontWeight.w500),
        prefixIconColor: muted,
        suffixIconColor: muted,
        errorStyle: TextStyle(color: TD.danger(d)),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: ink,
        selectionColor: ink.withValues(alpha: 0.18),
        selectionHandleColor: ink,
      ),
      cardTheme: CardThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TD.rCard)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: ink,
        textColor: ink,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        subtitleTextStyle: TextStyle(fontSize: 14, color: muted),
        titleTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: ink),
      ),
      dividerTheme: DividerThemeData(color: TD.line(d), thickness: 1, space: 1),
      dialogTheme: DialogThemeData(
        backgroundColor: TD.surface(d),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        titleTextStyle: head(22),
        contentTextStyle: TextStyle(fontSize: 15, height: 1.45, color: ink),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        barrierColor: Colors.black.withValues(alpha: d ? 0.6 : 0.35),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: TD.surface(d),
        modalBackgroundColor: TD.surface(d),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: TD.line(d),
        dragHandleSize: const Size(40, 5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        modalBarrierColor: Colors.black.withValues(alpha: d ? 0.6 : 0.35),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: onInk, fontSize: 14, fontWeight: FontWeight.w500),
        actionTextColor: onInk,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: TD.surface(d),
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        textStyle: TextStyle(fontSize: 15, color: ink),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStateProperty.all(TD.surface(d)),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(TD.surface(d)),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: card,
        selectedColor: ink,
        disabledColor: TD.line(d),
        labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: ink),
        secondaryLabelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: onInk),
        checkmarkColor: onInk,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: onInk,
        unselectedLabelColor: ink,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        indicator: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(22)),
        labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        overlayColor: WidgetStateProperty.all(Colors.transparent),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: TD.surface(d),
        surfaceTintColor: Colors.transparent,
        indicatorColor: ink,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? onInk : ink),
        ),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: TD.surface(d),
        selectedItemColor: ink,
        unselectedItemColor: muted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        showUnselectedLabels: true,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: bg,
        indicatorColor: ink,
        selectedIconTheme: IconThemeData(color: onInk),
        unselectedIconTheme: IconThemeData(color: ink),
        selectedLabelTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: TextStyle(color: muted),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onInk : (d ? TD.muted(d) : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ink : TD.line(d),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ink : Colors.transparent,
        ),
        checkColor: WidgetStateProperty.all(onInk),
        side: BorderSide(color: muted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ink : muted,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: ink,
        inactiveTrackColor: TD.line(d),
        thumbColor: ink,
        overlayColor: ink.withValues(alpha: 0.08),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: ink,
        linearTrackColor: TD.line(d),
        circularTrackColor: Colors.transparent,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? ink : card,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? onInk : ink,
          ),
          side: WidgetStateProperty.all(BorderSide.none),
          shape: pill,
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        backgroundColor: card,
        collapsedBackgroundColor: card,
        iconColor: ink,
        collapsedIconColor: ink,
        textColor: ink,
        collapsedTextColor: ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TD.rCard)),
        collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TD.rCard)),
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: TD.surface(d),
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: bg,
        headerForegroundColor: ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ink : null,
        ),
        dayForegroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onInk : ink,
        ),
        todayBorder: BorderSide(color: ink),
        confirmButtonStyle: ButtonStyle(foregroundColor: WidgetStateProperty.all(ink)),
        cancelButtonStyle: ButtonStyle(foregroundColor: WidgetStateProperty.all(muted)),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: TD.surface(d),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        dialBackgroundColor: card,
        hourMinuteColor: card,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(12)),
        textStyle: TextStyle(color: onInk, fontSize: 12),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: TD.danger(d), textColor: Colors.white),
      drawerTheme: DrawerThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(32)),
        ),
      ),
    );
  }
}

/// The design's round grey back / close button (44 px circle).
class _RoundIcon extends StatelessWidget {
  final IconData icon;
  final bool d;
  const _RoundIcon({required this.icon, required this.d});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: TD.card(d), shape: BoxShape.circle),
      child: Icon(icon, size: 22, color: TD.ink(d)),
    );
  }
}
