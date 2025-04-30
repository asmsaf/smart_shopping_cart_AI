import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'logging_service.dart';
import 'main.dart' as globals;

class BluetoothService {
  late Map<String, Offset> beaconPositions;
  Map<String, Offset> productPositions = {}; // Store product coordinates
  bool _isConnecting = false;
  Map<String, int> cartLastSeen = {};
  List<String> _connectedDevices = [];
  final LoggingService log = LoggingService();
  StreamController<List<String>> _connectedDevicesController =
      StreamController<List<String>>.broadcast();
  bool isScanning = false;
  // API properties
  final String _apiUrl = "http://localhost:8001/beacons";
  Timer? _pollingTimer;
  final Map<String, CartPosition> _cartPositions = {};
  Map<String, CartPosition> get cartPositions => _cartPositions;
  late StreamController<Map<String, CartPosition>> _positionController;
  // Store dimensions
  static const double storeWidthMeters = 20.0;
  static const double storeHeightMeters = 10.0;
  final Map<String, String> _nearestBeacons = {};
  final Map<String, double> _cartToBeaconDistances = {};

  BluetoothService() {
    beaconPositions = {};
    _positionController = StreamController<Map<String, CartPosition>>.broadcast();
    loadBeaconPositions();
    loadProductPositions();
  }

  Future<void> loadBeaconPositions() async {
    try {
      final file = File('assets/data/beacon_positions.json');
      if (await file.exists()) {
        final jsonString = await file.readAsString();
        final jsonData = jsonDecode(jsonString);
        beaconPositions = {};
        jsonData.forEach((beaconId, data) {
          beaconPositions[beaconId] = Offset(
            data['x'].toDouble(),
            data['y'].toDouble(),
          );
        });
        log.log('Loaded ${beaconPositions.length} beacon positions: $beaconPositions', level: LogLevel.info);
      } else {
        log.log('Beacon positions file not found, using defaults', level: LogLevel.warning);
        _initializeDefaultBeacons();
      }
    } catch (e) {
      log.log('Error loading beacon positions: $e', level: LogLevel.error);
      _initializeDefaultBeacons();
    }
  }

  Future<void> loadProductPositions() async {
    try {
      final file = File('assets/data/product_positions.json');
      if (await file.exists()) {
        final jsonString = await file.readAsString();
        final jsonData = jsonDecode(jsonString);
        productPositions = {};
        jsonData.forEach((productId, data) {
          productPositions[productId] = Offset(
            data['x'].toDouble(),
            data['y'].toDouble(),
          );
        });
        log.log('Loaded ${productPositions.length} product positions: $productPositions', level: LogLevel.info);
      } else {
        log.log('Product positions file not found, using defaults', level: LogLevel.warning);
        _initializeDefaultProducts();
      }
    } catch (e) {
      log.log('Error loading product positions: $e', level: LogLevel.error);
      _initializeDefaultProducts();
    }
  }

  void _initializeDefaultBeacons() {
    beaconPositions = {
      'CP28-D5D7- living': Offset(1.0, 7.0),
      'CP28-D54E- sleeping': Offset(19.5, 1.0),
    };
    log.log('Initialized default beacon positions: $beaconPositions', level: LogLevel.info);
  }

  void _initializeDefaultProducts() {
    productPositions = {
      'milk': Offset(5.0, 5.0),
      'bread': Offset(10.0, 3.0),
    };
    log.log('Initialized default product positions: $productPositions', level: LogLevel.info);
  }

  Map<String, dynamic> getNearestBeacon(String cartId) {
    if (_cartPositions.containsKey(cartId) && beaconPositions.isNotEmpty) {
      final cartPos = _cartPositions[cartId]!;
      String? nearestBeaconId;
      double minDistance = double.infinity;

      for (final beacon in beaconPositions.entries) {
        final distance = sqrt(
          pow(cartPos.x - beacon.value.dx, 2) + pow(cartPos.y - beacon.value.dy, 2),
        );
        if (distance < minDistance) {
          minDistance = distance;
          nearestBeaconId = beacon.key;
        }
      }

      return {
        'beaconId': nearestBeaconId,
        'distance': minDistance,
      };
    }
    return {'beaconId': null, 'distance': null};
  }

CartPosition? _trilaterateCartPosition(List<dynamic> beacons, String cartId) {
  // Weighted average calculation
  double xSum = 0.0, ySum = 0.0, weightSum = 0.0;
  
  for (var beacon in beacons) {
    final distance = beacon['distance']?.toDouble();
    final position = beacon['position'];
    final weight = 1 / max(distance, 0.1); // Closer beacons have more weight
    
    xSum += position['x'] * weight;
    ySum += position['y'] * weight;
    weightSum += weight;
  }
  
  double x = xSum / weightSum;
  double y = ySum / weightSum;
  
  return CartPosition(cartId: cartId, x: x, y: y);
}

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(Duration(seconds: 2), (_) =>_fetchBeaconData());
  }

  Future<void> _fetchBeaconData() async {
    try {
      final response = await http.get(Uri.parse(_apiUrl)).timeout(Duration(seconds: 5));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        log.log('Fetched beacon data: ${response.body}', level: LogLevel.debug);
        _processBeaconData(data);
      } else {
        log.log('API error: status ${response.statusCode}, body: ${response.body}', level: LogLevel.error);
      }
    } catch (e) {
      log.log('Error fetching beacon data: $e', level: LogLevel.error);
    }
  }

  void _processBeaconData(Map<String, dynamic> data) {
    log.log('Processing data for cart: ${globals.cartSerialNumber ?? "null"}', level: LogLevel.debug);
    final List<dynamic> beacons = data['beacons'] ?? [];

    // Update beacon positions
    for (final beacon in beacons) {
      final beaconId = beacon['id']?.toString();
      if (beaconId != null) {
        final position = beacon['position'];
        if (position != null) {
          final x = position['x']?.toDouble() ?? 0.0;
          final y = position['y']?.toDouble() ?? 0.0;
          beaconPositions[beaconId] = Offset(x, y);
          log.log('Updated beacon $beaconId position: ($x, $y)', level: LogLevel.debug);
        }
      }
    }
    log.log('Updated ${beaconPositions.length} beacon positions', level: LogLevel.debug);

    // Compute cart position
    final Map<String, CartPosition> newPositions = {};
    if (beacons.isNotEmpty && globals.cartSerialNumber?.isNotEmpty == true) {
      log.log('Attempting trilateration with ${beacons.length} beacons', level: LogLevel.debug);
      final cartPosition = _trilaterateCartPosition(beacons, globals.cartSerialNumber!);
      if (cartPosition != null && cartPosition.x > 0 && cartPosition.y > 0) {
        newPositions[globals.cartSerialNumber!] = cartPosition;
        final nearest = getNearestBeacon(globals.cartSerialNumber!);
        _nearestBeacons[globals.cartSerialNumber!] = nearest['beaconId']?.toString() ?? 'unknown';
        _cartToBeaconDistances[globals.cartSerialNumber!] = nearest['distance']?.toDouble() ?? 0.0;
        log.log('Trilaterated cart ${globals.cartSerialNumber} at (${cartPosition.x}, ${cartPosition.y}), nearest: ${_nearestBeacons[globals.cartSerialNumber!]}, distance: ${_cartToBeaconDistances[globals.cartSerialNumber!]}', level: LogLevel.info);
      } else {
        newPositions[globals.cartSerialNumber!] = CartPosition(
          cartId: globals.cartSerialNumber!,
          x: 5.0,
          y: 3.0,
        );
        _nearestBeacons[globals.cartSerialNumber!] = 'unknown';
        _cartToBeaconDistances[globals.cartSerialNumber!] = 0.0;
        log.log('Trilateration failed, using fallback position (5.0, 3.0) for ${globals.cartSerialNumber}', level: LogLevel.warning);
      }
    } else {
      log.log('Cannot compute cart position: ${beacons.isEmpty ? 'No beacons' : ''}${globals.cartSerialNumber?.isEmpty ?? true ? 'No cartSerialNumber' : ''}', level: LogLevel.error);
    }

    if (newPositions.isNotEmpty) {
      _cartPositions.addAll(newPositions);
      _positionController.add(Map.from(_cartPositions));
      log.log('Broadcasted cart positions: $_cartPositions', level: LogLevel.info);
    } else {
      log.log('No cart positions to broadcast', level: LogLevel.error);
    }
  }

  void startCartTracking() {
    if (_positionController.isClosed) {
      _positionController = StreamController<Map<String, CartPosition>>.broadcast();
    }
    log.log('Starting cart tracking for: ${globals.cartSerialNumber ?? "null"}', level: LogLevel.info);
    //_startPolling();
  }

  void stopCartTracking() {
    _pollingTimer?.cancel();
    log.log('Stopped cart tracking', level: LogLevel.info);
  }

  Future<void> startBackgroundConnections(List<String> macAddresses) async {
    if (_isConnecting) return;
    _isConnecting = true;
    try {
      // Placeholder for Bluetooth connection logic
      log.log('Starting background connections for $macAddresses', level: LogLevel.debug);
      await Future.delayed(Duration(seconds: 1)); // Simulate async work
      _connectedDevices = macAddresses;
      _connectedDevicesController.add(_connectedDevices);
    } catch (e) {
      log.log('Error in startBackgroundConnections: $e', level: LogLevel.error);
    } finally {
      _isConnecting = false;
    }
  }

  Future<bool> isDeviceAlreadyPaired(String macAddress) async {
    try {
      // Placeholder for checking paired status
      log.log('Checking if $macAddress is paired', level: LogLevel.debug);
      return false;
    } catch (e) {
      log.log('Error checking paired status for $macAddress: $e', level: LogLevel.error);
      return false;
    }
  }

  bool isDeviceConnected(String macAddress) {
    return _connectedDevices.contains(macAddress);
  }

  Future<void> connectToPairedDevices(List<String> macAddresses) async {
    if (_isConnecting) return;
    _isConnecting = true;
    try {
      // Placeholder for connecting to paired devices
      log.log('Connecting to paired devices: $macAddresses', level: LogLevel.debug);
      await Future.delayed(Duration(seconds: 1)); // Simulate async work
      _connectedDevices = macAddresses;
      _connectedDevicesController.add(_connectedDevices);
    } catch (e) {
      log.log('Error in connectToPairedDevices: $e', level: LogLevel.error);
    } finally {
      _isConnecting = false;
    }
  }

  void dispose() {
    _pollingTimer?.cancel();
    _positionController.close();
    _connectedDevicesController.close();
    log.log('BluetoothService disposed', level: LogLevel.info);
  }

  Stream<Map<String, CartPosition>> get positionUpdates => _positionController.stream;
}

class CartPosition {
  final String cartId;
  final double x;
  final double y;

  CartPosition({
    required this.cartId,
    required this.x,
    required this.y,
  });

  @override
  String toString() => 'CartPosition(cartId: $cartId, x: $x, y: $y)';
}