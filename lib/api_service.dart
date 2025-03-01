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
  Future<bool> syncCartInfo(String cartSerialNumber) async {
    try {
      // Get existing cart info from local database
      final cartInfo = await dbHelper.getCartInfo(cartSerialNumber);

      // Format dates in MySQL format (YYYY-MM-DD HH:MM:SS) for new carts
      final DateTime now = DateTime.now();
      final DateTime nextYear = now.add(Duration(days: 365));
      final String formattedStartDate = "${now.year}-${_padZero(now.month)}-${_padZero(now.day)} ${_padZero(now.hour)}:${_padZero(now.minute)}:${_padZero(now.second)}";
      final String formattedEndDate = "${nextYear.year}-${_padZero(nextYear.month)}-${_padZero(nextYear.day)} ${_padZero(nextYear.hour)}:${_padZero(nextYear.minute)}:${_padZero(nextYear.second)}";

      // Prepare data for sync - always send cart serial number
      final Map<String, dynamic> data = {
        'code_cart': cartSerialNumber,
      };

      // Add dates only for initial sync or if cartInfo doesn't exist
      if (cartInfo == null) {
        data['date_start'] = formattedStartDate;
        data['date_end'] = formattedEndDate;
      } else {
        // For existing carts, add any non-date fields
        cartInfo.forEach((key, value) {
          if (key != 'code' && key != 'date_start' && key != 'date_end' && value != null) {
            data[key] = value;
          }
        });
      }

      print('Sending sync data: ${jsonEncode(data)}');

      final response = await http.post(
        Uri.parse('$baseUrl/api/sync_cart_info'),
        body: jsonEncode(data),
        headers: {'Content-Type': 'application/json'},
      );

      print('Server response: ${response.statusCode} - ${response.body}');

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          if (result['success'] == true && result['updated_info'] != null) {
            // Extract server date values
            String? serverStartDate = result['updated_info']['date_start'];
            String? serverEndDate = result['updated_info']['date_end'];

            // Get local date values
            String? localStartDate = cartInfo?['date_start'];
            String? localEndDate = cartInfo?['date_end'];

            // Only update local database if dates have changed on server
            bool datesChanged = false;
            Map<String, dynamic> updatedDates = {};

            // Check if start date changed
            if (serverStartDate != null && serverStartDate != localStartDate) {
              updatedDates['date_start'] = serverStartDate;
              datesChanged = true;
              print('Updating local date_start to: $serverStartDate');
            }

            // Check if end date changed
            if (serverEndDate != null && serverEndDate != localEndDate) {
              updatedDates['date_end'] = serverEndDate;
              datesChanged = true;
              print('Updating local date_end to: $serverEndDate');
            }

            // Update local database if dates have changed
            if (datesChanged) {
              // Only update the changed date fields
              if (cartInfo != null) {
                updatedDates['code_cart'] = cartSerialNumber;
                await dbHelper.updateCartInfo(updatedDates);
                print('Updated local database with new dates from server');
              } else {
                // For new carts, create a complete entry
                await dbHelper.initCartInfo(cartSerialNumber);
                // Then update with server dates
                updatedDates['code_cart'] = cartSerialNumber;
                await dbHelper.updateCartInfo(updatedDates);
              }
            } else {
              print('No date changes detected from server');
            }
          }
        } catch (e) {
          print('Error updating local database after sync: $e');
        }
        return true;
      } else {
        print('Failed to sync cart info: ${response.statusCode}');
        print('Response body: ${response.body}');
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
  Future<int?> getCodeStoreFromServer(String codeCart) async {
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
  }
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
        Uri.parse('$baseUrl/api/logo/logo$codeStore.png'), // Adjust to match server endpoint
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 30)); // Increased timeout for larger files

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
}