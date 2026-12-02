part of 'recruiter_billing_screen.dart';

const _primaryGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF4D7BFA), Color(0xFF2E4FE0)],
);

const _panelShadow = [
  BoxShadow(color: Color(0x0A26334D), blurRadius: 4, offset: Offset(0, 2)),
  BoxShadow(
    color: Color(0x5726334D),
    blurRadius: 38,
    spreadRadius: -28,
    offset: Offset(0, 16),
  ),
];

const _glyphs = {
  'wallet':
      '<path d="M18 7V5a1 1 0 0 0-1.3-1L5 7a2 2 0 0 0-1.5 2v9A2 2 0 0 0 5.5 20h13a2 2 0 0 0 2-2v-7a3 3 0 0 0-3-3H6"/><path d="M20.5 12h-5a2 2 0 1 0 0 4h5M16 14h.01"/>',
  'arrow': '<path d="M4 12h15m-6-6 6 6-6 6"/>',
  'back': '<path d="M20 12H5m6-6-6 6 6 6"/>',
  'check': '<path d="m5 12 4 4L19 6"/>',
  'lock':
      '<rect x="5" y="10" width="14" height="10" rx="2"/><path d="M8 10V7a4 4 0 1 1 8 0v3m-4 5v1"/>',
  'card':
      '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 10h18M7 15h3"/>',
};

Widget _glyph(String name, double size, Color color) => SvgPicture.string(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
  'stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">'
  '${_glyphs[name]}</svg>',
  width: size,
  height: size,
  excludeFromSemantics: true,
  colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
);

void _wash(
  Canvas canvas,
  Size size,
  Offset center,
  Size radii,
  Color color,
  double stop,
) {
  canvas.save();
  canvas.translate(size.width * center.dx, size.height * center.dy);
  canvas.scale(size.width * radii.width, size.height * radii.height);
  canvas.drawCircle(
    Offset.zero,
    1,
    Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
        stops: [0, stop],
      ).createShader(const Rect.fromLTWH(-1, -1, 2, 2)),
  );
  canvas.restore();
}

class _BillingCanvasPainter extends CustomPainter {
  const _BillingCanvasPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (dark || size.isEmpty) return;
    _wash(
      canvas,
      size,
      const Offset(.60, 1.12),
      const Size(.50, .36),
      const Color(0x172E63F0),
      .60,
    );
    _wash(
      canvas,
      size,
      const Offset(-.06, .46),
      const Size(.36, .30),
      const Color(0x1F6C5CE7),
      .60,
    );
    _wash(
      canvas,
      size,
      const Offset(.82, -.08),
      const Size(.46, .34),
      const Color(0x292E63F0),
      .65,
    );
  }

  @override
  bool shouldRepaint(_BillingCanvasPainter oldDelegate) =>
      dark != oldDelegate.dark;
}

class _BillingStagePainter extends CustomPainter {
  const _BillingStagePainter({required this.dark, required this.radius});

  final bool dark;
  final double radius;

  void _orb(Canvas canvas, Rect rect, Color middle, Color end) {
    final paint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-.36, -.44),
        radius: 1,
        colors: [const Color(0xB6FFFFFF), middle, end],
        stops: const [0, .55, 1],
      ).createShader(rect);
    canvas.drawOval(rect, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF192544), Color(0xFF26223C)]
              : const [Color(0xFFEAF0FF), Color(0xFFF4EEFF)],
        ).createShader(rect),
    );
    _wash(
      canvas,
      size,
      const Offset(.55, 1.05),
      const Size(.70, .70),
      dark ? const Color(0x80503256) : const Color(0xFFFFDCEE),
      .64,
    );
    _wash(
      canvas,
      size,
      const Offset(.92, 0),
      const Size(.55, .65),
      dark ? const Color(0x80543D83) : const Color(0xFFD8CBFF),
      .60,
    );
    _wash(
      canvas,
      size,
      const Offset(.12, .08),
      const Size(.60, .70),
      dark ? const Color(0x80325280) : const Color(0xFFC9DCFF),
      .62,
    );
    if (!dark) {
      _orb(
        canvas,
        const Rect.fromLTWH(-90, -100, 260, 260),
        const Color(0x60A5BEFF),
        const Color(0x369678FF),
      );
      _orb(
        canvas,
        Rect.fromLTWH(size.width - 220, -130, 340, 340),
        const Color(0x60BEA0FF),
        const Color(0x36FF96D2),
      );
      _orb(
        canvas,
        Rect.fromLTWH(-70, size.height - 150, 230, 230),
        const Color(0x60A5BEFF),
        const Color(0x369678FF),
      );
      _orb(
        canvas,
        Rect.fromLTWH(size.width - 150, size.height - 130, 200, 200),
        const Color(0x60FFBEE1),
        const Color(0x39B496FF),
      );
    }
    final rounded = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      rounded.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = dark ? const Color(0x4D7C9BFF) : const Color(0xD9FFFFFF),
    );
    if (!dark) {
      canvas.drawRRect(
        rounded.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x8CFFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(_BillingStagePainter oldDelegate) =>
      dark != oldDelegate.dark || radius != oldDelegate.radius;
}
