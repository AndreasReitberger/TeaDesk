import 'package:flutter/material.dart';
import 'l10n/generated/app_localizations.dart';

class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key, required this.onSelected});
  final ValueChanged<Locale> onSelected;

  Widget label(Locale locale) => Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: CustomPaint(
                size: const Size(24, 16), painter: _Flag(locale.languageCode))),
        const SizedBox(width: 8),
        Text(locale.languageCode == 'de' ? 'Deutsch' : 'English'),
      ]);
  @override
  Widget build(BuildContext context) {
    final current = Localizations.localeOf(context);
    return PopupMenuButton<Locale>(
        tooltip: AppLocalizations.of(context)!.language,
        initialValue: current,
        onSelected: onSelected,
        itemBuilder: (_) => [
              for (final locale in AppLocalizations.supportedLocales)
                CheckedPopupMenuItem(
                    value: locale,
                    checked: current == locale,
                    child: label(locale))
            ],
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              label(current),
              const Icon(Icons.arrow_drop_down)
            ])));
  }
}

// Draw at logical size so Windows does not need a flag emoji font.
class _Flag extends CustomPainter {
  const _Flag(this.code);
  final String code;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 60, size.height / 30);
    final paint = Paint();
    void rect(double x, double y, double w, double h, int color) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint..color = Color(color));
    }

    if (code == 'de') {
      rect(0, 0, 60, 10, 0xff000000);
      rect(0, 10, 60, 10, 0xffdd0000);
      rect(0, 20, 60, 10, 0xffffce00);
      return;
    }
    const red = 0xffc8102e, white = 0xffffffff;
    rect(0, 0, 60, 30, 0xff012169);
    for (final flip in [false, true]) {
      canvas.save();
      if (flip) {
        canvas.translate(60, 0);
        canvas.scale(-1, 1);
      }
      canvas.drawLine(
          Offset.zero,
          const Offset(60, 30),
          paint
            ..color = const Color(white)
            ..strokeWidth = 6);
      final offset = flip ? -1.1 : 1.1;
      canvas.drawLine(
          Offset(0, offset),
          Offset(30, 15 + offset),
          paint
            ..color = const Color(red)
            ..strokeWidth = 2);
      canvas.drawLine(Offset(30, 15 - offset), Offset(60, 30 - offset), paint);
      canvas.restore();
    }
    rect(25, 0, 10, 30, white);
    rect(0, 10, 60, 10, white);
    rect(27, 0, 6, 30, red);
    rect(0, 12, 60, 6, red);
  }

  @override
  bool shouldRepaint(_Flag oldDelegate) => oldDelegate.code != code;
}
