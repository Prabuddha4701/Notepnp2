import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:notepnp/theme/kitty_theme.dart';

enum KittyMood { happy, curious, sleepy, concerned, peek }

/// Consistent vector-drawn cartoon ginger cat mascot ("Kitty") per Agents.md.
class KittyIllustration extends StatelessWidget {
  final KittyMood mood;
  final double size;
  final double blinkAmount;
  final double tailAngle;

  const KittyIllustration({
    super.key,
    this.mood = KittyMood.happy,
    this.size = 96,
    this.blinkAmount = 0.0,
    this.tailAngle = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.92, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) {
        return Transform.scale(scale: scale, child: child);
      },
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _KittyPainter(
            mood: mood,
            furColor: palette.primaryGinger,
            stripeColor: palette.deepGinger,
            creamColor: const Color(0xFFFFF8EF),
            outlineColor: const Color(0xFF49382F),
            blushColor: const Color(0xFFF4A29E),
            earInnerColor: const Color(0xFFF7C9A9),
            blinkAmount: blinkAmount,
            tailAngle: tailAngle,
          ),
        ),
      ),
    );
  }
}

class _KittyPainter extends CustomPainter {
  final KittyMood mood;
  final Color furColor;
  final Color stripeColor;
  final Color creamColor;
  final Color outlineColor;
  final Color blushColor;
  final Color earInnerColor;
  final double blinkAmount;
  final double tailAngle;

  const _KittyPainter({
    required this.mood,
    required this.furColor,
    required this.stripeColor,
    required this.creamColor,
    required this.outlineColor,
    required this.blushColor,
    required this.earInnerColor,
    required this.blinkAmount,
    required this.tailAngle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeW = math.max(1.5, w * 0.026);

    final outlinePaint = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final furPaint = Paint()..color = furColor;
    final stripePaint = Paint()
      ..color = stripeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.8, w * 0.038)
      ..strokeCap = StrokeCap.round;
    final creamPaint = Paint()..color = creamColor;

    if (mood == KittyMood.peek) {
      _paintHead(canvas, w, h, w * 0.5, h * 0.56, w * 0.36, furPaint,
          creamPaint, stripePaint, outlinePaint, strokeW);
      return;
    }

    // Tail swaying gently on the right side
    canvas.save();
    final tailOrigin = Offset(w * 0.67, h * 0.78);
    canvas.translate(tailOrigin.dx, tailOrigin.dy);
    canvas.rotate(tailAngle);
    final tailPath = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        w * 0.22,
        -h * 0.04,
        w * 0.26,
        -h * 0.25,
        w * 0.16,
        -h * 0.30,
      );
    final tailPaint = Paint()
      ..color = furColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.11
      ..strokeCap = StrokeCap.round;
    final tailBorder = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.11 + strokeW * 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(tailPath, tailBorder);
    canvas.drawPath(tailPath, tailPaint);
    // Cute cream tail tip
    canvas.drawCircle(
      Offset(w * 0.16, -h * 0.30),
      w * 0.048,
      creamPaint,
    );
    canvas.restore();

    // Rounded cute sitting body
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.48, h * 0.72),
        width: w * 0.48,
        height: h * 0.38,
      ),
      Radius.circular(w * 0.22),
    );
    canvas.drawRRect(bodyRect, furPaint);
    canvas.drawRRect(bodyRect, outlinePaint);

    // Cream belly patch
    final bellyRect = Rect.fromCenter(
      center: Offset(w * 0.48, h * 0.74),
      width: w * 0.27,
      height: h * 0.26,
    );
    canvas.drawOval(bellyRect, creamPaint);

    // Little front paws
    for (final dx in [-0.11, 0.11]) {
      final pawRect = Rect.fromCenter(
        center: Offset(w * (0.48 + dx), h * 0.87),
        width: w * 0.13,
        height: h * 0.09,
      );
      canvas.drawOval(pawRect, creamPaint);
      canvas.drawOval(pawRect, outlinePaint);
    }

    // Subtle head tilt for curious / concerned moods
    canvas.save();
    final headCenter = Offset(w * 0.48, h * 0.41);
    if (mood == KittyMood.curious) {
      canvas.translate(headCenter.dx, headCenter.dy);
      canvas.rotate(-0.08);
      canvas.translate(-headCenter.dx, -headCenter.dy);
    } else if (mood == KittyMood.concerned) {
      canvas.translate(headCenter.dx, headCenter.dy);
      canvas.rotate(0.07);
      canvas.translate(-headCenter.dx, -headCenter.dy);
    }

    _paintHead(
      canvas,
      w,
      h,
      headCenter.dx,
      headCenter.dy,
      w * 0.30,
      furPaint,
      creamPaint,
      stripePaint,
      outlinePaint,
      strokeW,
    );
    canvas.restore();

    // Tiny celebratory sparkle for happy mood
    if (mood == KittyMood.happy) {
      final sparkPaint = Paint()
        ..color = stripeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, w * 0.02)
        ..strokeCap = StrokeCap.round;
      final sx = w * 0.84;
      final sy = h * 0.22;
      final sr = w * 0.045;
      canvas.drawLine(Offset(sx - sr, sy), Offset(sx + sr, sy), sparkPaint);
      canvas.drawLine(Offset(sx, sy - sr), Offset(sx, sy + sr), sparkPaint);
    }
  }

  void _paintHead(
    Canvas canvas,
    double w,
    double h,
    double cx,
    double cy,
    double r,
    Paint furPaint,
    Paint creamPaint,
    Paint stripePaint,
    Paint outlinePaint,
    double strokeW,
  ) {
    // Ears
    for (final side in [-1.0, 1.0]) {
      final earOuter = Path()
        ..moveTo(cx + side * r * 0.82, cy - r * 0.25)
        ..quadraticBezierTo(
          cx + side * r * 0.92,
          cy - r * 1.15,
          cx + side * r * 0.30,
          cy - r * 0.78,
        )
        ..close();
      canvas.drawPath(earOuter, furPaint);
      canvas.drawPath(earOuter, outlinePaint);

      final earInner = Path()
        ..moveTo(cx + side * r * 0.72, cy - r * 0.38)
        ..quadraticBezierTo(
          cx + side * r * 0.78,
          cy - r * 0.92,
          cx + side * r * 0.40,
          cy - r * 0.68,
        )
        ..close();
      canvas.drawPath(earInner, Paint()..color = earInnerColor);
    }

    // Rounded head oval
    final headRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: r * 2.15,
      height: r * 1.78,
    );
    canvas.drawOval(headRect, furPaint);
    canvas.drawOval(headRect, outlinePaint);

    // Ginger forehead stripes (3 soft stripes)
    canvas.drawLine(
      Offset(cx, cy - r * 0.78),
      Offset(cx, cy - r * 0.46),
      stripePaint,
    );
    canvas.drawLine(
      Offset(cx - r * 0.20, cy - r * 0.72),
      Offset(cx - r * 0.14, cy - r * 0.48),
      stripePaint,
    );
    canvas.drawLine(
      Offset(cx + r * 0.20, cy - r * 0.72),
      Offset(cx + r * 0.14, cy - r * 0.48),
      stripePaint,
    );

    // Side cheek stripes
    for (final side in [-1.0, 1.0]) {
      canvas.drawLine(
        Offset(cx + side * r * 0.96, cy + r * 0.02),
        Offset(cx + side * r * 0.72, cy + r * 0.08),
        stripePaint..strokeWidth = math.max(1.4, r * 0.09),
      );
      canvas.drawLine(
        Offset(cx + side * r * 0.94, cy + r * 0.22),
        Offset(cx + side * r * 0.70, cy + r * 0.24),
        stripePaint,
      );
    }

    // Cream muzzle
    final muzzleRect = Rect.fromCenter(
      center: Offset(cx, cy + r * 0.30),
      width: r * 1.04,
      height: r * 0.66,
    );
    canvas.drawOval(muzzleRect, creamPaint);

    // Soft rosy cheeks
    final blushPaint = Paint()..color = blushColor.withValues(alpha: 0.45);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx - r * 0.56, cy + r * 0.24),
        width: r * 0.32,
        height: r * 0.18,
      ),
      blushPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + r * 0.56, cy + r * 0.24),
        width: r * 0.32,
        height: r * 0.18,
      ),
      blushPaint,
    );

    // Expressive eyes
    final eyeY = cy - r * 0.04;
    final eyeOffsetX = r * 0.40;
    final eyePaint = Paint()..color = outlineColor;
    final isClosed = mood == KittyMood.sleepy || blinkAmount > 0.65;

    for (final side in [-1.0, 1.0]) {
      final ex = cx + side * eyeOffsetX;
      if (isClosed) {
        final closedPaint = Paint()
          ..color = outlineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW * 1.1
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(ex, eyeY + r * 0.04),
            width: r * 0.28,
            height: r * 0.16,
          ),
          0.15 * math.pi,
          0.7 * math.pi,
          false,
          closedPaint,
        );
      } else if (mood == KittyMood.happy) {
        // Large shiny eyes with catchlights
        canvas.drawCircle(Offset(ex, eyeY), r * 0.14, eyePaint);
        canvas.drawCircle(
          Offset(ex - r * 0.04, eyeY - r * 0.045),
          r * 0.048,
          Paint()..color = Colors.white,
        );
      } else {
        canvas.drawCircle(Offset(ex, eyeY), r * 0.135, eyePaint);
        canvas.drawCircle(
          Offset(ex - r * 0.04, eyeY - r * 0.045),
          r * 0.045,
          Paint()..color = Colors.white,
        );
        if (mood == KittyMood.concerned) {
          // Concerned little brow
          final browPaint = Paint()
            ..color = outlineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW * 0.9
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(
            Offset(ex - side * r * 0.14, eyeY - r * 0.22),
            Offset(ex + side * r * 0.12, eyeY - r * 0.30),
            browPaint,
          );
        }
      }
    }

    // Small pink nose
    final nosePath = Path()
      ..moveTo(cx - r * 0.10, cy + r * 0.16)
      ..lineTo(cx + r * 0.10, cy + r * 0.16)
      ..lineTo(cx, cy + r * 0.28)
      ..close();
    canvas.drawPath(nosePath, Paint()..color = blushColor);

    // Cute :3 mouth (or tiny 'o' / wavy frown for concerned)
    final mouthPaint = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW * 0.85
      ..strokeCap = StrokeCap.round;

    if (mood == KittyMood.concerned) {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx, cy + r * 0.44),
          width: r * 0.24,
          height: r * 0.14,
        ),
        math.pi * 1.15,
        math.pi * 0.7,
        false,
        mouthPaint,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx - r * 0.09, cy + r * 0.33),
          width: r * 0.18,
          height: r * 0.14,
        ),
        0.05 * math.pi,
        0.85 * math.pi,
        false,
        mouthPaint,
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx + r * 0.09, cy + r * 0.33),
          width: r * 0.18,
          height: r * 0.14,
        ),
        0.10 * math.pi,
        0.85 * math.pi,
        false,
        mouthPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _KittyPainter oldDelegate) {
    return oldDelegate.mood != mood ||
        oldDelegate.furColor != furColor ||
        oldDelegate.blinkAmount != blinkAmount ||
        oldDelegate.tailAngle != tailAngle;
  }
}

/// Compact circular Kitty companion avatar for headers and badges.
class KittyAvatar extends StatelessWidget {
  final double size;
  final KittyMood mood;

  const KittyAvatar({
    super.key,
    this.size = 34,
    this.mood = KittyMood.peek,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.softGinger.withValues(alpha: 0.65),
        shape: BoxShape.circle,
        border: Border.all(color: palette.borderColor, width: 1.2),
      ),
      alignment: Alignment.center,
      child: KittyIllustration(
        mood: mood,
        size: size * 0.88,
      ),
    );
  }
}

/// Minimalist empty state featuring curious Kitty, friendly copy, and optional CTA.
class KittyEmptyState extends StatelessWidget {
  final String title;
  final String subtitle;
  final KittyMood mood;
  final Widget? action;

  const KittyEmptyState({
    super.key,
    required this.title,
    required this.subtitle,
    this.mood = KittyMood.curious,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.secondaryBackground,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.borderColor),
                ),
                child: KittyIllustration(mood: mood, size: 96),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: textTheme.bodyMedium?.copyWith(
                  color: palette.secondaryText,
                ),
                textAlign: TextAlign.center,
              ),
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Subtle animated Kitty loading indicator (blinking + gentle tail sway).
class KittyLoading extends StatefulWidget {
  final String? message;
  final double size;

  const KittyLoading({
    super.key,
    this.message,
    this.size = 64,
  });

  @override
  State<KittyLoading> createState() => _KittyLoadingState();
}

class _KittyLoadingState extends State<KittyLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final blink = t > 0.85 ? 1.0 : 0.0;
        final tail = math.sin(t * math.pi * 2) * 0.14;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KittyIllustration(
              mood: KittyMood.happy,
              size: widget.size,
              blinkAmount: blink,
              tailAngle: tail,
            ),
            if (widget.message != null) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  widget.message!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.primaryText,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Happy Kitty badge/banner for successful actions.
class KittySuccess extends StatelessWidget {
  final String message;
  final double size;

  const KittySuccess({
    super.key,
    required this.message,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.success.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.success.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KittyIllustration(mood: KittyMood.happy, size: size),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Concerned Kitty error presentation that always keeps the error text clear.
class KittyError extends StatelessWidget {
  final String message;
  final double size;

  const KittyError({
    super.key,
    required this.message,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: palette.error.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.error.withValues(alpha: 0.35)),
          ),
          child: KittyIllustration(mood: KittyMood.concerned, size: size),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: palette.primaryText,
                ),
          ),
        ),
      ],
    );
  }
}

/// Subtle contextual Kitty companion hint (not a chatbot).
class KittyAssistant extends StatelessWidget {
  final String tip;
  final VoidCallback? onDismiss;

  const KittyAssistant({
    super.key,
    required this.tip,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.cream,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.borderColor),
      ),
      child: Row(
        children: [
          const KittyAvatar(size: 30, mood: KittyMood.peek),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tip,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.secondaryText,
                  ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: onDismiss,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    );
  }
}
