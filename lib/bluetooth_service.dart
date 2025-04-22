import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'dart:math';
import 'package:smart_shopping_cart/logging_service.dart' as custom_log; // Alias for logging
import 'dart:ui'; // Import for Offset
import 'main.dart' as globals;

class BluetoothService {
  Map<String, CartPosition> cartPositions = {}; // Map of cart ID to position
  final custom_log.LoggingService log;
  late Map<String, Offset> beaconPositions; // Will be loaded from external JSON
  bool _isConnecting = false;
  Map<String, int> cartLastSeen = {};
  List<String> _connectedDevices = [];
  StreamController<List<String>> _connectedDevicesController = StreamController<List<String>>.broadcast();

  // Stream to listen for connected devices
  Stream<List<String>> get connectedDevices => _connectedDevicesController.stream;

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  bool isScanning = false;

  // Define the external path to the JSON file
 
  String get _beaconFilePath => '${Directory.current.path}/drovver/json/beacon_positions.json';

  BluetoothService({required this.log}) {
    _loadBeaconPositions(); // Load positions when the service is created
  }

  // Load beacon positions from external JSON file
  Future<void> _loadBeaconPositions() async {
  try {
    final file = File(_beaconFilePath);
    if (await file.exists()) {
      final jsonString = await file.readAsString();
      log.log('Beacon positions JSON: $jsonString', level: custom_log.LogLevel.info);
      
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      beaconPositions = jsonMap.map((key, value) {
        return MapEntry(key, Offset(value['x'].toDouble(), value['y'].toDouble()));
      });
      
      log.log('Loaded ${beaconPositions.length} beacon positions from $_beaconFilePath', 
              level: custom_log.LogLevel.info);
      
      // Log all loaded beacon positions
      beaconPositions.forEach((key, value) {
        log.log('Beacon $key position: (${value.dx}, ${value.dy})',
               level: custom_log.LogLevel.info);
      });
    } else {
      log.log('Beacon positions file not found at $_beaconFilePath', 
              level: custom_log.LogLevel.error);
      beaconPositions = {}; // Fallback to empty map
    }
  } catch (e) {
    log.log('Error loading beacon positions: $e', level: custom_log.LogLevel.error);
    beaconPositions = {}; // Fallback to empty map on error
  }
}

  // Start continuous scanning for beacons
  void startCartTracking() async {
    if (isScanning) return;
    isScanning = true;
    log.log('Starting continuous cart tracking', level: custom_log.LogLevel.info);

    try {
      await FlutterBluePlus.startScan();
      _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        updateCartPositions(results);
      });
    } catch (e) {
      log.log('Error starting scan: $e', level: custom_log.LogLevel.error);
      isScanning = false;
    }
  }

  // Stop scanning
  void stopCartTracking() async {
    if (!isScanning) return;
    isScanning = false;
    await FlutterBluePlus.stopScan();
    _scanSubscription?.cancel();
    _scanSubscription = null;
    log.log('Stopped cart tracking', level: custom_log.LogLevel.info);
  }

  // Estimate distance from RSSI (simplified)
 // More accurate distance estimation with calibration parameters
double estimateDistance(int rssi, {int? txPower, String? beaconId}) {
  // Calibration data for specific beacons
  final beaconCalibration = {
    // Example: 'beacon1': {'txPower': -59, 'pathLoss': 2.2, 'offset': 0.0}
  };
  
  // Use beacon-specific calibration if available
  final calibration = beaconCalibration[beaconId] ?? {};
  final effectiveTxPower = calibration['txPower'] ?? txPower ?? -59;
  final pathLoss = calibration['pathLoss'] ?? 2.2;
  final offset = calibration['offset'] ?? 0.0;
  
  // Filter extreme RSSI values
  final filteredRssi = rssi.clamp(-100, -30).toDouble();
  
  // Calculate distance with calibration
  final distance = pow(10, (effectiveTxPower - filteredRssi) / (10 * pathLoss)).toDouble();
  
  return (distance + offset).clamp(0.5, 25.0);
}

// Store RSSI readings history for each beacon to filter noise
Map<String, List<int>> rssiHistory = {};
final int maxRssiHistorySize = 5;  // Keep last 5 readings

  // Update cart positions based on scan results
  void updateCartPositions(List<ScanResult> results) {
  // Group scan results by cart ID
  Map<String, List<Map<String, dynamic>>> cartBeaconData = {};
  String cartId = globals.cartSerialNumber ?? 'this-cart';
  
  // Update RSSI history and filter noise
  for (var result in results) {
    String deviceId = result.device.id.id;
    Offset? beaconPos = beaconPositions[deviceId];
    
    // Skip if we don't recognize this beacon
    if (beaconPos == null) continue;
    
    // Update RSSI history for this beacon
    String historyKey = '$cartId-$deviceId';
    rssiHistory.putIfAbsent(historyKey, () => []);
    rssiHistory[historyKey]!.add(result.rssi);
    
    // Keep only the most recent readings
    if (rssiHistory[historyKey]!.length > maxRssiHistorySize) {
      rssiHistory[historyKey]!.removeAt(0);
    }
    
    // Calculate median RSSI to reduce noise
    List<int> sortedRssi = List.from(rssiHistory[historyKey]!)..sort();
    int medianRssi = sortedRssi[sortedRssi.length ~/ 2];
    
    // Estimate distance using the filtered RSSI
    double distance = estimateDistance(medianRssi, beaconId: deviceId);
    
    // Store beacon data for this cart
    cartBeaconData.putIfAbsent(cartId, () => []);
    cartBeaconData[cartId]!.add({
      "beaconId": deviceId,
      "x": beaconPos.dx,
      "y": beaconPos.dy,
      "d": distance,
      "rssi": medianRssi
    });
  }
  
  // Calculate position for the cart
  cartBeaconData.forEach((cartId, beacons) {
    // Sort beacons by signal strength (strongest first)
    beacons.sort((a, b) => (b["rssi"] as int).compareTo(a["rssi"] as int));
    
    // Need at least 2 beacons for positioning
    if (beacons.length >= 2) {
      // Improved position calculation
      try {
        Offset? newPosition = calculateBetterPosition(beacons, cartId);
        if (newPosition != null) {
          // Apply smoothing with previous position if available
          if (cartPositions.containsKey(cartId)) {
            CartPosition prev = cartPositions[cartId]!;
            double alpha = 0.3; // Smoothing factor
            double x = alpha * newPosition.dx + (1 - alpha) * prev.x;
            double y = alpha * newPosition.dy + (1 - alpha) * prev.y;
            cartPositions[cartId] = CartPosition(cartId: cartId, x: x, y: y);
          } else {
            cartPositions[cartId] = CartPosition(
              cartId: cartId, 
              x: newPosition.dx, 
              y: newPosition.dy
            );
          }
          
          log.log('Updated position for $cartId: (${cartPositions[cartId]!.x.toStringAsFixed(2)}, ${cartPositions[cartId]!.y.toStringAsFixed(2)})',
              level: custom_log.LogLevel.info);
        }
      } catch (e) {
        log.log('Error calculating position: $e', level: custom_log.LogLevel.error);
      }
    }
  });
}
Offset? calculateBetterPosition(List<Map<String, dynamic>> beacons, String cartId) {
  // Handle the case with exactly 2 beacons (most common for your setup)
  if (beacons.length == 2) {
    return twoBeaconPosition(beacons, cartId);
  } 
  // Handle more beacons if available
  else if (beacons.length > 2) {
    return multiBeaconPosition(beacons, cartId);
  }
  // Fall back to single beacon rough estimate
  else if (beacons.length == 1) {
    var beacon = beacons[0];
    // Simple approach - assume we're at distance d from the beacon
    // at a random angle (or use historical angle if available)
    double distance = beacon["d"];
    double angle;
    
    // Try to use previous position to estimate angle
    if (cartPositions.containsKey(cartId)) {
      var prev = cartPositions[cartId]!;
      double beaconX = beacon["x"];
      double beaconY = beacon["y"];
      angle = atan2(prev.y - beaconY, prev.x - beaconX);
    } else {
      // Random angle if no history
      angle = Random().nextDouble() * 2 * pi;
    }
    
    return Offset(
      beacon["x"] + distance * cos(angle),
      beacon["y"] + distance * sin(angle)
    );
  }
  
  return null; // No beacons available
}
// Specialized algorithm for exactly two beacons
Offset twoBeaconPosition(List<Map<String, dynamic>> beacons, String cartId) {
  var b1 = beacons[0];
  var b2 = beacons[1];
  
  double x1 = b1["x"];
  double y1 = b1["y"];
  double r1 = b1["d"];
  
  double x2 = b2["x"];
  double y2 = b2["y"];
  double r2 = b2["d"];
  
  // Get previous position if available
  CartPosition? prev = cartPositions[cartId];
  
  // Calculate the distance between beacons
  double beaconDistance = sqrt(pow(x2 - x1, 2).toDouble() + pow(y2 - y1, 2).toDouble());
  
  // Check for impossible geometry
  if (beaconDistance > r1 + r2) {
    // Circles don't intersect - they're too far apart
    // Use a point along the line connecting the beacons
    double ratio = r1 / (r1 + r2);
    double x = x1 + (x2 - x1) * ratio;
    double y = y1 + (y2 - y1) * ratio;
    
    // If we have a previous position, blend it with the new estimate
    if (prev != null) {
      return Offset(
        0.5 * x + 0.5 * prev.x,
        0.5 * y + 0.5 * prev.y
      );
    }
    return Offset(x, y);
  }
  else if (beaconDistance < (r1 - r2).abs()) {
    // One circle is inside the other - use a weighted position
    double weight1 = 1.0 / r1;
    double weight2 = 1.0 / r2;
    double totalWeight = weight1 + weight2;
    
    double x = (x1 * weight1 + x2 * weight2) / totalWeight;
    double y = (y1 * weight1 + y2 * weight2) / totalWeight;
    
    // Blend with previous position if available
    if (prev != null) {
      return Offset(
        0.5 * x + 0.5 * prev.x,
        0.5 * y + 0.5 * prev.y
      );
    }
    return Offset(x, y);
  }
  
  // Standard case - circles intersect at two points
  // Find the two intersection points using the circle equation
  double a = (pow(r1, 2).toDouble() - pow(r2, 2).toDouble() + pow(beaconDistance, 2).toDouble()) / 
            (2 * beaconDistance);
  
  // Check if the equation is solvable
  if (pow(r1, 2).toDouble() < pow(a, 2).toDouble()) {
    // Fall back to weighted position
    double weight1 = 1.0 / r1;
    double weight2 = 1.0 / r2;
    double totalWeight = weight1 + weight2;
    
    double x = (x1 * weight1 + x2 * weight2) / totalWeight;
    double y = (y1 * weight1 + y2 * weight2) / totalWeight;
    
    return Offset(x, y);
  }
  
  double h = sqrt(pow(r1, 2).toDouble() - pow(a, 2).toDouble());
  
  // Find the point that is distance a from b1 along the line from b1 to b2
  double x3 = x1 + a * (x2 - x1) / beaconDistance;
  double y3 = y1 + a * (y2 - y1) / beaconDistance;
  
  // Find the two possible intersection points
  double x4_1 = x3 + h * (y2 - y1) / beaconDistance;
  double y4_1 = y3 - h * (x2 - x1) / beaconDistance;
  
  double x4_2 = x3 - h * (y2 - y1) / beaconDistance;
  double y4_2 = y3 + h * (x2 - x1) / beaconDistance;
  
  // Choose the right intersection point
  // If we have previous position, choose the closest one
  if (prev != null) {
    double dist1 = pow(x4_1 - prev.x, 2).toDouble() + pow(y4_1 - prev.y, 2).toDouble();
    double dist2 = pow(x4_2 - prev.x, 2).toDouble() + pow(y4_2 - prev.y, 2).toDouble();
    
    if (dist1 < dist2) {
      return Offset(x4_1, y4_1);
    } else {
      return Offset(x4_2, y4_2);
    }
  }
  
  // Without previous position, choose the point that makes more sense
  // (e.g., inside store boundaries if you have that info)
  // For now, just pick the first point
  return Offset(x4_1, y4_1);
}

// Algorithm for 3+ beacons using least squares
Offset multiBeaconPosition(List<Map<String, dynamic>> beacons, String cartId) {
  // Initialize matrices for least squares calculation
  List<List<double>> A = [];
  List<double> b = [];
  
  // Take first beacon as reference
  double x1 = beacons[0]["x"];
  double y1 = beacons[0]["y"];
  double r1 = beacons[0]["d"];
  
  for (int i = 1; i < beacons.length; i++) {
    double xi = beacons[i]["x"];
    double yi = beacons[i]["y"];
    double ri = beacons[i]["d"];
    
    A.add([2 * (xi - x1), 2 * (yi - y1)]);
    b.add(pow(xi, 2).toDouble() - pow(x1, 2).toDouble() + 
          pow(yi, 2).toDouble() - pow(y1, 2).toDouble() + 
          pow(r1, 2).toDouble() - pow(ri, 2).toDouble());
  }
  
  // For 2x2 matrix, directly solve
  if (A.length == 2 && A[0].length == 2) {
    double det = A[0][0] * A[1][1] - A[0][1] * A[1][0];
    if (det.abs() > 1e-6) {
      double invDet = 1.0 / det;
      double x = (A[1][1] * b[0] - A[0][1] * b[1]) * invDet;
      double y = (A[0][0] * b[1] - A[1][0] * b[0]) * invDet;
      return Offset(x, y);
    }
  }
  
  // Get previous position
  CartPosition? prev = cartPositions[cartId];
  if (prev != null) {
    // Weighted average of beacon positions
    double totalWeight = 0;
    double weightedX = 0;
    double weightedY = 0;
    
    for (var beacon in beacons) {
      double dist = beacon["d"];
      double weight = 1.0 / max(0.5, dist);
      
      weightedX += beacon["x"] * weight;
      weightedY += beacon["y"] * weight;
      totalWeight += weight;
    }
    
    double x = weightedX / totalWeight;
    double y = weightedY / totalWeight;
    
    // Blend with previous position
    return Offset(
      0.6 * x + 0.4 * prev.x,
      0.6 * y + 0.4 * prev.y
    );
  }
  
  // Fallback to weighted centroid
  double totalWeight = 0;
  double weightedX = 0;
  double weightedY = 0;
  
  for (var beacon in beacons) {
    double dist = beacon["d"];
    double weight = 1.0 / max(0.5, pow(dist, 2).toDouble());
    
    weightedX += beacon["x"] * weight;
    weightedY += beacon["y"] * weight;
    totalWeight += weight;
  }
  
  return Offset(weightedX / totalWeight, weightedY / totalWeight);
}
  // Simplified trilateration (centroid method)
  // Fixed version of calculatePosition method
Offset? calculatePosition(List<Map<String, dynamic>> beacons) {
  if (beacons.length < 2) {
    // Need at least 2 beacons for reasonable positioning
    if (beacons.length == 1) {
      // Very rough estimate with just one beacon
      Map<String, dynamic> beacon = beacons.first;
      double angle = Random().nextDouble() * 2 * pi; // Random angle
      double x = beacon["x"] + beacon["d"] * cos(angle);
      double y = beacon["y"] + beacon["d"] * sin(angle);
      return Offset(x, y);
    }
    return null;
  }

  // With 2+ beacons, we can do proper trilateration
  String cartId = beacons.first["cartId"] as String;
  CartPosition? previousPosition = cartPositions[cartId];
  
  if (beacons.length == 2) {
    // Two-beacon positioning using circle intersection
    var b1 = beacons[0];
    var b2 = beacons[1];
    
    double x1 = b1["x"];
    double y1 = b1["y"];
    double r1 = b1["d"];
    
    double x2 = b2["x"];
    double y2 = b2["y"];
    double r2 = b2["d"];
    
    // Distance between beacon centers
    double d = sqrt(pow(x2 - x1, 2).toDouble() + pow(y2 - y1, 2).toDouble());
    
    // Check if circles are separate, contained, or intersecting
    if (d > r1 + r2 || d < (r1 - r2).abs()) {
      // Circles don't intersect properly, use previous position with adjustment
      if (previousPosition != null) {
        return Offset(previousPosition.x, previousPosition.y);
      } else {
        // Best guess: point on line between beacons
        double ratio = r1 / (r1 + r2);
        double x = x1 + (x2 - x1) * ratio;
        double y = y1 + (y2 - y1) * ratio;
        return Offset(x, y);
      }
    }
    
    // Calculate intersection points
    double a = (pow(r1, 2).toDouble() - pow(r2, 2).toDouble() + pow(d, 2).toDouble()) / (2 * d);
    double h = sqrt(pow(r1, 2).toDouble() - pow(a, 2).toDouble());
    
    // Find point P2 (midpoint)
    double x3 = x1 + a * (x2 - x1) / d;
    double y3 = y1 + a * (y2 - y1) / d;
    
    // Find both intersection points
    double x4_1 = x3 + h * (y2 - y1) / d;
    double y4_1 = y3 - h * (x2 - x1) / d;
    
    double x4_2 = x3 - h * (y2 - y1) / d;
    double y4_2 = y3 + h * (x2 - x1) / d;
    
    // Choose the most likely intersection point
    Offset point1 = Offset(x4_1, y4_1);
    Offset point2 = Offset(x4_2, y4_2);
    
    // If we have previous position, choose the point closest to it
    if (previousPosition != null) {
      Offset prevPoint = Offset(previousPosition.x, previousPosition.y);
      double dist1 = (point1 - prevPoint).distance;
      double dist2 = (point2 - prevPoint).distance;
      
      return dist1 < dist2 ? point1 : point2;
    } else {
      // Otherwise pick a point based on environment (e.g., within store boundaries)
      // For simplicity, just return the first point
      return point1;
    }
  } else {
    // 3+ beacons: Use least squares trilateration
    // This is more accurate with more beacons
    
    // Initialize matrices for least squares calculation
    List<List<double>> A = [];
    List<double> b = [];
    
    // Take first beacon as reference
    double x1 = beacons[0]["x"];
    double y1 = beacons[0]["y"];
    double r1 = beacons[0]["d"];
    
    for (int i = 1; i < beacons.length; i++) {
      double xi = beacons[i]["x"];
      double yi = beacons[i]["y"];
      double ri = beacons[i]["d"];
      
      A.add([2 * (xi - x1), 2 * (yi - y1)]);
      b.add(pow(xi, 2).toDouble() - pow(x1, 2).toDouble() + 
            pow(yi, 2).toDouble() - pow(y1, 2).toDouble() + 
            pow(r1, 2).toDouble() - pow(ri, 2).toDouble());
    }
    
    // Solve using pseudoinverse (A^T * A)^-1 * A^T * b
    List<double> position = solveLinearEquation(A, b);
    
    if (position.length == 2) {
      double x = position[0];
      double y = position[1];
      
      // Apply Kalman filtering if we have previous position
      if (previousPosition != null) {
        // Determine trust factor based on measurement quality
        double trustFactor = min(0.7, 0.5 + beacons.length * 0.05);
        
        x = trustFactor * x + (1 - trustFactor) * previousPosition.x;
        y = trustFactor * y + (1 - trustFactor) * previousPosition.y;
      }
      
      return Offset(x, y);
    }
  }
  
  // Fallback: weighted centroid (less accurate)
  double totalWeight = 0;
  double weightedX = 0;
  double weightedY = 0;

  for (var beacon in beacons) {
    // Use inverse square for weighting
    double distance = beacon["d"] as double;
    double weight = 1.0 / max(0.5, pow(distance, 2).toDouble()); 
    
    weightedX += (beacon["x"] as double) * weight;
    weightedY += (beacon["y"] as double) * weight;
    totalWeight += weight;
  }

  // Calculate the weighted average position
  double x = weightedX / totalWeight;
  double y = weightedY / totalWeight;
  
  // Apply filtering if the cart was previously tracked
  if (previousPosition != null) {
    x = 0.6 * x + 0.4 * previousPosition.x;
    y = 0.6 * y + 0.4 * previousPosition.y;
  }
  
  return Offset(x, y);
}

List<double> solveLinearEquation(List<List<double>> A, List<double> b) {
  try {
    // Calculate A^T (transpose)
    List<List<double>> AT = List.generate(A[0].length, (i) => 
      List.generate(A.length, (j) => A[j][i]));
    
    // Calculate A^T * A
    List<List<double>> ATA = List.generate(AT.length, (i) => 
      List.generate(A[0].length, (j) {
        double sum = 0;
        for (int k = 0; k < A.length; k++) {
          sum += AT[i][k] * A[k][j];
        }
        return sum;
      }));
    
    // Calculate (A^T * A)^-1
    List<List<double>> invATA = inverse2x2Matrix(ATA);
    if (invATA.isEmpty) return [];
    
    // Calculate (A^T * A)^-1 * A^T
    List<List<double>> invATA_AT = List.generate(invATA.length, (i) => 
      List.generate(AT[0].length, (j) {
        double sum = 0;
        for (int k = 0; k < AT.length; k++) {
          sum += invATA[i][k] * AT[k][j];
        }
        return sum;
      }));
    
    // Calculate (A^T * A)^-1 * A^T * b
    List<double> x = List.generate(invATA_AT.length, (i) {
      double sum = 0;
      for (int j = 0; j < b.length; j++) {
        sum += invATA_AT[i][j] * b[j];
      }
      return sum;
    });
    
    return x;
  } catch (e) {
    return []; // Return empty list on error
  }
}
// Helper method to calculate inverse of 2x2 matrix
List<List<double>> inverse2x2Matrix(List<List<double>> matrix) {
  if (matrix.length != 2 || matrix[0].length != 2) {
    return []; // Return empty for non-2x2 matrix
  }
  
  double a = matrix[0][0];
  double b = matrix[0][1];
  double c = matrix[1][0];
  double d = matrix[1][1];
  
  double det = a * d - b * c;
  if (det.abs() < 1e-10) {
    // Singular matrix
    return [];
  }
  
  double invDet = 1.0 / det;
  return [
    [d * invDet, -b * invDet],
    [-c * invDet, a * invDet]
  ];
}

  // Getter for cart positions
  Map<String, CartPosition> getCartPositions() => cartPositions;

  // Start Bluetooth connections in background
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

  // Check if a device is already paired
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

  // Check if a device is connected
  bool isDeviceConnected(String macAddress) {
    return _connectedDevices.contains(macAddress);
  }

  // Directly connect to already paired devices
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

  // Close resources
  void dispose() {
    _connectedDevicesController.close();
    stopCartTracking();
  }
}

// Background worker function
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

// Background worker for connecting to already paired devices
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

// Check if a device is already paired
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

// Set up Bluetooth for operations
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

// Connect to an already paired device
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