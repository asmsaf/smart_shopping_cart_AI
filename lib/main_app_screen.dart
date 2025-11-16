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
  bool _isDisposed = false;
  double _lastNonZeroVolume = 50.0;
  final FocusNode _inputFocusNode = FocusNode();
  final TextEditingController _inputController = TextEditingController();
  Timer? _debounceTimer;
  bool _isProcessingScan = false;
  String _lastInput = '';
  String _storeLogoPath = '';
  bool _isTaring = false;
  int _tareAttempt = 0;
  double _taringWeight=0.0;
  bool _isRemovalDialogShowing = false; // ADD THIS LINE

  @override
  void initState() {
    super.initState();
    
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

Future<void> tare_process() async {
    final appDir = Directory.current.path;
      final pythonScript3 = File(path.join(appDir, 'drovver', 'py', 'python_scripts_taring.py'));
      
      if (await pythonScript3.exists()) {
        Process.run('python3', [pythonScript3.path]);
      // log.log('Started advertising for cart $cartId', level: LogLevel.info);
      }    

}
 Future<void>  _zeroLoadCell() async {
      try {
        final response = await http.post(Uri.parse('http://localhost:8003/zero'));
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          setState(() {
            //_taringWeight = data['weight'];
            
          });
          
          // Be honest about uncertainty
          log.log('Tare command sent - weight may still be settling', level: LogLevel.info);
        
        }
      } catch (e) {
        log.log('Error taring load cell: $e', level: LogLevel.error);
      }
    }

  Future<void> _tareLoadCell() async {
  const int maxRetries = 25;
  const Duration baseDelay = Duration(milliseconds: 500);
  
  setState(() {
    _isTaring = true;
    _tareAttempt = 0;
  });
  
  try {
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      setState(() {
        _tareAttempt = attempt;
      });
      
      try {
        log.log('Tare attempt $attempt/$maxRetries', level: LogLevel.info);
        
        final response = await http.post(
          Uri.parse('http://localhost:8003/tare'),
          headers: {'Content-Type': 'application/json'},
        ).timeout(Duration(seconds: 10)); // Add timeout
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          if (data['status'] == 'success') {
            setState(() {
              _isTaring = false;
              print(data['tared_weight']);
              _taringWeight=data['tared_weight'] ;
            });
            
            log.log('✅ Tare successful on attempt $attempt', level: LogLevel.info);
            return; // Successfully completed
          } else {
            log.log('❌ Tare failed: ${data['error'] ?? 'Unknown error'}', 
                   level: LogLevel.warning);
          }
        } else {
          log.log('HTTP error: ${response.statusCode} - ${response.body}', 
                 level: LogLevel.warning);
        }
        
      } catch (e) {
        log.log('Exception during tare: $e', level: LogLevel.error);
      }
      
      if (attempt < maxRetries) {
        final delay = Duration(
          milliseconds: (baseDelay.inMilliseconds * math.min(attempt, 6)).clamp(500, 3000).toInt()
        );
        
        log.log('⏳ Waiting ${delay.inMilliseconds}ms before retry...', 
               level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
    // If we reach here, all attempts failed
    log.log('🚫 Tare operation failed after $maxRetries attempts', level: LogLevel.error);
    throw Exception('Tare operation failed after $maxRetries attempts');
    
  } catch (e) {
    log.log('Tare operation error: $e', level: LogLevel.error);
    rethrow; // Re-throw to handle in calling function
  } finally {
    setState(() {
      _isTaring = false;
      _tareAttempt = 0;
    });
  }
}
bool _isGettingWeight = false;
int _weightAttempt = 0;
double? _currentWeight;

  Future<double?> _getWeight() async {
  const int maxRetries = 25;
  const Duration baseDelay = Duration(milliseconds: 500);
  
  setState(() {
    _isGettingWeight = true; // Track loading state
    _weightAttempt = 0; // Track attempt number
  });
  
  //final log = Logger('WeightLogger'); // Logger instance for debugging
  
  try {
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      setState(() {
        _weightAttempt = attempt;
      });
      
      try {
        log.log('Weight reading attempt $attempt/$maxRetries', level: LogLevel.info);
        
        // Make GET request to the /stable_weight endpoint
        final response = await http.get(
          Uri.parse('http://localhost:8003/stable_weight'),
          headers: {'Content-Type': 'application/json'},
        ).timeout(Duration(seconds: 10)); // Add timeout
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          if (data['status'] == 'stable' || data['status'] == 'first_success' || data['status'] == 'partial_success') {
            final weight = data['weight'] as double?;
            setState(() {
              _isGettingWeight = false;
              _currentWeight = weight; // Store the weight
            });
            
            log.log('✅ Weight reading successful on attempt $attempt: $weight kg', 
                    level: LogLevel.info);
            return weight; // Successfully completed
          } else {
            log.log('❌ Weight reading failed: ${data['error'] ?? 'Unknown error'}', 
                    level: LogLevel.warning);
          }
        } else {
          log.log('HTTP error: ${response.statusCode} - ${response.body}', 
                  level: LogLevel.warning);
        }
        
      } catch (e) {
        log.log('Exception during weight reading: $e', level: LogLevel.error);
      }
      
      if (attempt < maxRetries) {
        final delay = Duration(
          milliseconds: (baseDelay.inMilliseconds * min(attempt, 6)).clamp(500, 3000).toInt()
        );
        
        log.log('⏳ Waiting ${delay.inMilliseconds}ms before retry...', 
                level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
    // If we reach here, all attempts failed
    log.log('🚫 Weight reading failed after $maxRetries attempts', level: LogLevel.error);
    throw Exception('Weight reading failed after $maxRetries attempts');
    
  } catch (e) {
    log.log('Weight reading error: $e', level: LogLevel.error);
    rethrow; // Re-throw to handle in calling function
  } finally {
    setState(() {
      _isGettingWeight = false;
      _weightAttempt = 0;
    });
  }
}
 Future<void> _tareLoadCell1() async {
  const int maxRetries = 25;
  const Duration baseDelay = Duration(milliseconds: 500);
  
  setState(() {
    _isTaring = true;
    _tareAttempt = 0;
  });
  
  try {
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      setState(() {
        _tareAttempt = attempt;
      });
      
      try {
        log.log('Tare attempt $attempt/$maxRetries', level: LogLevel.info);
        
        final response = await http.post(
          Uri.parse('http://localhost:8003/tare1'),
          headers: {'Content-Type': 'application/json'},
        ).timeout(Duration(seconds: 10)); // Add timeout
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          if (data['status'] == 'success') {
            setState(() {
              _isTaring = false;
              print(data['tared_weight']);
              
            });
            
            log.log('✅ Tare successful on attempt $attempt', level: LogLevel.info);
            return; // Successfully completed
          } else {
            log.log('❌ Tare failed: ${data['error'] ?? 'Unknown error'}', 
                   level: LogLevel.warning);
          }
        } else {
          log.log('HTTP error: ${response.statusCode} - ${response.body}', 
                 level: LogLevel.warning);
        }
        
      } catch (e) {
        log.log('Exception during tare: $e', level: LogLevel.error);
      }
      
      if (attempt < maxRetries) {
        final delay = Duration(
          milliseconds: (baseDelay.inMilliseconds * math.min(attempt, 6)).clamp(500, 3000).toInt()
        );
        
        log.log('⏳ Waiting ${delay.inMilliseconds}ms before retry...', 
               level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
    // If we reach here, all attempts failed
    log.log('🚫 Tare operation failed after $maxRetries attempts', level: LogLevel.error);
    throw Exception('Tare operation failed after $maxRetries attempts');
    
  } catch (e) {
    log.log('Tare operation error: $e', level: LogLevel.error);
    rethrow; // Re-throw to handle in calling function
  } finally {
    setState(() {
      _isTaring = false;
      _tareAttempt = 0;
    });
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
      log.log('Error loading store logo: $e', level: LogLevel.error);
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
          log.log('Input field focused', level: LogLevel.debug);
        }
      } catch (e) {
        log.log('Error focusing input field: $e', level: LogLevel.error);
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

  void _onInputSubmitted(String input) async {
  if (_isProcessingScan || input.trim().isEmpty) return;
  
  _isProcessingScan = true;
  _lastInput = input;
  _inputController.clear();
  
  log.log('Processing input: $input', level: LogLevel.debug);

  try {
    // Check if it's a manager barcode FIRST
    final isManager = await dbHelper.isManagerBarcode(input.trim());
    
    if (isManager) {
      // Verify it's for the correct store
      final manager = await dbHelper.getManagerByBarcode(input.trim());
      
      if (manager != null) {
        log.log('Manager barcode detected for store: ${mainglobals.storeCode}', 
               level: LogLevel.info);
        _isProcessingScan = false;
        _showManagerSettingsDialog();
        return;
      } else {
        log.log('Manager barcode detected but not for this store', 
               level: LogLevel.warning);
        _playAudio('error_audio');
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)?.translate('unauthorized_manager') ?? 
              'Unauthorized manager barcode',
              style: const TextStyle(fontSize: 16),
            ),
            backgroundColor: Colors.red,
          ),
        );
        _isProcessingScan = false;
        _focusInputField();
        return;
      }
    }

    // Check connectivity for customer lookup
    if (!widget.connectivityService.ensureConnectivity()) {
      _isProcessingScan = false;
      return;
    }

    // Proceed with customer lookup
    final isPhone = _isPhoneNumber(input);
    final customer = await widget.apiService.fetchCustomer(
      cellNo: isPhone ? input.trim() : null,
      loyaltyCode: !isPhone ? input.trim() : null,
    );
    
    if (customer != null && mounted) {
      customerInfo = customer;
      _navigateToInvoiceList();
      log.log('Customer found: $customer', level: LogLevel.info);
    } else {
      _playAudio('customer_not_found_audio');
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)?.translate('customer_not_found') ?? 
            'Customer not found',
            style: const TextStyle(fontSize: 16),
          ),
        ),
      );
      log.log('Customer not found for input: $input', level: LogLevel.warning);
    }
  } catch (e) {
    _playAudio('error_audio');
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)?.translate('error') ?? 'Error: $e',
          style: const TextStyle(fontSize: 16),
        ),
      ),
    );
    log.log('Error fetching customer for input $input: $e', level: LogLevel.error);
  } finally {
    _isProcessingScan = false;
    _focusInputField();
  }
}

void _showManagerSettingsDialog() {
  if (_isDisposed || !mounted) {
    log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_not_shown') ?? 
            'Manager settings dialog not shown: widget disposed', level: LogLevel.info);
    return;
  }

  setState(() {
    _isRemovalDialogShowing = true;
  });

  log.log(AppLocalizations.of(context)?.translate('showing_manager_settings_dialog') ?? 
          'Showing manager settings dialog', level: LogLevel.info);
  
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
                            Navigator.pop(context);
                            // Navigate to WiFi settings page
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => WifiSettingPage(), // Changed from SettingPage
                              ),
                            ).then((_) {
                              setState(() {
                                _isRemovalDialogShowing = false;
                              });
                              _focusInputField();
                            });
                          },
                        ),
                        const SizedBox(height: 12),
                        
                        // Calibration
                        _buildSettingOption(
                          icon: Icons.balance,
                          iconColor: Colors.orange.shade600,
                          title: AppLocalizations.of(context)?.translate('scale_calibration') ?? 'Scale Calibration',
                          subtitle: AppLocalizations.of(context)?.translate('calibrate_weight_scale') ?? 
                                   'Calibrate weight scale',
                          onTap: () {
                            _resetInactivityTimer();
                            Navigator.pop(context);
                            // Add your calibration dialog here
                             _showLoadcellCalibrationDialog();
                          },
                        ),
                        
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
                      log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_closed') ?? 
                             'Manager settings dialog closed', level: LogLevel.info);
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
                size: 32,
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
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 14,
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
  log.log(AppLocalizations.of(context)?.translate('system_rebooting') ?? 'System rebooting...', 
         level: LogLevel.info);
  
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
    log.log(AppLocalizations.of(context)?.translate('calibration_dialog_not_shown') ?? 'Calibration dialog not shown: widget disposed', level: LogLevel.info);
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
                                        log.log(
                                          AppLocalizations.of(context)?.translate('calibration_closed_incomplete') ?? 
                                            'Calibration closed with ${_calibratedWeights.length}/5 weights calibrated',
                                          level: LogLevel.warning,
                                        );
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
                              log.log(
                                AppLocalizations.of(context)?.translate('calibration_completed') ?? 'Calibration completed successfully with all weights',
                                level: LogLevel.info,
                              );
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

    log.log(
      AppLocalizations.of(context)?.translate('initialization_complete') ?? 'Scale initialization completed successfully',
      level: LogLevel.info,
    );

  } catch (e) {
    setDialogState(() {
      _isCalibrating = false;
      _calibrationStatus = '✗ Initialization failed: ${e.toString()}';
    });
    
    log.log(
      AppLocalizations.of(context)?.translate('initialization_error') ?? 'Initialization error: $e',
      level: LogLevel.error,
    );
  }
}

// Add this function to check current weight from scale
Future<double> _getCurrentWeight() async {
  try {
    final response = await http.get(
      Uri.parse('http://localhost:8001/weight'),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      // Assuming the response has a 'weight' field with the current weight in kg
      return (data['weight'] ?? 0.0).toDouble();
    } else {
      throw Exception('Failed to get weight: ${response.statusCode}');
    }
  } catch (e) {
    log.log('Error getting current weight: $e', level: LogLevel.error);
    rethrow;
  }
}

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
        log.log('Error reading weight: $e', level: LogLevel.warning);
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${weight}kg weight calibrated successfully! Remove weight. ${5 - _calibratedWeights.length} weights remaining.',
            style: TextStyle(fontSize: 18),
          ),
          duration: const Duration(seconds: 4),
          backgroundColor: Colors.green.shade600,
        ),
      );
    }
    
    log.log(
      '${weight}kg weight calibrated successfully. Progress: ${_calibratedWeights.length}/5',
      level: LogLevel.info,
    );

  } catch (e) {
    setDialogState(() {
      _isCalibrating = false;
      _calibrationStatus = '✗ ${weight}kg calibration failed: ${e.toString()}';
    });
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to calibrate ${weight}kg: $e',
            style: TextStyle(fontSize: 18),
          ),
          duration: const Duration(seconds: 5),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
    
    log.log('Error calibrating ${weight}kg: $e', level: LogLevel.error);
  }
}

Future<void> _sendCalibrationCommand(String command, String stepKey, StateSetter setDialogState) async {
  try {
   _resetInactivityTimer();
    
    final response = await http.post(
      Uri.parse('http://localhost:8001/calibrate'),
      headers: {'Content-Type': 'application/json'},
      body: json.encode({
        'command': command,
        'step': stepKey,
      }),
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      log.log(
        AppLocalizations.of(context)?.translate('calibration_step_success') ?? 'Calibration step completed: $stepKey',
        level: LogLevel.info,
      );
    } else {
      throw Exception('Calibration failed: ${response.statusCode}');
    }
  } catch (e) {
    log.log(
      AppLocalizations.of(context)?.translate('calibration_error') ?? 'Error: $e',
      level: LogLevel.error,
    );
    rethrow;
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
     /* final pythonScript2 = File(path.join(appDir, 'drovver', 'py', 'python_scripts_show_plu.py'));
      
      if (await pythonScript2.exists()) {
        Process.run('python3', [pythonScript2.path]);

      }*/
      
    } catch (e) {
      log.log('Error starting cart advertising: $e', level: LogLevel.error);
    }
  }
  void _navigateToInvoiceList() async {
  try {
    // Check connectivity first
    if (!widget.connectivityService.ensureConnectivity()) {
      return;
    }
    
      _showLoadingDialog(AppLocalizations.of(context)?.translate('resetting_cart') ?? 
                  'Resetting cart...');
      

      await _tareLoadCell1();
      Navigator.of(context).pop();
  
    // Show dialog asking if user wants to place a bag
    /*bool? placeBag = await _showBagPlacementDialog();
    
    if (placeBag == null) {
      // User cancelled the dialog
      return;
    }

    if (placeBag) {
      // User wants to place a bag
      await _handleBagPlacement();
    } else {
      // User doesn't want to place a bag
      await _handleNoBag();
    }*/

    // Set Bluetooth advertising data
    await setBluetooth_Advertising_Data();
    
    // Navigate to invoice list
    final currentLocale = Localizations.localeOf(context);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => InvoiceList(
          apiService: widget.apiService,
          resetInactivityTimer: _resetInactivityTimer,
          bluetoothService: _bluetoothService,
          currentlocal: currentLocale,
          taringWeight: _taringWeight,
        ),
      ),
    );
  } catch (e) {
    log.log('Error in navigation: $e', level: LogLevel.error);
    _showErrorDialog('Failed to proceed: $e');
  }
}
Future<bool?> _showBagPlacementDialog() async {
  return showDialog<bool>(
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
          width: 550,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title with icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.shopping_bag, 
                    color: Colors.white, 
                    size: 32
                  ),
                  SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('shopping_bag') ?? 'Shopping Bag',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 30),
              
              // Main question
              Text(
                AppLocalizations.of(context)?.translate('place_bag_question') ?? 
                'Would you like to place your bag in the cart before shopping?',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 20),
              
              // Additional info
              Text(
                AppLocalizations.of(context)?.translate('bag_exclusion_info') ?? 
                'If you place a bag, its weight will be automatically excluded from your shopping items.',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.8),
                  fontSize: 16,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // No button
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(right: 10),
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)?.translate('no_skip') ?? 'No, Skip',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  
                  // Yes button
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(left: 10),
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.shopping_bag, size: 20),
                            SizedBox(width: 8),
                            Text(
                              AppLocalizations.of(context)?.translate('yes_place_bag') ?? 'Yes, Place Bag',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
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

Future<void> _handleNoBag() async {
  // Show loading dialog
  _showLoadingDialog(AppLocalizations.of(context)?.translate('calibrating_cart') ?? 
                  'Calibrating cart...');

  
  try {
    await _tareLoadCell1();
    _taringWeight=0.0;
    Navigator.of(context).pop(); // Close loading dialog
    
    log.log('✅ Cart calibrated without bag', level: LogLevel.info);
  } catch (e) {
    Navigator.of(context).pop(); // Close loading dialog
    throw e;
  }
}

Future<void> _handleBagPlacement() async {
  try {
    // Step 1: Initial tare if needed
    
    
    // Step 2: Get current weight and tare
    _showLoadingDialog(AppLocalizations.of(context)?.translate('preparing_cart') ?? 
                  'Preparing cart...');
   
   // _taringWeight = await _getWeight() ?? 0.0;
    //await _tareLoadCell1();
    Navigator.of(context).pop();
    
    // Step 3: Show bag placement instruction
    await _showBagPlacementInstructionDialog();
    
    // Step 4: Wait for bag to be placed and confirm
    await _waitForBagPlacement();
    
    log.log('✅ Bag placed and cart tared successfully', level: LogLevel.info);
    
  } catch (e) {
    log.log('❌ Error during bag placement: $e', level: LogLevel.error);
    throw e;
  }
}

Future<void> _showBagPlacementInstructionDialog() async {
  return showDialog(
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
          width: 550,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title with icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.info_outline, 
                    color: Colors.white, 
                    size: 32
                  ),
                  SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('place_your_bag') ?? 'Place Your Bag',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 30),
              
              // Shopping basket icon
              Icon(
                Icons.shopping_basket, 
                size: 80, 
                color: Colors.white
              ),
              
              const SizedBox(height: 30),
              
              // Main instruction
              Text(
                AppLocalizations.of(context)?.translate('place_bag_now') ?? 
                'Please place your bag in the cart now.',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 20),
              
              // Additional info
              Text(
                AppLocalizations.of(context)?.translate('bag_stable_info') ?? 
                'Make sure the bag is stable and properly positioned.',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.white.withOpacity(0.8),
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // Confirm button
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
                    AppLocalizations.of(context)?.translate('ive_placed_bag') ?? "I've Placed the Bag",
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

Future<void> _waitForBagPlacement() async {
  const int maxAttempts = 10;
  const int requiredStableReadings = 2;
  const double minBagWeight = 0.005;
  const double stabilityThreshold = 0.002;
  
  List<double> stableReadings = [];
  int consecutiveStableCount = 0;
  bool isMonitoring = true;
  
  // Create a StateSetter that we can use to update the dialog
  late StateSetter dialogSetState;
  
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, setState) {
          // Store the setState function so we can use it in the async loop
          dialogSetState = setState;
          
          return Dialog(
            backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Container(
              width: 550,
              padding: const EdgeInsets.all(30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Title with loading indicator
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        AppLocalizations.of(context)?.translate('detecting_bag') ?? 'Detecting Bag...',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 30),
                  
                  // Status text
                  Text(
                    AppLocalizations.of(context)?.translate('waiting_stable_weight') ?? 
                    'Waiting for stable weight...',
                    style: const TextStyle(
                      fontSize: 18,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Current weight display
                  if (stableReadings.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        //'${AppLocalizations.of(context)?.translate('current_weight') ?? 'Current'}: ${stableReadings.last.toStringAsFixed(3)} kg',
                        '${AppLocalizations.of(context)?.translate('current_weight') ?? 'Current'}: ${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse(stableReadings.last.toStringAsFixed(3))) : stableReadings.last.toStringAsFixed(3) + 'kg'}',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white.withOpacity(0.9),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        
                        '${AppLocalizations.of(context)?.translate('current_weight') ?? 'Current'}: -- ${mainglobals.weightUnitCode ==2 ? 'kg': 'lbs'}',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white.withOpacity(0.9),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  
                  const SizedBox(height: 20),
                  
                  // Progress bar with enhanced styling
                  Container(
                    height: 12,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: Colors.white.withOpacity(0.2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: consecutiveStableCount / requiredStableReadings,
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        minHeight: 12,
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 10),
                  
                  // Progress text with better visibility
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '${AppLocalizations.of(context)?.translate('stability_progress') ?? 'Stability'}: $consecutiveStableCount / $requiredStableReadings',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  
  // Add a small delay to ensure dialog is fully rendered
  await Future.delayed(Duration(milliseconds: 200));
  
  try {
    for (int attempt = 0; attempt < maxAttempts && isMonitoring; attempt++) {
      await Future.delayed(Duration(milliseconds: 500));
      
      double? currentWeight = await _getWeight();
      
      if (currentWeight == null) {
        log.log('Failed to read weight, attempt ${attempt + 1}', level: LogLevel.warning);
        continue;
      }
      
      log.log('Bag detection attempt ${attempt + 1}: ${currentWeight.toStringAsFixed(4)} kg', 
             level: LogLevel.info);
      
      if (currentWeight >= minBagWeight) {
        stableReadings.add(currentWeight);
        
        // Update UI with new reading
        try {
          dialogSetState(() {
            // This will trigger a rebuild of the dialog
          });
        } catch (e) {
          log.log('Error updating dialog state: $e', level: LogLevel.warning);
        }
        
        if (stableReadings.length >= requiredStableReadings) {
          List<double> lastReadings = stableReadings.sublist(
            stableReadings.length - requiredStableReadings
          );
          
          double maxReading = lastReadings.reduce((a, b) => a > b ? a : b);
          double minReading = lastReadings.reduce((a, b) => a < b ? a : b);
          
          if ((maxReading - minReading) <= stabilityThreshold) {
            consecutiveStableCount++;
            
            // Update UI with new stability count
            try {
              dialogSetState(() {
                // This will trigger a rebuild showing progress
              });
            } catch (e) {
              log.log('Error updating dialog state: $e', level: LogLevel.warning);
            }
            
            if (consecutiveStableCount >= requiredStableReadings) {
              double bagWeight = lastReadings.reduce((a, b) => a + b) / lastReadings.length;
              
              Navigator.of(context).pop();
              await _showBagConfirmedDialog(bagWeight);
              
              _taringWeight = bagWeight;
               _showLoadingDialog(AppLocalizations.of(context)?.translate('please_wait') ?? 
                  'Please wait...');
              await _tareLoadCell1();
              Navigator.of(context).pop();
              isMonitoring = false;
              return;
            }
          } else {
            consecutiveStableCount = 0;
            
            // Update UI when stability resets
            try {
              dialogSetState(() {
                // This will show the reset in progress
              });
            } catch (e) {
              log.log('Error updating dialog state: $e', level: LogLevel.warning);
            }
          }
        }
      } else {
        // Weight too low, reset
        if (stableReadings.isNotEmpty || consecutiveStableCount > 0) {
          stableReadings.clear();
          consecutiveStableCount = 0;
          
          // Update UI to show reset
          try {
            dialogSetState(() {
              // This will clear the display
            });
          } catch (e) {
            log.log('Error updating dialog state: $e', level: LogLevel.warning);
          }
        }
      }
    }
    
    Navigator.of(context).pop();
    
    bool? retry = await _showBagTimeoutDialog();
    if (retry == true) {
      await _waitForBagPlacement();
    } else {
      _taringWeight = 0.0;
    }
    
  } catch (e) {
    Navigator.of(context).pop();
    throw e;
  }
}

Future<void> _showBagConfirmedDialog(double bagWeight) async {
  return showDialog(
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
          width: 550,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title with success icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle, 
                    color: Colors.white, 
                    size: 32
                  ),
                  SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('bag_confirmed') ?? 'Bag Confirmed',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 30),
              
              // Bag icon
              Icon(
                Icons.shopping_bag_outlined, 
                size: 80, 
                color: Colors.white
              ),
              
              const SizedBox(height: 30),
              
              // Weight display container
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      AppLocalizations.of(context)?.translate('bag_weight') ?? 'Bag Weight',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.white.withOpacity(0.9),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse(bagWeight.toStringAsFixed(3))) : bagWeight.toStringAsFixed(3) + 'kg'}',
                      
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse((bagWeight * 1000).toStringAsFixed(0))) : (bagWeight * 1000).toStringAsFixed(0) +'grams'}',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.white.withOpacity(0.8),
                      ),
                    ),
                  ],
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Success message
              Text(
                AppLocalizations.of(context)?.translate('cart_calibrated') ?? 
                'Cart calibrated successfully!',
                style: const TextStyle(
                  fontSize: 18,
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // Continue button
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
                    AppLocalizations.of(context)?.translate('continue_shopping') ?? 'Continue Shopping',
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

Future<bool?> _showBagTimeoutDialog() async {
  return showDialog<bool>(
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
          width: 550,
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title with warning icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.warning, 
                    color: Colors.white, 
                    size: 32
                  ),
                  SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('bag_not_detected') ?? 'Bag Not Detected',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 30),
              
              // Message
              Text(
                AppLocalizations.of(context)?.translate('bag_timeout_message') ?? 
                'Unable to detect a stable bag weight. Would you like to try again or continue without a bag?',
                style: const TextStyle(
                  fontSize: 18,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Continue without bag button
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(right: 10),
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)?.translate('continue_without_bag') ?? 'Continue Without Bag',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                  
                  // Try again button
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(left: 10),
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)?.translate('try_again') ?? 'Try Again',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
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

  void _startShoppingAsGuest() {
    // Add connectivity check for guest shopping
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    _resetInactivityTimer();
    customerInfo = null;
    _navigateToInvoiceList();
  }

  Widget _buildLeftPanel() {
    return GestureDetector(
      onTap: () {
        // Focus input field when left panel is tapped (for barcode scanning)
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
                          shadows: [
                            Shadow(
                              offset: Offset(2, 2),
                              blurRadius: 4,
                              color: Colors.black26,
                            ),
                          ],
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
            const SizedBox(height: 200),
            // Horizontal Static Buttons (No Animation) - Much Larger
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 30),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildStaticButton(
                          icon: Icons.language,
                          label: AppLocalizations.of(context)?.translate('language') ?? 'Language',
                          onPressed: () => _showLanguageMenu(context),
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: _buildStaticButton(
                          icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                          label: AppLocalizations.of(context)?.translate('volume') ?? 'Volume',
                          onPressed: () => _showVolumeSlider(context),
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: _buildStaticButton(
                          icon: Icons.help,
                          label: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                          onPressed: () => _resetInactivityTimer(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            
            // Terms and Conditions (moved higher)
            Container(
              padding: const EdgeInsets.all(40),
              child: GestureDetector(
                onTap: () {
                  // Navigate to terms and conditions page
                  _resetInactivityTimer();
                },
                child: Text(
                  AppLocalizations.of(context)?.translate('terms_and_conditions') ?? 'Terms and Conditions',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 18,
                    decoration: TextDecoration.underline,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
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
        // Add connectivity check for button actions (except volume which is local)
        if (icon == Icons.language) {
          // Language change might need server sync, so check connectivity
          if (!widget.connectivityService.ensureConnectivity()) {
            return; // Block operation if no internet
          }
        }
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
        // Always return focus to input field when anywhere in right panel is tapped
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
              // Header Text
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  AppLocalizations.of(context)?.translate('scan_loyalty_or_enter_phone') ?? 
                  'PLEASE SCAN YOUR LOYALTY CODE OR ENTER YOUR PHONE NUMBER',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                    letterSpacing: 1.2,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              
              const SizedBox(height: 30),
              
              // Input Display Area - Much Larger Font with Enhanced Phone Formatting
              Container(
                width: double.infinity,
                height: 100, // Increased height
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300, width: 2),
                  borderRadius: BorderRadius.circular(12),
                  color: Colors.white, // Changed from grey.shade50 to white
                ),
                child: Center(
                  child: TextField(
                    controller: _inputController,
                    focusNode: _inputFocusNode,
                    showCursor: false, // Hide cursor
                    enableInteractiveSelection: false, // Disable text selection
                    style: const TextStyle(
                      fontSize: 36, // Much larger font size
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                      letterSpacing: 2.0,
                    ),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      hintText: AppLocalizations.of(context)?.translate('enter_phone_or_loyalty') ?? 'Enter phone number or scan loyalty code',
                      hintStyle: TextStyle(
                        color: Colors.grey.shade400,
                        fontSize: 22, // Larger hint text
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                    keyboardType: TextInputType.none, // Disable system keyboard
                    onSubmitted: _onInputSubmitted,
                    onChanged: (value) {
                      _resetInactivityTimer();
                      
                      // Enhanced phone number formatting
                      final digitsOnly = value.replaceAll(RegExp(r'[^0-9]'), '');
                      
                      // Only format if it looks like a phone number (10 digits or less)
                      if (digitsOnly.length <= 10) {
                        final formatted = _formatPhoneNumber(value);
                        if (formatted != value) {
                          // Calculate new cursor position
                          int newCursorPosition = formatted.length;
                          
                          // If we're in the middle of typing, try to maintain relative position
                          final currentPosition = _inputController.selection.baseOffset;
                          if (currentPosition < value.length) {
                            // Count digits before cursor in original text
                            final digitsBeforeCursor = value.substring(0, currentPosition)
                                .replaceAll(RegExp(r'[^0-9]'), '').length;
                            
                            // Find position in formatted text that has same number of digits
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
                        // For loyalty numbers (more than 10 digits), don't format
                        // Just ensure we only have digits
                        if (digitsOnly != value) {
                          _inputController.value = TextEditingValue(
                            text: digitsOnly,
                            selection: TextSelection.collapsed(
                              offset: math.min(_inputController.selection.baseOffset, digitsOnly.length),
                            ),
                          );
                        }
                      }
                      
                      // Auto-submit for barcode scanning (longer codes)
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
              
              // Custom Numeric Keyboard - Fixed container size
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
                        padding: const EdgeInsets.all(12), // Reduced padding to fit keys better
                        child: CustomNumericKeyboard(
                          controller: _inputController,
                          onSubmit: () {
                            // Add connectivity check for keyboard submit
                            if (!widget.connectivityService.ensureConnectivity()) {
                              return; // Block operation if no internet
                            }
                            _onInputSubmitted(_inputController.text);
                          },
                          onFocusRequest: _focusInputField, // Pass focus callback
                          formatPhoneNumber: _formatPhoneNumber, // Pass formatting function
                        ),
                      ),
                    );
                  },
                ),
              ),
              
              const SizedBox(height: 20),
              
              // Guest Shopping Button
              SizedBox(
                width: double.infinity,
                height: 100,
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
                      const Icon(Icons.shopping_cart_outlined, size: 40),
                      const SizedBox(width: 10),
                      Text(
                        AppLocalizations.of(context)?.translate('start_shopping_as_guest') ?? 'START SHOPPING AS GUEST',
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
        log.log('Flask server stopped', level: LogLevel.info);
      }
    } catch (e) {
      log.log('Error stopping Flask server: $e', level: LogLevel.error);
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)?.translate('connected_to_server_data_synced_successfully') ?? 'Connected to server. Data synced successfully.'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      log.log('Error syncing data when network became available: $e', level: LogLevel.info);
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
              log.log('Audio file not found: $fullPath', level: LogLevel.error);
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
        log.log('Audio duration: $duration', level: LogLevel.debug);
      } catch (e) {
        log.log('Could not get duration: $e', level: LogLevel.debug);
        duration = const Duration(seconds: 3);
      }
      
      await _audioPlayer.resume();
      log.log('Audio started, waiting for completion', level: LogLevel.info);
      
      if (duration != null) {
        await Future.delayed(duration + const Duration(milliseconds: 500));
      } else {
        await Future.delayed(const Duration(seconds: 3));
      }
      
      log.log('Audio should be completed now', level: LogLevel.info);
      
    } catch (e) {
      log.log('Audio error: $e', level: LogLevel.error);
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
      log.log('Error showing language menu: $e', level: LogLevel.error);
    }
  }

  @override
  void dispose() {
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
      log.log('MainAppScreen is not mounted, cannot reset timer', level: LogLevel.info);
      return;
    }
    log.log('Inactivity timer reset at ${DateTime.now()} from ${widget.runtimeType}', level: LogLevel.info);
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
        log.log('Error getting timer delay, using default: $e', level: LogLevel.warning);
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
      log.log('Error fetching supported locales: $e', level: LogLevel.error);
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
        log.log("Could not find MyApp state to update locale", level: LogLevel.warning);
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
      log.log('Error changing language: $e', level: LogLevel.error);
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
  // Check connectivity before building UI
  /* if (!widget.connectivityService.ensureConnectivity()) {
    return Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }*/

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
          
          // Tare progress overlay
          /*if (_isTaring)
            Container(
              color: Colors.black.withOpacity(0.7), // Semi-transparent overlay
              child: Center(
                
                child: Container(
                 
                  width: 400,
                  padding: const EdgeInsets.all(40),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 15,
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Large circular progress indicator
                      const SizedBox(
                        width: 80,
                        height: 80,
                        child: CircularProgressIndicator(
                          strokeWidth: 6,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                        ),
                      ),                
                      const SizedBox(height: 30),
                      // Additional message
                      Text(
                        AppLocalizations.of(context)?.translate('please_wait') ?? 'Please wait...',
                        style: const TextStyle(
                          fontSize: 25,
                          color: Colors.grey,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),*/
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
      childAspectRatio: 1.36,
      mainAxisSpacing: 8, // Reduced spacing
      crossAxisSpacing: 8, // Reduced spacing
      children: [
        // Numbers 1-9
        for (int i = 1; i <= 9; i++)
          _buildKeyButton(
            context,
            i.toString(),
            () {
              // Add connectivity check for number input
              if (!ConnectivityService().ensureConnectivity()) {
                return; // Block operation if no internet
              }
              _onNumberPressed(i.toString());
              onFocusRequest?.call();
            },
          ),
        
        // Backspace button - Fixed color
        _buildKeyButton(
          context,
          '⌫',
          () {
            // Backspace is local operation, no connectivity check needed
            _onBackspacePressed();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.grey.shade300, // Changed to grey
          textColor: Colors.black87,
        ),
        
        // Zero
        _buildKeyButton(
          context,
          '0',
          () {
            // Add connectivity check for number input
            if (!ConnectivityService().ensureConnectivity()) {
              return; // Block operation if no internet
            }
            _onNumberPressed('0');
            onFocusRequest?.call();
          },
        ),
        
        // Submit/Enter button - Fixed color
        _buildKeyButton(
          context,
          '↵',
          () {
            // Add connectivity check for submit
            if (!ConnectivityService().ensureConnectivity()) {
              return; // Block operation if no internet
            }
            onSubmit?.call();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.blue.shade600, // Changed to blue
          textColor: const Color.fromARGB(255, 255, 255, 255),
          fontSize: 60,
        ),
      ],
    );
  }

  void _onNumberPressed(String number) {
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
    double? fontSize, // Add this parameter
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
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
                fontSize: fontSize ?? 42, // Use custom fontSize or default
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