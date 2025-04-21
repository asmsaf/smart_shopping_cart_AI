import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'dart:math';
import 'package:smart_shopping_cart/logging_service.dart' as custom_log; // Alias for logging
import 'dart:ui'; // Import for Offset

class BluetoothService {
  Map<String, CartPosition> cartPositions = {}; // Map of cart ID to position
  final custom_log.LoggingService log;
  late Map<String, Offset> beaconPositions; // Will be loaded from external JSON
  bool _isConnecting = false;
  List<String> _connectedDevices = [];
  StreamController<List<String>> _connectedDevicesController = StreamController<List<String>>.broadcast();

  // Stream to listen for connected devices
  Stream<List<String>> get connectedDevices => _connectedDevicesController.stream;

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  bool isScanning = false;

  // Define the external path to the JSON file
 
  String get _beaconFilePath => '${Directory.current.path}/drovver/beacon_positions.json';

  BluetoothService({required this.log}) {
    _loadBeaconPositions(); // Load positions when the service is created
  }

  // Load beacon positions from external JSON file
  Future<void> _loadBeaconPositions() async {
    try {
      final file = File(_beaconFilePath);
      if (await file.exists()) {
        final jsonString = await file.readAsString();
        final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
        beaconPositions = jsonMap.map((key, value) {
          return MapEntry(key, Offset(value['x'].toDouble(), value['y'].toDouble()));
        });
        log.log('Loaded ${beaconPositions.length} beacon positions from $_beaconFilePath', 
                level: custom_log.LogLevel.info);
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
  double estimateDistance(int rssi) {
    const int txPower = -59; // Calibrated at 1m, adjust as needed
    const double n = 2.0; // Path loss exponent, adjust for environment
    return pow(10, (txPower - rssi) / (10 * n)).toDouble();
  }

  // Update cart positions based on scan results
  void updateCartPositions(List<ScanResult> results) {
    Map<String, List<Map<String, dynamic>>> cartBeaconData = {};

    for (var result in results) {
      String cartId = result.device.id.id; // Adjust based on your cart identification
      double distance = estimateDistance(result.rssi);
      Offset? beaconPos = beaconPositions[result.device.id.id]; // Match beacon UUID

      if (beaconPos != null) {
        cartBeaconData.putIfAbsent(cartId, () => []);
        cartBeaconData[cartId]!.add({"x": beaconPos.dx, "y": beaconPos.dy, "d": distance});
      }
    }

    cartBeaconData.forEach((cartId, beacons) {
      if (beacons.length >= 3) {
        Offset? position = calculatePosition(beacons);
        if (position != null) {
          cartPositions[cartId] = CartPosition(cartId: cartId, x: position.dx, y: position.dy);
          log.log('Updated position for $cartId: (${position.dx}, ${position.dy})',
              level: custom_log.LogLevel.info);
        }
      }
    });
  }

  // Simplified trilateration (centroid method)
  Offset? calculatePosition(List<Map<String, dynamic>> beacons) {
    if (beacons.length < 3) return null;
    double x = beacons.map((b) => b["x"] as double).reduce((a, b) => a + b) / beacons.length;
    double y = beacons.map((b) => b["y"] as double).reduce((a, b) => a + b) / beacons.length;
    return Offset(x, y);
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