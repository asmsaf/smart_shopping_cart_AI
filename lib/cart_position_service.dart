import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'database_helper.dart';
import 'api_service.dart';

class CartPositionService {
  final ApiService apiService;
  final DatabaseHelper dbHelper;
  final String cartSerialNumber;
  Timer? _positionUpdateTimer;
  
  late Map<String, Map<String, dynamic>> beaconLocations;
  final Completer<void> _initializationCompleter = Completer<void>();
  final Duration positionUpdateInterval = Duration(seconds: 5);
  final String pythonApiUrl = 'http://127.0.0.1:8001/beacons';
  final Duration scanTimeout = Duration(seconds: 2);

  CartPositionService({
    required this.apiService,
    required this.dbHelper,
    required this.cartSerialNumber,
  }) {
    _initialize().then((_) {
      _initializationCompleter.complete();
    }).catchError((e) {
      print('Error initializing beacon locations: $e');
      // Fallback to default positions
      beaconLocations = {
        "D54E": {"x": 19.5, "y": 1.0, "name": "Entrance"},
        "D5D7": {"x": 1.0, "y": 7.0, "name": "Produce Section"},
      };
      _initializationCompleter.complete();
    });
  }

  Future<void> get ready => _initializationCompleter.future;

  Future<void> _initialize() async {
    beaconLocations = await _loadBeaconLocations();
  }

  Future<Map<String, Map<String, dynamic>>> _loadBeaconLocations() async {
    try {
      final jsonPath = path.join('/home/asmsaf/drovver/json', 'beacon_positions.json');
      final file = File(jsonPath);
      
      if (!await file.exists()) {
        throw Exception('Beacon positions file not found at $jsonPath');
      }

      final contents = await file.readAsString();
      final jsonData = jsonDecode(contents) as Map<String, dynamic>;
      
      return jsonData.map((key, value) {
        return MapEntry(key, {
          'x': value['x']?.toDouble() ?? 0.0,
          'y': value['y']?.toDouble() ?? 0.0,
          'name': value['name']?.toString() ?? 'Unknown',
        });
      });
    } catch (e) {
      throw Exception('Failed to load beacon positions: $e');
    }
  }

  void startPositionUpdates() {
    sendPositionToServer();
    _positionUpdateTimer = Timer.periodic(positionUpdateInterval, (timer) {
      sendPositionToServer();
    });
  }

  void stopPositionUpdates() {
    _positionUpdateTimer?.cancel();
    _positionUpdateTimer = null;
  }

  Future<void> sendPositionToServer() async {
    try {
      await ready;
      final position = await getCurrentPosition();
      await apiService.updateCartPosition(
        cartSerialNumber: cartSerialNumber,
        x: position['x']!,
        y: position['y']!,
      );
      print('Cart position updated on server: $position');
    } catch (e) {
      print('Error sending position to server: $e');
    }
  }

  Future<Map<String, double>> getCurrentPosition() async {
    try {
      await ready;
      final beaconData = await _fetchBeaconData();
      final trilaterationData = _prepareTrilaterationData(beaconData);
      
      if (trilaterationData.points.length >= 3) {
        final position = _advancedTrilateration(
          trilaterationData.points, 
          trilaterationData.distances
        );
        return {'x': position.x, 'y': position.y};
      }
      return _fallbackPosition(
        trilaterationData.points,
        trilaterationData.distances
      );
    } catch (e) {
      print('Error in getCurrentPosition: $e');
      return {'x': 0, 'y': 0};
    }
  }

  Future<List<dynamic>> _fetchBeaconData() async {
    final response = await http.get(
      Uri.parse(pythonApiUrl),
      headers: {'Accept': 'application/json'},
    ).timeout(scanTimeout);

    if (response.statusCode != 200) {
      throw Exception('Beacon API failed with status ${response.statusCode}');
    }

    final data = jsonDecode(response.body);
    return data['beacons'] as List;
  }

  _TrilaterationData _prepareTrilaterationData(List<dynamic> beacons) {
    final points = <Point>[];
    final distances = <double>[];

    for (var beacon in beacons) {
      final String? uuid = beacon['uuid']?.toString();
      if (uuid != null && beaconLocations.containsKey(uuid)) {
        points.add(Point(
          beaconLocations[uuid]!['x'],
          beaconLocations[uuid]!['y'],
        ));
        distances.add((beacon['distance'] as num).toDouble());
      }
    }

    return _TrilaterationData(points, distances);
  }

  Point _advancedTrilateration(List<Point> points, List<double> distances) {
    List<List<double>> A = [];
    List<double> b = [];

    for (int i = 1; i < points.length; i++) {
      double x1 = points[0].x, y1 = points[0].y;
      double xi = points[i].x, yi = points[i].y;
      double r1 = distances[0], ri = distances[i];

      A.add([2 * (xi - x1), 2 * (yi - y1)]);
      b.add((pow(r1, 2) - pow(ri, 2) - pow(x1, 2) + pow(xi, 2) - pow(y1, 2) + pow(yi, 2)).toDouble());
    }

    try {
      final AT = _transpose(A);
      final ATA = _matrixMultiply(AT, A);
      final ATb = _matrixVectorMultiply(AT, b);
      
      final solution = _solveSystem(ATA, ATb);
      return Point(solution[0], solution[1]);
    } catch (e) {
      print('Trilateration failed, using fallback: $e');
      return _calculateCentroid(points);
    }
  }

  Map<String, double> _fallbackPosition(List<Point> points, List<double> distances) {
    if (points.isEmpty) return {'x': 0, 'y': 0};
    
    if (points.length == 1) {
      final randomOffset = Random().nextDouble() * 0.5;
      return {
        'x': points[0].x + distances[0] * (0.3 + randomOffset),
        'y': points[0].y + distances[0] * (0.3 + randomOffset),
      };
    } else {
      final totalWeight = distances[0] + distances[1];
      return {
        'x': (points[0].x * distances[1] + points[1].x * distances[0]) / totalWeight,
        'y': (points[0].y * distances[1] + points[1].y * distances[0]) / totalWeight,
      };
    }
  }

  // Helper methods
  List<List<double>> _transpose(List<List<double>> matrix) {
    return List.generate(
      matrix[0].length,
      (i) => List.generate(matrix.length, (j) => matrix[j][i]),
    );
  }

  List<List<double>> _matrixMultiply(List<List<double>> A, List<List<double>> B) {
    return List.generate(A.length, (i) {
      return List.generate(B[0].length, (j) {
        double sum = 0;
        for (int k = 0; k < A[0].length; k++) {
          sum += A[i][k] * B[k][j];
        }
        return sum;
      });
    });
  }

  List<double> _matrixVectorMultiply(List<List<double>> A, List<double> v) {
    return List.generate(A.length, (i) {
      double sum = 0;
      for (int j = 0; j < v.length; j++) {
        sum += A[i][j] * v[j];
      }
      return sum;
    });
  }

  List<double> _solveSystem(List<List<double>> A, List<double> b) {
    double a = A[0][0], b1 = A[0][1], c = b[0];
    double d = A[1][0], e = A[1][1], f = b[1];
    
    double det = a * e - b1 * d;
    if (det.abs() < 1e-6) throw Exception('Singular matrix');
    
    return [
      (e * c - b1 * f) / det,
      (a * f - d * c) / det,
    ];
  }

  Point _calculateCentroid(List<Point> points) {
    double x = 0, y = 0;
    for (var point in points) {
      x += point.x;
      y += point.y;
    }
    return Point(x / points.length, y / points.length);
  }
}

class Point {
  final double x;
  final double y;
  
  Point(this.x, this.y);
}

class _TrilaterationData {
  final List<Point> points;
  final List<double> distances;
  
  _TrilaterationData(this.points, this.distances);
}