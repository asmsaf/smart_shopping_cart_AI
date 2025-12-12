import 'dart:async';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:intl/intl.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'dart:io';
import 'dart:math';
import 'main.dart' as mainglobals;

final LoggingService log = LoggingService();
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
    try {
      // Get the application documents directory
      //final Directory appDocumentsDir = await getApplicationDocumentsDirectory();
      final appDir = Directory.current.path;
      // Create a dedicated database directory
      final databaseDirectory = Directory('$appDir/drovver/database');

      // Ensure the directory existsappDocumentsDir.path
      if (!await databaseDirectory.exists()) {
        await databaseDirectory.create(recursive: true);
      }

      String path = '${databaseDirectory.path}/cart_database.db';

      // Write to a file that persists even in release mode
      File logFile = File('$appDir/drovver/app_database_log.txt');
      await logFile.writeAsString(
          'Database path: $path\n'
              'App Documents Path: $appDir\n'
              'Database Directory: ${databaseDirectory.path}\n'
              'Current User: ${Platform.environment['USER']}\n'
              'Timestamp: ${DateTime.now()}\n',
          mode: FileMode.append
      );

      // Explicitly log to console (might be captured in system logs)
      //log.log('Database Initialization - Path: $path',level: LogLevel.info);
      print('Database Initialization - Path: $path');

      return await openDatabase(
        path,
        version: 1,
        onCreate: _onCreate,
      );
    } catch (e) {
      final appDir = Directory.current.path;
      // Write any initialization errors to a log file
      File errorLogFile = File('$appDir/drovver/app_database_error_log.txt');
          await errorLogFile.writeAsString(
          'Database Initialization Error: $e\n'
          'Timestamp: ${DateTime.now()}\n',
    mode: FileMode.append
    );
   //log.log('Database Initialization Failed: $e',level: LogLevel.info);
    print('Database Initialization Failed: $e');
    rethrow;
    }
    }
Future<void> createProductTable() async {
  final db = await database;
  await db.execute('''
    CREATE TABLE IF NOT EXISTS tblproduct (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      description TEXT NOT NULL,
      w0 REAL NOT NULL,
      w1 REAL NOT NULL,
      w2 REAL NOT NULL,
      w3 REAL NOT NULL,
      w4 REAL NOT NULL,
      w5 REAL NOT NULL,
      w6 REAL NOT NULL,
      w7 REAL NOT NULL,
      w8 REAL NOT NULL,
      w9 REAL NOT NULL,
      w10 REAL NOT NULL,
      price REAL NOT NULL,
      final_price REAL NOT NULL,
      mean_weight REAL NOT NULL,
      barcode TEXT NOT NULL UNIQUE,
      offers INTEGER NOT NULL,
      plu INTEGER NOT NULL,
      tax INTEGER NOT NULL,
      last_updated TEXT NOT NULL,
      aisle INTEGER,
      shelve INTEGER,
      productX INTEGER,
      productY INTEGER,
      adv INTEGER,
      perEachPLU INTEGER,
      discountPrice REAL,
      loyaltyPrice REAL,
      couponPrice REAL,
      barcodeCoupon TEXT NOT NULL UNIQUE,
      categories INTEGER,
      total_weight_recordings INTEGER

    )
  ''');
  await db.execute('''
  CREATE TABLE IF NOT EXISTS tblProductCategory (
    code INTEGER PRIMARY KEY,
    description TEXT,
    last_updated TEXT
  )
''');
}
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tblCart(
        code INTEGER PRIMARY KEY AUTOINCREMENT,
        cartCode TEXT,
        startDate TEXT,
        endDate TEXT
      )
    ''');
    // Create tblStore table
    await db.execute('''
    CREATE TABLE tblStore(
      storeCode INTEGER PRIMARY KEY,
      softwareVersion TEXT,
      tax REAL,
      weightUnitCode INTEGER.
      languageCode INTEGER,
      loyaltyCode INTEGER DEFAULT 0,
      timeDelayAds INTEGER,
      cameraSwitchTime INTEGER,
      apiUrl TEXT,
      bannerCode INTEGER,
      checkLogo INTEGER,
      holdingCode INTEGER,
      updateTime INTEGER
    )
  ''');

    // Create tblStoreCart table
    await db.execute('''
    CREATE TABLE tblStoreCart(
      cartCode TEXT,
      storeCode INTEGER,
      FOREIGN KEY(storeCode) REFERENCES tblStore(storeCode),
      PRIMARY KEY(cartCode, storeCode)
    )
  ''');
  await db.execute('''
    CREATE TABLE tblLanguage(
      code INTEGER PRIMARY KEY,
      description TEXT NOT NULL,
      countryCodeDomain TEXT NOT NULL,
    )
  ''');
  await db.execute('''
  CREATE TABLE tblLoyalty(
    loyaltyCode INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    lastName TEXT NOT NULL,
    cellNo TEXT NOT NULL
  )
''');
  await db.execute('''
  CREATE TABLE tblManager (
    code INTEGER,
    barcode TEXT ,
    storeCode INTEGER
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
    try {
      // Run the command to extract the serial number from /proc/cpuinfo
      final result = await Process.run('cat', ['/proc/cpuinfo']);
      
      if (result.exitCode == 0) {
        // Parse the output to find the Serial line
        final lines = result.stdout.toString().split('\n');
        for (var line in lines) {
          if (line.contains('Serial')) {
            // Extract the serial number (after the colon)
            final serial = line.split(':').last.trim();
            return serial; // e.g., "e2b3f9a1c7d5e8f0"
          }
        }
        print('Serial number not found in cpuinfo');
        return '';
      } else {
        print('Error fetching serial number: ${result.stderr}');
        return '';
      }
    } catch (e) {
      print('Exception while fetching serial number: $e');
      return '';
    }
  }
  Future<void> insertStoreInfo(int storeCode, double tax, int weightUnitCode,String softwareVersion,int languageCode,int loyaltyCode,
                               int timeDelayAds,int cameraSwitchTime,String apiUrl,int bannerCode,int checkLogo, int holdingCode, int updateTime) async {
    final db = await database;

    // Check if store already exists
    final List<Map<String, dynamic>> stores = await db.query(
      'tblStore',
      where: 'storeCode = ?',
      whereArgs: [storeCode],
    );

    if (stores.isEmpty) {
      // Insert new record if it doesn't exist
      await db.insert('tblStore', {
        'storeCode': storeCode,
        'softwareVersion':softwareVersion,
        'tax': tax,
        'weightUnitCode': weightUnitCode,
        'languageCode': languageCode,
        'loyaltyCode':loyaltyCode,
        'timeDelayAds': timeDelayAds,
        'cameraSwitchTime':cameraSwitchTime,
        'apiUrl':apiUrl,
        'bannerCode':bannerCode,
        'checkLogo':checkLogo,
        'holdingCode':holdingCode,
        'updateTime':updateTime,
      });
    } else {
      // Update existing record
      await db.update(
        'tblStore',
        {
          'tax': tax,
          'weightUnitCode': weightUnitCode,
          'languageCode': languageCode,
          'loyaltyCode':loyaltyCode,
          'timeDelayAds': timeDelayAds,
          'cameraSwitchTime':cameraSwitchTime,
          'apiUrl':apiUrl,
          'bannerCode':bannerCode,
          'checkLogo':checkLogo,
          'holdingCode':holdingCode,
          'updateTime':updateTime,
        },
        where: 'storeCode = ?',
        whereArgs: [storeCode],
      );
    }
  }
  Future<void> insertStoreCartRelation(String codeCart, int storeCode) async {
    final db = await database;

    // Check if the relation already exists
    final List<Map<String, dynamic>> relations = await db.query(
      'tblStoreCart',
      where: 'cartCode = ? AND storeCode = ?',
      whereArgs: [codeCart, storeCode],
    );

    if (relations.isEmpty) {
      // Insert only if it doesn't exist
      await db.insert('tblStoreCart', {
        'cartCode': codeCart,
        'storeCode': storeCode,
      });
      print('Inserted new store-cart relation: $codeCart -> $storeCode');
    } else {
      print('Store-cart relation already exists: $codeCart -> $storeCode');
      // Relation already exists, no need to insert
    }
  }
  Future<Map<String, dynamic>?> getStoreInfoByCart(String codeCart) async {
    final db = await database;

    // First, get the storeCode from tblStoreCart
    final storeCartResult = await db.query(
      'tblStoreCart',
      where: 'cartCode = ?',
      whereArgs: [codeCart],
    );

    if (storeCartResult.isNotEmpty) {
      // Cast the value to int
      final int codeStore = storeCartResult.first['storeCode'] as int;

      // Now, fetch the store info from tblStore
      final storeResult = await db.query(
        'tblStore',
        where: 'storeCode = ?',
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
      'tblCart',
      where: 'cartCode = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      String? endDateStr = results.first['endDate'];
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
         //log.log('Error parsing date: $e',level: LogLevel.info);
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
      'UPDATE tblCart SET endDate = ? WHERE cartCode = ?',
      [dateEnd, cartSerialNumber],
    );
   //log.log('Updated endDate for cart $cartSerialNumber to $dateEnd',level: LogLevel.info);
    print('Updated endDate for cart $cartSerialNumber to $dateEnd');
  }
  // Initialize cart info if not exists

  Future<Map<String, dynamic>> initCartInfo(String codeCart) async {
    final db = await database;

    // Check if cart info exists
    List<Map<String, dynamic>> results = await db.query(
      'tblCart',
      where: 'cartCode = ?',
      whereArgs: [codeCart],
    );

    if (results.isEmpty) {
      // Cart doesn't exist, create new entry
      //String softwareVersion = await getSoftwareVersion();
      final now = DateTime.now();
      final nextYear = now.add(Duration(days: 365));
      Map<String, dynamic> cartInfo = {
        'cartCode': codeCart,
        'startDate': formatDateForDatabase(now),
        'endDate': formatDateForDatabase(nextYear)
      };

      await db.insert('tblCart', cartInfo);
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
      'tblCart',
      where: 'cartCode = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      return results.first;
    }
    return null;
  }
  Future<String> getcodestore(String codeCart) async {
    final db = await database;
    List<Map<String, dynamic>> results = await db.query(
      'tblStoreCart',
      where: 'cartCode = ?',
      whereArgs: [codeCart],
    );

    if (results.isNotEmpty) {
      return results.first['storeCode'].toString(); // Return the logo filename
    }
    return '';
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
            'tblCart',
            cartInfo,
            where: 'cartCode = ?',
            whereArgs: [cartInfo['cartCode']],
          );

          // Log the result
          if (rowsAffected > 0) {
           //log.log('Updated $rowsAffected row(s) for cart ${cartInfo['cartCode']}',level: LogLevel.info);
            print('Updated $rowsAffected row(s) for cart ${cartInfo['cartCode']}');
          } else {
           //log.log('No rows updated for cart ${cartInfo['cartCode']}',level: LogLevel.info);
            print('No rows updated for cart ${cartInfo['cartCode']}');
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
        tblStore.storeCode, 
        tblStore.tax, 
        tblStore.weightUnitCode,
        tblStore.cameraSwitchTime,
        tblStore.apiUrl,
        tblStore.bannerCode,
        tblStore.checkLogo,
        tblStore.holdingCode,
        tblStore.updateTime
      FROM 
        tblStoreCart
      INNER JOIN 
        tblStore 
      ON 
        tblStoreCart.storeCode = tblStore.storeCode
      WHERE 
        tblStoreCart.cartCode = ?
    ''', [codeCart]);

      // Debug: Print the query results
      if (results.isNotEmpty) {
        return results.first;
      } else {
       //log.log("No store details found for the given cartCode: $codeCart",level: LogLevel.info);
        print("No store details found for the given cartCode: $codeCart");
        return null;
      }
    } catch (e) {
     //log.log("Error fetching store details: $e",level: LogLevel.info);
      print("Error fetching store details: $e");
      return null;
    }
  }
/////////////////////////////////////////////////////////////////////////start product/////////////////////////////////////////////////////
  Future<void> insertOrUpdateProducts(List<Map<String, dynamic>> products) async {
    final db = await database;
    for (var product in products) {
      await db.insert(
        'tblproduct',
        product,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
   Future<void> insertOrUpdateCategory(List<Map<String, dynamic>> categories) async {
    final db = await database;
    for (var category in categories) {
      await db.insert(
        'tblProductCategory',
        category,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
  Future<String?> getLastSyncTimestamp() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT last_updated FROM tblproduct
      ORDER BY last_updated DESC
      LIMIT 1
    ''');

    if (result.isNotEmpty) {
      return result.first['last_updated'] as String?;
    }
    return null;
  }
   Future<String?> getLastSyncTimestampCategory() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT last_updated FROM tblProductCategory
      ORDER BY last_updated DESC
      LIMIT 1
    ''');

    if (result.isNotEmpty) {
      return result.first['last_updated'] as String?;
    }
    return null;
  }
  //////////////////////////////////////////////Barcode///////////////////////////////////////
  Future<Map<String, dynamic>?> getProductByBarcode(String barcode) async {
    final db = await database;
    
    try {
      // Query the product table for matching barcode
      final List<Map<String, dynamic>> results = await db.query(
        'tblproduct',
        where: 'barcode = ?',
        whereArgs: [barcode],
        limit: 1,
      );

      if (results.isNotEmpty) {
        // Map the database fields to your product structure
        final product = results.first;
        final appDir = Directory.current.path;
        return {
          'id': product['id'],
          'name': product['name'],
          'price': product['price'],
          'finalPrice':product['final_price'], // Use final_price if available
          'description': product['description'],
          'barcode': product['barcode'],
          'image': '$appDir/drovver/images/products/${product['barcode']}.png', // Default image path
          'tax': product['tax'] ?? 0, // Include tax if needed
          'weight': product['mean_weight'] ?? 0.0, // Include weight if needed
          'aisle': product['aisle'] ?? 0,
          'shelve': product['shelve'] ?? 0,
          'productX': product['productX'] ?? 0,
          'productY': product['productY'] ?? 0,
          'adv': product['adv'] ?? 0,
          'discountPrice': product['discountPrice'] ?? 0,
          'loyaltyPrice': product['loyaltyPrice'] ?? 0,
          'couponPrice': product['couponPrice'] ?? 0,
          'barcodeCoupon': product['barcodeCoupon'] ?? 0,
          'w0': product['w0'] ?? 0,
          'w1': product['w1'] ?? 0,
          'w2': product['w2'] ?? 0,
          'w3': product['w3'] ?? 0,
          'w4': product['w4'] ?? 0,
          'w5': product['w5'] ?? 0,
          'w6': product['w6'] ?? 0,
          'w7': product['w7'] ?? 0,
          'w8': product['w8'] ?? 0,
          'w9': product['w9'] ?? 0,
          'w10': product['w10'] ?? 0,
          
        };
      } else {
       //log.log('No product found for barcode: $barcode', level: LogLevel.info);
        return null;
      }
    } catch (e) {
     //log.log('Error fetching product by barcode: $e', level: LogLevel.error);
      print('Error fetching product by barcode: $e');
      return null;
    }
  }
  // Create invoice table if not exists
Future<void> createInvoiceTable() async {
  final db = await database;
  await db.execute('''
    CREATE TABLE IF NOT EXISTS invoice (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      codeInvoice TEXT NOT NULL,
      codeProduct INTEGER NOT NULL,
      dateTime TEXT NOT NULL,
      status INTEGER NOT NULL DEFAULT 0, -- 0 = unpaid, 1 = paid,
      quantity INTEGER,
      FOREIGN KEY (codeProduct) REFERENCES products(id)

    )
  ''');
}
// Generate a 10-digit invoice code
Future<String> generateInvoiceCode() async {
  final db = await database;
  final currentDate = DateTime.now();
  final datePart = currentDate.millisecondsSinceEpoch.toString().substring(0, 6);
  final randomPart = Random().nextInt(9999).toString().padLeft(4, '0');
  return '$datePart$randomPart';
}

// Add product to invoice
Future<int> addToInvoice(String codeInvoice, int codeProduct) async {
  final db = await database;
  
  // First check if the record already exists
  final List<Map<String, dynamic>> result = await db.query(
    'invoice',
    where: 'codeInvoice = ? AND codeProduct = ?',
    whereArgs: [codeInvoice, codeProduct],
  );
  
  if (result.isNotEmpty) {
    // Record exists, update the quantity (+1)
    int currentQuantity = result.first['quantity'] ?? 0;
    return await db.update(
      'invoice',
      {
        'quantity': currentQuantity + 1,
        'dateTime': DateTime.now().toIso8601String()  // Update the date/time as well
      },
      where: 'codeInvoice = ? AND codeProduct = ?',
      whereArgs: [codeInvoice, codeProduct],
    );
  } else {
    // Record doesn't exist, insert a new one with quantity = 1
    return await db.insert('invoice', {
      'codeInvoice': codeInvoice,
      'codeProduct': codeProduct,
      'quantity': 1,
      'dateTime': DateTime.now().toIso8601String()
    });
  }
}

// Remove product from invoice
Future<int> removeFromInvoice(String codeInvoice, int codeProduct) async {
  final db = await database;
  return await db.delete(
    'invoice',
    where: 'codeInvoice = ? AND codeProduct = ?',
    whereArgs: [codeInvoice, codeProduct],
  );
}
Future<void> updateInvoiceItemQuantity(String invoiceCode, int productId, int quantity) async {
    final db = await database;
    if (quantity <= 0) {
      // Remove item if quantity is 0 or negative
      await db.delete(
        'invoice',
        where: 'cpdeInvoice = ? AND codeProduct = ?',
        whereArgs: [invoiceCode, productId],
      );
    } else {
      // Update quantity
      await db.update(
        'invoice',
        {'quantity': quantity},
        where: 'codeInvoice = ? AND codeProduct = ?',
        whereArgs: [invoiceCode, productId],
      );
    }
  }
// Clear unpaid items from previous sessions
Future<int> clearUnpaidItems() async {
  final db = await database;
  return await db.delete(
    'invoice',
    where: 'status = ?',
    whereArgs: [0], // Delete all unpaid items
  );
}

// Mark invoice as paid
Future<int> markInvoiceAsPaid(String codeInvoice) async {
  final db = await database;
  return await db.update(
    'invoice',
    {'status': 1}, // Set status to paid
    where: 'codeInvoice = ?',
    whereArgs: [codeInvoice],
  );
}

// Check if product exists in unpaid invoices
Future<bool> isProductInUnpaidInvoice(int productId) async {
  final db = await database;
  final result = await db.query(
    'invoice',
    where: 'codeProduct = ? AND status = ?',
    whereArgs: [productId, 0],
    limit: 1,
  );
  
  return result.isNotEmpty;
}
///////////////////////////////////////offer///////////////////////////////////////////
Future<List<Map<String, dynamic>>> getOfferProducts() async {
  final db = await database;
  try {
    final List<Map<String, dynamic>> results = await db.query(
      'tblproduct',
      where: 'offers = ?',
      whereArgs: [1],
    );

    final appDir = Directory.current.path;
    // Map results to include image path
    return results.map((product) {
      return {
        'id': product['id'],
        'name': product['name'],
        'barcode': product['barcode'],
        'price': product['price'],
        'final_price': product['final_price'],
        'description': product['description'],
        'image': '$appDir/drovver/images/products/${product['barcode']}.png',
        'aisle': product['aisle'],
        'shelve': product['shelve'],
        'productX': product['productX'],
        'productY': product['productY'],
        'adv': product['adv'],
        'perEachPLU': product['perEachPLU'],
        'discountPrice': product['discountPrice'],
        'loyaltyPrice': product['loyaltyPrice'],
        'couponPrice': product['couponPrice'],
        'barcodeCoupon': product['barcodeCoupon'],

      };
    }).toList();
  } catch (e) {
   //log.log('Error fetching offer products: $e', level: LogLevel.error);
    print('Error fetching offer products: $e');
    return [];
  }
}
Stream<Map<String, dynamic>?> getProductStream(String barcode) {
  return Stream.periodic(const Duration(seconds: 1), (_) async {
    try {
      final product = await getProductByBarcode(barcode);
      if (product != null) {
        // Add a timestamp to force distinct emissions
        product['streamTimestamp'] = DateTime.now().millisecondsSinceEpoch;
      }
     //log.log('Stream emitted product for barcode $barcode: $product', level: LogLevel.debug);
      return product;
    } catch (e) {
     //log.log('Error fetching product for stream: $e', level: LogLevel.error);
      return null;
    }
  }).asyncMap((event) => event).distinct((prev, next) {
    // Consider data different if productX, productY, or timestamp changes
    if (prev == null || next == null) return prev != next;
    return prev['productX'] != next['productX'] ||
           prev['productY'] != next['productY'] ||
           prev['streamTimestamp'] != next['streamTimestamp'];
  });
}
Future<List<Map<String, dynamic>>> getProductsByWeight(double weight, {double tolerance = 0.001}) async {
  final db = await database;
  final results = await db.query(
    'tblproduct',
    where: 'mean_weight BETWEEN ? AND ?',
    whereArgs: [weight - tolerance, weight + tolerance],
  );
  return results;
}
Future<List<Map<String, dynamic>>> getAllProducts() async {
  final db = await database;
  return await db.query('tblproduct');
}
  Future<Map<String, dynamic>?> getCouponByBarcode(String barcode) async {
    final db = await database; // Assume database is initialized
    final result = await db.query(
      'tblproduct',
      where: 'barcodeCoupon = ?',
      whereArgs: [barcode],
    );
    if (result.isNotEmpty) {
      return {
        'productId': result.first['id'],
        'couponPrice': result.first['couponPrice'], // Assuming 'id' is the product ID field
      };
    }
    return null;
  }
  Future<Map<String, dynamic>?> getProductById(int id) async {
    final db = await database;
    final result = await db.query(
      'tblproduct',
      where: 'id = ?',
      whereArgs: [id],
    );
    return result.isNotEmpty ? result.first : null;
  }
  // Keep the existing isManagerBarcode method as is
Future<bool> isManagerBarcode(String barcode) async {
  final db = await database;
  final result = await db.query(
    'tblManager',
    where: 'barcode = ?',
    whereArgs: [barcode],
  );
  return result.isNotEmpty;
}

// Update getManagerByBarcode to check storeCode as well
Future<Map<String, dynamic>?> getManagerByBarcode(String barcode) async {
  try {
    final db = await database;
    final List<Map<String, dynamic>> results = await db.query(
      'tblManager',
      where: 'barcode = ? AND storeCode = ?',
      whereArgs: [barcode, mainglobals.storeCode],
    );
    
    if (results.isNotEmpty) {
      return results.first;
    }
    return null;
  } catch (e) {
    print('Error getting manager by barcode: $e');
    return null;
  }
}
  Future<List<Map<String, dynamic>>> getCategories() async {
    try {
      final db = await database;
      final result = await db.query('tblProductCategory');
      return result;
    } catch (e) {
     //log.log('Error loading categories: $e', level: LogLevel.error);
      return [];
    }
  }



  ////////////////////////////////////////////update mean weight ////////////////////////////////////////////////
    Future<void> updateProductWeight(int productId, double meanWeight) async {
    final db = await database;
    
    try {
      await db.update(
        'tblproduct',
        {'mean_weight': meanWeight},
        where: 'id = ?',
        whereArgs: [productId],
      );
     //log.log('Updated product $productId with mean_weight: $meanWeight',         level: LogLevel.info);
      print('✅ Updated local database: product $productId, mean_weight: $meanWeight kg');
    } catch (e) {
     //log.log('Error updating product weight: $e', level: LogLevel.error);
      print('❌ Error updating product weight: $e');
    }
  }

  // Optional: Get weight learning status for a product
  // Replace the getProductWeightStatus method in database_helper.dart

// Optional: Get weight learning status for a product
  Future<Map<String, dynamic>?> getProductWeightStatus(int productId) async {
    final db = await database;
    
    try {
      final result = await db.query(
        'tblproduct',
        columns: ['id', 'barcode', 'name', 'mean_weight', 
                  'w0', 'w1', 'w2', 'w3', 'w4', 'w5', 
                  'w6', 'w7', 'w8', 'w9', 'w10'],
        where: 'id = ?',
        whereArgs: [productId],
      );
      
      if (result.isNotEmpty) {
        final product = result.first;
        
        // Count non-null weight recordings
        int recordingCount = 0;
        for (int i = 0; i <= 10; i++) {
          final weight = product['w$i'];
          // Convert to double and check if it's greater than 0
          final weightValue = weight is num ? weight.toDouble() : 0.0;
          if (weightValue > 0) {
            recordingCount++;
          }
        }
        
        String learningStage;
        if (recordingCount == 0) {
          learningStage = 'needs_learning';
        } else if (recordingCount < 3) {
          learningStage = 'in_learning';
        } else if (recordingCount < 10) {
          learningStage = 'validating';
        } else {
          learningStage = 'learned';
        }
        
        // Safely convert mean_weight
        final meanWeight = product['mean_weight'];
        final meanWeightValue = meanWeight is num ? meanWeight.toDouble() : null;
        
        return {
          'id': product['id'],
          'barcode': product['barcode'],
          'name': product['name'],
          'mean_weight': meanWeightValue,
          'recording_count': recordingCount,
          'learning_stage': learningStage,
          'has_sufficient_data': recordingCount >= 3,
        };
      }
      
      return null;
    } catch (e) {
     //log.log('Error getting product weight status: $e', level: LogLevel.error);
      return null;
    }
  }
}

