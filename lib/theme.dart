import 'package:material_ui/material_ui.dart';

import 'models.dart';

/// Colors from the RxEasy medical theme (same as the wireframe and slides).
class AppColors {
  static const teal = Color(0xFF0F8B8D);
  static const ink = Color(0xFF12343B);
  static const mint = Color(0xFFF2F8F8); // page background
  static const tealDark = Color(0xFF0B6B6D);
  static const fill = Color(0xFFE2F2F0);
  static const line = Color(0xFFD7E7E6);
  static const muted = Color(0xFF587A80);
  static const coral = Color(0xFFD9503C); // Warnings
  static const blue = Color(0xFF2F78BF); // What it's for
  static const amber = Color(0xFFC78A0E); // Possible side effects
  static const warnTint = Color(0xFFFDEBE7);
  static const useTint = Color(0xFFE3F0FB);
  static const sideTint = Color(0xFFFFF4D9);
  static const errorText = Color(0xFFB4432F);
  static const errorFill = Color(0xFFFDEBE7);
}

/// One soft shadow used on every raised surface, so the app looks consistent.
const List<BoxShadow> kSoftShadow = [
  BoxShadow(color: Color(0x140B3B40), blurRadius: 14, offset: Offset(0, 4)),
  BoxShadow(color: Color(0x0A0B3B40), blurRadius: 2, offset: Offset(0, 1)),
];

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.teal,
    primary: AppColors.teal,
    onPrimary: Colors.white,
    error: AppColors.errorText,
  );

  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.mint,
    textTheme: Typography.blackMountainView.apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.teal,
      foregroundColor: Colors.white,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x330B3B40),
      elevation: 8,
      height: 68,
      indicatorColor: AppColors.fill,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 13,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? AppColors.teal : AppColors.muted,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: kBold20.copyWith(color: AppColors.ink),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.line),
      labelStyle: const TextStyle(color: AppColors.ink, fontSize: 14, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : AppColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? AppColors.teal : AppColors.fill,
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: const TextStyle(color: AppColors.muted, fontSize: 16),
      enabledBorder: border(AppColors.line),
      focusedBorder: border(AppColors.teal, 2),
      errorBorder: border(AppColors.errorText),
      focusedErrorBorder: border(AppColors.errorText, 2),
      errorStyle: const TextStyle(color: AppColors.errorText, fontSize: 14),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.teal,
        foregroundColor: Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        minimumSize: const Size.fromHeight(52), // large touch target
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: kBold16,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.teal,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: AppColors.teal, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: kBold16,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.teal,
        minimumSize: const Size(64, 48), // not full width, so dialogs stay valid
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Use this on every result screen too, so the wording never changes.
class DisclaimerBanner extends StatelessWidget {
  const DisclaimerBanner({super.key});

  static const message = 'This is US label data. Ask a pharmacist or doctor before use.';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Panel(
        color: AppColors.fill,
        radius: 12,
        border: AppColors.line,
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: AppColors.teal),
            SizedBox(width: 10),
            Expanded(child: Text(message, style: TextStyle(fontSize: 14))),
          ],
        ),
      ),
    );
  }
}

/// The reminder pinned to the bottom of a screen.
class PinnedDisclaimer extends StatelessWidget {
  const PinnedDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      top: false,
      child: Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 12), child: DisclaimerBanner()),
    );
  }
}

enum LabelKind { warnings, uses, sideEffects }

class _CardStyle {
  const _CardStyle(this.title, this.icon, this.color, this.tint);
  final String title;
  final IconData icon;
  final Color color;
  final Color tint;
}

/// One color-coded card. Color is never the only cue: every card also has an
/// icon and a title.
class LabelCard extends StatelessWidget {
  const LabelCard({super.key, required this.kind, required this.info});

  final LabelKind kind;
  final CardInfo info;

  _CardStyle get _style {
    switch (kind) {
      case LabelKind.warnings:
        return const _CardStyle(
          'Warnings',
          Icons.priority_high,
          AppColors.coral,
          AppColors.warnTint,
        );
      case LabelKind.uses:
        return const _CardStyle(
          'What it\u2019s for',
          Icons.info_outline,
          AppColors.blue,
          AppColors.useTint,
        );
      case LabelKind.sideEffects:
        return const _CardStyle(
          'Possible side effects',
          Icons.healing,
          AppColors.amber,
          AppColors.sideTint,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final text = info.isEmpty ? 'Not listed on this label. Ask a pharmacist.' : info.summary;

    return Semantics(
      container: true,
      child: Panel(
        padding: const EdgeInsets.all(16),
        color: style.tint,
        radius: 16,
        border: style.color.withValues(alpha: 0.45),
        raised: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: style.color, shape: BoxShape.circle),
                  child: Icon(style.icon, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(child: Heading(style.title)),
              ],
            ),
            const SizedBox(height: 10),
            Text(text, style: const TextStyle(fontSize: 16, height: 1.5)),
            if (!info.isEmpty) ...[
              const SizedBox(height: 8),
              Text('From the label: ${info.sources.join(', ')}', style: kMuted13),
            ],
          ],
        ),
      ),
    );
  }
}

// ---- Small pieces used on many screens ----

const kMuted13 = TextStyle(fontSize: 13, color: AppColors.muted);
const kMuted14 = TextStyle(fontSize: 14, color: AppColors.muted);
const kBold16 = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
const kBold18 = TextStyle(fontSize: 18, fontWeight: FontWeight.w800);
const kBold20 = TextStyle(fontSize: 20, fontWeight: FontWeight.w800);
const kBold24 = TextStyle(fontSize: 24, fontWeight: FontWeight.w800);
const kBold26 = TextStyle(fontSize: 26, fontWeight: FontWeight.w800);

/// A scrolling list, centered and at most 600 wide, so it also suits a tablet.
class CenteredList extends StatelessWidget {
  const CenteredList({super.key, required this.children, this.padding = const EdgeInsets.all(16)});

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: ListView(padding: padding, children: children),
    ),
  );
}

/// A box with a rounded border (white by default).
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.border = AppColors.line,
    this.radius = 12,
    this.padding = const EdgeInsets.all(12),
    this.width,
    this.raised = false,
  });

  final Widget child;
  final Color color;
  final Color border;
  final double radius;
  final EdgeInsets padding;
  final double? width;

  /// Adds the soft shadow. Use it on cards, not on small notes.
  final bool raised;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border, width: 1),
      boxShadow: raised ? kSoftShadow : null,
    ),
    child: child,
  );
}

/// A heading that screen readers announce as a heading.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.style = kBold18});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(text, style: style));
}

/// The small spinner shown inside a button while it works.
class ButtonSpinner extends StatelessWidget {
  const ButtonSpinner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 22,
    width: 22,
    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
  );
}

enum Pic { bottle, cabinet, notFound }

/// Medicine pictures drawn in code, so there are no image files to add.
class Illustration extends StatelessWidget {
  const Illustration(this.pic, {super.key, this.size = 96});

  final Pic pic;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: _PicPainter(pic)),
  );
}

class _PicPainter extends CustomPainter {
  _PicPainter(this.pic);

  final Pic pic;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final fill = Paint();
    Paint stroke(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = c;
    void box(double l, double t, double r, double b, Color c, [double rad = 4]) =>
        canvas.drawRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(rad)), fill..color = c);
    void cross(double x, double y, double s, Color c) {
      box(x - s, y - s / 3, x + s, y + s / 3, c, 2);
      box(x - s / 3, y - s, x + s / 3, y + s, c, 2);
    }

    switch (pic) {
      case Pic.bottle:
        box(26, 36, 74, 92, AppColors.teal, 9);
        box(34, 25, 66, 40, const Color(0xFF0B6B6D), 3);
        box(30, 12, 70, 27, AppColors.ink, 5);
        box(33, 52, 67, 80, Colors.white, 5);
        cross(50, 66, 9, AppColors.coral);
        canvas.save();
        canvas.translate(80, 84);
        canvas.rotate(-0.6);
        box(-16, -6, 0, 6, AppColors.coral, 6);
        box(0, -6, 16, 6, AppColors.amber, 6);
        canvas.restore();
      case Pic.cabinet:
        box(14, 8, 86, 92, Colors.white, 8);
        canvas.drawRRect(
          RRect.fromLTRBR(14, 8, 86, 92, const Radius.circular(8)),
          stroke(AppColors.ink, 4),
        );
        canvas.drawLine(const Offset(14, 44), const Offset(86, 44), stroke(AppColors.ink, 3));
        canvas.drawLine(const Offset(14, 70), const Offset(86, 70), stroke(AppColors.ink, 3));
        box(22, 26, 34, 44, AppColors.coral, 3);
        box(40, 30, 52, 44, AppColors.blue, 3);
        box(58, 24, 70, 44, AppColors.amber, 3);
        box(22, 52, 36, 70, AppColors.teal, 3);
        box(42, 56, 54, 70, AppColors.coral, 3);
        box(60, 50, 76, 70, AppColors.blue, 3);
        cross(50, 81, 6, AppColors.teal);
      case Pic.notFound:
        canvas.drawCircle(const Offset(42, 42), 24, stroke(AppColors.ink, 7));
        canvas.drawLine(const Offset(60, 60), const Offset(84, 84), stroke(AppColors.ink, 10));
        canvas.drawLine(const Offset(33, 33), const Offset(51, 51), stroke(AppColors.coral, 5));
        canvas.drawLine(const Offset(51, 33), const Offset(33, 51), stroke(AppColors.coral, 5));
    }
  }

  @override
  bool shouldRepaint(_PicPainter old) => old.pic != pic;
}
