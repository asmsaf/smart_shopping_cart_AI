import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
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
        date_start TEXT,
        date_end TEXT
      )
    ''');
    // Create tblstore table
    await db.execute('''
    CREATE TABLE tblstore(
      code_store INTEGER PRIMARY KEY,
      software_version TEXT,
      tax REAL,
      code_unit_weight INTEGER
    )
  ''');

    // Create tblstore_carts table
    await db.execute('''
    CREATE TABLE tblstore_carts(
      code_cart TEXT,
      code_store INTEGER,
      FOREIGN KEY(code_store) REFERENCES tblstore(code_store),
      PRIMARY KEY(code_cart, code_store)
    )
  ''');
  }
  String formatDateForDatabase(DateTime date) {
    return "${date.year}-${_padZero(date.month)}-${_padZero(date.day)} "
        "${_padZero(date.hour)}:${_padZero(date.minute)}:${_padZero(date.second)}";
  }

  String _padZero(int number) {
    return number.toString().padLeft(2, '0');
  }

  // Get Raspberry Pi serial number
  Future<String> getRaspberryPiSerial() async {
    DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    // For Linux devices (Raspberry Pi)
    LinuxDeviceInfo linuxInfo = await deviceInfo.linuxInfo;

    // Use machine ID as a unique identifier (similar to serial number)
    return linuxInfo.machineId ?? 'unknown';
  }
  Future<void> insertStoreInfo(int codeStore, double tax, int codeUnitWeight,String softwareVersion) async {
    final db = await database;

    // Check if store already exists
    final List<Map<String, dynamic>> stores = await db.query(
      'tblstore',
      where: 'code_store = ?',
      whereArgs: [codeStore],
    );

    if (stores.isEmpty) {
      // Insert new record if it doesn't exist
      await db.insert('tblstore', {
        'code_store': codeStore,
        'software_version':softwareVersion,
        'tax': tax,
        'code_unit_weight': codeUnitWeight,
      });
    } else {
      // Update existing record
      await db.update(
        'tblstore',
        {
          'tax': tax,
          'code_unit_weight': codeUnitWeight,
        },
        where: 'code_store = ?',
        whereArgs: [codeStore],
      );
    }
  }
  Future<void> insertStoreCartRelation(String codeCart, int codeStore) async {
    final db = await database;

    // Check if the relation already exists
    final List<Map<String, dynamic>> relations = await db.query(
      'tblstore_carts',
      where: 'code_cart = ? AND code_store = ?',
      whereArgs: [codeCart, codeStore],
    );

    if (relations.isEmpty) {
      // Insert only if it doesn't exist
      await db.insert('tblstore_carts', {
        'code_cart': codeCart,
        'code_store': codeStore,
      });
      print('Inserted new store-cart relation: $codeCart -> $codeStore');
    } else {
      print('Store-cart relation already exists: $codeCart -> $codeStore');
      // Relation already exists, no need to insert
    }
  }
  Future<Map<String, dynamic>?> getStoreInfoByCart(String codeCart) async {
    final db = await database;

    // First, get the code_store from tblstore_carts
    final storeCartResult = await db.query(
      'tblstore_carts',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (storeCartResult.isNotEmpty) {
      // Cast the value to int
      final int codeStore = storeCartResult.first['code_store'] as int;

      // Now, fetch the store info from tblstore
      final storeResult = await db.query(
        'tblstore',
        where: 'code_store = ?',
        whereArgs: [codeStore],
      );

      if (storeResult.isNotEmpty) {
        return storeResult.first;
      }
    }

    return null;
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
          //final dateFormat = DateFormat("yyyy-MM-dd HH:mm:ss", 'en_US');
          DateTime endDate;
          // Try to parse using the expected format "yyyy-MM-dd HH:mm:ss"
          try {
            final dateFormat = DateFormat("yyyy-MM-dd HH:mm:ss", 'en_US');
             endDate = dateFormat.parse(endDateStr);
          } catch (e) {
            // If that fails, try HTTP date format "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            final httpDateFormat = DateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", 'en_US');
             endDate = httpDateFormat.parse(endDateStr);
          }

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
  Future<void> updateDateEnd(String cartSerialNumber, String dateEnd) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE tblcart_info SET date_end = ? WHERE code_cart = ?',
      [dateEnd, cartSerialNumber],
    );
    print('Updated date_end for cart $cartSerialNumber to $dateEnd');
  }
  // Initialize cart info if not exists
  Future<Map<String, dynamic>> initCartInfo(String codeCart) async {
    final db = await database;

    // Check if cart info exists
    List<Map<String, dynamic>> results = await db.query(
      'tblcart_info',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (results.isEmpty) {
      // Cart doesn't exist, create new entry
      //String softwareVersion = await getSoftwareVersion();
      final now = DateTime.now();
      final nextYear = now.add(Duration(days: 365));
      Map<String, dynamic> cartInfo = {
        'code_cart': codeCart,
        'date_start': formatDateForDatabase(now),
        'date_end': formatDateForDatabase(nextYear)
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
  Future<String?> getcodestore(String codeCart) async {
    final db = await database;
    List<Map<String, dynamic>> results = await db.query(
      'tblcart_info',
      where: 'code_cart = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      return results.first['code_store']; // Return the logo filename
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
  Future<Map<String, dynamic>?> getStoreDetailsByCodeCart(String codeCart) async {
    final db = await database;

    try {
      // Execute the query
      final List<Map<String, dynamic>> results = await db.rawQuery('''
      SELECT 
        tblstore.code_store, 
        tblstore.tax, 
        tblstore.code_unit_weight
      FROM 
        tblstore_carts
      INNER JOIN 
        tblstore 
      ON 
        tblstore_carts.code_store = tblstore.code_store
      WHERE 
        tblstore_carts.code_cart = ?
    ''', [codeCart]);

      // Debug: Print the query results
      if (results.isNotEmpty) {
        return results.first;
      } else {
        print("No store details found for the given code_cart: $codeCart");
        return null;
      }
    } catch (e) {
      print("Error fetching store details: $e");
      return null;
    }
  }
}