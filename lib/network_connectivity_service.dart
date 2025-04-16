import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'logging_service.dart';
import 'api_service.dart';


class NetworkConnectivityService {
  final LoggingService log = LoggingService();
  final Connectivity _connectivity = Connectivity();
  late StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;
  final ApiService apiService;
  final Function onNetworkAvailable;
  final Function? onNetworkLost;
  ConnectivityResult _lastResult = ConnectivityResult.none;
  bool _isFirstCheck = true;

  NetworkConnectivityService({
    required this.apiService,
    required this.onNetworkAvailable,
    this.onNetworkLost,
  });

  void startMonitoring() {
    log.log('Starting network connectivity monitoring', level: LogLevel.info);
    
    // Initial check for current status
    _checkConnectivity();
    
    // Subscribe to connectivity changes
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(_handleConnectivityChanges);
  }

  Future<void> _checkConnectivity() async {
    try {
      List<ConnectivityResult> results = await _connectivity.checkConnectivity();
      _handleConnectivityChanges(results);
    } catch (e) {
      log.log('Error checking connectivity: $e', level: LogLevel.error);
    }
  }
  
  void _handleConnectivityChanges(List<ConnectivityResult> results) {
    // Get the best connectivity result (prioritizing cellular and wifi over others)
    ConnectivityResult bestResult = _getBestConnectivityResult(results);
    _updateConnectionStatus(bestResult);
  }
  
  ConnectivityResult _getBestConnectivityResult(List<ConnectivityResult> results) {
    if (results.isEmpty) return ConnectivityResult.none;
    
    // Prioritize wifi and mobile connectivity
    if (results.contains(ConnectivityResult.wifi)) {
      return ConnectivityResult.wifi;
    } else if (results.contains(ConnectivityResult.mobile)) {
      return ConnectivityResult.mobile;
    } else if (results.contains(ConnectivityResult.ethernet)) {
      return ConnectivityResult.ethernet;
    } else if (results.contains(ConnectivityResult.vpn)) {
      return ConnectivityResult.vpn;
    } else {
      // Return the first result if none of the above are present
      return results.first;
    }
  }

  void _updateConnectionStatus(ConnectivityResult result) async {
  log.log('Connectivity changed: $result', level: LogLevel.info);
  
  // Skip if the result is the same as the last one (except for first check)
  if (result == _lastResult && !_isFirstCheck) {
    return;
  }
  
  _isFirstCheck = false;
  _lastResult = result;
  
  if (result == ConnectivityResult.none) {
    log.log('Network disconnected', level: LogLevel.info);
    if (onNetworkLost != null) {
      onNetworkLost!();
    }
    
    // Update API service offline mode
    if (!apiService.offlineMode) {
      apiService.setOfflineMode(true);
    }
  } else {
    // Verify actual internet connectivity with a ping test
    bool hasInternet = await _testActualConnectivity();
    
    if (hasInternet) {
      log.log('Network connected and internet available', level: LogLevel.info);
      
      // Reset offline mode in API service
      if (apiService.offlineMode) {
        apiService.resetOfflineMode();
        
        // Notify that network is available
        onNetworkAvailable();
      }
    } else {
      log.log('Network connected but no internet', level: LogLevel.info);
      
      // Set offline mode if actual internet connection fails
      if (!apiService.offlineMode) {
        apiService.setOfflineMode(true);
      }
      
      // Optionally notify about no internet
      if (onNetworkLost != null) {
        onNetworkLost!();
      }
    }
  }
}

  Future<bool> _testActualConnectivity() async {
    try {
      // Use the API service's method to test actual connectivity
      return await apiService.ensureNetworkConnectivity(
        maxRetries: 1,
        forceCheck: true
      );
    } catch (e) {
      log.log('Error testing actual connectivity: $e', level: LogLevel.error);
      return false;
    }
  }

  void stopMonitoring() {
    _connectivitySubscription.cancel();
    log.log('Network connectivity monitoring stopped', level: LogLevel.info);
  }
}