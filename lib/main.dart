import 'package:flutter/material.dart';
import 'main_app_screen.dart';
import 'package:window_manager/window_manager.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'database_helper.dart';
import 'api_service.dart';
import 'dart:async';

// Global variables for API service and DB helper
final DatabaseHelper dbHelper = DatabaseHelper();
// TODO: Replace with your actual server URL
final ApiService apiService = ApiService(baseUrl: 'http://104.238.213.232:3002');

// Default store code and tax percent
const int DEFAULT_STORE_CODE = 0;
const double DEFAULT_TAX_PERCENT = 7.5;

// Global variables for cart identification
String? cartSerialNumber;

// Global flag for database initialization status
bool _isDatabaseInitialized = false;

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
        cartSerialNumber!,
        DEFAULT_STORE_CODE,
        DEFAULT_TAX_PERCENT
    );

    print('Local cart info initialized: $cartInfo');

    // Try to sync with server - during development, ignore errors
    try {
      bool syncResult = await apiService.syncCartInfo(cartSerialNumber!);
      print('Sync with server ${syncResult ? 'successful' : 'failed'}');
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

  @override
  void initState() {
    super.initState();
    _fetchVersion();
    _checkCartStatus();

    // Start the fade-in animation
    Future.delayed(Duration.zero, () {
      setState(() {
        _opacity = 1.0;
      });
    });

    // Navigate to the MainAppScreen after 3 seconds if cart is verified
    Future.delayed(const Duration(seconds: 3), () {
      // For development, always proceed even if there are errors
      if (_isCartVerified || apiService.isOffline || !_isDatabaseInitialized) {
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

      // Verify cart with server
      bool verifyResult = await apiService.verifyCartInfo(cartSerialNumber!);

      setState(() {
        _isCartVerified = verifyResult;
        if (apiService.isOffline) {
          _cartStatus = 'Running in offline mode';
        } else {
          _cartStatus = verifyResult
              ? 'Cart verified successfully'
              : 'Error: Cart verification failed';
        }
      });

      if (!verifyResult && !apiService.isOffline) {
        // In production, you might want to prevent proceeding
        // For development, we'll continue anyway
      }
    } catch (e) {
      setState(() {
        _isCartVerified = true; // For development, proceed anyway
        _cartStatus = 'Error checking cart: ${e.toString()}';
      });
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
                  child: Image.asset('images/logo.png'),
                ),
                SizedBox(height: 20),
                if (_cartStatus.isNotEmpty)
                  Text(
                    _cartStatus,
                    style: TextStyle(
                      fontSize: 16,
                      color: _dbInitError || (!_isCartVerified && !apiService.isOffline)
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