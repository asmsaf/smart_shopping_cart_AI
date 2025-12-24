import 'package:flutter/material.dart';
import 'dart:math' as math;

class StoreLayoutWidget extends StatelessWidget {
  final double storeWidth;
  final double storeHeight;
  final List<Map<String, dynamic>> obstacles;
  final Map<String, dynamic>? currentCartPosition;

  const StoreLayoutWidget({
    Key? key,
    required this.storeWidth,
    required this.storeHeight,
    required this.obstacles,
    this.currentCartPosition,
  }) : super(key: key);

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // ✅ Use FULL available space
        final canvasWidth = constraints.maxWidth;
        final canvasHeight = constraints.maxHeight;

        // ✅ Calculate scale to fit store (with small padding)
        final scaleX = (canvasWidth - 40) / storeWidth;
        final scaleY = (canvasHeight - 40) / storeHeight;
        final scale = math.min<double>(scaleX, scaleY);

        // ✅ Center the layout
        final scaledWidth = storeWidth * scale;
        final scaledHeight = storeHeight * scale;
        final offsetX = (canvasWidth - scaledWidth) / 2;
        final offsetY = (canvasHeight - scaledHeight) / 2;

        return Container(
          width: double.infinity, // ✅ FULL WIDTH
          height: double.infinity, // ✅ FULL HEIGHT
          color: Colors.grey.shade100,
          child: Stack(
            children: [
              // Grid and store outline
              CustomPaint(
                size: Size(canvasWidth, canvasHeight),
                painter: StoreLayoutPainter(
                  storeWidth: storeWidth,
                  storeHeight: storeHeight,
                  scale: scale,
                  offsetX: offsetX,
                  offsetY: offsetY,
                ),
              ),

              // Obstacles (shelves)
              ...obstacles.map((obstacle) {
                final startX = _toDouble(obstacle['startX']);
                final startY = _toDouble(obstacle['startY']);
                final width = _toDouble(obstacle['width']);
                final height = _toDouble(obstacle['height']);
                final name = obstacle['name'] as String?;

                return Positioned(
                  left: offsetX + (startX * scale),
                  top: offsetY + (startY * scale),
                  child: Container(
                    width: width * scale,
                    height: height * scale,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade600,
                      border: Border.all(color: Colors.grey.shade800, width: 2),
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.3),
                          blurRadius: 4,
                          offset: const Offset(2, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.shelves,
                            color: Colors.white,
                            size: math.min<double>(width * scale, height * scale) * 0.3,
                          ),
                          if ((name?.isNotEmpty ?? false) &&
                              width * scale > 50 &&
                              height * scale > 50)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: Text(
                                name!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),

              // Current cart position (blue circle with glow)
              if (currentCartPosition != null)
                () {
                  final posX = _toDouble(currentCartPosition!['positionX']);
                  final posY = _toDouble(currentCartPosition!['positionY']);
                  const cartRadius = 16.0;

                  return Positioned(
                    left: offsetX + (posX * scale) - cartRadius,
                    top: offsetY + (posY * scale) - cartRadius,
                    child: Container(
                      width: cartRadius * 2,
                      height: cartRadius * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.blue.shade700,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.blue.withOpacity(0.6),
                            blurRadius: 16,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.shopping_cart,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  );
                }(),

              // Legend (top-left)
              Positioned(
                left: 20,
                top: 20,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.95),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue.shade300),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Legend',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: Colors.grey.shade600,
                              border: Border.all(color: Colors.grey.shade800),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text('Shelves', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.blue.shade700,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Your Cart',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class StoreLayoutPainter extends CustomPainter {
  final double storeWidth;
  final double storeHeight;
  final double scale;
  final double offsetX;
  final double offsetY;

  StoreLayoutPainter({
    required this.storeWidth,
    required this.storeHeight,
    required this.scale,
    required this.offsetX,
    required this.offsetY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.blue.shade800
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    final gridPaint = Paint()
      ..color = Colors.grey.shade300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final scaledWidth = storeWidth * scale;
    final scaledHeight = storeHeight * scale;

    // Draw grid (1m intervals)
    for (double i = 0; i <= storeWidth; i++) {
      canvas.drawLine(
        Offset(offsetX + i * scale, offsetY),
        Offset(offsetX + i * scale, offsetY + scaledHeight),
        gridPaint,
      );
    }
    for (double i = 0; i <= storeHeight; i++) {
      canvas.drawLine(
        Offset(offsetX, offsetY + i * scale),
        Offset(offsetX + scaledWidth, offsetY + i * scale),
        gridPaint,
      );
    }

    // Draw store outline
    canvas.drawRect(
      Rect.fromLTWH(offsetX, offsetY, scaledWidth, scaledHeight),
      paint,
    );

    // Draw measurements
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    // Width label
    textPainter.text = TextSpan(
      text: '${storeWidth.toStringAsFixed(1)}m',
      style: TextStyle(
        color: Colors.blue.shade800,
        fontSize: 14,
        fontWeight: FontWeight.bold,
      ),
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(offsetX + scaledWidth / 2 - textPainter.width / 2, offsetY - 20),
    );

    // Height label
    textPainter.text = TextSpan(
      text: '${storeHeight.toStringAsFixed(1)}m',
      style: TextStyle(
        color: Colors.blue.shade800,
        fontSize: 14,
        fontWeight: FontWeight.bold,
      ),
    );
    textPainter.layout();
    canvas.save();
    canvas.translate(offsetX - 25, offsetY + scaledHeight / 2);
    canvas.rotate(-math.pi / 2);
    textPainter.paint(canvas, Offset(-textPainter.width / 2, 0));
    canvas.restore();
  }

  @override
  bool shouldRepaint(StoreLayoutPainter oldDelegate) => true;
}