import 'package:flutter/material.dart';

const pine = Color(0xff073e35);
const ink = Color(0xff082e2a);
const brass = Color(0xffe0c691);
const ivory = Color(0xfff7f4e9);
const frogAsset = 'android/app/src/main/res/drawable-nodpi/frog.png';

extension PocketStyle on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get type => Theme.of(this).textTheme;
  bool get dark => colors.brightness == Brightness.dark;
  Color get panel => colors.surfaceContainerLowest;
  Color get subtle => colors.onSurfaceVariant;
  Color get line => colors.outlineVariant;
  Color get gold => dark ? brass : const Color(0xff795518);
  Color get goldTint =>
      dark ? const Color(0xff383121) : const Color(0xfff9f1df);
  bool get largeText => MediaQuery.textScalerOf(this).scale(16) > 20;
}

ThemeData pocketTheme(Brightness brightness) {
  final night = brightness == Brightness.dark;
  final c = ColorScheme.fromSeed(seedColor: pine, brightness: brightness)
      .copyWith(
        primary: night ? const Color(0xff9bd4bb) : const Color(0xff105b48),
        onPrimary: night ? ink : Colors.white,
        primaryContainer: night
            ? const Color(0xff1b3c34)
            : const Color(0xffe4f1e9),
        onPrimaryContainer: night ? const Color(0xffade3ca) : pine,
        surface: night ? const Color(0xff0b1917) : const Color(0xfff4f5f1),
        onSurface: night ? const Color(0xffecf4ef) : const Color(0xff122e28),
        onSurfaceVariant: night
            ? const Color(0xffa6bcb3)
            : const Color(0xff586964),
        surfaceContainerLowest: night ? const Color(0xff132522) : Colors.white,
        surfaceContainerLow: night
            ? const Color(0xff172c28)
            : const Color(0xfff8faf7),
        surfaceContainer: night
            ? const Color(0xff233732)
            : const Color(0xffe7ede8),
        outlineVariant: night
            ? const Color(0xff2b423c)
            : const Color(0xffdee5df),
      );
  final base = ThemeData(colorScheme: c, fontFamily: 'sans-serif');
  final type = base.textTheme.apply(
    bodyColor: c.onSurface,
    displayColor: c.onSurface,
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c.outlineVariant),
  );
  return base.copyWith(
    scaffoldBackgroundColor: c.surface,
    textTheme: type.copyWith(
      headlineSmall: type.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: type.titleLarge?.copyWith(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -.35,
      ),
      titleMedium: type.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodySmall: type.bodySmall?.copyWith(
        fontSize: 13,
        color: c.onSurfaceVariant,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 68,
      titleSpacing: 4,
      titleTextStyle: type.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: c.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      prefixIconColor: c.onSurfaceVariant,
      suffixIconColor: c.onSurfaceVariant,
      hintStyle: TextStyle(color: c.onSurfaceVariant, fontSize: 14),
      enabledBorder: border,
      border: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: c.primary, width: 1.5),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        iconSize: 22,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        minimumSize: const Size(48, 52),
        textStyle: type.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      showDragHandle: true,
      dragHandleColor: c.outlineVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStatePropertyAll(c.surfaceContainerLowest),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.primary : c.outline,
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.radius = 18});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
          color: Color(0x060f3528),
          blurRadius: 16,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Material(
      color: context.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: context.line),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    ),
  );
}

class FrogMark extends StatelessWidget {
  const FrogMark({super.key, this.size = 48});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * .105),
    decoration: BoxDecoration(
      color: ivory,
      shape: BoxShape.circle,
      border: Border.all(color: brass, width: 1.2),
    ),
    child: Image.asset(
      frogAsset,
      cacheWidth: (size * 3).round(),
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    ),
  );
}

class ForestBanner extends StatelessWidget {
  const ForestBanner({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.trailingLines = false,
  });
  final Widget child;
  final EdgeInsets padding;
  final bool trailingLines;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff062e29), Color(0xff0b4c3e), Color(0xff125d4c)],
        ),
      ),
      child: CustomPaint(
        painter: _Contours(trailingLines),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class _Contours extends CustomPainter {
  const _Contours(this.trailing);
  final bool trailing;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    final w = size.width, h = size.height;
    if (trailing) {
      canvas.translate(w * .46, h * .25);
      canvas.scale(.66, .52);
    }
    for (var i = -6; i < 17; i++) {
      final d = i * 8.0;
      p.color = i == 3 ? const Color(0x9dd4bd86) : const Color(0x357dc4a2);
      canvas.drawPath(
        Path()
          ..moveTo(w * .05 + d, h + 18)
          ..cubicTo(
            w * .45 + d,
            h * .77,
            w * .63 + d,
            h * 1.16,
            w * .71 + d,
            h * .38,
          )
          ..quadraticBezierTo(w * .76 + d, -h * .04, w * 1.22 + d, -h * .18),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Contours oldDelegate) => trailing != oldDelegate.trailing;
}

class LabelTag extends StatelessWidget {
  const LabelTag(
    this.text, {
    super.key,
    this.warm = false,
    this.neutral = false,
    this.icon,
  });
  final String text;
  final bool warm, neutral;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final fg = warm
        ? context.gold
        : neutral
        ? context.subtle
        : context.colors.onPrimaryContainer;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        color: warm
            ? context.goldTint
            : neutral
            ? context.colors.surfaceContainer
            : context.colors.primaryContainer,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PrimaryAction extends StatelessWidget {
  const PrimaryAction(
    this.text,
    this.icon, {
    super.key,
    required this.onTap,
    this.loading = false,
  });
  final String text;
  final IconData icon;
  final VoidCallback? onTap;
  final bool loading;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: context.dark ? const Color(0xff145a49) : pine,
      foregroundColor: ivory,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(icon, color: brass, size: 21),
        const SizedBox(width: 10),
        Flexible(child: Text(text)),
      ],
    ),
  );
}

class Appearance extends InheritedWidget {
  const Appearance({
    super.key,
    required this.mode,
    required this.choose,
    required super.child,
  });
  final ThemeMode mode;
  final ValueChanged<ThemeMode> choose;

  @override
  bool updateShouldNotify(Appearance oldWidget) => mode != oldWidget.mode;
}

class AppearanceMenu extends StatelessWidget {
  const AppearanceMenu({super.key});
  @override
  Widget build(BuildContext context) {
    final appearance = context
        .dependOnInheritedWidgetOfExactType<Appearance>()!;
    const options = {
      ThemeMode.system: '跟随系统',
      ThemeMode.light: '暖白',
      ThemeMode.dark: '墨绿',
    };
    return PopupMenuButton<ThemeMode>(
      tooltip: '切换主题',
      onSelected: appearance.choose,
      icon: Icon(
        Icons.settings_outlined,
        color: context.dark ? const Color(0xffb9d9cb) : context.colors.primary,
      ),
      color: context.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => [
        for (final opt in options.entries)
          CheckedPopupMenuItem(
            value: opt.key,
            checked: appearance.mode == opt.key,
            child: Text(opt.value),
          ),
      ],
    );
  }
}
