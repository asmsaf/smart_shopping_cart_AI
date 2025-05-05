/*
.
.
.
.
class InvoiceList extends StatefulWidget {
  final Map<String, dynamic>? customerInfo;
  final VoidCallback? resetInactivityTimer;
  final BluetoothService bluetoothService; // Added required parameter

  const InvoiceList({
    super.key,
    this.customerInfo,
    this.resetInactivityTimer,
    required this.bluetoothService, // Make BluetoothService required
  });

  @override
  _InvoiceListState createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> with SingleTickerProviderStateMixin {
  List<List<int>> _obstaclesGrid = [];
  List<Offset> _navigationPath = [];
  bool _isLoadingPath = false;
.
.
.
.

  @override
  void initState() {
    super.initState();
    _loadObstaclesGrid();
    .
    .
    .
  }


// Add this method to load the obstacles grid
  Future<void> _loadObstaclesGrid() async {
    try {
      final grid = await loadObstaclesGrid();
      if (mounted && !_isDisposed) {
        setState(() {
          _obstaclesGrid = grid;
        });
      }
    } catch (e) {
      log.log('Error loading obstacles grid: $e', level: LogLevel.error);
    }
  }
   // Add this method for calculating navigation path
  Future<void> _calculateNavigationPath(double productX, double productY) async {
    if (_obstaclesGrid.isEmpty || cartX <= 0 || cartY <= 0) {
      log.log('Cannot calculate path: grid empty or invalid positions', level: LogLevel.warning);
      setState(() {
        _navigationPath = [];
        _isLoadingPath = false;
      });
      return;
    }
    
    setState(() {
      _isLoadingPath = true;
    });
    
    try {
      // Constants for store dimensions
      const storeWidthMeters = 200.0;
      const storeHeightMeters = 100.0;
      
      // Grid dimensions
      final gridHeight = _obstaclesGrid.length;
      final gridWidth = _obstaclesGrid[0].length;
      
      // Convert real coordinates to grid coordinates
      final gridProductX = ((productX - 15.0) / storeWidthMeters * gridWidth).floor().clamp(0, gridWidth - 1);
      final gridProductY = ((productY - 30.0) / storeHeightMeters * gridHeight).floor().clamp(0, gridHeight - 1);
      final gridCartX = ((cartX - 15.0) / storeWidthMeters * gridWidth).floor().clamp(0, gridWidth - 1);
      final gridCartY = ((cartY - 30.0) / storeHeightMeters * gridHeight).floor().clamp(0, gridHeight - 1);
      
      log.log('Calculating path from ($gridCartX,$gridCartY) to ($gridProductX,$gridProductY)', level: LogLevel.info);
      
      // Create A* pathfinder and find path
      final aStar = AStar(_obstaclesGrid);
      final path = await compute(_findPathIsolate, {
        'startX': gridCartX,
        'startY': gridCartY,
        'endX': gridProductX,
        'endY': gridProductY,
        'grid': _obstaclesGrid,
      });
      
      if (mounted && !_isDisposed) {
        // Constants for canvas dimensions (approximate from _buildMapPopup)
        const canvasWidth = 1000.0;
        const canvasHeight = 750.0;
        
        // Calculate image ratio for determining offsets
        final imageRatio = 2000.0 * 0.683 / (1000.0 * 0.768);
        final canvasRatio = canvasWidth / canvasHeight;
        
        double offsetX, offsetY;
        double destWidth, destHeight;
        
        if (canvasRatio > imageRatio) {
          // Canvas wider than image
          destHeight = canvasHeight;
          destWidth = destHeight * imageRatio;
          offsetX = (canvasWidth - destWidth) / 2;
          offsetY = 0;
        } else {
          // Canvas taller than image
          destWidth = canvasWidth;
          destHeight = destWidth / imageRatio;
          offsetX = 0;
          offsetY = (canvasHeight - destHeight) / 2;
        }
        
        // Convert path to real coordinates
        final pathPoints = convertPathToRealCoordinates(
          path,
          storeWidthMeters,
          storeHeightMeters,
          gridWidth,
          gridHeight,
          canvasWidth,
          canvasHeight,
          offsetX,
          offsetY
        );
        
        setState(() {
          _navigationPath = pathPoints;
          _isLoadingPath = false;
        });
      }
    } catch (e) {
      log.log('Error calculating navigation path: $e', level: LogLevel.error);
      if (mounted && !_isDisposed) {
        setState(() {
          _navigationPath = [];
          _isLoadingPath = false;
        });
      }
    }
  }
   // Helper function to run A* in an isolate
  static List<PathNode> _findPathIsolate(Map<String, dynamic> params) {
    final startX = params['startX'] as int;
    final startY = params['startY'] as int;
    final endX = params['endX'] as int;
    final endY = params['endY'] as int;
    final grid = params['grid'] as List<List<int>>;
    
    final aStar = AStar(grid);
    return aStar.findPath(startX, startY, endX, endY);
  }

// Safe dismissal helper method
void _dismissPopupSafely() {
  if (!mounted || _isDisposed) return;

  // Reverse the animation and remove the popup only after completion
  _popupAnimationController.reverse().then((_) {
    if (mounted && !_isDisposed) {
      setState(() {
        _showOfferPopup = false;
        _currentOfferProduct = null;
      });
      log.log('Advertisement popup dismissed', level: LogLevel.info);
    }
  }).catchError((e) {
    log.log('Animation error during dismissal: $e', level: LogLevel.error);
  });
}

  // Add this utility method to apply the moving average filter
void _applyPositionSmoothing(double x, double y) {
  bool shouldUpdate = true;

  if (_recentXValues.isNotEmpty && _recentYValues.isNotEmpty) {
    double lastX = _recentXValues.last;
    double lastY = _recentYValues.last;
    double distance = sqrt(pow(x - lastX, 2) + pow(y - lastY, 2));
    shouldUpdate = distance > _minimumMovementThreshold;
  }

  if (shouldUpdate) {
    _recentXValues.add(x);
    _recentYValues.add(y);

    if (_recentXValues.length > _filterWindow) {
      _recentXValues.removeAt(0);
    }
    if (_recentYValues.length > _filterWindow) {
      _recentYValues.removeAt(0);
    }

    double smoothedX = _recentXValues.reduce((a, b) => a + b) / _recentXValues.length;
    double smoothedY = _recentYValues.reduce((a, b) => a + b) / _recentYValues.length;

    setState(() {
      cartX = smoothedX;
      cartY = smoothedY;
      log.log('Updated cart position: cartX=$cartX, cartY=$cartY', level: LogLevel.info);
    });
  }
}
   // Fetch beacon data from API
  Future<void> _fetchBeaconData() async {
    // Set flag to prevent concurrent requests
    if (isRequesting) return;
    
    setState(() {
      isRequesting = true;
    });
    
    try {
      final response = await http.get(Uri.parse(apiUrl));
        
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // Check if there's an error message in the response
        if (data.containsKey('error') && data['error'] != null && data['error'].toString().isNotEmpty) {
          print("API returned error: ${data['error']}");
          // We still process beacons if they exist
          if (data.containsKey('beacons') && data['beacons'].isNotEmpty) {
            setState(() {
              beacons = data['beacons'];
              _calculateCartPosition();
              errorMessage = ''; // Clear error since we got data
            });
          } else {
            throw Exception(data['error']);
          }
        } else {
          setState(() {
            beacons = data['beacons'];
            _calculateCartPosition();
            errorMessage = '';
          });
        }
      } else {
        setState(() {
          errorMessage = 'Server error: ${response.statusCode}';
        });
      }
    } catch (e) {
      print("Error fetching beacon data: $e");
      setState(() {
        // Only show error if we don't have any previous data
        if (beacons.isEmpty) {
          errorMessage = 'Connection error: $e';
        } else {
          // Use previous position data but show a warning
          errorMessage = 'Update failed: $e - Using last known position';
        }
      });
    } finally {
      // Reset request flag
      setState(() {
        isRequesting = false;
      });
    }
  }
  // Calculate cart position using trilateration
  void _calculateCartPosition() {
    if (beacons.isEmpty) {
      setState(() {
        errorMessage = 'No beacons detected';
      });
      return;
    }
    
    if (beacons.length < 2) {
      // With only one beacon, use that as reference point
      final beacon = beacons[0];
      final x = beacon['position']['x'].toDouble();
      final y = beacon['position']['y'].toDouble();
      final r = beacon['distance'].toDouble();
      
      // Rough estimation - place cart at distance r from beacon
      // This is not accurate but better than nothing
      setState(() {
        cartX = x + r * 0.707; // Arbitrary direction (45 degrees)
        cartY = y + r * 0.707;
        errorMessage = 'Limited accuracy: Only one beacon detected';
      });
      return;
    }
    
    try {
      // Get the first two beacons
      final beacon1 = beacons[0];
      final beacon2 = beacons[1];
      
      // Get beacon positions and distances
      final x1 = beacon1['position']['x'].toDouble();
      final y1 = beacon1['position']['y'].toDouble();
      final r1 = beacon1['distance'].toDouble();
      
      final x2 = beacon2['position']['x'].toDouble();
      final y2 = beacon2['position']['y'].toDouble();
      final r2 = beacon2['distance'].toDouble();
      
      // If we have more beacons, use a more precise algorithm
      if (beacons.length >= 3) {
        // Use proper trilateration with 3 beacons
        final beacon3 = beacons[2];
        final x3 = beacon3['position']['x'].toDouble();
        final y3 = beacon3['position']['y'].toDouble();
        final r3 = beacon3['distance'].toDouble();
        
        try {
          // Calculate position using trilateration
          final A = 2 * (x2 - x1);
          final B = 2 * (y2 - y1);
          final C = r1 * r1 - r2 * r2 - x1 * x1 + x2 * x2 - y1 * y1 + y2 * y2;
          final D = 2 * (x3 - x2);
          final E = 2 * (y3 - y2);
          final F = r2 * r2 - r3 * r3 - x2 * x2 + x3 * x3 - y2 * y2 + y3 * y3;
          
          // Check for division by zero
          final denominator = E * A - B * D;
          if (denominator.abs() < 0.001) throw Exception('Beacon positions too aligned');
          
          // Solve the system of equations
          final x = (C * E - F * B) / denominator;
          final y = (C * D - A * F) / (B * D - A * E);
          
          // Check if result is reasonable (within bounds)
          if (x.isFinite && y.isFinite && 
              x >= 0 && x <= 25 &&  // Assuming map is 25x15 meters
              y >= 0 && y <= 15) {
                _applyPositionSmoothing(x, y);
            setState(() {
              cartX = x;
              cartY = y;
              errorMessage = '';
            });
          } else {
            throw Exception('Calculated position out of bounds');
          }
        } catch (e) {
          print("Trilateration failed: $e, falling back to weighted average");
          // Fall back to weighted average
          _calculateWeightedAverage();
        }
      } else {
        _calculateWeightedAverage();
      }
    } catch (e) {
      setState(() {
        errorMessage = 'Position calculation error: $e';
      });
    }
  }

  void _calculateWeightedAverage() {
    // Simple weighted average approach
    double sumX = 0;
    double sumY = 0;
    double sumWeights = 0;
    
    for (var beacon in beacons) {
      final x = beacon['position']['x'].toDouble();
      final y = beacon['position']['y'].toDouble();
      final r = beacon['distance'].toDouble();
      
      // Weight is inverse proportional to distance (closer beacons have more influence)
      final weight = 1.0 / max(r, 0.1); // Avoid division by zero
      
      sumX += x * weight;
      sumY += y * weight;
      sumWeights += weight;
    }
    
    if (sumWeights > 0) {
      _applyPositionSmoothing(sumX / sumWeights, sumY / sumWeights);
      setState(() {
        cartX = sumX / sumWeights;
        cartY = sumY / sumWeights;
        errorMessage = beacons.length < 3 ? 'Limited accuracy: Using weighted average method' : '';
      });
    }
  }




  /////////////////////////////////////////////////////////////
  Future<void> _fetchOfferProducts() async {
    try {
      final products = await dbHelper.getOfferProducts();
      if (mounted && !_isDisposed) {
        setState(() {
          _offerProducts = products;
        });
      }
    } catch (e) {
      log.log('Error fetching offer products: $e', level: LogLevel.error);
    }
  }

 
  
void _showMapPopupDialog(Map<String, dynamic> product) {
    log.log("Showing map popup for product: ${product['name']}", level: LogLevel.info);

    // Ensure we have valid product coordinates
    final productX = product['productX']?.toDouble() ?? 0.0;
    final productY = product['productY']?.toDouble() ?? 0.0;
    
    if (productX <= 0 || productY <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Product location data not available')),
      );
      return;
    }

    setState(() {
      _currentMapProduct = product;
      _showMapPopup = true;
      _floorPlanFuture = _loadFloorPlanImage();
      _navigationPath = [];  // Reset path when opening new map
    });

    // Calculate navigation path if cart position is available
    if (cartX > 0 && cartY > 0) {
      _calculateNavigationPath(productX, productY);
    }

    _popupAnimationController.forward();
  }
  

 

  Widget _buildMapPopup() {
  final product = _currentMapProduct!;
  final productX = product['productX']?.toDouble() ?? 0.0;
  final productY = product['productY']?.toDouble() ?? 0.0;
  final aisle = product['aisle']?.toString() ?? 'Unknown';
  final shelf = product['shelve']?.toString() ?? 'Unknown';
  
  // Get latest cart position
  /*final cartPosition = widget.bluetoothService.cartPositions[cartSerialNumber];
  if (cartPosition != null && cartPosition.x > 0 && cartPosition.y > 0) {
    _lastKnownCartPosition = cartPosition;
  }*/

  return Positioned(
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    child: Stack(
      children: [
        // Dimmed background
        GestureDetector(
          onTap: () {
            _popupAnimationController.reverse().then((_) {
              if (mounted) {
                setState(() {
                  _showMapPopup = false;
                  _currentMapProduct = null;
                  _positionUpdateTimer?.cancel();
                });
              }
            });
          },
          child: Container(color: Colors.black.withOpacity(0.6)),
        ),
        
        // Map popup content
        Center(
          child: SlideTransition(
            position: _slideAnimation,
            child: ScaleTransition(
              scale: _scaleAnimation,
              child: FadeTransition(
                opacity: _opacityAnimation,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 1000,
                    height: 750,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header with product info
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16), 
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.blue.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${product['name']} Location',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Aisle: $aisle | Shelf: $shelf',
                                style: const TextStyle(
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        
                        // Map container
                        Expanded(
                          child: FutureBuilder<ui.Image?>(
                            future: _floorPlanFuture,
                            builder: (context, snapshot) {
                              if (snapshot.connectionState == ConnectionState.waiting) {
                                return Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(),
                                      const SizedBox(height: 16),
                                      const Text('Loading floor plan...'),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Product: (${productX.toStringAsFixed(1)}m, ${productY.toStringAsFixed(1)}m)',
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      if (cartX!=0 && cartY!=0)
                                        Text(
                                          'Cart: (${cartX.toStringAsFixed(1)}m, ${cartY.toStringAsFixed(1)}m)',
                                          style: const TextStyle(fontSize: 14),
                                        ),
                                    ],
                                  ),
                                );
                              }

                              if (snapshot.hasError || snapshot.data == null) {
                                return _buildFallbackMap(productX, productY, aisle, shelf);
                              }

                              return _buildFloorPlanMap(
                                      snapshot.data!,
                                      productX,
                                      productY,
                                      aisle,
                                      shelf,
                                      product['name'], // Pass the product name
                                    );
                            },
                          ),
                        ),
                        
                        // Legend and close button
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                          margin: const EdgeInsets.only(top: 8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _buildLegendItem(Colors.red, 'Product'),
                                  const SizedBox(width: 24),
                                  _buildLegendItem(Colors.blue, 'Your Cart'),
                                  //const SizedBox(width: 24),
                                  //_buildLegendItem(Colors.green, 'Aisle $aisle'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: () {
                                  _popupAnimationController.reverse().then((_) {
                                    if (mounted) {
                                      setState(() {
                                        _showMapPopup = false;
                                        _currentMapProduct = null;
                                        _positionUpdateTimer?.cancel();
                                      });
                                    }
                                  });
                                },
                                child: const Text('Close Map'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildFloorPlanMap(
    ui.Image floorPlanImage,
    double productX,
    double productY,
    String aisle,
    String shelf,
    String productName,
  ) {
    // Constants for store and image dimensions
    const double storeWidthMeters = 200.0;
    const double storeHeightMeters = 100.0;
    const double imageWidthPixels = 2000.0 * 0.683; // 1366 pixels
    const double imageHeightPixels = 1000.0 * 0.768; // 768 pixels

    // Calculate aspect ratio adjustments (matching FloorPlanPainter)
    const canvasWidth = 1000.0; // Approximate container width from _buildMapPopup
    const canvasHeight = 750.0; // Approximate container height
    final imageRatio = floorPlanImage.width / floorPlanImage.height;
    final canvasRatio = canvasWidth / canvasHeight;

    double destWidth, destHeight, offsetX, offsetY;
    if (canvasRatio > imageRatio) {
      // Canvas wider than image
      destHeight = canvasHeight;
      destWidth = destHeight * imageRatio;
      offsetX = (canvasWidth - destWidth) / 2;
      offsetY = 0;
    } else {
      // Canvas taller than image
      destWidth = canvasWidth;
      destHeight = destWidth / imageRatio;
      offsetX = 0;
      offsetY = (canvasHeight - destHeight) / 2;
    }

    // Convert meters to pixels, accounting for image scaling and offset
    double _convertX(double xMeters) {
      // Apply a calibration offset to account for the 5m discrepancy
      double calibratedX = xMeters - 15.0;
      
      // Clamp to ensure we stay within bounds even after adjustment
      double clampedX = calibratedX.clamp(0.0, storeWidthMeters);
      
      // Convert to pixels using the existing formula
      double pixelX = (clampedX / storeWidthMeters) * destWidth + offsetX;
      
      // Ensure it stays within the visible area
      return pixelX.clamp(20.0, canvasWidth - 20.0);
    }
    
    double _convertY(double yMeters) {
      // Apply a calibration offset to account for the 5m discrepancy
      double calibratedY = yMeters - 30.0;
      
      // Clamp to ensure we stay within bounds even after adjustment
      double clampedY = calibratedY.clamp(0.0, storeHeightMeters);
      
      // Convert to pixels using the existing formula
      double pixelY = (clampedY / storeHeightMeters) * destHeight + offsetY;
      
      // Ensure it stays within the visible area
      return pixelY.clamp(20.0, canvasHeight - 20.0);
    }

    // Validate product coordinates
    if (productX < 0 || productX > storeWidthMeters || productY < 0 || productY > storeHeightMeters) {
      log.log('Invalid product coordinates: ($productX, $productY)', level: LogLevel.error);
      return const Center(child: Text('Invalid product location'));
    }

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Stack(
        clipBehavior: Clip.none, // Prevent clipping of markers near edges
        children: [
          // Floor plan background
          Positioned.fill(
            child: CustomPaint(
              painter: FloorPlanPainter(floorPlanImage),
            ),
          ),

          // If loading path, show progress indicator
          if (_isLoadingPath)
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 16),
                    const Text(
                      'Calculating best route...',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),

          // Navigation path
          if (cartX > 0 && cartY > 0)
            CustomPaint(
              size: Size(canvasWidth, canvasHeight),
              painter: NavigationPathPainter(
                productPos: Offset(_convertX(productX), _convertY(productY)),
                cartPos: Offset(_convertX(cartX), _convertY(cartY)),
                pathPoints: _navigationPath,
                storeWidthMeters: storeWidthMeters,
                storeHeightMeters: storeHeightMeters,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                offsetX: offsetX,
                offsetY: offsetY,
              ),
            ),

          // Product marker
          Positioned(
            left: _convertX(productX) - 20,
            top: _convertY(productY) - 20,
            child: _buildMapMarker(
              icon: Icons.local_offer,
              color: Colors.red,
              label: '$productName\nShelf: $shelf',
            ),
          ),

          // Cart marker (if position is valid)
          if (cartX > 0 && cartY > 0)
            Positioned(
              left: _convertX(cartX) - 20,
              top: _convertY(cartY) - 20,
              child: _buildMapMarker(
                icon: Icons.shopping_cart,
                color: Colors.blue,
                label: 'Your Cart',
              ),
            ),
            
          // Calculate Route button
          if (cartX > 0 && cartY > 0)
            Positioned(
              bottom: 20,
              right: 20,
              child: FloatingActionButton.extended(
                onPressed: () {
                  _calculateNavigationPath(productX, productY);
                },
                icon: const Icon(Icons.route),
                label: const Text('Recalculate Route'),
                backgroundColor: Colors.green,
              ),
            ),
        ],
      ),
    );
  }

Widget _buildFallbackMap(double productX, double productY, String aisle, String shelf) {
  return Container(
    width: double.infinity,
    height: double.infinity,
    decoration: BoxDecoration(
      color: Colors.grey[200],
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.grey.shade300),
    ),
    child: Stack(
      children: [
        // Grid background
        Positioned.fill(
          child: CustomPaint(
            painter: GridPainter(),
          ),
        ),

        // Product marker
        Positioned(
          left: (productX / 20) * 800 - 20,
          top: (productY / 10) * 600 - 20,
          child: _buildMapMarker(
            icon: Icons.local_offer,
            color: Colors.red,
            label: 'Aisle: $aisle\nShelf: $shelf',
          ),
        ),

        // Cart marker (if position is valid)
        if ( cartX>0 && cartY>0)
          Positioned(
            left: (cartX / 20) * 800 - 20,
            top: (cartY / 10) * 600 - 20,
            child: _buildMapMarker(
              icon: Icons.shopping_cart,
              color: Colors.blue,
              label: 'Your Cart',
            ),
          ),

        // Center message
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 48, color: Colors.grey.shade600),
              const SizedBox(height: 16),
              const Text(
                'Floor Plan Not Available',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Using coordinate grid (meters)',
                style: TextStyle(color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildMapMarker({
  required IconData icon,
  required Color color,
  String label = '',
}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withOpacity(0.8),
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
          child: Icon(
            icon,
            color: Colors.white,
            size: 24,
          ),
        ),
      ),
      if (label.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
        ),
    ],
  );
}


  // Modified legend item to include navigation route
  Widget _buildLegendItem(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Text(text, style: const TextStyle(fontSize: 14)),
      ],
    );
  }
  Future<ui.Image?> _loadFloorPlanImage() async {
    try {
      final appDir = Directory.current.path;
      final String floorPlanPath = '$appDir/drovver/images/floor_plan.png';
      final file = File(floorPlanPath);

      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frameInfo = await codec.getNextFrame();
        log.log('Floor plan loaded successfully from $floorPlanPath', level: LogLevel.info);
        return frameInfo.image;
      } else {
        log.log('Floor plan not found at $floorPlanPath', level: LogLevel.error);
        return null;
      }
    } catch (e) {
      log.log('Error loading floor plan: $e', level: LogLevel.error);
      return null;
    }
  }

  Widget _buildNutritionRowImproved(
      String label, String value, IconData icon, Color iconColor, {bool isLast = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        border: !isLast
            ? Border(bottom: BorderSide(color: Colors.grey.shade200, width: 1))
            : null,
        borderRadius:
            isLast ? const BorderRadius.vertical(bottom: Radius.circular(12)) : null,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: iconColor,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade800,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
          ),
        ],
      ),
    );
  }

 

  @override
  void dispose() {
    .
    .
    .
    super.dispose();
  }


class FloorPlanPainter extends CustomPainter {
  final ui.Image image;

  FloorPlanPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    // Calculate aspect ratio preserving dimensions
    final imageRatio = image.width / image.height;
    final canvasRatio = size.width / size.height;

    Rect destRect;
    if (canvasRatio > imageRatio) {
      // Canvas is wider than image
      final height = size.height;
      final width = height * imageRatio;
      destRect = Rect.fromLTWH(
        (size.width - width) / 2,
        0,
        width,
        height,
      );
    } else {
      // Canvas is taller than image
      final width = size.width;
      final height = width / imageRatio;
      destRect = Rect.fromLTWH(
        0,
        (size.height - height) / 2,
        width,
        height,
      );
    }

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      destRect,
      Paint(),
    );
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}

class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..strokeWidth = 1;

    const storeWidthMeters = 20.0;
    const storeHeightMeters = 10.0;
    const imageWidthPixels = 2000.0 * 0.65;
    const imageHeightPixels = 1000.0 * 0.65;

    final pixelsPerMeterX = imageWidthPixels / storeWidthMeters;
    final pixelsPerMeterY = imageHeightPixels / storeHeightMeters;

    for (int x = 0; x <= storeWidthMeters; x++) {
      final xPos = x * pixelsPerMeterX;
      canvas.drawLine(
        Offset(xPos, 0),
        Offset(xPos, size.height),
        paint,
      );

      if (x % 5 == 0) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${x}m',
            style: TextStyle(color: Colors.black87, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, Offset(xPos + 2, 2));
      }
    }

    for (int y = 0; y <= storeHeightMeters; y++) {
      final yPos = y * pixelsPerMeterY;
      canvas.drawLine(
        Offset(0, yPos),
        Offset(size.width, yPos),
        paint,
      );

      if (y % 5 == 0) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${y}m',
            style: TextStyle(color: Colors.black87, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, Offset(2, yPos + 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class DistanceLinePainter extends CustomPainter {
  final Offset productPos;
  final Offset cartPos;
  
  // Add these parameters to properly calculate real-world distance
  final double storeWidthMeters;
  final double storeHeightMeters;
  final double canvasWidth;
  final double canvasHeight;
  final double offsetX;
  final double offsetY;
  
  DistanceLinePainter({
    required this.productPos, 
    required this.cartPos,
    required this.storeWidthMeters,
    required this.storeHeightMeters,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.offsetX,
    required this.offsetY,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.purple.withOpacity(0.5)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    
    // Draw line between cart and product
    canvas.drawLine(cartPos, productPos, paint);
    
    // Calculate the effective width and height of the image
    final destWidth = canvasWidth - (offsetX * 2);
    final destHeight = canvasHeight - (offsetY * 2);
    
    // Convert screen pixel distance to meter distance
    // First convert from screen to scaled coordinates (removing offset)
    final cartPosScaled = Offset(
      (cartPos.dx - offsetX) / destWidth * storeWidthMeters,
      (cartPos.dy - offsetY) / destHeight * storeHeightMeters
    );
    
    final productPosScaled = Offset(
      (productPos.dx - offsetX) / destWidth * storeWidthMeters,
      (productPos.dy - offsetY) / destHeight * storeHeightMeters
    );
    
    // Calculate the Euclidean distance in meters
    final distanceMeters = sqrt(
      pow(cartPosScaled.dx - productPosScaled.dx, 2) +
      pow(cartPosScaled.dy - productPosScaled.dy, 2)
    ).toStringAsFixed(1);
    
    // Draw distance text
    final textPainter = TextPainter(
      text: TextSpan(
        text: '${distanceMeters}m',
        style: const TextStyle(
          color: Colors.purple,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              color: Colors.white,
              blurRadius: 2,
              offset: Offset(1, 1),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    // Position text at midpoint
    final midpoint = Offset(
      (cartPos.dx + productPos.dx) / 2,
      (cartPos.dy + productPos.dy) / 2,
    );
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class MapPainter extends CustomPainter {
  final ui.Image mapImage;
  final double cartX;
  final double cartY;
  final List<dynamic> beacons;
  
  MapPainter({
    required this.mapImage,
    required this.cartX,
    required this.cartY,
    required this.beacons,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    // Define scale factors to map coordinates to screen
    // Assuming the map coordinates are in meters and we need to scale to screen pixels
    
    // Calculate scaling factors
    final double scaleX = size.width / 25.0;  // Assuming map width is 25 meters
    final double scaleY = size.height / 15.0; // Assuming map height is 15 meters
    
    // Draw the map image as background
    paintImage(
      canvas: canvas,
      rect: Rect.fromLTWH(0, 0, size.width, size.height),
      image: mapImage,
      fit: BoxFit.cover,
    );
    
    // Draw beacons
    final beaconPaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.fill;
      
    final beaconStrokePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    
    for (var beacon in beacons) {
      final x = beacon['position']['x'].toDouble() * scaleX;
      final y = beacon['position']['y'].toDouble() * scaleY;
      
      // Draw beacon
      canvas.drawCircle(Offset(x, y), 6, beaconPaint);
      canvas.drawCircle(Offset(x, y), 6, beaconStrokePaint);
      
      // Draw beacon range circle
      final rangePaint = Paint()
        ..color = Colors.blue.withOpacity(0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      
      final distance = beacon['distance'].toDouble() * scaleX;
      canvas.drawCircle(Offset(x, y), distance, rangePaint);
      
      // Draw beacon label
      final textPainter = TextPainter(
        text: TextSpan(
          text: beacon['position']['name'],
          style: const TextStyle(
            color: Colors.black,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(x - textPainter.width / 2, y - 20));
    }
    
    // Draw cart position
    final cartPaint = Paint()
      ..color = Colors.red
      ..style = PaintingStyle.fill;
    
    final cartStrokePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    
    // Scale cart coordinates to screen
    final cartScreenX = cartX * scaleX;
    final cartScreenY = cartY * scaleY;
    
    // Draw cart icon
    canvas.drawCircle(Offset(cartScreenX, cartScreenY), 10, cartPaint);
    canvas.drawCircle(Offset(cartScreenX, cartScreenY), 10, cartStrokePaint);
    
    // Draw cart label
    final textPainter = TextPainter(
      text: const TextSpan(
        text: "YOU",
        style: TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(
      canvas, 
      Offset(cartScreenX - textPainter.width / 2, cartScreenY - textPainter.height / 2)
    );
  }
  
  @override
  bool shouldRepaint(MapPainter oldDelegate) {
    return oldDelegate.cartX != cartX || 
           oldDelegate.cartY != cartY || 
           oldDelegate.beacons != beacons;
  }
}
// Node class for A* algorithm
class PathNode {
  final int x;
  final int y;
  double gScore = double.infinity; // Cost from start to current node
  double fScore = double.infinity; // Estimated total cost (g + h)
  PathNode? parent;

  PathNode(this.x, this.y);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PathNode && other.x == x && other.y == y;
  }

  @override
  int get hashCode => Object.hash(x, y);
}

// A* Pathfinding algorithm
class AStar {
  final List<List<int>> grid; // 0 for walkable, 1 for obstacle
  final int rows;
  final int cols;

  AStar(this.grid)
      : rows = grid.length,
        cols = grid[0].length;

  List<PathNode> findPath(int startX, int startY, int endX, int endY) {
    // Ensure start and end are within bounds
    if (!_isValid(startX, startY) || !_isValid(endX, endY)) {
      log.log('Invalid start or end position', level: LogLevel.error);
      return [];
    }

    // Ensure start and end are not obstacles
    if (grid[startY][startX] == 1 || grid[endY][endX] == 1) {
      log.log('Start or end position is an obstacle', level: LogLevel.error);
      return [];
    }

    // Initialize open and closed sets
    final openSet = <PathNode>[];
    final closedSet = <PathNode>[];
    final startNode = PathNode(startX, startY);
    final endNode = PathNode(endX, endY);

    // Initialize start node
    startNode.gScore = 0;
    startNode.fScore = _heuristic(startNode, endNode);
    openSet.add(startNode);

    while (openSet.isNotEmpty) {
      // Get node with lowest fScore
      openSet.sort((a, b) => a.fScore.compareTo(b.fScore));
      final current = openSet.removeAt(0);

      // Check if we reached the goal
      if (current.x == endNode.x && current.y == endNode.y) {
        return _reconstructPath(current);
      }

      closedSet.add(current);

      // Check all neighbors
      for (final dir in _directions) {
        final nx = current.x + dir[0];
        final ny = current.y + dir[1];

        // Skip invalid or obstacle cells
        if (!_isValid(nx, ny) || grid[ny][nx] == 1) continue;

        final neighbor = PathNode(nx, ny);
        
        // Skip if in closed set
        if (closedSet.any((n) => n == neighbor)) continue;

        // Calculate g score for this path
        final tentativeGScore = current.gScore + 1.0;

        // Check if this path to neighbor is better
        final inOpenSet = openSet.indexWhere((n) => n == neighbor);
        if (inOpenSet == -1) {
          // New node discovered
          neighbor.parent = current;
          neighbor.gScore = tentativeGScore;
          neighbor.fScore = tentativeGScore + _heuristic(neighbor, endNode);
          openSet.add(neighbor);
        } else if (tentativeGScore < openSet[inOpenSet].gScore) {
          // Better path found
          openSet[inOpenSet].parent = current;
          openSet[inOpenSet].gScore = tentativeGScore;
          openSet[inOpenSet].fScore = tentativeGScore + _heuristic(openSet[inOpenSet], endNode);
        }
      }
    }

    // No path found
    log.log('No path found from cart to product', level: LogLevel.warning);
    return [];
  }

  // Allowed movement directions (8-way: horizontal, vertical, diagonal)
  final List<List<int>> _directions = [
    [0, 1],   // down
    [1, 0],   // right
    [0, -1],  // up
    [-1, 0],  // left
    [1, 1],   // down-right
    [-1, 1],  // down-left
    [1, -1],  // up-right
    [-1, -1], // up-left
  ];

  // Manhattan distance heuristic
  double _heuristic(PathNode a, PathNode b) {
    return (a.x - b.x).abs().toDouble() + (a.y - b.y).abs().toDouble();
  }

  // Check if position is valid
  bool _isValid(int x, int y) {
    return x >= 0 && x < cols && y >= 0 && y < rows;
  }

  // Reconstruct path from end to start
  List<PathNode> _reconstructPath(PathNode end) {
    final path = <PathNode>[];
    PathNode? current = end;
    
    while (current != null) {
      path.add(current);
      current = current.parent;
    }
    
    // Return path from start to end
    return path.reversed.toList();
  }
}

// Custom painter that draws the navigation path on the map
class NavigationPathPainter extends CustomPainter {
  final Offset productPos;
  final Offset cartPos;
  final List<Offset> pathPoints;
  final double storeWidthMeters;
  final double storeHeightMeters;
  final double canvasWidth;
  final double canvasHeight;
  final double offsetX;
  final double offsetY;
  
  NavigationPathPainter({
    required this.productPos, 
    required this.cartPos,
    required this.pathPoints,
    required this.storeWidthMeters,
    required this.storeHeightMeters,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.offsetX,
    required this.offsetY,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    if (pathPoints.isEmpty) {
      // No path found, draw a dashed line as fallback
      _drawDashedLine(canvas, cartPos, productPos);
      return;
    }
    
    // Draw the path
    final pathPaint = Paint()
      ..color = Colors.green.withOpacity(0.7)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    
    // Create path
    final path = Path();
    path.moveTo(cartPos.dx, cartPos.dy);
    
    // Add all points in the path
    for (var point in pathPoints) {
      path.lineTo(point.dx, point.dy);
    }
    
    // Draw the path
    canvas.drawPath(path, pathPaint);
    
    // Add direction arrows
    _drawDirectionArrows(canvas, pathPoints);
    
    // Calculate distance
    final destWidth = canvasWidth - (offsetX * 2);
    final destHeight = canvasHeight - (offsetY * 2);
    
    double totalDistance = 0.0;
    Offset prevPoint = cartPos;
    
    for (var point in pathPoints) {
      // Convert screen coordinates to meter coordinates
      final prevMeterX = ((prevPoint.dx - offsetX) / destWidth) * storeWidthMeters;
      final prevMeterY = ((prevPoint.dy - offsetY) / destHeight) * storeHeightMeters;
      final currentMeterX = ((point.dx - offsetX) / destWidth) * storeWidthMeters;
      final currentMeterY = ((point.dy - offsetY) / destHeight) * storeHeightMeters;
      
      // Calculate segment distance in meters
      final segmentDistance = sqrt(
        pow(currentMeterX - prevMeterX, 2) +
        pow(currentMeterY - prevMeterY, 2)
      );
      
      totalDistance += segmentDistance;
      prevPoint = point;
    }
    
    // Draw distance text
    final textPainter = TextPainter(
      text: TextSpan(
        text: '${totalDistance.toStringAsFixed(1)}m',
        style: const TextStyle(
          color: Colors.green,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              color: Colors.white,
              blurRadius: 2,
              offset: Offset(1, 1),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    // Position text midway through the path
    final midpointIndex = pathPoints.length ~/ 2;
    final midpoint = midpointIndex < pathPoints.length ? 
                     pathPoints[midpointIndex] : 
                     Offset((cartPos.dx + productPos.dx) / 2, (cartPos.dy + productPos.dy) / 2);
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
  
  void _drawDirectionArrows(Canvas canvas, List<Offset> points) {
    if (points.length < 2) return;
    
    final arrowPaint = Paint()
      ..color = Colors.green
      ..strokeWidth = 2
      ..style = PaintingStyle.fill;
    
    // Draw an arrow every N points
    const arrowSpacing = 3;
    for (int i = 0; i < points.length - 1; i += arrowSpacing) {
      if (i + 1 >= points.length) continue;
      
      final start = points[i];
      final end = points[i + 1];
      
      // Calculate arrow direction
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final angle = atan2(dy, dx);
      
      // Arrow position
      final arrowPos = Offset(
        start.dx + dx * 0.5,
        start.dy + dy * 0.5,
      );
      
      // Draw arrow head
      const arrowSize = 8.0;
      final path = Path();
      path.moveTo(
        arrowPos.dx + arrowSize * cos(angle),
        arrowPos.dy + arrowSize * sin(angle),
      );
      path.lineTo(
        arrowPos.dx + arrowSize * cos(angle - 2.5),
        arrowPos.dy + arrowSize * sin(angle - 2.5),
      );
      path.lineTo(
        arrowPos.dx + arrowSize * cos(angle + 2.5),
        arrowPos.dy + arrowSize * sin(angle + 2.5),
      );
      path.close();
      
      canvas.drawPath(path, arrowPaint);
    }
  }
  
  void _drawDashedLine(Canvas canvas, Offset start, Offset end) {
    final Paint dashedPaint = Paint()
      ..color = Colors.orangeAccent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    
    const dashWidth = 5.0;
    const dashSpace = 5.0;
    
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final count = sqrt(dx * dx + dy * dy) / (dashWidth + dashSpace);
    final steps = count.floor();
    
    for (int i = 0; i < steps; i++) {
      final startFraction = i / steps;
      final endFraction = (i + 0.5) / steps;
      
      final startX = start.dx + dx * startFraction;
      final startY = start.dy + dy * startFraction;
      final endX = start.dx + dx * endFraction;
      final endY = start.dy + dy * endFraction;
      
      canvas.drawLine(
        Offset(startX, startY),
        Offset(endX, endY),
        dashedPaint,
      );
    }
    
    // Draw a warning icon at the midpoint
    final midpoint = Offset(
      (start.dx + end.dx) / 2,
      (start.dy + end.dy) / 2,
    );
    
    final warningPaint = Paint()
      ..color = Colors.orangeAccent
      ..style = PaintingStyle.fill;
    
    canvas.drawCircle(midpoint, 10, warningPaint);
    
    final textPainter = TextPainter(
      text: const TextSpan(
        text: '!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// Helper to convert grid to real scale
List<Offset> convertPathToRealCoordinates(
  List<PathNode> path,
  double storeWidthMeters,
  double storeHeightMeters,
  int gridWidth,
  int gridHeight,
  double canvasWidth,
  double canvasHeight,
  double offsetX,
  double offsetY
) {
  if (path.isEmpty) return [];
  
  final destWidth = canvasWidth - (offsetX * 2);
  final destHeight = canvasHeight - (offsetY * 2);
  
  return path.map((node) {
    // Convert grid coordinates to meter coordinates
    final xMeters = (node.x / gridWidth) * storeWidthMeters;
    final yMeters = (node.y / gridHeight) * storeHeightMeters;
    
    // Convert meter coordinates to canvas coordinates
    return Offset(
      (xMeters / storeWidthMeters) * destWidth + offsetX,
      (yMeters / storeHeightMeters) * destHeight + offsetY
    );
  }).toList();
}

// Function to load and parse the obstacles JSON file
Future<List<List<int>>> loadObstaclesGrid() async {
  try {
    // Default grid if file can't be loaded
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    List<List<int>> defaultGrid = List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
    
    // Try to read the JSON file
    final appDir = Directory.current.path;
    final String obstaclesPath = '$appDir/drovver/data/obstacles.json';
    final file = File(obstaclesPath);
    
    if (await file.exists()) {
      final jsonString = await file.readAsString();
      final jsonData = json.decode(jsonString);
      
      // Check if it's a valid format (array of arrays)
      if (jsonData is List) {
        List<List<int>> grid = [];
        
        for (var row in jsonData) {
          if (row is List) {
            List<int> gridRow = [];
            for (var cell in row) {
              // Convert to int (0 for walkable, 1 for obstacle)
              gridRow.add(cell == 1 ? 1 : 0);
            }
            grid.add(gridRow);
          }
        }
        
        if (grid.isNotEmpty && grid[0].isNotEmpty) {
          log.log('Obstacles grid loaded successfully: ${grid.length}x${grid[0].length}', level: LogLevel.info);
          return grid;
        }
      }
      
      log.log('Invalid obstacles grid format, using default grid', level: LogLevel.error);
    } else {
      log.log('Obstacles file not found at $obstaclesPath, using default grid', level: LogLevel.warning);
    }
    
    return defaultGrid;
  } catch (e) {
    log.log('Error loading obstacles grid: $e', level: LogLevel.error);
    
    // Return a default grid with no obstacles
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    return List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
  }
}
*/