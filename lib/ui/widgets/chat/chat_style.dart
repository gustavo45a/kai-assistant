import 'package:flutter/material.dart';
import '../../../models/app_theme.dart';
import '../../../services/device_profile.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Colores neutros del chat derivados del tema activo, al estilo de Claude/Gemini:
/// superficies planas y apenas elevadas, sin vidrio ni sombras.
class ChatColors {
  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color userBubble;
  final Color text;
  final Color muted;
  final Color divider;
  final Color accent;
  final Color accentSecondary;
  final Color codeBackground;

  const ChatColors({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.userBubble,
    required this.text,
    required this.muted,
    required this.divider,
    required this.accent,
    required this.accentSecondary,
    required this.codeBackground,
  });

  factory ChatColors.of(AppThemeData theme) {
    Color mix(double t) =>
        Color.lerp(theme.backgroundColor, theme.textColor, t)!;
    return ChatColors(
      background: theme.backgroundColor,
      surface: mix(0.06),
      surfaceHigh: mix(0.10),
      userBubble: mix(0.12),
      text: theme.textColor,
      muted: theme.subtitleColor,
      divider: mix(0.12),
      accent: theme.primaryColor,
      accentSecondary: theme.secondaryColor,
      codeBackground: Color.lerp(theme.backgroundColor, Colors.black, 0.35)!,
    );
  }

  bool get _isDark => background.computeLuminance() < 0.5;

  /// Panel con relieve: degradado suave (luz arriba, sombra abajo), borde con brillo
  /// y dos sombras (contacto + proyectada). En gama baja se usa una sola sombra.
  /// [level] 1 = tarjeta, 2 = panel flotante (barra de escritura, hojas).
  BoxDecoration raised(
      {double radius = 16, Color? base, int level = 1, bool selected = false}) {
    final b = base ?? surface;
    final dark = _isDark;
    final top = Color.lerp(b, Colors.white, dark ? 0.07 : 0.55)!;
    final bottom = Color.lerp(b, Colors.black, dark ? 0.18 : 0.04)!;
    final a = dark ? 0.55 : 0.16;
    final lift = level >= 2 ? 1.6 : 1.0;
    final low = DeviceProfile.instance.isLowEnd;
    return BoxDecoration(
      gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected
            ? accent.withValues(alpha: 0.7)
            : (dark
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.white.withValues(alpha: 0.9)),
      ),
      boxShadow: [
        BoxShadow(
            color: Colors.black.withValues(alpha: a),
            blurRadius: 14 * lift,
            offset: Offset(0, 6 * lift)),
        if (!low)
          BoxShadow(
              color: Colors.black.withValues(alpha: a * 0.7),
              blurRadius: 2.5,
              offset: const Offset(0, 1)),
      ],
    );
  }

  /// Superficie hundida (campos de texto, bloques de código): sombra interior simulada con degradado inverso.
  BoxDecoration sunken({double radius = 12, Color? base}) {
    final b = base ?? codeBackground;
    final dark = _isDark;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.lerp(b, Colors.black, dark ? 0.25 : 0.06)!, b],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.06)),
    );
  }

  /// Degradado de la marca de Vantablack Hub (saludo y logotipo).
  LinearGradient get brandGradient => LinearGradient(
        colors: [accent, accentSecondary],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
}

/// Logotipo estático de Vantablack Hub: una chispa con el degradado del tema.
/// Sustituye al avatar animado en cada mensaje, que era costoso de redibujar.
class HubMark extends StatelessWidget {
  final double size;
  final ChatColors colors;

  const HubMark({super.key, required this.colors, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => colors.brandGradient.createShader(bounds),
      blendMode: BlendMode.srcIn,
      child: Icon(HubIcons.auto_awesome, size: size, color: Colors.white),
    );
  }
}

/// Fondo de las hojas inferiores. Usa `Material` (y no un `Container` pintado) para que
/// los interruptores y opciones de lista muestren su efecto al tocarlos.
class SheetSurface extends StatelessWidget {
  final ChatColors colors;
  final Widget child;
  final double maxHeightFactor;

  const SheetSurface(
      {super.key,
      required this.colors,
      required this.child,
      this.maxHeightFactor = 0.9});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * maxHeightFactor),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(colors.background, colors.text, 0.08)!,
              Color.lerp(colors.background, colors.text, 0.03)!
            ],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
              top: BorderSide(color: colors.text.withValues(alpha: 0.12))),
          boxShadow: const [
            BoxShadow(
                color: Color(0x99000000), blurRadius: 30, offset: Offset(0, -8))
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: child,
        ),
      ),
    );
  }
}
