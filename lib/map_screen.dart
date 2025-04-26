import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'package:smart_shopping_cart/logging_service.dart';

class CartPosition {
  final String cartId;
  final double x;
  final double y;

  CartPosition({
    required this.cartId,
    required this.x,
    required this.y,
  });
}

class MapScreen extends StatefulWidget {
  const MapScreen({Key? key}) : super(key: key);

  @override
  _MapScreenState createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
   final LoggingService log = LoggingService();
 ui.Image? _floorPlanImage;
  bool _isLoading = true;
  
  // Store dimensions
  static const double storeWidthMeters = 20.0;
  static const double storeHeightMeters = 10.0;
  static const double imageWidthPixels = 2000.0;
  static const double imageHeightPixels = 1000.0;
  
  // Data from API
  Map<String, Offset> beaconPositions = {};
  Map<String, CartPosition> cartPositions = {};
  Map<String, String> nearestBeacons = {};
  Map<String, double> cartDistances = {};
  
  // Animation
  late AnimationController _animationController;
  Map<String, Animation<Offset>> _cartAnimations = {};
  Map<String, CartPosition> _previousCartPositions = {};
  
  // API polling
  Timer? _pollingTimer;
  bool _isTrackingActive = false;
  TransformationController _transformationController = TransformationController();
  double _currentViewerScale = 1;
  bool _autoRefreshEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadFloorPlan();
    _initializeAnimation();
    _startPolling();
  }

  void _initializeAnimation() {
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
  }

  Future<void> _loadFloorPlan() async {
    try {
      final appDir = Directory.current.path;
      final floorPlanPath = '$appDir/drovver/images/floor_plan.png';
      final file = File(floorPlanPath);
      
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final image = await decodeImageFromList(bytes);
        setState(() {
          _floorPlanImage = image;
          _isLoading = false;
        });
      } else {
        _createTestImage();
      }
    } catch (e) {
      log.log('Error loading floor plan: $e');
      _createTestImage();
    }
  }

  void _createTestImage() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, imageWidthPixels, imageHeightPixels),
      Paint()..color = Colors.grey[300]!, 
    );
    
    // Draw grid lines
    final gridPaint = Paint()
      ..color = Colors.grey[400]!
      ..strokeWidth = 1.0;
    
    for (int i = 0; i < storeWidthMeters; i++) {
      final x = i * (imageWidthPixels / storeWidthMeters);
      canvas.drawLine(Offset(x, 0), Offset(x, imageHeightPixels), gridPaint);
    }
    
    for (int i = 0; i < storeHeightMeters; i++) {
      final y = i * (imageHeightPixels / storeHeightMeters);
      canvas.drawLine(Offset(0, y), Offset(imageWidthPixels, y), gridPaint);
    }
    
    final picture = recorder.endRecording();
    picture.toImage(imageWidthPixels.toInt(), imageHeightPixels.toInt())
      .then((image) {
        setState(() {
          _floorPlanImage = image;
          _isLoading = false;
        });
      });
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _fetchBeaconData();
    });
    _fetchBeaconData(); // Initial fetch
  }

  Future<void> _fetchBeaconData() async {
    try {
      final response = await http.get(Uri.parse('http://localhost:8001/beacons'))
          .timeout(const Duration(seconds: 5));
      
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _processApiData(data);
        setState(() {
          _isTrackingActive = true;
        });
      }
    } catch (e) {
      log.log('Error fetching beacon data: $e');
      setState(() {
        _isTrackingActive = false;
      });
    }
  }

  void _processApiData(Map<String, dynamic> data) {
    // Update beacon positions from API response
    final List<dynamic> beacons = data['beacons'] ?? [];
    for (final beacon in beacons) {
      if (beacon['id'] != null) {
        beaconPositions[beacon['id']] = Offset(
          beacon['x']?.toDouble() ?? 0,  // Use x position from API
          beacon['y']?.toDouble() ?? 0   // Use y position from API
        );
      }
    }
    
    // Update cart positions
    final Map<String, CartPosition> newPositions = {};
    final List<dynamic> carts = data['carts'] ?? [];
    
    for (final cart in carts) {
      final cartId = cart['id'] ?? cart['mac'];
      if (cartId != null) {
        newPositions[cartId] = CartPosition(
          cartId: cartId,
          x: cart['x']?.toDouble() ?? 0,
          y: cart['y']?.toDouble() ?? 0
        );
        
        // Store nearest beacon info
        nearestBeacons[cartId] = cart['nearest_beacon'] ?? 'unknown';
        cartDistances[cartId] = cart['distance']?.toDouble() ?? 0;
      }
    }
    
    _updateCartAnimations(newPositions);
  }

  void _updateCartAnimations(Map<String, CartPosition> newPositions) {
    newPositions.forEach((cartId, currentPosition) {
      // Clamp position within store bounds
      final x = currentPosition.x.clamp(0.0, storeWidthMeters);
      final y = currentPosition.y.clamp(0.0, storeHeightMeters);
      
      if (_previousCartPositions.containsKey(cartId)) {
        final previousPosition = _previousCartPositions[cartId]!;
        _cartAnimations[cartId] = Tween<Offset>(
          begin: Offset(previousPosition.x, previousPosition.y),
          end: Offset(x, y),
        ).animate(CurvedAnimation(
          parent: _animationController,
          curve: Curves.easeInOut,
        ));
      } else {
        _cartAnimations[cartId] = AlwaysStoppedAnimation(Offset(x, y));
      }
    });
    
    // Remove old carts
    _cartAnimations.removeWhere((cartId, _) => !newPositions.containsKey(cartId));
    _previousCartPositions = Map.from(newPositions);
    
    // Trigger animation
    _animationController
      ..reset()
      ..forward();
  }

  Offset _convertToImageCoordinates(double xMeters, double yMeters) {
    final scaleFactor = imageWidthPixels / storeWidthMeters;
    return Offset(
      xMeters * scaleFactor,
      yMeters * scaleFactor,
    );
  }

  void _updateCurrentScale() {
    final matrix = _transformationController.value;
    final scale = matrix.getMaxScaleOnAxis();
    setState(() {
      _currentViewerScale = scale;
    });
  }

  void _manualRefresh() {
    _fetchBeaconData();
  }

  void _toggleAutoRefresh() {
    setState(() {
      _autoRefreshEnabled = !_autoRefreshEnabled;
      if (_autoRefreshEnabled) {
        _startPolling();
      } else {
        _pollingTimer?.cancel();
      }
    });
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _animationController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Store Map (20m × 10m)'),
        actions: [
          IconButton(
            icon: Icon(_autoRefreshEnabled ? Icons.timer : Icons.timer_off),
            tooltip: _autoRefreshEnabled ? 'Disable Auto-refresh' : 'Enable Auto-refresh',
            onPressed: _toggleAutoRefresh,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Manual Refresh',
            onPressed: _manualRefresh,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                Column(
                  children: [
                    Expanded(
                      child: InteractiveViewer(
                        boundaryMargin: const EdgeInsets.all(200),
                        minScale: 0.1,
                        maxScale: 4.0,
                        transformationController: _transformationController,
                        onInteractionUpdate: (_) => _updateCurrentScale(),
                        child: Container(
                          width: imageWidthPixels,
                          height: imageHeightPixels,
                          color: Colors.grey[200],
                          child: Stack(
                            children: [
                              if (_floorPlanImage != null)
                                SizedBox(
                                  width: imageWidthPixels,
                                  height: imageHeightPixels,
                                  child: CustomPaint(
                                    painter: FloorPlanPainter(_floorPlanImage!),
                                  ),
                                ),
                              
                              // Beacon markers
                              for (final beacon in beaconPositions.entries)
                                Positioned(
                                  left: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dx - 25,
                                  top: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dy - 25,
                                  child: Transform.scale(
                                    scale: 1 / _currentViewerScale,
                                    child: Tooltip(
                                      message: 'Beacon ${beacon.key}',
                                      child: Container(
                                        width: 50,
                                        height: 50,
                                        decoration: BoxDecoration(
                                          color: Colors.green.withOpacity(0.8),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 2),
                                        ),
                                        child: Center(
                                          child: Text(
                                            'B${beacon.key.substring(beacon.key.length - 4)}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              // Animated cart markers
                              for (final entry in _cartAnimations.entries)
                                AnimatedBuilder(
                                  animation: entry.value,
                                  builder: (context, child) {
                                    final position = entry.value.value;
                                    final cartId = entry.key;
                                    final distance = cartDistances[cartId]?.toStringAsFixed(2) ?? '?';
                                    final nearestBeacon = nearestBeacons[cartId] ?? '?';

                                    return Positioned(
                                      left: _convertToImageCoordinates(position.dx, position.dy).dx - 20,
                                      top: _convertToImageCoordinates(position.dx, position.dy).dy - 20,
                                      child: Transform.scale(
                                        scale: 1 / _currentViewerScale,
                                        child: Tooltip(
                                          message: 'Cart $cartId\nDistance: $distance m\nNearest Beacon: $nearestBeacon',
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: Colors.blue.withOpacity(0.8),
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 2),
                                            ),
                                            child: const Center(
                                              child: Icon(Icons.shopping_cart, color: Colors.white, size: 16),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),

                              // Lines to nearest beacons
                              for (final entry in _cartAnimations.entries)
                                AnimatedBuilder(
                                  animation: entry.value,
                                  builder: (context, child) {
                                    final cartPos = entry.value.value;
                                    final cartId = entry.key;
                                    final nearestBeaconId = nearestBeacons[cartId];
                                    
                                    if (nearestBeaconId == null || !beaconPositions.containsKey(nearestBeaconId)) {
                                      return Container();
                                    }

                                    final beaconPos = beaconPositions[nearestBeaconId]!;
                                    final cartPxPos = _convertToImageCoordinates(cartPos.dx, cartPos.dy);
                                    final beaconPxPos = _convertToImageCoordinates(beaconPos.dx, beaconPos.dy);

                                    return CustomPaint(
                                      size: Size(imageWidthPixels, imageHeightPixels),
                                      painter: LinePainter(
                                        startPoint: cartPxPos,
                                        endPoint: beaconPxPos,
                                        distance: cartDistances[cartId] ?? 0,
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(8),
                      color: Colors.grey[200],
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _buildLegendItem(Icons.shopping_cart, Colors.blue, 'Carts (${_cartAnimations.length})'),
                              _buildLegendItem(Icons.circle, Colors.green, 'Beacons (${beaconPositions.length})'),
                              _buildLegendItem(Icons.linear_scale, Colors.red, 'Distance to nearest'),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (_cartAnimations.isNotEmpty)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Tracking: ${_isTrackingActive ? 'Active' : 'Inactive'}',
                                  style: TextStyle(
                                    color: _isTrackingActive ? Colors.green : Colors.red,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!_isTrackingActive)
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      color: Colors.red.withOpacity(0.8),
                      child: const Text(
                        'Tracking Inactive - Attempting to reconnect...',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildLegendItem(IconData icon, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 4),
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

class LinePainter extends CustomPainter {
  final Offset startPoint;
  final Offset endPoint;
  final double distance;

  LinePainter({
    required this.startPoint,
    required this.endPoint,
    required this.distance,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.red.withOpacity(0.7)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(startPoint, endPoint, paint);

    final textSpan = TextSpan(
      text: '${distance.toStringAsFixed(2)}m',
      style: TextStyle(
        color: Colors.black,
        fontSize: 14,
        fontWeight: FontWeight.bold,
        backgroundColor: Colors.white.withOpacity(0.7),
      ),
    );

    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
    );

    textPainter.layout();

    final midPoint = Offset(
      (startPoint.dx + endPoint.dx) / 2,
      (startPoint.dy + endPoint.dy) / 2,
    );

    textPainter.paint(canvas, midPoint - Offset(textPainter.width / 2, textPainter.height / 2));
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => true;
}