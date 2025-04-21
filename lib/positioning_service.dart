/*import 'dart:math';
import 'bluetooth_service.dart';
import 'logging_service.dart' as custom_log;
import 'dart:ui';

class PositioningService {
  final custom_log.LoggingService log;

  PositioningService({required this.log});

  Future<void> updateCartPositions(
      BluetoothService bluetoothService,
      Map<String, Offset> beaconPositions) async {
    try {
      var cartIds = bluetoothService.cartPositions.keys.toList();
      for (var cartId in cartIds) {
        var beacons = bluetoothService.getDetectedBeacons(cartId);
        var position = await calculatePosition(beacons, beaconPositions);
        if (position != null) {
          bluetoothService.cartPositions[cartId] = CartPosition(
            cartId: cartId,
            x: position.x,
            y: position.y,
          );
          log.log('Updated position for $cartId: (${position.x}, ${position.y})',
              level: custom_log.LogLevel.info);
        }
      }
    } catch (e) {
      log.log('Error updating cart positions: $e', level: custom_log.LogLevel.error);
    }
  }

  Future<Point?> calculatePosition(
      List<Beacon> beacons, Map<String, Offset> beaconPositions) async {
    try {
      if (beacons.length < 3) {
        log.log('Insufficient beacons for positioning', level: custom_log.LogLevel.warning);
        return null;
      }

      List<Map<String, dynamic>> distances = [];
      for (var beacon in beacons) {
        var beaconPos = beaconPositions[beacon.uuid];
        if (beaconPos != null) {
          double distance = _rssiToDistance(beacon.rssi);
          distances.add({
            'x': beaconPos.dx,
            'y': beaconPos.dy,
            'distance': distance,
          });
        }
      }

      if (distances.length < 3) {
        log.log('Insufficient valid beacons for trilateration',
            level: custom_log.LogLevel.warning);
        return null;
      }

      var p1 = distances[0];
      var p2 = distances[1];
      var p3 = distances[2];

      double x1 = p1['x'], y1 = p1['y'], r1 = p1['distance'];
      double x2 = p2['x'], y2 = p2['y'], r2 = p2['distance'];
      double x3 = p3['x'], y3 = p3['y'], r3 = p3['distance'];

      double A = 2 * (x2 - x1);
      double B = 2 * (y2 - y1);
      double C = r1 * r1 - r2 * r2 - x1 * x1 + x2 * x2 - y1 * y1 + y2 * y2;
      double D = 2 * (x3 - x2);
      double E = 2 * (y3 - y2);
      double F = r2 * r2 - r3 * r3 - x2 * x2 + x3 * x3 - y2 * y2 + y3 * y3;

      double x = (C * E - F * B) / (E * A - B * D);
      double y = (C * D - A * F) / (B * D - A * E);

      log.log('Calculated position: ($x, $y)', level: custom_log.LogLevel.info);
      return Point(x, y);
    } catch (e) {
      log.log('Error calculating position: $e', level: custom_log.LogLevel.error);
      return null;
    }
  }

  double _rssiToDistance(int rssi) {
    const double txPower = -59;
    const double n = 2.0;
    return pow(10, ((txPower - rssi) / (10 * n))).toDouble();
  }
}

class Point {
  final double x;
  final double y;

  Point(this.x, this.y);
}*/