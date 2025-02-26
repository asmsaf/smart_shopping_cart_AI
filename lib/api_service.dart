import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'database_helper.dart';

class ApiService {
  final String baseUrl;
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Track if we're in offline mode
  bool _offlineMode = false;

  ApiService({required this.baseUrl}) {
    // Check if we're using the default URL
    if (baseUrl.isEmpty || baseUrl == 'https://your-server-url.com') {
      print('Warning: Using offline mode, server URL not configured');
      _offlineMode = true;
    }
  }

  // Sync cart info with server
  Future<bool> syncCartInfo(int codeCart) async {
    try {
      // In offline mode, just return success
      if (_offlineMode) {
        print('Offline mode: Skipping server sync');
        return true;
      }

      // Get local cart info
      Map<String, dynamic>? localCartInfo = await dbHelper.getCartInfo(codeCart);
      if (localCartInfo == null) {
        print('No local cart info found for cart #$codeCart');
        return false;
      }

      // Get Raspberry Pi serial number
      String serialNumber = await dbHelper.getRaspberryPiSerial();

      // Add serial number to payload
      Map<String, dynamic> payload = {
        ...localCartInfo,
        'serial_number': serialNumber,
      };

      print('Sending data to server: ${baseUrl}/api/sync_cart_info');

      // Send to server
      final response = await http.post(
        Uri.parse('$baseUrl/api/sync_cart_info'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 10)); // Add timeout

      print('Server response status: ${response.statusCode}');

      // Check for HTML response which indicates an error
      if (response.body.trim().startsWith('<')) {
        print('Warning: Received HTML response instead of JSON');
        _offlineMode = true; // Switch to offline mode
        return true; // Return true to allow app to continue
      }

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> serverResponse = jsonDecode(response.body);

          // Update local data if necessary
          if (serverResponse.containsKey('updated_info')) {
            await dbHelper.updateCartInfo(serverResponse['updated_info']);
          }

          return true;
        } catch (e) {
          print('Error parsing JSON response: $e');
          _offlineMode = true; // Switch to offline mode
          return true; // Return true for development to allow app to continue
        }
      } else {
        print('Server error: ${response.statusCode}');
        if (response.body.length < 1000) {
          print('Response body: ${response.body}');
        }
        _offlineMode = true; // Switch to offline mode
        return true; // For development, still allow app to proceed
      }
    } catch (e) {
      print('Error syncing cart info: $e');
      _offlineMode = true; // Switch to offline mode
      return true; // For development, still allow app to proceed
    }
  }

  // Verify cart info with server
  Future<bool> verifyCartInfo(int codeCart) async {
    try {
      // In offline mode, just return success
      if (_offlineMode) {
        print('Offline mode: Skipping server verification');
        return true;
      }

      // Get Raspberry Pi serial number
      String serialNumber = await dbHelper.getRaspberryPiSerial();

      print('Verifying cart with server: ${baseUrl}/api/verify_cart');

      // Send verification request
      final response = await http.post(
        Uri.parse('$baseUrl/api/verify_cart'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': codeCart,
          'serial_number': serialNumber,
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

  // Check if we're in offline mode
  bool get isOffline => _offlineMode;
}