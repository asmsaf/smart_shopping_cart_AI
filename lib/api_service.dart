import 'dart:convert';
// Add this import for File handling
import 'package:http/http.dart' as http;
import 'database_helper.dart';
import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:smart_shopping_cart/logging_service.dart';


class ApiService {
  final String baseUrl;
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Track if we're in offline mode
  bool _offlineMode = false;
  bool get offlineMode => _offlineMode;
  set offlineMode(bool value) {
    _offlineMode = value;
  }
// Method to reset offlineMode
  void resetOfflineMode() {
    log.log('Resetting offline mode to false', level: LogLevel.info);
    print('Resetting offline mode to false');
    _offlineMode = false;
  }
  ApiService({required this.baseUrl}) {
    // Check if we're using the default URL
    if (baseUrl.isEmpty) {
      log.log('Warning: Using offline mode, server URL not configured',level: LogLevel.info);
      print('Warning: Using offline mode, server URL not configured');
      _offlineMode = true;
    }
  }


  // Sync cart info with server
  Future<void> insertStoreInfo(int codeStore, double tax,
      double codeUnitWeight) async {
    final db = await dbHelper.database;
    await db.insert('tblstore', {
      'code_store': codeStore,
      'tax': tax,
      'code_unit_weight': codeUnitWeight,
    });
  }

  Future<void> insertStoreCartRelation(String codeCart, int codeStore) async {
    final db = await dbHelper.database;
    await db.insert('tblstore_carts', {
      'code_cart': codeCart,
      'code_store': codeStore,
    });
  }


// Add this to ApiService class
  // In api_service.dart, update the ensureNetworkConnectivity method:
  Future<bool> ensureNetworkConnectivity({int maxRetries = 12, int retryInterval = 5, bool forceCheck = false}) async {
    // Only skip network check if in offline mode AND forceCheck is false
    if (_offlineMode && !forceCheck) {
      log.log('App already in offline mode, skipping network check', level: LogLevel.info);
      return false;
    }

    bool isNetworkAvailable = await _waitForNetwork(maxRetries: maxRetries, retryInterval: retryInterval);

    if (isNetworkAvailable) {
      // Reset offline mode if network is available
      resetOfflineMode();
    }

    return isNetworkAvailable;
  }

// Modify _waitForNetwork to accept parameters
  Future<bool> _waitForNetwork({int maxRetries = 12, int retryInterval = 5}) async {
    final String host = baseUrl.replaceAll(RegExp(r'https?://'), '').split(':').first;
    final int port = 3002; // Your server port

    log.log('Checking network connectivity to $host:$port', level: LogLevel.info);
    print('Checking network connectivity to $host:$port');

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        // Try to establish a socket connection to check network availability
        final socket = await Socket.connect(host, port, timeout: Duration(seconds: 10));
        await socket.close();

        log.log('Network connection established on attempt ${attempt + 1}', level: LogLevel.info);
        print('Network connection established on attempt ${attempt + 1}');
        return true;
      } catch (e) {
        log.log('Network not available yet (attempt ${attempt + 1}/$maxRetries): $e', level: LogLevel.info);
        print('Network not available yet (attempt ${attempt + 1}/$maxRetries): $e');

        // Fallback: Ping a reliable external server (e.g., google.com)
        try {
          final result = await Process.run('ping', ['-c', '1', 'google.com']);
          if (result.exitCode == 0) {
            log.log('Fallback network check: Device has internet access', level: LogLevel.info);
            print('Fallback network check: Device has internet access');
            return true;
          }
        } catch (e) {
          log.log('Fallback network check failed: $e', level: LogLevel.info);
          print('Fallback network check failed: $e');
        }

        if (attempt < maxRetries - 1) {
          log.log('Waiting $retryInterval seconds before retrying...', level: LogLevel.info);
          print('Waiting $retryInterval seconds before retrying...');
          await Future.delayed(Duration(seconds: retryInterval));
        }
      }
    }

    log.log('Failed to establish network connection after $maxRetries attempts, switching to offline mode', level: LogLevel.info);
    print('Failed to establish network connection after $maxRetries attempts, switching to offline mode');
    _offlineMode = true;
    return false;
  }

  Future<bool> syncCartInfo(String cartSerialNumber) async {

    try {
      // Get existing cart info from local database
      final cartInfo = await dbHelper.getCartInfo(cartSerialNumber);

      // Prepare data for sync - always send cart serial number
      final Map<String, dynamic> data = {
        'code_cart': cartSerialNumber,
      };

      // Add dates only for initial sync or if cartInfo doesn't exist
      if (cartInfo == null) {
        final DateTime now = DateTime.now();
        final DateTime nextYear = now.add(Duration(days: 365));
        data['date_start'] =
        "${now.year}-${_padZero(now.month)}-${_padZero(now.day)} ${_padZero(
            now.hour)}:${_padZero(now.minute)}:${_padZero(now.second)}";
        data['date_end'] =
        "${nextYear.year}-${_padZero(nextYear.month)}-${_padZero(
            nextYear.day)} ${_padZero(nextYear.hour)}:${_padZero(
            nextYear.minute)}:${_padZero(nextYear.second)}";
      }

      // Send the data to the server
      final response = await http.post(
        Uri.parse('$baseUrl/api/sync_cart_info'),
        body: jsonEncode(data),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {

        final Map<String, dynamic> result = jsonDecode(response.body);

        // Check if the server returned store info
        if (result.containsKey('code_store')) {
          final int codeStore = result['code_store'] as int;
          final double tax = result['tax'] as double;
          final int codeUnitWeight = result['code_unit_weight'];
          final String softwareVersion = result['software_version'];
          // Save store info locally
          await dbHelper.insertStoreInfo(
              codeStore, tax, codeUnitWeight, softwareVersion);
          await dbHelper.insertStoreCartRelation(cartSerialNumber, codeStore);
          log.log('Saved store info locally: code_store=$codeStore, tax=$tax, code_unit_weight=$codeUnitWeight',level: LogLevel.info);
          print(
              'Saved store info locally: code_store=$codeStore, tax=$tax, code_unit_weight=$codeUnitWeight');
        }

        // Update local cart info with server dates if they exist
        if (result.containsKey('date_start') &&
            result.containsKey('date_end')) {
          await dbHelper.updateCartInfo({
            'code_cart': cartSerialNumber,
            'date_start': result['date_start'] as String,
            'date_end': result['date_end'] as String,
          });
        }

        return true;
      } else {
        log.log('Failed to sync cart info: ${response.statusCode}',level: LogLevel.info);
        print('Failed to sync cart info: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      log.log('Error during server sync: $e',level: LogLevel.info);
      print('Error during server sync: $e');
      return false;
    }
  }

// Helper method to pad single digit numbers with zero
  String _padZero(int number) {
    return number.toString().padLeft(2, '0');
  }

  // Verify cart info with server
  Future<bool> verifyCartInfo(String codeCart) async {
    try {


      // No need to get serial number again, we use codeCart directly
      // which is already the Raspberry Pi serial number
      log.log('Verifying cart with server: $baseUrl/api/verify_cart',level: LogLevel.info);
      print('Verifying cart with server: $baseUrl/api/verify_cart');

      // Send verification request
      final response = await http.post(
        Uri.parse('$baseUrl/api/verify_cart'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': codeCart,
        }),
      ).timeout(const Duration(seconds: 10));
      log.log('Server verification response status: ${response.statusCode}',level: LogLevel.info);
      print('Server verification response status: ${response.statusCode}');

      // Check for HTML response which indicates an error
      if (response.body.trim().startsWith('<')) {
        log.log('Warning: Received HTML response instead of JSON',level: LogLevel.info);
        print('Warning: Received HTML response instead of JSON');
        _offlineMode = true; // Switch to offline mode
        return true; // Return true to allow app to continue
      }

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          return result['verified'] == true;
        } catch (e) {
          log.log('Error parsing JSON verification response: $e',level: LogLevel.info);
          print('Error parsing JSON verification response: $e');
          _offlineMode = true; // Switch to offline mode
          return true; // Return true for development to allow app to continue
        }
      } else {
        log.log('Server error during verification: ${response.statusCode}',level: LogLevel.info);
        print('Server error during verification: ${response.statusCode}');
        if (response.body.length < 1000) {
          log.log('Response body: ${response.body}',level: LogLevel.info);
          print('Response body: ${response.body}');
        }
        _offlineMode = true; // Switch to offline mode
        return true; // For development, still allow app to proceed
      }
    } catch (e) {
      log.log('Error verifying cart info: $e',level: LogLevel.info);
      print('Error verifying cart info: $e');
      _offlineMode = true; // Switch to offline mode
      return true; // For development, still allow app to proceed
    }
  }

// In api_service.dart, add/modify this method:
  Future<String?> checkAndDownloadLogo(String codeCart, int codeStore) async {
    try {
      // Define the directory path
      final appDir = Directory(Directory.current.path);
      final String appDirPath = appDir.path;
      final String logoDir = '$appDirPath/drovver/images/';
      final String logoFilename = 'logo$codeStore.png';
      final String logoPath = '$logoDir$logoFilename';

      // Check if logo directory exists, create if not
      final directory = Directory(logoDir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
        log.log('Created logo directory: $logoDir',level: LogLevel.info);
        print('Created logo directory: $logoDir');
      }

      // Check if logo file already exists
      final file = File(logoPath);
      if (await file.exists()) {
        log.log('Logo already exists at: $logoPath',level: LogLevel.info);
        print('Logo already exists at: $logoPath');
        return logoPath;
      }
      log.log('Logo does not exist locally. Downloading from server...',level: LogLevel.info);
      print('Logo does not exist locally. Downloading from server...');
      // Download the logo from server
      bool downloadResult = await downloadLogo(codeStore.toString(), logoPath);

      if (downloadResult) {
        log.log('Logo downloaded successfully to: $logoPath',level: LogLevel.info);
        print('Logo downloaded successfully to: $logoPath');
        return logoPath;
      } else {
        log.log('Failed to download logo for store: $codeStore',level: LogLevel.info);
        print('Failed to download logo for store: $codeStore');
        return null;
      }
    } catch (e) {
      log.log('Error in checkAndDownloadLogo: $e',level: LogLevel.info);
      print('Error in checkAndDownloadLogo: $e');
      return null;
    }
  }

// Update the existing downloadLogo method with improved error handling
  Future<bool> downloadLogo(String codeStore, String savePath) async {
    try {
      log.log('Downloading logo for store: $codeStore to path: $savePath',level: LogLevel.info);
      print('Downloading logo for store: $codeStore to path: $savePath');

      // Prepare the request to download the logo
      final response = await http.get(
        Uri.parse('$baseUrl/api/logo/logo$codeStore.png'),
        // Adjust to match server endpoint
        headers: {'Content-Type': 'application/json'},
      ).timeout(
          const Duration(seconds: 30)); // Increased timeout for larger files
      log.log('Server response status: ${response.statusCode}',level: LogLevel.info);
      print('Server response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        // Ensure the directory exists
        final directory = Directory(savePath).parent;
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }

        // Save the logo file
        final file = File(savePath);
        await file.writeAsBytes(response.bodyBytes);
        log.log('Logo downloaded and saved to: $savePath',level: LogLevel.info);
        print('Logo downloaded and saved to: $savePath');
        return true;
      } else {
        log.log('Failed to download logo: ${response.statusCode}',level: LogLevel.info);
        print('Failed to download logo: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      log.log('Error downloading logo: $e',level: LogLevel.info);
      print('Error downloading logo: $e');
      return false;
    }
  }

  // Add to api_service.dart
  Future<Map<String, dynamic>?> checkForUpdates(String cartSerialNumber,
      String currentVersion) async {
    try {
      // In offline mode, just return null
      if (_offlineMode) {
        print('Offline mode: Skipping update check');
        return null;
      }
      //syncCartInfo(cartSerialNumber);
      log.log('Checking for updates: $baseUrl/api/check_for_updates',level: LogLevel.info);
      print('Checking for updates: $baseUrl/api/check_for_updates');

      // Send request to server
      final response = await http.post(
        Uri.parse('$baseUrl/api/check_for_updates'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': cartSerialNumber,
          'current_version': currentVersion,
        }),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          if (result.containsKey('new_version_available') &&
              result['new_version_available'] == true) {
            return result;
          } else {
            log.log('No new version available',level: LogLevel.info);
            print('No new version available');
            return null;
          }
        } catch (e) {
          log.log('Error parsing JSON response: $e',level: LogLevel.info);
          print('Error parsing JSON response: $e');
          return null;
        }
      } else {
        log.log('Server error during update check: ${response.statusCode}',level: LogLevel.info);
        print('Server error during update check: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      log.log('Error checking for updates: $e',level: LogLevel.info);
      print('Error checking for updates: $e');
      return null;
    }
  }

// Add a method to download the new version
  Future<bool> downloadUpdate(String version, String destPath, {void Function(double)? onProgress}) async {
    HttpClient? client;
    IOSink? sink;
    bool downloadCancelled = false;

    try {
      // Create the directory if it doesn't exist
      final directory = Directory(path.dirname(destPath));
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      // Check if file exists already to prevent re-downloading
      final file = File(destPath);
      if (await file.exists()) {
        log.log('Update file already exists at $destPath, skipping download',level: LogLevel.info);
        print('Update file already exists at $destPath, skipping download');
        if (onProgress != null) onProgress(1.0); // Report complete
        return true;
      }

      // Use a consistent URL format for the update file
      final updateUrl = '$baseUrl/api/updates/$version.zip';
      log.log('Downloading update from: $updateUrl',level: LogLevel.info);
      print('Downloading update from: $updateUrl');

      // Create a unique temporary file path
      final tempFilePath = '$destPath.temp';

      // Make sure any old temp files are cleaned up
      final tempFile = File(tempFilePath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      // Configure HTTP client with longer timeout
      client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 120)
        ..idleTimeout = const Duration(seconds: 60);

      final request = await client.getUrl(Uri.parse(updateUrl));
      request.headers.set('Cache-Control', 'no-cache, no-store');
      request.headers.set('Pragma', 'no-cache');

      final response = await request.close();

      if (response.statusCode != 200) {
        log.log('Server returned status code: ${response.statusCode}',level: LogLevel.info);
        print('Server returned status code: ${response.statusCode}');
        return false;
      }

      int totalBytes = response.contentLength ?? 0;
      if (totalBytes == 0) {
        log.log('Warning: Total download size unknown.',level: LogLevel.info);
        print('Warning: Total download size unknown.');
      } else {
        log.log('Total download size: ${_formatBytes(totalBytes)}',level: LogLevel.info);
        print('Total download size: ${_formatBytes(totalBytes)}');
      }

      sink = tempFile.openWrite(mode: FileMode.append);
      int receivedBytes = 0;
      double lastReportedProgress = 0.0;
      int lastLogTime = DateTime.now().millisecondsSinceEpoch;

      // Use a buffer to reduce the number of progress updates
      await for (final chunk in response) {
        if (downloadCancelled) break;

        sink.add(chunk);
        receivedBytes += chunk.length;

        if (totalBytes > 0 && onProgress != null) {
          final progressValue = receivedBytes / totalBytes;
          final currentTime = DateTime.now().millisecondsSinceEpoch;

          // Report progress only if it has increased by at least 1% or 500ms have passed
          if (progressValue - lastReportedProgress >= 0.01 || progressValue == 1.0 || currentTime - lastLogTime > 500) {
            lastReportedProgress = progressValue;
            lastLogTime = currentTime;
            onProgress(progressValue); // Notify the caller about the progress
            log.log('Download progress: ${(progressValue * 100).toStringAsFixed(1)}%',level: LogLevel.info);
            print('Download progress: ${(progressValue * 100).toStringAsFixed(1)}%');
          }
        }
      }

      // Ensure the sink is properly flushed and closed
      await sink.flush();
      await sink.close();
      sink = null;

      // Close the client connection
      client.close();
      client = null;

      // After successful download, move the temp file to the final location
      if (!downloadCancelled && await tempFile.exists()) {
        await tempFile.rename(destPath);
      }

      // Report 100% completion at the end
      if (!downloadCancelled && onProgress != null && totalBytes > 0) {
        onProgress(1.0);
        log.log('Download complete: 100.0% (${_formatBytes(receivedBytes)}/${_formatBytes(totalBytes)})',level: LogLevel.info);
        print('Download complete: 100.0% (${_formatBytes(receivedBytes)}/${_formatBytes(totalBytes)})');
      }
      log.log('Successfully downloaded update to $destPath',level: LogLevel.info);
      print('Successfully downloaded update to $destPath');
      return !downloadCancelled;
    } catch (e) {
      log.log('Error downloading update: $e',level: LogLevel.info);
      print('Error downloading update: $e');

      // Clean up any temporary file if download failed
      final tempFilePath = '$destPath.temp';
      final tempFile = File(tempFilePath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      return false;
    } finally {
      // Ensure resources are always cleaned up
      try {
        if (sink != null) {
          await sink.close();
        }
      } catch (e) {
        log.log('Error closing sink: $e',level: LogLevel.info);
        print('Error closing sink: $e');
      }

      if (client != null) {
        client.close();
      }
    }
  }

// Helper method to format bytes in a human-readable way
  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    int i = 0;
    double value = bytes.toDouble();
    while (value >= 1024 && i < suffixes.length - 1) {
      value /= 1024;
      i++;
    }
    return '${value.toStringAsFixed(1)} ${suffixes[i]}';
  }

}