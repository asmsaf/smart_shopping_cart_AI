import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'main_app_screen.dart';
import 'package:window_manager/window_manager.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'database_helper.dart';
import 'api_service.dart';
import 'cart_position_service.dart';
import 'dart:async';
import 'dart:io';
import 'network_connectivity_service.dart';
import 'version_manager.dart';
import 'package:path/path.dart' as path;
import 'package:http/http.dart' as http;
//import 'package:flutter/foundation.dart';



  // Add this import for jsonEncode/jsonDecode

// Global variables for API service and DB helper
final DatabaseHelper dbHelper = DatabaseHelper();
//late BluetoothService bluetoothService;
// TODO: Replace with your actual server URL
String ip_server="api.aptinet.com";
final ApiService apiService = ApiService(baseUrl: 'http://$ip_server:3002',baseUrlApi: 'http://$ip_server:3002');
int? storeCode;
int? holdingCode;
int? bannerCode;
// Global variables for cart identification
String? cartSerialNumber;
String? logoPath;
// Global flag for database initialization status
bool _isDatabaseInitialized = false;
bool isLicenseValid = false;
late NetworkConnectivityService _networkService;
final LoggingService log = LoggingService();
final VersionManager versionManager = VersionManager(
  apiService: apiService, // Pass apiService
  dbHelper: dbHelper
);

Future<void> _startPythonBeaconScanner() async {
  try {
    final appDir = Directory.current.path;
    final pythonScript = File(path.join(appDir, 'drovver', 'py', 'python_scripts.py'));
    
    if (await pythonScript.exists()) {
      log.log('Starting Python beacon scanner...', level: LogLevel.info);
      Process.run('python3', [pythonScript.path]);
    } else {
      log.log('Python script not found at ${pythonScript.path}', level: LogLevel.error);
    }
  } catch (e) {
    log.log('Error starting Python beacon scanner: $e', level: LogLevel.error);
  }
}
Future<void> setBluetooth_Advertising_Data() async {
 try {
  
    // Run a Python script on the Raspberry Pi to start advertising
    final appDir = Directory.current.path;
    final pythonScript = File(path.join(appDir, 'drovver', 'py', 'python_scripts.py'));
    
    if (await pythonScript.exists()) {
      Process.run('python3', [pythonScript.path]);
     // log.log('Started advertising for cart $cartId', level: LogLevel.info);
     }
    
  } catch (e) {
    log.log('Error starting cart advertising: $e', level: LogLevel.error);
  }
}
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = LoggingService();
  


  // Optional: Wait for beacon positions to load before proceeding
  await Future.delayed(Duration(seconds: 1)); // Simple delay (not ideal)
  // Initialize database FFI for Linuexit
  
  try {
    await dbHelper.initDatabaseFfi();
    log.log('Database FFI initialized successfully',level: LogLevel.info);

  } catch (e) {
    log.log('Database FFI initialized successfully',level: LogLevel.info);
  }

  // Get Raspberry Pi serial number
  try {
    cartSerialNumber = await dbHelper.getRaspberryPiSerial();
    print('Raspberry Pi Serial Number: $cartSerialNumber');
  } catch (e) {
    print('Error getting Raspberry Pi serial number: $e');
    cartSerialNumber = 'unknown_${DateTime.now().millisecondsSinceEpoch}';
    print('Using fallback serial number: $cartSerialNumber');
  }
  
  await windowManager.ensureInitialized();
  await windowManager.setFullScreen(true);
  await setBluetooth_Advertising_Data();
 // Create and initialize position service
  final positionService = CartPositionService(
    apiService: apiService,
    dbHelper: dbHelper,
    cartSerialNumber: cartSerialNumber ?? 'default-cart',
  );
  try {
    _isDatabaseInitialized = await initializeDatabase();
    log.log('Database initialized: $_isDatabaseInitialized',level: LogLevel.info);
    print('Database initialized: $_isDatabaseInitialized');
  } catch (e) {
    log.log('Error during main database initialization: $e',level: LogLevel.info);
    print('Error during main database initialization: $e');
  }

  runApp(MyApp());
  // Start Bluetooth connections in background after app is running
  
}

Future<bool> initializeDatabase() async {
  try {
    // Create tblproduct table if it doesn't exist
     // Add this line
    
    await dbHelper.createProductTable();
    if (cartSerialNumber == null || cartSerialNumber!.isEmpty) {
      log.log('Warning: Invalid serial number, using fallback', level: LogLevel.info);
      print('Warning: Invalid serial number, using fallback');
      cartSerialNumber = 'unknown_${DateTime.now().millisecondsSinceEpoch}';
    }

    // Initialize the cart info in local database using Raspberry Pi serial number
    Map<String, dynamic> cartInfo = await dbHelper.initCartInfo(cartSerialNumber!);
    log.log('Local cart info initialized: $cartInfo', level: LogLevel.info);
    print('Local cart info initialized: $cartInfo');

    // Check for any pending updates from previous runs (do this before network checks)
    bool updatesApplied = await versionManager.checkPendingUpdates();
    if (updatesApplied) {
      log.log('Updates were applied on startup', level: LogLevel.info);
      print('Updates were applied on startup');
    }

    // Try to establish network connectivity with shorter timeout for startup
    // Use fewer retries at startup to not delay the app launch too much
    bool isNetworkAvailable = await apiService.ensureNetworkConnectivity(
      maxRetries: 3, // Shorter retry count for startup
      retryInterval: 2, // Shorter intervals
    );

    if (isNetworkAvailable) {
      log.log('Network is available, proceeding with server sync', level: LogLevel.info);

      // Try to sync with server
      try {
         // Sync loyalty data
      await apiService.syncLoyaltyData(cartSerialNumber!);
      
      
        // Sync languages from server
      
        bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
        log.log('Sync with server ${syncResult ? 'successful' : 'failed'}', level: LogLevel.info);
        if (cartSerialNumber != null) {
          await apiService.syncLanguages(cartSerialNumber!);  // Use ! after null check
        } else {
          log.log('Cannot sync languages: cartSerialNumber is null', level: LogLevel.warning);
          print('Cannot sync languages: cartSerialNumber is null');
        }
      
      // Get language code from store
      // Get language code from store
        final languageCode = await apiService.getStoreLanguageCode(cartSerialNumber);
        if (languageCode != null) {
          final db = await dbHelper.database;
          final language = await db.query(
            'tblLanguage',
            where: 'code = ?',
            whereArgs: [languageCode],
          );
          
          if (language.isNotEmpty) {
            final langDesc = language.first['countryCodeDomain'] as String;
          
            // Map the language description to the correct language code
            log.log('Setting locale to: $langDesc from server', level: LogLevel.info);
            final locale = Locale(langDesc);
            MyApp._instance?._state?.setLocale(locale);
          }
        }
       
        // Add this new section to fetch storeCode
        Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!);
        if (storeDetails != null) {
          //storeCode = storeDetails['storeCode'];
           holdingCode = storeDetails['holdingCode'];
           bannerCode = storeDetails['bannerCode'];
           if(storeDetails['checkLogo']==0) 
           {
             final String logoFileName = 'logo$bannerCode$holdingCode.png';
             final String logoPath = '/home/asmsaf/drovver/images/$logoFileName';
             File logoFile = File(logoPath);
              if (await logoFile.exists()) {
                await logoFile.delete();

                print('Logo file $logoPath deleted successfully');
                bool updateSuccess = await apiService.updateCheckLogo(cartSerialNumber!);
                if (updateSuccess) {
                  log.log('Successfully updated checkLogo to 1 on server for cart $cartSerialNumber', level: LogLevel.info);
                  print('Successfully updated checkLogo to 1 on server for cart $cartSerialNumber');
                } else {
                  log.log('Failed to update checkLogo on server for cart $cartSerialNumber', level: LogLevel.error);
                  print('Failed to update checkLogo on server for cart $cartSerialNumber');
                }
              } else {
                print('Logo file $logoPath not found');
              }
           }
        }

        if (holdingCode != null && bannerCode != null ) {
          log.log('Retrieved storeCode from server: $bannerCode$holdingCode', level: LogLevel.info);
          print('Retrieved storeCode from server: $bannerCode$holdingCode');
          if (bannerCode! > 0 && holdingCode! > 0) {
            logoPath = await apiService.checkAndDownloadLogo(bannerCode!,holdingCode!);
            if (logoPath != null) {
              log.log('Logo is available at: $logoPath', level: LogLevel.info);
              print('Logo is available at: $logoPath');
            }
          }
        }

        // Verify cart with server
        bool verifyResult = await apiService.verifyCartInfo(cartSerialNumber!);
        log.log('Cart verification ${verifyResult ? 'successful' : 'failed'}', level: LogLevel.info);
      } catch (e) {
        log.log('Error during server sync: $e', level: LogLevel.info);
        print('Error during server sync: $e');
      }
    } else {
      log.log('Network not available at startup, proceeding in offline mode', level: LogLevel.info);
      print('Network not available at startup, proceeding in offline mode');

      // Try to use cached store details from the database
      /*try {
        Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!);
        if (storeDetails != null) {
          storeCode = storeDetails['storeCode'];
          log.log('Using cached store details: $storeDetails', level: LogLevel.info);
          print('Using cached store details: $storeDetails');

          // Check for locally stored logo
          if (storeCode != null && storeCode! > 0) {
            final appDir = Directory(Directory.current.path);
            final String appDirPath = appDir.path;
            final String logoDir = '$appDirPath/drovver/images/';
            final String logoFilename = 'logo$storeCode.png';
            final String logoPath = '$logoDir$logoFilename';

            final logoFile = File(logoPath);
            if (await logoFile.exists()) {
              log.log('Using locally cached logo: $logoPath', level: LogLevel.info);
              print('Using locally cached logo: $logoPath');
            }
          }
        }
      } catch (e) {
        log.log('Error retrieving cached store details: $e', level: LogLevel.info);
        print('Error retrieving cached store details: $e');
      }*/
    }

    return true;
  } catch (e) {
    log.log('Error during database initialization: $e', level: LogLevel.info);
    print('Error during database initialization: $e');
    return false;
  }
}


// Add this method to schedule background sync attempts
// In main.dart, update the _scheduleBackgroundSync method:
/*void _scheduleBackgroundSync() {
  Timer.periodic(Duration(seconds: 5), (timer) async {
    log.log('Attempting background sync with server...', level: LogLevel.info);
    print('Attempting background sync with server...');

    // Force a network check even if in offline mode
    bool isNetworkAvailable = await apiService.ensureNetworkConnectivity(
        maxRetries: 2,
        forceCheck: true  // Add this parameter
    );

    if (isNetworkAvailable) {
      log.log('Network is now available, syncing data...', level: LogLevel.info);
      print('Network is now available, syncing data...');

      try {
        bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
        log.log('Background sync with server ${syncResult ? 'successful' : 'failed'}', level: LogLevel.info);
        print('Background sync with server ${syncResult ? 'successful' : 'failed'}');

        // If we successfully synced, we can cancel the periodic timer
        timer.cancel();
        log.log('Background sync completed, timer cancelled', level: LogLevel.info);
        print('Background sync completed, timer cancelled');
      } catch (e) {
        log.log('Error during background sync: $e', level: LogLevel.info);
        print('Error during background sync: $e');
      }
    } else {
      log.log('Network still not available, will retry later', level: LogLevel.info);
      print('Network still not available, will retry later');
    }
  });
}*/

class MyApp extends StatefulWidget {
  const MyApp({Key? key}) : super(key: key);
  static MyApp? _instance;  // Add this to keep track of the instance
  _MyAppState? get _state => _instance?._state;
  
  @override
  _MyAppState createState() {
    _instance = this;  // Store the instance
    return _MyAppState();
  }
}

class _MyAppState extends State<MyApp> {
  Timer? _syncTimer;
  Locale _locale = const Locale('en', ''); // Initialize with default locale
  bool _isNetworkAvailable = true; 
  late NetworkConnectivityService _networkService;
  bool _isLocaleLoaded = false; // Add this field
  late Future<List<Locale>> _supportedLocalesFuture; // Store the future for supported locales

  void setLocale(Locale locale) {
    if (mounted) {
      setState(() {
        _locale = locale;
      });
    }
  }
  @override
  void initState() {
    super.initState();
    
    _initNetworkMonitoring();
    _supportedLocalesFuture = _getSupportedLocales(); // Initialize the future
    _loadInitialLocale().then((_) {
      if (mounted) {
        setState(() {
          _isLocaleLoaded = true;
        });
      }
    });
  }
  
   Future<void> _loadInitialLocale() async {
  try {
    final db = await dbHelper.database;
    
    // Get the store's language code
    final storeLang = await db.rawQuery('''
      SELECT s.languageCode 
      FROM tblStore s
      JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
      WHERE sc.cartCode = ?
    ''', [cartSerialNumber!]);
    
    if (storeLang.isNotEmpty && storeLang.first['languageCode'] != null) {
      final langCode = storeLang.first['languageCode'] as int;
      final language = await db.query(
        'tblLanguage',
        where: 'code = ?',
        whereArgs: [langCode],
      );
      
      if (language.isNotEmpty) {
        final langDesc = language.first['countryCodeDomain'] as String;
        log.log('Setting locale to: $langDesc', level: LogLevel.info);
        
        if (mounted) {
          setState(() {
            _locale = Locale(langDesc);
            _isLocaleLoaded = true;
          });
        }
      } else {
        log.log('No language found for code: $langCode', level: LogLevel.warning);
        if (mounted) {
          setState(() {
            _isLocaleLoaded = true;
          });
        }
      }
    } else {
      log.log('No languageCode found for store', level: LogLevel.warning);
      if (mounted) {
        setState(() {
          _isLocaleLoaded = true;
        });
      }
    }
  } catch (e) {
    log.log('Error loading initial locale: $e', level: LogLevel.error);
    if (mounted) {
      setState(() {
        _isLocaleLoaded = true;
      });
    }
  }
}
// In main.dart, replace the supportedLocales in the MaterialApp builder:

Future<List<Locale>> _getSupportedLocales() async {
  try {
    final db = await dbHelper.database;
    final languages = await db.query('tblLanguage');
    return languages.map((lang) {
      final countryCode = lang['countryCodeDomain'] as String;
      return Locale(countryCode, '');
    }).toList();
  } catch (e) {
    log.log('Error fetching supported locales: $e', level: LogLevel.error);
    // Fallback to default locales if there's an error
    return [const Locale('en', ''), const Locale('es', '')];
  }
}
 
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Locale>>(
      future: _supportedLocalesFuture,
      builder: (context, snapshot) {
      final supportedLocales = snapshot.data ?? [const Locale('en', ''), const Locale('es', ''), const Locale('de', ''), const Locale('ch', ''),
      const Locale('fr', ''), const Locale('tr', ''), const Locale('gr', ''), const Locale('ar', ''), const Locale('it', '')];
    return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: '', 
          supportedLocales: supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          locale: _locale,
          home: _isLocaleLoaded ? SplashScreen() : Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      },
    );
  }

    void _initNetworkMonitoring() {
  _networkService = NetworkConnectivityService(
    apiService: apiService,
    onNetworkAvailable: () async {
      // This is called when network becomes available
      log.log('Network became available, syncing data...', level: LogLevel.info);
      
      try {
        bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
        log.log('Background sync with server ${syncResult ? 'successful' : 'failed'}', level: LogLevel.info);
        
        // If we have a store code, try to download the logo
        if ((bannerCode != null && holdingCode != null)  && (bannerCode! > 0 && holdingCode! > 0)) {
          logoPath = await apiService.checkAndDownloadLogo(bannerCode!, holdingCode!);
          if (logoPath != null) {
            log.log('Logo is available at: $logoPath', level: LogLevel.info);
            // Optionally refresh UI if needed
          }
        }
        
        // Optionally refresh UI to show online status
        setState(() {
          _isNetworkAvailable = true;
          // Update any UI elements that show network status
        });
      } catch (e) {
        log.log('Error during network recovery sync: $e', level: LogLevel.error);
      }
    },
    onNetworkLost: () {
      // This is called when network is lost
      log.log('Network connection lost, operating in offline mode', level: LogLevel.info);
      
      // Optionally update UI to show offline status
      setState(() {
        _isNetworkAvailable = false;
        // Update any UI elements that show network status
      });
    },
  );
  
  // Start monitoring network status
  _networkService.startMonitoring();
}

 @override
  void dispose() {
    // Stop the network monitoring when the app is disposed
    _networkService.stopMonitoring();
    _syncTimer?.cancel(); 
    super.dispose();
  }
}



// Add to main.dart
/*class NetworkStatusService {
  Timer? _periodicCheck;
  final ApiService apiService;
  final Function onNetworkAvailable;

  NetworkStatusService({
    required this.apiService,
    required this.onNetworkAvailable,
  });

  // In the NetworkStatusService.startMonitoring method:
  void startMonitoring() {
    _periodicCheck = Timer.periodic(Duration(seconds: 3), (timer) async {
      if (apiService.offlineMode) {
        // Force network check even in offline mode
        bool isAvailable = await apiService.ensureNetworkConnectivity(
            maxRetries: 1,
            forceCheck: true  // Add this parameter
        );

        if (isAvailable) {
          log.log('Network became available while app was running', level: LogLevel.info);
          print('Network became available while app was running');

          // Reset offline mode
          apiService.resetOfflineMode();

          // Notify the app that the network is available
          onNetworkAvailable();
        }
      }
    });
  }

  void stopMonitoring() {
    _periodicCheck?.cancel();
    _periodicCheck = null;
  }
}*/
class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);


  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _version = '';
  String _cartStatus = '';
  bool _isCartVerified = false;
  bool _dbInitError = false;
  File? _logoFile;
  bool _checkingForUpdates = false;
  double _downloadProgress = 0.0;
  bool _isLoadingData = false;
  final String _loadingMessage = '';
  final bool _minimumDelayCompleted = false;
  Timer? _syncTimer; // Timer for periodic sync
  double _syncProgress = 0.0; // Progress value (0.0 to 1.0)
  String _syncStatus = 'Initializing...'; // Status message

  @override
  void initState() {
    super.initState();
    _initializeApp();
    //_startMinimumDelayTimer(); // Start the minimum delay timer
  }

 /* void _startMinimumDelayTimer() {
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _minimumDelayCompleted = true;
        });
        _navigateToMainAppScreenIfReady();
      }
    });
  }*/

  Future<void> _initializeApp() async {
    await _fetchVersion();
    await _loadLogo();
    await _checkCartStatus();
    //await _checkForUpdates();
    await _initializeDatabase(); // Initialize database and fetch data
    await Future.delayed(Duration(seconds: 1));
    if (mounted) {
      setState(() {
        _isLoadingData = false;
      });
      _navigateToMainAppScreenIfReady();
    }
  }
  
  Future<void> _syncData() async {
  try {
    
  
  
    
    // Get the last sync timestamp
    final lastUpdated = await dbHelper.getLastSyncTimestamp();

    // Fetch updated products from the server
    final updatedProducts = await apiService.fetchUpdatedProducts(lastUpdated ?? '1970-01-01T00:00:00Z');

    if (updatedProducts.isNotEmpty) {
      // Insert or update products in the local database
      await dbHelper.insertOrUpdateProducts(updatedProducts);

      // Download images for updated products
      for (var product in updatedProducts) {
        final barcode = product['barcode'] as String;
        await apiService.checkAndDownloadProductImage(barcode);
      }

      log.log('Synced ${updatedProducts.length} updated products and their images', level: LogLevel.info);
    } else {
      log.log('No updated products to sync', level: LogLevel.info);
    }
    // Check and download new app version silently
    await _checkAndDownloadAppVersion();

  } catch (e) {
    log.log('Error syncing data or images: $e', level: LogLevel.error);
  }

}
void _startPeriodicSync() async{

  int? updateTimeDelay = await apiService.getUpdateTimeDelay(cartSerialNumber!);
  if(updateTimeDelay!=null){
  _syncTimer = Timer.periodic(Duration(minutes: updateTimeDelay), (timer) async {
    try {
      log.log('Starting periodic sync...', level: LogLevel.info);

      // Perform the sync
      await _syncData();

      log.log('Periodic sync completed successfully', level: LogLevel.info);
    } catch (e) {
      log.log('Error during periodic sync: $e', level: LogLevel.error);
    }
  });
  }
}

/////////////////////////////////////////////////////////// New method to handle version check and download
Future<void> _checkAndDownloadAppVersion() async {
  try {
    final appDir = Directory.current.path;
    final stagingPath = '$appDir/drovver${VersionManager.STAGING_SUFFIX}';

    // Check if staging directory already exists
    if (await Directory(stagingPath).exists()) {
      log.log('Staging directory exists at $stagingPath, skipping download', level: LogLevel.info);
      return;
    }

    // Check for updates
    String currentVersion = await dbHelper.getSoftwareVersion();
    Map? updateInfo = await apiService.checkForUpdates(cartSerialNumber!, currentVersion);

    if (updateInfo == null || !updateInfo.containsKey('new_version')) {
      log.log('No update available or invalid update info', level: LogLevel.info);
      return;
    }

    String newVersion = updateInfo['new_version'];
    if (currentVersion == newVersion) {
      log.log('Already on the latest version: $currentVersion', level: LogLevel.info);
      return;
    }

    log.log('New version available: $currentVersion -> $newVersion, downloading silently', level: LogLevel.info);

    // Download and prepare the update in the background
    bool updatePrepared = await versionManager.downloadAndPrepareUpdate(  // Changed from _downloadAndPrepareUpdate
      cartSerialNumber!,
      newVersion,
    );

    if (updatePrepared) {
      log.log('Update downloaded and staged successfully, will apply on restart', level: LogLevel.info);
    } else {
      log.log('Failed to prepare update', level: LogLevel.error);
    }
  } catch (e) {
    log.log('Error checking or downloading app version: $e', level: LogLevel.error);
  }
} 
///////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
Future<bool> isLocalDatabaseEmpty() async {
  final db = await dbHelper.database;
  final result = await db.rawQuery('SELECT COUNT(*) as count FROM tblproduct');
  final int count = result.first['count'] as int;
  return count == 0; // Return true if the database is empty
}
bool _initialSyncCompleted = false;

Future<void> _initializeDatabase() async {
  try {
    if (mounted) {
      setState(() {
        _isLoadingData = true;
        _syncStatus =AppLocalizations.of(context)?.translate('initializing_database') ?? 'Initializing database...';
        _syncProgress = 0.0;
      });
    }
    // Sync languages from server
    
    // Create tblproduct table if it doesn't exist
    await dbHelper.createProductTable();

    // Check if the local database is empty
    bool isDatabaseEmpty = await isLocalDatabaseEmpty();

    if (isDatabaseEmpty) {
      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('fetching_product_data') ?? 'Fetching product data...';
        });
      }

      // Fetch all products from the server (initial sync)
      final products = await apiService.fetchProducts();

      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('processing_product_data') ?? 'Processing product data...';
        });
      }

      // Insert or update products in the local database
      int totalRecords = products.length;
      int processedRecords = 0;

      for (var product in products) {
        await dbHelper.insertOrUpdateProducts([product]);
        processedRecords++;

        // Update progress
        if (mounted) {
          setState(() {
            _syncProgress = processedRecords / totalRecords;
            _syncStatus = AppLocalizations.of(context)?.translate('processing_product') 
            .replaceAll('{processedRecords}', '$processedRecords')
            .replaceAll('{totalRecords}', '$totalRecords')
            ?? 'Processing product $processedRecords of $totalRecords...';
          });
        }
      }

      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('downloading_product_images') ?? 'Downloading product images...';
          _syncProgress = 0.0; // Reset progress for image download
        });
      }

      // Download product images in parallel
      await _downloadImages(products);

      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('product_images_downloaded_successfully') ?? 'Product images downloaded successfully!';
          _syncProgress = 1.0; // Mark as 100% complete
        });
      }
    } else {
      log.log('Local database already has data. Skipping initial sync.', level: LogLevel.info);
      print('Local database already has data. Skipping initial sync.');
    }

    if (mounted) {
      setState(() {
        _isLoadingData = false;
        _syncStatus = AppLocalizations.of(context)?.translate('data_and_images_loaded_successfully') ?? 'Data and images loaded successfully!';
        _syncProgress = 1.0; // Mark as 100% complete
        _initialSyncCompleted = true; // Mark initial sync as completed
      });
    }

    // Start periodic sync after initial sync is complete
    _startPeriodicSync();
  } catch (e) {
    if (mounted) {
      setState(() {
        _isLoadingData = false;
        _syncStatus =AppLocalizations.of(context)?.translate('error_loading_data_or_images') 
            .replaceAll('{error}', '$e')
            ?? 'Error loading data or images: $e';
      });
    }

    log.log('Error initializing database or fetching data: $e', level: LogLevel.error);

    // Show a retry button
    if (mounted) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context)?.translate('error') ?? 'Error'),
          content: Text(AppLocalizations.of(context)?.translate('failed_to_load_data_please_check_your_connection_and_try_again') ?? 'Failed to load data. Please check your connection and try again.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _initializeDatabase(); // Retry
              },
              child: Text(AppLocalizations.of(context)?.translate('retry') ?? 'Retry'),
            ),
          ],
        ),
      );
    }
  }
}
Future<void> _downloadImages(List<Map<String, dynamic>> products) async {
  const maxConcurrentDownloads = 200; // Adjust based on network and device capabilities
  final totalRecords = products.length;
  int processedRecords = 0;

  for (var i = 0; i < totalRecords; i += maxConcurrentDownloads) {
    // Calculate the end index for the current batch
    final endIndex = (i + maxConcurrentDownloads < totalRecords)
        ? i + maxConcurrentDownloads
        : totalRecords;

    // Get the current batch of products
    final batch = products.sublist(i, endIndex).map((product) async {
      final barcode = product['barcode'] as String;
      await apiService.checkAndDownloadProductImage(barcode);

      if (mounted) {
        setState(() {
          processedRecords++;
          _syncProgress = processedRecords / totalRecords;
          _syncStatus = AppLocalizations.of(context)?.translate('downloading_images_for_product') 
            .replaceAll('{processedRecords}', '$processedRecords')
            .replaceAll('{totalRecords}', '$totalRecords')
            ?? 'Downloading images for product $processedRecords of $totalRecords...';
    
        });
      }
    }).toList();

    // Download images in the current batch in parallel
    await Future.wait(batch);
  }
}
void _navigateToMainAppScreenIfReady() {
    log.log('Checking navigation readiness: initialSync=$_initialSyncCompleted, dbInit=$_isDatabaseInitialized, license=$isLicenseValid', level: LogLevel.info);

    if (_initialSyncCompleted && _isDatabaseInitialized && isLicenseValid && mounted) {
      log.log('Navigating to MainAppScreen', level: LogLevel.info);
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => MainAppScreen(
            apiService: apiService,
            versionManager: versionManager,
          ),
          transitionDuration: Duration.zero,
        ),
      );
    } else {
      log.log('Not ready to navigate yet', level: LogLevel.info);
    }
  }

  // Add this new method to check for updates
 /* Future<void> _checkForUpdates() async {
  try {
    if (!mounted) return;

    setState(() {
      _checkingForUpdates = true;
      _downloadProgress = 0.0;
    });

    // First check if we're online
    bool isNetworkAvailable = await apiService.ensureNetworkConnectivity(maxRetries: 2);

    if (!isNetworkAvailable) {
      log.log('Network not available, skipping update check', level: LogLevel.info);
      print('Network not available, skipping update check');

      if (!mounted) return;
      setState(() {
        _checkingForUpdates = false;
      });

      // Proceed to main screen only if initial sync is complete
      if (_initialSyncCompleted && _isDatabaseInitialized && isLicenseValid && mounted) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => MainAppScreen(
              apiService: apiService, // Pass apiService
              versionManager: versionManager, // Pass versionManager
            ),
          ),
        );
      }
      return;
    }
      void onDownloadProgress(double progress) {
        if (mounted) {
          setState(() {
            _downloadProgress = progress;
            log.log('Download Progress: ${(progress * 100).toStringAsFixed(1)}%', level: LogLevel.info);
            print('Download Progress: ${(progress * 100).toStringAsFixed(1)}%');
          });
        }
      }

      bool updateAvailable = await versionManager.checkAndHandleUpdates(
        cartSerialNumber!,
        context,
        onDownloadProgress: onDownloadProgress,
      );

      if (!mounted) return;

      setState(() {
        _checkingForUpdates = false;
        _downloadProgress = 0.0;
      });

      if (updateAvailable) {
        // Update available dialog is handled in versionManager
        // No automatic navigation
      } else {
        // Proceed to main screen if conditions are met
         if (_initialSyncCompleted && _isDatabaseInitialized && isLicenseValid && mounted) {
          Navigator.pushReplacement(
            context,
            PageRouteBuilder(
              pageBuilder: (_, __, ___) => MainAppScreen(
                apiService: apiService, // Pass apiService
                versionManager: versionManager, // Pass versionManager
              ),
            ),
          );
        }
      }
    } catch (e) {
    log.log('Error checking for updates: $e', level: LogLevel.info);
    print('Error checking for updates: $e');

    if (!mounted) return;

    setState(() {
      _checkingForUpdates = false;
      _downloadProgress = 0.0;
    });

    // Always attempt to proceed to main screen only if initial sync is complete
    if (_initialSyncCompleted && _isDatabaseInitialized && isLicenseValid && mounted) {
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => MainAppScreen(
            apiService: apiService, // Pass apiService
            versionManager: versionManager, // Pass versionManager
          ),
        ),
      );
    }
  }
}*/

  Future<void> _fetchVersion() async {
    try {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      setState(() {
        _version = (AppLocalizations.of(context)?.translate('version') ?? 'Version {ver}')
            .replaceAll('{ver}', packageInfo.version);
      });
    } catch (e) {
      log.log('Error fetching package version: $e',level: LogLevel.info);
      print('Error fetching package version: $e');
      setState(() {
        _version = AppLocalizations.of(context)?.translate('default_version') ?? 'Version 1.0.0'; // Default version
      });
    }
  }
  Future<void> _shutdownMachine() async {
    try {
      Map<String, String> env = Platform.environment;
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/shutdown', '-h', 'now'], // -S option to read password from stdin
        environment: Platform.environment,
      );
      process.stdin.writeln('Asmsaf1657\$');
      // Log the results
      print('Exit Code: $exitCode');
      print('Stdout: $stdout');
      print('Stderr: $stderr');
      if (exitCode != 0) {
        print('Power off failed with exit code $exitCode');
      }
    } catch (e) {
      print('Error during power off: $e');
    }
  }
  void _showLicenseExpiredDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false, // Prevents dismissing the dialog by tapping outside
      builder: (BuildContext context) {
        return WillPopScope(
          onWillPop: () async {
            // Prevents dismissing the dialog by pressing the back button
            return false;
          },
          child: AlertDialog(
            title: Text(AppLocalizations.of(context)?.translate('license_expired') ?? 'License Expired'),
            content: Text(AppLocalizations.of(context)?.translate('your_license_has_expired_the_machine_will_shut_down_in_30_seconds') ?? 'Your license has expired. The machine will shut down in 30 seconds.'),
            // No buttons are added to the dialog
          ),
        );
      },
    );
  }
  Future<void> _checkCartStatus() async {
    try {
      if (!_isDatabaseInitialized) {
        setState(() {
          _dbInitError = true;
          _cartStatus = AppLocalizations.of(context)?.translate('database_initialization_error') ?? 'Database initialization error';
        });
        // Allow app to proceed anyway for development
        _isCartVerified = true;
        return;
      }
// Check license validity
      isLicenseValid = await dbHelper.isLicenseValid(cartSerialNumber!);
      if (!isLicenseValid) {
        setState(() {
          _isCartVerified = false;
          _cartStatus = AppLocalizations.of(context)?.translate('license_has_expired_shutting_down_in_30_seconds') ?? 'License has expired. Shutting down in 30 seconds...';
        });
        _showLicenseExpiredDialog(context);
        // Schedule shutdown after 30 seconds
        Future.delayed(Duration(seconds: 30), () {
          _shutdownMachine();
        });

        return;
      }

    } catch (e) {
      setState(() {
        _isCartVerified = true; // For development, proceed anyway
        _cartStatus = (AppLocalizations.of(context)?.translate('error_checking_cart') ?? 'Error checking cart: {errchk}')
            .replaceAll('{errchk}', e.toString());
        
      });
    }
  }
  // In the _SplashScreenState class in main.dart, update the _loadLogo method:
  Future<void> _loadLogo() async {
    try {
      if ((bannerCode != null && holdingCode != null)  && (bannerCode! > 0 && holdingCode! > 0)) {
        // Try first in the specified directory
        final appDir = Directory(Directory.current.path);
        final String appDirPath = appDir.path;
        final String appLogoPath = '$appDirPath/drovver/images/logo$bannerCode$holdingCode.png';
        final appFile = File(appLogoPath);

        if (await appFile.exists()) {
          setState(() {
            _logoFile = appFile;
            log.log('Found logo at: $appLogoPath',level: LogLevel.info);
            print('Found logo at: $appLogoPath');
          });
          return;
        }

        else {
          // Try downloading the logo if it doesn't exist anywhere
          //String? downloadedLogoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, storeCode!);
          if (logoPath != null) {
            setState(() {
              _logoFile = File(logoPath!);
              log.log('Using downloaded logo at: $logoPath',level: LogLevel.info);
              print('Using downloaded logo at: $logoPath');
            });
          } else {
            log.log('Logo not found and could not be downloaded',level: LogLevel.info);
            print('Logo not found and could not be downloaded');
          }
        }
      } else {
        log.log('No storeCode available, cannot load logo',level: LogLevel.info);
        print('No storeCode available, cannot load logo');
      }
    } catch (e) {
      log.log('Error loading logo: $e',level: LogLevel.info);
      print('Error loading logo: $e');
    }
  }

 @override
Widget build(BuildContext context) {
  return Scaffold(
    appBar: null,
    body: Stack(
      children: [
        // Centered Logo
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _logoFile != null
                  ? Image.file(_logoFile!,width: 817,height: 252, fit: BoxFit.fill)
                  : Image.asset('images/logo.png'),
              SizedBox(height: 20),

              // Show loading progress for data sync
              if (_isLoadingData)
                Column(
                  children: [
                    CircularProgressIndicator(
                      value: _syncProgress, // Show progress
                      backgroundColor: Colors.grey[300],
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                    ),
                    SizedBox(height: 10),
                    Text(
                      '$_syncStatus (${(_syncProgress * 100).toStringAsFixed(1)}%)',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.black,
                      ),
                    ),
                  ],
                ),

              // Show download progress for updates
             /* if (_checkingForUpdates)
                Column(
                  children: [
                    if (_downloadProgress > 0 && _downloadProgress < 1)
                     LinearProgressIndicator(
                          value: _downloadProgress, // Normalize progress to [0, 1]
                          backgroundColor: Colors.grey[300],
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                        )
                      else
                    CircularProgressIndicator(),
                    
                    SizedBox(height: 10),
                    Text(
                        _downloadProgress > 0 && _downloadProgress < 1
                            ? AppLocalizations.of(context)?.translate('downloading_update') ?? 'Downloading update... {downloadprogress}%'
                              .replaceAll('{downloadprogress}',(_downloadProgress * 100).toStringAsFixed(1))
                            : AppLocalizations.of(context)?.translate('checking_for_updates') ?? 'Checking for updates...',
                      ),
                  ],
                ),
*/
              // Show cart status if not downloading or syncing
              if (_cartStatus.isNotEmpty && !_checkingForUpdates && !_isLoadingData )
                Text(
                  _cartStatus,
                  style: TextStyle(
                    fontSize: 16,
                    color: _dbInitError || (!_isCartVerified) ? Colors.red : Colors.green,
                  ),
                ),

              SizedBox(height: 10),
              if (cartSerialNumber != null)
                Text((AppLocalizations.of(context)?.translate('cart_id') ?? 'Cart ID: {cartSerialNumber}')
                              .replaceAll('{cartSerialNumber}', cartSerialNumber.toString()),
  
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[700],
                  ),
                ),
            ],
          ),
        ),

        // Version Text at Bottom Center
        Positioned(
          bottom: 20,
          left: 0,
          right: 0,
          child: Center(
            child: Text(
              _version,
              style: TextStyle(
                fontSize: 16,
                color: Colors.black,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
}