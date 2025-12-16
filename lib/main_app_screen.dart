import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'dart:math' as math;
import 'full_screen_media.dart';
import 'invoice_list.dart';
//import 'setting.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'api_service.dart';
import 'version_manager.dart';
import 'main.dart' as globals;
import 'network_connectivity_service.dart';
import 'database_helper.dart';
import 'package:country_flags/country_flags.dart';
import 'package:audioplayers/audioplayers.dart';
import 'map_screen.dart';
import 'package:smart_shopping_cart/bluetooth_service.dart';
import 'package:smart_shopping_cart/custom_just_numeric_keyboard.dart';
import 'them_manager.dart';
import 'connectivity_service.dart';
import 'package:path/path.dart' as path;
import 'main.dart' as mainglobals;
import 'dart:math';
import 'weight_converter.dart';
import 'wifi_setting.dart';
Map<String, dynamic>? customerInfo;

class MainAppScreen extends StatefulWidget {
  final ApiService apiService;
  final VersionManager versionManager;
  final ConnectivityService connectivityService; // Add this
  
  const MainAppScreen({
    required this.apiService,
    required this.versionManager,
    required this.connectivityService, // Add this
    super.key,
  });
  
  @override
  _MainAppScreenState createState() => _MainAppScreenState();
}

class _MainAppScreenState extends State<MainAppScreen> with TickerProviderStateMixin {
  final BluetoothService _bluetoothService = BluetoothService();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final LoggingService log = LoggingService();
  final DatabaseHelper dbHelper = DatabaseHelper();  
  late NetworkConnectivityService _networkMonitor;
  bool _isDisposed = false;
  int batteryPercentage = 100;
  String currentTime = '';
  Locale _currentLocale = Locale('en', '');
  late Timer _timer;
  late AnimationController _rotationController;
  Timer? _inactivityTimer;
  bool _debugTimerActive = false;
  bool _isServerReady = false;
  Process? _serverProcess;
  double _currentVolume = 50.0;
  bool _isMuted = false;
  double _lastNonZeroVolume = 50.0;
  final FocusNode _inputFocusNode = FocusNode();
  final TextEditingController _inputController = TextEditingController();
  Timer? _debounceTimer;
  bool _isProcessingScan = false;
  String _lastInput = '';
  String _storeLogoPath = '';
  bool _isTaring = false;
  int _tareAttempt = 0;
  double taredWeight=0.0;
  bool _isRemovalDialogShowing = false; // ADD THIS LINE

 @override
void initState() {
  super.initState();
  
  // NEW: Register callback for when connection is restored
  widget.connectivityService.addConnectionRestoredListener(_onConnectionRestored);
  
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    widget.connectivityService.updateContext(context);
    if (mounted && !_isDisposed) {
      _resetInactivityTimer?.call();
      _focusInputField();
      await _preloadAudioFiles();
      await _loadStoreLogo();
    }
  });
  
  _bluetoothService.startCartTracking();
  
  _networkMonitor = NetworkConnectivityService(
    apiService: widget.apiService,
    onNetworkAvailable: _handleNetworkAvailable,
  );
  _networkMonitor.startMonitoring();
  
  updateTime();
  _timer = Timer.periodic(const Duration(seconds: 1), (timer) => updateTime());
  _fetchBatteryLevel();
  
  _rotationController = AnimationController(
    duration: const Duration(seconds: 5),
    vsync: this,
  )..repeat();
  
  _startInactivityTimer();
  //_startFlaskServer();
}
/// Called when internet connection is restored after being lost
void _onConnectionRestored() {
 //log.log('🔄 Connection restored in MainAppScreen, refreshing UI state', level: LogLevel.info);
  
  if (!mounted || _isDisposed) return;
  
  // IMMEDIATE state update to rebuild entire UI including keyboard
  if (mounted) {
    setState(() {
      // Clear any processing flags
      _isProcessingScan = false;
      _isCalibrating = false;
      _isRemovalDialogShowing = false;
    });
  }
  
  // Multiple delayed refocus attempts with longer delays
  Future.delayed(Duration(milliseconds: 300), () {
    if (!mounted || _isDisposed) return;
    
   //log.log('🔄 First rebuild after connection restored', level: LogLevel.info);
    
    setState(() {
      // Force complete rebuild
    });
    
    // Clear focus
    FocusScope.of(context).unfocus();
  });
  
  Future.delayed(Duration(milliseconds: 600), () {
    if (!mounted || _isDisposed) return;
    
   //log.log('🔄 Second rebuild and refocus attempt', level: LogLevel.info);
    
    setState(() {
      // Another rebuild to ensure keyboard is fresh
    });
    
    // Refocus input field
    _focusInputField();
  });
  
  Future.delayed(Duration(milliseconds: 1000), () {
    if (!mounted || _isDisposed) return;
    
   //log.log('🔄 Final refocus attempt', level: LogLevel.info);
    
    // Final refocus
    _focusInputField();
    _resetInactivityTimer?.call();
    
   //log.log('✅ Input field refocused and keyboard should be responsive', level: LogLevel.info);
  });
  
  // Extra attempt after 2 seconds
  Future.delayed(Duration(milliseconds: 2000), () {
    if (mounted && !_isDisposed) {
      _focusInputField();
     //log.log('✅ Final focus guarantee', level: LogLevel.info);
    }
  });
}


Future<double> _getCurrentWeight() async {
  final response = await http.get(
    Uri.parse('http://localhost:8001/weight?address=2'),
  );
  if (response.statusCode == 200) {
    final data = json.decode(response.body);
    return data['weight'] ?? 0.0;
  }
  return 0.0;
}
// NEW METHOD: Reset scale by asking user to remove bag
Future<void> _resetScaleWithUserPrompt() async {
  try {
    // Step 1: Ask user to remove bag
    bool? shouldRemove = await _showRemoveBagDialog();
    if (shouldRemove != true) {
      // User cancelled, mark as not tared so next operation can work
      setState(() {
        _isScaleTared = false;
      });
      return;
    }

    // Step 2: Wait a moment for user to remove bag
    await Future.delayed(Duration(seconds: 2));

    // Step 3: Tare the empty scale to reset
    _showLoadingDialog(
      AppLocalizations.of(context)?.translate('wait') ?? 'WAITING..'
    );

    const serverUrl = 'http://localhost:8001/tare?address=2';
    
    final response = await http.post(
      Uri.parse(serverUrl),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ).timeout(Duration(seconds: 5));

    // Close loading dialog
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      bool isSuccess = (data['success'] == true) || (data['status'] == 'success');
      
      if (isSuccess) {
        setState(() {
          _isScaleTared = false;
          taredWeight = 0.0;
        });
        print('✅ Scale reset successful!');
        
        // Step 4: Show message to place bag back
        //await _showPlaceBagBackDialog();
      } else {
        throw Exception('Reset failed');
      }
    } else {
      throw Exception('HTTP ${response.statusCode}');
    }
  } catch (e) {
    print('💀 Scale reset error: $e');
    // Even if reset fails, mark as not tared
    setState(() {
      _isScaleTared = false;
    });
    
    if (mounted) {
      // Close any open dialogs
      try {
        Navigator.of(context, rootNavigator: true).pop();
      } catch (_) {}
    }
  }
}
Future<bool?> _showRemoveBagDialog() {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.5),
    builder: (BuildContext context) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.3,
          padding: const EdgeInsets.all(40),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon - Remove/Take out icon
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  Icons.remove_shopping_cart_outlined,
                  color: Colors.white,
                  size: 60,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('remove_bag_title') ?? 
                'Please Remove Your Bag',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('remove_bag_message') ?? 
                  'To continue, please temporarily remove your bag from the cart. You can place it back afterwards.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              
              const SizedBox(height: 40),
              
              // Buttons
              Row(
                children: [
                  // Cancel Button
                  /*Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(false),
                      child: Container(
                        height: 65,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          color: Colors.white.withOpacity(0.15),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.3),
                            width: 2,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  
                  const SizedBox(width: 20),*/
                  
                  // Done Button
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(true),
                      child: Container(
                        height: 65,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: LinearGradient(
                            colors: [
                              Colors.grey.shade400,
                              Colors.grey.shade600,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.grey.withOpacity(0.4),
                              blurRadius: 15,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('bag_removed') ?? 'Bag Removed',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(
                                Icons.check_circle,
                                color: Colors.white,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
// Dialog asking user to PLACE BAG BACK
/*Future<void> _showPlaceBagBackDialog() {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.5),
    builder: (BuildContext context) {
      // Auto-close after 3 seconds
      Future.delayed(Duration(seconds: 3), () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });

      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.5,
          padding: const EdgeInsets.all(40),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon - Add back icon
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  Icons.add_shopping_cart,
                  color: Colors.white,
                  size: 60,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('place_bag_back_title') ?? 
                'Place Your Bag Back',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('place_bag_back_message') ?? 
                  'You can now place your bag back in the cart.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Auto-close indicator
              Text(
                AppLocalizations.of(context)?.translate('auto_close_message') ?? 
                'This will close automatically...',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}*/
 Future<void> _tareLoadCell1() async {
  const int maxRetries = 25;
  const Duration timeout = Duration(seconds: 5);

  setState(() {
    _isTaring = true;
    _tareAttempt = 0;
  });

  try {
    const serverUrl = 'http://localhost:8001/tare?address=2';

    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      setState(() {
        _tareAttempt = attempt;
      });

      try {
        print('🔄 Tare attempt $attempt/$maxRetries');
        
        final response = await http.post(
          Uri.parse(serverUrl),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ).timeout(timeout);

        print('Response status: ${response.statusCode}');
        print('Response body: ${response.body}');

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          bool isSuccess = (data['success'] == true) || (data['status'] == 'success');
          
          if (isSuccess) {
            setState(() {
              _isTaring = false;
              taredWeight = data['tared_weight'] ?? data['new_weight'] ?? 0.0;
              _isScaleTared = true; // Mark scale as tared
            });
            
            print('✅ Tare successful! Tared weight: $taredWeight kg');
            return; // Success!
          } else {
            final error = data['error'] ?? 'Unknown error';
            print('❌ Tare failed: $error');
          }
        } else {
          print('❌ HTTP ${response.statusCode}: ${response.body}');
        }
      } on TimeoutException catch (e) {
        print('⏱️ Timeout on attempt $attempt: $e');
      } on SocketException catch (e) {
        print('🔌 Network error on attempt $attempt: $e');
      } catch (e) {
        print('💥 Exception on attempt $attempt: $e');
      }

      if (attempt < maxRetries) {
        final delay = Duration(milliseconds: 1000 * attempt);
        await Future.delayed(delay);
      }
    }

    throw Exception('Tare operation failed after $maxRetries attempts');
  } catch (e) {
    print('💀 Fatal tare error: $e');
    rethrow;
  } finally {
    if (mounted) {
      setState(() {
        _isTaring = false;
        _tareAttempt = 0;
      });
    }
  }
}
  Future<void> _loadStoreLogo() async {
    // Add connectivity check for loading store logo
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    try {
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.storeLogo 
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [globals.cartSerialNumber]);
      
      if (result.isNotEmpty && mounted) {
        final logoFileName = result.first['storeLogo'] as String?;
        if (logoFileName != null && logoFileName.isNotEmpty) {
          final appDir = Directory.current.path;
          final logoPath = '$appDir/drovver/$logoFileName';
          //final logoPath = '$appDir/drovver/1.png';
          if (await File(logoPath).exists()) {
            setState(() {
              _storeLogoPath = logoPath;
            });
          }
        }
      }
    } catch (e) {
     //log.log('Error loading store logo: $e', level: LogLevel.error);
    }
  }

  Future<void> _preloadAudioFiles() async {
    try {
      final audioKeys = [
        'please_enter_cell_number_or_barcode_audio',
        'customer_not_found_audio',
        'error_audio',
      ];
      for (final audioKey in audioKeys) {
        final audioFileName = AppLocalizations.of(context)?.translate(audioKey) ?? '';
        if (audioFileName.isEmpty) continue;
        final appDir = Directory.current.path;
        final fullPath = '$appDir/drovver/$audioFileName';
        if (await File(fullPath).exists()) {
          await _audioPlayer.setSource(DeviceFileSource(fullPath));
          print('Preloaded audio: $fullPath');
        }
      }
    } catch (e) {
      print('Error preloading audio files: $e');
    }
  }

  void _focusInputField() {
    if (_isDisposed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed || !mounted) return;
      try {
        if (!_inputFocusNode.hasFocus) {
          FocusScope.of(context).requestFocus(_inputFocusNode);
         //log.log('Input field focused', level: LogLevel.debug);
        }
      } catch (e) {
       //log.log('Error focusing input field: $e', level: LogLevel.error);
      }
    });
  }

  bool _isPhoneNumber(String input) {
    // Remove any non-digit characters for checking
    final digitsOnly = input.replaceAll(RegExp(r'[^0-9]'), '');
    // Phone numbers are typically 10-15 digits
    return digitsOnly.length >= 10 && digitsOnly.length <= 15;
  }

  // Enhanced phone number formatting method
  String _formatPhoneNumber(String input) {
    // Remove any non-digit characters
    final digitsOnly = input.replaceAll(RegExp(r'[^0-9]'), '');
    
    // If it's 10 digits or less, format as USA phone number (xxx-xxx-xxxx)
    if (digitsOnly.length <= 10) {
      if (digitsOnly.length <= 3) {
        return digitsOnly;
      } else if (digitsOnly.length <= 6) {
        return '${digitsOnly.substring(0, 3)}-${digitsOnly.substring(3)}';
      } else if (digitsOnly.length <= 10) {
        return '${digitsOnly.substring(0, 3)}-${digitsOnly.substring(3, 6)}-${digitsOnly.substring(6)}';
      }
    }
    
    // If more than 10 digits, return as loyalty number (no formatting)
    return digitsOnly;
  }
  // Add this helper method:
    void _showNoConnectionMessage() {
      if (mounted) {
         _showMessage(
         AppLocalizations.of(context)?.translate('no_internet_connection') ?? 
                  'No internet connection. Please check your network.',
          isError: false,
        );
      }
    }
  void _onInputSubmitted(String input) async {
  if (_isProcessingScan || input.trim().isEmpty) {
    print('⏭️ Skipping input: processing=$_isProcessingScan, empty=${input.trim().isEmpty}');
    return;
  }
  
  print('📥 Processing input: $input');
  
  _isProcessingScan = true;
  _lastInput = input;
  _inputController.clear();
  
 //log.log('Processing input: $input', level: LogLevel.debug);

  try {
    // Check if it's a manager barcode FIRST (local database - no internet needed)
    final isManager = await dbHelper.isManagerBarcode(input.trim());
    
    if (isManager) {
      print('👨‍💼 Manager barcode detected!');
      
      // Verify it's for the correct store
      final manager = await dbHelper.getManagerByBarcode(input.trim());
      
      if (manager != null) {
        final int managerCode = manager['code'] ?? 0;
       //log.log('Manager barcode detected for store: ${mainglobals.storeCode}',               level: LogLevel.info);
        _isProcessingScan = false;
        if(managerCode == 1)
          _showManagerSettingsDialog();
        return;
      } else {
       //log.log('Manager barcode detected but not for this store',               level: LogLevel.warning);
        _playAudio('error_audio');
        _showMessage(
          AppLocalizations.of(context)?.translate('unauthorized_manager') ?? 
          'Unauthorized manager barcode',
          isError: true,
        );
        _isProcessingScan = false;
        _focusInputField();
        return;
      }
    }

    // ✅ NOW check connectivity for customer lookup (requires server)
    print('🔍 Checking connection for customer lookup...');
    bool hasConnection = await widget.connectivityService.quickCheck();
    
    if (!hasConnection) {
      print('❌ No connection available');
      _playAudio('error_audio');
      _showMessage(
        AppLocalizations.of(context)?.translate('no_internet_connection') ?? 
        'No internet connection. Please check your network and try again.',
        isError: true,
      );
      _isProcessingScan = false;
      _focusInputField();
      return;
    }

    print('✅ Connection available, proceeding with customer lookup');
    
    // Proceed with customer lookup
    final cleanInput = input.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final bool isPhoneNumber = cleanInput.length == 10;
    //final isPhone = _isPhoneNumber(input);
   final customer = await widget.apiService.fetchCustomer(
    cellNo: isPhoneNumber ? cleanInput : null,
    loyaltyCode: !isPhoneNumber ? cleanInput : null,
  );
    
    if (customer != null && mounted) {
      customerInfo = customer;
      _isProcessingScan = false;
      _navigateToInvoiceList();
     //log.log('Customer found: $customer', level: LogLevel.info);
    } else {
      _playAudio('customer_not_found_audio');
      _showMessage(
        AppLocalizations.of(context)?.translate('customer_not_found') ?? 
        'Customer not found',
        isError: false,
      );
     //log.log('Customer not found for input: $input', level: LogLevel.warning);
    }
  } catch (e) {
    _playAudio('error_audio');
    _showMessage(
      AppLocalizations.of(context)?.translate('error') ?? 'Error: $e',
      isError: true,
    );
   //log.log('Error fetching customer for input $input: $e', level: LogLevel.error);
  } finally {
    _isProcessingScan = false;
    _focusInputField();
    print('✅ Input processing complete');
  }
}

void _showMessage(String message, {bool isError = false}) {
  if (!mounted) return;
  
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withOpacity(0.4),
    transitionDuration: const Duration(milliseconds: 300),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.3),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        )),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      // Auto dismiss after 3 seconds
      Future.delayed(const Duration(seconds: 3), () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.45,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isError
                  ? [Colors.red.shade700, Colors.red.shade900]
                  : [
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(25),
            boxShadow: [
              BoxShadow(
                color: isError 
                    ? Colors.red.withOpacity(0.4)
                    : Colors.black.withOpacity(0.3),
                blurRadius: 25,
                offset: const Offset(0, 10),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  isError ? Icons.error_outline : Icons.info_outline,
                  color: Colors.white,
                  size: 50,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 20),
              
              // Auto-dismiss indicator
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('tap_to_dismiss') ?? 
                  'Tap anywhere to dismiss',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 14,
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
void _showManagerSettingsDialog() {
  if (_isDisposed || !mounted) {
    /*log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_not_shown') ?? 
            'Manager settings dialog not shown: widget disposed', level: LogLevel.info);*/
    return;
  }

  setState(() {
    _isRemovalDialogShowing = true;
  });

  /*log.log(AppLocalizations.of(context)?.translate('showing_manager_settings_dialog') ?? 
          'Showing manager settings dialog', level: LogLevel.info);*/
  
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
                  
                  // Header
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
                  
                  // Settings options container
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
                        // WiFi Settings
                        _buildSettingOption(
                          icon: Icons.wifi,
                          iconColor: Colors.blue.shade600,
                          title: AppLocalizations.of(context)?.translate('wifi_settings') ?? 'WiFi Settings',
                          subtitle: AppLocalizations.of(context)?.translate('configure_network_connection') ?? 
                                  'Configure network connection',
                          onTap: () {
                            _resetInactivityTimer();
                            if (_isDisposed || !mounted) return;
                            
                            setState(() {
                              _isRemovalDialogShowing = false;
                            });
                            
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => WifiSettingPage(),
                              ),
                              );
                            // Reinitialize after closing
                            Future.delayed(Duration(milliseconds: 300), () {
                              if (mounted && !_isDisposed) {
                                _focusInputField();
                              }
                            });
                            
                            /*log.log(
                              AppLocalizations.of(context)?.translate('manager_settings_dialog_closed') ?? 
                              'Manager settings dialog closed', 
                              level: LogLevel.info
                            );*/
                          },
                        ),
                       /* const SizedBox(height: 12),
                        
                        // Calibration
                        _buildSettingOption(
                          icon: Icons.balance,
                          iconColor: Colors.orange.shade600,
                          title: AppLocalizations.of(context)?.translate('scale_calibration') ?? 'Scale Calibration',
                          subtitle: AppLocalizations.of(context)?.translate('calibrate_weight_scale') ?? 
                                  'Calibrate weight scale',
                          onTap: () {
                            _resetInactivityTimer();
                            Navigator.pop(context); // Close manager settings
                            
                            // Show calibration dialog after brief delay
                            Future.delayed(Duration(milliseconds: 300), () {
                              if (mounted && !_isDisposed) {
                                _showLoadcellCalibrationDialog();
                              }
                            });
                          },
                        ),*/
                        
                        const SizedBox(height: 12),
                        
                        // Reboot System
                        _buildSettingOption(
                          icon: Icons.restart_alt,
                          iconColor: Colors.red.shade600,
                          title: AppLocalizations.of(context)?.translate('reboot_system') ?? 'Reboot System',
                          subtitle: AppLocalizations.of(context)?.translate('restart_the_application') ?? 
                                   'Restart the application',
                          onTap: () {
                            _resetInactivityTimer();
                            _showRebootConfirmationDialog(context);
                          },
                        ),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 10),
                ],
              ),
              
              // Close button
              Positioned(
                top: 0,
                right: 0,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      _resetInactivityTimer();
                      if (_isDisposed || !mounted) return;
                      setState(() {
                        _isRemovalDialogShowing = false;
                      });
                      _focusInputField();
                      Navigator.pop(context);
                      /*log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_closed') ?? 
                             'Manager settings dialog closed', level: LogLevel.info);*/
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
void _showVersionDialog() async{
  // Get app version - you'll need to add package_info_plus to your pubspec.yaml
  // For now, I'll use a placeholder. Replace with actual version retrieval
  String currentVersion = await dbHelper.getSoftwareVersion(); // Replace with actual version from PackageInfo
  
  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black54,
    builder: (BuildContext context) {
      // Auto-close after 3 seconds
      Future.delayed(Duration(seconds: 3), () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            // Main dialog content
            Container(
              width: 400,
              //margin: const EdgeInsets.only(top: 27.5), // Half of button height to account for positioning
              decoration: BoxDecoration(
                color: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.all(30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10), // Space for close button
                  
                  // App icon or logo
                  Icon(
                    Icons.info_outline,
                    size: 60,
                    color: Colors.white,
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Title
                  Text(
                    AppLocalizations.of(context)?.translate('app_version') ?? 'App Version',
                    style: const TextStyle(
                      fontSize: 25,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Version number
                  Text(
                    currentVersion,
                    style: TextStyle(
                      fontSize: 32,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2.0,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 15),
                  
                  // Additional info
                  Text(
                    AppLocalizations.of(context)?.translate('version_info') ?? 
                    'Current version installed',
                    style: TextStyle(
                      fontSize: 18,
                      color: Colors.white.withOpacity(0.8),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            
            // Close button (X)
           /* Positioned(
              top: 0,
              right: 0,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    _resetInactivityTimer();
                    if (_isDisposed || !mounted) return;
                    Navigator.pop(context);
                    _focusInputField();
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
            ),*/
          ],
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
                  
                  // Warning Icon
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
                            _resetInactivityTimer();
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
                      _resetInactivityTimer();
                      Navigator.pop(context);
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
  /*log.log(AppLocalizations.of(context)?.translate('system_rebooting') ?? 'System rebooting...', 
         level: LogLevel.info);*/
  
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
  await rebootSystem();
  // Add your actual reboot implementation here
  // For example: await Process.run('reboot', []);
  
  if (mounted && !_isDisposed) {
    setState(() {
      _isRemovalDialogShowing = false;
    });
    _focusInputField();
  }
}
Future<void> rebootSystem() async {
    try {
      // Start the process
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/reboot'], // -S option to read password from stdin
        environment: Platform.environment,
      );

      // Provide the password to the process's stdin
      process.stdin.writeln('Asmsaf1657\$'); // Replace with the actual password
      await process.stdin.flush(); // Ensure the password is sent

      // Wait for the process to complete
      final exitCode = await process.exitCode;
      final stdout = await process.stdout.transform(utf8.decoder).join();
      final stderr = await process.stderr.transform(utf8.decoder).join();

      // Log the results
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
  // Add these state variables to your class (at the top of _InvoiceListState)
bool _isCalibrating = false;
String _calibrationStatus = '';
bool _initializationComplete = false;
Set<int> _calibratedWeights = {}; // Track which weights have been calibrated

// Add this map to store weight commands
final Map<int, Map<String, String>> _weightCommands = {
  1: {
    'setWeight': '05830003E873',
    'noLoad': '05A7000000AC',
    'calibrate': '05A1000000A6',
  },
  2: {
    'setWeight': '05830007d05F',
    'noLoad': '05A7000000AC',
    'calibrate': '05A1000000A6',
  },
  5: {
    'setWeight': '058300138823',
    'noLoad': '05A7000000AC',
    'calibrate': '05A1000000A6',
  },
  10: {
    'setWeight': '0583002710BF',
    'noLoad': '05A7000000AC',
    'calibrate': '05A1000000A6',
  },
  20: {
    'setWeight': '0583004E20F6',
    'noLoad': '05A7000000AC',
    'calibrate': '05A1000000A6',
  },
};

void _showLoadcellCalibrationDialog() {
  if (_isDisposed || !mounted) {
   //log.log(AppLocalizations.of(context)?.translate('calibration_dialog_not_shown') ?? 'Calibration dialog not shown: widget disposed', level: LogLevel.info);
    return;
  }

  // Reset calibration state
  _isCalibrating = false;
  _calibrationStatus = '';
  _initializationComplete = false;
  _calibratedWeights.clear(); // Clear calibrated weights

  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: ThemeManager.instance.getColor('dialog.removal.container.barrierColor').withOpacity(0.5),
    transitionDuration: const Duration(milliseconds: 500),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: FadeTransition(opacity: animation, child: child),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: WillPopScope(
          onWillPop: () async => false,
          child: StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              bool allWeightsCalibrated = _calibratedWeights.length == 5;
              
              return Container(
                constraints: BoxConstraints(maxWidth: 900, minWidth: 700),
                padding: const EdgeInsets.all(30),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: ThemeManager.instance.getColor('dialog.removal.container.boxShadow.color'),
                      blurRadius: 15,
                      spreadRadius: 3,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        Icon(
                          Icons.settings_backup_restore,
                          color: ThemeManager.instance.getColor('dialog.removal.mainTitle.icon.color'),
                          size: 50.0,
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)?.translate('loadcell_calibration') ?? 'Loadcell Calibration',
                            style: TextStyle(
                              fontSize: 45,
                              fontWeight: FontWeight.bold,
                              color: ThemeManager.instance.getColor('dialog.removal.mainTitle.color'),
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    
                    // Progress indicator
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: allWeightsCalibrated ? Colors.green.withOpacity(0.2) : Colors.amber.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: allWeightsCalibrated ? Colors.green.shade600 : Colors.amber.shade600,
                          width: 2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            allWeightsCalibrated ? Icons.check_circle : Icons.info_outline,
                            color: allWeightsCalibrated ? Colors.green.shade600 : Colors.amber.shade700,
                            size: 40,
                          ),
                          const SizedBox(width: 15),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  allWeightsCalibrated 
                                    ? (AppLocalizations.of(context)?.translate('all_weights_calibrated') ?? 'All Weights Calibrated!')
                                    : (AppLocalizations.of(context)?.translate('calibration_progress') ?? 'Calibration Progress'),
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: allWeightsCalibrated ? Colors.green.shade900 : Colors.amber.shade900,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${_calibratedWeights.length} of 5 weights calibrated',
                                  style: TextStyle(
                                    fontSize: 18,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Progress percentage
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                            decoration: BoxDecoration(
                              color: allWeightsCalibrated ? Colors.green.shade600 : Colors.amber.shade600,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${(_calibratedWeights.length / 5 * 100).toInt()}%',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                    
                    // Status indicator
                    if (_isCalibrating || _calibrationStatus.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(20),
                        margin: const EdgeInsets.only(bottom: 25),
                        decoration: BoxDecoration(
                          color: _initializationComplete ? Colors.green.withOpacity(0.2) : Colors.blue.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _initializationComplete ? Colors.green.shade600 : Colors.blue.shade600,
                            width: 2,
                          ),
                        ),
                        child: Row(
                          children: [
                            if (_isCalibrating)
                              Padding(
                                padding: const EdgeInsets.only(right: 20),
                                child: SizedBox(
                                  width: 35,
                                  height: 35,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      _initializationComplete ? Colors.green.shade600 : Colors.blue.shade600,
                                    ),
                                  ),
                                ),
                              ),
                            if (!_isCalibrating && _initializationComplete)
                              Padding(
                                padding: const EdgeInsets.only(right: 20),
                                child: Icon(Icons.check_circle, color: Colors.green.shade600, size: 40),
                              ),
                            Expanded(
                              child: Text(
                                _calibrationStatus,
                                style: TextStyle(
                                  fontSize: 22,
                                  color: _initializationComplete ? Colors.green.shade900 : Colors.blue.shade900,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    
                    // Calibration Steps
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            // Automatic initialization section
                            Container(
                              padding: const EdgeInsets.all(20),
                              margin: const EdgeInsets.only(bottom: 25),
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.blue.shade600, width: 2),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.autorenew, color: Colors.blue.shade600, size: 35),
                                      const SizedBox(width: 15),
                                      Text(
                                        AppLocalizations.of(context)?.translate('automatic_initialization') ?? 'Automatic Initialization',
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue.shade900,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 15),
                                  Text(
                                    AppLocalizations.of(context)?.translate('initialization_steps_info') ?? 'Click Start to run automatic initialization steps',
                                    style: TextStyle(fontSize: 18, color: Colors.grey.shade700, height: 1.4),
                                  ),
                                  const SizedBox(height: 20),
                                  _buildAutoStep('1. Set Range (50kg)', '058100C35099'),
                                  _buildAutoStep('2. Set Division Value', '058200000188'),
                                  const SizedBox(height: 20),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      icon: Icon(Icons.play_arrow, size: 30),
                                      label: Text(
                                        AppLocalizations.of(context)?.translate('start_initialization') ?? 'Start Initialization',
                                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.blue.shade600,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 20),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        elevation: 3,
                                      ),
                                      onPressed: _initializationComplete || _isCalibrating
                                          ? null
                                          : () async {
                                              await _runInitializationSteps(setDialogState);
                                            },
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Weight calibration section - ALL WEIGHTS
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Colors.green.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.green.shade600, width: 2),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.fitness_center, color: Colors.green.shade600, size: 35),
                                      const SizedBox(width: 15),
                                      Expanded(
                                        child: Text(
                                          AppLocalizations.of(context)?.translate('weight_calibration') ?? 'Weight Calibration (All Weights Required)',
                                          style: TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.green.shade900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 15),
                                  Text(
                                    AppLocalizations.of(context)?.translate('all_weights_info') ?? 'Start with EMPTY basket. System will wait for weight detection, then stabilize for 10s before calibration.',
                                    style: TextStyle(fontSize: 18, color: Colors.grey.shade700, height: 1.4),
                                  ),
                                  const SizedBox(height: 20),
                                  
                                  // 1kg
                                  _buildWeightCalibrationStep(dialogContext, setDialogState, 1),
                                  const SizedBox(height: 15),
                                  
                                  // 2kg
                                  _buildWeightCalibrationStep(dialogContext, setDialogState, 2),
                                  const SizedBox(height: 15),
                                  
                                  // 5kg
                                  _buildWeightCalibrationStep(dialogContext, setDialogState, 5),
                                  const SizedBox(height: 15),
                                  
                                  // 10kg
                                  _buildWeightCalibrationStep(dialogContext, setDialogState, 10),
                                  const SizedBox(height: 15),
                                  
                                  // 20kg
                                  _buildWeightCalibrationStep(dialogContext, setDialogState, 20),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    
                    // Action Buttons
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Warning if not all weights calibrated
                        if (!allWeightsCalibrated)
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.warning_amber, color: Colors.orange.shade700, size: 30),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('calibration_incomplete_warning') ?? 
                                      'Calibrate all weights for best accuracy',
                                    style: TextStyle(
                                      fontSize: 18,
                                      color: Colors.orange.shade700,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(width: 20),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: allWeightsCalibrated ? Colors.green.shade600 : Colors.grey.shade600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 18),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            elevation: 2,
                          ),
                          onPressed: () {
                            if (!allWeightsCalibrated) {
                              // Show confirmation dialog
                              showDialog(
                                context: dialogContext,
                                builder: (ctx) => AlertDialog(
                                  title: Text(
                                    AppLocalizations.of(context)?.translate('incomplete_calibration') ?? 'Incomplete Calibration',
                                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                                  ),
                                  content: Text(
                                    AppLocalizations.of(context)?.translate('incomplete_calibration_message') ?? 
                                      'You have only calibrated ${_calibratedWeights.length} of 5 weights. For maximum accuracy, it is recommended to calibrate all weights. Are you sure you want to close?',
                                    style: TextStyle(fontSize: 18),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: Text(
                                        AppLocalizations.of(context)?.translate('continue_calibrating') ?? 'Continue Calibrating',
                                        style: TextStyle(fontSize: 18),
                                      ),
                                    ),
                                    ElevatedButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        Navigator.pop(dialogContext);
                                        //_barcodeFocusNode.requestFocus();
                                        /*log.log(
                                          AppLocalizations.of(context)?.translate('calibration_closed_incomplete') ?? 
                                            'Calibration closed with ${_calibratedWeights.length}/5 weights calibrated',
                                          level: LogLevel.warning,
                                        );*/
                                      },
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange.shade600,
                                      ),
                                      child: Text(
                                        AppLocalizations.of(context)?.translate('close_anyway') ?? 'Close Anyway',
                                        style: TextStyle(fontSize: 18),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            } else {
                              Navigator.pop(dialogContext);
                              //_barcodeFocusNode.requestFocus();
                              /*log.log(
                                AppLocalizations.of(context)?.translate('calibration_completed') ?? 'Calibration completed successfully with all weights',
                                level: LogLevel.info,
                              );*/
                            }
                          },
                          child: Text(
                            allWeightsCalibrated 
                              ? (AppLocalizations.of(context)?.translate('complete') ?? 'Complete')
                              : (AppLocalizations.of(context)?.translate('close') ?? 'Close'),
                            style: TextStyle(
                              color: Colors.white, 
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
}

Widget _buildWeightCalibrationStep(BuildContext dialogContext, StateSetter setDialogState, int weight) {
  bool isCalibrated = _calibratedWeights.contains(weight);
  
  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: isCalibrated ? Colors.green.shade50 : Colors.white,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isCalibrated ? Colors.green.shade600 : Colors.grey.shade300,
        width: isCalibrated ? 2 : 1,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: isCalibrated ? Colors.green.shade600 : Colors.grey.shade400,
                borderRadius: BorderRadius.circular(50),
              ),
              child: Center(
                child: isCalibrated
                    ? Icon(Icons.check, color: Colors.white, size: 30)
                    : Icon(Icons.fitness_center, color: Colors.white, size: 28),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Calibrate with ${weight}kg Weight',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      if (isCalibrated) ...[
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.shade600,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Calibrated ✓',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Start with EMPTY basket. System will wait for weight, stabilize 10s, then calibrate.',
                    style: TextStyle(
                      fontSize: 18,
                      color: Colors.grey.shade600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 5),
                  // Show the process steps
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Step 1: Set Weight (EMPTY basket) → ${_weightCommands[weight]!['setWeight']}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                            fontFamily: 'monospace',
                          ),
                        ),
                        Text(
                          'Step 2: No Load (EMPTY basket) → ${_weightCommands[weight]!['noLoad']}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                            fontFamily: 'monospace',
                          ),
                        ),
                        Text(
                          'Step 3: 🔍 Waiting for ANY weight detection...',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.blue.shade700,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Step 4: ⏱️ Wait 10 seconds for stabilization...',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.orange.shade700,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Step 5: Calibrate → ${_weightCommands[weight]!['calibrate']}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: Icon(isCalibrated ? Icons.refresh : Icons.play_arrow, size: 28),
            label: Text(
              isCalibrated 
                ? (AppLocalizations.of(context)?.translate('recalibrate') ?? 'Re-Calibrate ${weight}kg')
                : (AppLocalizations.of(context)?.translate('calibrate') ?? 'Start Calibration (Basket Empty)'),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: isCalibrated ? Colors.blue.shade600 : Colors.green.shade600,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              elevation: 2,
            ),
            onPressed: _initializationComplete && !_isCalibrating
                ? () async {
                    await _sendWeightCalibrationCommand(weight, setDialogState);
                  }
                : null,
          ),
        ),
      ],
    ),
  );
}

Widget _buildAutoStep(String title, String command) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Icon(Icons.check_circle_outline, color: Colors.blue.shade700, size: 28),
        const SizedBox(width: 15),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 20,
              color: Colors.grey.shade800,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Text(
          command,
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade600,
            fontFamily: 'monospace',
          ),
        ),
      ],
    ),
  );
}

Future<void> _runInitializationSteps(StateSetter setDialogState) async {
  if (_isCalibrating) return;
  
  setDialogState(() {
    _isCalibrating = true;
    _calibrationStatus = 'Initializing scale... Step 1 of 2';
  });

  try {
    // Step 1: Set Range
    setDialogState(() {
      _calibrationStatus = 'Step 1/2: Setting range (50kg)...';
    });
    await _sendCalibrationCommand('058100138821', 'range', setDialogState);
    await Future.delayed(Duration(milliseconds: 800));

    // Step 2: Set Division Value
    setDialogState(() {
      _calibrationStatus = 'Step 2/2: Setting division value...';
    });
    await _sendCalibrationCommand('058200000188', 'division', setDialogState);
    await Future.delayed(Duration(milliseconds: 800));

    // Step 3: Zero the Scale - REMOVED

    setDialogState(() {
      _initializationComplete = true;
      _isCalibrating = false;
      _calibrationStatus = '✓ Initialization complete! Now calibrate with all weights (1kg, 2kg, 5kg, 10kg, 20kg).';
    });

    /*log.log(
      AppLocalizations.of(context)?.translate('initialization_complete') ?? 'Scale initialization completed successfully',
      level: LogLevel.info,
    );*/

  } catch (e) {
    setDialogState(() {
      _isCalibrating = false;
      _calibrationStatus = '✗ Initialization failed: ${e.toString()}';
    });
    
    /*log.log(
      AppLocalizations.of(context)?.translate('initialization_error') ?? 'Initialization error: $e',
      level: LogLevel.error,
    );*/
  }
}

// Add this function to check current weight from scale

Future<void> _sendWeightCalibrationCommand(int weight, StateSetter setDialogState) async {
  try {
    _resetInactivityTimer();
    
    // STEP 1: Set the calibration weight (BASKET EMPTY)
    setDialogState(() {
      _isCalibrating = true;
      _calibrationStatus = 'Step 1/5: Setting calibration weight to ${weight}kg (basket must be EMPTY)...';
    });
    
    await _sendCalibrationCommand(
      _weightCommands[weight]!['setWeight']!,
      'set_weight_$weight',
      setDialogState,
    );
    
    await Future.delayed(Duration(milliseconds: 800));
    
    // STEP 2: Send no-load command (BASKET STILL EMPTY)
    setDialogState(() {
      _calibrationStatus = 'Step 2/5: Sending no-load command (basket still EMPTY)...';
    });
    
    await _sendCalibrationCommand(
      _weightCommands[weight]!['noLoad']!,
      'noload_$weight',
      setDialogState,
    );
    
    await Future.delayed(Duration(milliseconds: 800));
    
    // STEP 3: Wait for ANY weight detection (not specific weight, just ANY weight > 0)
    setDialogState(() {
      _calibrationStatus = 'Step 3/5: 🔍 Waiting for weight to be placed... Please place ${weight}kg weight now!';
    });
    
    bool weightDetected = false;
    int maxAttempts = 120; // Wait up to 120 seconds
    int attempts = 0;
    double minWeightThreshold = 0.05; // Detect any weight > 50g
    
    while (!weightDetected && attempts < maxAttempts) {
      try {
        double currentWeight = await _getCurrentWeight();
        
        setDialogState(() {
          _calibrationStatus = 'Step 3/5: 🔍 Current weight: ${currentWeight.toStringAsFixed(2)}kg - Waiting for weight... (${maxAttempts - attempts}s remaining)';
        });
        
        // Check if ANY weight is detected (greater than threshold)
        if (currentWeight > minWeightThreshold) {
          weightDetected = true;
          setDialogState(() {
            _calibrationStatus = 'Step 3/5: ✓ Weight detected: ${currentWeight.toStringAsFixed(2)}kg!';
          });
          await Future.delayed(Duration(milliseconds: 500));
        } else {
          await Future.delayed(Duration(seconds: 1));
          attempts++;
        }
      } catch (e) {
       //log.log('Error reading weight: $e', level: LogLevel.warning);
        await Future.delayed(Duration(seconds: 1));
        attempts++;
      }
    }
    
    if (!weightDetected) {
      throw Exception('Weight not detected after ${maxAttempts} seconds. Please ensure weight is placed on the scale.');
    }
    
    // STEP 4: Wait 10 seconds for stabilization (AFTER any weight is detected)
    setDialogState(() {
      _calibrationStatus = 'Step 4/5: ⏱️ Weight detected! Waiting for stabilization...';
    });
    
    for (int i = 10; i > 0; i--) {
      double currentWeight = await _getCurrentWeight();
      setDialogState(() {
        _calibrationStatus = 'Step 4/5: ⏱️ Stabilizing... ${i}s remaining (Current: ${currentWeight.toStringAsFixed(2)}kg)';
      });
      await Future.delayed(Duration(seconds: 1));
    }
    
    // STEP 5: Send calibrate command (WITH WEIGHT IN BASKET, AFTER STABILIZATION)
    setDialogState(() {
      _calibrationStatus = 'Step 5/5: Calibrating with weight...';
    });
    
    await _sendCalibrationCommand(
      _weightCommands[weight]!['calibrate']!,
      'calibrate_$weight',
      setDialogState,
    );
    
    // Mark as calibrated
    setDialogState(() {
      _calibratedWeights.add(weight);
      _isCalibrating = false;
      _calibrationStatus = '✓ ${weight}kg calibration complete! Remove weight and proceed to next. (${_calibratedWeights.length}/5 weights done)';
    });
    
    if (mounted) {
      _showMessage('${weight}kg weight calibrated successfully! Remove weight. ${5 - _calibratedWeights.length} weights remaining.');
      
    }
    
    /*log.log(
      '${weight}kg weight calibrated successfully. Progress: ${_calibratedWeights.length}/5',
      level: LogLevel.info,
    );*/

  } catch (e) {
    setDialogState(() {
      _isCalibrating = false;
      _calibrationStatus = '✗ ${weight}kg calibration failed: ${e.toString()}';
    });
    
    if (mounted) {
      _showMessage( 'Failed to calibrate ${weight}kg: $e');
      
    }
    
   //log.log('Error calibrating ${weight}kg: $e', level: LogLevel.error);
  }
}

Future<void> _sendCalibrationCommand(String command, String stepKey, StateSetter setDialogState) async {
  try {
   _resetInactivityTimer();
    
    final response = await http.post(
      Uri.parse('http://localhost:8003/calibrate'),
      headers: {'Content-Type': 'application/json'},
      body: json.encode({
        'command': command,
        'step': stepKey,
      }),
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      /*log.log(
        AppLocalizations.of(context)?.translate('calibration_step_success') ?? 'Calibration step completed: $stepKey',
        level: LogLevel.info,
      );*/
    } else {
      throw Exception('Calibration failed: ${response.statusCode}');
    }
  } catch (e) {
    /*log.log(
      AppLocalizations.of(context)?.translate('calibration_error') ?? 'Error: $e',
      level: LogLevel.error,
    );*/
    rethrow;
  }
}
  /*Future<void> setBluetooth_Advertising_Data() async {
  try {
    
      // Run a Python script on the Raspberry Pi to start advertising
      final appDir = Directory.current.path;
      final pythonScript = File(path.join(appDir, 'drovver', 'py', 'python_scripts.py'));
      
      if (await pythonScript.exists()) {
        Process.run('python3', [pythonScript.path]);
      ////log.log('Started advertising for cart $cartId', level: LogLevel.info);
      }
      
    } catch (e) {
     //log.log('Error starting cart advertising: $e', level: LogLevel.error);
    }
  }*/
  
  bool _isScaleTared = false; // Track if scale is currently tared
  void _navigateToInvoiceList() async {
  bool isLoadingDialogShowing = false;
  try {
    // Quick check before proceeding
    bool hasConnection = await widget.connectivityService.quickCheck();
    if (!hasConnection) {
      _showNoConnectionMessage();
      return;
    }

    // Show confirmation dialog for placing personal items
    bool? shouldContinue = await _showPlaceItemsDialog();
    if (shouldContinue != true) {
      return;
    }

    _showLoadingDialog(
      AppLocalizations.of(context)?.translate('wait') ?? 'WAITING'
    );
    isLoadingDialogShowing = true;

    // Always tare when navigating to invoice
    await _tareLoadCell1();
    
    // Close loading dialog safely
    if (isLoadingDialogShowing && mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      isLoadingDialogShowing = false;
    }

    final currentLocale = Localizations.localeOf(context);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => InvoiceList(
          apiService: widget.apiService,
          resetInactivityTimer: _resetInactivityTimer,
          bluetoothService: _bluetoothService,
          currentlocal: currentLocale,
          taringWeight: taredWeight,
        ),
      ),
    );

    print('🔙 User returned from InvoiceList');
    
    // CRITICAL: Reset the scale when returning so we can detect the bag again
    if (_isScaleTared) {
      await _resetScaleWithUserPrompt();
    }
    
    await _reinitializeAfterNavigation();
  } catch (e) {
    _showErrorDialog('Failed to proceed: $e');
  } finally {
    if (isLoadingDialogShowing && mounted) {
      try {
        Navigator.of(context, rootNavigator: true).pop();
      } catch (_) {}
    }
  }
}

Future<bool?> _showPlaceItemsDialog() {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.5),
    builder: (BuildContext context) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
          padding: const EdgeInsets.all(40),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  Icons.shopping_bag_outlined,
                  color: Colors.white,
                  size: 60,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('before_you_continue') ?? 
                'Before You Continue',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('place_items_message') ?? 
                  'If you wish to use your own shopping bag or have any personal item, please place it in the cart now.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              
              const SizedBox(height: 40),
              
              // Buttons
              Row(
                children: [
                  // Cancel Button
                  /*Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(false),
                      child: Container(
                        height: 65,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          color: Colors.white.withOpacity(0.15),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.3),
                            width: 2,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),*/
                  
                  //const SizedBox(width: 20),
                  
                  // Continue Button
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(true),
                      child: Container(
                        height: 65,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: LinearGradient(
                            colors: [
                              
                              Colors.grey.shade400,
                              Colors.grey.shade600,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.green.withOpacity(0.4),
                              blurRadius: 15,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('continue') ?? 'Continue',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(
                                Icons.arrow_forward,
                                color: Colors.white,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
Future<void> _reinitializeAfterNavigation() async {
  if (!mounted || _isDisposed) return;
  
  print('♻️ Reinitializing main screen after navigation...');
  
  // Wait for animations to complete
  await Future.delayed(Duration(milliseconds: 300));
  
  if (!mounted) return;
  
  setState(() {
    // Reset all dialog/processing states
    _isProcessingScan = false;
    _isRemovalDialogShowing = false;
    _isCalibrating = false;
    _calibrationStatus = '';
    _initializationComplete = false;
    
    // Clear any pending input
    _inputController.clear();
    _lastInput = '';
  });
  
  // Refocus the input field
  _focusInputField();
  print('✅ Main screen reinitialized and ready for input');
}
void _showLoadingDialog(String message) {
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
              
              const SizedBox(height: 30),
              
              // Loading message
              Text(
                message,
                style: const TextStyle(
                  fontSize: 25,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 15),
              
              // Additional wait message
              Text(
                AppLocalizations.of(context)?.translate('please_wait') ?? 'Please wait...',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.white.withOpacity(0.8),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    },
  );
}

void _showErrorDialog(String message) {
  showDialog(
    context: context,
    barrierColor: Colors.black54,
    builder: (BuildContext context) {
      return Dialog(
        backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 500,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title with error icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Colors.white,
                    size: 32,
                  ),
                  SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('error_title') ?? 'Error',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 30),
              
              // Error message
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 18,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // OK button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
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

  void _startShoppingAsGuest() async {
  _resetInactivityTimer();
  
  // Quick check before proceeding
  bool hasConnection = await widget.connectivityService.quickCheck();
  if (!hasConnection) {
    _playAudio('error_audio');
    _showMessage(
      AppLocalizations.of(context)?.translate('no_internet_connection') ?? 
      'No internet connection. Please check your network and try again.',
      isError: true,
    );
    return;
  }
  
  customerInfo = null;
  _navigateToInvoiceList();
}
  Widget _buildLeftPanel() {
  return GestureDetector(
    onTap: () {
      _focusInputField();
      _resetInactivityTimer();
    },
    child: Container(
      width: MediaQuery.of(context).size.width * 0.65,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
            ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        children: [
          // Store Logo Header
          const SizedBox(height: 50),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            child: Center(
              child: _storeLogoPath.isNotEmpty
                  ? Image.file(
                      File(_storeLogoPath),
                      height: 320,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        return Text(
                          'Store Logo',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2.0,
                          ),
                        );
                      },
                    )
                  : Text(
                      '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 2.0,
                      ),
                      textAlign: TextAlign.center,
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'A Smarter Shopping Experience',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 48,
              fontWeight: FontWeight.bold,
              letterSpacing: 2.0,
              shadows: [
                Shadow(
                  offset: Offset(2, 2),
                  blurRadius: 4,
                  color: Color.fromARGB(255, 255, 254, 254),
                ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
          
          const Spacer(),
          
          // Help Section
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: FractionallySizedBox(
              widthFactor: 0.8,
              child: _buildLargeHelpButton(
                icon: Icons.play_circle_outline,
                label: AppLocalizations.of(context)?.translate('help_tutorial_message') ?? 
                'Touch here if you would like to watch a short tutorial of how to use the cart!',
                onPressed: () => {_resetInactivityTimer(), _focusInputField()}
              ),
            ),
          ),

          const SizedBox(height: 30),
          
          // Bottom Row: Icon buttons on left, Terms on right - ALL IN ONE ROW
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: FractionallySizedBox(
              widthFactor: 0.8,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Left side - Icon buttons in a row (near together)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildIconButton(
                        icon: Icons.language,
                        onPressed: () => {_showLanguageMenu(context), _focusInputField()},
                      ),
                      const SizedBox(width: 15),
                      _buildIconButton(
                        icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                        onPressed: () => {_showVolumeSlider(context), _focusInputField()},
                      ),
                    ],
                  ),
                  
                  // Right side - Terms and Conditions
                  GestureDetector(
                    onTap: () {
                      _showVersionDialog();
                      _resetInactivityTimer();
                    },
                    child: Text(
                      AppLocalizations.of(context)?.translate('terms_and_conditions') ?? 'Terms and Conditions',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 20,
                        decoration: TextDecoration.underline,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          
          const SizedBox(height: 40),
        ],
      ),
    ),
  );
}



// New Icon-only Button - larger icon without label
Widget _buildIconButton({
  required IconData icon,
  required VoidCallback onPressed,
}) {
  return GestureDetector(
    onTap: onPressed,
    child: Container(
      height: 60,
      width: 60,
      /*decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: LinearGradient(
          colors: [
            Colors.white.withOpacity(0.25),
            Colors.white.withOpacity(0.1),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 10,
            offset: const Offset(3, 3),
          ),
        ],
        border: Border.all(
          color: Colors.white.withOpacity(0.2),
          width: 1,
        ),
      ),*/
      child: Center(
        child: Icon(
          icon,
          color: Colors.white,
          size: 70,
        ),
      ),
    ),
  );
}
// Large Help Button
// Large Help Button with icon left, centered wrapping text
Widget _buildLargeHelpButton({
  required IconData icon,
  required String label,
  required VoidCallback onPressed,
}) {
  return GestureDetector(
    onTap: onPressed,
    child: Container(
      height: 200,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        gradient: LinearGradient(
          colors: [
            Colors.white.withOpacity(0.35),
            Colors.white.withOpacity(0.15),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(5, 5),
          ),
          BoxShadow(
            color: Colors.white.withOpacity(0.1),
            blurRadius: 15,
            offset: const Offset(-5, -5),
          ),
        ],
        border: Border.all(
          color: Colors.white.withOpacity(0.3),
          width: 2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 20),
        child: Row(
          children: [
            Icon(
              icon,
              color: Colors.white,
              size: 70,
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
                softWrap: true,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}


    Widget _buildStaticButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return GestureDetector(
      onTap: () {
       
        // Volume control is local, so no connectivity check needed
        onPressed();
      },
      child: Container(
        height: 300, // Increased from 200
        width: double.infinity, // Ensure full width
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            colors: [
              Colors.white.withOpacity(0.3),
              Colors.white.withOpacity(0.1),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 15,
              offset: const Offset(5, 5),
            ),
            BoxShadow(
              color: Colors.white.withOpacity(0.1),
              blurRadius: 15,
              offset: const Offset(-5, -5),
            ),
          ],
          border: Border.all(
            color: Colors.white.withOpacity(0.2),
            width: 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: Colors.white,
              size: 150, // Increased from 64
            ),
            const SizedBox(height: 10), // Increased spacing
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28, // Increased from 24
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightPanel() {
  return GestureDetector(
    onTap: () {
      _focusInputField();
      _resetInactivityTimer();
    },
    child: Container(
      width: MediaQuery.of(context).size.width * 0.35,
      color: const Color.fromARGB(255, 188, 218, 252),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Header Text - Styled like Help Button
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.15),
                    Colors.white.withOpacity(0.05),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(5, 5),
                  ),
                  BoxShadow(
                    color: Colors.white.withOpacity(0.1),
                    blurRadius: 15,
                    offset: const Offset(-5, -5),
                  ),
                ],
                border: Border.all(
                  color: Colors.white.withOpacity(0.3),
                  width: 2,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 25),
                child: Row(
                  children: [
                    Icon(
                      Icons.qr_code_scanner,
                      color: Colors.white,
                      size: 70,
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)?.translate('scan_loyalty_or_enter_phone') ?? 
                        'PLEASE SCAN YOUR LOYALTY CODE OR ENTER YOUR PHONE NUMBER',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 20),
            
            // Input Display Area
            Container(
              width: double.infinity,
              height: 100,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300, width: 2),
                borderRadius: BorderRadius.circular(12),
                color: Colors.white,
              ),
              child: Center(
                child: TextField(
                  controller: _inputController,
                  focusNode: _inputFocusNode,
                  showCursor: false,
                  enableInteractiveSelection: false,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                    letterSpacing: 2.0,
                  ),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    hintText: AppLocalizations.of(context)?.translate('enter_phone_or_loyalty') ?? 
                             'Enter phone number or scan loyalty code',
                    hintStyle: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 22,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                  keyboardType: TextInputType.none,
                  onSubmitted: _onInputSubmitted,
                  onChanged: (value) {
                    _resetInactivityTimer();
                    
                    final digitsOnly = value.replaceAll(RegExp(r'[^0-9]'), '');
                    
                    if (digitsOnly.length <= 10) {
                      final formatted = _formatPhoneNumber(value);
                      if (formatted != value) {
                        int newCursorPosition = formatted.length;
                        
                        final currentPosition = _inputController.selection.baseOffset;
                        if (currentPosition < value.length) {
                          final digitsBeforeCursor = value.substring(0, currentPosition)
                              .replaceAll(RegExp(r'[^0-9]'), '').length;
                          
                          int formattedPosition = 0;
                          int digitCount = 0;
                          for (int i = 0; i < formatted.length && digitCount < digitsBeforeCursor; i++) {
                            if (RegExp(r'[0-9]').hasMatch(formatted[i])) {
                              digitCount++;
                            }
                            formattedPosition = i + 1;
                          }
                          newCursorPosition = formattedPosition;
                        }
                        
                        _inputController.value = TextEditingValue(
                          text: formatted,
                          selection: TextSelection.collapsed(
                            offset: math.min(newCursorPosition, formatted.length),
                          ),
                        );
                      }
                    } else {
                      if (digitsOnly != value) {
                        _inputController.value = TextEditingValue(
                          text: digitsOnly,
                          selection: TextSelection.collapsed(
                            offset: math.min(_inputController.selection.baseOffset, digitsOnly.length),
                          ),
                        );
                      }
                    }
                    
                    if (value.length > 15) {
                      if (_debounceTimer?.isActive ?? false) {
                        _debounceTimer!.cancel();
                      }
                      _debounceTimer = Timer(const Duration(milliseconds: 500), () {
                        if (value != _lastInput && value.isNotEmpty) {
                          _onInputSubmitted(value);
                        }
                      });
                    }
                  },
                  onTap: () {
                    _resetInactivityTimer();
                  },
                ),
              ),
            ),
            
            const SizedBox(height: 30),
            
            // Custom Numeric Keyboard
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Container(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: CustomNumericKeyboard(
                        controller: _inputController,
                        onSubmit: () {
                          _onInputSubmitted(_inputController.text);
                        },
                        onFocusRequest: _focusInputField,
                        formatPhoneNumber: _formatPhoneNumber,
                      ),
                    ),
                  );
                },
              ),
            ),
            
            const SizedBox(height: 10),
            
            // Login with Phone Button (NEW)
            SizedBox(
              width: double.infinity,
              height: 80,
              child: ElevatedButton(
                onPressed: _inputController.text.trim().isNotEmpty 
                    ? () => _loginWithPhone(_inputController.text)
                    : null, // Disabled when input is empty
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade600,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade400,
                  disabledForegroundColor: Colors.white70,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  elevation: 5,
                  shadowColor: Colors.green.withOpacity(0.3),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.login, size: 36),
                    const SizedBox(width: 12),
                    Text(
                      AppLocalizations.of(context)?.translate('login_with_phone') ?? 
                      'LOGIN WITH PHONE NUMBER',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 10),
            
            // OR Divider
            Row(
              children: [
                Expanded(child: Divider(color: Colors.grey.shade500, thickness: 1)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: Text(
                    AppLocalizations.of(context)?.translate('or') ?? 'OR',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: Colors.grey.shade500, thickness: 1)),
              ],
            ),
            
            const SizedBox(height: 10),
            
            // Guest Shopping Button
            SizedBox(
              width: double.infinity,
              height: 80,
              child: ElevatedButton(
                onPressed: _startShoppingAsGuest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade600,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  elevation: 5,
                  shadowColor: Colors.blue.withOpacity(0.3),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.shopping_cart_outlined, size: 36),
                    const SizedBox(width: 12),
                    Text(
                      AppLocalizations.of(context)?.translate('start_shopping_as_guest') ?? 
                      'START SHOPPING AS GUEST',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 10),
          ],
        ),
      ),
    ),
  );
}

// Add this method for login functionality
void _loginWithPhone(String input) {
  _resetInactivityTimer();
  
  /*final digitsOnly = input.replaceAll(RegExp(r'[^0-9]'), '');
  
  // Validate phone number (10 digits)
  if (digitsOnly.length != 10) {
    _showMessage(
          AppLocalizations.of(context)?.translate('invalid_phone_number') ?? 
          'Please enter a valid 10-digit phone number',
        
          isError: false,
        );
   
    return;
  }*/
  
  // Call your login API or handle login logic
  _onInputSubmitted(input);
}
  // Keep all existing methods for server management, audio, etc.
  Future<bool> _isServerRunning() async {
    try {
      final response = await http.get(Uri.parse('http://localhost:5000/ads'));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  Future<void> _startFlaskServer() async {
    try {
      if (await _isServerRunning()) {
        print('Server already running');
        setState(() => _isServerReady = true);
        return;
      }
      _serverProcess = await Process.start(
        'python3',
        ['/home/asmsaf/drovver/py/server.py'],
        workingDirectory: '/home/asmsaf/drovver/py',
      );
      _serverProcess!.stdout.transform(utf8.decoder).listen((data) {
        print('Server output: $data');
        if (data.contains('Running on')) {
          _checkServerAvailability();
        }
      });
      _serverProcess!.stderr.transform(utf8.decoder).listen((data) {
        print('Server error: $data');
      });
      await Future.delayed(const Duration(seconds: 2));
      await _checkServerAvailability();
    } catch (e) {
      print('Error starting Flask server: $e');
      setState(() => _isServerReady = false);
    }
  }

  Future<void> _checkServerAvailability() async {
    try {
      final response = await http.get(Uri.parse('http://localhost:5000/ads'));
      setState(() => _isServerReady = response.statusCode == 200);
      print('Server is ${_isServerReady ? "ready" : "not ready"}');
    } catch (e) {
      setState(() => _isServerReady = false);
      print('Server availability check failed: $e');
    }
  }

  Future<void> _stopFlaskServer() async {
    try {
      if (_serverProcess != null) {
        _serverProcess!.kill();
        await _serverProcess!.exitCode;
        _serverProcess = null;
        setState(() => _isServerReady = false);
       //log.log('Flask server stopped', level: LogLevel.info);
      }
    } catch (e) {
     //log.log('Error stopping Flask server: $e', level: LogLevel.error);
    }
  }

  void _handleNetworkAvailable() {
    // Add connectivity check for network handling
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }
    _syncDataWithServer();
  }

  Future<void> _syncDataWithServer() async {
    // Add connectivity check for data sync
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    try {
      await widget.apiService.syncCartInfo(globals.cartSerialNumber!);
      await widget.versionManager.checkAndHandleUpdates(
        globals.cartSerialNumber!,
        context,
      );
      _showMessage(
          AppLocalizations.of(context)?.translate('connected_to_server_data_synced_successfully') ?? 'Connected to server. Data synced successfully.',
          isError: true,
        );
     
    } catch (e) {
     //log.log('Error syncing data when network became available: $e', level: LogLevel.info);
    }
  }

  Future<void> _setVolume(double volume) async {
    try {
      final volumePercentage = volume.round().toString();
      await Process.run(
        'amixer',
        ['-D', 'pulse', 'sset', 'Master', '$volumePercentage%'],
        runInShell: true,
      );
      setState(() {
        _currentVolume = volume;
        _isMuted = volume == 0.0;
        if (volume > 0.0) _lastNonZeroVolume = volume;
      });
    } catch (e) {
      print('Error setting volume: $e');
    }
  }

  Future<void> _toggleMute() async {
    try {
      if (_isMuted) {
        await _setVolume(_lastNonZeroVolume);
      } else {
        await _setVolume(0.0);
      }
    } catch (e) {
      print('Error toggling mute: $e');
    }
  }

  bool _isPlayingAudio = false;

  Future<void> _playAudio(String audioKey) async {
    if (_isPlayingAudio) return;
    
    String? fullPath;
    try {
      _isPlayingAudio = true;
      
      final audioFileName = AppLocalizations.of(context)?.translate(audioKey) ?? '';
      if (audioFileName.isEmpty) return;

      final appDir = Directory.current.path;
      final audioDir = Directory('$appDir/drovver');
      if (!await audioDir.exists()) {
        await audioDir.create(recursive: true);
      }

      fullPath = '${audioDir.path}/$audioFileName';
      if (!await File(fullPath).exists()) {
             //log.log('Audio file not found: $fullPath', level: LogLevel.error);
        return;
      }

      await _audioPlayer.stop();
      await Future.delayed(const Duration(milliseconds: 50));
      
      await _audioPlayer.setPlayerMode(PlayerMode.mediaPlayer);
      await _audioPlayer.setSource(DeviceFileSource(fullPath));
      await Future.delayed(const Duration(milliseconds: 1000));
      
      Duration? duration;
      try {
        duration = await _audioPlayer.getDuration();
       //log.log('Audio duration: $duration', level: LogLevel.debug);
      } catch (e) {
       //log.log('Could not get duration: $e', level: LogLevel.debug);
        duration = const Duration(seconds: 3);
      }
      
      await _audioPlayer.resume();
     //log.log('Audio started, waiting for completion', level: LogLevel.info);
      
      if (duration != null) {
        await Future.delayed(duration + const Duration(milliseconds: 500));
      } else {
        await Future.delayed(const Duration(seconds: 3));
      }
      
     //log.log('Audio should be completed now', level: LogLevel.info);
      
    } catch (e) {
     //log.log('Audio error: $e', level: LogLevel.error);
    } finally {
      _isPlayingAudio = false;
    }
  }

  // Enhanced Volume Slider - Center Screen with Black Background (Remove close button)
  void _showVolumeSlider(BuildContext context) {
    _resetInactivityTimer();
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (BuildContext context) {
        return Dialog(
          backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            width: 550,
            height: 325, // Reduced height since no close button
            padding: const EdgeInsets.all(30),
            child: StatefulBuilder(
              builder: (BuildContext context, void Function(void Function()) setState) {
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      AppLocalizations.of(context)?.translate('volume_control') ?? 'Volume Control',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 30),
                    GestureDetector(
                      onTap: () {
                        _toggleMute();
                        setState(() {});
                        if (mounted) this.setState(() {});
                      },
                      child: Icon(
                        _isMuted ? Icons.volume_off : Icons.volume_up,
                        color: Colors.white,
                        size: 60,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Slider(
                      value: _currentVolume,
                      min: 0.0,
                      max: 100.0,
                      divisions: 100,
                      label: '${_currentVolume.round()}%',
                      activeColor: Colors.white,
                      inactiveColor: Colors.grey.shade600,
                      thumbColor: Colors.white,
                      onChanged: (value) {
                        setState(() {
                          _currentVolume = value;
                          _isMuted = value == 0.0;
                        });
                        _setVolume(value);
                        if (mounted) this.setState(() {});
                      },
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${_currentVolume.round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    // Removed close button
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  // Add this helper method to get native language names
  String _getNativeLanguageName(String countryCode) {
    switch (countryCode.toLowerCase()) {
      case 'es':
        return 'Español';
      case 'en':
        return 'English';
      case 'fr':
        return 'Français';
      case 'de':
        return 'Deutsch';
      case 'it':
        return 'Italiano';
      case 'pt':
        return 'Português';
      case 'ru':
        return 'Русский';
      case 'zh':
        return '中文';
      case 'ja':
        return '日本語';
      case 'ko':
        return '한국어';
      case 'ar':
        return 'العربية';
      default:
        return countryCode.toUpperCase();
    }
  }

  // Enhanced Language Menu - Center Screen with Black Background (Reduced height)
  void _showLanguageMenu(BuildContext context) async {
    // Add connectivity check for language menu
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    _resetInactivityTimer();
    try {
      final db = await dbHelper.database;
      final languages = await db.query('tblLanguage');
      
      showDialog(
        context: context,
        barrierColor: Colors.black54,
        builder: (BuildContext context) {
          return Dialog(
            backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Container(
              width: 500,
              height: 320, // Reduced from 400 to 320
              padding: const EdgeInsets.all(30),
              child: Column(
                children: [
                  Text(
                    AppLocalizations.of(context)?.translate('select_language') ?? 'Select Language',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20), // Reduced from 30 to 20
                  Expanded(
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: languages.length,
                      itemBuilder: (context, index) {
                        final lang = languages[index];
                        final countryCode = lang['countryCodeDomain'] as String;
                        final description = lang['description'] as String;
                        
                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 6), // Reduced from 8 to 6
                          child: ListTile(
                            onTap: () {
                              // Add connectivity check for language change
                              if (!widget.connectivityService.ensureConnectivity()) {
                                return; // Block operation if no internet
                              }
                              _changeLanguage(Locale(countryCode, ''));
                              Navigator.pop(context);
                            },
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: CountryFlag.fromCountryCode(
                                getCountryCode(countryCode).toUpperCase(),
                                height: 25, // Reduced from 30 to 25
                                width: 40, // Reduced from 45 to 40
                              ),
                            ),
                            title: Text(
                              // Show native language name instead of translated
                              _getNativeLanguageName(countryCode),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20, // Reduced from 18 to 16
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            tileColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), // Reduced padding
                          ),
                        );
                      },
                    ),
                  ),
                  // Removed close button
                ],
              ),
            ),
          );
        },
      );
    } catch (e) {
     //log.log('Error showing language menu: $e', level: LogLevel.error);
    }
  }

  @override
  void dispose() {

     widget.connectivityService.removeConnectionRestoredListener(_onConnectionRestored);
    _debounceTimer?.cancel();
    _inputController.dispose();
    _inputFocusNode.dispose();
    _isDisposed = true;
    _audioPlayer.dispose();
    _timer.cancel();
    _rotationController.dispose();
    _inactivityTimer?.cancel();
    _networkMonitor.stopMonitoring();
    _bluetoothService.stopCartTracking();
    _stopFlaskServer();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resetInactivityTimer();
  }

  void updateTime() {
    if (!mounted) return;
    setState(() {
      currentTime = DateTime.now().toString().split(' ')[1].substring(0, 8);
    });
  }

  Future<void> _fetchBatteryLevel() async {
    try {
      final file = File('/sys/class/power_supply/BAT0/capacity');
      if (await file.exists()) {
        final content = await file.readAsString();
        final percentage = int.tryParse(content.trim());
        if (mounted) setState(() => batteryPercentage = percentage ?? 100);
      } else {
        print("Battery capacity file not found.");
      }
    } catch (e) {
      print("Error fetching battery level: $e");
    }
  }

  void _resetInactivityTimer() {
    if (!mounted) {
     //log.log('MainAppScreen is not mounted, cannot reset timer', level: LogLevel.info);
      return;
    }
   //log.log('Inactivity timer reset at ${DateTime.now()} from ${widget.runtimeType}', level: LogLevel.info);
    _inactivityTimer?.cancel();
    setState(() => _debugTimerActive = true);
    _startInactivityTimer();
  }

  void _startInactivityTimer() async {
    // Add connectivity check for getting timer delay from server
    int timeDelayAds = 5; // Default value
    
    if (widget.connectivityService.isConnected) {
      try {
        int? timeDelay = await widget.apiService.getStoretimeDelayAds(globals.cartSerialNumber!);
        timeDelayAds = timeDelay ?? 5;
      } catch (e) {
       //log.log('Error getting timer delay, using default: $e', level: LogLevel.warning);
      }
    }
    
    _inactivityTimer = Timer(Duration(minutes: timeDelayAds), () {
      if (mounted) {
        print("Inactivity detected, showing ad at ${DateTime.now()}");
        setState(() => _debugTimerActive = false);
        _fetchAndDisplayMedia();
      }
    });
  }

  Future<void> _fetchAndDisplayMedia() async {
    // Add connectivity check for fetching media
    if (!widget.connectivityService.ensureConnectivity()) {
      // If no internet, just reset timer and don't show ads
      _resetInactivityTimer();
      return;
    }

    if (!_isServerReady) {
      //await _startFlaskServer();
      int attempts = 0;
      while (!_isServerReady && attempts < 5) {
        await Future.delayed(const Duration(seconds: 1));
        await _checkServerAvailability();
        attempts++;
      }
      if (!_isServerReady) {
        print('Server failed to start in time');
        _resetInactivityTimer();
        return;
      }
    }
    final url = Uri.parse('http://localhost:5000/ads');
    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final imageUrl = data['image_url'];
        if (mounted) {
          await Navigator.of(context).push(
            PageRouteBuilder(
              pageBuilder: (context, animation, secondaryAnimation) => FullScreenMedia(imageUrl: imageUrl),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                if (animation.status == AnimationStatus.forward) {
                  const begin = Offset(-1.0, 0.0);
                  const end = Offset.zero;
                  const curve = Curves.easeInOut;
                  final tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
                  final offsetAnimation = animation.drive(tween);
                  return SlideTransition(position: offsetAnimation, child: child);
                }
                return child;
              },
              transitionDuration: const Duration(milliseconds: 3000),
              reverseTransitionDuration: const Duration(milliseconds: 0),
            ),
          );
          _resetInactivityTimer();
        }
      } else {
        print('Failed to fetch ad: HTTP ${response.statusCode}');
        _resetInactivityTimer();
      }
    } catch (e) {
      print('Error fetching ad: $e');
      _resetInactivityTimer();
    }
  }

  Future<List<Locale>> _fetchSupportedLocales() async {
    try {
      final db = await dbHelper.database;
      final languages = await db.query('tblLanguage');
      final locales = languages.map((lang) => Locale(lang['countryCodeDomain'] as String, '')).toList();
      return locales.isNotEmpty ? locales : [const Locale('es', '')];
    } catch (e) {
     //log.log('Error fetching supported locales: $e', level: LogLevel.error);
      return [const Locale('es', '')];
    }
  }

  void _changeLanguage(Locale locale) async {
    // Add connectivity check for language change
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    if (!mounted) return;
    setState(() => _currentLocale = locale);
    try {
      final appState = context.findAncestorStateOfType<_MyAppState>();
      if (appState != null) {
        appState.setLocale(locale);
      } else {
       //log.log("Could not find MyApp state to update locale", level: LogLevel.warning);
        final supportedLocales = await _fetchSupportedLocales();
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (context) => MaterialApp(
                supportedLocales: supportedLocales,
                localizationsDelegates: [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                locale: locale,
                home: MainAppScreen(
                  apiService: widget.apiService, 
                  versionManager: widget.versionManager,
                  connectivityService: widget.connectivityService,
                ),
              ),
            ),
            (route) => false,
          );
        }
      }
    } catch (e) {
     //log.log('Error changing language: $e', level: LogLevel.error);
    }
  }

  String getCountryCode(String code) {
    switch (code.toLowerCase()) {
      case 'en':
        return 'US';
      default:
        return code;
    }
  }

    @override
  Widget build(BuildContext context) {
  // Always update context so connectivity service has the latest one
  widget.connectivityService.updateContext(context);

  return Listener(
    onPointerDown: (_) => _resetInactivityTimer(),
    onPointerMove: (_) => _resetInactivityTimer(),
    child: Scaffold(
      appBar: null,
      body: Stack(
        children: [
          Row(
            children: [
              // Left Panel (65% width)
              _buildLeftPanel(),
              
              // Right Panel (35% width)
              _buildRightPanel(),
            ],
          ),
          
          // Add connectivity status indicator at the top
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _buildConnectivityIndicator(),
          ),
          
        ],
      ),
    ),
  );
}
  // Add connectivity indicator widget
  Widget _buildConnectivityIndicator() {
    return StreamBuilder<bool>(
      stream: Stream.periodic(Duration(seconds: 5), (_) => widget.connectivityService.isConnected),
      builder: (context, snapshot) {
        final isConnected = snapshot.data ?? true;
        
        if (!isConnected) {
          return Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Colors.red,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.wifi_off, color: Colors.white, size: 16),
                SizedBox(width: 8),
                Text(
                  'No Internet Connection - Cart Blocked',
                  style: TextStyle(
                    color: Colors.white, 
                    fontSize: 14, 
                    fontWeight: FontWeight.bold
                  ),
                ),
              ],
            ),
          );
        }
        
        return SizedBox.shrink();
      },
    );
  }
}

// Enhanced Custom Numeric Keyboard Widget with Phone Number Formatting
class CustomNumericKeyboard extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onSubmit;
  final VoidCallback? onFocusRequest;
  final String Function(String)? formatPhoneNumber;

  const CustomNumericKeyboard({
    super.key,
    required this.controller,
    this.onSubmit,
    this.onFocusRequest,
    this.formatPhoneNumber,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.60,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        // Numbers 1-9 - ✅ NO CONNECTIVITY CHECKS!
        for (int i = 1; i <= 9; i++)
          _buildKeyButton(
            context,
            i.toString(),
            () {
              // ✅ REMOVED connectivity check - this is local input!
              _onNumberPressed(i.toString());
              onFocusRequest?.call();
            },
          ),
        
        // Backspace button
        _buildKeyButton(
          context,
          '⌫',
          () {
            // ✅ No connectivity check - local operation
            _onBackspacePressed();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.grey.shade300,
          textColor: Colors.black87,
        ),
        
        // Zero - ✅ NO CONNECTIVITY CHECK!
        _buildKeyButton(
          context,
          '0',
          () {
            // ✅ REMOVED connectivity check - this is local input!
            _onNumberPressed('0');
            onFocusRequest?.call();
          },
        ),
        
        // Submit/Enter button
        _buildKeyButton(
          context,
          '↵',
          () {
            // ✅ No connectivity check here - onSubmit will handle it
            onSubmit?.call();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.blue.shade600,
          textColor: const Color.fromARGB(255, 255, 255, 255),
          fontSize: 60,
        ),
      ],
    );
  }

  void _onNumberPressed(String number) {
    // ✅ This is LOCAL input - no server needed!
    final currentText = controller.text;
    final newText = currentText + number;
    
    // Apply phone number formatting if function is provided
    if (formatPhoneNumber != null) {
      final formatted = formatPhoneNumber!(newText);
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    } else {
      controller.text = newText;
    }
  }

  void _onBackspacePressed() {
    if (controller.text.isNotEmpty) {
      final currentText = controller.text;
      final newText = currentText.substring(0, currentText.length - 1);
      
      // Apply phone number formatting if function is provided
      if (formatPhoneNumber != null) {
        final formatted = formatPhoneNumber!(newText);
        controller.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      } else {
        controller.text = newText;
      }
    }
  }

  Widget _buildKeyButton(
    BuildContext context,
    String text,
    VoidCallback onPressed, {
    Color? backgroundColor,
    Color? textColor,
    double? fontSize,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          // ✅ JUST CALL THE ACTION - NO BLOCKING!
          print('🔢 Key pressed: $text'); // Debug log
          onPressed();
        },
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.blue.withOpacity(0.2),
        highlightColor: Colors.blue.withOpacity(0.05),
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor ?? Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.2),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontSize: fontSize ?? 42,
                fontWeight: FontWeight.w600,
                color: textColor ?? Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// MyApp State class for locale management
class _MyAppState extends State<StatefulWidget> {
  void setLocale(Locale locale) {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Container();
  }
}