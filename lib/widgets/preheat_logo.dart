import 'package:flutter/material.dart';

import '../providers/app_icon_provider.dart';

/// 启动页 Unity 标志动画。
///
/// 标志先沿斜向逐步显影，再由主题色扫光带掠过并轻微回弹到位；
/// 入场结束后保持柔和的呼吸光晕。位图仅作为透明蒙版使用，颜色随主题适配。
class PreheatLogo extends StatefulWidget {
  const PreheatLogo({super.key, required this.style, this.size = 108});

  /// 参数保留用于兼容现有调用方，Unity 标志不随应用图标风格变化。
  final AppIconStyle style;
  final double size;

  @override
  State<PreheatLogo> createState() => _PreheatLogoState();
}

class _PreheatLogoState extends State<PreheatLogo>
    with TickerProviderStateMixin {
  late final AnimationController _entry = AnimationController(
    duration: const Duration(milliseconds: 2200),
    vsync: this,
  );
  late final AnimationController _glow = AnimationController(
    duration: const Duration(milliseconds: 2400),
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    _entry
      ..addStatusListener((status) {
        // 入场完成后再开始呼吸，避免两套节奏互相干扰。
        if (status == AnimationStatus.completed) {
          _glow.repeat(reverse: true);
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _entry.dispose();
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_entry, _glow]),
        builder: (context, _) {
          final t = _entry.value;
          final reveal = _segment(t, 0.02, 0.76, Curves.easeOutCubic);
          final settle = _segment(t, 0.00, 0.82, Curves.easeOutBack);
          final markOpacity = _segment(t, 0.02, 0.42, Curves.easeOut);
          final scan = _segment(t, 0.10, 0.80, Curves.easeInOutCubic);
          final scanIn = _segment(t, 0.08, 0.22, Curves.easeOut);
          final scanOut = 1.0 - _segment(t, 0.68, 0.90, Curves.easeOut);
          final scanOpacity = scanIn * scanOut * (isDark ? 0.82 : 0.68);

          // 光晕随标志显影而渐亮，入场后接续独立的呼吸节奏。
          final glowIn = _segment(t, 0.24, 1.00, Curves.easeOut);
          final breathe = Curves.easeInOutSine.transform(_glow.value);
          final glowAlpha = glowIn * ((isDark ? 0.18 : 0.11) + 0.08 * breathe);
          final glowBlur = 34.0 + 16.0 * breathe;
          final glowSpread = 1.0 + 3.0 * breathe;

          final clampedSettle = settle.clamp(0.0, 1.0);
          final scale = 0.80 + 0.20 * settle;
          final rotation = -0.055 * (1.0 - clampedSettle);
          final offsetY = 9.0 * (1.0 - clampedSettle);

          return DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: colorScheme.primary.withValues(alpha: glowAlpha),
                  blurRadius: glowBlur,
                  spreadRadius: glowSpread,
                ),
              ],
            ),
            child: RepaintBoundary(
              child: Transform.translate(
                offset: Offset(0, offsetY),
                child: Transform.rotate(
                  angle: rotation,
                  child: Transform.scale(
                    scale: scale,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Opacity(
                          opacity: markOpacity,
                          child: ClipPath(
                            clipper: _DiagonalRevealClipper(reveal),
                            clipBehavior: Clip.antiAlias,
                            child: _UnityMark(color: colorScheme.onSurface),
                          ),
                        ),
                        if (scanOpacity > 0)
                          Opacity(
                            opacity: scanOpacity,
                            child: ClipPath(
                              clipper: _DiagonalScanClipper(scan),
                              clipBehavior: Clip.antiAlias,
                              child: _UnityMark(color: colorScheme.primary),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _UnityMark extends StatelessWidget {
  const _UnityMark({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/unity_mark.png',
      fit: BoxFit.contain,
      color: color,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
    );
  }
}

/// 将整体进度映射到指定区间，并保证结果落在 0 到 1 之间。
double _segment(double t, double start, double end, Curve curve) {
  return curve.transform(((t - start) / (end - start)).clamp(0.0, 1.0));
}

/// 从右下向左上斜向揭示完整标志。
class _DiagonalRevealClipper extends CustomClipper<Path> {
  const _DiagonalRevealClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) {
    final boundary = size.height * (1.30 - progress * 1.60);
    final slope = size.height * 0.14;
    return Path()
      ..moveTo(0, boundary + slope)
      ..lineTo(size.width, boundary - slope)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant _DiagonalRevealClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}

/// 沿显影方向移动的窄扫光带，仅在标志不透明区域内可见。
class _DiagonalScanClipper extends CustomClipper<Path> {
  const _DiagonalScanClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) {
    final boundary = size.height * (1.30 - progress * 1.60);
    final slope = size.height * 0.14;
    final halfWidth = size.height * 0.055;
    final left = boundary + slope;
    final right = boundary - slope;
    return Path()
      ..moveTo(0, left - halfWidth)
      ..lineTo(size.width, right - halfWidth)
      ..lineTo(size.width, right + halfWidth)
      ..lineTo(0, left + halfWidth)
      ..close();
  }

  @override
  bool shouldReclip(covariant _DiagonalScanClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}
