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
import 'setting.dart';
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
        );
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          if (data['status'] == 'success') {
            setState(() {
              _isTaring = false;
            });
            
            log.log('✅ Tare successful on attempt $attempt', level: LogLevel.info);
            return;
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
          milliseconds: (baseDelay.inMilliseconds * (1 << (attempt - 1))).clamp(500, 3000)
        );
        
        log.log('⏳ Waiting ${delay.inMilliseconds}ms before retry...', 
               level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
    log.log('🚫 Tare operation failed after $maxRetries attempts', level: LogLevel.error);
    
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
    // Add connectivity check for customer lookup
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }

    if (_isProcessingScan || input.trim().isEmpty) return;
    
    _isProcessingScan = true;
    _lastInput = input;
    _inputController.clear();
    
    log.log('Processing input: $input', level: LogLevel.debug);

    try {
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
              AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Customer not found',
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
          ),
        ),
      );
      log.log('Error fetching customer for input $input: $e', level: LogLevel.error);
    } finally {
      _isProcessingScan = false;
      _focusInputField();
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
      final pythonScript2 = File(path.join(appDir, 'drovver', 'py', 'python_scripts_show_plu.py'));
      
      if (await pythonScript2.exists()) {
        Process.run('python3', [pythonScript2.path]);

      }
      
    } catch (e) {
      log.log('Error starting cart advertising: $e', level: LogLevel.error);
    }
  }
  void _navigateToInvoiceList() async{
    await _tareLoadCell();

    // Add connectivity check before navigation
    if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block navigation if no internet
    }
    await setBluetooth_Advertising_Data();
    
    final currentLocale = Localizations.localeOf(context);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => InvoiceList(
          apiService: widget.apiService,
          resetInactivityTimer: _resetInactivityTimer,
          bluetoothService: _bluetoothService,
          currentlocal: currentLocale,
        ),
      ),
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
                height: 120,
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
          if (_isTaring)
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