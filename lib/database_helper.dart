import 'dart:async';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:intl/intl.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'dart:io';
import 'dart:math';
import 'main.dart' as mainglobals;
import 'dart:convert'; // ✅ ADD THIS LINE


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
    final appDir = Directory.current.path;
    final databaseDirectory = Directory('$appDir/drovver/database');

    if (!await databaseDirectory.exists()) {
      await databaseDirectory.create(recursive: true);
    }

    String path = '${databaseDirectory.path}/cart_database.db';

    File logFile = File('$appDir/drovver/app_database_log.txt');
    await logFile.writeAsString(
        'Database path: $path\n'
        'App Documents Path: $appDir\n'
        'Database Directory: ${databaseDirectory.path}\n'
        'Current User: ${Platform.environment['USER']}\n'
        'Timestamp: ${DateTime.now()}\n',
        mode: FileMode.append
    );

    print('Database Initialization - Path: $path');

    final db = await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
    
    // Assign to _database first so migration can use it
    _database = db;
    
    // ✅ Run migration to ensure all tables and columns exist
    await migrateDatabase();
    
    return db;
  } catch (e) {
    final appDir = Directory.current.path;
    File errorLogFile = File('$appDir/drovver/app_database_error_log.txt');
    await errorLogFile.writeAsString(
        'Database Initialization Error: $e\n'
        'Timestamp: ${DateTime.now()}\n',
        mode: FileMode.append
    );
    print('Database Initialization Failed: $e');
    rethrow;
  }
}
Future<void> _migrateStoreCodeToText(
  Database db,
  DatabaseMigration migration,
  Map<String, dynamic> migrationReport,
) async {
  try {
    final List<Map<String, dynamic>> tableInfo = await db.rawQuery(
      "PRAGMA table_info(tblproduct)",
    );

    final storeCodeInfo = tableInfo.firstWhere(
      (col) => col['name'] == 'storeCode',
      orElse: () => <String, dynamic>{},
    );

    if (storeCodeInfo.isEmpty) {
      print('⚠️ storeCode column not found — skipping type migration');
      return;
    }

    final currentType = storeCodeInfo['type'].toString().toUpperCase();
    print('📋 storeCode current type: $currentType');

    if (currentType == 'INTEGER' || currentType == 'INT') {
      print('🔄 Migrating storeCode from INTEGER to TEXT...');

      await db.transaction((txn) async {
        // 1. Rename old table
        await txn.execute('ALTER TABLE tblproduct RENAME TO tblproduct_old');

        // 2. Create new table (FIXED - no trailing comma)
        await txn.execute('''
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
            barcodeCoupon TEXT,
            categories INTEGER,
            total_weight_recordings INTEGER,
            storeCode TEXT
          )
        ''');

        // 3. Copy data with proper column list (FIXED commas)
        await txn.execute('''
          INSERT INTO tblproduct
          SELECT 
            id, name, description,
            w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10,
            price, final_price, mean_weight, barcode, offers, plu, tax,
            last_updated, aisle, shelve, productX, productY, adv,
            perEachPLU, discountPrice, loyaltyPrice, couponPrice,
            barcodeCoupon, categories, total_weight_recordings,
            CAST(storeCode AS TEXT)
          FROM tblproduct_old
        ''');

        // 4. Drop old table
        await txn.execute('DROP TABLE tblproduct_old');
      });

      migrationReport['columnsAdded'].add('tblproduct.storeCode → TEXT');
      print('✅ storeCode migrated to TEXT successfully');
    } else {
      print('✅ storeCode is already TEXT — no migration needed');
    }
  } catch (e, stack) {
    migrationReport['errors'].add('storeCode type migration failed: $e');
    print('❌ storeCode migration error: $e');
    print(stack);
  }
}

// Comprehensive migration method to update database schema
Future<Map<String, dynamic>> migrateDatabase() async {
  final db = await database;
  final migration = DatabaseMigration(db);
  
  Map<String, dynamic> migrationReport = {
    'tablesCreated': [],
    'columnsAdded': [],
    'errors': [],
    'warnings': [],
  };

  try {
    print('🔄 Starting database migration...');
    log.log('Starting database migration...', level: LogLevel.info);
    // ========== MIGRATE tblproduct ==========
    bool productExists = await migration.tableExists('tblproduct');

    if (!productExists) {
      // Create the entire table if it doesn't exist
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
          barcodeCoupon TEXT,
          categories INTEGER,
          total_weight_recordings INTEGER,
          storeCode TEXT
        )
      ''');
      migrationReport['tablesCreated'].add('tblproduct');
      print('✅ Created tblproduct table');

    } else {
      // Table exists - check for missing columns
      print('📋 Checking tblproduct columns...');

      Map<String, Map<String, String>> requiredProductColumns = {
        // ── Core product fields ──────────────────────────────────────
        'barcode':       {'type': 'TEXT',    'default': "''"},
        'name':          {'type': 'TEXT',    'default': "''"},
        'description':   {'type': 'TEXT',    'default': "''"},
        'price':         {'type': 'real',    'default': '0.0'},
        'final_price':    {'type': 'REAL',    'default': '0.0'},
        'discountPrice': {'type': 'REAL',    'default': '0.0'},
        'couponPrice':   {'type': 'REAL',    'default': '0.0'},
        'loyaltyPrice':  {'type': 'REAL',    'default': '0.0'},
        'barcodeCoupon': {'type': 'TEXT',    'default': "''"},
        'categories':    {'type': 'TEXT',    'default': "''"},
        'perEachPLU':     {'type': 'INTEGER', 'default': '0'},
        'plu':           {'type': 'INTEGER', 'default': '0'},
        'offers':        {'type': 'REAL',    'default': '0.0'},
        'tax':           {'type': 'REAL',    'default': '0.0'},
        'total_weight_recordings':         {'type': 'REAL',    'default': '0.0'},
        'last_updated':  {'type': 'TEXT',    'default': "''"},

        // ── Weight fields ────────────────────────────────────────────
        'mean_weight':   {'type': 'REAL',    'default': '0.0'},
        'w0':            {'type': 'REAL',    'default': 'NULL'},
        'w1':            {'type': 'REAL',    'default': 'NULL'},
        'w2':            {'type': 'REAL',    'default': 'NULL'},
        'w3':            {'type': 'REAL',    'default': 'NULL'},
        'w4':            {'type': 'REAL',    'default': 'NULL'},
        'w5':            {'type': 'REAL',    'default': 'NULL'},
        'w6':            {'type': 'REAL',    'default': 'NULL'},
        'w7':            {'type': 'REAL',    'default': 'NULL'},
        'w8':            {'type': 'REAL',    'default': 'NULL'},
        'w9':            {'type': 'REAL',    'default': 'NULL'},
        'w10':           {'type': 'REAL',    'default': 'NULL'},

        // ── Location fields ──────────────────────────────────────────
        'aisle':         {'type': 'TEXT',    'default': "''"},
        'shelve':        {'type': 'TEXT',    'default': "''"},
        'productX':      {'type': 'REAL',    'default': '0.0'},
        'productY':      {'type': 'REAL',    'default': '0.0'},
        'adv':           {'type': 'TEXT',    'default': "''"},

        // ── NEW: Store association ───────────────────────────────────
        'storeCode':     {'type': 'TEXT', 'default': ''},
      };

      List<String> existingProductColumns = 
          await migration.getTableColumns('tblproduct');

      for (var entry in requiredProductColumns.entries) {
        String columnName = entry.key;
        String columnType = entry.value['type']!;
        String defaultValue = entry.value['default']!;

        if (!existingProductColumns.contains(columnName)) {
          bool added = await migration.addColumn(
            'tblproduct',
            columnName,
            columnType,
            defaultValue: defaultValue,
          );

          if (added) {
            migrationReport['columnsAdded'].add('tblproduct.$columnName');
            print('  ✅ Added column: tblproduct.$columnName ($columnType)');
          } else {
            migrationReport['errors'].add(
                'Failed to add tblproduct.$columnName');
            print('  ❌ Failed to add: tblproduct.$columnName');
          }
        }
      }
      await _migrateStoreCodeToText(db, migration, migrationReport);
      // ── Verify storeCode was added successfully ──────────────────
      List<String> updatedColumns = 
          await migration.getTableColumns('tblproduct');
      
      if (updatedColumns.contains('storeCode')) {
        print('  ✅ storeCode column verified in tblproduct');
        
        // ── Populate storeCode for existing rows that have storeCode = 0
        // Get storeCode from tblStoreCart for the current cart
        try {
          final List<Map<String, dynamic>> storeCarts = 
              await db.rawQuery('''
                SELECT storeCode FROM tblStoreCart LIMIT 1
              ''');
          
          if (storeCarts.isNotEmpty) {
            final int existingStoreCode = 
                storeCarts.first['storeCode'] as int;
            
            // Update all products that have storeCode = 0
            int updatedRows = await db.rawUpdate('''
              UPDATE tblproduct 
              SET storeCode = ? 
              WHERE storeCode = 0 OR storeCode IS NULL
            ''', [existingStoreCode]);
            
            if (updatedRows > 0) {
              print(
                '  ✅ Updated $updatedRows existing products '
                'with storeCode=$existingStoreCode'
              );
              migrationReport['columnsAdded'].add(
                'tblproduct.storeCode populated ($updatedRows rows)'
              );
            }
          } else {
            print(
              '  ℹ️ No store found in tblStoreCart yet - '
              'storeCode will be set when products are synced'
            );
          }
        } catch (e) {
          print('  ⚠️ Could not populate storeCode for existing products: $e');
          migrationReport['warnings'].add(
              'Could not populate storeCode for existing products: $e');
        }
      } else {
        migrationReport['errors'].add(
            'storeCode column NOT found in tblproduct after migration');
        print('  ❌ storeCode column NOT found after migration!');
      }

      print('✅ tblproduct migration complete');
    }
    // ========== MIGRATE tblStore ==========
    bool storeTableExists = await migration.tableExists('tblStore');
    
    if (!storeTableExists) {
      // Create the entire table if it doesn't exist
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblStore(
          storeCode INTEGER PRIMARY KEY,
          storeName TEXT,
          address TEXT,
          softwareVersion TEXT,
          tax REAL,
          weightUnitCode INTEGER,
          languageCode INTEGER,
          loyaltyCode INTEGER DEFAULT 0,
          timeDelayAds INTEGER,
          cameraSwitchTime INTEGER,
          apiUrl TEXT,
          bannerCode INTEGER,
          checkLogo INTEGER,
          holdingCode INTEGER,
          updateTime INTEGER,
          logoFileName TEXT,
          timezone TEXT DEFAULT 'America/Chicago',
          checkSpecialAdv INTEGER
        )
      ''');
      migrationReport['tablesCreated'].add('tblStore');
      print('✅ Created tblStore table');
    } else {
      // Table exists, check for missing columns
      print('📋 Checking tblStore columns...');
      
      // Define required columns with their types and defaults
      Map<String, Map<String, String>> requiredColumns = {
        'timezone': {'type': 'TEXT', 'default': "'America/Chicago'"},
        'storeName':{'type': 'TEXT','default':"''"},
        'address':{'type': 'TEXT','default':"''"},
        'softwareVersion': {'type': 'TEXT', 'default': "'1.0.0'"},
        'tax': {'type': 'REAL', 'default': '0.0'},
        'weightUnitCode': {'type': 'INTEGER', 'default': '1'},
        'languageCode': {'type': 'INTEGER', 'default': '1'},
        'loyaltyCode': {'type': 'INTEGER', 'default': '0'},
        'timeDelayAds': {'type': 'INTEGER', 'default': '5'},
        'cameraSwitchTime': {'type': 'INTEGER', 'default': '3'},
        'apiUrl': {'type': 'TEXT', 'default': "''"},
        'bannerCode': {'type': 'INTEGER', 'default': '0'},
        'checkLogo': {'type': 'INTEGER', 'default': '0'},
        'holdingCode': {'type': 'INTEGER', 'default': '0'},
        'updateTime': {'type': 'INTEGER', 'default': '30'},
        'logoFileName': {'type': 'TEXT', 'default': "''"}, // ✅ ADD THIS LINE
        'checkSpecialAdv': {'type': 'INTEGER', 'default': '0'},
      };


      List<String> existingColumns = await migration.getTableColumns('tblStore');
      
      for (var entry in requiredColumns.entries) {
        String columnName = entry.key;
        String columnType = entry.value['type']!;
        String defaultValue = entry.value['default']!;
        
        if (!existingColumns.contains(columnName)) {
          bool added = await migration.addColumn(
            'tblStore', 
            columnName, 
            columnType, 
            defaultValue: defaultValue
          );
          
          if (added) {
            migrationReport['columnsAdded'].add('tblStore.$columnName');
            print('  ✅ Added column: $columnName ($columnType)');
          } else {
            migrationReport['errors'].add('Failed to add tblStore.$columnName');
          }
        }
      }
      
      print('✅ tblStore migration complete');
    }

    // ========== MIGRATE tblStoreCart ==========
    bool storeCartExists = await migration.tableExists('tblStoreCart');
    if (!storeCartExists) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblStoreCart(
          cartCode TEXT,
          storeCode INTEGER,
          FOREIGN KEY(storeCode) REFERENCES tblStore(storeCode),
          PRIMARY KEY(cartCode, storeCode)
        )
      ''');
      migrationReport['tablesCreated'].add('tblStoreCart');
      print('✅ Created tblStoreCart table');
    }

    // ========== MIGRATE tblLanguage ==========
    bool languageExists = await migration.tableExists('tblLanguage');
    if (!languageExists) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblLanguage(
          code INTEGER PRIMARY KEY,
          description TEXT NOT NULL,
          countryCodeDomain TEXT NOT NULL
        )
      ''');
      migrationReport['tablesCreated'].add('tblLanguage');
      print('✅ Created tblLanguage table');
    }

    // ========== MIGRATE tblLoyalty ==========
    bool loyaltyExists = await migration.tableExists('tblLoyalty');
    if (!loyaltyExists) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblLoyalty(
          loyaltyCode INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          lastName TEXT NOT NULL,
          cellNo TEXT NOT NULL
        )
      ''');
      migrationReport['tablesCreated'].add('tblLoyalty');
      print('✅ Created tblLoyalty table');
    }

    // ========== MIGRATE tblManager ==========
    bool managerExists = await migration.tableExists('tblManager');
    if (!managerExists) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblManager (
          code INTEGER,
          barcode TEXT,
          storeCode INTEGER,
          role INTEGER
        )
      ''');
      migrationReport['tablesCreated'].add('tblManager');
      print('✅ Created tblManager table');
    }else
    {
       Map<String, Map<String, String>> requiredColumns = {
        'code': {'type': 'INTEGER','default':'0'},
        'barcode':{'type': 'TEXT','default':"''"},
        'storeCode':{'type': 'INTEGER','default':'0'},
        'role': {'type': 'INTEGER', 'default': '0'}      
      };


      List<String> existingColumns = await migration.getTableColumns('tblManager');
      
      for (var entry in requiredColumns.entries) {
        String columnName = entry.key;
        String columnType = entry.value['type']!;
        String defaultValue = entry.value['default']!;
        
        if (!existingColumns.contains(columnName)) {
          bool added = await migration.addColumn(
            'tblManager', 
            columnName, 
            columnType, 
            defaultValue: defaultValue
          );
          
          if (added) {
            migrationReport['columnsAdded'].add('tblManager.$columnName');
            print('  ✅ Added column: $columnName ($columnType)');
          } else {
            migrationReport['errors'].add('Failed to add tblManager.$columnName');
          }
        }
      }
    }

    // ========== MIGRATE tblCart ==========
    bool cartExists = await migration.tableExists('tblCart');
    if (!cartExists) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS tblCart(
          code INTEGER PRIMARY KEY AUTOINCREMENT,
          cartCode TEXT,
          startDate TEXT,
          endDate TEXT,
          description TEXT
        )
      ''');
      migrationReport['tablesCreated'].add('tblCart');
      print('✅ Created tblCart table');
    }else
    {
       Map<String, Map<String, String>> requiredColumns = {
        'code': {'type': 'INTEGER','default':'0'},
        'cartCode':{'type': 'TEXT','default':"''"},
        'startDate':{'type': 'TEXT','default':''},
        'endDate': {'type': 'TEXT', 'default': ''}, 
        'description': {'type': 'TEXT', 'default': "''"}     
      };
      List<String> existingColumns = await migration.getTableColumns('tblCart');
      
      for (var entry in requiredColumns.entries) {
        String columnName = entry.key;
        String columnType = entry.value['type']!;
        String defaultValue = entry.value['default']!;
        
        if (!existingColumns.contains(columnName)) {
          bool added = await migration.addColumn(
            'tblCart', 
            columnName, 
            columnType, 
            defaultValue: defaultValue
          );
          
          if (added) {
            migrationReport['columnsAdded'].add('tblCart.$columnName');
            print('  ✅ Added column: $columnName ($columnType)');
          } else {
            migrationReport['errors'].add('Failed to add tblCart.$columnName');
          }
        }
      }
    }
  
    // Print migration summary
    print('\n📊 Migration Summary:');
    print('  Tables Created: ${migrationReport['tablesCreated'].length}');
    print('  Columns Added: ${migrationReport['columnsAdded'].length}');
    print('  Errors: ${migrationReport['errors'].length}');
    print('  Warnings: ${migrationReport['warnings'].length}');
    
    if (migrationReport['columnsAdded'].isNotEmpty) {
      print('\n  Columns Added:');
      for (var col in migrationReport['columnsAdded']) {
        print('    - $col');
      }
    }
    
    if (migrationReport['errors'].isNotEmpty) {
      print('\n  ⚠️ Errors:');
      for (var error in migrationReport['errors']) {
        print('    - $error');
      }
    }

    log.log('Database migration completed: $migrationReport', level: LogLevel.info);
    
    return migrationReport;

  } catch (e) {
    log.log('Critical error during migration: $e', level: LogLevel.error);
    print('❌ Critical migration error: $e');
    migrationReport['errors'].add('Critical error: $e');
    return migrationReport;
  }
}

Future<void> ensureAllTablesExist() async {
  await migrateDatabase();
}
// Helper method to ensure tables exist directly on a database instance
Future<void> _ensureTablesExistDirectly(Database db) async {
  try {
    // Check and create tblStore
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblStore(
        storeCode INTEGER PRIMARY KEY,
        storeName TEXT,
        address TEXT,
        softwareVersion TEXT,
        tax REAL,
        weightUnitCode INTEGER,
        languageCode INTEGER,
        loyaltyCode INTEGER DEFAULT 0,
        timeDelayAds INTEGER,
        cameraSwitchTime INTEGER,
        apiUrl TEXT,
        bannerCode INTEGER,
        checkLogo INTEGER,
        holdingCode INTEGER,
        updateTime INTEGER,
        logoFileName TEXT,
        timezone TEXT DEFAULT 'America/Chicago',
        checkSpecialAdv INTEGER
      )
    ''');
    
    // Check and create tblStoreCart
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblStoreCart(
        cartCode TEXT,
        storeCode INTEGER,
        FOREIGN KEY(storeCode) REFERENCES tblStore(storeCode),
        PRIMARY KEY(cartCode, storeCode)
      )
    ''');
    
    // Check and create tblLanguage
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblLanguage(
        code INTEGER PRIMARY KEY,
        description TEXT NOT NULL,
        countryCodeDomain TEXT NOT NULL
      )
    ''');
    
    // Check and create tblLoyalty
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblLoyalty(
        loyaltyCode INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        lastName TEXT NOT NULL,
        cellNo TEXT NOT NULL
      )
    ''');
    
    // Check and create tblManager
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblManager (
        code INTEGER,
        barcode TEXT,
        storeCode INTEGER
      )
    ''');
    
    // Check and create tblCart
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tblCart(
        code INTEGER PRIMARY KEY AUTOINCREMENT,
        cartCode TEXT,
        startDate TEXT,
        endDate TEXT,
        description TEXT
      )
    ''');
    
    print('✅ All core tables verified/created');
    
  } catch (e) {
    print('❌ Error ensuring tables exist: $e');
    rethrow;
  }
}
Future<void> createProductTable() async {
  final db = await database;
  // In your DatabaseHelper - update CREATE TABLE for tblProduct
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
            barcodeCoupon TEXT,
            categories INTEGER,
            total_weight_recordings INTEGER,
            storeCode TEXT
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
        endDate TEXT,
        description TEXT
      )
    ''');
    // Create tblStore table with timezone
    await db.execute('''
      CREATE TABLE tblStore(
        storeCode INTEGER PRIMARY KEY,
        storeName TEXT,
        address TEXT,
        softwareVersion TEXT,
        tax REAL,
        weightUnitCode INTEGER,
        languageCode INTEGER,
        loyaltyCode INTEGER DEFAULT 0,
        timeDelayAds INTEGER,
        cameraSwitchTime INTEGER,
        apiUrl TEXT,
        bannerCode INTEGER,
        checkLogo INTEGER,
        holdingCode INTEGER,
        updateTime INTEGER,
        logoFileName TEXT,
        timezone TEXT DEFAULT 'America/Chicago',
        checkSpecialAdv INTEGER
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
    // tblproduct - make sure storeCode is included
  await db.execute('''
    CREATE TABLE IF NOT EXISTS tblproduct(
      id INTEGER PRIMARY KEY,
      barcode TEXT,
      name TEXT,
      description TEXT,
      price REAL DEFAULT 0.0,
      finalPrice REAL DEFAULT 0.0,
      discountPrice REAL DEFAULT 0.0,
      couponPrice REAL DEFAULT 0.0,
      loyaltyPrice REAL DEFAULT 0.0,
      mean_weight REAL DEFAULT 0.0,
      w0 REAL, w1 REAL, w2 REAL,
      w3 REAL, w4 REAL, w5 REAL,
      w6 REAL, w7 REAL, w8 REAL,
      w9 REAL, w10 REAL,
      isPlu INTEGER DEFAULT 0,
      isPerEach INTEGER DEFAULT 0,
      tax REAL DEFAULT 0.0,
      categoryCode INTEGER DEFAULT 0,
      categories TEXT,
      barcodeCoupon TEXT,
      storeCode INTEGER DEFAULT 0,
      aisle TEXT,
      shelve TEXT,
      productX REAL DEFAULT 0.0,
      productY REAL DEFAULT 0.0,
      adv TEXT,
      last_updated TEXT,
      plu INTEGER DEFAULT 0,
      offers REAL DEFAULT 0.0,
      checkAge INTEGER DEFAULT 0,
      total REAL DEFAULT 0.0,
      quantity INTEGER DEFAULT 1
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
                               int timeDelayAds,int cameraSwitchTime,String apiUrl,int bannerCode,int checkLogo, 
                               int holdingCode, int updateTime,String? logoFileName,String? timezone,String? storeName,String? address,int checkSpecialAdv) async {
    final db = await database;
    final storeTimezone = timezone ?? 'America/Chicago';
    final storeLogoFileName = logoFileName ?? '';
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
        'storeName':storeName,
        'address':address,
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
        'logoFileName':storeLogoFileName,
        'timezone': storeTimezone,
        'checkSpecialAdv': checkSpecialAdv,
      });
    } else {
      // Update existing record
      await db.update(
        'tblStore',
        {
          'storeName':storeName,
          'address':address,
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
          'logoFileName':storeLogoFileName,
          'timezone': storeTimezone,
          'checkSpecialAdv': checkSpecialAdv,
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
      final List<Map<String, dynamic>> relations_codeCart = await db.query(
        'tblStoreCart',
        where: 'cartCode = ?',
        whereArgs: [codeCart],
      );
       if (relations_codeCart.isEmpty) {
          // Insert only if it doesn't exist
          await db.insert('tblStoreCart', {
            'cartCode': codeCart,
            'storeCode': storeCode,
          });
       }else
       {
        await db.update(
          'tblStoreCart', 
          {'storeCode': storeCode,},
            where: 'cartCode = ?',
            whereArgs: [codeCart],
          );
       }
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
        'endDate': formatDateForDatabase(nextYear),
        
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
        tblStore.storeName,
        tblStore.address,
        tblStore.tax, 
        tblStore.weightUnitCode,
        tblStore.cameraSwitchTime,
        tblStore.apiUrl,
        tblStore.bannerCode,
        tblStore.checkLogo,
        tblStore.holdingCode,
        tblStore.updateTime,
        tblStore.logoFileName,
        tblStore.timezone,
        tblStore.checkSpecialAdv,
        tblStoreCart.cartCode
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
  // Insert or update store information with provided data
Future<void> insertOrUpdateInfoStore(int storeCode, Map<String, dynamic> storeData) async {
  try {
    log.log('🔄 Updating store info for code: $storeCode', level: LogLevel.info);
    
    final db = await database;
    final Map<String, dynamic> dataToInsert = {
      'storeCode': storeData['storeCode'],
      'storeName': storeData['storeName'],
      'bannerCode': storeData['bannerCode'],
      'address': storeData['address'],
      'logoFileName': storeData['logoFileName'],
      'timezone': storeData['timezone'],
      'updateTime': storeData['updateTime'],
      'checkLogo': storeData['checkLogo'],
      'languageCode': storeData['languageCode'],
      'timeDelayAds': storeData['timeDelayAds'],
      'loyaltyCode': storeData['loyaltyCode'],
      'weightUnitCode': storeData['weightUnitCode'],
      'tax': storeData['tax'],
      'checkSpecialAdv': storeData['checkSpecialAdv'] ?? 0,
      // Add other fields from your tblStore schema
      // Example:
      // 'address': storeData['address'],
      // 'city': storeData['city'],
      // 'phone': storeData['phone'],
      // etc.
    };
    // Check if store exists
    final List<Map<String, dynamic>> existing = await db.query(
      'tblStore',
      where: 'storeCode = ?',
      whereArgs: [storeCode],
    );
    
    if (existing.isNotEmpty) {
      // Update existing record
      final updateCount = await db.update(
        'tblStore',
        dataToInsert,
        where: 'storeCode = ?',
        whereArgs: [storeCode],
      );
      log.log('✅ Store info updated for code: $storeCode ($updateCount rows)', level: LogLevel.info);
    } else {
      // Insert new record
      await db.insert(
        'tblStore',
        dataToInsert,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      log.log('✅ Store info inserted for code: $storeCode', level: LogLevel.info);
    }
  } catch (e) {
    log.log('❌ Error updating store info: $e', level: LogLevel.error);
  }
}
  /// Insert or update products - always sets storeCode
Future<void> insertOrUpdateProducts(
    List<Map<String, dynamic>> products, {int? storeCode}) async {
  final db = await database;
  await db.transaction((txn) async {
    for (var product in products) {
      final Map<String, dynamic> productData = Map.from(product);

      // ── Handle storeCodes → storeCode ──────────────────────
      // Backend sends storeCodes as "3,4" or ["3","4"]
      // We store as comma-separated string in storeCode column
      if (productData.containsKey('storeCodes')) {
        final raw = productData['storeCodes'];
        if (raw != null) {
          // Could be a List or a comma-separated String
          if (raw is List) {
            productData['storeCode'] = raw.join(',');
          } else {
            productData['storeCode'] = raw.toString();
          }
        }
        productData.remove('storeCodes'); // remove — not a column
      } else if (storeCode != null) {
        productData['storeCode'] = storeCode.toString();
      }

      // Remove fields not in local table
      productData.remove('streamTimestamp');
      //productData.remove('total_weight_recordings');
      await txn.insert(
        'tblproduct',
        productData,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  });
  print('✅ Inserted/updated ${products.length} products');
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
  Future<Map<String, dynamic>?> getProductByBarcode(
    String barcode, {String? cartCode}) async {
       final db = await database;
  try {
      Map<String, dynamic>? rawProduct;
      // Query the product table for matching barcode
      if (cartCode != null && cartCode.isNotEmpty) {
      final storeResult = await db.rawQuery('''
        SELECT storeCode FROM tblStoreCart
        WHERE cartCode = ?
      ''', [cartCode]);
      
      if (storeResult.isNotEmpty) {
        final storeCode = storeResult.first['storeCode'];
                final List<Map<String, dynamic>> results = await db.query(
          'tblproduct',
          where: 'barcode = ? AND (\',\' || storeCode || \',\') LIKE \'%,\' || ? || \',%\'',
          whereArgs: [barcode, storeCode.toString()],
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
          'categories' : product['categories'] ?? 0,
        };
      }
      } else {
       //log.log('No product found for barcode: $barcode', level: LogLevel.info);
        return null;
      }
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
// ─── Helper: Get storeCode for a cart ────────────────────────────────────────
Future<int?> _getStoreCodeForCart(String? cartCode) async {
  if (cartCode == null || cartCode.isEmpty) return null;
  
  try {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT storeCode FROM tblStoreCart 
      WHERE cartCode = ?
      LIMIT 1
    ''', [cartCode]);
    
    if (result.isNotEmpty) {
      return result.first['storeCode'] as int?;
    }
  } catch (e) {
    print('⚠️ _getStoreCodeForCart error: $e');
  }
  return null;
}
///////////////////////////////////////offer///////////////////////////////////////////
Future<List<Map<String, dynamic>>> getOfferProducts(
    {String? cartCode}) async {
  final db = await database;
  try {
    final int? storeCode = await _getStoreCodeForCart(cartCode);

    // Build where clause
    String where = 'offers = 1';
    List<dynamic> whereArgs = [];

    if (storeCode != null) {
      where += ' AND (\',\' || storeCode || \',\') LIKE \'%,\' || ? || \',%\'';
      whereArgs.add(storeCode.toString());
    }

    final List<Map<String, dynamic>> results = await db.query(
      'tblproduct',
      where: where,
      whereArgs: whereArgs,
    );

    final appDir = Directory.current.path;

    return results.map((product) {
      return {
        'id':           product['id'],
        'name':         product['name'],
        'barcode':      product['barcode'],
        'price':        product['price'],
        'final_price':  product['final_price'],
        'description':  product['description'],
        'image':        '$appDir/drovver/images/products/'
                        '${product['barcode']}.png',
        'aisle':        product['aisle'],
        'shelve':       product['shelve'],
        'productX':     product['productX'],
        'productY':     product['productY'],
        'adv':          product['adv'],
        'perEachPLU':   product['perEachPLU'],
        'discountPrice':product['discountPrice'],
        'loyaltyPrice': product['loyaltyPrice'],
        'couponPrice':  product['couponPrice'],
        'barcodeCoupon':product['barcodeCoupon'],
        'storeCode':    product['storeCode'],
      };
    }).toList();

  } catch (e) {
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
Future<List<Map<String, dynamic>>> getProductsByWeight(
    double weight, {
    double tolerance = 0.001,
    String? cartCode,
  }) async {
  final db = await database;
  try {
    final int? storeCode = await _getStoreCodeForCart(cartCode);

    String where = 'mean_weight BETWEEN ? AND ?';
    List<dynamic> whereArgs = [weight - tolerance, weight + tolerance];

    if (storeCode != null) {
      where += ' AND (\',\' || storeCode || \',\') LIKE \'%,\' || ? || \',%\'';
      whereArgs.add(storeCode.toString());
    }

    final results = await db.query(
      'tblproduct',
      where: where,
      whereArgs: whereArgs,
    );

    print('✅ getProductsByWeight: found ${results.length} products '
          'near weight=${weight}kg ±$tolerance');
    return results;

  } catch (e) {
    print('Error getProductsByWeight: $e');
    return [];
  }
}
/// Get all products - filters by storeCode if cartCode is provided
Future<List<Map<String, dynamic>>> getAllProducts(
    {String? cartCode}) async {
  final db = await database;

  // If cartCode provided, filter by store
  if (cartCode != null && cartCode.isNotEmpty) {
    try {
      // Get storeCode for this cart
      final storeResult = await db.rawQuery('''
        SELECT storeCode FROM tblStoreCart 
        WHERE cartCode = ?
        LIMIT 1
      ''', [cartCode]);

      if (storeResult.isNotEmpty) {
        final storeCode = storeResult.first['storeCode'];

        print('📦 getAllProducts: filtering by '
              'storeCode=$storeCode for cart=$cartCode');

        final products = await db.rawQuery('''
          SELECT * FROM tblproduct
          WHERE (',' || storeCode || ',') LIKE '%,' || ? || ',%'
        ''', [storeCode.toString()]);

        print('✅ Found ${products.length} products '
              'for storeCode=$storeCode');
        return products;
      }
    } catch (e) {
      print('⚠️ getAllProducts storeCode lookup failed: $e');
    }
  }

  // Default: return all products (backward compatible)
  print('📦 getAllProducts: no cartCode provided, '
        'returning all products');
  return await db.query('tblproduct');
}

  Future<Map<String, dynamic>?> getCouponByBarcode(
    String barcode, {String? cartCode}) async {
  final db = await database;
  try {
    final int? storeCode = await _getStoreCodeForCart(cartCode);

    String where = 'barcodeCoupon = ?';
    List<dynamic> whereArgs = [barcode];

    if (storeCode != null) {
      where += ' AND (\',\' || storeCode || \',\') LIKE \'%,\' || ? || \',%\'';
      whereArgs.add(storeCode.toString());
    }

    final result = await db.query(
      'tblproduct',
      where: where,
      whereArgs: whereArgs,
    );

    if (result.isNotEmpty) {
      return {
        'productId':   result.first['id'],
        'couponPrice': result.first['couponPrice'],
      };
    }

    // Fallback without storeCode
    if (storeCode != null && result.isEmpty) {
      print('⚠️ getCouponByBarcode: not found with storeCode, trying without');
      final fallback = await db.query(
        'tblproduct',
        where: 'barcodeCoupon = ?',
        whereArgs: [barcode],
      );
      if (fallback.isNotEmpty) {
        return {
          'productId':   fallback.first['id'],
          'couponPrice': fallback.first['couponPrice'],
        };
      }
    }

    return null;
  } catch (e) {
    print('Error getCouponByBarcode: $e');
    return null;
  }
}
  Future<Map<String, dynamic>?> getProductById(
    int id, {String? cartCode}) async {
  final db = await database;
  try {
    final int? storeCode = await _getStoreCodeForCart(cartCode);

    String where = 'id = ?';
    List<dynamic> whereArgs = [id];

    if (storeCode != null) {
      where += ' AND (\',\' || storeCode || \',\') LIKE \'%,\' || ? || \',%\'';
      whereArgs.add(storeCode.toString());
    }

    final result = await db.query(
      'tblproduct',
      where: where,
      whereArgs: whereArgs,
    );

    if (result.isNotEmpty) return result.first;

    // Fallback without storeCode filter
    if (storeCode != null) {
      print('⚠️ getProductById: not found with storeCode, trying without');
      final fallback = await db.query(
        'tblproduct',
        where: 'id = ?',
        whereArgs: [id],
      );
      return fallback.isNotEmpty ? fallback.first : null;
    }

    return null;
  } catch (e) {
    print('Error getProductById: $e');
    return null;
  }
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
      whereArgs: [barcode, mainglobals.storeCode ],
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
      print('Loaded ${result.length} categories'); // Debug
      return result;
    } catch (e) {
     //log.log('Error loading categories: $e', level: LogLevel.error);
      return [];
    }
  }
  ///////////////////////////////////////////////////////////Time Zone////////////////////////////////////////////
  // Get timezone from store
Future<String?> getStoreTimezone(String cartSerialNumber) async {
  try {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT s.timezone 
      FROM tblStore s
      JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
      WHERE sc.cartCode = ?
    ''', [cartSerialNumber]);
    
    if (result.isNotEmpty && result.first['timezone'] != null) {
      final timezone = result.first['timezone'] as String;
      //log.log('Retrieved timezone: $timezone for cart: $cartSerialNumber', level: LogLevel.info);
      return timezone;
    }
    
    //log.log('No timezone found, using default: America/Chicago', level: LogLevel.warning);
    return 'America/Chicago'; // Default timezone
  } catch (e) {
    //log.log('Error getting store timezone: $e', level: LogLevel.error);
    return 'America/Chicago'; // Fallback to default
  }
}
// Update timezone for a specific store
Future<void> updateStoreTimezone(int storeCode, String timezone) async {
  try {
    final db = await database;
    await db.update(
      'tblStore',
      {'timezone': timezone},
      where: 'storeCode = ?',
      whereArgs: [storeCode],
    );
    //log.log('Updated timezone to $timezone for store $storeCode', level: LogLevel.info);
    print('✅ Updated timezone to $timezone for store $storeCode');
  } catch (e) {
    //log.log('Error updating timezone: $e', level: LogLevel.error);
    print('❌ Error updating timezone: $e');
  }
}
  Future<void> setTimezoneFromStore(String cartSerialNumber) async {
  try {
    // Get timezone from database
    String? timezone = await getStoreTimezone(cartSerialNumber);
    
    // Default to Central Time if not set
    //timezone ??= 'America/Chicago';
    
    //log.log('Setting system timezone to: $timezone', level: LogLevel.info);
    print('🌍 Setting system timezone to: $timezone');
    
    Process process = await Process.start(
      'sudo',
      ['-S', 'timedatectl', 'set-timezone', timezone!],
      environment: Platform.environment,
    );
    
    process.stdin.writeln('Asmsaf1657\$');
    await process.stdin.flush();
    
    final exitCode = await process.exitCode;
    final stderr = await process.stderr.transform(utf8.decoder).join();
    
    if (exitCode == 0) {
      //log.log('✅ Timezone set successfully to: $timezone', level: LogLevel.info);
      print('✅ Timezone set successfully to: $timezone');
    } else {
      //og.log('❌ Failed to set timezone: $stderr', level: LogLevel.error);
      print('❌ Failed to set timezone: $stderr');
    }
  } catch (e) {
    //log.log('Error setting timezone: $e', level: LogLevel.error);
    print('❌ Error setting timezone: $e');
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
    print('✅ Updated product $productId mean_weight: $meanWeight kg');
  } catch (e) {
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
      columns: [
        'id', 'barcode', 'name', 'mean_weight',
        'w0', 'w1', 'w2',  'w3',  'w4',
        'w5', 'w6', 'w7',  'w8',  'w9', 'w10',
      ],
      where: 'id = ?',
      whereArgs: [productId],
    );

    if (result.isNotEmpty) {
      final product = result.first;

      // Count non-null weight recordings
      int recordingCount = 0;
      for (int i = 0; i <= 10; i++) {
        final weight = product['w$i'];
        final weightValue = weight is num ? weight.toDouble() : 0.0;
        if (weightValue > 0) recordingCount++;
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

      final meanWeight = product['mean_weight'];
      final meanWeightValue =
          meanWeight is num ? meanWeight.toDouble() : null;

      return {
        'id':                product['id'],
        'barcode':           product['barcode'],
        'name':              product['name'],
        'mean_weight':       meanWeightValue,
        'recording_count':   recordingCount,
        'learning_stage':    learningStage,
        'has_sufficient_data': recordingCount >= 3,
      };
    }
    return null;
  } catch (e) {
    print('Error getProductWeightStatus: $e');
    return null;
  }
}
  //////////////////////////////Special Advertisment///////////////////////////////////////////
  Future<int> getCheckSpecialAdv() async {
    try {
      final db = await database;
      final List<Map<String, dynamic>> result = await db.query(
        'tblStore',
        columns: ['checkSpecialAdv'],
        limit: 1,
      );
      
      if (result.isNotEmpty && result.first['checkSpecialAdv'] != null) {
        return result.first['checkSpecialAdv'] as int;
      }
      return 0; // Default to 0 if not found
    } catch (e) {
      log.log('Error getting checkSpecialAdv: $e', level: LogLevel.error);
      return 0;
    }
  }
}
// Add this class at the top of database_helper.dart, after imports
class DatabaseMigration {
  final Database db;
  final LoggingService log = LoggingService();

  DatabaseMigration(this.db);

  // Check if a column exists in a table
  Future<bool> columnExists(String tableName, String columnName) async {
    try {
      final result = await db.rawQuery('PRAGMA table_info($tableName)');
      return result.any((column) => column['name'] == columnName);
    } catch (e) {
      log.log('Error checking column $columnName in $tableName: $e', level: LogLevel.error);
      return false;
    }
  }

  // Check if a table exists
  Future<bool> tableExists(String tableName) async {
    try {
      final result = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [tableName]
      );
      return result.isNotEmpty;
    } catch (e) {
      log.log('Error checking table $tableName: $e', level: LogLevel.error);
      return false;
    }
  }

  // Get all columns in a table
  Future<List<String>> getTableColumns(String tableName) async {
    try {
      final result = await db.rawQuery('PRAGMA table_info($tableName)');
      return result.map((column) => column['name'] as String).toList();
    } catch (e) {
      log.log('Error getting columns for $tableName: $e', level: LogLevel.error);
      return [];
    }
  }

  // Add a column to a table
  Future<bool> addColumn(String tableName, String columnName, String columnType, {String? defaultValue}) async {
    try {
      String sql = 'ALTER TABLE $tableName ADD COLUMN $columnName $columnType';
      if (defaultValue != null) {
        sql += ' DEFAULT $defaultValue';
      }
      await db.execute(sql);
      log.log('✅ Added column $columnName to $tableName', level: LogLevel.info);
      print('✅ Added column $columnName to $tableName');
      return true;
    } catch (e) {
      log.log('❌ Error adding column $columnName to $tableName: $e', level: LogLevel.error);
      print('❌ Error adding column $columnName to $tableName: $e');
      return false;
    }
  }
  
}

