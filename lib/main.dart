import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'root_screen.dart';
import 'package:window_manager/window_manager.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'database_helper.dart';
import 'api_service.dart';
import 'cart_position_service.dart';
import 'dart:async';
import 'dart:io';
//import 'network_connectivity_service.dart';
import 'version_manager.dart';
import 'package:path/path.dart' as path;
import 'package:http/http.dart' as http;
import 'them_manager.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'connectivity_service.dart';
import 'dart:math' as math;
import 'wifi_setting.dart';
import 'categories_plu_cache.dart';

// Global variables for API service and DB helper
final DatabaseHelper dbHelper = DatabaseHelper();
//late BluetoothService bluetoothService;
// TODO: Replace with your actual server URL
String ip_server="api.aptinet.com";
final ApiService apiService = ApiService(baseUrl: 'http://$ip_server:3002',baseUrlApi: 'http://$ip_server:3002');
int? storeCode;
int? holdingCode;
int? bannerCode;
String? cartCode;
// Global variables for cart identification
String? cartSerialNumber;
String? logoPath;
String? address;
String? storeName;

int weightUnitCode=1;
// Global flag for database initialization status
bool _isDatabaseInitialized = false;
bool isLicenseValid = false;
//late NetworkConnectivityService _networkService;
final LoggingService log = LoggingService();
final VersionManager versionManager = VersionManager(
  apiService: apiService, // Pass apiService
  dbHelper: dbHelper
);
int? syncResultCartGlobal;
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = LoggingService();
  await ThemeManager.instance.loadConfig();

  await Future.delayed(Duration(seconds: 1));
  
  try {
    await dbHelper.initDatabaseFfi();
  } catch (e) {
    print('Error initializing database FFI: $e');
  }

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
 
  final positionService = CartPositionService(
    apiService: apiService,
    dbHelper: dbHelper,
    cartSerialNumber: cartSerialNumber ?? 'default-cart',
  );
  
  try {
    _isDatabaseInitialized = await initializeDatabase();
    print('Database initialized: $_isDatabaseInitialized');
    
    // ✅ Setup timezone AFTER database init
    await _setupAutomaticDateTime();
    
  } catch (e) {
    print('Error during main database initialization: $e');
  }

  runApp(MyApp());
}

// ✅ Keep this as global function (not in class)
Future<void> _setupAutomaticDateTime() async {
  try {
    await dbHelper.setTimezoneFromStore(cartSerialNumber!);
  } catch (e) {
    //log.log('Error setting automatic date/time: $e', level: LogLevel.error);
    print('Error setting automatic date/time: $e');
  }
}

Future<void> _cleanupExistingCameraProcesses() async {
  try {
    // Kill any rpicam-vid started by old Flutter code (Python now owns cameras)
    await Process.run('killall', ['-9', 'python3']);
    await Future.delayed(const Duration(seconds: 1));
    print('✅ Cleaned up old rpicam-vid processes');
  } catch (e) {
    // Fine if nothing to kill
  }
}
Future<void> zero_process() async {
    final appDir = Directory.current.path;
      final pythonScript3 = File(path.join(appDir, 'drovver', 'py', 'python_scripts.py'));
      if (await pythonScript3.exists()) {
        await _cleanupExistingCameraProcesses();
        Process.run('python3', [pythonScript3.path]);
      ////log.log('Started advertising for cart $cartId', level: LogLevel.info);
      }    
}
bool _isInitializing = false; // Add at top

Future<bool> initializeDatabase() async {
  if (_isInitializing) {
    print('⚠️ initializeDatabase already in progress, skipping');
    return _isDatabaseInitialized;
  }
  
  if (_isDatabaseInitialized) {
    print('✅ Database already initialized, skipping');
    return true;
  }
  
  _isInitializing = true;
  print('🚀 Starting initializeDatabase...');
  
  try {
    await zero_process(); 
    await dbHelper.createProductTable();
    
    if (cartSerialNumber == null || cartSerialNumber!.isEmpty) {
      print('Warning: Invalid serial number, using fallback');
      cartSerialNumber = 'unknown_${DateTime.now().millisecondsSinceEpoch}';
    }

    Map<String, dynamic> cartInfo = await dbHelper.initCartInfo(cartSerialNumber!);
    print('Local cart info initialized: $cartInfo');

    /*bool updatesApplied = await versionManager.checkPendingUpdates();
    if (updatesApplied) {
      print('Updates were applied on startup');
    }*/

    try {
      syncResultCartGlobal = await apiService.syncCartInfo(cartSerialNumber!);
      
      
      await apiService.syncManagers(cartSerialNumber!);

      if (cartSerialNumber != null) {
        await apiService.syncLanguages(cartSerialNumber!);
      }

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
          //final locale = Locale(langDesc);
          //MyApp._instance?._state?.setLocale(locale);
        }
      }
     
      Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!);
      if (storeDetails != null) {
         storeCode = storeDetails['storeCode'];
         holdingCode = storeDetails['holdingCode'];
         bannerCode = storeDetails['bannerCode'];
         weightUnitCode = storeDetails['weightUnitCode'];
         address=storeDetails['address'];
         storeName=storeDetails['storeName'];
         cartCode=storeDetails['cartCode'];

         
         if(storeDetails['checkLogo'] == 1) {
           final appDir = Directory.current.path;
           final String logoFileName = 'logo$bannerCode$holdingCode.png';
           logoPath = '$appDir/drovver/images/$logoFileName';
           //log.log('logo path: $logoPath', level: LogLevel.error);

           File logoFile = File(logoPath!);
           
            if (await logoFile.exists()) {
              await logoFile.delete();
              print('Logo file $logoPath deleted successfully');
              //log.log('Logo file $logoPath deleted successfully', level: LogLevel.error);
              if (holdingCode != null && bannerCode != null) {
                print('Retrieved storeCode from server: $bannerCode$holdingCode');
                //log.log('Retrieved storeCode from server:  $bannerCode$holdingCode', level: LogLevel.error);
                if (bannerCode! > 0 && holdingCode! > 0) {
                  //log.log('ok logo needed', level: LogLevel.error);
                  await apiService.checkAndDownloadLogo(bannerCode!, holdingCode!);
                }
              }
            } else {
              print('Logo file $logoPath not found');
              //log.log('Logo file $logoPath not found', level: LogLevel.error);
              if (holdingCode != null && bannerCode != null) {
                print('Retrieved storeCode from server: $bannerCode$holdingCode');
                //log.log('Retrieved storeCode from server:  $bannerCode$holdingCode', level: LogLevel.error);
                if (bannerCode! > 0 && holdingCode! > 0) {
                  //log.log('ok logo needed', level: LogLevel.error);
                  await apiService.checkAndDownloadLogo(bannerCode!, holdingCode!);
                }
              }
            }
         }
      }

      bool verifyResult = await apiService.verifyCartInfo(cartSerialNumber!);
      print('Cart verification: $verifyResult');
      
    } catch (e) {
      print('Error during server sync: $e');
    }

    _isDatabaseInitialized = true;
    print('✅ initializeDatabase completed successfully');
    return true;
    
  } catch (e) {
    print('Error during database initialization: $e');
    return false;
  } finally {
    _isInitializing = false;
  }
}


class MyApp extends StatefulWidget {
  const MyApp({Key? key}) : super(key: key);
  static MyApp? _instance;  // Add this to keep track of the instance

  
  @override
  _MyAppState createState() {
    _instance = this;  // Store the instance
    return _MyAppState();
  }
}

class _MyAppState extends State<MyApp> {
  int? get syncResultCart => syncResultCartGlobal;
  //Timer? _syncTimer;
  Locale _locale = const Locale('en', ''); // Initialize with default locale
  bool _isNetworkAvailable = true; 
 // late NetworkConnectivityService _networkService;
   final ConnectivityService _connectivityService = ConnectivityService();
  bool _isLocaleLoaded = false; // Add this field
  late Future<List<Locale>> _supportedLocalesFuture; // Store the future for supported locales 
  void setLocale(Locale locale) {
    print('═══════════════════════════════════════');
    print('📞 _MyAppState.setLocale CALLED');
    print('   Current: ${_locale.languageCode}');
    print('   New: ${locale.languageCode}');
    print('═══════════════════════════════════════');
    
    if (!mounted) {
      print('❌ State not mounted, cannot update');
      return;
    }
    
    setState(() {
      _locale = locale;
      print('✅ Locale updated to: ${_locale.languageCode}');
    });
  }
@override
void initState() {
  super.initState();
  // ❌ REMOVE - Now called from main()
  // _setupAutomaticDateTime();
  
  _initNetworkMonitoring();
  _supportedLocalesFuture = _getSupportedLocales();
  _loadInitialLocale().then((_) {
    if (mounted) {
      setState(() {
        _isLocaleLoaded = true;
      });
    }
  });
  if(syncResultCart==404)
   {
    _showCartInfoDialog();
      Future.delayed(Duration(seconds: 30), () {
              _shutdownMachine();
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
  void _showCartInfoDialog() {
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (BuildContext context) {
      return Dialog(
        backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Loading indicator
              SizedBox(
                width: 60,
                height: 60,
                child: CircularProgressIndicator(
                  strokeWidth: 5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ), 
              
              const SizedBox(height: 15),
              // Additional wait message
              Text(
                AppLocalizations.of(context)?.translate('no_store_info_found_for_this_cart') ?? 'No store info found for cart. ',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.white.withOpacity(0.8),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 15),
              Text(
                    AppLocalizations.of(context)?.translate('the_machine_will_shut_down_in_30_seconds') ?? '',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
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
       //log.log('Setting locale to: $langDesc', level: LogLevel.info);
        
        if (mounted) {
          setState(() {
            _locale = Locale(langDesc);
            _isLocaleLoaded = true;
          });
        }
      } else {
       //log.log('No language found for code: $langCode', level: LogLevel.warning);
        if (mounted) {
          setState(() {
            _isLocaleLoaded = true;
          });
        }
      }
    } else {
     //log.log('No languageCode found for store', level: LogLevel.warning);
      if (mounted) {
        setState(() {
          _isLocaleLoaded = true;
        });
      }
    }
  } catch (e) {
   //log.log('Error loading initial locale: $e', level: LogLevel.error);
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
   //log.log('Error fetching supported locales: $e', level: LogLevel.error);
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
          //key: ValueKey(_locale.languageCode), // ✅ This forces rebuild
        
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.stylus,
            },
          ),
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
          localeResolutionCallback: (deviceLocale, supportedLocs) {
            print('🔍 Locale resolution - returning: $_locale');
            return _locale;
          },
          
          // ✅ Use builder instead of home to preserve navigation
          builder: (context, child) {
            return child ?? SizedBox.shrink();
          },

          home: _isLocaleLoaded ? SplashScreen(connectivityService: _connectivityService,onLocaleChange: setLocale,) : Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          
        );
      },
    );
  }

 Future<void> _initNetworkMonitoring() async {
  // FIXED: Changed from ! (NOT) to just check if connected
  bool isConnected = await _connectivityService.quickCheck();
  
  if (isConnected) {
    try {
      
      // Update UI to show online status
      if (mounted) {
        setState(() {
          _isNetworkAvailable = true;
        });
      }
    } catch (e) {
     //log.log('Error during network sync: $e', level: LogLevel.error);
      if (mounted) {
        setState(() {
          _isNetworkAvailable = false;
        });
      }
    }
  } else {
   //log.log('No network connection, skipping sync', level: LogLevel.warning);
    if (mounted) {
      setState(() {
        _isNetworkAvailable = false;
      });
    }
  }
}

 @override
  void dispose() {
    _connectivityService.dispose();
    // Stop the network monitoring when the app is disposed
    //_networkService.stopMonitoring();
    //_syncTimer?.cancel(); 
    super.dispose();
  }
}

class ConnectivityNavigatorObserver extends NavigatorObserver {
  final ConnectivityService connectivityService;
  
  ConnectivityNavigatorObserver(this.connectivityService);
  
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route.settings.name != null) {
      // Update context when navigating
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator?.context != null) {
          connectivityService.updateContext(navigator!.context);
          
        }
      });
    }
  }
}
class SplashScreen extends StatefulWidget {
  final ConnectivityService connectivityService;
  final Function(Locale) onLocaleChange; // ✅ ADD THIS
  const SplashScreen({Key? key, required this.connectivityService, required this.onLocaleChange}) : super(key: key);
  

  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  int _currentScreen = 0; // 0 = MainApp, 1 = Invoice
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
  bool _navigationAttempted = false;
  int _navigationRetryCount = 0;
  static const int _maxNavigationRetries = 3;
  Timer? _navigationRetryTimer;

  // Manager barcode detection
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  bool _isProcessingInput = false;
  bool _isManagerDialogShowing = false;
  Timer? _focusTimer;
  @override
void initState() {
  super.initState();
  
  _initializeApp();
  _startContinuousFocus();
  
  // ✅ Call after first frame is rendered
  //WidgetsBinding.instance.addPostFrameCallback((_) {
    _zeroLoadCell();
 // });
}
  @override
  void dispose() {
    _navigationRetryTimer?.cancel();
    _focusTimer?.cancel();
    //_syncTimer?.cancel();
    _inputController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }
void _startContinuousFocus() {
    _focusInputField();
    
    _focusTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
      if (!mounted || _isManagerDialogShowing) {
        return;
      }
      _focusInputField();
    });
  }

  void _focusInputField() {
    if (!mounted || _isManagerDialogShowing) return;
    
    try {
      if (!_inputFocusNode.hasFocus) {
        FocusScope.of(context).requestFocus(_inputFocusNode);
       //log.log('Input field focused in SplashScreen', level: LogLevel.debug);
      }
    } catch (e) {
     //log.log('Error focusing input field: $e', level: LogLevel.error);
      Future.delayed(Duration(milliseconds: 100), () {
        if (mounted && !_isManagerDialogShowing) {
          try {
            FocusScope.of(context).requestFocus(_inputFocusNode);
          } catch (_) {}
        }
      });
    }
  }

  void _onInputSubmitted(String input) async {
    if (_isProcessingInput || input.trim().isEmpty) {
      print('⏭️ Skipping input: processing=$_isProcessingInput, empty=${input.trim().isEmpty}');
      return;
    }
    
    print('📥 Processing barcode in SplashScreen: $input');
    
    _isProcessingInput = true;
    _inputController.clear();
    
   //log.log('Processing input in SplashScreen: $input', level: LogLevel.debug);

    try {
      final isManager = await dbHelper.isManagerBarcode(input.trim());
      
      if (isManager) {
        print('👨‍💼 Manager barcode detected in SplashScreen!');
        
        final manager = await dbHelper.getManagerByBarcode(input.trim());
        
        if (manager != null) {
          
          
          _focusTimer?.cancel();
          
          _isProcessingInput = false;
          _showManagerSettingsDialog();
          return;
        } else {
         //log.log('Manager barcode not authorized for this store', level: LogLevel.warning);
        }
      } else {
        print('❌ Not a manager barcode: $input');
      }
    } catch (e) {
     //log.log('Error processing barcode in SplashScreen: $e', level: LogLevel.error);
      print('❌ Error processing barcode: $e');
    } finally {
      _isProcessingInput = false;
      Future.delayed(Duration(milliseconds: 100), () {
        _focusInputField();
      });
      print('✅ Input processing complete in SplashScreen');
    }
  }

  void _showManagerSettingsDialog() {
    if (!mounted || _isManagerDialogShowing) return;

    setState(() {
      _isManagerDialogShowing = true;
    });

   //log.log('Showing manager settings dialog in SplashScreen', level: LogLevel.info);
    
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 500),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          ),
          child: FadeTransition(
            opacity: animation,
            child: child,
          ),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: 650,
              minWidth: 600,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                  ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: const EdgeInsets.all(20),
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 20),
                    
                    Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 20),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.settings,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Text(
                            AppLocalizations.of(context)?.translate('manager_settings') ?? 'Manager Settings',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.95),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.1),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          _buildSettingOption(
                            icon: Icons.wifi,
                            iconColor: Colors.blue.shade600,
                            title: AppLocalizations.of(context)?.translate('wifi_settings') ?? 'WiFi Settings',
                            subtitle: AppLocalizations.of(context)?.translate('configure_network_connection') ?? 
                                    'Configure network connection',
                            onTap: () {
                              if (!mounted) return;
                              setState(() {
                                _isManagerDialogShowing = false;
                              });
                              Navigator.pop(context);
                               // ✅ Push WiFi settings and wait for result
                              final result =  Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => WifiSettingPage(),
                                ),
                              );
                             // ✅ If WiFi connected successfully, re-run initialization
                              if (result == true && mounted) {
                                print('📶 WiFi connected, re-initializing app...');
                                // Reset navigation flag to allow re-navigation
                                _navigationAttempted = false;
                                _initialSyncCompleted = false;
                                
                                // Re-run initialization
                                _initializeApp();
                              } else {
                                // Just restart focus if cancelled
                                _startContinuousFocus();
                              }
                            },
                          ),
                          
                          const SizedBox(height: 12),
                          
                          _buildSettingOption(
                            icon: Icons.restart_alt,
                            iconColor: Colors.red.shade600,
                            title: AppLocalizations.of(context)?.translate('reboot_system') ?? 'Reboot System',
                            subtitle: AppLocalizations.of(context)?.translate('restart_the_application') ?? 
                                     'Restart the application',
                            onTap: () {
                              _showRebootConfirmationDialog(context);
                            },
                          ),
                        ],
                      ),
                    ),
                    
                    const SizedBox(height: 10),
                  ],
                ),
                
                Positioned(
                  top: 0,
                  right: 0,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        if (!mounted) return;
                        setState(() {
                          _isManagerDialogShowing = false;
                        });
                        Navigator.pop(context);
                        _startContinuousFocus();
                       //log.log('Manager settings dialog closed', level: LogLevel.info);
                      },
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        width: 55,
                        height: 55,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.4),
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 35,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettingOption({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.grey.shade50,
                Colors.grey.shade100,
              ],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.grey.shade200,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 5,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      iconColor.withOpacity(0.15),
                      iconColor.withOpacity(0.08),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: iconColor.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: 42,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 18,
                        color: Colors.grey.shade600,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.arrow_forward_ios,
                  color: Colors.grey.shade600,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRebootConfirmationDialog(BuildContext parentContext) {
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          ),
          child: FadeTransition(
            opacity: animation,
            child: child,
          ),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: 500,
              minWidth: 400,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                  ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: const EdgeInsets.all(24),
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade400,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.orange.withOpacity(0.4),
                            blurRadius: 15,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.warning_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                    ),
                    
                    const SizedBox(height: 20),
                    
                    Text(
                      AppLocalizations.of(context)?.translate('confirm_reboot') ?? 'Confirm Reboot',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    
                    const SizedBox(height: 20),
                    
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.95),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        AppLocalizations.of(context)?.translate('reboot_confirmation_message') ?? 
                        'Are you sure you want to reboot the system? This will restart the application.',
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.black87,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    
                    const SizedBox(height: 24),
                    
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.pop(context);
                              Navigator.pop(parentContext);
                              _performReboot();
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red.shade600,
                              foregroundColor: Colors.white,
                              elevation: 5,
                              shadowColor: Colors.red.withOpacity(0.5),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              AppLocalizations.of(context)?.translate('reboot') ?? 'Reboot',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                
                Positioned(
                  top: 0,
                  right: 0,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        Navigator.pop(context);
                        setState(() {
                          _isManagerDialogShowing = false;
                        });
                        _startContinuousFocus();
                      },
                      borderRadius: BorderRadius.circular(25),
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(25),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.4),
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _performReboot() async {
   //log.log('System rebooting from SplashScreen...', level: LogLevel.info);
    
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return WillPopScope(
          onWillPop: () async => false,
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                    ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 60,
                    height: 60,
                    child: CircularProgressIndicator(
                      strokeWidth: 5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    AppLocalizations.of(context)?.translate('rebooting') ?? 'Rebooting...',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)?.translate('please_wait') ?? 'Please wait',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.white.withOpacity(0.8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    
    await Future.delayed(const Duration(seconds: 2));
    await _rebootSystem();
  }

  Future<void> _rebootSystem() async {
    try {
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/reboot'],
        environment: Platform.environment,
      );

      process.stdin.writeln('Asmsaf1657\$');
      await process.stdin.flush();

      final exitCode = await process.exitCode;
      final stdout = await process.stdout.transform(utf8.decoder).join();
      final stderr = await process.stderr.transform(utf8.decoder).join();

      print('Exit Code: $exitCode');
      print('Stdout: $stdout');
      print('Stderr: $stderr');

      if (exitCode != 0) {
        print('Reboot failed with exit code $exitCode');
      }
    } catch (e) {
      print('Error during reboot: $e');
    }
  }

  bool _isZeroing = false;
  int _zeroAttempt = 0;
Future<void> _zeroLoadCell() async {
  const int maxRetries = 25;
  const Duration timeout = Duration(seconds: 5);
  
  if (mounted) {
    setState(() {
      _isZeroing = true;
      _zeroAttempt = 0;
    });
  }
  
  try {
    const serverUrl = 'http://localhost:8001/zero-calibration';
    
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      if (mounted) {
        setState(() {
          _zeroAttempt = attempt;
        });
      }
      
      try {
       //log.log('🔄 Zero calibration attempt $attempt/$maxRetries', level: LogLevel.info);
       //log.log('   URL: $serverUrl', level: LogLevel.debug);
        
        final response = await http.post(
          Uri.parse(serverUrl),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ).timeout(timeout);
        
       print('   Response status: ${response.statusCode}');
       print('   Response body: ${response.body}');
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          bool isSuccess = (data['success'] == true);
          
          if (isSuccess) {
            if (mounted) {
              setState(() {
                _isZeroing = false;
              });
            }
            
            final message = data['message'] ?? 'Zero calibration successful';
           //log.log('✅ Zero calibration successful!', level: LogLevel.info);
            
            if (mounted) {
              /*ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(message),
                  backgroundColor: Colors.green,
                  duration: Duration(seconds: 2),
                ),
              );*/
            }
            
            return;
          } else {
            final error = data['error'] ?? 'Unknown error';
           //log.log('❌ Zero calibration failed: $error', level: LogLevel.warning);
            
            if (mounted) {
              /*ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Zero failed: $error'),
                  backgroundColor: Colors.orange,
                ),
              );*/
            }
          }
        } else {
         //log.log('❌ HTTP ${response.statusCode}: ${response.body}',                level: LogLevel.warning);
        }
        
      } on TimeoutException catch (e) {
       //log.log('⏱️ Timeout on attempt $attempt: $e', level: LogLevel.warning);
      } on SocketException catch (e) {
       //log.log('🔌 Network error on attempt $attempt: $e', level: LogLevel.error);
       //log.log('   Check if server is running and accessible', level: LogLevel.error);
      } catch (e) {
       //log.log('💥 Exception on attempt $attempt: $e', level: LogLevel.error);
      }
      
      if (attempt < maxRetries) {
        final delay = Duration(milliseconds: 1000 * attempt);
       //log.log('⏳ Waiting ${delay.inSeconds}s before retry...',                level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
   //log.log('🚫 Zero calibration failed after $maxRetries attempts', level: LogLevel.error);
    
    if (mounted) {
      /*ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Zero calibration failed after $maxRetries attempts'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );*/
    }
    
    throw Exception('Zero calibration failed after $maxRetries attempts');
    
  } catch (e) {
   //log.log('💀 Fatal zero calibration error: $e', level: LogLevel.error);
    // Don't rethrow to prevent app crash
  } finally {
    if (mounted) {
      setState(() {
        _isZeroing = false;
        _zeroAttempt = 0;
      });
    }
  }
}
  Future<void> _initializeApp() async {
  try {
    bool hasInternet = await widget.connectivityService.waitForConnection();
    
    if (!hasInternet) {
      return;
    }
    
    // ❌ REMOVE - Already done in main()
    // final migrationReport = await dbHelper.migrateDatabase();
    
    // ✅ Just load UI components and sync products
    await _fetchVersion();
    await _loadLogo();  // Just loads already-downloaded logo
    await _checkCartStatus();
    await _initializeDatabase();  // Syncs products/categories only
    await Future.delayed(Duration(seconds: 1));
    
    if (mounted) {
      setState(() {
        _isLoadingData = false;
      });
      _navigateToMainAppScreenIfReady();
    }
  } catch (e) {
    print('Error during app initialization: $e');
  }
}

void _showMigrationAlert(Map<String, dynamic> report) {
  String message = 'Database Updated:\n';
  
  if (report['tablesCreated'].isNotEmpty) {
    message += '\nTables Created: ${report['tablesCreated'].length}';
  }
  
  if (report['columnsAdded'].isNotEmpty) {
    message += '\nColumns Added: ${report['columnsAdded'].length}';
    message += '\n  ${report['columnsAdded'].join('\n  ')}';
  }
  
  print('📢 $message');
  
  // Optional: Show a brief snackbar
  /*ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Database schema updated successfully'),
      backgroundColor: Colors.blue,
      duration: Duration(seconds: 3),
    ),
  );*/
}
  
  
Future<void> _syncData() async {
  try {   
    // Get the last sync timestamp
    final lastUpdated = await dbHelper.getLastSyncTimestamp();
    final lastUpdatedCategory = await dbHelper.getLastSyncTimestampCategory();
    
    // Fetch updated products from the server
    final updatedProducts = await apiService.fetchUpdatedProducts(lastUpdated ?? '1970-01-01T00:00:00Z');
    final updatedProductsCategories = await apiService.fetchUpdatedCategories(lastUpdatedCategory ?? '1970-01-01T00:00:00Z');
    
    if (updatedProducts.isNotEmpty) {
      await dbHelper.insertOrUpdateProducts(updatedProducts);
      CategoriesPLUCache().invalidate();
      for (var product in updatedProducts) {
        final barcode = product['barcode'] as String;
        await apiService.checkAndDownloadProductImage(barcode);
      }
      //log.log('Synced ${updatedProducts.length} updated products and their images', level: LogLevel.info);
    } else {
      //log.log('No updated products to sync', level: LogLevel.info);
    }
    
    if (updatedProductsCategories.isNotEmpty) {
      await dbHelper.insertOrUpdateCategory(updatedProductsCategories);
      CategoriesPLUCache().invalidate();
      for (var category in updatedProductsCategories) {
        final categoryCode  = (category['code'] as int).toString();
        await apiService.checkAndDownloadCategoryImage(categoryCode);
      }
      //log.log('Synced ${updatedProductsCategories.length} updated categories and their images', level: LogLevel.info);
    } else {
      //log.log('No updated categories to sync', level: LogLevel.info);
    }
    
    // ✅ ADD THIS: Sync special offers/advertisements
    // ✅ Fetch and update store info
    final storeData = await apiService.fetchStoreInfo(storeCode!);
    if (storeData != null) {
      await dbHelper.insertOrUpdateInfoStore(storeCode!, storeData);
      
      // Check if special offers sync is enabled
      final checkSpecialAdv = await dbHelper.getCheckSpecialAdv();
      if (checkSpecialAdv == 1) {
        log.log('🎬 checkSpecialAdv is enabled, syncing special offers...', level: LogLevel.info);
        await apiService.syncSpecialOffers();
      } else {
        log.log('⏭️ checkSpecialAdv is disabled, skipping special offers sync', level: LogLevel.info);
      }
    }
    final checkSpecialAdv = await dbHelper.getCheckSpecialAdv();
    if (checkSpecialAdv == 1) {
      log.log('🎬 checkSpecialAdv is enabled, syncing special offers...', level: LogLevel.info);
      await apiService.syncSpecialOffers();
    } else {
      log.log('⏭️ checkSpecialAdv is disabled, skipping special offers sync', level: LogLevel.info);
    }
    
    await _checkAndDownloadAppVersion();

  } catch (e) {
    //log.log('Error syncing data or images: $e', level: LogLevel.error);
  }
}
void _startPeriodicSync() async{

  int? updateTimeDelay = await apiService.getUpdateTimeDelay(cartSerialNumber!);
  if(updateTimeDelay!=null){
  _syncTimer = Timer.periodic(Duration(minutes: updateTimeDelay), (timer) async {
    try {
     //log.log('Starting periodic sync...', level: LogLevel.info);

      // Perform the sync
      await _syncData();

     //log.log('Periodic sync completed successfully', level: LogLevel.info);
    } catch (e) {
     //log.log('Error during periodic sync: $e', level: LogLevel.error);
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
     //log.log('Staging directory exists at $stagingPath, skipping download', level: LogLevel.info);
      return;
    }

    // Check for updates
    String currentVersion = await dbHelper.getSoftwareVersion();
    Map? updateInfo = await apiService.checkForUpdates(cartSerialNumber!, currentVersion);

    if (updateInfo == null || !updateInfo.containsKey('new_version')) {
     //log.log('No update available or invalid update info', level: LogLevel.info);
      return;
    }

    String newVersion = updateInfo['new_version'];
    if (currentVersion == newVersion) {
     //log.log('Already on the latest version: $currentVersion', level: LogLevel.info);
      return;
    }

   //log.log('New version available: $currentVersion -> $newVersion, downloading silently', level: LogLevel.info);

    // Download and prepare the update in the background
    bool updatePrepared = await versionManager.downloadAndPrepareUpdate(  // Changed from _downloadAndPrepareUpdate
      cartSerialNumber!,
      newVersion,
    );

    if (updatePrepared) {
     //log.log('Update downloaded and staged successfully, will apply on restart', level: LogLevel.info);
    } else {
     //log.log('Failed to prepare update', level: LogLevel.error);
    }
  } catch (e) {
   //log.log('Error checking or downloading app version: $e', level: LogLevel.error);
  }
} 
///////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
Future<bool> isLocalDatabaseEmpty() async {
  final db = await dbHelper.database;
  final result = await db.rawQuery('SELECT COUNT(*) as count FROM tblproduct');
  final int count = result.first['count'] as int;
  return count == 0; // Return true if the database is empty
}
Future<bool> isLocalDatabaseEmptyCategories() async {
  final db = await dbHelper.database;
  final result = await db.rawQuery('SELECT COUNT(*) as count FROM tblProductCategory');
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
    // ✅ Ensure all core tables exist FIRST
    //await dbHelper.ensureAllTablesExist();
    // Create tblproduct table if it doesn't exist
    //await dbHelper.createProductTable();

    // Check if the local database is empty
    bool isDatabaseEmpty = await isLocalDatabaseEmpty();
    bool isDatabaseEmptyCategories = await isLocalDatabaseEmptyCategories();

    if (isDatabaseEmpty) {
      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('fetching_product_data') ?? 'Fetching product data...';
        });
      }

      // Fetch all products from the server (initial sync)
      final products = await apiService.fetchProducts(storeCode: storeCode);

    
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
      //log.log('Local database already has data. Skipping initial sync.', level: LogLevel.info);
      print('Local database already has data. Skipping initial sync.');
    }

    if (isDatabaseEmptyCategories) {
      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('fetching_category_data') ?? 'Fetching category data...';
        });
      }

      // Fetch all products from the server (initial sync)
      final categories = await apiService.fetchCategories();


      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('processing_category_data') ?? 'Processing category data...';
        });
      }

      // Insert or update products in the local database
      int totalRecords = categories.length;
      int processedRecords = 0;

      for (var category in categories) {
        await dbHelper.insertOrUpdateCategory([category]);
        processedRecords++;

        // Update progress
        if (mounted) {
          setState(() {
            _syncProgress = processedRecords / totalRecords;
            _syncStatus = AppLocalizations.of(context)?.translate('processing_category') 
            .replaceAll('{processedRecords}', '$processedRecords')
            .replaceAll('{totalRecords}', '$totalRecords')
            ?? 'Processing category $processedRecords of $totalRecords...';
          });
        }
      }

      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('downloading_category_images') ?? 'Downloading category images...';
          _syncProgress = 0.0; // Reset progress for image download
        });
      }

      // Download product images in parallel
      await _downloadImagesCategories(categories);

      if (mounted) {
        setState(() {
          _syncStatus = AppLocalizations.of(context)?.translate('category_images_downloaded_successfully') ?? 'Category images downloaded successfully!';
          _syncProgress = 1.0; // Mark as 100% complete
        });
      }
    } else {
      //log.log('Local database already has data. Skipping initial sync.', level: LogLevel.info);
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

    //log.log('Error initializing database or fetching data: $e', level: LogLevel.error);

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
Future<void> _downloadImagesCategories(List<Map<String, dynamic>> categories) async {
  const maxConcurrentDownloads = 200; // Adjust based on network and device capabilities
  final totalRecords = categories.length;
  int processedRecords = 0;

  for (var i = 0; i < totalRecords; i += maxConcurrentDownloads) {
    // Calculate the end index for the current batch
    final endIndex = (i + maxConcurrentDownloads < totalRecords)
        ? i + maxConcurrentDownloads
        : totalRecords;

    // Get the current batch of products
      final batch = categories.sublist(i, endIndex).map((category) async {
      final code = (category['code'] as int).toString();
      await apiService.checkAndDownloadCategoryImage(code);

      if (mounted) {
        setState(() {
          processedRecords++;
          _syncProgress = processedRecords / totalRecords;
          _syncStatus = AppLocalizations.of(context)?.translate('downloading_images_for_category') 
            .replaceAll('{processedRecords}', '$processedRecords')
            .replaceAll('{totalRecords}', '$totalRecords')
            ?? 'Downloading images for category $processedRecords of $totalRecords...';
    
        });
      }
    }).toList();

    // Download images in the current batch in parallel
    await Future.wait(batch);
  }
}
void _navigateToMainAppScreenIfReady() {
  if (_navigationAttempted) {
    print('⚠️ Navigation already in progress, skipping');
    return;
  }

  print('🔍 Checking navigation readiness: initialSync=$_initialSyncCompleted, dbInit=$_isDatabaseInitialized, license=$isLicenseValid, mounted=$mounted');

  if (_initialSyncCompleted && _isDatabaseInitialized && isLicenseValid && mounted) {
    _navigationAttempted = true;
    print('✅ All conditions met, navigating to RootScreen');
    
    // Cancel all timers before navigation
    _focusTimer?.cancel();
    _navigationRetryTimer?.cancel();

    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => RootScreen(
          apiService: apiService,
          versionManager: versionManager,
          connectivityService: widget.connectivityService,
          onLocaleChange: widget.onLocaleChange,
        ),
        transitionDuration: Duration.zero,
      ),
      (Route<dynamic> route) => false,  // ✅ Remove ALL routes from stack
    );
  } else {
    print('⏳ Not ready to navigate yet');
    _scheduleNavigationRetry();
  }
}

  void _scheduleNavigationRetry() {
    if (_navigationRetryCount >= _maxNavigationRetries) {
      print('❌ Max navigation retries reached');
      return;
    }

    _navigationRetryTimer?.cancel();
    _navigationRetryTimer = Timer(Duration(seconds: 2), () {
      _navigationRetryCount++;
      print('🔄 Navigation retry attempt $_navigationRetryCount/$_maxNavigationRetries');
      _navigateToMainAppScreenIfReady();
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
      //log.log('Error fetching package version: $e',level: LogLevel.info);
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
        final appDir = Directory.current.path;
        
        logoPath = '$appDir/drovver/images/logo$bannerCode$holdingCode.png';
        final appFile = File(logoPath!);

        if (await appFile.exists()) {
          setState(() {
            _logoFile = appFile;
            //log.log('Found logo at: $appLogoPath',level: LogLevel.info);
            print('Found logo at: $logoPath');
          });
          return;
        }

        else {
          // Try downloading the logo if it doesn't exist anywhere
          //String? downloadedLogoPath = await apiService.checkAndDownloadLogo(cartSerialNumber!, storeCode!);
          if (logoPath != null) {
            setState(() {
              _logoFile = File(logoPath!);
              //log.log('Using downloaded logo at: $logoPath',level: LogLevel.info);
              print('Using downloaded logo at: $logoPath');
            });
          } else {
            //log.log('Logo not found and could not be downloaded',level: LogLevel.info);
            print('Logo not found and could not be downloaded');
          }
        }
      } else {
        //log.log('No storeCode available, cannot load logo',level: LogLevel.info);
        print('No storeCode available, cannot load logo');
      }
    } catch (e) {
      //log.log('Error loading logo: $e',level: LogLevel.info);
      print('Error loading logo: $e');
    }
  }

 @override
Widget build(BuildContext context) {
  return GestureDetector(
    onTap: () {
      _focusInputField();
    },
    child: Scaffold(
      backgroundColor: Colors.black,  // 👈 Add this line
      appBar: null,
      body: Stack(
        children: [
          // HIDDEN INPUT FIELD FOR BARCODE SCANNER (positioned off-screen)
          Positioned(
            left: -1000,
            top: -1000,
            child: SizedBox(
              width: 1,
              height: 1,
              child: TextField(
                controller: _inputController,
                focusNode: _inputFocusNode,
                keyboardType: TextInputType.none,
                onSubmitted: _onInputSubmitted,
                style: TextStyle(color: Colors.transparent, fontSize: 1),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                ),
              ),
            ),
          ),
          
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _logoFile != null
                    ? Image.file(_logoFile!, width: 817, height: 252, fit: BoxFit.fill)
                    : Image.asset('images/logo.png'),
                SizedBox(height: 20),

                if (_isLoadingData)
                  Column(
                    children: [
                      CircularProgressIndicator(
                        value: _syncProgress,
                        backgroundColor: Colors.grey[300],
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                      ),
                      SizedBox(height: 10),
                      Text(
                        '$_syncStatus (${(_syncProgress * 100).toStringAsFixed(1)}%)',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white,  // 👈 Changed to white for visibility
                        ),
                      ),
                    ],
                  ),

                if (_cartStatus.isNotEmpty && !_checkingForUpdates && !_isLoadingData)
                  Text(
                    _cartStatus,
                    style: TextStyle(
                      fontSize: 16,
                      color: _dbInitError || (!_isCartVerified) ? Colors.red : Colors.green,
                    ),
                  ),

                SizedBox(height: 10),
                if (cartSerialNumber != null)
                  Text(
                    (AppLocalizations.of(context)?.translate('cart_id') ?? 'Cart ID: {cartSerialNumber}')
                        .replaceAll('{cartSerialNumber}', cartSerialNumber.toString()),
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[400],  // 👈 Changed to lighter grey for visibility
                    ),
                  ),
              ],
            ),
          ),

          Positioned(
            bottom: 20,
            left: 0,
            right: 0,
            child: Center(
              child: Text(
                _version,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.white,  // 👈 Changed to white for visibility
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
}