import 'dart:ui';

/// Represents an imported image placed on the drawing canvas.
class CanvasImage {
  final String id;
  final String filePath;
  final Offset position;
  final Size size;
  final bool inFront;

  const CanvasImage({
    required this.id,
    required this.filePath,
    required this.position,
    required this.size,
    this.inFront = false,
  });

  CanvasImage copyWith({
    Offset? position,
    Size? size,
    bool? inFront,
  }) {
    return CanvasImage(
      id: id,
      filePath: filePath,
      position: position ?? this.position,
      size: size ?? this.size,
      inFront: inFront ?? this.inFront,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'x': position.dx,
        'y': position.dy,
        'width': size.width,
        'height': size.height,
        'inFront': inFront,
      };

  factory CanvasImage.fromJson(Map<String, dynamic> json) {
    final width = (json['width'] as num?)?.toDouble() ?? 160.0;
    final height = (json['height'] as num?)?.toDouble() ?? 160.0;
    return CanvasImage(
      id: json['id']?.toString() ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      filePath: json['filePath']?.toString() ?? '',
      position: Offset(
        (json['x'] as num?)?.toDouble() ?? 0.0,
        (json['y'] as num?)?.toDouble() ?? 0.0,
      ),
      size: Size(
        width > 20 ? width : 160.0,
        height > 20 ? height : 160.0,
      ),
      inFront: json['inFront'] == true,
    );
  }
}
