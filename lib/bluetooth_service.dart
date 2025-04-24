import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'logging_service.dart' as custom_log;
import 'main.dart' as globals;


class BluetoothService {
  Map<String, CartPosition> cartPositions = {};
  final custom_log.LoggingService log;
  late Map<String, Offset> beaconPositions;
  bool _isConnecting = false;
  Map<String, int> cartLastSeen = {};
  List<String> _connectedDevices = [];
  StreamController<List<String>> _connectedDevicesController =
      StreamController<List<String>>.broadcast();
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  bool isScanning = false;
  DateTime? _lastScanResultTime;

  // RSSI history for filtering
  Map<String, List<int>> rssiHistory = {};
  final int maxRssiHistorySize = 10;

  String get _beaconFilePath => '${Directory.current.path}/drovver/json/beacon_positions.json';

  final StreamController<Map<String, CartPosition>> _positionUpdatesController =
      StreamController<Map<String, CartPosition>>.broadcast();

  Stream<Map<String, CartPosition>> get positionUpdates => _positionUpdatesController.stream;

  BluetoothService({required this.log}) {
    _loadBeaconPositions();
  }

  Future<void> _loadBeaconPositions() async {
    try {
      final file = File(_beaconFilePath);
      if (await file.exists()) {
        final jsonString = await file.readAsString();
        final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
        beaconPositions = jsonMap.map((key, value) {
          return MapEntry(key, Offset(value['x'].toDouble(), value['y'].toDouble()));
        });

        log.log('Loaded ${beaconPositions.length} beacon positions', level: custom_log.LogLevel.info);
        beaconPositions.forEach((key, value) {
          log.log('Beacon $key position: (${value.dx}, ${value.dy})',
              level: custom_log.LogLevel.debug);
        });
      } else {
        log.log('Beacon positions file not found', level: custom_log.LogLevel.error);
        beaconPositions = {};
      }
    } catch (e) {
      log.log('Error loading beacon positions: $e', level: custom_log.LogLevel.error);
      beaconPositions = {};
    }
  }

  void startCartTracking() async {
    if (isScanning) return;
    isScanning = true;
    _lastScanResultTime = DateTime.now();
    log.log('Starting cart tracking', level: custom_log.LogLevel.info);

    try {
      // Stop any existing scan
      if (await FlutterBluePlus.isScanning.first) {
        await FlutterBluePlus.stopScan();
        log.log('Stopped existing scan', level: custom_log.LogLevel.debug);
      }

      // Start initial scan
      await _startScan();

      // Set up periodic scan restart and monitoring
      Timer.periodic(Duration(seconds: 6), (timer) async {
        if (!isScanning) {
          timer.cancel();
          log.log('Stopped periodic scan timer', level: custom_log.LogLevel.info);
          return;
        }

        // Check if scan results are stale
        if (_lastScanResultTime != null &&
            DateTime.now().difference(_lastScanResultTime!).inSeconds > 10) {
          log.log('No scan results for 10 seconds, restarting scan',
              level: custom_log.LogLevel.warning);
          await _restartScan();
        } else {
          // Restart scan to ensure continuous operation
          await _restartScan();
        }
      });

      // Listen to scan results
      _scanSubscription = FlutterBluePlus.scanResults.listen(
        (results) {
          _lastScanResultTime = DateTime.now();
          log.log('Received ${results.length} scan results at ${_lastScanResultTime}',
              level: custom_log.LogLevel.debug);
          updateCartPositions(results);
        },
        onError: (e) {
          log.log('Scan error: $e', level: custom_log.LogLevel.error);
          _restartScanWithDelay();
        },
      );
    } catch (e) {
      log.log('Error starting scan: $e', level: custom_log.LogLevel.error);
      isScanning = false;
      _restartScanWithDelay();
    }
  }

  Future<void> _startScan() async {
    try {
      await FlutterBluePlus.startScan(timeout: Duration(seconds: 5));
      log.log('Started BLE scan', level: custom_log.LogLevel.debug);
    } catch (e) {
      log.log('Error starting scan: $e', level: custom_log.LogLevel.error);
    }
  }

  Future<void> _restartScan() async {
    try {
      if (await FlutterBluePlus.isScanning.first) {
        await FlutterBluePlus.stopScan();
        log.log('Stopped scan for restart', level: custom_log.LogLevel.debug);
      }
      await FlutterBluePlus.startScan(timeout: Duration(seconds: 5));
      log.log('Restarted BLE scan', level: custom_log.LogLevel.debug);
    } catch (e) {
      log.log('Error restarting scan: $e', level: custom_log.LogLevel.error);
      _restartScanWithDelay();
    }
  }

  void _restartScanWithDelay() {
    Future.delayed(Duration(seconds: 2), () async {
      if (isScanning) {
        await _restartScan();
      }
    });
  }

  void stopCartTracking() async {
    if (!isScanning) return;
    isScanning = false;
    await FlutterBluePlus.stopScan();
    _scanSubscription?.cancel();
    _scanSubscription = null;
    log.log('Stopped cart tracking', level: custom_log.LogLevel.info);
  }

  double estimateDistance(int rssi, {int? txPower, String? beaconId}) {
    log.log('Estimating distance for RSSI: $rssi, Beacon: $beaconId',
        level: custom_log.LogLevel.debug);

    // Calibration data for specific beacons
    final beaconCalibration = {
      '48:87:2D:7A:D5:4E': {'txPower': -56, 'pathLoss': 2.2, 'offset': 0.0},
      '48:87:2D:7A:D5:D7': {'txPower': -56, 'pathLoss': 2.2, 'offset': 0.0},
    };

    final calibration = beaconCalibration[beaconId] ?? {};
    final effectiveTxPower = calibration['txPower'] ?? txPower ?? -65;
    final pathLoss = calibration['pathLoss'] ?? 2.2;
    final offset = calibration['offset'] ?? 0.5;

    final filteredRssi = rssi.clamp(-95, -35).toDouble();
    final distance = pow(10, (effectiveTxPower - filteredRssi + offset) / (10 * pathLoss)).toDouble();

    final clampedDistance = distance.clamp(0.3, 15.0);
    log.log('Calculated distance: $clampedDistance meters for RSSI: $rssi',
        level: custom_log.LogLevel.debug);
    return clampedDistance;
  }

  Map<String, dynamic> getNearestBeacon(String cartId) {
    CartPosition? cartPos = cartPositions[cartId];
    if (cartPos == null || beaconPositions.isEmpty) {
      return {'beaconId': 'unknown', 'distance': double.infinity};
    }

    String nearestBeaconId = '';
    double minDistance = double.infinity;

    for (var entry in beaconPositions.entries) {
      String beaconId = entry.key;
      Offset beaconPos = entry.value;

      double dx = cartPos.x - beaconPos.dx;
      double dy = cartPos.y - beaconPos.dy;
      double distance = sqrt(dx * dx + dy * dy);

      if (distance < minDistance) {
        minDistance = distance;
        nearestBeaconId = beaconId;
      }
    }

    return {
      'beaconId': nearestBeaconId,
      'distance': minDistance,
      'beaconPos': beaconPositions[nearestBeaconId]
    };
  }

  void applyPositionCorrection(String cartId, double correctionX, double correctionY) {
    if (cartPositions.containsKey(cartId)) {
      double newX = (cartPositions[cartId]!.x + correctionX).clamp(0.0, 20.0);
      double newY = (cartPositions[cartId]!.y + correctionY).clamp(0.0, 10.0);
      cartPositions[cartId] = CartPosition(cartId: cartId, x: newX, y: newY);
      _positionUpdatesController.add(Map.from(cartPositions));
    }
  }

  void updateCartPositions(List<ScanResult> results) {
  log.log('updateCartPositions called with ${results.length} results',
      level: custom_log.LogLevel.info);

  Map<String, List<Map<String, dynamic>>> cartBeaconData = {};
  String cartId = globals.cartSerialNumber ?? 'this-cart';

  // Process beacon data for the cart
  for (var result in results) {
    String deviceId = result.device.id.id;
    Offset? beaconPos = beaconPositions[deviceId];
    if (beaconPos == null) continue;

    // Update RSSI history for better filtering
    String historyKey = '$cartId-$deviceId';
    rssiHistory.putIfAbsent(historyKey, () => []);
    rssiHistory[historyKey]!.add(result.rssi);
    
    // Limit history size
    if (rssiHistory[historyKey]!.length > maxRssiHistorySize) {
      rssiHistory[historyKey]!.removeAt(0);
    }

    // Apply improved filtering - exponential moving average with momentum
    if (rssiHistory[historyKey]!.length >= 3) {
      // Sort RSSI values and remove potential outliers
      List<int> sortedRssi = List.from(rssiHistory[historyKey]!)..sort();
      
      // Remove extreme values if we have enough samples
      if (sortedRssi.length > 5) {
        sortedRssi = sortedRssi.sublist(1, sortedRssi.length - 1);
      }
      
      // Calculate EMA with improved parameters
      double alpha = 0.3; // Smoothing factor
      double emaRssi = sortedRssi.fold(0.0, (prev, rssi) => alpha * rssi + (1 - alpha) * prev) / sortedRssi.length;
      
      // Calculate distance with the filtered RSSI
      double distance = estimateDistance(emaRssi.toInt(), beaconId: deviceId);
      
      // Add to cart beacon data for position calculation
      cartBeaconData.putIfAbsent(cartId, () => []);
      cartBeaconData[cartId]!.add({
        "beaconId": deviceId,
        "x": beaconPos.dx,
        "y": beaconPos.dy,
        "d": distance,
        "rssi": emaRssi
      });
    }
  }

  // Process each cart's beacon data to calculate positions
  cartBeaconData.forEach((cartId, beacons) {
    // Update cart's last seen timestamp
    cartLastSeen[cartId] = DateTime.now().millisecondsSinceEpoch;

    if (beacons.isNotEmpty) {
      try {
        // Calculate position using the new unified approach
        Offset? newPosition = calculatePosition(beacons, cartId);
        
        if (newPosition != null) {
          // Clamp position to store boundaries
          double x = newPosition.dx.clamp(0.0, 20.0);
          double y = newPosition.dy.clamp(0.0, 10.0);

          // Apply smoothing with existing position
          if (cartPositions.containsKey(cartId)) {
            CartPosition prev = cartPositions[cartId]!;
            double alpha = 0.3; // Smoothing factor
            x = alpha * x + (1 - alpha) * prev.x;
            y = alpha * y + (1 - alpha) * prev.y;
          }

          // Update the cart position
          cartPositions[cartId] = CartPosition(cartId: cartId, x: x, y: y);

          log.log(
              'Updated position for $cartId: (${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})',
              level: custom_log.LogLevel.debug);
        }
      } catch (e) {
        log.log('Position calculation error: $e', level: custom_log.LogLevel.error);
      }
    }
  });

  // Clean up stale cart positions (not seen for more than 30 seconds)
  final currentTime = DateTime.now().millisecondsSinceEpoch;
  final staleThreshold = 30000; // 30 seconds
  
  cartLastSeen.forEach((id, lastSeenTime) {
    if (currentTime - lastSeenTime > staleThreshold) {
      cartPositions.remove(id);
      log.log('Removed stale cart position for $id', level: custom_log.LogLevel.info);
    }
  });

  // Broadcast position updates if we have positions
  if (cartPositions.isNotEmpty) {
    log.log(
        'POSITION UPDATE: ${cartPositions.entries.map((e) => "${e.key}: (${e.value.x.toStringAsFixed(2)}, ${e.value.y.toStringAsFixed(2)})").join(', ')}',
        level: custom_log.LogLevel.info);
    _positionUpdatesController.add(Map.from(cartPositions));
  }
}

  Offset? calculatePosition(List<Map<String, dynamic>> beacons, String cartId) {
  if (beacons.isEmpty) {
    return null;
  }

  // Sort beacons by signal strength (strongest first)
  beacons.sort((a, b) => (b["rssi"] as double).compareTo(a["rssi"] as double));

  // Get previous position if available
  CartPosition? prev = cartPositions[cartId];

  // Different positioning strategies depending on available data
  if (beacons.length >= 3) {
    // Trilateral positioning with 3+ beacons
    return multiBeaconPositioning(beacons, prev);
  } else if (beacons.length == 2) {
    // Two beacon positioning
    return twoBeaconPositioning(beacons, prev);
  } else {
    // Single beacon positioning
    return singleBeaconPositioning(beacons[0], prev);
  }
}
Offset singleBeaconPositioning(Map<String, dynamic> beacon, CartPosition? prev) {
  double distance = beacon["d"];
  double x = beacon["x"];
  double y = beacon["y"];
  double angle;

  if (prev != null) {
    // Use previous position to infer direction
    angle = atan2(prev.y - y, prev.x - x);
    
    // Add small random variation to avoid getting stuck
    angle += (Random().nextDouble() - 0.5) * 0.2;
  } else {
    // If no previous position, use random angle
    angle = Random().nextDouble() * 2 * pi;
  }

  // Calculate new position from beacon using polar coordinates
  double newX = x + distance * cos(angle);
  double newY = y + distance * sin(angle);
  
  // Clamp to store boundaries
  newX = newX.clamp(0.0, 20.0);
  newY = newY.clamp(0.0, 10.0);
  
  return Offset(newX, newY);
}

// Two beacon positioning with better intersection handling
Offset twoBeaconPositioning(List<Map<String, dynamic>> beacons, CartPosition? prev) {
  var b1 = beacons[0];
  var b2 = beacons[1];

  double x1 = b1["x"];
  double y1 = b1["y"];
  double r1 = b1["d"];

  double x2 = b2["x"];
  double y2 = b2["y"];
  double r2 = b2["d"];

  // Distance between beacons
  double beaconDistance = sqrt(pow(x2 - x1, 2) + pow(y2 - y1, 2));

  // Check for edge cases: non-intersecting or contained circles
  if (beaconDistance > r1 + r2 || beaconDistance < (r1 - r2).abs()) {
    // Weighted average based on distance reliability
    double weight1 = 1.0 / max(0.5, r1);
    double weight2 = 1.0 / max(0.5, r2);
    double totalWeight = weight1 + weight2;

    double x = (x1 * weight1 + x2 * weight2) / totalWeight;
    double y = (y1 * weight1 + y2 * weight2) / totalWeight;

    // Apply smoothing with previous position if available
    if (prev != null) {
      double alpha = 0.6; // Smoothing factor (higher = more weight to new position)
      x = alpha * x + (1 - alpha) * prev.x;
      y = alpha * y + (1 - alpha) * prev.y;
    }
    
    // Clamp to store boundaries
    x = x.clamp(0.0, 20.0);
    y = y.clamp(0.0, 10.0);
    
    return Offset(x, y);
  }

  // Calculate circle intersection points
  double a = (pow(r1, 2) - pow(r2, 2) + pow(beaconDistance, 2)) / (2 * beaconDistance);
  double h = sqrt(max(0.0, pow(r1, 2) - pow(a, 2)));

  // Find the intersection point coordinates
  double x3 = x1 + a * (x2 - x1) / beaconDistance;
  double y3 = y1 + a * (y2 - y1) / beaconDistance;

  // Calculate the two possible intersection points
  double x4_1 = x3 + h * (y2 - y1) / beaconDistance;
  double y4_1 = y3 - h * (x2 - x1) / beaconDistance;

  double x4_2 = x3 - h * (y2 - y1) / beaconDistance;
  double y4_2 = y3 + h * (x2 - x1) / beaconDistance;

  // Choose the most plausible intersection point
  Offset selectedPosition;
  
  if (prev != null) {
    // Choose the point closest to previous position
    double dist1 = sqrt(pow(x4_1 - prev.x, 2) + pow(y4_1 - prev.y, 2));
    double dist2 = sqrt(pow(x4_2 - prev.x, 2) + pow(y4_2 - prev.y, 2));
    
    if (dist1 < dist2) {
      selectedPosition = Offset(x4_1, y4_1);
    } else {
      selectedPosition = Offset(x4_2, y4_2);
    }
    
    // Apply slight smoothing
    double alpha = 0.7; // Higher weight to the new position for responsiveness
    double smoothX = alpha * selectedPosition.dx + (1 - alpha) * prev.x;
    double smoothY = alpha * selectedPosition.dy + (1 - alpha) * prev.y;
    selectedPosition = Offset(smoothX, smoothY);
  } else {
    // Choose the point within store boundaries if possible
    bool p1In = x4_1 >= 0 && x4_1 <= 20 && y4_1 >= 0 && y4_1 <= 10;
    bool p2In = x4_2 >= 0 && x4_2 <= 20 && y4_2 >= 0 && y4_2 <= 10;

    if (p1In && !p2In) {
      selectedPosition = Offset(x4_1, y4_1);
    } else if (!p1In && p2In) {
      selectedPosition = Offset(x4_2, y4_2);
    } else if (p1In && p2In) {
      // Both are in bounds, choose one at random for now
      selectedPosition = Random().nextBool() ? Offset(x4_1, y4_1) : Offset(x4_2, y4_2);
    } else {
      // Neither is in bounds, use weighted average
      double weight1 = 1.0 / max(0.5, r1);
      double weight2 = 1.0 / max(0.5, r2);
      double totalWeight = weight1 + weight2;
      
      double x = (x1 * weight1 + x2 * weight2) / totalWeight;
      double y = (y1 * weight1 + y2 * weight2) / totalWeight;
      
      selectedPosition = Offset(x.clamp(0.0, 20.0), y.clamp(0.0, 10.0));
    }
  }
  
  return selectedPosition;
}

// Multi-beacon positioning with more robust matrix solving
Offset multiBeaconPositioning(List<Map<String, dynamic>> beacons, CartPosition? prev) {
  try {
    // Use the modified multilateration approach for 3+ beacons
    List<List<double>> A = [];
    List<double> b = [];

    double x1 = beacons[0]["x"];
    double y1 = beacons[0]["y"];
    double r1 = beacons[0]["d"];

    for (int i = 1; i < beacons.length; i++) {
      double xi = beacons[i]["x"];
      double yi = beacons[i]["y"];
      double ri = beacons[i]["d"];

      A.add([2 * (xi - x1), 2 * (yi - y1)]);
      b.add((pow(xi, 2) - pow(x1, 2) + pow(yi, 2) - pow(y1, 2) + pow(r1, 2) - pow(ri, 2)).toDouble());
    }

    // Solve the system of equations
    List<double> position = solveLinearEquation(A, b);
    
    // Check if we got a valid solution
    if (position.length == 2) {
      double x = position[0].clamp(0.0, 20.0);
      double y = position[1].clamp(0.0, 10.0);
      
      // Apply smoothing with previous position if available
      if (prev != null) {
        double alpha = 0.5; // Equal weight to new and previous positions
        x = alpha * x + (1 - alpha) * prev.x;
        y = alpha * y + (1 - alpha) * prev.y;
      }
      
      return Offset(x, y);
    }
  } catch (e) {
    log.log('Error in multilateration: $e', level: custom_log.LogLevel.error);
  }

  // Fallback to improved weighted centroid if matrix solution fails
  return weightedCentroidPositioning(beacons, prev);
}
Offset weightedCentroidPositioning(List<Map<String, dynamic>> beacons, CartPosition? prev) {
  double totalWeight = 0;
  double weightedX = 0;
  double weightedY = 0;

  // Enhanced weight calculation giving higher weight to closer beacons
  for (var beacon in beacons) {
    double dist = beacon["d"];
    double rssi = beacon["rssi"];
    
    // Weight is higher for closer beacons and stronger signals
    double weight = 1.0 / max(0.5, pow(dist, 1.8));
    
    // Adjust weight by signal strength quality
    if (rssi > -65) {
      weight *= 1.5; // Boost weight for very strong signals
    } else if (rssi < -80) {
      weight *= 0.7; // Reduce weight for weak signals
    }

    weightedX += beacon["x"] * weight;
    weightedY += beacon["y"] * weight;
    totalWeight += weight;
  }

  // Calculate the weighted position
  double x = weightedX / totalWeight;
  double y = weightedY / totalWeight;
  
  // Apply smoothing with previous position if available
  if (prev != null) {
    double alpha = 0.4; // More weight to previous position for stability
    x = alpha * x + (1 - alpha) * prev.x;
    y = alpha * y + (1 - alpha) * prev.y;
  }
  
  // Clamp to store boundaries
  x = x.clamp(0.0, 20.0);
  y = y.clamp(0.0, 10.0);
  
  return Offset(x, y);
}


  Offset twoBeaconPosition(List<Map<String, dynamic>> beacons, String cartId) {
    var b1 = beacons[0];
    var b2 = beacons[1];

    double x1 = b1["x"];
    double y1 = b1["y"];
    double r1 = b1["d"];

    double x2 = b2["x"];
    double y2 = b2["y"];
    double r2 = b2["d"];

    CartPosition? prev = cartPositions[cartId];
    double beaconDistance = sqrt(pow(x2 - x1, 2) + pow(y2 - y1, 2));

    // Handle non-intersecting or contained circles
    if (beaconDistance > r1 + r2 || beaconDistance < (r1 - r2).abs()) {
      double weight1 = 1.0 / max(0.3, r1);
      double weight2 = 1.0 / max(0.3, r2);
      double totalWeight = weight1 + weight2;

      double x = (x1 * weight1 + x2 * weight2) / totalWeight;
      double y = (y1 * weight1 + y2 * weight2) / totalWeight;

      if (prev != null) {
        x = 0.6 * x + 0.4 * prev.x;
        y = 0.6 * y + 0.4 * prev.y;
      }
      return Offset(x, y);
    }

    // Calculate intersection points
    double a = (pow(r1, 2) - pow(r2, 2) + pow(beaconDistance, 2)) / (2 * beaconDistance);
    double h = sqrt(pow(r1, 2) - pow(a, 2));

    double x3 = x1 + a * (x2 - x1) / beaconDistance;
    double y3 = y1 + a * (y2 - y1) / beaconDistance;

    double x4_1 = x3 + h * (y2 - y1) / beaconDistance;
    double y4_1 = y3 - h * (x2 - x1) / beaconDistance;

    double x4_2 = x3 - h * (y2 - y1) / beaconDistance;
    double y4_2 = y3 + h * (x2 - x1) / beaconDistance;

    // Choose point based on previous position or store boundaries
    if (prev != null) {
      double dist1 = (pow(x4_1 - prev.x, 2) + pow(y4_1 - prev.y, 2)).toDouble();
      double dist2 = (pow(x4_2 - prev.x, 2) + pow(y4_2 - prev.y, 2)).toDouble();
      return dist1 < dist2 ? Offset(x4_1, y4_1) : Offset(x4_2, y4_2);
    }

    bool p1In = x4_1 >= 0 && x4_1 <= 20 && y4_1 >= 0 && y4_1 <= 10;
    bool p2In = x4_2 >= 0 && x4_2 <= 20 && y4_2 >= 0 && y4_2 <= 10;

    return p1In ? Offset(x4_1, y4_1) : Offset(x4_2, y4_2);
  }

  List<double> solveLinearEquation(List<List<double>> A, List<double> b) {
    try {
      List<List<double>> AT = List.generate(
          A[0].length, (i) => List.generate(A.length, (j) => A[j][i]));

      List<List<double>> ATA = List.generate(AT.length, (i) => List.generate(A[0].length, (j) {
            double sum = 0;
            for (int k = 0; k < A.length; k++) {
              sum += AT[i][k] * A[k][j];
            }
            return sum;
          }));

      List<List<double>> invATA = inverse2x2Matrix(ATA);
      if (invATA.isEmpty) return [];

      List<List<double>> invATA_AT = List.generate(
          invATA.length,
          (i) => List.generate(AT[0].length, (j) {
                double sum = 0;
                for (int k = 0; k < AT.length; k++) {
                  sum += invATA[i][k] * AT[k][j];
                }
                return sum;
              }));

      List<double> x = List.generate(invATA_AT.length, (i) {
        double sum = 0;
        for (int j = 0; j < b.length; j++) {
          sum += invATA_AT[i][j] * b[j];
        }
        return sum;
      });

      return x;
    } catch (e) {
      return [];
    }
  }

  List<List<double>> inverse2x2Matrix(List<List<double>> matrix) {
    if (matrix.length != 2 || matrix[0].length != 2) return [];

    double a = matrix[0][0];
    double b = matrix[0][1];
    double c = matrix[1][0];
    double d = matrix[1][1];

    double det = a * d - b * c;
    if (det.abs() < 1e-10) return [];

    double invDet = 1.0 / det;
    return [
      [d * invDet, -b * invDet],
      [-c * invDet, a * invDet]
    ];
  }

  Map<String, CartPosition> getCartPositions() => cartPositions;

  Future<void> startBackgroundConnections(List<String> macAddresses) async {
    if (_isConnecting) return;
    _isConnecting = true;

    compute(_connectDevicesInBackground, {
      'macAddresses': macAddresses,
      'logMessages': []
    }).then((result) {
      _isConnecting = false;

      List<String> connectedMacs = List<String>.from(result['connectedDevices']);
      List<String> logs = List<String>.from(result['logs']);

      _connectedDevices = connectedMacs;
      _connectedDevicesController.add(_connectedDevices);

      for (String logMsg in logs) {
        log.log(logMsg, level: custom_log.LogLevel.info);
      }
    });
  }

  Future<bool> isDeviceAlreadyPaired(String macAddress) async {
    try {
      ProcessResult result = await Process.run('bluetoothctl', ['info', macAddress]);
      String output = result.stdout.toString();
      return output.contains("Paired: yes");
    } catch (e) {
      log.log("Error checking if device is paired: $e", level: custom_log.LogLevel.error);
      return false;
    }
  }

  bool isDeviceConnected(String macAddress) {
    return _connectedDevices.contains(macAddress);
  }

  Future<void> connectToPairedDevices(List<String> macAddresses) async {
    if (_isConnecting) return;
    _isConnecting = true;

    compute(_connectPairedDevicesInBackground, {
      'macAddresses': macAddresses,
      'logMessages': []
    }).then((result) {
      _isConnecting = false;

      List<String> connectedMacs = List<String>.from(result['connectedDevices']);
      List<String> logs = List<String>.from(result['logs']);

      _connectedDevices = connectedMacs;
      _connectedDevicesController.add(_connectedDevices);

      for (String logMsg in logs) {
        log.log(logMsg, level: custom_log.LogLevel.info);
      }
    });
  }

  void dispose() {
    _connectedDevicesController.close();
    _positionUpdatesController.close();
    stopCartTracking();
  }
}

Future<Map<String, dynamic>> _connectDevicesInBackground(Map<String, dynamic> params) async {
  List<String> macAddresses = List<String>.from(params['macAddresses']);
  List<String> logs = List<String>.from(params['logMessages']);
  List<String> connectedDevices = [];

  for (String mac in macAddresses) {
    bool isPaired = await _isDevicePaired(mac, logs);

    bool connected = false;
    if (isPaired) {
      logs.add("Device $mac is already paired, attempting connection");
      connected = await _connectToDevice(mac, logs);
    } else {
      logs.add("Device $mac is not paired, attempting pairing and connection");
      connected = await _pairDeviceInBackground(mac, logs);
    }

    if (connected) {
      connectedDevices.add(mac);
    }

    await Future.delayed(Duration(seconds: 3));
  }

  return {
    'connectedDevices': connectedDevices,
    'logs': logs
  };
}

Future<Map<String, dynamic>> _connectPairedDevicesInBackground(Map<String, dynamic> params) async {
  List<String> macAddresses = List<String>.from(params['macAddresses']);
  List<String> logs = List<String>.from(params['logMessages']);
  List<String> connectedDevices = [];

  await _setupBluetooth(logs);

  for (String mac in macAddresses) {
    bool connected = await _connectToDevice(mac, logs);
    if (connected) {
      connectedDevices.add(mac);
    }
    await Future.delayed(Duration(seconds: 2));
  }

  return {
    'connectedDevices': connectedDevices,
    'logs': logs
  };
}

Future<bool> _isDevicePaired(String mac, List<String> logs) async {
  try {
    ProcessResult result = await Process.run('bluetoothctl', ['info', mac]);
    String output = result.stdout.toString();
    return output.contains("Paired: yes");
  } catch (e) {
    logs.add("Error checking if device is paired: $e");
    return false;
  }
}

Future<void> _setupBluetooth(List<String> logs) async {
  Process? process;

  try {
    process = await Process.start('bluetoothctl', []);

    process.stdout.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
      logs.add("BT Output: $line");
    });

    process.stdin.writeln('power on');
    await Future.delayed(Duration(seconds: 2));
    process.stdin.writeln('agent on');
    await Future.delayed(Duration(seconds: 1));
    process.stdin.writeln('default-agent');
    await Future.delayed(Duration(seconds: 1));
    process.stdin.writeln('exit');

    await process.exitCode;
  } catch (e) {
    logs.add("Error setting up Bluetooth: $e");
  } finally {
    process?.kill();
  }
}

Future<bool> _connectToDevice(String mac, List<String> logs) async {
  Process? process;
  bool isConnected = false;

  try {
    logs.add("Connecting to paired device $mac");

    process = await Process.start('bluetoothctl', []);

    process.stdout.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
      logs.add("BT Output: $line");

      if (line.contains("Connection successful")) {
        isConnected = true;
      }
    });

    process.stdin.writeln('connect $mac');
    await Future.delayed(Duration(seconds: 5));
    process.stdin.writeln('exit');

    ProcessResult checkResult = await Process.run('bluetoothctl', ['info', mac]);
    String output = checkResult.stdout.toString();

    if (output.contains("Connected: yes")) {
      logs.add("Device $mac is confirmed connected");
      isConnected = true;
    }

    return isConnected;
  } catch (e) {
    logs.add("Connection failed with exception: $e");
    return false;
  } finally {
    process?.kill();
  }
}

Future<bool> _pairDeviceInBackground(String mac, List<String> logs) async {
  Process? process;
  bool isConnected = false;

  try {
    logs.add("Starting Bluetooth pairing for $mac in background...");

    process = await Process.start('bluetoothctl', []);

    process.stdout.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
      logs.add("BT Output: $line");

      if (line.contains("Connection successful")) {
        isConnected = true;
      }
    });

    process.stdin.writeln('power on');
    await Future.delayed(Duration(seconds: 2));
    process.stdin.writeln('agent on');
    await Future.delayed(Duration(seconds: 1));
    process.stdin.writeln('default-agent');
    await Future.delayed(Duration(seconds: 1));
    process.stdin.writeln('scan on');

    await Future.delayed(Duration(seconds: 15));

    process.stdin.writeln('scan off');
    await Future.delayed(Duration(seconds: 2));

    process.stdin.writeln('pair $mac');
    await Future.delayed(Duration(seconds: 5));

    process.stdin.writeln('connect $mac');
    await Future.delayed(Duration(seconds: 5));

    process.stdin.writeln('trust $mac');
    await Future.delayed(Duration(seconds: 2));

    process.stdin.writeln('exit');

    ProcessResult checkProcess = await Process.run('bluetoothctl', ['info', mac]);
    String output = checkProcess.stdout.toString();

    if (output.contains("Connected: yes")) {
      logs.add("Device $mac is confirmed connected");
      isConnected = true;
    }

    return isConnected;
  } catch (e) {
    logs.add("Pairing failed with exception: $e");
    return false;
  } finally {
    process?.kill();
  }
}

class CartPosition {
  final String cartId;
  final double x;
  final double y;

  CartPosition({required this.cartId, required this.x, required this.y});
}