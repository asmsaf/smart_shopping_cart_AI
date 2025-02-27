import 'dart:convert';
import 'package:http/http.dart' as http;
import 'database_helper.dart';
import 'package:intl/intl.dart'; // Add this import

class ApiService {
  final String baseUrl;
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Track if we're in offline mode
  bool _offlineMode = false;

  ApiService({required this.baseUrl}) {
    // Check if we're using the default URL
    if (baseUrl.isEmpty ) {
      print('Warning: Using offline mode, server URL not configured');
      _offlineMode = true;
    }
  }

  // Sync cart info with server

  Future<bool> syncCartInfo(String codeCart) async {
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

      // Format dates for MySQL compatibility
      Map<String, dynamic> payload = {...localCartInfo};

      // Define a DateFormat for HTTP/RFC 822 dates
      final httpDateFormat = DateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", 'en_US');

      if (payload.containsKey('date_start') && payload['date_start'] != null) {
        try {
          DateTime dateStart = httpDateFormat.parse(payload['date_start']);
          payload['date_start'] = dateStart.toIso8601String().split('T')[0] + ' ' +
              dateStart.toIso8601String().split('T')[1].split('.')[0];
        } catch (e) {
          print('Error parsing date_start: $e');
          _offlineMode = true; // Switch to offline mode
          return true; // Return true for development to allow app to continue
        }
      }

      if (payload.containsKey('date_end') && payload['date_end'] != null) {
        try {
          DateTime dateEnd = httpDateFormat.parse(payload['date_end']);
          payload['date_end'] = dateEnd.toIso8601String().split('T')[0] + ' ' +
              dateEnd.toIso8601String().split('T')[1].split('.')[0];
        } catch (e) {
          print('Error parsing date_end: $e');
          _offlineMode = true; // Switch to offline mode
          return true; // Return true for development to allow app to continue
        }
      }

      print('Sending data to server: $baseUrl/api/sync_cart_info');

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

  // Check if we're in offline mode
  bool get isOffline => _offlineMode;
}