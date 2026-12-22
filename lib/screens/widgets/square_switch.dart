import 'package:flutter/material.dart';
import 'package:kav2/screens/theme_define.dart';

/// karing-v2：方形缩小开关（aa 2026-12-22：所有胶囊背景框适当
/// 缩小改方形）。原生 Switch 轨道形状主题改不了，故手绘：
/// 轨道 38×22 小圆角 4，滑块 16×16 方形小圆角 3；
/// 开是主题绿（或调用方给的 activeTrackColor）、关是灰。
class SquareSwitch extends StatelessWidget {
  const SquareSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeThumbColor,
    this.activeTrackColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeThumbColor;
  final Color? activeTrackColor;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onColor = activeTrackColor ?? ThemeDefine.accentColor(context);
    final offColor = isDark ? Colors.white24 : Colors.black26;
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => onChanged!(!value) : null,
          child: SizedBox(
            width: 44,
            height: 32,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 38,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: value ? onColor : offColor,
                ),
                child: Stack(
                  children: [
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 140),
                      alignment: value
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          // 滑块统一白色：有调用方把 activeThumbColor
                          // 传成主题绿（原生开关轨道是浅色），这里
                          // 轨道已是主题绿，滑块再绿就看不见了。
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
