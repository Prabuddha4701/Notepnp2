import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Recognizes hand-drawn strokes and snaps them to clean geometric shapes:
/// lines, circles, triangles, rectangles, 5-pointed stars, and hearts.
class ShapeAssist {
  ShapeAssist._();

  static const int _sampleCount = 72;

  static List<Offset> snapShape(List<Offset> raw) {
    if (raw.length < 5) return raw;

    final filtered = <Offset>[raw.first];
    for (int i = 1; i < raw.length; i++) {
      if ((raw[i] - filtered.last).distance >= 0.5) {
        filtered.add(raw[i]);
      }
    }
    if (filtered.length < 5) return raw;

    double pathLength = 0;
    double minX = filtered.first.dx, maxX = filtered.first.dx;
    double minY = filtered.first.dy, maxY = filtered.first.dy;

    for (int i = 0; i < filtered.length; i++) {
      final p = filtered[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
      if (i > 0) {
        pathLength += (p - filtered[i - 1]).distance;
      }
    }

    final directDist = (filtered.last - filtered.first).distance;
    if (directDist > 20 && pathLength / directDist < 1.15) {
      final maxPerp = _maxPerpendicularDistance(
        filtered,
        filtered.first,
        filtered.last,
      );
      if (maxPerp < math.max(14.0, directDist * 0.10)) {
        return _samplePolyline([filtered.first, filtered.last], closed: false);
      }
    }

    final width = maxX - minX;
    final height = maxY - minY;
    final diag = math.sqrt(width * width + height * height);
    if (diag < 28) return raw;

    // Require roughly closed path for closed shapes.
    if (directDist > math.max(diag * 0.42, 32.0) || pathLength < diag * 1.55) {
      return raw;
    }

    final closedRaw = List<Offset>.from(filtered);
    if (directDist > 1.0) {
      closedRaw.add(filtered.first);
    }
    final userLoop = _resampleOpenOrClosed(closedRaw, _sampleCount);
    final meanCenter = _meanPoint(userLoop);
    final boxCenter = Offset((minX + maxX) / 2, (minY + maxY) / 2);

    final radii = userLoop.map((p) => (p - meanCenter).distance).toList();
    final avgRadius = radii.reduce((a, b) => a + b) / radii.length;
    if (avgRadius < 12) return raw;

    final variance = radii
            .map((r) => (r - avgRadius) * (r - avgRadius))
            .reduce((a, b) => a + b) /
        radii.length;
    final cv = math.sqrt(variance) / avgRadius;
    final aspect = math.min(width, height) / math.max(width, height);
    final absArea = _polygonArea(userLoop).abs();
    final fillRatio = (width > 1 && height > 1) ? absArea / (width * height) : 0.0;

    // 1. Circle candidate
    double circleScore = double.infinity;
    List<Offset>? circleResult;
    if (aspect >= 0.65 && cv < 0.16) {
      final circlePts = _buildCirclePoints(meanCenter, avgRadius, 48);
      circleScore = _normalizedChamfer(
        userLoop,
        _resampleOpenOrClosed(circlePts, _sampleCount),
        diag,
      );
      circleResult = circlePts;
    }

    // 2. Rectangle candidate (axis-aligned & PCA-oriented)
    final axisRectCorners = [
      Offset(minX, minY),
      Offset(maxX, minY),
      Offset(maxX, maxY),
      Offset(minX, maxY),
    ];
    final axisRectSampled = _resampleClosedPolygon(axisRectCorners, _sampleCount);
    double rectScore = _normalizedChamfer(userLoop, axisRectSampled, diag);
    List<Offset> bestRectCorners = axisRectCorners;

    final orientedCorners = _fitOrientedRectCorners(userLoop);
    if (orientedCorners != null) {
      final orientedSampled =
          _resampleClosedPolygon(orientedCorners, _sampleCount);
      final orientedScore = _normalizedChamfer(userLoop, orientedSampled, diag);
      if (orientedScore + 0.015 < rectScore) {
        rectScore = orientedScore;
        bestRectCorners = orientedCorners;
      }
    }

    // 3. Triangle candidate (max-area 3-gon among subsampled points)
    final triCorners = _findMaxAreaTriangle(userLoop);
    final triSampled = _resampleClosedPolygon(triCorners, _sampleCount);
    final triangleScore = _normalizedChamfer(userLoop, triSampled, diag);

    // 4. Star candidate (5-pointed outline & intersecting pentagram)
    final starCandidate = _fitBestStar(userLoop, meanCenter, diag);

    // 5. Heart candidate
    final heartPts = _buildHeartPoints(minX, maxX, minY, maxY);
    final heartScore = _normalizedChamfer(
      userLoop,
      _resampleOpenOrClosed(heartPts, _sampleCount),
      diag,
    );

    // Guard: distinguish near-square rectangles from circles reliably.
    if (circleScore < 0.075 && rectScore < 0.075) {
      if (fillRatio > 0.855 || cv > 0.095) {
        circleScore += 0.025;
      } else {
        rectScore += 0.025;
      }
    }

    // Pick best matching shape.
    String bestShape = 'none';
    double bestScore = double.infinity;

    void consider(String name, double score, double limit) {
      if (score <= limit && score < bestScore) {
        bestScore = score;
        bestShape = name;
      }
    }

    consider('circle', circleScore, 0.075);
    consider('rect', rectScore, 0.080);
    consider('triangle', triangleScore, 0.080);
    consider('star', starCandidate.score, starCandidate.limit);
    consider('heart', heartScore, 0.085);

    switch (bestShape) {
      case 'circle':
        return circleResult!;
      case 'rect':
        return _samplePolyline(bestRectCorners, closed: true);
      case 'triangle':
        return _samplePolyline(triCorners, closed: true);
      case 'star':
        return _samplePolyline(starCandidate.outlineVertices, closed: true);
      case 'heart':
        return heartPts;
      default:
        // Fallback to boxCenter circle if user drew a very rough closed loop
        // with low radial variance that didn't trigger boxCenter vs meanCenter.
        if (aspect >= 0.72 && cv < 0.14) {
          return _buildCirclePoints(boxCenter, avgRadius, 48);
        }
        return raw;
    }
  }

  static double _maxPerpendicularDistance(
    List<Offset> points,
    Offset start,
    Offset end,
  ) {
    final lineVec = end - start;
    final len = lineVec.distance;
    if (len < 1e-6) return 0;
    double maxDist = 0;
    for (final p in points) {
      final cross =
          ((p.dx - start.dx) * lineVec.dy - (p.dy - start.dy) * lineVec.dx)
              .abs();
      final d = cross / len;
      if (d > maxDist) maxDist = d;
    }
    return maxDist;
  }

  static List<Offset> _resampleOpenOrClosed(List<Offset> points, int count) {
    if (points.length <= 1 || count <= 1) return points;

    final cumDist = <double>[0.0];
    for (int i = 1; i < points.length; i++) {
      cumDist.add(cumDist.last + (points[i] - points[i - 1]).distance);
    }
    final total = cumDist.last;
    if (total < 1e-6) return List<Offset>.filled(count, points.first);

    final result = <Offset>[];
    int seg = 0;
    for (int k = 0; k < count; k++) {
      final target = (total * k) / (count - 1);
      while (seg < cumDist.length - 2 && cumDist[seg + 1] < target) {
        seg++;
      }
      final segLen = cumDist[seg + 1] - cumDist[seg];
      final t = segLen > 1e-6 ? (target - cumDist[seg]) / segLen : 0.0;
      result.add(Offset.lerp(points[seg], points[seg + 1], t)!);
    }
    return result;
  }

  static List<Offset> _resampleClosedPolygon(
    List<Offset> vertices,
    int count,
  ) {
    final closed = [...vertices, vertices.first];
    return _resampleOpenOrClosed(closed, count);
  }

  static Offset _meanPoint(List<Offset> points) {
    double sx = 0, sy = 0;
    for (final p in points) {
      sx += p.dx;
      sy += p.dy;
    }
    return Offset(sx / points.length, sy / points.length);
  }

  static double _polygonArea(List<Offset> points) {
    double sum = 0;
    for (int i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      sum += a.dx * b.dy - b.dx * a.dy;
    }
    return sum * 0.5;
  }

  static double _normalizedChamfer(
    List<Offset> a,
    List<Offset> b,
    double normDiag,
  ) {
    double sumA = 0;
    for (final pa in a) {
      double minD2 = double.infinity;
      for (final pb in b) {
        final dx = pa.dx - pb.dx;
        final dy = pa.dy - pb.dy;
        final d2 = dx * dx + dy * dy;
        if (d2 < minD2) minD2 = d2;
      }
      sumA += math.sqrt(minD2);
    }

    double sumB = 0;
    for (final pb in b) {
      double minD2 = double.infinity;
      for (final pa in a) {
        final dx = pb.dx - pa.dx;
        final dy = pb.dy - pa.dy;
        final d2 = dx * dx + dy * dy;
        if (d2 < minD2) minD2 = d2;
      }
      sumB += math.sqrt(minD2);
    }

    final mean = 0.5 * ((sumA / a.length) + (sumB / b.length));
    return mean / normDiag;
  }

  static List<Offset> _buildCirclePoints(
    Offset center,
    double radius,
    int steps,
  ) {
    return List<Offset>.generate(steps + 1, (i) {
      final angle = (2 * math.pi * i) / steps;
      return Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
    });
  }

  static List<Offset>? _fitOrientedRectCorners(List<Offset> points) {
    final c = _meanPoint(points);
    double cxx = 0, cyy = 0, cxy = 0;
    for (final p in points) {
      final dx = p.dx - c.dx;
      final dy = p.dy - c.dy;
      cxx += dx * dx;
      cyy += dy * dy;
      cxy += dx * dy;
    }
    if ((cxx - cyy).abs() < 1e-3 && cxy.abs() < 1e-3) return null;

    final theta = 0.5 * math.atan2(2 * cxy, cxx - cyy);
    // Skip near-axis-aligned angles so upright rects stay strictly axis-aligned.
    final mod90 = (theta % (math.pi / 2)).abs();
    final distToAxis = math.min(mod90, (math.pi / 2) - mod90);
    if (distToAxis < 0.18) return null; // ~10.3 degrees

    final cosT = math.cos(theta);
    final sinT = math.sin(theta);

    double minU = double.infinity, maxU = -double.infinity;
    double minV = double.infinity, maxV = -double.infinity;
    for (final p in points) {
      final dx = p.dx - c.dx;
      final dy = p.dy - c.dy;
      final u = dx * cosT + dy * sinT;
      final v = -dx * sinT + dy * cosT;
      if (u < minU) minU = u;
      if (u > maxU) maxU = u;
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }

    Offset fromUV(double u, double v) => Offset(
          c.dx + u * cosT - v * sinT,
          c.dy + u * sinT + v * cosT,
        );

    return [
      fromUV(minU, minV),
      fromUV(maxU, minV),
      fromUV(maxU, maxV),
      fromUV(minU, maxV),
    ];
  }

  static List<Offset> _findMaxAreaTriangle(List<Offset> points) {
    final sub = _resampleOpenOrClosed(points, 32);
    double bestArea = -1;
    int bi = 0, bj = 10, bk = 21;
    for (int i = 0; i < sub.length - 2; i++) {
      final a = sub[i];
      for (int j = i + 1; j < sub.length - 1; j++) {
        final b = sub[j];
        for (int k = j + 1; k < sub.length; k++) {
          final c = sub[k];
          final area = ((b.dx - a.dx) * (c.dy - a.dy) -
                  (c.dx - a.dx) * (b.dy - a.dy))
              .abs();
          if (area > bestArea) {
            bestArea = area;
            bi = i;
            bj = j;
            bk = k;
          }
        }
      }
    }
    return [sub[bi], sub[bj], sub[bk]];
  }

  static _StarMatch _fitBestStar(
    List<Offset> userLoop,
    Offset center,
    double diag,
  ) {
    // Find max distance from center to estimate outer radius and peak angle.
    double maxR = 0;
    Offset farthest = userLoop.first;
    for (final p in userLoop) {
      final d = (p - center).distance;
      if (d > maxR) {
        maxR = d;
        farthest = p;
      }
    }
    final peakAngle = math.atan2(
      farthest.dy - center.dy,
      farthest.dx - center.dx,
    );

    // Snap near-upright stars cleanly to -pi/2.
    final candidateAngles = <double>{-math.pi / 2};
    final diffUpright = _angleDiff(peakAngle, -math.pi / 2);
    if (diffUpright > 0.22) {
      candidateAngles.add(peakAngle);
    }

    double bestScore = double.infinity;
    double bestLimit = 0.085;
    List<Offset> bestVertices = _buildOutlineStarVertices(
      center,
      maxR * 0.94,
      -math.pi / 2,
    );

    for (final angle in candidateAngles) {
      for (final scale in const [0.90, 0.98]) {
        final r = maxR * scale;
        final outline = _buildOutlineStarVertices(center, r, angle);

        // 1. Outline 5-pointed star check
        final outlineSampled = _resampleClosedPolygon(outline, _sampleCount);
        final outlineScore = _normalizedChamfer(userLoop, outlineSampled, diag);
        if (outlineScore < bestScore) {
          bestScore = outlineScore;
          bestLimit = 0.085;
          bestVertices = outline;
        }

        // 2. Intersecting 5-stroke pentagram check
        final pentagram = _buildPentagramVertices(center, r, angle);
        final pentagramSampled =
            _resampleClosedPolygon(pentagram, _sampleCount);
        final pentagramScore =
            _normalizedChamfer(userLoop, pentagramSampled, diag);
        if (pentagramScore < bestScore) {
          bestScore = pentagramScore;
          bestLimit = 0.105;
          bestVertices = outline;
        }
      }
    }

    return _StarMatch(
      score: bestScore,
      limit: bestLimit,
      outlineVertices: bestVertices,
    );
  }

  static double _angleDiff(double a, double b) {
    final step = (2 * math.pi) / 5;
    double d = ((a - b) % step).abs();
    if (d > step / 2) d = step - d;
    return d;
  }

  static List<Offset> _buildOutlineStarVertices(
    Offset center,
    double outerR,
    double startAngle,
  ) {
    final innerR = outerR * 0.40;
    return List<Offset>.generate(10, (i) {
      final r = i.isEven ? outerR : innerR;
      final angle = startAngle + (i * math.pi / 5);
      return Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
    });
  }

  static List<Offset> _buildPentagramVertices(
    Offset center,
    double radius,
    double startAngle,
  ) {
    final outer = List<Offset>.generate(5, (i) {
      final angle = startAngle + (i * 2 * math.pi / 5);
      return Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
    });
    return [outer[0], outer[2], outer[4], outer[1], outer[3]];
  }

  static List<Offset> _buildHeartPoints(
    double minX,
    double maxX,
    double minY,
    double maxY,
  ) {
    const steps = 64;
    final rawHeart = <Offset>[];
    double hMinX = double.infinity, hMaxX = -double.infinity;
    double hMinY = double.infinity, hMaxY = -double.infinity;

    for (int i = 0; i < steps; i++) {
      final t = (2 * math.pi * i) / steps;
      final sinT = math.sin(t);
      final x = 16 * sinT * sinT * sinT;
      final y = -(13 * math.cos(t) -
          5 * math.cos(2 * t) -
          2 * math.cos(3 * t) -
          math.cos(4 * t));
      if (x < hMinX) hMinX = x;
      if (x > hMaxX) hMaxX = x;
      if (y < hMinY) hMinY = y;
      if (y > hMaxY) hMaxY = y;
      rawHeart.add(Offset(x, y));
    }

    final hw = hMaxX - hMinX;
    final hh = hMaxY - hMinY;
    final targetW = maxX - minX;
    final targetH = maxY - minY;

    final mapped = rawHeart.map((p) {
      final nx = (p.dx - hMinX) / hw;
      final ny = (p.dy - hMinY) / hh;
      return Offset(minX + nx * targetW, minY + ny * targetH);
    }).toList();

    // Duplicate the top cleft (index 0) and bottom tip (index steps ~/ 2)
    // so Notecanvas's quadratic Bezier smoothing preserves crisp cusps.
    final result = <Offset>[];
    for (int i = 0; i < mapped.length; i++) {
      result.add(mapped[i]);
      if (i == 0 || i == steps ~/ 2) {
        result.add(mapped[i]);
      }
    }
    result.add(mapped.first);
    result.add(mapped.first);
    return result;
  }

  /// Subdivides straight edges and duplicates vertices at corners so that
  /// quadratic-Bezier stroke smoothing renders crisp corners and straight
  /// edges, while allowing the eraser to hit anywhere along each edge.
  static List<Offset> _samplePolyline(
    List<Offset> vertices, {
    required bool closed,
  }) {
    if (vertices.length < 2) return vertices;
    final seq = closed ? [...vertices, vertices.first] : vertices;
    final result = <Offset>[seq.first];
    if (closed) {
      result.add(seq.first);
    }

    for (int i = 0; i < seq.length - 1; i++) {
      final a = seq[i];
      final b = seq[i + 1];
      final dist = (b - a).distance;
      final steps = math.max(2, (dist / 10.0).ceil());
      for (int s = 1; s < steps; s++) {
        result.add(Offset.lerp(a, b, s / steps)!);
      }
      result.add(b);
      if (closed || i < seq.length - 2) {
        result.add(b);
      }
    }
    return result;
  }
}

class _StarMatch {
  final double score;
  final double limit;
  final List<Offset> outlineVertices;

  const _StarMatch({
    required this.score,
    required this.limit,
    required this.outlineVertices,
  });
}
