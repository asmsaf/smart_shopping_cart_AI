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
  
  // Initialize connectivity monitoring
  void initialize(BuildContext context, {VoidCallback? onConnectionRestored}) {
    _currentContext = context;
    _isInitialized = true;
    _onConnectionRestoredCallback = onConnectionRestored;
    
    // Start monitoring immediately
   // _checkInitialConnectivity();
   // _startListening();
   // _startPeriodicConnectivityCheck();
    
    _log.log('ConnectivityService initialized with callback', level: LogLevel.info);
  }

  // Update context when navigating
  void updateContext(BuildContext context) {
    _currentContext = context;
  }

  // Check initial connectivity status
  Future<bool> _checkInitialConnectivity() async {
    try {
      final result = await _connectivity.checkConnectivity();
      _isConnected = await _hasInternetConnection(result);
      _log.log('Initial connectivity status: $_isConnected', level: LogLevel.info);
      return _isConnected;
    } catch (e) {
      _log.log('Error checking initial connectivity: $e', level: LogLevel.error);
      _isConnected = false;
      return false;
    }
  }

  // Start listening to connectivity changes
  void _startListening() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      (List<ConnectivityResult> results) async {
        final wasConnected = _isConnected;
        _isConnected = await _hasInternetConnection(results);
        
        _log.log('Connectivity changed: $results, Has Internet: $_isConnected', level: LogLevel.info);
        
        // If connection was lost, immediately block the app
        if (wasConnected && !_isConnected) {
          _onConnectionLost();
        }
        // If connection was restored, dismiss blocking dialog
        else if (!wasConnected && _isConnected) {
          _onConnectionRestored();
        }
      },
    );
  }

  // Start periodic connectivity checking (every 3 seconds)
  void _startPeriodicConnectivityCheck() {
    _connectivityCheckTimer = Timer.periodic(Duration(seconds: 2), (timer) async {
      final wasConnected = _isConnected;
      final result = await _connectivity.checkConnectivity();
      _isConnected = await _hasInternetConnection(result);
      
      // If connection status changed
      if (wasConnected != _isConnected) {
        if (!_isConnected) {
          _onConnectionLost();
        } else {
          _onConnectionRestored();
        }
      }
    });
  }

  // Actually test internet connectivity
  Future<bool> _hasInternetConnection(List<ConnectivityResult> results) async {
    if (results.contains(ConnectivityResult.none) || results.isEmpty) {
      return false;
    }

    try {
      // Try multiple reliable servers for better connectivity detection
      final futures = [
        InternetAddress.lookup('google.com'),
        InternetAddress.lookup('104.238.213.232'),
        InternetAddress.lookup('8.8.8.8'),
      ];
      
      final results = await Future.wait(
        futures.map((future) => future.timeout(Duration(seconds: 10))),
        eagerError: false,
      );
      
      // If any lookup succeeds, we have internet
      for (final result in results) {
        if (result.isNotEmpty && result[0].rawAddress.isNotEmpty) {
          return true;
        }
      }
      return false;
    } catch (e) {
      _log.log('Internet connectivity test failed: $e', level: LogLevel.warning);
      return false;
    }
  }

  // Handle connection lost - block app immediately
  void _onConnectionLost() {
    _log.log('Internet connection lost - blocking app usage', level: LogLevel.warning);
    if (_currentContext != null && !_isDialogShowing) {
      _showBlockingDialog();
    }
  }

  // Handle connection restored
  void _onConnectionRestored() {
    _log.log('Internet connection restored', level: LogLevel.info);
    if (_isDialogShowing && _currentContext != null) {
      Navigator.of(_currentContext!).pop(); // Dismiss the blocking dialog
      _isDialogShowing = false;
    
    }
    // Call the callback to reinitialize the app
      if (_onConnectionRestoredCallback != null) {
        _log.log('Calling reinitialize callback', level: LogLevel.info);
        // Add a small delay to let the dialog dismiss properly
        Future.delayed(Duration(milliseconds: 500), () {
          _onConnectionRestoredCallback!();
        });
      } else {
        _log.log('No reinitialize callback available', level: LogLevel.warning);
      }
  }

  // Show blocking dialog that prevents app usage - NO BUTTONS
  void _showBlockingDialog() {
    if (_currentContext == null || _isDialogShowing) return;
    
    _isDialogShowing = true;
    
    showDialog(
      context: _currentContext!,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return WillPopScope(
          onWillPop: () async => false, // Prevent back button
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
                  // Animated WiFi off icon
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
                  
                  // Animated checking indicator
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
            // NO ACTIONS/BUTTONS - Dialog will auto-dismiss when connection is restored
          ),
        );
      },
    );
  }

  // Check connectivity and block if no internet
  Future<bool> checkConnectivityAndBlock() async {
    bool hasConnection = await _checkInitialConnectivity();
    
    if (!hasConnection && _currentContext != null) {
      _showBlockingDialog();
      return false;
    }
    
    return true;
  }

  // Method to call from any screen to ensure connectivity
  bool ensureConnectivity() {
    if (!_isConnected && _currentContext != null && !_isDialogShowing) {
      _showBlockingDialog();
      return false;
    }
    return _isConnected;
  }

  // Dispose resources
  void dispose() {
    _connectivitySubscription?.cancel();
    _connectivityCheckTimer?.cancel();
  }
}