import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'logging_service.dart';
import 'localization.dart';

class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  final Connectivity _connectivity = Connectivity();
  final LoggingService _log = LoggingService();
  
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _connectivityCheckTimer;
  bool _isConnected = false;
  BuildContext? _currentContext;
  bool _isDialogShowing = false;
  bool _isInitialized = false;
  bool get isConnected => _isConnected;
  VoidCallback? _onConnectionRestoredCallback;
  
  // Completer for waiting on connection during initialization
  Completer<bool>? _connectionCompleter;
  
  // NEW: List of runtime callbacks for when connection is restored
  final List<VoidCallback> _runtimeCallbacks = [];
  
  // Initialize with context
  void initialize(BuildContext context, {VoidCallback? onConnectionRestored}) {
    _currentContext = context;
    _isInitialized = true;
    _onConnectionRestoredCallback = onConnectionRestored;
    _log.log('ConnectivityService initialized', level: LogLevel.info);
  }

  // NEW: Register a callback for connection restored (for runtime use)
  void addConnectionRestoredListener(VoidCallback callback) {
    if (!_runtimeCallbacks.contains(callback)) {
      _runtimeCallbacks.add(callback);
      _log.log('Added connection restored listener', level: LogLevel.info);
    }
  }

  // NEW: Remove callback
  void removeConnectionRestoredListener(VoidCallback callback) {
    _runtimeCallbacks.remove(callback);
    _log.log('Removed connection restored listener', level: LogLevel.info);
  }

  // Update context when navigating
  void updateContext(BuildContext context) {
    _currentContext = context;
    //_log.log('Context updated', level: LogLevel.debug);
  }

  // Check connectivity status
  Future<bool> checkConnectivity() async {
    try {
      final result = await _connectivity.checkConnectivity();
      _isConnected = await _hasInternetConnection(result);
      _log.log('Connectivity check: $_isConnected', level: LogLevel.info);
      return _isConnected;
    } catch (e) {
      _log.log('Error checking connectivity: $e', level: LogLevel.error);
      _isConnected = false;
      return false;
    }
  }

  // Actually test internet connectivity
  Future<bool> _hasInternetConnection(List<ConnectivityResult> results) async {
  if (results.contains(ConnectivityResult.none) || results.isEmpty) {
    return false;
  }

  // DNS-based test (using your domain)
  final lookupFutures = [
    InternetAddress.lookup('api.aptinet.com'),
    InternetAddress.lookup('1.1.1.1'),
    InternetAddress.lookup('8.8.8.8'),
  ];

  try {
    final lookupResults = await Future.wait(
      lookupFutures.map((future) => future.timeout(Duration(seconds: 5))),
      eagerError: false,
    );

    bool anyLookupSuccess = lookupResults.any((result) => result.isNotEmpty && result[0].rawAddress.isNotEmpty);
    if (anyLookupSuccess) return true;
  } catch (_) {}

  // Fallback: Test TCP connection to known external IPs (bypasses DNS)
  final socketTests = [
    Socket.connect('1.1.1.1', 443).timeout(Duration(seconds: 3)),  // Cloudflare HTTPS
    Socket.connect('8.8.8.8', 443).timeout(Duration(seconds: 3)),  // Google (may work)
    Socket.connect('9.9.9.9', 53).timeout(Duration(seconds: 3)),   // Quad9 DNS
  ];

  for (final test in socketTests) {
    try {
      final socket = await test;
      socket.destroy();
      return true;
    } catch (_) {}
  }

  return false;
}

  // Start monitoring only when waiting for connection
  void _startMonitoring() {
    _log.log('Starting connectivity monitoring', level: LogLevel.info);
    
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      (List<ConnectivityResult> results) async {
        _isConnected = await _hasInternetConnection(results);
        _log.log('Connectivity changed: $_isConnected', level: LogLevel.info);
        
        if (_isConnected) {
          _onConnectionRestored();
        }
      },
    );
    
    /*_connectivityCheckTimer = Timer.periodic(Duration(seconds: 2), (timer) async {
      final result = await _connectivity.checkConnectivity();
      _isConnected = await _hasInternetConnection(result);
      
      if (_isConnected) {
        _onConnectionRestored();
      }
    });*/
  }

  // Stop monitoring
  void _stopMonitoring() {
    _log.log('Stopping connectivity monitoring', level: LogLevel.info);
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _connectivityCheckTimer?.cancel();
    _connectivityCheckTimer = null;
  }

  // Handle connection restored
  void _onConnectionRestored() {
    _log.log('Internet connection restored', level: LogLevel.info);
    
    // Stop monitoring
    _stopMonitoring();
    
    // Dismiss the blocking dialog - IMPROVED
    if (_isDialogShowing && _currentContext != null) {
      try {
        Navigator.of(_currentContext!, rootNavigator: true).pop();
        _log.log('Blocking dialog dismissed', level: LogLevel.info);
      } catch (e) {
        _log.log('Error dismissing dialog: $e', level: LogLevel.error);
      }
      _isDialogShowing = false;
    }
    
    // Complete the connection completer if waiting
    if (_connectionCompleter != null && !_connectionCompleter!.isCompleted) {
      _connectionCompleter!.complete(true);
      _connectionCompleter = null;
      _log.log('Connection completer resolved', level: LogLevel.info);
    }
    
    // NEW: Call all runtime callbacks to refresh UI state
    for (var callback in _runtimeCallbacks) {
      try {
        callback();
      } catch (e) {
        _log.log('Error calling runtime callback: $e', level: LogLevel.error);
      }
    }
  }

  // Show blocking dialog that prevents app usage
  void _showBlockingDialog() {
    if (_currentContext == null || _isDialogShowing) return;
    
    _isDialogShowing = true;
    
    showDialog(
      context: _currentContext!,
      barrierDismissible: false,
      useRootNavigator: true, // IMPORTANT: Use root navigator
      builder: (BuildContext context) {
        return WillPopScope(
          onWillPop: () async => false,
          child: AlertDialog(
            backgroundColor: Colors.red.shade700,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            content: Container(
              width: 400,
              height: 400,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    duration: Duration(seconds: 2),
                    tween: Tween(begin: 0.5, end: 1.0),
                    builder: (context, value, child) {
                      return Transform.scale(
                        scale: value,
                        child: Icon(
                          Icons.signal_wifi_off,
                          size: 100,
                          color: Colors.white,
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 30),
                  Text(
                    AppLocalizations.of(context)?.translate('no_internet_connection') ?? 'No Internet Connection',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    AppLocalizations.of(context)?.translate('cart_cannot_operate_without_internet') ?? 'Cart cannot operate without internet connection.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 15),
                  Text(
                    AppLocalizations.of(context)?.translate('please_check_network_connection') ?? 'Please check your network connection.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.white70,
                    ),
                  ),
                  SizedBox(height: 30),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                      SizedBox(width: 15),
                      Text(
                        AppLocalizations.of(context)?.translate('checking_connection') ?? 'Checking connection...',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Wait for internet connection
  Future<bool> waitForConnection() async {
    _log.log('Checking for internet connection...', level: LogLevel.info);
    
    bool hasConnection = await checkConnectivity();
    if (hasConnection) {
      _log.log('Internet connection available', level: LogLevel.info);
      return true;
    }
    
    _log.log('No connection, showing blocking dialog and waiting...', level: LogLevel.warning);
    
    if (_currentContext != null && !_isDialogShowing) {
      _showBlockingDialog();
    }
    
    _startMonitoring();
    
    _connectionCompleter = Completer<bool>();
    return await _connectionCompleter!.future;
  }
  
  // Quick connectivity check
  Future<bool> quickCheck() async {
    return await checkConnectivity();
  }

  // Ensures connectivity is available
  bool ensureConnectivity() {
    return _isConnected;
  }

  // Dispose resources
  void dispose() {
    _stopMonitoring();
    _connectionCompleter = null;
    _runtimeCallbacks.clear();
  }
}