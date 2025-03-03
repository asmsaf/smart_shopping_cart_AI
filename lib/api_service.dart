import 'dart:convert';
// Add this import for File handling
import 'package:http/http.dart' as http;
import 'database_helper.dart';
import 'dart:async';
import 'dart:io';

class ApiService {
  final String baseUrl;
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Track if we're in offline mode
  bool _offlineMode = false;

  ApiService({required this.baseUrl}) {
    // Check if we're using the default URL
    if (baseUrl.isEmpty) {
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
        print('Failed to sync cart info: ${response.statusCode}');
        return false;
      }
    } catch (e) {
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
      // In offline mode, just return success
      if (_offlineMode) {
        print('Offline mode: Skipping server verification');
        return true;
      }

      // No need to get serial number again, we use codeCart directly
      // which is already the Raspberry Pi serial number

      print('Verifying cart with server: $baseUrl/api/verify_cart');

      // Send verification request
      final response = await http.post(
        Uri.parse('$baseUrl/api/verify_cart'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': codeCart,
        }),
      ).timeout(const Duration(seconds: 10));

      print('Server verification response status: ${response.statusCode}');

      // Check for HTML response which indicates an error
      if (response.body.trim().startsWith('<')) {
        print('Warning: Received HTML response instead of JSON');
        _offlineMode = true; // Switch to offline mode
        return true; // Return true to allow app to continue
      }

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          return result['verified'] == true;
        } catch (e) {
          print('Error parsing JSON verification response: $e');
          _offlineMode = true; // Switch to offline mode
          return true; // Return true for development to allow app to continue
        }
      } else {
        print('Server error during verification: ${response.statusCode}');
        if (response.body.length < 1000) {
          print('Response body: ${response.body}');
        }
        _offlineMode = true; // Switch to offline mode
        return true; // For development, still allow app to proceed
      }
    } catch (e) {
      print('Error verifying cart info: $e');
      _offlineMode = true; // Switch to offline mode
      return true; // For development, still allow app to proceed
    }
  }

  /*Future<bool> updateLogoFilename(String codeCart, String logoFilename) async {
    try {
      // In offline mode, just return success
      if (_offlineMode) {
        print('Offline mode: Skipping logo filename update');
        return true;
      }

      // Send update request to server
      final response = await http.post(
        Uri.parse('$baseUrl/api/update_logo_filename'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': codeCart,
          'logo_filename': logoFilename,
        }),
      ).timeout(const Duration(seconds: 10));

      print('Server response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        return true;
      } else {
        print('Failed to update logo filename: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      print('Error updating logo filename: $e');
      return false;
    }
  }
  // Upload logo to server
  // Alternative solution without additional packages
  Future<bool> uploadLogo(String filePath, {Function(double)? onProgress}) async {
    try {
      if (_offlineMode) {
        print('Offline mode: Skipping logo upload');
        return true;
      }

      File file = File(filePath);
      if (!await file.exists()) {
        print('Error: File does not exist at path: $filePath');
        return false;
      }

      // Read file as bytes - this avoids stream issues
      final bytes = await file.readAsBytes();
      final totalBytes = bytes.length;

      print('Uploading file from path: $filePath');
      print('File size: $totalBytes bytes');

      // Create URI for the request
      var uri = Uri.parse('$baseUrl/api/upload_logo');

      // Create a boundary for multipart form
      final boundary = '----${DateTime.now().millisecondsSinceEpoch}';

      // Prepare request
      final request = http.Request('POST', uri);
      request.headers['content-type'] = 'multipart/form-data; boundary=$boundary';

      // Start building the multipart body
      final fileName = filePath.split('/').last;

      // Define parts of the request - header and file data
      final List<int> bodyBytes = [];

      // Add file header
      bodyBytes.addAll(utf8.encode(
          '--$boundary\r\n'
              'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
              'Content-Type: application/octet-stream\r\n\r\n'
      ));

      // Add file bytes
      bodyBytes.addAll(bytes);

      // Close the multipart form
      bodyBytes.addAll(utf8.encode('\r\n--$boundary--\r\n'));

      // Set request body
      request.bodyBytes = bodyBytes;

      // Since we're not using a stream, simulate progress
      if (onProgress != null) {
        // Call with 0 to indicate start
        onProgress(0.0);

        // Call with 0.5 to indicate halfway (simulated)
        await Future.delayed(Duration(milliseconds: 100));
        onProgress(0.5);
      }

      // Send the request
      final streamedResponse = await request.send();

      // Call onProgress with 1.0 (100%) when upload is complete
      if (onProgress != null) {
        onProgress(1.0);
      }

      // Get response body
      final response = await http.Response.fromStream(streamedResponse);

      print('Response status code: ${response.statusCode}');
      print('Response body: ${response.body}');

      return response.statusCode == 200;
    } catch (e) {
      print('Error uploading logo: $e');
      return false;
    }
  }*/

  // Check if we're in offline mode
  //bool get isOffline => _offlineMode;
// Add this method to the ApiService class in api_service.dart
  /* Future<int?> getCodeStoreFromServer(String codeCart) async {
    try {

      print('Fetching code_store from server: $baseUrl/api/get_code_store');

      // Send request to server
      final response = await http.post(
        Uri.parse('$baseUrl/api/get_code_store'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': codeCart,
        }),
      ).timeout(const Duration(seconds: 10));

      print('Server response status: ${response.statusCode}');

      // Check for HTML response which indicates an error
      if (response.body.trim().startsWith('<')) {
        print('Warning: Received HTML response instead of JSON');
        _offlineMode = true;
        return null;
      }

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          if (result.containsKey('code_store')) {
            int codeStore = result['code_store'];

            // Save the code_store to local database for future use
            return codeStore;
          } else {
            print('Response does not contain code_store field');
            return null;
          }
        } catch (e) {
          print('Error parsing JSON response: $e');
          return null;
        }
      } else {
        print('Server error: ${response.statusCode}');
        if (response.body.length < 1000) {
          print('Response body: ${response.body}');
        }
        return null;
      }
    } catch (e) {
      print('Error fetching code_store: $e');
      return null;
    }
  }*/
  // Modify the ApiService class to add a function that checks and downloads logos

// In api_service.dart, add/modify this method:
  Future<String?> checkAndDownloadLogo(String codeCart, int codeStore) async {
    try {
      // Define the directory path
      final String logoDir = '/home/asmsaf/documents/logos/';
      final String logoFilename = 'logo$codeStore.png';
      final String logoPath = '$logoDir$logoFilename';

      // Check if logo directory exists, create if not
      final directory = Directory(logoDir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
        print('Created logo directory: $logoDir');
      }

      // Check if logo file already exists
      final file = File(logoPath);
      if (await file.exists()) {
        print('Logo already exists at: $logoPath');
        return logoPath;
      }

      print('Logo does not exist locally. Downloading from server...');
      // Download the logo from server
      bool downloadResult = await downloadLogo(codeStore.toString(), logoPath);

      if (downloadResult) {
        print('Logo downloaded successfully to: $logoPath');
        return logoPath;
      } else {
        print('Failed to download logo for store: $codeStore');
        return null;
      }
    } catch (e) {
      print('Error in checkAndDownloadLogo: $e');
      return null;
    }
  }

// Update the existing downloadLogo method with improved error handling
  Future<bool> downloadLogo(String codeStore, String savePath) async {
    try {
      print('Downloading logo for store: $codeStore to path: $savePath');

      // Prepare the request to download the logo
      final response = await http.get(
        Uri.parse('$baseUrl/api/logo/logo$codeStore.png'),
        // Adjust to match server endpoint
        headers: {'Content-Type': 'application/json'},
      ).timeout(
          const Duration(seconds: 30)); // Increased timeout for larger files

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

        print('Logo downloaded and saved to: $savePath');
        return true;
      } else {
        print('Failed to download logo: ${response.statusCode}');
        return false;
      }
    } catch (e) {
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
            print('No new version available');
            return null;
          }
        } catch (e) {
          print('Error parsing JSON response: $e');
          return null;
        }
      } else {
        print('Server error during update check: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      print('Error checking for updates: $e');
      return null;
    }
  }

// Add a method to download the new version
  Future<bool> downloadUpdate(String version, String destPath, {Function(double)? onProgress}) async {
    HttpClient? client;
    IOSink? sink;
    bool downloadCancelled = false;

    try {
      // Create the directory if it doesn't exist
      final directory = Directory(destPath.substring(0, destPath.lastIndexOf('/')));
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      // Check if file exists already to prevent re-downloading
      final file = File(destPath);
      if (await file.exists()) {
        print('Update file already exists at $destPath, skipping download');
        if (onProgress != null) onProgress(1.0); // Report complete
        return true;
      }

      // Use a consistent URL format for the update file
      final updateUrl = '$baseUrl/api/updates/$version.zip';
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
      // Add headers to prevent caching
      request.headers.set('Cache-Control', 'no-cache, no-store');
      request.headers.set('Pragma', 'no-cache');

      final response = await request.close();

      if (response.statusCode != 200) {
        print('Server returned status code: ${response.statusCode}');
        return false;
      }

      int totalBytes = response.contentLength ?? 0;
      if (totalBytes > 0) {
        print('Total download size: ${_formatBytes(totalBytes)}');
      } else {
        print('Total download size unknown.');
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

          // Only report progress if it's increased by at least 1% or if 0.5 seconds have passed
          if (progressValue - lastReportedProgress >= 0.01 ||
              progressValue >= 1.0 ||
              currentTime - lastLogTime > 500) {
            lastReportedProgress = progressValue;
            lastLogTime = currentTime;
            onProgress(progressValue);
            print('Download progress: ${(progressValue * 100).toStringAsFixed(1)}% (${_formatBytes(receivedBytes)}/${_formatBytes(totalBytes)})');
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
        print('Download complete: 100.0% (${_formatBytes(receivedBytes)}/${_formatBytes(totalBytes)})');
      }

      print('Successfully downloaded update to $destPath');
      return !downloadCancelled;
    } catch (e) {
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