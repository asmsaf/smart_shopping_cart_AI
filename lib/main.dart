import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'main_app_screen.dart';
import 'package:window_manager/window_manager.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'database_helper.dart';
import 'api_service.dart';
import 'dart:async';
import 'dart:io';
// Add this import
import 'version_manager.dart';
// Global variables for API service and DB helper
final DatabaseHelper dbHelper = DatabaseHelper();
// TODO: Replace with your actual server URL
String ip_server="104.238.213.232";
final ApiService apiService = ApiService(baseUrl: 'http://$ip_server:3002');
int? codeStore;
// Global variables for cart identification
String? cartSerialNumber;
String? logoPath;
// Global flag for database initialization status
bool _isDatabaseInitialized = false;
bool isLicenseValid = false;
//final LoggingService log = LoggingService();
final VersionManager versionManager = VersionManager(
  apiService: apiService, // Pass apiService
  dbHelper: dbHelper, // Pass dbHelper
);
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize database FFI for Linux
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

  // Apply critical frameless settings immediately
  await windowManager.setAsFrameless();
  await windowManager.setTitle('');
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);

  // Set window settings
  WindowOptions windowOptions = WindowOptions(
    size: Size(1200, 800),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    title: '',
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setTitle('');
    await windowManager.setResizable(true);
    await windowManager.setAsFrameless();
    await windowManager.show();
    await windowManager.focus();
    //await windowManager.setFullScreen(true);
  });

  // Initialize database and check cart info
  try {
    _isDatabaseInitialized = await initializeDatabase();
    log.log('Database initialized: $_isDatabaseInitialized',level: LogLevel.info);
    print('Database initialized: $_isDatabaseInitialized');
  } catch (e) {
    log.log('Error during main database initialization: $e',level: LogLevel.info);
    print('Error during main database initialization: $e');
  }

  runApp(MyApp());
}
Future<bool> initializeDatabase() async {
  try {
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
        bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
        log.log('Sync with server ${syncResult ? 'successful' : 'failed'}', level: LogLevel.info);

        // Add this new section to fetch code_store
        Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!);
        if (storeDetails != null) {
          codeStore = storeDetails['code_store'];
        }

        if (codeStore != null) {
          log.log('Retrieved code_store from server: $codeStore', level: LogLevel.info);
          print('Retrieved code_store from server: $codeStore');
          if (codeStore! > 0) {
            logoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, codeStore!);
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
      try {
        Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!);
        if (storeDetails != null) {
          codeStore = storeDetails['code_store'];
          log.log('Using cached store details: $storeDetails', level: LogLevel.info);
          print('Using cached store details: $storeDetails');

          // Check for locally stored logo
          if (codeStore != null && codeStore! > 0) {
            final appDir = Directory(Directory.current.path);
            final String appDirPath = appDir.path;
            final String logoDir = '$appDirPath/drovver/images/';
            final String logoFilename = 'logo$codeStore.png';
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
      }
    }

    // Schedule background sync attempts if we're offline
    if (!isNetworkAvailable) {
      _scheduleBackgroundSync();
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
void _scheduleBackgroundSync() {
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
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  Locale? _locale;

  void setLocale(Locale locale) {
    setState(() {
      _locale = locale;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '',
      supportedLocales: [
        const Locale('en', ''),
        const Locale('es', ''),
      ],
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: _locale,
      home: SplashScreen(),
    );
  }
}
// Add to main.dart
class NetworkStatusService {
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
}
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  double _opacity = 0.0;
  String _version = '';
  String _cartStatus = '';
  bool _isCartVerified = false;
  bool _dbInitError = false;
  File? _logoFile; // To store the logo file
  bool _checkingForUpdates = false;
  double _downloadProgress = 0.0;


  @override
  void initState() {
    super.initState();
    _fetchVersion();
    _loadLogo();
    // Use a post-frame callback to ensure the context is available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkCartStatus();
      _checkForUpdates();
    });

    // Navigate to the MainAppScreen after 3 seconds if cart is verified
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted && _isDatabaseInitialized && isLicenseValid && !_checkingForUpdates) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => MainAppScreen(apiService: apiService,versionManager: versionManager),
            transitionDuration: Duration.zero,
          ),
        );
      }
    });

  }
  // Add this new method to check for updates
  Future<void> _checkForUpdates() async {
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

        // Proceed to main screen if conditions are met
        if (_isDatabaseInitialized && isLicenseValid && mounted) {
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
        if (_isDatabaseInitialized && isLicenseValid && mounted) {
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

      // Always attempt to proceed to main screen
      if (_isDatabaseInitialized && isLicenseValid && mounted) {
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
  }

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
        _version = 'Version 1.0.0'; // Default version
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
            title: Text('License Expired'),
            content: Text('Your license has expired. The machine will shut down in 30 seconds.'),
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
          _cartStatus = 'Database initialization error - continuing in offline mode';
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
          _cartStatus = 'License has expired. Shutting down in 30 seconds...';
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
        _cartStatus = 'Error checking cart: ${e.toString()}';
      });
    }
  }
  // In the _SplashScreenState class in main.dart, update the _loadLogo method:
  Future<void> _loadLogo() async {
    try {
      if (codeStore != null && codeStore! > 0) {
        // Try first in the specified directory
        final appDir = Directory(Directory.current.path);
        final String appDirPath = appDir.path;
        final String appLogoPath = '$appDirPath/drovver/images/logo$codeStore.png';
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
          //String? downloadedLogoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, codeStore!);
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
        log.log('No code_store available, cannot load logo',level: LogLevel.info);
        print('No code_store available, cannot load logo');
      }
    } catch (e) {
      log.log('Error loading logo: $e',level: LogLevel.info);
      print('Error loading logo: $e');
    }
  }

  // Update the build method to show update status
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
                AnimatedOpacity(
                  opacity: _opacity,
                  duration: const Duration(seconds: 2),
                  curve: Curves.easeInOut,
                  child: _logoFile != null
                      ? Image.file(_logoFile!, fit: BoxFit.cover)
                      : Image.asset('images/logo.png'),
                ),
                SizedBox(height: 20),

                if (_checkingForUpdates)
                  Column(
                    children: [
                      if (_downloadProgress > 0 && _downloadProgress < 1)
                        LinearProgressIndicator(
                          value: _downloadProgress, // Normalize progress to [0, 1]
                          backgroundColor: Colors.grey[300],
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                        )
                      else
                        CircularProgressIndicator(), // Default spinner while checking

                      SizedBox(height: 10),
                      Text(
                        _downloadProgress > 0 && _downloadProgress < 1
                            ? 'Downloading update... ${(_downloadProgress * 100).toStringAsFixed(1)}%'
                            : 'Checking for updates...',
                      ),
                    ],
                  ),

                if (_cartStatus.isNotEmpty && !_checkingForUpdates)
                  Text(
                    _cartStatus,
                    style: TextStyle(
                      fontSize: 16,
                      color: _dbInitError || (!_isCartVerified)
                          ? Colors.red
                          : Colors.green,
                    ),
                  ),
                SizedBox(height: 10),
                if (cartSerialNumber != null)
                  Text(
                    'Cart ID: $cartSerialNumber',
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