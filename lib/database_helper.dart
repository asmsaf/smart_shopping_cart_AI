import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:intl/intl.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  static Database? _database;

  factory DatabaseHelper() => _instance;

  DatabaseHelper._internal();
// Initialize sqflite_ffi for Linux
  Future<void> initDatabaseFfi() async {
    // Initialize FFI
    sqfliteFfiInit();
    // Change the default factory
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    String path = join(await getDatabasesPath(), 'cart_database.db');
    print("Database path: $path");
    return await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tblcart_info(
        code INTEGER PRIMARY KEY AUTOINCREMENT,
        code_cart TEXT,
        code_store INTEGER,
        tax_percent REAL,
        code_unit_weight TINYINT,
        software_version VARCHAR(10),
        date_start TEXT,
        date_end TEXT
      )
    ''');
  }

  // Get Raspberry Pi serial number
  Future<String> getRaspberryPiSerial() async {
    DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    // For Linux devices (Raspberry Pi)
    LinuxDeviceInfo linuxInfo = await deviceInfo.linuxInfo;

    // Use machine ID as a unique identifier (similar to serial number)
    return linuxInfo.machineId ?? 'unknown';
  }

  // Get current software version
  Future<String> getSoftwareVersion() async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    return packageInfo.version;
  }
  Future<bool> isLicenseValid(String codeCart) async {
    final db = await database;
    List<Map<String, dynamic>> results = await db.query(
      'tblcart_info',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      String? endDateStr = results.first['date_end'];
      if (endDateStr != null) {
        try {
          // Define the date format used in the database
          final dateFormat = DateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", 'en_US');
          DateTime endDate = dateFormat.parse(endDateStr);
          DateTime currentDate = DateTime.now();
          return currentDate.isBefore(endDate);
        } catch (e) {
          print('Error parsing date: $e');
          return false; // If parsing fails, assume the license is invalid
        }
      }
    }
    return false; // If no end date is found, assume license is invalid
  }
  // Initialize cart info if not exists
  Future<Map<String, dynamic>> initCartInfo(String codeCart, int codeStore, double taxPercent) async {
    final db = await database;

    // Check if cart info exists
    List<Map<String, dynamic>> results = await db.query(
      'tblcart_info',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (results.isEmpty) {
      // Cart doesn't exist, create new entry
      String softwareVersion = await getSoftwareVersion();
      DateTime now = DateTime.now();

      Map<String, dynamic> cartInfo = {
        'code_cart': codeCart,
        'code_store': codeStore,
        'tax_percent': taxPercent,
        'code_unit_weight': 1, // Default value
        'software_version': softwareVersion,
        'date_start': now.toIso8601String(),
        'date_end': DateTime(now.year + 1, now.month, now.day).toIso8601String(), // Default end date (1 year)
      };

      await db.insert('tblcart_info', cartInfo);
      return cartInfo;
    } else {
      // Cart exists, return existing info
      return results.last;
    }
  }

  // Get cart info by cart code
  Future<Map<String, dynamic>?> getCartInfo(String codeCart) async {
    final db = await database;
    List<Map<String, dynamic>> results = await db.query(
      'tblcart_info',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      return results.first;
    }
    return null;
  }

  // Update cart info
  // Update cart info with improved retry mechanism
  Future<int> updateCartInfo(Map<String, dynamic> cartInfo) async {
    final db = await database;
    int retryCount = 0;
    const maxRetries = 5;

    while (true) {
      try {
        return await db.transaction((txn) async {
          int rowsAffected = await txn.update(
            'tblcart_info',
            cartInfo,
            where: 'code_cart = ?',
            whereArgs: [cartInfo['code_cart']],
          );

          // Log the result
          if (rowsAffected > 0) {
            print('Updated $rowsAffected row(s) for cart ${cartInfo['code_cart']}');
          } else {
            print('No rows updated for cart ${cartInfo['code_cart']}');
          }

          return rowsAffected;
        });
      } catch (e) {
        // Check if the error indicates a busy or locked state
        if ((e.toString().contains('database is locked') ||
            e.toString().contains('SQLITE_BUSY')) &&
            retryCount < maxRetries) {
          retryCount++;
          // Exponential backoff: wait longer with each retry
          int waitTime = 100 * (1 << retryCount); // 100ms, 200ms, 400ms, 800ms, 1600ms
          print('Database is locked, retry $retryCount/$maxRetries after ${waitTime}ms');
          await Future.delayed(Duration(milliseconds: waitTime));
        } else {
          // Either not a lock error or max retries reached
          print('Database error: $e');
          rethrow;
        }
      }
    }
  }
}