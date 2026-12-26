import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';
import 'tokens.dart';

export 'motion.dart';
export 'tokens.dart';

const uiFont = 'Geist';
const monoFont = 'GeistMono';

/// The app's type scale, as `theme.ts`'s typography.
@immutable
class AppText extends ThemeExtension<AppText> {
  const AppText._(this.color, this.secondary);

  final Color color;
  final Color secondary;

  /// The big page title, like "Trips".
  TextStyle get display =>
      TextStyle(fontFamily: uiFont, fontSize: 42, fontWeight: FontWeight.w600, letterSpacing: -1.68, height: 1.04, color: color);

  /// A sheet or wizard title.
  TextStyle get title =>
      TextStyle(fontFamily: uiFont, fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.84, height: 1.1, color: color);

  TextStyle get headline =>
      TextStyle(fontFamily: uiFont, fontSize: 21, fontWeight: FontWeight.w600, letterSpacing: -0.42, height: 1.2, color: color);

  /// A section heading, like "Later".
  TextStyle get section =>
      TextStyle(fontFamily: uiFont, fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.17, height: 1.3, color: color);

  TextStyle get bodyStrong => TextStyle(fontFamily: uiFont, fontSize: 16, fontWeight: FontWeight.w600, height: 1.4, color: color);

  TextStyle get body => TextStyle(fontFamily: uiFont, fontSize: 16, fontWeight: FontWeight.w400, height: 1.5, color: color);

  TextStyle get small => TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w400, height: 1.5, color: secondary);

  TextStyle get smallStrong => TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w600, height: 1.4, color: color);

  TextStyle get caption => TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w400, height: 1.45, color: secondary);

  /// Codes, times, tag numbers and counts, with tabular figures.
  TextStyle mono({double size = 15, FontWeight weight = FontWeight.w600, Color? color}) => TextStyle(
    fontFamily: monoFont,
    fontSize: size,
    fontWeight: weight,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: color ?? this.color,
  );

  /// The small spaced capitals over a card, like "NEXT DEPARTURE".
  TextStyle eyebrow({Color? color}) =>
      TextStyle(fontFamily: monoFont, fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 1.54, color: color ?? secondary);

  @override
  AppText copyWith() => this;

  @override
  AppText lerp(covariant AppText? other, double t) =>
      other == null ? this : AppText._(Color.lerp(color, other.color, t)!, Color.lerp(secondary, other.secondary, t)!);
}

extension AppThemeContext on BuildContext {
  /// The colour tokens.
  AppColors get c => Theme.of(this).extension<AppColors>()!;

  /// The type scale.
  AppText get t => Theme.of(this).extension<AppText>()!;
}

/// The Material theme for a scheme and accent. The widgets in `ui/` read the
/// tokens directly; this sets Material's own widgets to match them.
ThemeData buildAppTheme(Brightness brightness, Accent accent) {
  final c = AppColors.of(brightness, accent);
  final text = AppText._(c.text, c.text2);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: Color.alphaBlend(c.accent.withValues(alpha: 0.16), c.surface),
    onPrimaryContainer: c.accent,
    secondary: c.secondary,
    onSecondary: c.onSecondary,
    tertiary: c.success,
    onTertiary: c.onSuccess,
    error: c.dangerSolid,
    onError: c.onDanger,
    errorContainer: Color.alphaBlend(c.dangerSolid.withValues(alpha: 0.14), c.surface),
    onErrorContainer: c.danger,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.text2,
    surfaceContainerLowest: c.bg,
    surfaceContainerLow: c.surfaceRaised,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface2,
    surfaceContainerHighest: c.surface3,
    outline: c.lineStrong,
    outlineVariant: c.line,
    shadow: c.shadow,
    scrim: c.scrim,
    inverseSurface: c.text,
    onInverseSurface: c.onText,
    inversePrimary: c.accentDeep,
  );

  final baseText = ThemeData(brightness: brightness, fontFamily: uiFont).textTheme.apply(bodyColor: c.text, displayColor: c.text);
  RoundedRectangleBorder rounded(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
  const buttonText = TextStyle(fontFamily: uiFont, fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: uiFont,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.line,
    splashFactory: InkSparkle.splashFactory,
    highlightColor: c.ink.withValues(alpha: 0.04),
    splashColor: c.ink.withValues(alpha: 0.06),
    textTheme: baseText.copyWith(
      displayLarge: text.display,
      headlineLarge: text.title,
      headlineMedium: text.headline,
      titleLarge: text.section,
      titleMedium: text.bodyStrong,
      titleSmall: text.smallStrong,
      bodyLarge: text.body,
      bodyMedium: text.small.copyWith(color: c.text),
      bodySmall: text.caption,
      labelLarge: buttonText,
    ),
    extensions: [c, text],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder(), TargetPlatform.iOS: CupertinoPageTransitionsBuilder()},
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        disabledBackgroundColor: c.surface3,
        disabledForegroundColor: c.textMuted,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: rounded(16),
        textStyle: buttonText,
        animationDuration: Motion.fast,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        backgroundColor: c.surface,
        disabledForegroundColor: c.textMuted,
        side: BorderSide(color: c.lineStrong),
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: rounded(16),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: rounded(14),
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: c.text, minimumSize: const Size(44, 44)),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: c.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: c.line),
      ),
      titleTextStyle: text.headline,
      contentTextStyle: text.body.copyWith(color: c.textBody),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.sheet,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.sheet,
      showDragHandle: true,
      dragHandleColor: c.lineStrong,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceRaised,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: c.text2),
      floatingLabelStyle: TextStyle(color: c.accent, fontWeight: FontWeight.w500),
      hintStyle: TextStyle(color: c.textMuted),
      helperStyle: text.caption,
      errorStyle: text.caption.copyWith(color: c.danger),
      prefixIconColor: c.text3,
      suffixIconColor: c.text3,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.ink.withValues(alpha: 0.1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.ink.withValues(alpha: 0.1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.dangerSolid),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.dangerSolid, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.line),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: 0.3),
      selectionHandleColor: c.accent,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface2,
      selectedColor: c.text,
      labelStyle: TextStyle(fontFamily: uiFont, fontWeight: FontWeight.w600, color: c.text, fontSize: 14),
      secondaryLabelStyle: TextStyle(fontFamily: uiFont, fontWeight: FontWeight.w600, color: c.onText, fontSize: 14),
      side: BorderSide(color: c.line),
      shape: rounded(10),
      checkmarkColor: c.onText,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text,
      contentTextStyle: TextStyle(fontFamily: uiFont, color: c.onText, fontWeight: FontWeight.w500, fontSize: 15),
      actionTextColor: c.isDark ? c.accentDeep : c.accentHover,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
      shape: rounded(16),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(8)),
      textStyle: TextStyle(fontFamily: uiFont, color: c.text, fontSize: 12),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surface3,
      circularTrackColor: Colors.transparent,
      linearMinHeight: 6,
      borderRadius: BorderRadius.circular(3),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.onAccent : c.text2),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : c.surface3),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : c.lineStrong),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : Colors.transparent),
      checkColor: WidgetStateProperty.all(c.onAccent),
      side: BorderSide(color: c.lineStrong, width: 1.5),
      shape: rounded(6),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : c.text3),
    ),
    sliderTheme: SliderThemeData(activeTrackColor: c.accent, inactiveTrackColor: c.surface3, thumbColor: c.accent),
    listTileTheme: ListTileThemeData(
      iconColor: c.text2,
      textColor: c.text,
      shape: rounded(14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.menu,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: c.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.ink.withValues(alpha: 0.1)),
      ),
      textStyle: TextStyle(fontFamily: uiFont, color: c.text, fontSize: 15),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.sheet,
      surfaceTintColor: Colors.transparent,
      shape: rounded(28),
      headerForegroundColor: c.text,
    ),
    timePickerTheme: TimePickerThemeData(backgroundColor: c.sheet, shape: rounded(28)),
  );
}
