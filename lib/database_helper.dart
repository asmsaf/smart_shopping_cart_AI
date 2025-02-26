import 'dart:async';
import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite_common/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
        code_cart INTEGER,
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

  // Initialize cart info if not exists
  Future<Map<String, dynamic>> initCartInfo(int codeCart, int codeStore, double taxPercent) async {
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
      return results.first;
    }
  }

  // Get cart info by cart code
  Future<Map<String, dynamic>?> getCartInfo(int codeCart) async {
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
  Future<int> updateCartInfo(Map<String, dynamic> cartInfo) async {
    final db = await database;
    return await db.update(
      'tblcart_info',
      cartInfo,
      where: 'code_cart = ?',
      whereArgs: [cartInfo['code_cart']],
    );
  }
}