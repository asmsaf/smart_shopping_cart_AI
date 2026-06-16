import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'dart:math' as math;
import 'full_screen_media.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'api_service.dart';
import 'version_manager.dart';
import 'main.dart' as globals;
import 'network_connectivity_service.dart';
import 'database_helper.dart';
import 'package:country_flags/country_flags.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:smart_shopping_cart/bluetooth_service.dart';
import 'them_manager.dart';
import 'connectivity_service.dart';
import 'wifi_setting.dart';
import 'checkout_page.dart' as checkout;
import 'inactivity_service.dart';
import 'ad_controller.dart';
import 'manager_barcode_service.dart';
import 'manager_settings_helper.dart';
import 'full_screen_video_player.dart';

Map<String, dynamic>? customerInfo;
double taredWeight=0.0;

class MainAppScreen extends StatefulWidget {
  final ApiService apiService;
  final VersionManager versionManager;
  final ConnectivityService connectivityService; // Add this
  final VoidCallback? onResetInactivityTimer;
  final Function({ // ✅ Callback for navigation
    VoidCallback? resetInactivityTimer,
    BluetoothService? bluetoothService,
    Locale? currentLocale,
    double taringWeight,
    VoidCallback? onPaymentCompleted,
  }) onNavigateToInvoice;
  final bool isActive; // ✅ Know when screen is active
  final void Function(VoidCallback) onBecameActive; // ✅ Add this
  final Function(Locale) onLocaleChange; // ✅ ADD THIS

  const MainAppScreen({
    required this.apiService,
    required this.versionManager,
    required this.connectivityService,
    required this.onNavigateToInvoice,
    required this.onBecameActive, // ✅ Add this
    required this.onLocaleChange, // ✅ ADD THIS
    this.isActive = true,
    this.onResetInactivityTimer,
    super.key,
  });
  
  @override
  _MainAppScreenState createState() => _MainAppScreenState();
}
extension BuildContextExtensions on BuildContext {
  T? findRootAncestorStateOfType<T extends State<StatefulWidget>>() {
    T? result;
    visitAncestorElements((element) {
      if (element is StatefulElement && element.state is T) {
        result = element.state as T;
      }
      return true; // Continue visiting ancestors
    });
    return result;
  }
}
class _MainAppScreenState extends State<MainAppScreen> with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  final BluetoothService _bluetoothService = BluetoothService();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final LoggingService log = LoggingService();
  final DatabaseHelper dbHelper = DatabaseHelper();  
  late NetworkConnectivityService _networkMonitor;
  bool _isDisposed = false;
  int batteryPercentage = 100;
  String currentTime = '';
  Locale _currentLocale = Locale('en', '');
  Timer? _timer;
  
  Timer? _inactivityTimer;
  bool _debugTimerActive = false;
  bool _isServerReady = false;
  Process? _serverProcess;
  double _currentVolume = 70.0;
  bool _isMuted = false;
  double _lastNonZeroVolume = 70.0;
  final FocusNode _inputFocusNode = FocusNode();
  final TextEditingController _inputController = TextEditingController();
  Timer? _debounceTimer;
  bool _isProcessingScan = false;
  String _lastInput = '';
  String _storeLogoPath = '';
  bool _isTaring = false;
  int _tareAttempt = 0;
  
  bool _isRemovalDialogShowing = false; // ADD THIS LINE
  bool _isDialogOpen = false; 
  bool _initialLoadComplete = false;
  bool _justCompletedPayment = false; // ✅ ADD THIS+
  bool _isInitialVolumeSet = false;
  bool _isDialogShowing = false;  
  int _returnGeneration = 0; // Add this

@override
  bool get wantKeepAlive => true; // ✅ Keep alive
 @override
  void initState() {
    super.initState();
    
    widget.connectivityService.addConnectionRestoredListener(_onConnectionRestored);
    
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _isDisposed) return;
      
      await _performInitialLoad();
      // ✅ ADD THIS: Set initial volume to 70%
      await _setVolume(70.0);
      setState(() {
        _isInitialVolumeSet = true;
      });
    });
    
    _bluetoothService.startCartTracking();
    Timer(const Duration(seconds: 5), () {
       _turnOnBlueLED();
    });
    _networkMonitor = NetworkConnectivityService(
      apiService: widget.apiService,
      onNetworkAvailable: _handleNetworkAvailable,
    );
    _networkMonitor.startMonitoring();
    
    _fetchBatteryLevel();
    _startInactivityTimer();
    widget.onBecameActive(_onReturnFromInvoice);
  }
  // ==================== MANAGER BARCODE HANDLING IN MAIN SCREEN ====================


  // ✅ NEW: Centralized initial load method
  Future<void> _performInitialLoad() async {
    if (_initialLoadComplete) {
      print('⏭️ Initial load already complete, skipping');
      return;
    }
    
    print('🚀 Performing initial load...');
    
    widget.connectivityService.updateContext(context);
    
    // LED control - independent
    _turnOnBlueLED();
    
    // Reset timer
    _resetInactivityTimer?.call();
    
    // Focus input
    try {
      _focusInputField();
    } catch (e) {
      print('❌ Error focusing input: $e');
    }
    
    // Preload audio
    try {
      await _preloadAudioFiles();
      print('✅ Audio preloaded');
    } catch (e) {
      print('❌ Error preloading audio: $e');
    }
    
    // Load store logo - CRITICAL
    try {
      await _loadStoreLogo();
      print('✅ Store logo loaded');
    } catch (e) {
      print('❌ Error loading store logo: $e');
    }
    
    _initialLoadComplete = true;
    print('✅ Initial load complete');
  }
  
  void _turnOnBlueLED() async {
    await _setLed('blue', 'on');
  }
  
  @override
  void didUpdateWidget(covariant MainAppScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    
    print('🔄 MainAppScreen didUpdateWidget called');
    print('   Old isActive: ${oldWidget.isActive}');
    print('   New isActive: ${widget.isActive}');
    print('   _initialLoadComplete: $_initialLoadComplete');
    
    // Re-register callback if it changed
    if (!identical(oldWidget.onBecameActive, widget.onBecameActive)) {
      print('🔄 Callback changed, re-registering');
      widget.onBecameActive(_onReturnFromInvoice);
    }
    
    // ✅ Handle becoming active
    if (!oldWidget.isActive && widget.isActive) {
      print('🏠 MainAppScreen became ACTIVE');
      _onScreenBecameActive();
    }
    
    // Handle becoming inactive
    if (oldWidget.isActive && !widget.isActive) {
      print('🏠 MainAppScreen became INACTIVE');
      _onScreenBecameInactive();
    }
    if (oldWidget.isActive != widget.isActive && widget.isActive) {
      print("MainAppScreen became active → (re)starting global inactivity timer");
      _startInactivityTimer();
    }
  }
  
  void _onScreenBecameActive() async {
    print('📱 _onScreenBecameActive called');
    _turnOnBlueLED();
    _focusInputField();
    
    // ✅ Always try to load logo when becoming active
    try {
      await _loadStoreLogo();
      print('✅ Store logo loaded in _onScreenBecameActive');
    } catch (e) {
      print('❌ Error loading store logo in _onScreenBecameActive: $e');
    }
    
    // ✅ If initial load wasn't complete, do it now
    if (!_initialLoadComplete) {
      print('🔄 Initial load not complete, performing now...');
      await _performInitialLoad();
    }
  }
   void _onScreenBecameInactive() {
    print("Deactivating main screen → killing inactivity timer");
    InactivityService().stop();
    //_bagRemovedNotifier.dispose();
    if (!mounted) return;
    setState(() => _debugTimerActive = false);
  }
   void _closeAllDialogs() {
    print('🚪 Closing all dialogs and overlays...');
    
    if (!mounted) return;
    final navigator = Navigator.of(this.context, rootNavigator: true);
    try {
      // 1. Close any showDialog dialogs by popping until we can't anymore
      int popCount = 0;
      while (navigator.canPop() && popCount < 10) {
        navigator.pop();
        popCount++;
        print('   Popped dialog #$popCount');
      }
      
    } catch (e) {
      print('❌ Error closing dialogs: $e');
    }
    
  }

// For operations that return a value
Future<T?> _safeAsync<T>(
  Future<T> Function() operation, {
  required int generation,
  required int Function() getCurrentGeneration,
}) async {
  if (generation != getCurrentGeneration() || !mounted) {
    print('⚠️ Operation cancelled before start (gen: $generation)');
    return null;
  }
  
  try {
    final result = await operation();
    
    if (generation != getCurrentGeneration() || !mounted) {
      print('⚠️ Operation result discarded (gen: $generation)');
      return null;
    }
    
    return result;
  } catch (e) {
    print('❌ Operation failed (gen: $generation): $e');
    return null;
  }
}

// ✅ NEW: For void operations (returns true if completed, false if cancelled)
Future<bool> _safeAsyncVoid(
  Future<void> Function() operation, {
  required int generation,
  required int Function() getCurrentGeneration,
}) async {
  if (generation != getCurrentGeneration() || !mounted) {
    print('⚠️ Operation cancelled before start (gen: $generation)');
    return false;
  }
  
  try {
    await operation();
    
    if (generation != getCurrentGeneration() || !mounted) {
      print('⚠️ Operation completed but discarded (gen: $generation)');
      return false;
    }
    
    return true; // ✅ Success
  } catch (e) {
    print('❌ Operation failed (gen: $generation): $e');
    return false;
  }
}
Future<void> _onReturnFromInvoice() async {
  _returnGeneration++;
  final currentGen = _returnGeneration;
  
  print('🔙 _onReturnFromInvoice() called (gen: $currentGen)');
  
  bool needsBagRemoval = false;

  if (checkout.completeCheckout) {
    print('✅ Returning from COMPLETED payment → skipping bag removal');
  } else {
    print('🔄 Normal return (user pressed back)');
    needsBagRemoval = true;
    /*if (taredWeight >= 0.0) {
      needsBagRemoval = true;
      print('⚖️ Bag was present (taredWeight = $taredWeight) → will show removal dialog');
    } else {
      print('⚖️ No bag was present (taredWeight ≤ 0.05) → skipping removal dialog');
    }*/
  }

  if (needsBagRemoval) {
    if (currentGen != _returnGeneration) {
        print('⚠️ Return cancelled (gen: $currentGen)');
        return;
      }
    _startWeightMonitoring_after_invoice();
    // ✅ Use the void version
    final completed = await _safeAsyncVoid(
      () => _reinitializeAfterNavigation(),
      generation: currentGen,
      getCurrentGeneration: () => _returnGeneration,
    );
    
    if (!completed) {
      print('⚠️ Reinit was cancelled (gen: $currentGen)');
      return; // Operation was cancelled
    }
  } else {
    _focusInputField();
    _resetInactivityTimer();
  }
  // ✅ Final check before setState
  if (currentGen != _returnGeneration || !mounted) {
    print('⚠️ Cannot update state - gen:$currentGen, mounted:$mounted');
    return;
  }
  if (!mounted) return;
  // Always reset for the next customer
  setState(() {
    _isScaleTared = false;
    taredWeight = 0.0;
    // checkout.completeCheckout = false; // uncomment if you use the global flag
  });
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
      //_isCalibrating = false;
      _isRemovalDialogShowing = false;
    });
  }
  
  // Multiple delayed refocus attempts with longer delays
  Future.delayed(Duration(milliseconds: 300), () {
    if (!mounted) return;
    
   //log.log('🔄 First rebuild after connection restored', level: LogLevel.info);
    
    setState(() {
      // Force complete rebuild
    });
    
    // Clear focus
    FocusScope.of(context).unfocus();
  });
  
  Future.delayed(Duration(milliseconds: 600), () {
    if (!mounted) return;
    
   //log.log('🔄 Second rebuild and refocus attempt', level: LogLevel.info);
    
    setState(() {
      // Another rebuild to ensure keyboard is fresh
    });
    
    // Refocus input field
    _focusInputField();
  });
  
  Future.delayed(Duration(milliseconds: 1000), () {
    if (!mounted) return;
    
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



// NEW METHOD: Reset scale by asking user to remove bag
Future<void> _resetScaleWithUserPrompt() async {
  
    print('🔄 Starting scale reset process...');
    print('   Showing remove bag dialog...');
    
    // Step 1: Ask user to remove bag
    if(taredWeight<0.005)
    {
      try{
      _playAudio('thank_you_for_shopping_goodbye_audio');
       await _setLed('blue', 'on');
      _showLoadingDialog(
        AppLocalizations.of(context)?.translate('wait') ?? 'WAITING..'
      );
      await Future.delayed(Duration(seconds: 2));
      const serverUrl = 'http://localhost:8001/tare';
    
      print('📡 Sending tare request to: $serverUrl');
      
      final response = await http.post(
        Uri.parse(serverUrl),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ).timeout(Duration(seconds: 5));

      // Close loading dialog
    if (mounted) {
        final navigator = Navigator.of(context, rootNavigator: true);
        if (navigator.canPop()) {
          navigator.pop();
        }
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        bool isSuccess = (data['success'] == true) || (data['status'] == 'success');
        
        if (isSuccess) {
          if (!mounted) return;
          setState(() {
            _isScaleTared = false;
            taredWeight = 0.0;
          });
          print('✅ Scale reset successful!');
          print('   _isScaleTared: $_isScaleTared');
          print('   taredWeight: $taredWeight');
        } else {
          throw Exception('Reset failed');
        }
      } else {
        throw Exception('HTTP ${response.statusCode}');
      }
      } catch (e) {
        print('💀 Scale reset error: $e');
        // Even if reset fails, mark as not tared
        if (!mounted) return;
        if (mounted) {
          setState(() {
            _isScaleTared = false;
          });
        }
        
      if (mounted) {
          final navigator = Navigator.of(context, rootNavigator: true);
          if (navigator.canPop()) {
            navigator.pop();
          }
        }
      }
    }else if(taredWeight>0.005){
      try {
        bool? shouldRemove = await _showRemoveBagDialog();
        await _setLed('blue', 'on');
        print('   User response: $shouldRemove');
        
        if (shouldRemove != true) {
          // User cancelled, mark as not tared so next operation can work
          if (!mounted) return;
          setState(() {
            _isScaleTared = false;
          });
          print('⚠️ User cancelled scale reset');
          return;
        }
        
        // Step 2: Show loading dialog
        _showLoadingDialog(
          AppLocalizations.of(context)?.translate('wait') ?? 'WAITING..'
        );
        
        // Step 3: Wait a moment for user to remove bag
        print('⏳ Waiting for user to remove bag...');
        await Future.delayed(Duration(seconds: 2));

        const serverUrl = 'http://localhost:8001/tare';
        
        print('📡 Sending tare request to: $serverUrl');
        
        final response = await http.post(
          Uri.parse(serverUrl),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ).timeout(Duration(seconds: 5));

        // Close loading dialog
      if (mounted) {
          final navigator = Navigator.of(context, rootNavigator: true);
          if (navigator.canPop()) {
            navigator.pop();
          }
        }

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          bool isSuccess = (data['success'] == true) || (data['status'] == 'success');
          
          if (isSuccess) {
            if (!mounted) return;
            setState(() {
              _isScaleTared = false;
              taredWeight = 0.0;
            });
            print('✅ Scale reset successful!');
            print('   _isScaleTared: $_isScaleTared');
            print('   taredWeight: $taredWeight');
          } else {
            throw Exception('Reset failed');
          }
        } else {
          throw Exception('HTTP ${response.statusCode}');
        }
        
      } catch (e) {
        print('💀 Scale reset error: $e');
        // Even if reset fails, mark as not tared
        if (!mounted) return;
        if (mounted) {
          setState(() {
            _isScaleTared = false;
          });
        }
        
      if (mounted) {
          final navigator = Navigator.of(context, rootNavigator: true);
          if (navigator.canPop()) {
            navigator.pop();
          }
        }
      }
  }
}
double _currentWeight_taring=0.0;
bool _shouldMonitorWeightForRemoval = false;
Timer? _weightCheckTimer;

void _startWeightMonitoring_after_invoice() {
  // ──────────────────────────────────────────────
  // MOST IMPORTANT FIX: Re-enable monitoring every time this is called
  // (called whenever we detect a bag needs to be removed)
  // ──────────────────────────────────────────────
  _shouldMonitorWeightForRemoval = true;

  _weightCheckTimer?.cancel(); // Prevent overlapping timers

  _weightCheckTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
    if (!mounted || _isDisposed) {
      timer.cancel();
      return;
    }

    // Stop polling once removal is no longer needed (dialog closed)
    if (!_shouldMonitorWeightForRemoval) {
      timer.cancel();
      return;
    }

    try {
      final response = await http
          .get(Uri.parse('http://localhost:8001/weight'))
          .timeout(const Duration(milliseconds: 1000));

      if (response.statusCode == 200 && mounted) {
        final data = json.decode(response.body);
        final weight = (data['weight'] as num?)?.toDouble() ?? 0.0;
        if (!mounted) return;
        setState(() {
          _currentWeight_taring = weight + taredWeight;
        });

        final bool nowRemoved = _currentWeight_taring < 0.005;

        // Only notify when the value actually changes (optimization)
        if (nowRemoved != _bagRemovedNotifier.value) {
          _bagRemovedNotifier.value = nowRemoved;
          print('Bag removal status changed → nowRemoved = $nowRemoved '
              '(weight: ${_currentWeight_taring.toStringAsFixed(3)} kg)');
        }
      }
    } catch (e) {
      // Silent fail for network issues
    }
  });
}

final ValueNotifier<bool> _bagRemovedNotifier = ValueNotifier<bool>(false);
Future<bool?> _showRemoveBagDialog() async {
  
  _playAudio('remove_bag_title_audio');
  

  // Optional defensive reset (prevents stale 'true' value)
  _bagRemovedNotifier.value = false;
  // ✅ Store navigator before showing dialog
  final NavigatorState? navigator = mounted ? Navigator.of(context) : null;
  if (navigator == null) {
    print('❌ Cannot show dialog - no navigator');
    return false;
  }
  return navigator.push<bool>(
    DialogRoute(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.5),
      builder: (BuildContext dialogContext) {
        return ValueListenableBuilder<bool>(
          valueListenable: _bagRemovedNotifier,
          builder: (context, bagRemoved, child) {
            if (bagRemoved) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                // ✅ Use stored navigator, check if it can still pop
                if (navigator.mounted && navigator.canPop()) {
                  print('✅ Auto-detected bag removal → closing dialog');
                  navigator.pop(true);
                }
              });
            }

          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: Container(
              width: MediaQuery.of(context).size.width * 0.3,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    ThemeManager.instance.getColor(
                        'dialog.removal.container.background.gradient.startColor'),
                    ThemeManager.instance.getColor(
                        'dialog.removal.container.background.gradient.endColor'),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 30,
                      offset: const Offset(0, 15)),
                ],
                border: Border.all(color: Colors.white.withOpacity(0.2), width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withOpacity(0.3), width: 2),
                    ),
                    child: const Icon(
                      Icons.remove_shopping_cart_outlined,
                      color: Colors.white,
                      size: 60,
                    ),
                  ),
                  const SizedBox(height: 30),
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
                  const CircularProgressIndicator(color: Colors.white, strokeWidth: 6),
                ],
              ),
            ),
          );
        },
      );
    },
   ),
  ).then((value) {
    // ──────────────────────────────────────────────
    // STOP MONITORING AFTER DIALOG IS CLOSED
    // ──────────────────────────────────────────────
    _shouldMonitorWeightForRemoval = false;
    _weightCheckTimer?.cancel();

    // Reset notifier only if removal was not confirmed
    if (value != true) {
      _bagRemovedNotifier.value = false;
    }

    print('Remove bag dialog closed (result: $value) → monitoring stopped');
    return value ?? false;
  });
}

 Future<void> _tareLoadCell1() async {
  const int maxRetries = 25;
  const Duration timeout = Duration(seconds: 5);
  if (!mounted) return;
  setState(() {
    _isTaring = true;
    _tareAttempt = 0;
  });

  try {
    const serverUrl = 'http://localhost:8001/tare';

    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      if (!mounted) return;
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
            if (!mounted) return;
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
    if (!mounted) return;
    if (mounted) {
      setState(() {
        _isTaring = false;
        _tareAttempt = 0;
      });
    }
  }
}
Future<void> _loadStoreLogo() async {
  // ✅ REMOVED connectivity check - this loads from LOCAL storage, not internet!
  // The logo file is already downloaded and stored locally
  
  print('🖼️ _loadStoreLogo() called');

  try {
    final db = await dbHelper.database;
    final result = await db.rawQuery('''
      SELECT s.logoFileName 
      FROM tblStore s
      JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
      WHERE sc.cartCode = ?
    ''', [globals.cartSerialNumber]);
    
    print('   Query result: $result');
    print('   Cart serial number: ${globals.cartSerialNumber}');
    
    if (result.isNotEmpty) {
      final logoFileName = result.first['logoFileName'] as String?;
      print('   Logo filename from DB: $logoFileName');
      
      if (logoFileName != null && logoFileName.isNotEmpty) {
        final appDir = Directory(Directory.current.path);
        final String appDirPath = appDir.path;
        final logoPath = '$appDirPath/drovver/images/$logoFileName';
        
        print('   Looking for logo at: $logoPath');
        
        if (await File(logoPath).exists()) {
          print('   ✅ Logo file exists!');
          if (!mounted) return;
          setState(() {
            _storeLogoPath = logoPath;
          });
          print('   ✅ Logo path set: $_storeLogoPath');
        } else {
          print('   ❌ Logo file NOT found at: $logoPath');
          
          // ✅ Try to list available files in directory for debugging
          final imagesDir = Directory('$appDirPath/drovver/images');
          if (await imagesDir.exists()) {
            final files = await imagesDir.list().toList();
            print('   Available files in images directory:');
            for (var file in files) {
              print('      - ${file.path}');
            }
          } else {
            print('   ❌ Images directory does not exist: ${imagesDir.path}');
          }
        }
      } else {
        print('   ⚠️ Logo filename is null or empty');
      }
    } else {
      print('   ⚠️ No result from DB or widget not mounted');
      print('   Result isEmpty: ${result.isEmpty}');
      print('   mounted: $mounted');
    }
  } catch (e, stackTrace) {
    print('❌ Error loading store logo: $e');
    print('   Stack trace: $stackTrace');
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
    
    InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
      try {
        if (!_inputFocusNode.hasFocus) {
          FocusScope.of(context).requestFocus(_inputFocusNode);
         //log.log('Input field focused', level: LogLevel.debug);
        }
      } catch (e) {
       //log.log('Error focusing input field: $e', level: LogLevel.error);
      }
    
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
  Future<void> _closeAdIfShowing() async {
    // Assuming adIsShowing is a bool field in the State class
    if (!adIsShowing || !mounted) {
      return;
    }

    print("Scan detected while ad is showing → closing ad first");

    adIsShowing = false;

    final completer = Completer<void>();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        completer.complete();
        return;
      }

      try {
        Navigator.of(context, rootNavigator: true).popUntil(
          (route) => route.settings.name != 'full_screen_ad',
        );
        print("Ad route successfully closed before processing scan");
      } catch (e) {
        print("Error while closing ad: $e");
      }

      completer.complete();
    });

    await completer.future;

    // Small delay helps prevent navigation glitches in some cases
    await Future.delayed(const Duration(milliseconds: 80));
  }
 void _onInputSubmitted(String input) async {
  InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      await Future.delayed(const Duration(milliseconds: 80));
    } 
  if (_isProcessingScan || _isDialogOpen || input.trim().isEmpty) {
    _inputController.clear();
    return;
  }
  
  print('📥 Processing input: $input');
  
  _isProcessingScan = true;
  _lastInput = input;
  _inputController.clear();

  try {
    final cleanInput = input.trim();
    
    // ✅ Check if it's a manager barcode FIRST (starts with 999)
    
    if (cleanInput.startsWith('999')) {
        _onManagerBarcodeScanned(cleanInput);
        return;  // ✅ Exit early for manager barcodes
    }

    // ✅ Check connectivity for customer lookup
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
    
    final cleanedInput = cleanInput.replaceAll(RegExp(r'[^0-9]'), '');
    final bool isPhoneNumber = cleanedInput.length == 10;
    
    // ✅ Try exact match first
    var customer = await widget.apiService.fetchCustomer(
      cellNo: isPhoneNumber ? cleanedInput : null,
      loyaltyCode: !isPhoneNumber ? cleanedInput : null,
    );
    
    // ✅ If no exact match and it's a loyalty code (not phone), try partial match
    if (customer == null && !isPhoneNumber && cleanedInput.length >= 4) {
      print('⚠️ Exact match failed, trying partial/fuzzy match...');
      customer = await _findCustomerByPartialLoyalty(cleanedInput);
    }
    
    if (customer != null && mounted) {
      customerInfo = customer;
      _isProcessingScan = false;
      _navigateToInvoiceList();
    } else {
      _playAudio('customer_not_found_audio');
      
      // ✅ Show retry option for short/incomplete scans
      if (!isPhoneNumber && cleanedInput.length < 8) {
         _showMessage(
          AppLocalizations.of(context)?.translate('customer_not_found') ?? 
          'Customer not found',
          isError: false,
        );
      } else {
        _showMessage(
          AppLocalizations.of(context)?.translate('customer_not_found') ?? 
          'Customer not found',
          isError: false,
        );
      }
    }
  } catch (e) {
    _playAudio('error_audio');
    _showMessage(
      AppLocalizations.of(context)?.translate('error') ?? 'Error: $e',
      isError: true,
    );
    print('❌ Error: $e');
  } finally {
    _isProcessingScan = false;
    if (!_isDialogOpen) {
      _focusInputField();
    }
  }
}

// ✅ Helper: Find customer by partial loyalty code
Future<Map<String, dynamic>?> _findCustomerByPartialLoyalty(String partialCode) async {
  try {
    // Try with leading zeros (common barcode issue)
    if (partialCode.length < 13) {
      final paddedCode = partialCode.padLeft(13, '0');
      var customer = await widget.apiService.fetchCustomer(loyaltyCode: paddedCode);
      if (customer != null) {
        print('✅ Found with padding: $paddedCode');
        return customer;
      }
    }
    
    // Try searching similar codes (requires API support)
    var customers = await widget.apiService.searchCustomersByLoyaltyPattern(partialCode,globals.storeCode!);
    
    if (customers != null && customers.isNotEmpty) {
      if (customers.length == 1) {
        print('✅ Found single match');
        return customers[0];
      } else {
        print('⚠️ Multiple matches found: ${customers.length}');
        return await _showCustomerSelectionDialog(customers);
      }
    }
    
    return null;
  } catch (e) {
    print('❌ Error in partial search: $e');
    return null;
  }
}



// ✅ Dialog: Select from multiple matches
Future<Map<String, dynamic>?> _showCustomerSelectionDialog(List<Map<String, dynamic>> customers) async {
  if (!mounted) return null;
  
  _isDialogOpen = true;
  
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (BuildContext context) {
      return AlertDialog(
        title: Text('Multiple Customers Found'),
        content: Container(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: customers.length,
            itemBuilder: (context, index) {
              final customer = customers[index];
              return Card(
                child: ListTile(
                  title: Text(customer['name'] ?? 'Unknown'),
                  subtitle: Text(
                    'Loyalty: ${customer['loyaltyCode']}\n'
                    'Phone: ${customer['cellNo'] ?? 'N/A'}',
                  ),
                  onTap: () => Navigator.of(context).pop(customer),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child: Text('Cancel'),
          ),
        ],
      );
    },
  ).then((result) {
    _isDialogOpen = false;
    return result;
  });
}

// ✅ Dialog: Manual entry
Future<void> _showManualEntryDialog() async {
  if (!mounted) return;
  final navigator = Navigator.of(this.context, rootNavigator: true);
  _isDialogOpen = true;
  final TextEditingController manualController = TextEditingController();
  
  return showDialog(
    context: context,
    builder: (BuildContext context) {
      return AlertDialog(
        title: Text('Enter Loyalty Code or Phone'),
        content: TextField(
          controller: manualController,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Loyalty Code / Phone Number',
            hintText: 'Enter manually',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              navigator.pop();
              _isDialogOpen = false;
              _focusInputField();
            },
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final input = manualController.text.trim();
              navigator.pop();
              _isDialogOpen = false;
              if (input.isNotEmpty) {
                _onInputSubmitted(input);
              } else {
                _focusInputField();
              }
            },
            child: Text('Submit'),
          ),
        ],
      );
    },
  ).then((_) {
    _isDialogOpen = false;
    manualController.dispose();
  });
}

void _showMessage(String message, {bool isError = false}) {
  if (!mounted) return;
  if (_isDialogShowing) {
      debugPrint('Dialog already showing, ignoring new scan');
      return;
    }

    _isDialogShowing = true;
    final navigator = Navigator.of(this.context, rootNavigator: true);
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
        if (!mounted) return;
        if (navigator.canPop()) {
          navigator.pop();
        }
      });
      
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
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
              /*Container(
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
              ),*/
            ],
          ),
        ),
      );
    },
  );
   _isDialogShowing = false;
}
Future<void> _showManagerSettingsDialog() async {
  if (_isDisposed || !mounted) {
    return;
  }

  // ✅ SOLUTION 3: Set all protective measures
  _isDialogOpen = true;
  _inputFocusNode.unfocus();
  _inputController.clear();
  
  setState(() {
    _isRemovalDialogShowing = true;
  });
  final navigator = Navigator.of(this.context, rootNavigator: true);
  try {
    await showGeneralDialog(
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
                            onTap: () async {
                              _resetInactivityTimer();
                              if (_isDisposed || !mounted) return;
                              
                              setState(() {
                                _isRemovalDialogShowing = false;
                              });
                              
                              navigator.pop(context);
                              
                              // Navigate to WiFi settings
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => WifiSettingPage(),
                                ),
                              );
                              
                              // ✅ After returning from WiFi settings, reset flags
                              if (mounted && !_isDisposed) {
                                _isDialogOpen = false;
                                _inputController.clear();
                                await Future.delayed(Duration(milliseconds: 100));
                                _focusInputField();
                              }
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
                        
                        navigator.pop(context);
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
  } finally {
    // ✅ SOLUTION 3: Reset all protective measures after dialog closes
    if (mounted && !_isDisposed) {
      _isDialogOpen = false;
      _isRemovalDialogShowing = false;
      _inputController.clear();
      await Future.delayed(Duration(milliseconds: 100));
      _focusInputField();
    }
  }
}
void _showVersionDialog() async{
  // Get app version - you'll need to add package_info_plus to your pubspec.yaml
  // For now, I'll use a placeholder. Replace with actual version retrieval
  String currentVersion = await dbHelper.getSoftwareVersion(); // Replace with actual version from PackageInfo
  if (_isDialogShowing) {
      debugPrint('Dialog already showing, ignoring new scan');
      return;
    }

    _isDialogShowing = true;
    final navigator = Navigator.of(this.context, rootNavigator: true);
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (BuildContext dialogContext) {
      // Auto-close after 3 seconds
      
      Future.delayed(Duration(seconds: 3), () {
        // Only pop if THIS dialog's context is still valid/mounted
        if (dialogContext.mounted) {
          Navigator.of(dialogContext).pop();  // 👈 scoped to dialog only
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
  _isDialogShowing = false;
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
  final navigator = Navigator.of(this.context, rootNavigator: true);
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
                            navigator.pop(context);
                            navigator.pop(parentContext);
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
                      navigator.pop(context);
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
  Future<void> _setLed(String color, String state) async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/$color/$state'))
        .timeout(const Duration(milliseconds: 800));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('✅ LED $color $state: $data');
      
      if (mounted && !_isDisposed) {
        setState(() {
          // update your state variables here
        });
      }
    } else {
      print('❌ HTTP Error ${response.statusCode} for $color/$state');
    }
  } catch (e) {
    print('❌ Error $color/$state: $e');
  }
}
  bool _isScaleTared = false; // Track if scale is currently tared
  void _navigateToInvoiceList() async {
  bool isLoadingDialogShowing = false;
  try {
    // Quick check before proceeding
    //bool hasConnection = await widget.connectivityService.quickCheck();
    //if (!hasConnection) {
    //  _showNoConnectionMessage();
    //  return;
    //}

    // Show confirmation dialog for placing personal items
    if (_isDialogShowing) {
      return;  // Do nothing, ignore the scan
    }
    _isDialogShowing = true;

    bool? shouldContinue = await _showPlaceItemsDialog();
     if (shouldContinue == null) 
     {
        _isDialogShowing=false;
         return;
     }
    
    if (shouldContinue != true) {
      
      return;
    }
   

    _showLoadingDialog(
      AppLocalizations.of(context)?.translate('wait') ?? 'WAITING'
    );
    isLoadingDialogShowing = true;

    // Always tare when navigating to invoice
    await _tareLoadCell1();
    
    await _setLed('blue','off');
    await _setLed('red','off');
    await _setLed('green','off');
    
    
    // Close loading dialog safely
    if (isLoadingDialogShowing && mounted) {
      final navigator = Navigator.of(context, rootNavigator: true);
      if (navigator.canPop()) {
        navigator.pop();
      }
      isLoadingDialogShowing = false;
    }

    final currentLocale = Localizations.localeOf(context);
    
    print('📄 Switching to InvoiceList (Scale is tared: $_isScaleTared)');
    
    // ✅ Call callback to switch screen
    widget.onNavigateToInvoice(
      resetInactivityTimer: () {
        // This closure captures the MainAppScreen context/state
        if (mounted) {
          _resetInactivityTimer();   // ← call the real one
        }
      },
      bluetoothService: _bluetoothService,
      currentLocale: currentLocale,
      taringWeight: taredWeight,
      onPaymentCompleted: () {
        // This gets called when payment is done
        
      },
      
    );
    
    print('✅ Switched to InvoiceList');
    
    // ❌ REMOVE ALL CODE BELOW THIS LINE!
    // The following lines run IMMEDIATELY, not when user returns!
    // They interfere with the return logic in didUpdateWidget()
    
    // print('🔙 User returned from InvoiceList');  ← DELETE THIS
    // await _reinitializeAfterNavigation();        ← DELETE THIS
    
  } catch (e) {
    _showErrorDialog('Failed to proceed: $e');
  } finally {
    if (isLoadingDialogShowing && mounted) {
      try {
        final navigator = Navigator.of(context, rootNavigator: true);
        if (navigator.canPop()) {
          navigator.pop();
        }
      } catch (_) {}
    }
  }
}

Future<bool?> _showPlaceItemsDialog() {
  
  _playAudio('place_items_message_audio');
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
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
                      onTap: () => {Navigator.of(context).pop(true),_isDialogShowing=false},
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
    if (!mounted || _isDisposed) {
      print('⚠️ Cannot reinitialize - disposed:$_isDisposed mounted:$mounted');
      return;
    }
    
    print('♻️ Reinitializing main screen after navigation...');
    print('   Current _isScaleTared: $_isScaleTared');
    
    // ✅ CRITICAL: Reset scale if it was tared
    if (_isScaleTared) {
      print('⚖️ Scale WAS tared - showing reset prompt...');
      await _resetScaleWithUserPrompt();
    } else {
      print('⚖️ Scale was NOT tared - skipping reset');
    }
    
    // Wait for animations to complete
    await Future.delayed(Duration(milliseconds: 300));
    
    if (!mounted) return;
    
    setState(() {
      // Reset all dialog/processing states
      _isProcessingScan = false;
      _isRemovalDialogShowing = false;
      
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
  final navigator = Navigator.of(this.context, rootNavigator: true);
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
                  onPressed: () => navigator.pop(),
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
                onPressed: () => {_showHelpVideo(),_resetInactivityTimer(), _focusInputField()}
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
// Add this method in _MainAppScreenState
void _showHelpVideo() {
  _resetInactivityTimer?.call(); // Keep session alive
  final appDir = Directory(Directory.current.path);
  final String appDirPath = appDir.path;
  final String videoPath = '$appDirPath/drovver/images/help/help.mp4';
  
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => FullScreenVideoPlayer(
        videoPath: videoPath,
       
      ),
    ),
  ).then((_) {
    // Optional: Refresh UI when returning from video
    if (mounted) {
      setState(() {});
      _resetInactivityTimer?.call();
    }
  });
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

  Future<void> _setVolume(double volume, {bool playSound = true}) async { // ✅ Add parameter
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
    
    // ✅ FIXED: Only play ding if it's a manual change AND volume > 0
    if (playSound && volume > 0 && _isInitialVolumeSet) {
      _playAudio('bell_test_audio');
    }
    } catch (e) {
      print('Error setting volume: $e');
    }
  }

  Future<void> _toggleMute() async {
  try {
    if (_isMuted) {
      await _setVolume(_lastNonZeroVolume); // ✅ Will play sound (default playSound=true)
    } else {
      await _setVolume(0.0, playSound: false); // ✅ Don't play sound when muting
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
             print('Audio file not found: $fullPath');
        return;
      }

      await _audioPlayer.stop();
      await Future.delayed(const Duration(milliseconds: 50));
      
      await _audioPlayer.setPlayerMode(PlayerMode.mediaPlayer);
      await _audioPlayer.setSource(DeviceFileSource(fullPath));
      await Future.delayed(const Duration(milliseconds: 200));
      
      Duration? duration;
      try {
        duration = await _audioPlayer.getDuration();
         print('Audio duration: $duration');
       //log.log('Audio duration: $duration', level: LogLevel.debug);
      } catch (e) {
         print('Could not get duration: $e');
       //log.log('Could not get duration: $e', level: LogLevel.debug);
        duration = const Duration(milliseconds: 500);
      }
      
      await _audioPlayer.resume();
      print('Audio started, waiting for completion');
     //log.log('Audio started, waiting for completion', level: LogLevel.info);
      
      if (duration != null) {
        await Future.delayed(duration + const Duration(milliseconds: 500));
      } else {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      print('Audio should be completed now');
     //log.log('Audio should be completed now', level: LogLevel.info);
      
    } catch (e) {
      print('Audio error: $e');
     //log.log('Audio error: $e', level: LogLevel.error);
    } finally {
      _isPlayingAudio = false;
    }
  }

  // Enhanced Volume Slider - Center Screen with Black Background (Remove close button)
  void _showVolumeSlider(BuildContext context) {
  _resetInactivityTimer();
  _playAudio('volume_control_audio');
  // ✅ ADD: Track if slider is being actively dragged
  bool _isDragging = false;
  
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
          height: 325,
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
                    divisions: 20,
                    label: '${_currentVolume.round()}%',
                    activeColor: Colors.white,
                    inactiveColor: Colors.grey.shade600,
                    thumbColor: Colors.white,
                    
                    // ✅ When user starts dragging
                    onChangeStart: (value) {
                      _isDragging = true;
                    },
                    
                    // ✅ While dragging - just update UI, no sound
                    onChanged: (value) {
                      setState(() {
                        _currentVolume = value;
                        _isMuted = value == 0.0;
                      });
                      if (mounted) this.setState(() {});
                    },
                    
                    // ✅ When user releases - apply volume and play ding
                    onChangeEnd: (value) {
                      _isDragging = false;
                      _setVolume(value); // This will play the ding sound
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
    /*if (!widget.connectivityService.ensureConnectivity()) {
      return; // Block operation if no internet
    }*/
    _playAudio('select_language_audio');
    _resetInactivityTimer();
    try {
      final db = await dbHelper.database;
      final languages = await db.query('tblLanguage');
      final navigator = Navigator.of(this.context, rootNavigator: true);
      showDialog(
        context: context,
        barrierColor: Colors.black54,
        builder: (BuildContext context) {
          // Calculate dynamic height
          final double titleHeight = 60;       // Title + spacing
          final double itemHeight = 65;        // Each language item (ListTile + margin)
          final double padding = 60;           // Top + bottom padding
          final double maxHeight = MediaQuery.of(context).size.height * 0.7; // Max 70% of screen

          final double calculatedHeight = titleHeight + padding + (itemHeight * languages.length);
          final double dialogHeight = calculatedHeight.clamp(200, maxHeight); // Min 200, max 70% screen

          return Dialog(
            backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Container(
              width: 500,
              height: dialogHeight, // ✅ Dynamic height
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
                  const SizedBox(height: 20),
                  Expanded(
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: languages.length,
                      itemBuilder: (context, index) {
                        final lang = languages[index];
                        final countryCode = lang['countryCodeDomain'] as String;
                        final description = lang['description'] as String;

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          child: ListTile(
                            onTap: () {
                              _changeLanguage(Locale(countryCode, ''));
                              navigator.pop(context);
                            },
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: CountryFlag.fromCountryCode(
                                getCountryCode(countryCode).toUpperCase(),
                                height: 25,
                                width: 40,
                              ),
                            ),
                            title: Text(
                              _getNativeLanguageName(countryCode),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            tileColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          ),
                        );
                      },
                    ),
                  ),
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
     InactivityService().stop();
     widget.connectivityService.removeConnectionRestoredListener(_onConnectionRestored);
    _debounceTimer?.cancel();
    _inputController.dispose();
    _inputFocusNode.dispose();
    _isDisposed = true;
    _audioPlayer.dispose();
    _timer?.cancel();
    _weightCheckTimer?.cancel();
    _bagRemovedNotifier.dispose();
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

  void _startInactivityTimer() async {
    // Avoid duplicate timers
    InactivityService().stop();

    int minutes = 5; // fallback

    // Fetch real value if possible
    if (widget.connectivityService.isConnected) {
      widget.apiService.getStoretimeDelayAds(globals.cartSerialNumber!).then((delay) {
        if (delay != null && delay > 0) minutes = delay;
        _actuallyStartTimer(minutes);
      }).catchError((e) {
        print("Failed to fetch ad delay: $e → using default");
        _actuallyStartTimer(minutes);
      });
    } else {
      _actuallyStartTimer(minutes);
    }
  }
  void _actuallyStartTimer(int minutes) {
    InactivityService().start(
      Duration(minutes: minutes),
      () {
        if (mounted && !adIsShowing) {
          print("Global inactivity timeout → showing ad from MainAppScreen");
          _fetchAndDisplayMedia();
        }
      },
    );
  }

OverlayEntry? _currentAdOverlay;
bool _isFetchingAd = false; // prevents duplicate calls

Future<void> _fetchAndDisplayMedia() async {
  if (!mounted) return;

  if (adIsShowing || _isFetchingAd) {
    print("Ad fetch skipped – already showing or fetching in progress");
    return;
  }

  _isFetchingAd = true;
  adIsShowing = true;

  print("Global inactivity timeout → attempting to show ad (Overlay mode)");

  final wasTimerActive = InactivityService().isActive;
  print("Timer state before fetch: isActive = $wasTimerActive");

  if (!wasTimerActive) {
    print("Timer inactive → proceeding anyway (possible reset noise)");
  }

  // Server readiness
  if (!_isServerReady) {
    await _startFlaskServer();
    int attempts = 0;
    const maxAttempts = 5;
    while (!_isServerReady && attempts < maxAttempts && mounted) {
      await Future.delayed(const Duration(seconds: 1));
      await _checkServerAvailability();
      attempts++;
    }
    if (!_isServerReady) {
      print("Server failed to become ready in time");
      _cleanupAfterAdAttempt();
      return;
    }
  }

  final url = Uri.parse('http://localhost:5000/ads');

  try {
    final response = await http
        .get(url)
        .timeout(const Duration(seconds: 6));

    if (!mounted) return;

    if (response.statusCode != 200) {
      print("Failed to fetch ad: HTTP ${response.statusCode}");
      return;
    }

    final data = json.decode(response.body);
    final imageUrl = data['image_url'] as String?;

    if (imageUrl == null || imageUrl.isEmpty) {
      print("No valid image_url received");
      return;
    }

    print("Showing full-screen ad via Overlay: $imageUrl");

    // Small delay to reduce race with recent activity
    await Future.delayed(const Duration(milliseconds: 400));

    // Final safety check
    if (!adIsShowing || !mounted) {
      print("Ad display cancelled – state changed during delay");
      return;
    }

    // Create and insert OverlayEntry
    _currentAdOverlay = OverlayEntry(
      builder: (context) => FullScreenMedia(
        imageUrl: imageUrl,
        refreshInterval: const Duration(minutes: 2), // Adjust as needed
        onAdShown: () {
          print("Ad fully visible (Overlay)");
        },
        onAdClosed: () {
          print("Ad closed via callback");
          _cleanupAfterAdAttempt();
        },
      ),
    );
    showAdOverlay(_currentAdOverlay!);
    // Insert into the current Overlay
    Overlay.of(context).insert(_currentAdOverlay!);

    print("OverlayEntry inserted successfully");
  } catch (e) {
    print("Error during ad fetch/display: $e");
  } finally {
    _isFetchingAd = false;
    // Note: adIsShowing remains true until explicitly closed
  }
}

// Cleanup method – call this when closing the ad manually or via callback
void _cleanupAfterAdAttempt() {
  if (_currentAdOverlay != null) {
    _currentAdOverlay!.remove();
    _currentAdOverlay = null;
  }
  if (mounted) {
    adIsShowing = false;
  }

  // Restart timer
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      _resetInactivityTimer();
    }
  });
}

// Protect reset while ad is showing
void _resetInactivityTimer() {
  

  //print("Resetting inactivity timer");
  _inactivityTimer?.cancel();
  _inactivityTimer = null;

  // Only pop if we believe an ad might still be there
  if (mounted) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || adIsShowing) return;
      try {
        Navigator.of(context, rootNavigator: true).popUntil((route) {
          return route.settings.name != 'full_screen_ad';
        });
      } catch (e) {
        // silent catch
      }
    });
  }

  _startInactivityTimer();
  widget.onResetInactivityTimer?.call();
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
  //if (!mounted) return;
  
  print('═══════════════════════════════════════');
  print('🌐 CHANGING LANGUAGE');
  print('   From: ${_currentLocale.languageCode}');
  print('   To: ${locale.languageCode}');
  print('═══════════════════════════════════════');
  
  // Update local state
  setState(() {
    _currentLocale = locale;
  });
  print('✅ Local state updated');
  
  // ✅ Use the callback instead of searching for MyApp state
  try {
    print('📞 Calling onLocaleChange callback');
    widget.onLocaleChange(locale);
    print('✅ Callback executed');
    
    // Wait for rebuild
    await Future.delayed(Duration(milliseconds: 300));
    
    // Force local rebuild
    if (mounted) {
      setState(() {});
      print('✅ Local rebuild triggered');
    }
    
    print('═══════════════════════════════════════');
    print('✅ LANGUAGE CHANGE COMPLETE');
    print('═══════════════════════════════════════');
  } catch (e) {
    print('❌ Error calling onLocaleChange: $e');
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
  void setState(VoidCallback fn) {
    if (!_isDisposed && mounted) {
      super.setState(fn);
    }
  }
@override
  Widget build(BuildContext context) {
   super.build(context);
   if (_isDisposed) {
      return Container();
  }
  // Always update context so connectivity service has the latest one
  widget.connectivityService.updateContext(context);
  if (_isDisposed) {
      return Container();
  }
  return Listener(
    onPointerDown: (_) {
      if (mounted && widget.isActive) {
        _resetInactivityTimer();
      }
    },
    onPointerMove: (_) {
      if (mounted && widget.isActive) {
        _resetInactivityTimer();
      }
    },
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
        ],
      ),
    ),
  );
}
  // ==================== MANAGER BARCODE HANDLING IN MAIN SCREEN ====================

Future<void> _onManagerBarcodeScanned(String barcode) async {
  if (!mounted) return;

  print('🔑 Manager barcode detected in MainAppScreen: $barcode');

  String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');

  try {
    final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);

    if (managerData != null) {
      final int managerRole = managerData['role'] ?? 0;

      if (managerRole > 0) {
        // Role > 0 → Open Manager Settings
        ManagerSettingsHelper.instance.showManagerSettingsDialog(
          context: context,
          onClosed: () {
            InactivityService().reset();
            _focusInputField();
          },
        );
      } else {
        // Role 0 → Show message (no weight override in main screen)
        _showMessage(
          AppLocalizations.of(context)?.translate('manager_settings_only') ?? 
          'Access Manager Settings only from shopping screen',
          isError: false,
        );
        _focusInputField();
      }
    } else {
      _showMessage(
        AppLocalizations.of(context)?.translate('invalid_manager_barcode') ?? 
        'Invalid manager barcode',
        isError: true,
      );
       _focusInputField();
    }
  } catch (e) {
    print('Error processing manager barcode: $e');
  }
   _focusInputField();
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