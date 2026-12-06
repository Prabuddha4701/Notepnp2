import 'package:flutter/material.dart';

class Stroke {
  final List<Offset> points;
  final List<int> timestamps;
  final Color color;
  final double strokeWidth;
  final bool isHighlighter;

  Stroke({
    required this.points,
    this.timestamps = const [],
    required this.color,
    required this.strokeWidth,
    this.isHighlighter = false,
  });
}
