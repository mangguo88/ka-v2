import 'package:flutter/material.dart';

/// karing-v2：4 号图标核心（地球+K，深绿底）——代码画的，与 4 号图标一致：
/// 深绿底圆 + 亮绿地球线框（外圈+经纬弧+联网节点小圆点）+ 中间粗体 K。
/// 不读 assets 里的图片文件——那几张图是二进制、推不上 GitHub，
/// CI 打出来的包里还是旧紫蓝图标；代码画的在任何一版里都是 4 号图标。
/// [size] 是图标边长（默认 24，顶栏用；关于页用 128）。
class BrandIconCore extends StatelessWidget {
  const BrandIconCore({this.size = 24, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(
        painter: BrandIconCorePainter(),
      ),
    );
  }
}

class BrandIconCorePainter extends CustomPainter {
  const BrandIconCorePainter();

  static const _bg = Color(0xFF0B3D20);
  static const _bright = Color(0xFF2FBF71);

  @override
  void paint(Canvas canvas, Size size) {
    // karing-v2：按实际尺寸等比缩放（原稿按 34px 画，改小/放大后不变形）。
    final s = size.width / 34.0;
    final center = Offset(size.width / 2, size.height / 2);
    // 深绿底圆。
    canvas.drawCircle(center, size.width / 2, Paint()..color = _bg);
    // 亮绿地球线框：外圈 + 经纬弧。
    final line = Paint()
      ..color = _bright
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, 12.5 * s, line);
    canvas.drawOval(
      Rect.fromCenter(center: center, width: 8 * s, height: 25 * s),
      line,
    );
    canvas.drawOval(
      Rect.fromCenter(center: center, width: 25 * s, height: 8 * s),
      line,
    );
    // 联网节点小圆点。
    final dot = Paint()..color = _bright;
    for (final p in [
      center + Offset(0, -12.5 * s),
      center + Offset(0, 12.5 * s),
      center + Offset(-12.5 * s, 0),
      center + Offset(12.5 * s, 0),
      center + Offset(8.8 * s, -8.8 * s),
      center + Offset(-8.8 * s, 8.8 * s),
    ]) {
      canvas.drawCircle(p, 1.3 * s, dot);
    }
    // 中间粗体 K。
    final tp = TextPainter(
      text: TextSpan(
        text: "K",
        style: TextStyle(
          fontSize: 17 * s,
          fontWeight: FontWeight.w800,
          color: _bright,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      center - Offset(tp.width / 2, tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
