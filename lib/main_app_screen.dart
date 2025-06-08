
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
import 'map_screen.dart'; // Import the MapScreen
import 'package:smart_shopping_cart/bluetooth_service.dart';
import 'package:smart_shopping_cart/custom_just_numeric_keyboard.dart';

Map<String, dynamic>? customerInfo;
class MainAppScreen extends StatefulWidget {
  final ApiService apiService;
  final VersionManager versionManager;
  
 const MainAppScreen({
    required this.apiService,
    required this.versionManager,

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
  Locale _currentLocale = const Locale('es', '');
  late Timer _timer;
  late AnimationController _rotationController;
  Timer? _inactivityTimer;
  bool _debugTimerActive = false;
  final bool _keyboardVisible = false;
  bool _isServerReady = false;
  Process? _serverProcess;
  double _currentVolume = 50.0;
  bool _isMuted = false;
  bool _isDisposed = false;
  double _lastNonZeroVolume = 50.0;
  final FocusNode _barcodeFocusNode = FocusNode();
  final TextEditingController _barcodeController = TextEditingController();
  bool _isLoyaltyScanMode = false;
  Timer? _debounceTimer;
  bool _isProcessingScan = false;
  String _lastBarcode = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted && !_isDisposed) {
        _resetInactivityTimer?.call();
        _focusBarcodeField();
        await _preloadAudioFiles();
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
    _startFlaskServer();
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
  // Check if the server is already running
  Future<bool> _isServerRunning() async {
    try {
      final response = await http.get(Uri.parse('http://localhost:5000/ads'));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  // Start the Flask server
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

  // Check server availability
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

  // Stop the Flask server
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

Future<Map<String, dynamic>?> _promptForCustomerInfo(BuildContext context, bool checkfix) async {
  final cellNoController = TextEditingController();
  final barcodeController = TextEditingController();
  final cellNoFocusNode = FocusNode();
  final barcodeFocusNode = FocusNode();
  bool keyboardVisible = true;
  bool isBarcodeMode = true; // Start in barcode mode for loyalty scan

  return showGeneralDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: checkfix,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54, // Dark overlay for emphasis
    transitionDuration: const Duration(milliseconds: 5000),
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
        backgroundColor: Colors.transparent, // Transparent to use custom container
        elevation: 0,
        child: StatefulBuilder(
          builder: (dialogContext, setState) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() {
                  _isLoyaltyScanMode = true;
                });
                if (isBarcodeMode) {
                  barcodeFocusNode.requestFocus();
                  log.log('Focus requested on barcode field', level: LogLevel.debug);
                } else {
                  cellNoFocusNode.requestFocus();
                  log.log('Focus requested on cell number field', level: LogLevel.debug);
                }
              }
            });

            return Container(
              constraints: const BoxConstraints(
                maxWidth: 320, // Fixed max width for compact dialog
                minWidth: 280, // Minimum width to ensure content fits
              ),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue.shade700, Colors.blue.shade900], // Blue gradient
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20), // Rounded corners
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 10,
                    spreadRadius: 2,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header with icon
                    Row(
                      children: [
                        const Icon(
                          Icons.qr_code_scanner,
                          color: Colors.white,
                          size: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)?.translate('customer_information') ?? 'Customer Information',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    // Mode selection chips
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ChoiceChip(
                          label: Text(
                            AppLocalizations.of(context)?.translate('cell_number') ?? 'Cell Number',
                            style: TextStyle(
                              color: !isBarcodeMode ? Colors.blue.shade900 : const Color(0xB3272727),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: !isBarcodeMode,
                          selectedColor: Colors.white,
                          backgroundColor: Colors.white.withOpacity(0.1),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: Colors.white.withOpacity(0.2)),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              isBarcodeMode = !selected;
                              keyboardVisible = true;
                              if (!isBarcodeMode) cellNoFocusNode.requestFocus();
                            });
                            _resetInactivityTimer?.call();
                          },
                        ),
                        ChoiceChip(
                          label: Text(
                            AppLocalizations.of(context)?.translate('barcode') ?? 'Barcode',
                            style: TextStyle(
                              color: isBarcodeMode ? Colors.blue.shade900 : const Color(0xB3272727),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: isBarcodeMode,
                          selectedColor: Colors.white,
                          backgroundColor: Colors.white.withOpacity(0.1),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: Colors.white.withOpacity(0.2)),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              isBarcodeMode = selected;
                              keyboardVisible = true;
                              if (isBarcodeMode) barcodeFocusNode.requestFocus();
                            });
                            _resetInactivityTimer?.call();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Input field
                    TextField(
                      controller: isBarcodeMode ? barcodeController : cellNoController,
                      focusNode: isBarcodeMode ? barcodeFocusNode : cellNoFocusNode,
                      decoration: InputDecoration(
                        labelText: isBarcodeMode
                            ? (AppLocalizations.of(context)?.translate('barcode') ?? 'Barcode')
                            : (AppLocalizations.of(context)?.translate('cell_information') ?? 'Cell Number'),
                        hintText: isBarcodeMode
                            ? (AppLocalizations.of(context)?.translate('enter_barcode') ?? 'Enter or scan barcode')
                            : (AppLocalizations.of(context)?.translate('enter_your_cell_number') ?? 'Enter your cell number'),
                        labelStyle: const TextStyle(color: Colors.white70),
                        hintStyle: const TextStyle(color: Colors.white54),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.1),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      style: const TextStyle(color: Colors.white),
                      showCursor: true,
                      readOnly: !isBarcodeMode,
                      keyboardType: TextInputType.text,
                      onSubmitted: isBarcodeMode
                          ? (barcode) {
                              if (!_isProcessingScan && barcode.isNotEmpty && barcode != _lastBarcode) {
                                _resetInactivityTimer?.call();
                                log.log('Barcode submitted in dialog: $barcode', level: LogLevel.debug);
                                _debounceScan(barcode);
                              }
                            }
                          : null,
                      onChanged: isBarcodeMode
                          ? (value) {
                              if (!_isProcessingScan && value.isNotEmpty) {
                                _resetInactivityTimer?.call();
                                if (_debounceTimer?.isActive ?? false) {
                                  _debounceTimer!.cancel();
                                }
                                _debounceTimer = Timer(const Duration(milliseconds: 100), () {
                                  if (value != _lastBarcode) {
                                    log.log('Barcode input detected: $value', level: LogLevel.debug);
                                    _debounceScan(value);
                                    barcodeController.clear();
                                  }
                                });
                              }
                            }
                          : null,
                      onTap: () {
                        setState(() {
                          keyboardVisible = true;
                        });
                        _resetInactivityTimer?.call();
                      },
                    ),
                    const SizedBox(height: 16),
                    // Custom numeric keyboard
                    if (keyboardVisible) ...[
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: CustomNumericKeyboard(
                          controller: isBarcodeMode ? barcodeController : cellNoController,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    // Actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ElevatedButton(
                          onPressed: () async {
                            final cellNo = cellNoController.text.trim();
                            final barcode = barcodeController.text.trim();
                            if (cellNo.isEmpty && barcode.isEmpty) {
                              _playAudio('please_enter_cell_number_audio');
                              ScaffoldMessenger.of(context).clearSnackBars();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    AppLocalizations.of(context)?.translate('please_enter_cell_number_or_barcode') ??
                                        'Please enter cell number or barcode',
                                  ),
                                ),
                              );
                              return;
                            }
                            if (!_isProcessingScan) {
                              try {
                                _isProcessingScan = true;
                                final customer = await widget.apiService.fetchCustomer(
                                  cellNo: isBarcodeMode ? null : cellNo,
                                  loyaltyCode: isBarcodeMode ? barcode : null,
                                );
                                setState(() {
                                  _isLoyaltyScanMode = false;
                                });
                                if (customer != null && mounted) {
                                  customerInfo = customer;
                                  Navigator.pop(dialogContext, customer);
                                  _navigateToInvoiceList();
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
                                }
                              } catch (e) {
                                _playAudio('error_audio');
                                ScaffoldMessenger.of(context).clearSnackBars();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(AppLocalizations.of(context)?.translate('error') ?? 'Error: $e'),
                                  ),
                                );
                              } finally {
                                _isProcessingScan = false;
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.blue.shade900,
                            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 5,
                            shadowColor: Colors.black.withOpacity(0.3),
                          ),
                          child: Text(
                            AppLocalizations.of(context)?.translate('submit') ?? 'Submit',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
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
        ),
      );
    },
  );
}
  void _debounceScan(String barcode) {
    if (_debounceTimer?.isActive ?? false) {
      _debounceTimer!.cancel();
    }
    _debounceTimer = Timer(const Duration(milliseconds: 100), () {
      if (!_isProcessingScan && barcode != _lastBarcode) {
        _onBarcodeSubmitted(barcode);
      }
    });
  }
 void _focusBarcodeField() {
  if (_isDisposed || !mounted) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_isDisposed || !mounted) return;
    try {
      if (!_barcodeFocusNode.hasFocus) {
        FocusScope.of(context).requestFocus(_barcodeFocusNode);
        log.log('Barcode field focused', level: LogLevel.debug);
      }
    } catch (e) {
      log.log('Error focusing barcode field: $e', level: LogLevel.error);
    }
  });
}
 Widget _buildBarcodeField() {
  return TextField(
    controller: _barcodeController,
    focusNode: _barcodeFocusNode,
    autofocus: true,
    keyboardType: TextInputType.text,
    decoration: InputDecoration(
      labelText: AppLocalizations.of(context)?.translate('barcode') ?? 'Scan Barcode',
      border: OutlineInputBorder(),
    ),
    onSubmitted: (barcode) {
      _resetInactivityTimer?.call();
      log.log('Barcode submitted: $barcode', level: LogLevel.debug);
      _onBarcodeSubmitted(barcode);
    },
    onTap: () {
      _resetInactivityTimer?.call();
      log.log('Barcode field tapped', level: LogLevel.debug);
    },
  );
}
  void _onBarcodeSubmitted(String barcode) async {
    if (_isProcessingScan) return;
    _isProcessingScan = true;
    _lastBarcode = barcode; // Track last processed barcode
    _barcodeController.clear();
     // Clear dialog's barcode controller
    log.log('Processing barcode: $barcode', level: LogLevel.debug);

    if (_isLoyaltyScanMode) {
      try {
        final customer = await widget.apiService.fetchCustomer(loyaltyCode: barcode);
        setState(() {
          _isLoyaltyScanMode = false;
        });
        if (customer != null && mounted) {
          customerInfo = customer;
          Navigator.of(context).pop(customer); // Close dialog
          _navigateToInvoiceList(); // Navigate to InvoiceList
          log.log('Customer found: $customer', level: LogLevel.info);
        } else {
          _playAudio('customer_not_found_audio');
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Invalid loyalty code',
              ),
            ),
          );
          log.log('Customer not found for barcode: $barcode', level: LogLevel.warning);
        }
      } catch (e) {
        _playAudio('error_audio');
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)?.translate('error') ?? 'Error scanning barcode: $e',
            ),
          ),
        );
        log.log('Error fetching customer for barcode $barcode: $e', level: LogLevel.error);
        setState(() {
          _isLoyaltyScanMode = false;
        });
      } finally {
        _isProcessingScan = false;
      }
    } else {
      _isProcessingScan = false;
    }
  }

  Future<void> _onStartShoppingPressed() async {
    _resetInactivityTimer();
    final loyaltyCode = await _getStoreLoyaltyCode();
    if (loyaltyCode == 0) {
      _navigateToInvoiceList();
    } else {
      customerInfo = await _promptForCustomerInfo(context, false);
      if (customerInfo != null) {
        _navigateToInvoiceList();
      }
    }
  }

  Future<int> _getStoreLoyaltyCode() async {
    try {
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.loyaltyCode 
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [globals.cartSerialNumber]);
      return result.isNotEmpty ? (result.first['loyaltyCode'] as int?) ?? 0 : 0;
    } catch (e) {
      log.log('Error checking loyalty code: $e', level: LogLevel.error);
      return 0;
    }
  }

  void _navigateToInvoiceList() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => InvoiceList(
          apiService:widget.apiService,
          resetInactivityTimer: _resetInactivityTimer,
          bluetoothService: _bluetoothService,
        ),
      ),
    );
  }

  void _navigateToMapScreen() {
    _resetInactivityTimer();
    Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MapScreen(),
        ),
      );
      }

  void _showDataErrorDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.translate('connection_error') ?? 'Connection Error'),
        content: Text(AppLocalizations.of(context)?.translate('unable_to_load_product_data_or_images_Please_check_0your_connection') ??
            'Unable to load product data or images. Please check your connection.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)?.translate('ok') ?? 'OK'),
          ),
        ],
      ),
    );
  }

  void _handleNetworkAvailable() {
    _syncDataWithServer();
  }

  Future<void> _syncDataWithServer() async {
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
Completer<void>? _audioCompleter;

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
    
    // Get audio duration
    Duration? duration;
    try {
      duration = await _audioPlayer.getDuration();
      log.log('Audio duration: $duration', level: LogLevel.debug);
    } catch (e) {
      log.log('Could not get duration: $e', level: LogLevel.debug);
      duration = const Duration(seconds: 3); // Default fallback
    }
    
    await _audioPlayer.resume();
    log.log('Audio started, waiting for completion', level: LogLevel.info);
    
    // Wait for the actual duration + small buffer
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

  void _showVolumeSlider(BuildContext context) {
    _resetInactivityTimer();
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width - 100,
        100,
        0,
        0,
      ),
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: Colors.white.withOpacity(0.9),
      items: [
        PopupMenuItem(
          enabled: false,
          child: StatefulBuilder(
            builder: (BuildContext context, void Function(void Function()) popupSetState) {
              return Container(
                width: 80,
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: () {
                        _toggleMute();
                        popupSetState(() {});
                        if (mounted) setState(() {});
                        Navigator.pop(context);
                      },
                      child: Icon(
                        _isMuted ? Icons.volume_off : Icons.volume_up,
                        color: Colors.black87,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 10),
                    RotatedBox(
                      quarterTurns: 3,
                      child: Slider(
                        value: _currentVolume,
                        min: 0.0,
                        max: 100.0,
                        divisions: 100,
                        label: '${_currentVolume.round()}%',
                        activeColor: Colors.blue.shade700,
                        inactiveColor: Colors.grey.shade300,
                        onChanged: (value) {
                          popupSetState(() {
                            _currentVolume = value;
                            _isMuted = value == 0.0;
                          });
                          _setVolume(value);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${_currentVolume.round()}%',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _barcodeController.dispose();
    _barcodeFocusNode.dispose();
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
    int? timeDelay = await widget.apiService.getStoretimeDelayAds(globals.cartSerialNumber!);
    int timeDelayAds = timeDelay ?? 5;
    _inactivityTimer = Timer(Duration(minutes: timeDelayAds), () {
      if (mounted) {
        print("Inactivity detected, showing ad at ${DateTime.now()}");
        setState(() => _debugTimerActive = false);
        _fetchAndDisplayMedia();
      }
    });
  }

  Future<void> _fetchAndDisplayMedia() async {
    if (!_isServerReady) {
      await _startFlaskServer();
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
                home: MainAppScreen(apiService: widget.apiService, versionManager: widget.versionManager),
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

  void _showLanguageMenu(BuildContext context) async {
    _resetInactivityTimer();
    try {
      final db = await dbHelper.database;
      final languages = await db.query('tblLanguage');
      final menuItems = languages.map((lang) {
        final countryCode = lang['countryCodeDomain'] as String;
        final description = lang['description'] as String;
        return PopupMenuItem<Locale>(
          value: Locale(countryCode, ''),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.9),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.1), blurRadius: 4, offset: const Offset(0, 2))],
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: CountryFlag.fromCountryCode(getCountryCode(countryCode).toUpperCase(), height: 20, width: 30),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)?.translate(description.toLowerCase()) ?? description,
                    style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 0.5),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList();

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(200, 50, 0, 0),
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        color: Colors.white.withOpacity(0.9),
        items: menuItems,
      ).then((Locale? locale) {
        if (locale != null) _changeLanguage(locale);
        _resetInactivityTimer();
      });
    } catch (e) {
      log.log('Error showing language menu: $e', level: LogLevel.error);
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

  Future<void> _onStartShoppingWithLoyaltyPressed() async {
    _resetInactivityTimer();
    customerInfo = await _promptForCustomerInfo(context, true);
    if (customerInfo != null) {
      _navigateToInvoiceList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _resetInactivityTimer(),
      onPointerMove: (_) => _resetInactivityTimer(),
      child: Scaffold(
        appBar: null,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('images/SplashBackground.png'),
                  fit: BoxFit.cover,
                ),
              ),
            ),
            Container(color: Colors.black.withOpacity(0.2)),
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.battery_full, color: Colors.white, size: 20),
                    const SizedBox(width: 5),
                    Text(
                      AppLocalizations.of(context)?.translate('battery_percentage').replaceAll('%s', '$batteryPercentage') ?? '$batteryPercentage%',
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  AppLocalizations.of(context)?.translate('current_time').replaceAll('%s', currentTime) ?? currentTime,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: AnimatedBuilder(
                  animation: _rotationController,
                  builder: (context, child) {
                    return Transform(
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..rotateY(_rotationController.value * 2 * math.pi),
                      alignment: Alignment.center,
                      child: GestureDetector(
                        onTap: () => _showLanguageMenu(context),
                        child: Container(
                          decoration: BoxDecoration(color: Colors.white.withOpacity(0.0), shape: BoxShape.circle),
                          child: const Icon(Icons.language, color: Colors.white, size: 40),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 60.0, right: 10.0),
                child: GestureDetector(
                  onTap: () => _showVolumeSlider(context),
                  child: Container(
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.0), shape: BoxShape.circle),
                    child: Icon(_isMuted ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 40),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.center,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 200,
                      child: SimpleButton(
                        icon: Icons.shopping_cart,
                        text: AppLocalizations.of(context)?.translate('start_shopping') ?? 'Start Shopping',
                        onPressed: _onStartShoppingPressed,
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 200,
                      child: SimpleButton(
                        icon: Icons.card_giftcard,
                        text: AppLocalizations.of(context)?.translate('start_shopping_loyalty') ?? 'Start Shopping with Loyalty',
                        onPressed: _onStartShoppingWithLoyaltyPressed,
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 200,
                      child: SimpleButton(
                        icon: Icons.map, // New button for MapScreen
                        text: AppLocalizations.of(context)?.translate('view_cart_map') ?? 'View Cart Map',
                        onPressed: _navigateToMapScreen,
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 200,
                      child: SimpleButton(
                        icon: Icons.help,
                        text: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                        onPressed: () {
                          _resetInactivityTimer();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: GestureDetector(
                  onTap: () {
                    _resetInactivityTimer();
                    Navigator.of(context).push(MaterialPageRoute(builder: (context) => SettingsPage()));
                  },
                  child: const Icon(Icons.settings, color: Colors.white, size: 40),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// SimpleButton and CustomNumericKeyboard remain unchanged; included for completeness
class SimpleButton extends StatelessWidget {
  final IconData? icon;
  final String text;
  final VoidCallback onPressed;

  const SimpleButton({super.key, required this.text, required this.onPressed, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10, offset: const Offset(4, 4))],
        gradient: LinearGradient(colors: [Colors.blue.shade800, Colors.blue.shade700], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 25),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          minimumSize: const Size.fromHeight(40),
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white, size: 24),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MyAppState extends State<StatefulWidget> {
  void setLocale(Locale locale) {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Container();
  }
}
