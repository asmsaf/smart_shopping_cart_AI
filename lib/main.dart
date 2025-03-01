import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'main_app_screen.dart';
import 'package:window_manager/window_manager.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'database_helper.dart';
import 'api_service.dart';
import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart'; // Add this import

// Global variables for API service and DB helper
final DatabaseHelper dbHelper = DatabaseHelper();
// TODO: Replace with your actual server URL
final ApiService apiService = ApiService(baseUrl: 'http://104.238.213.232:3002');
int? codeStore;
// Global variables for cart identification
String? cartSerialNumber;

// Global flag for database initialization status
bool _isDatabaseInitialized = false;
bool isLicenseValid = false;
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize database FFI for Linux
  try {
    await dbHelper.initDatabaseFfi();
    print('Database FFI initialized successfully');
  } catch (e) {
    print('Error initializing database FFI: $e');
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
    print('Database initialized: $_isDatabaseInitialized');
  } catch (e) {
    print('Error during main database initialization: $e');
  }

  runApp(MyApp());
}
Future<bool> initializeDatabase() async {
  try {
    if (cartSerialNumber == null || cartSerialNumber!.isEmpty) {
      print('Warning: Invalid serial number, using fallback');
      cartSerialNumber = 'unknown_${DateTime.now().millisecondsSinceEpoch}';
    }

    // Initialize the cart info in local database using Raspberry Pi serial number
    Map<String, dynamic> cartInfo = await dbHelper.initCartInfo(
        cartSerialNumber!
    );

    print('Local cart info initialized: $cartInfo');

    /*bool isLicenseValid = await dbHelper.isLicenseValid(cartSerialNumber!);
    if (!isLicenseValid) {
      print('License is outdated. Shutting down in 30 seconds...');
      // Show a message to the user (you can use a dialog or a snackbar)
      /DateTime now = DateTime.now();/ For now, we'll just print to console
      print('Your license has expired. The machine will shut down in 30 seconds.');
      _showLicenseExpiredDialog(context);
      // Schedule shutdown after 30 seconds
      Future.delayed(Duration(seconds: 30), () {
        _shutdownMachine();
      });

      return false; // Prevent further initialization
    }*/

    // Try to sync with server - during development, ignore errors
    try {
      bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
      print('Sync with server ${syncResult ? 'successful' : 'failed'}');
      // Add this new section to fetch code_store
      codeStore = await apiService.getCodeStoreFromServer(cartSerialNumber!);
      if (codeStore != null) {
        print('Retrieved code_store from server: $codeStore');
        if (codeStore! > 0) {
          String? logoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, codeStore!);
          if (logoPath != null) {
            print('Logo is available at: $logoPath');
          } else {
            print('Logo is not available for store: $codeStore');
          }
        }
      } else {
        print('Could not retrieve code_store from server, using local value if available');
      }
    } catch (e) {
      print('Warning: Server sync failed, continuing in offline mode: $e');
    }

    // Verify cart with server - during development, ignore errors
    try {
      bool verifyResult = await apiService.verifyCartInfo(cartSerialNumber!);
      print('Cart verification ${verifyResult ? 'successful' : 'failed'}');
    } catch (e) {
      print('Warning: Cart verification failed, continuing in offline mode: $e');
    }

    return true;
  } catch (e) {
    print('Error during database initialization: $e');
    return false;
  }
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

  @override
  void initState() {
    super.initState();
    _fetchVersion();
    _loadLogo();
    // Use a post-frame callback to ensure the context is available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkCartStatus();
    });

    // Start the fade-in animation
    Future.delayed(Duration.zero, () {
      setState(() {
        _opacity = 1.0;
      });
    });

    // Navigate to the MainAppScreen after 3 seconds if cart is verified
    Future.delayed(const Duration(seconds: 3), () {
      // For development, always proceed even if there are errors

      if (_isDatabaseInitialized && isLicenseValid ) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => MainAppScreen(),
            transitionDuration: Duration.zero,
          ),
        );
      }
    });
  }

  Future<void> _fetchVersion() async {
    try {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      setState(() {
        _version = (AppLocalizations.of(context)?.translate('version') ?? 'Version {ver}')
            .replaceAll('{ver}', packageInfo.version);
      });
    } catch (e) {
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
      // Verify cart with server
      //bool verifyResult = await apiService.verifyCartInfo(cartSerialNumber!);

     /* setState(() {
        _isCartVerified = verifyResult;
        if (apiService.isOffline) {
          _cartStatus = 'Running in offline mode';
        } else {
          _cartStatus = verifyResult
              ? 'Cart verified successfully'
              : 'Error: Cart verification failed';
        }
      });*/

      /*if (!verifyResult && !apiService.isOffline) {
        // In production, you might want to prevent proceeding
        // For development, we'll continue anyway
      }*/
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
        final Directory appDir = await getApplicationDocumentsDirectory();
        final String appDirPath = appDir.path;
        final String appLogoPath = '$appDirPath/logos/logo$codeStore.png';
        final appFile = File(appLogoPath);

        if (await appFile.exists()) {
          setState(() {
            _logoFile = appFile;
            print('Found logo at: $appLogoPath');
          });
          return;
        }

        else {
          // Try downloading the logo if it doesn't exist anywhere
          String? downloadedLogoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, codeStore!);
          if (downloadedLogoPath != null) {
            setState(() {
              _logoFile = File(downloadedLogoPath);
              print('Using downloaded logo at: $downloadedLogoPath');
            });
          } else {
            print('Logo not found and could not be downloaded');
          }
        }
      } else {
        print('No code_store available, cannot load logo');
      }
    } catch (e) {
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
                AnimatedOpacity(
                  opacity: _opacity,
                  duration: const Duration(seconds: 2),
                  curve: Curves.easeInOut,
                  child: _logoFile != null
                      ? Image.file(_logoFile!, fit: BoxFit.cover) // Display the logo file
                      : Image.asset('images/logo.png'), // Fallback to default logo
                ),
                SizedBox(height: 20),
                if (_cartStatus.isNotEmpty)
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