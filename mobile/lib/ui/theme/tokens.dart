import 'package:flutter/material.dart';

/// The "Departure Board" colours, per scheme and accent, as in the Capacitor
/// app's `theme.ts`. Read them with `context.c`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.surface2,
    required this.surface3,
    required this.surfaceSunken,
    required this.sheet,
    required this.thumb,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.textBody,
    required this.text2,
    required this.text3,
    required this.textMuted,
    required this.disabled,
    required this.onText,
    required this.ink,
    required this.danger,
    required this.dangerSolid,
    required this.onDanger,
    required this.warn,
    required this.warnSolid,
    required this.onWarn,
    required this.info,
    required this.infoSolid,
    required this.onInfo,
    required this.success,
    required this.onSuccess,
    required this.secondary,
    required this.onSecondary,
    required this.glass,
    required this.glassHover,
    required this.glassDisabled,
    required this.menu,
    required this.scrim,
    required this.shadow,
    required this.shadowSoft,
    required this.accent,
    required this.accentHover,
    required this.accentDeep,
    required this.onAccent,
  });

  factory AppColors.of(Brightness brightness, Accent accent) {
    final tones = brightness == Brightness.dark ? accent.dark : accent.light;
    return brightness == Brightness.dark ? _dark(tones) : _light(tones);
  }

  static AppColors _dark(AccentTones a) => AppColors(
    brightness: Brightness.dark,
    bg: const Color(0xFF08090C),
    surface: const Color(0xFF111318),
    surfaceRaised: const Color(0xFF15181E),
    surface2: const Color(0xFF1A1D24),
    surface3: const Color(0xFF22262F),
    surfaceSunken: const Color(0xFF0E1014),
    sheet: const Color(0xFF101216),
    thumb: const Color(0xFF252932),
    line: const Color(0x14FFFFFF),
    lineStrong: const Color(0x24FFFFFF),
    text: const Color(0xFFF2F4F7),
    textBody: const Color(0xFFC9CED6),
    text2: const Color(0xFFA3A9B5),
    text3: const Color(0xFF8A919D),
    textMuted: const Color(0xFF6F7682),
    disabled: const Color(0xFF4D525C),
    onText: const Color(0xFF0B0D10),
    ink: const Color(0xFFFFFFFF),
    danger: const Color(0xFFFF8A7E),
    dangerSolid: const Color(0xFFFF6B5E),
    onDanger: const Color(0xFF1A0705),
    warn: const Color(0xFFFFC56E),
    warnSolid: const Color(0xFFFFB547),
    onWarn: const Color(0xFF1F1300),
    info: const Color(0xFF9CC9FF),
    infoSolid: const Color(0xFF7AB8FF),
    onInfo: const Color(0xFF06121F),
    success: const Color(0xFF7FE3B5),
    onSuccess: const Color(0xFF05170F),
    secondary: const Color(0xFF7CC4FF),
    onSecondary: const Color(0xFF06121F),
    glass: const Color(0xD120242D),
    glassHover: const Color(0xEB2A2F3A),
    glassDisabled: const Color(0xD1181B22),
    menu: const Color(0xF01C2028),
    scrim: const Color(0x99000000),
    shadow: const Color(0xCC000000),
    shadowSoft: const Color(0x99000000),
    accent: a.accent,
    accentHover: a.accentHover,
    accentDeep: a.accentDeep,
    onAccent: a.onAccent,
  );

  static AppColors _light(AccentTones a) => AppColors(
    brightness: Brightness.light,
    bg: const Color(0xFFF2F3F6),
    surface: const Color(0xFFFFFFFF),
    surfaceRaised: const Color(0xFFF6F7F9),
    surface2: const Color(0xFFECEEF2),
    surface3: const Color(0xFFE1E4EA),
    surfaceSunken: const Color(0xFFE9EBEF),
    sheet: const Color(0xFFFFFFFF),
    thumb: const Color(0xFFFFFFFF),
    line: const Color(0x1A11151E),
    lineStrong: const Color(0x2E11151E),
    text: const Color(0xFF11141A),
    textBody: const Color(0xFF2B313B),
    text2: const Color(0xFF4B5360),
    text3: const Color(0xFF5C6470),
    textMuted: const Color(0xFF6F7682),
    disabled: const Color(0xFFA6ACB6),
    onText: const Color(0xFFFFFFFF),
    ink: const Color(0xFF11151E),
    danger: const Color(0xFFC0322A),
    dangerSolid: const Color(0xFFD9392E),
    onDanger: const Color(0xFFFFFFFF),
    warn: const Color(0xFF8F5200),
    warnSolid: const Color(0xFFF0A43A),
    onWarn: const Color(0xFF1F1300),
    info: const Color(0xFF1C60BD),
    infoSolid: const Color(0xFF2A72D6),
    onInfo: const Color(0xFFFFFFFF),
    success: const Color(0xFF0F7A49),
    onSuccess: const Color(0xFFFFFFFF),
    secondary: const Color(0xFF1F64C8),
    onSecondary: const Color(0xFFFFFFFF),
    glass: const Color(0xDBFFFFFF),
    glassHover: const Color(0xF0F4F5F8),
    glassDisabled: const Color(0xDBECEEF2),
    menu: const Color(0xF5FFFFFF),
    scrim: const Color(0x6111151E),
    shadow: const Color(0x2E161C2A),
    shadowSoft: const Color(0x1F161C2A),
    accent: a.accent,
    accentHover: a.accentHover,
    accentDeep: a.accentDeep,
    onAccent: a.onAccent,
  );

  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceRaised;
  final Color surface2;
  final Color surface3;

  /// Cards that have stepped back, like past trips.
  final Color surfaceSunken;
  final Color sheet;

  /// The sliding thumb of a segmented control.
  final Color thumb;
  final Color line;
  final Color lineStrong;
  final Color text;

  /// Long-form copy, a step softer than text.
  final Color textBody;
  final Color text2;
  final Color text3;
  final Color textMuted;
  final Color disabled;

  /// Ink on a text-coloured fill, like a selected chip or the snackbar.
  final Color onText;

  /// The neutral ink for hovers, dashed outlines and dotted art: white on dark, near black on light.
  final Color ink;
  final Color danger;
  final Color dangerSolid;
  final Color onDanger;
  final Color warn;
  final Color warnSolid;
  final Color onWarn;
  final Color info;
  final Color infoSolid;
  final Color onInfo;
  final Color success;
  final Color onSuccess;
  final Color secondary;
  final Color onSecondary;

  /// Frosted buttons that float over the page, like the dock's.
  final Color glass;
  final Color glassHover;
  final Color glassDisabled;
  final Color menu;
  final Color scrim;
  final Color shadow;
  final Color shadowSoft;
  final Color accent;
  final Color accentHover;

  /// The pressed, darker end of the accent.
  final Color accentDeep;
  final Color onAccent;

  bool get isDark => brightness == Brightness.dark;

  /// A trip or bag colour used as ink. The pale colours read on dark; on
  /// light they're darkened until they do.
  Color hueInk(Color hue) => isDark ? hue : Color.lerp(hue, const Color(0xFF000000), 0.45)!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceRaised: l(surfaceRaised, other.surfaceRaised),
      surface2: l(surface2, other.surface2),
      surface3: l(surface3, other.surface3),
      surfaceSunken: l(surfaceSunken, other.surfaceSunken),
      sheet: l(sheet, other.sheet),
      thumb: l(thumb, other.thumb),
      line: l(line, other.line),
      lineStrong: l(lineStrong, other.lineStrong),
      text: l(text, other.text),
      textBody: l(textBody, other.textBody),
      text2: l(text2, other.text2),
      text3: l(text3, other.text3),
      textMuted: l(textMuted, other.textMuted),
      disabled: l(disabled, other.disabled),
      onText: l(onText, other.onText),
      ink: l(ink, other.ink),
      danger: l(danger, other.danger),
      dangerSolid: l(dangerSolid, other.dangerSolid),
      onDanger: l(onDanger, other.onDanger),
      warn: l(warn, other.warn),
      warnSolid: l(warnSolid, other.warnSolid),
      onWarn: l(onWarn, other.onWarn),
      info: l(info, other.info),
      infoSolid: l(infoSolid, other.infoSolid),
      onInfo: l(onInfo, other.onInfo),
      success: l(success, other.success),
      onSuccess: l(onSuccess, other.onSuccess),
      secondary: l(secondary, other.secondary),
      onSecondary: l(onSecondary, other.onSecondary),
      glass: l(glass, other.glass),
      glassHover: l(glassHover, other.glassHover),
      glassDisabled: l(glassDisabled, other.glassDisabled),
      menu: l(menu, other.menu),
      scrim: l(scrim, other.scrim),
      shadow: l(shadow, other.shadow),
      shadowSoft: l(shadowSoft, other.shadowSoft),
      accent: l(accent, other.accent),
      accentHover: l(accentHover, other.accentHover),
      accentDeep: l(accentDeep, other.accentDeep),
      onAccent: l(onAccent, other.onAccent),
    );
  }
}

class AccentTones {
  const AccentTones({required this.accent, required this.accentHover, required this.accentDeep, required this.onAccent});

  final Color accent;
  final Color accentHover;
  final Color accentDeep;
  final Color onAccent;
}

/// The accent colours on offer. Dark mode uses a pale tone with dark ink,
/// light mode a deep one with white. The names are what `app_appearance`
/// stores.
enum Accent {
  violet(
    'Violet',
    dark: AccentTones(
      accent: Color(0xFFB9A6FF),
      accentHover: Color(0xFFC9BAFF),
      accentDeep: Color(0xFF9C86F0),
      onAccent: Color(0xFF140F2A),
    ),
    light: AccentTones(
      accent: Color(0xFF6747E0),
      accentHover: Color(0xFF5838CF),
      accentDeep: Color(0xFF4A2DB8),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  blue(
    'Blue',
    dark: AccentTones(
      accent: Color(0xFF8EC1FF),
      accentHover: Color(0xFFA9CFFF),
      accentDeep: Color(0xFF6CA8F2),
      onAccent: Color(0xFF061426),
    ),
    light: AccentTones(
      accent: Color(0xFF1F64C8),
      accentHover: Color(0xFF1956AE),
      accentDeep: Color(0xFF164A96),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  teal(
    'Teal',
    dark: AccentTones(
      accent: Color(0xFF6FD8E3),
      accentHover: Color(0xFF8DE2EA),
      accentDeep: Color(0xFF4CC2CF),
      onAccent: Color(0xFF03191C),
    ),
    light: AccentTones(
      accent: Color(0xFF087380),
      accentHover: Color(0xFF066570),
      accentDeep: Color(0xFF055660),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  pink(
    'Pink',
    dark: AccentTones(
      accent: Color(0xFFFF9DCA),
      accentHover: Color(0xFFFFB7D7),
      accentDeep: Color(0xFFF07CB2),
      onAccent: Color(0xFF2A0919),
    ),
    light: AccentTones(
      accent: Color(0xFFC2276F),
      accentHover: Color(0xFFA92161),
      accentDeep: Color(0xFF8F1B52),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  lime(
    'Lime',
    dark: AccentTones(
      accent: Color(0xFFC3E57B),
      accentHover: Color(0xFFD1EC98),
      accentDeep: Color(0xFFA8CF58),
      onAccent: Color(0xFF151E04),
    ),
    light: AccentTones(
      accent: Color(0xFF4D6B0A),
      accentHover: Color(0xFF425D08),
      accentDeep: Color(0xFF374E06),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  graphite(
    'Mono',
    dark: AccentTones(
      accent: Color(0xFFE4E7EC),
      accentHover: Color(0xFFF2F4F7),
      accentDeep: Color(0xFFC5CAD2),
      onAccent: Color(0xFF0B0D10),
    ),
    light: AccentTones(
      accent: Color(0xFF20242C),
      accentHover: Color(0xFF2E333D),
      accentDeep: Color(0xFF14171C),
      onAccent: Color(0xFFFFFFFF),
    ),
  );

  const Accent(this.label, {required this.dark, required this.light});

  final String label;
  final AccentTones dark;
  final AccentTones light;

  static const fallback = violet;

  static Accent? fromName(Object? name) {
    for (final accent in values) {
      if (accent.name == name) return accent;
    }
    return null;
  }
}

/// A `#RRGGBB` colour from the records, or [fallback] when it isn't one.
Color hexColor(String hex, {Color fallback = const Color(0xFF9AA4B2)}) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  if (match == null) return fallback;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

/// [color] as `#RRGGBB`.
String colorHex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
