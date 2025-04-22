import 'package:flutter/material.dart';
import 'bluetooth_service.dart';
import 'logging_service.dart';
import 'dart:ui' as ui;
import 'dart:io';
import 'dart:async';

class MapScreen extends StatefulWidget {
  final BluetoothService bluetoothService;

  const MapScreen({required this.bluetoothService, Key? key}) : super(key: key);

  @override
  _MapScreenState createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late LoggingService log;
  ui.Image? _floorPlanImage;
  bool _isLoading = true;
  Timer? _refreshTimer;
  double _mapScale = 0.65;
  late TransformationController _transformationController;
  // Store dimensions in meters (20m width x 10m height)
  static const double storeWidthMeters = 20.0;
  static const double storeHeightMeters = 10.0;
  
  // Map image dimensions in pixels (2000px width x 1000px height)
  static const double imageWidthPixels = 2000.0;
  static const double imageHeightPixels = 1000.0;

  @override
  void initState() {
    super.initState();
    log = LoggingService();
    _loadFloorPlan();
    widget.bluetoothService.startCartTracking();
     // Initialize the transformation controller
    _transformationController = TransformationController();
    //_setInitialScale(1); // Set the initial scale here
  }

  @override
  void dispose() {
    widget.bluetoothService.stopCartTracking();
    _transformationController.dispose(); // Dispose the controller
    super.dispose();
  }
 void _setInitialScale(double scale) {
    final matrix = Matrix4.identity()
      ..scale(scale, scale); // Apply the desired scale
    _transformationController.value = matrix;
  }
  Future<void> _loadFloorPlan() async {
    try {
      final appDir = Directory.current.path;
      final String floorPlanPath = '$appDir/drovver/images/floor_plan.png';
      final file = File(floorPlanPath);
      
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frameInfo = await codec.getNextFrame();
        
        setState(() {
          _floorPlanImage = frameInfo.image;
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

 
Offset _convertToImageCoordinates(double xMeters, double yMeters) {
  // Scale factor: 100 pixels per meter, adjusted for current map scale
  final double scaleFactor = 100.0 * _mapScale;
  // Convert meters to pixels
  final xPx = xMeters * scaleFactor;
  final yPx = yMeters * scaleFactor;
  return Offset(xPx, yPx);
}

void _debugPositions() {
  final screenSize = MediaQuery.of(context).size;
  final carts = widget.bluetoothService.getCartPositions();
  final beacons = widget.bluetoothService.beaconPositions;
  
  print('===== DEBUGGING POSITIONS =====');
  print('Screen dimensions: ${screenSize.width} x ${screenSize.height}');
  print('Map image dimensions: $imageWidthPixels x $imageHeightPixels');
  print('InteractiveViewer scale: $_mapScale');
  
  beacons.forEach((id, pos) {
    final pxPos = _convertToImageCoordinates(pos.dx, pos.dy);
    print('BEACON $id: Raw position (${pos.dx}m, ${pos.dy}m) → '
         'Pixel position (${pxPos.dx}px, ${pxPos.dy}px)');
  });
  
  carts.values.forEach((cart) {
    final pxPos = _convertToImageCoordinates(cart.x, cart.y);
    print('CART ${cart.cartId}: Raw position (${cart.x}m, ${cart.y}m) → '
         'Pixel position (${pxPos.dx}px, ${pxPos.dy}px)');
  });
}
  @override
 @override
Widget build(BuildContext context) {
  final carts = widget.bluetoothService.getCartPositions();
  final beacons = widget.bluetoothService.beaconPositions;
  
  // Call our debug function
  _debugPositions();

  return Scaffold(
    appBar: AppBar(
      title: Text('Store Map (20m × 10m)'),
      actions: [
        IconButton(
          icon: Icon(Icons.refresh),
          onPressed: () => setState(() {}),
        ),
        // Add this to debug beacon positions
        IconButton(
          icon: Icon(Icons.bug_report),
          onPressed: () {
            // Print in-depth beacon information
            beacons.forEach((id, pos) {
              print('BEACON CONFIG: $id = (${pos.dx}, ${pos.dy})');
            });
          },
        ),
      ],
    ),
    body: _isLoading 
      ? Center(child: CircularProgressIndicator())
      : Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                boundaryMargin: EdgeInsets.all(200),
                minScale: 0.1,
                maxScale: 1.0,
                transformationController: _transformationController, // Use the controller here
                  onInteractionUpdate: (details) {
                    setState(() {
                      _mapScale = details.scale;
                    });
                  }, // Start more zoomed out
                child: Container(
                    width: imageWidthPixels,
                    height: imageHeightPixels,
                    color: Colors.grey[200],
                    child: Stack(
                      children: [
                        // Floor plan background
                        if (_floorPlanImage != null)
                          SizedBox(
                            width: imageWidthPixels,
                            height: imageHeightPixels,
                            child: CustomPaint(
                              painter: FloorPlanPainter(_floorPlanImage!),
                              size: Size(imageWidthPixels, imageHeightPixels),
                            ),
                          )
                        else
                          Center(child: Text('No floor plan available')),
                        // Draw gridlines
                        /*CustomPaint(
                          painter: GridPainter(scale: _mapScale),
                          size: Size(imageWidthPixels, imageHeightPixels),
                        ),*/

                      // Beacon markers - Make them larger and more visible
                      for (final beacon in beacons.entries)
                        Positioned(
                          left: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dx - 5,
                          top: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dy - 5,
                          child: Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              color: Colors.green.withOpacity(0.8),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 5,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'B',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    '${beacon.key.substring(beacon.key.length - 4)}',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Cart markers
                      for (final cart in carts.values)
                        Positioned(
                          left: _convertToImageCoordinates(cart.x, cart.y).dx - 20,
                          top: _convertToImageCoordinates(cart.x, cart.y).dy - 20,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.blue.withOpacity(0.8),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 5,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.shopping_cart, color: Colors.white, size: 16),
                                  Text(
                                    'C${cart.cartId.substring(cart.cartId.length - 4)}',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Position legend and controls
            Container(
              padding: EdgeInsets.all(8),
              color: Colors.grey[200],
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _legendItem(Icons.shopping_cart, Colors.blue, 'Carts (${carts.length})'),
                      _legendItem(Icons.circle, Colors.green, 'Beacons (${beacons.length})'),
                      if (carts.isNotEmpty)
                        Text(
                          'Cart: (${carts.values.first.x.toStringAsFixed(1)}m, ${carts.values.first.y.toStringAsFixed(1)}m)',
                          style: TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                  SizedBox(height: 8),
                  // Add debugging information about beacons
                  Text("Beacons loaded: ${beacons.length}"),
                  beacons.isNotEmpty 
                      ? Text("First beacon: ${beacons.entries.first.key} at (${beacons.entries.first.value.dx}m, ${beacons.entries.first.value.dy}m)")
                      : Text("No beacons found in configuration"),
                ],
              ),
            ),
          ],
        ),
  );
}

  Widget _legendItem(IconData icon, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 16),
        SizedBox(width: 4),
        Text(label),
      ],
    );
  }
}

class FloorPlanPainter extends CustomPainter {
  final ui.Image image;
  
  FloorPlanPainter(this.image);
  
  @override
  void paint(Canvas canvas, Size size) {
    paintImage(
      canvas: canvas,
      rect: Rect.fromLTWH(0, 0, size.width, size.height),
      image: image,
      fit: BoxFit.fill,
    );
  }
  
  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
// Add this class for a grid to help with positioning
class GridPainter extends CustomPainter {
  final double scale;

  GridPainter({this.scale = 1.0});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..strokeWidth = 1;

    // Draw grid lines every 1 meter (adjusted for scale)
    for (int i = 0; i <= 20; i++) {
      // Vertical lines
      canvas.drawLine(
        Offset(i * 100.0 * scale, 0),
        Offset(i * 100.0 * scale, size.height * scale),
        paint,
      );

      // Add labels for vertical lines
      if (i % 5 == 0) {
        TextPainter textPainter = TextPainter(
          text: TextSpan(
            text: '${i}m',
            style: TextStyle(color: Colors.black54, fontSize: 14 * scale),
          ),
          textDirection: TextDirection.ltr,
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(i * 100.0 * scale, 10 * scale));
      }
    }

    for (int i = 0; i <= 10; i++) {
      // Horizontal lines
      canvas.drawLine(
        Offset(0, i * 100.0 * scale),
        Offset(size.width * scale, i * 100.0 * scale),
        paint,
      );

      // Add labels for horizontal lines
      if (i % 5 == 0) {
        TextPainter textPainter = TextPainter(
          text: TextSpan(
            text: '${i}m',
            style: TextStyle(color: Colors.black54, fontSize: 14 * scale),
          ),
          textDirection: TextDirection.ltr,
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(10 * scale, i * 100.0 * scale));
      }
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => true;
}