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

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  late LoggingService log;
  ui.Image? _floorPlanImage;
  bool _isLoading = true;
  late TransformationController _transformationController;

  // Animation controllers
  late AnimationController _cartAnimationController;
  Map<String, Animation<Offset>> _cartAnimations = {};
  Map<String, CartPosition> _previousCartPositions = {};

  // Store dimensions
  static const double storeWidthMeters = 20.0;
  static const double storeHeightMeters = 10.0;
  static const double imageWidthPixels = 2000.0;
  static const double imageHeightPixels = 1000.0;

  // Scale factors
  double _baseScale = 0.65;
  double _currentViewerScale = 1.0;

  // Stream subscription
  StreamSubscription<Map<String, CartPosition>>? _positionSubscription;
  Map<String, double> _cartToBeaconDistances = {};
  Map<String, String> _nearestBeacons = {};
  Timer? _refreshTimer;
  DateTime? _lastUpdatedTime;
  bool _autoRefreshEnabled = true;

  @override
  void initState() {
    super.initState();
    log = LoggingService();
    _loadFloorPlan();

    // Initialize animation controller
    _cartAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    // Ensure bluetooth service is actively tracking
    widget.bluetoothService.startCartTracking();

    // Listen for position updates
    _positionSubscription = widget.bluetoothService.positionUpdates.listen(
      (positions) {
        if (mounted) {
          setState(() {
            _updateCartAnimations(positions);
            _lastUpdatedTime = DateTime.now();
            log.log('Received position update: $positions', level: LogLevel.debug);
          });
        }
      },
      onError: (error) {
        log.log('Position update error: $error', level: LogLevel.error);
      },
    );

    _transformationController = TransformationController();
    _transformationController.addListener(_updateCurrentScale);

    // Start auto-refresh timer
    _startAutoRefresh();
  }

  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    if (_autoRefreshEnabled) {
      _refreshTimer = Timer.periodic(Duration(seconds: 1), (timer) {
        if (mounted) {
          final now = DateTime.now();
          final lastUpdate = _lastUpdatedTime;

          if (lastUpdate == null || now.difference(lastUpdate).inSeconds > 10) {
            widget.bluetoothService.stopCartTracking();
            Future.delayed(Duration(milliseconds: 500), () {
              widget.bluetoothService.startCartTracking();
              log.log('Auto-restarted cart tracking', level: LogLevel.info);
            });
          }

          setState(() {});
        }
      });
    }
  }

  void _updateCartAnimations(Map<String, CartPosition> currentPositions) {
    Map<String, CartPosition> newPositions = {};

    currentPositions.forEach((cartId, currentPosition) {
      // Compute nearest beacon and distance
      var nearestBeaconInfo = widget.bluetoothService.getNearestBeacon(cartId);
      _nearestBeacons[cartId] = nearestBeaconInfo['beaconId'] ?? 'unknown';
      _cartToBeaconDistances[cartId] = nearestBeaconInfo['distance'] ?? double.infinity;

      // Validate position
      double x = currentPosition.x.clamp(0.0, storeWidthMeters);
      double y = currentPosition.y.clamp(0.0, storeHeightMeters);
      newPositions[cartId] = CartPosition(cartId: cartId, x: x, y: y);

      // Set up animation
      if (_previousCartPositions.containsKey(cartId)) {
        final previousPosition = _previousCartPositions[cartId]!;
        final tween = Tween<Offset>(
          begin: Offset(
              previousPosition.x.clamp(0.0, storeWidthMeters), previousPosition.y.clamp(0.0, storeHeightMeters)),
          end: Offset(x, y),
        );

        _cartAnimations[cartId] = tween.animate(
          CurvedAnimation(
            parent: _cartAnimationController,
            curve: Curves.easeInOut,
          ),
        );
      } else {
        _cartAnimations[cartId] = AlwaysStoppedAnimation(Offset(x, y));
      }
    });

    // Update previous positions
    _previousCartPositions = Map.from(newPositions);

    // Trigger animation
    _cartAnimationController
      ..reset()
      ..forward();
  }

  void _updateCurrentScale() {
    final matrix = _transformationController.value;
    final scale = matrix.getMaxScaleOnAxis();
    setState(() {
      _currentViewerScale = scale;
    });
  }

  void _manualRefresh() {
    widget.bluetoothService.stopCartTracking();
    Future.delayed(Duration(milliseconds: 500), () {
      widget.bluetoothService.startCartTracking();
      log.log('Manually restarted cart tracking', level: LogLevel.info);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _positionSubscription?.cancel();
    widget.bluetoothService.stopCartTracking();
    _transformationController.dispose();
    _cartAnimationController.dispose();
    super.dispose();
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
        log.log('Floor plan not found at $floorPlanPath', level: LogLevel.error);
        setState(() => _isLoading = false);
      }
    } catch (e) {
      log.log('Error loading floor plan: $e', level: LogLevel.error);
      setState(() => _isLoading = false);
    }
  }

  Offset _convertToImageCoordinates(double xMeters, double yMeters) {
    final double scaleFactor = imageWidthPixels / storeWidthMeters * _baseScale;
    final xPx = xMeters * scaleFactor;
    final yPx = yMeters * scaleFactor;
    return Offset(xPx, yPx);
  }

  @override
  Widget build(BuildContext context) {
    final beacons = widget.bluetoothService.beaconPositions;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Store Map (20m × 10m)'),
        actions: [
          IconButton(
            icon: Icon(_autoRefreshEnabled ? Icons.timer : Icons.timer_off),
            tooltip: _autoRefreshEnabled ? 'Disable Auto-refresh' : 'Enable Auto-refresh',
            onPressed: () {
              setState(() {
                _autoRefreshEnabled = !_autoRefreshEnabled;
                if (_autoRefreshEnabled) {
                  _startAutoRefresh();
                } else {
                  _refreshTimer?.cancel();
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Manual Refresh',
            onPressed: _manualRefresh,
          ),
          IconButton(
            icon: const Icon(Icons.bug_report),
            onPressed: _debugPositions,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: InteractiveViewer(
                    boundaryMargin: const EdgeInsets.all(200),
                    minScale: 0.1,
                    maxScale: 4.0,
                    transformationController: _transformationController,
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
                                size: Size(imageWidthPixels, imageHeightPixels),
                              ),
                            )
                          else
                            const Center(child: Text('No floor plan available')),

                          // Beacon markers
                          for (final beacon in beacons.entries)
                            Positioned(
                              left: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dx - 25,
                              top: _convertToImageCoordinates(beacon.value.dx, beacon.value.dy).dy - 25,
                              child: Transform.scale(
                                scale: 1 / _currentViewerScale,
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
                                        const Text(
                                          'B',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          '${beacon.key.substring(beacon.key.length - 4)}',
                                          style: const TextStyle(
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
                            ),

                          // Animated cart markers
                          for (final entry in _cartAnimations.entries)
                            AnimatedBuilder(
                              animation: entry.value,
                              builder: (context, child) {
                                final position = entry.value.value;
                                final String cartId = entry.key;
                                final double? distance = _cartToBeaconDistances[cartId];
                                final String? nearestBeaconId = _nearestBeacons[cartId];
                                final String distanceStr = distance != null ? distance.toStringAsFixed(2) : "?";
                                final String beaconIdShort = nearestBeaconId != null &&
                                        nearestBeaconId.length > 4
                                    ? nearestBeaconId.substring(nearestBeaconId.length - 4)
                                    : "?";

                                return Positioned(
                                  left: _convertToImageCoordinates(position.dx, position.dy).dx - 20,
                                  top: _convertToImageCoordinates(position.dx, position.dy).dy - 20,
                                  child: Transform.scale(
                                    scale: 1 / _currentViewerScale,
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
                                            const Icon(Icons.shopping_cart, color: Colors.white, size: 16),
                                            Text(
                                              'C${cartId.substring(cartId.length - 4)}',
                                              style: const TextStyle(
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
                                );
                              },
                            ),

                          // Lines to nearest beacons
                          for (final entry in _cartAnimations.entries)
                            AnimatedBuilder(
                              animation: entry.value,
                              builder: (context, child) {
                                final cartPos = entry.value.value;
                                final String cartId = entry.key;
                                final nearestBeaconId = _nearestBeacons[cartId];
                                if (nearestBeaconId == null ||
                                    !widget.bluetoothService.beaconPositions.containsKey(nearestBeaconId)) {
                                  return Container();
                                }

                                final beaconPos = widget.bluetoothService.beaconPositions[nearestBeaconId]!;
                                final cartPxPos = _convertToImageCoordinates(cartPos.dx, cartPos.dy);
                                final beaconPxPos = _convertToImageCoordinates(beaconPos.dx, beaconPos.dy);

                                return CustomPaint(
                                  size: Size(imageWidthPixels, imageHeightPixels),
                                  painter: LinePainter(
                                    startPoint: cartPxPos,
                                    endPoint: beaconPxPos,
                                    distance: _cartToBeaconDistances[cartId] ?? 0,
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
                          _legendItem(Icons.shopping_cart, Colors.blue, 'Carts (${_cartAnimations.length})'),
                          _legendItem(Icons.circle, Colors.green, 'Beacons (${beacons.length})'),
                          _legendItem(Icons.linear_scale, Colors.red, 'Distance to nearest'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_cartAnimations.isNotEmpty && _cartAnimations.keys.first != null)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Cart: (${_cartAnimations.values.first.value.dx.toStringAsFixed(1)}m, '
                              '${_cartAnimations.values.first.value.dy.toStringAsFixed(1)}m) | ',
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              'Nearest B: ${_nearestBeacons[_cartAnimations.keys.first]?.substring(_nearestBeacons[_cartAnimations.keys.first]!.length - 4) ?? "?"} | ',
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              'Distance: ${_cartToBeaconDistances[_cartAnimations.keys.first]?.toStringAsFixed(2) ?? "?"}m',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      const SizedBox(height: 4),
                      Text("Current zoom: ${_currentViewerScale.toStringAsFixed(2)}x"),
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
        const SizedBox(width: 4),
        Text(label),
      ],
    );
  }

  void _debugPositions() {
    final beacons = widget.bluetoothService.beaconPositions;

    debugPrint('===== DEBUGGING POSITIONS =====');
    debugPrint('Screen dimensions: ${MediaQuery.of(context).size}');
    debugPrint('Map image dimensions: $imageWidthPixels x $imageHeightPixels');
    debugPrint('Current viewer scale: $_currentViewerScale');
    debugPrint('Base scale: $_baseScale');

    beacons.forEach((id, pos) {
      final pxPos = _convertToImageCoordinates(pos.dx, pos.dy);
      debugPrint('BEACON $id: Raw position (${pos.dx}m, ${pos.dy}m) → '
          'Pixel position (${pxPos.dx}px, ${pxPos.dy}px)');
    });

    _previousCartPositions.forEach((id, cart) {
      final pxPos = _convertToImageCoordinates(cart.x, cart.y);
      debugPrint('CART $id: Raw position (${cart.x}m, ${cart.y}m) → '
          'Pixel position (${pxPos.dx}px, ${pxPos.dy}px)');
    });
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