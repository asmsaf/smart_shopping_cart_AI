import 'dart:convert';
import 'package:http/http.dart' as http;
import 'database_helper.dart';
import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:smart_shopping_cart/logging_service.dart';
import 'package:archive/archive.dart';
import 'dart:typed_data';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:sqflite/sqflite.dart';

class ApiService {
  final String baseUrl;
  final String baseUrlApi;
  final DatabaseHelper dbHelper = DatabaseHelper();
  
  bool _offlineMode = false;
  bool get offlineMode => _offlineMode;
  final String baseUrlApiNav = 'http://localhost:8001'; // Update with your Pi's IP
  final String wsUrlApiNav = 'ws://localhost:8001';

  //////////////////////////////////
 
  
  // WebSocket channels
  WebSocketChannel? _positionChannel;
  WebSocketChannel? _navigationChannel;
  
  // Stream controllers
  final StreamController<Map<String, dynamic>> _positionController = 
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _navigationController = 
      StreamController<Map<String, dynamic>>.broadcast();
  
  // Getters for streams
  Stream<Map<String, dynamic>> get positionStream => _positionController.stream;
  Stream<Map<String, dynamic>> get navigationStream => _navigationController.stream;
  // Position methods
  Future<Map<String, dynamic>?> getCurrentPosition() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrlApiNav/cart-position-smooth'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
    } catch (e) {
      print('Error getting current position: $e');
    }
    return null;
  }
  
  // Navigation methods
  Future<Map<String, dynamic>?> startNavigation({
    required double startX,
    required double startY,
    required double endX,
    required double endY,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrlApiNav/navigation/start'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'start_x': startX.toString(),
          'start_y': startY.toString(),
          'end_x': endX.toString(),
          'end_y': endY.toString(),
        },
      ).timeout(const Duration(seconds: 10));
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
    } catch (e) {
      print('Error starting navigation: $e');
    }
    return null;
  }
  
  Future<Map<String, dynamic>?> calculateOptimalPath({
    required double startX,
    required double startY,
    required double endX,
    required double endY,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrlApiNav/navigation/calculate-path'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'start_x': startX.toString(),
          'start_y': startY.toString(),
          'end_x': endX.toString(),
          'end_y': endY.toString(),
        },
      ).timeout(const Duration(seconds: 15));
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
    } catch (e) {
      print('Error calculating path: $e');
    }
    return null;
  }
  
  Future<bool> cancelNavigation(String routeId) async {
    try {
      final response = await http.delete(
        Uri.parse('$baseUrlApiNav/navigation/cancel/$routeId'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      
      return response.statusCode == 200;
    } catch (e) {
      print('Error cancelling navigation: $e');
      return false;
    }
  }
  
  // WebSocket methods
  void startNavigationStream(String routeId) {
    try {
      _navigationChannel?.sink.close();
      _navigationChannel = WebSocketChannel.connect(
        Uri.parse('$wsUrlApiNav/ws/navigation/$routeId'),
      );
      
      _navigationChannel!.stream.listen(
        (data) {
          try {
            final Map<String, dynamic> message = json.decode(data);
            _navigationController.add(message);
          } catch (e) {
            print('Error parsing navigation WebSocket data: $e');
          }
        },
        onError: (error) {
          print('Navigation WebSocket error: $error');
        },
        onDone: () {
          print('Navigation WebSocket connection closed');
        },
      );
    } catch (e) {
      print('Error starting navigation stream: $e');
    }
  }
  void stopNavigationStream() {
    _navigationChannel?.sink.close();
    _navigationChannel = null;
  }
  void dispose() {
    _positionChannel?.sink.close();
    _navigationChannel?.sink.close();
    _positionController.close();
    _navigationController.close();
  }
  ///////////////////////////////////////////////////
  set offlineMode(bool value) {
    _offlineMode = value;
  }

  void resetOfflineMode() {
    //log.log('Resetting offline mode to false', level: LogLevel.info);
    print('Resetting offline mode to false');
    _offlineMode = false;
  }

  ApiService({required this.baseUrl,required this.baseUrlApi}) {
    if (baseUrl.isEmpty || baseUrlApi.isEmpty) {
      //log.log('Warning: Using offline mode, server URL not configured', level: LogLevel.info);
      print('Warning: Using offline mode, server URL not configured');
      _offlineMode = true;
    }

  }

  Future<void> insertStoreInfo(int storeCode, double tax, double weightUnitCode,int languageCode,int timeDelayAds,int cameraSwitchTime,
                               String apiUrl,int bannerCode,int checkLogo,int holdingCode, int updateTime,String storeName,String address,int checkSpecialAdv) async {
    final db = await dbHelper.database;
    await db.insert('tblStore', {
      'storeCode': storeCode,
      'storeName':storeName,
      'address':address,
      'tax': tax,
      'weightUnitCode': weightUnitCode,
      'languageCode': languageCode,
      'timeDelayAds': timeDelayAds,
      'cameraSwitchTime':cameraSwitchTime,
      'apiUrl':apiUrl,
      'bannerCode':bannerCode,
      'checkLogo':checkLogo,
      'holdingCode':holdingCode,
      'updateTime':updateTime,
      'checkSpecialAdv':checkSpecialAdv
    });
  }

  Future<void> insertStoreCartRelation(String codeCart, int storeCode) async {
    final db = await dbHelper.database;
    await db.insert('tblStoreCart', {
      'cartCode': codeCart,
      'storeCode': storeCode,
    });
  }

  Future<bool> ensureNetworkConnectivity({int maxRetries = 12, int retryInterval = 5, bool forceCheck = false}) async {
    if (_offlineMode && !forceCheck) {
     //log.log('App already in offline mode, skipping network check', level: LogLevel.info);
      return false;
    }

    bool isNetworkAvailable = await _waitForNetwork(maxRetries: maxRetries, retryInterval: retryInterval);

    if (isNetworkAvailable) {
      resetOfflineMode();
    }

    return isNetworkAvailable;
  }

  Future<bool> _waitForNetwork({int maxRetries = 12, int retryInterval = 5}) async {
    final String host = baseUrl.replaceAll(RegExp(r'https?://'), '').split(':').first;
    final int port = 3002;

   //log.log('Checking network connectivity to $host:$port', level: LogLevel.info);
    print('Checking network connectivity to $host:$port');

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        final socket = await Socket.connect(host, port, timeout: Duration(seconds: 10));
        await socket.close();

       //log.log('Network connection established on attempt ${attempt + 1}', level: LogLevel.info);
        print('Network connection established on attempt ${attempt + 1}');
        return true;
      } catch (e) {
       //log.log('Network not available yet (attempt ${attempt + 1}/$maxRetries): $e', level: LogLevel.info);
        print('Network not available yet (attempt ${attempt + 1}/$maxRetries): $e');

        try {
          final result = await Process.run('ping', ['-c', '1', 'google.com']);
          if (result.exitCode == 0) {
           //log.log('Fallback network check: Device has internet access', level: LogLevel.info);
            print('Fallback network check: Device has internet access');
            return true;
          }
        } catch (e) {
         //log.log('Fallback network check failed: $e', level: LogLevel.info);
          print('Fallback network check failed: $e');
        }

        if (attempt < maxRetries - 1) {
         //log.log('Waiting $retryInterval seconds before retrying...', level: LogLevel.info);
          print('Waiting $retryInterval seconds before retrying...');
          await Future.delayed(Duration(seconds: retryInterval));
        }
      }
    }

   //log.log('Failed to establish network connection after $maxRetries attempts, switching to offline mode', level: LogLevel.info);
    print('Failed to establish network connection after $maxRetries attempts, switching to offline mode');
    _offlineMode = true;
    return false;
  }

  void setOfflineMode(bool value) {
    offlineMode = value;
   //log.log('Offline mode set to: $value', level: LogLevel.info);
  }

  Future<int> syncCartInfo(String cartSerialNumber) async {
    try {
      final cartInfo = await dbHelper.getCartInfo(cartSerialNumber);

      final Map<String, dynamic> data = {
        'cartCode': cartSerialNumber,
      };

      if (cartInfo == null) {
        final DateTime now = DateTime.now();
        final DateTime nextYear = now.add(Duration(days: 365));
        data['startDate'] = "${now.year}-${_padZero(now.month)}-${_padZero(now.day)} ${_padZero(now.hour)}:${_padZero(now.minute)}:${_padZero(now.second)}";
        data['endDate'] = "${nextYear.year}-${_padZero(nextYear.month)}-${_padZero(nextYear.day)} ${_padZero(nextYear.hour)}:${_padZero(nextYear.minute)}:${_padZero(nextYear.second)}";
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/sync_Cart'),
        body: jsonEncode(data),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> result = jsonDecode(response.body);

        if (result.containsKey('storeCode')) {
          final int storeCode = result['storeCode'] as int;
          final double tax = result['tax'] as double;
          final int weightUnitCode = result['weightUnitCode'];
          final String storeName = result['storeName'];
          final String address = result['address'];
          final String softwareVersion = result['softwareVersion'];
          final int languageCode = result['languageCode'];
          final int loyaltyCode = result['loyaltyCode'];
          final int timeDelayAds = result['timeDelayAds'];
          final int cameraSwitchTime = result['cameraSwitchTime'];
          final String apiUrl = result['apiUrl'];
          final int bannerCode = result['bannerCode'];
          final int checkLogo = result['checkLogo'];
          final int holdingCode = result['holdingCode'];
          final int updateTime = result['updateTime'];
          final String logoFileName=result['logoFileName'];
          final String  timezone= result['timezone'] ?? 'America/Chicago';
          final int  checkSpecialAdv= result['checkSpecialAdv'];
          await dbHelper.insertStoreInfo(storeCode, tax, weightUnitCode, softwareVersion, languageCode,loyaltyCode,timeDelayAds,cameraSwitchTime,
                                         apiUrl,bannerCode, checkLogo,holdingCode,updateTime,logoFileName,timezone,storeName,address,checkSpecialAdv);
          await dbHelper.insertStoreCartRelation(cartSerialNumber, storeCode);
         //log.log('Saved store info locally: storeCode=$storeCode, tax=$tax, weightUnitCode=$weightUnitCode', level: LogLevel.info);
          print('Saved store info locally: storeCode=$storeCode, tax=$tax, weightUnitCode=$weightUnitCode,languageCode=$languageCode,loyaltyCode=$loyaltyCode');
        }

        if (result.containsKey('startDate') && result.containsKey('endDate')) {
          await dbHelper.updateCartInfo({
            'cartCode': cartSerialNumber,
            'startDate': result['startDate'] as String,
            'endDate': result['endDate'] as String,
          });
        }

        return response.statusCode;
      } else{
        return response.statusCode;
      }
      
    } catch (e) {
     //log.log('Error during server sync: $e', level: LogLevel.info);
      print('Error during server sync: $e');
      return 500;
    }
  }

  String _padZero(int number) {
    return number.toString().padLeft(2, '0');
  }

  Future<bool> verifyCartInfo(String codeCart) async {
    try {
      //log.log('Verifying cart with server: $baseUrl/api/verify_cart', level: LogLevel.info);
      print('Verifying cart with server: $baseUrl/api/verify_cart');

      final response = await http.post(
        Uri.parse('$baseUrl/api/verify_cart'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'cartCode': codeCart,
        }),
      ).timeout(const Duration(seconds: 10));

      //log.log('Server verification response status: ${response.statusCode}', level: LogLevel.info);
      print('Server verification response status: ${response.statusCode}');

      if (response.body.trim().startsWith('<')) {
        //log.log('Warning: Received HTML response instead of JSON', level: LogLevel.info);
        print('Warning: Received HTML response instead of JSON');
        _offlineMode = true;
        return true;
      }

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          return result['verified'] == true;
        } catch (e) {
          //log.log('Error parsing JSON verification response: $e', level: LogLevel.info);
          print('Error parsing JSON verification response: $e');
          _offlineMode = true;
          return true;
        }
      } else {
        //log.log('Server error during verification: ${response.statusCode}', level: LogLevel.info);
        print('Server error during verification: ${response.statusCode}');
        if (response.body.length < 1000) {
          //log.log('Response body: ${response.body}', level: LogLevel.info);
          print('Response body: ${response.body}');
        }
        _offlineMode = true;
        return true;
      }
    } catch (e) {
      //log.log('Error verifying cart info: $e', level: LogLevel.info);
      print('Error verifying cart info: $e');
      _offlineMode = true;
      return true;
    }
  }

  Future<String?> checkAndDownloadLogo(int bannerCode, int holdingCode) async {
    try {
      final appDir = Directory(Directory.current.path);
      final String appDirPath = appDir.path;
      final String logoDir = '$appDirPath/drovver/images/';
      final String logoFilename = 'logo$bannerCode$holdingCode.png';
      final String logoPath = '$logoDir$logoFilename';

      final directory = Directory(logoDir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
        //log.log('Created logo directory: $logoDir', level: LogLevel.info);
        print('Created logo directory: $logoDir');
      }

      final file = File(logoPath);
      if (await file.exists()) {
        //log.log('Logo already exists at: $logoPath', level: LogLevel.info);
        print('Logo already exists at: $logoPath');
        return logoPath;
      }
      log.log('Logo does not exist locally. Downloading from server...', level: LogLevel.info);
      print('Logo does not exist locally. Downloading from server...');
      bool downloadResult = await downloadLogo(bannerCode.toString(),holdingCode.toString(), logoPath);

      if (downloadResult) {
        log.log('Logo downloaded successfully to: $logoPath', level: LogLevel.info);
        print('Logo downloaded successfully to: $logoPath');
        return logoPath;
      } else {
        //log.log('Failed to download logo for store: $bannerCode$holdingCode', level: LogLevel.info);
        print('Failed to download logo for store: $bannerCode$holdingCode');
        return null;
      }
    } catch (e) {
      //log.log('Error in checkAndDownloadLogo: $e', level: LogLevel.info);
      print('Error in checkAndDownloadLogo: $e');
      return null;
    }
  }

  Future<bool> downloadLogo(String bannerCode,String holdingCode,String savePath) async {
    try {
     //log.log('Downloading logo for store: $bannerCode$holdingCode to path: $savePath', level: LogLevel.info);
      print('Downloading logo for store: $bannerCode$holdingCode to path: $savePath');

      final response = await http.get(
        Uri.parse('$baseUrl/api/logo/logo$bannerCode$holdingCode.png'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 30));

     //log.log('Server response status: ${response.statusCode}', level: LogLevel.info);
      print('Server response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final directory = Directory(savePath).parent;
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }

        final file = File(savePath);
        await file.writeAsBytes(response.bodyBytes);
       //log.log('Logo downloaded and saved to: $savePath', level: LogLevel.info);
        print('Logo downloaded and saved to: $savePath');
        return true;
      } else {
        //log.log('Failed to download logo: ${response.statusCode}', level: LogLevel.info);
        print('Failed to download logo: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      //log.log('Error downloading logo: $e', level: LogLevel.info);
      print('Error downloading logo: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> checkForUpdates(String cartSerialNumber, String currentVersion) async {
    try {
      if (_offlineMode) {
        print('Offline mode: Skipping update check');
        return null;
      }
      //log.log('Checking for updates: $baseUrl/api/check_for_updates', level: LogLevel.info);
      print('Checking for updates: $baseUrl/api/check_for_updates');

      final response = await http.post(
        Uri.parse('$baseUrl/api/check_for_updates'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code_cart': cartSerialNumber,  // ✅ CHANGED from 'cartCode'
          'current_version': currentVersion,
        }),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        try {
          Map<String, dynamic> result = jsonDecode(response.body);
          if (result.containsKey('new_version_available') && result['new_version_available'] == true) {
            return result;
          } else {
           //log.log('No new version available', level: LogLevel.info);
            print('No new version available');
            return null;
          }
        } catch (e) {
         //log.log('Error parsing JSON response: $e', level: LogLevel.info);
          print('Error parsing JSON response: $e');
          return null;
        }
      } else {
       //log.log('Server error during update check: ${response.statusCode}', level: LogLevel.error);
        print('Server error during update check: ${response.statusCode}');
        print('Response body: ${response.body}'); // ✅ ADD THIS for debugging
        return null;
      }
    } catch (e) {
     //log.log('Error checking for updates: $e', level: LogLevel.info);
      print('Error checking for updates: $e');
      return null;
    }
  }

  Future<bool> downloadUpdate(String version, String destPath, {void Function(double)? onProgress}) async {
  HttpClient? client;
  IOSink? sink;
  bool downloadCancelled = false;

  try {
    final directory = Directory(path.dirname(destPath));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    // Check if file already exists and is valid
    final file = File(destPath);
    if (await file.exists()) {
      final fileSize = await file.length();
     //log.log('Update file already exists at $destPath (${_formatBytes(fileSize)})', level: LogLevel.info);
      
      // Try to verify if it's a valid ZIP
      try {
        final testResult = await Process.run('unzip', ['-t', destPath]);
        if (testResult.exitCode == 0) {
         //log.log('Existing ZIP file is valid, skipping download', level: LogLevel.info);
          if (onProgress != null) onProgress(1.0);
          return true;
        } else {
         //log.log('Existing ZIP file is corrupted, will re-download', level: LogLevel.warning);
          await file.delete();
        }
      } catch (e) {
       //log.log('Could not verify existing ZIP, will re-download: $e', level: LogLevel.warning);
        await file.delete();
      }
    }

    final updateUrl = '$baseUrl/api/updates/$version.zip';
   //log.log('Downloading update from: $updateUrl', level: LogLevel.info);
    print('Downloading update from: $updateUrl');

    final tempFilePath = '$destPath.temp';
    final tempFile = File(tempFilePath);
    
    // Delete temp file if exists
    if (await tempFile.exists()) {
      await tempFile.delete();
    }

    client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 120)
      ..idleTimeout = const Duration(seconds: 60);

    final request = await client.getUrl(Uri.parse(updateUrl));
    request.headers.set('Cache-Control', 'no-cache, no-store');
    request.headers.set('Pragma', 'no-cache');

    final response = await request.close();

    if (response.statusCode != 200) {
     //log.log('Server returned status code: ${response.statusCode}', level: LogLevel.error);
      print('Server returned status code: ${response.statusCode}');
      return false;
    }

    // Get content length from headers
    int totalBytes = response.contentLength;
    
    // Also check X-File-Size header if available
    final fileSizeHeader = response.headers.value('x-file-size');
    if (fileSizeHeader != null) {
      totalBytes = int.tryParse(fileSizeHeader) ?? totalBytes;
    }
    
    if (totalBytes <= 0) {
     //log.log('Warning: Total download size unknown or zero', level: LogLevel.warning);
      print('Warning: Total download size unknown or zero');
    } else {
     //log.log('Total download size: ${_formatBytes(totalBytes)}', level: LogLevel.info);
      print('Total download size: ${_formatBytes(totalBytes)}');
    }

    sink = tempFile.openWrite(mode: FileMode.write);
    int receivedBytes = 0;
    double lastReportedProgress = 0.0;
    int lastLogTime = DateTime.now().millisecondsSinceEpoch;

    await for (final chunk in response) {
      if (downloadCancelled) break;

      sink.add(chunk);
      receivedBytes += chunk.length;

      if (totalBytes > 0 && onProgress != null) {
        final progressValue = receivedBytes / totalBytes;
        final currentTime = DateTime.now().millisecondsSinceEpoch;

        if (progressValue - lastReportedProgress >= 0.01 || progressValue == 1.0 || currentTime - lastLogTime > 500) {
          lastReportedProgress = progressValue;
          lastLogTime = currentTime;
          onProgress(progressValue);
         //log.log('Download progress: ${(progressValue * 100).toStringAsFixed(1)}% (${_formatBytes(receivedBytes)}/${_formatBytes(totalBytes)})', level: LogLevel.info);
          print('Download progress: ${(progressValue * 100).toStringAsFixed(1)}%');
        }
      }
    }

    await sink.flush();
    await sink.close();
    sink = null;

    client.close();
    client = null;

    // Verify the downloaded file exists and has content
    if (!await tempFile.exists()) {
     //log.log('Downloaded temp file does not exist!', level: LogLevel.error);
      print('Downloaded temp file does not exist!');
      return false;
    }

    final downloadedSize = await tempFile.length();
   //log.log('Download complete: ${_formatBytes(downloadedSize)} downloaded', level: LogLevel.info);
    print('Download complete: ${_formatBytes(downloadedSize)} downloaded');

    // Check if size matches expected (if we had content-length)
    if (totalBytes > 0 && downloadedSize != totalBytes) {
     //log.log('WARNING: Downloaded size ($downloadedSize) does not match expected size ($totalBytes)', level: LogLevel.warning);
      print('WARNING: Downloaded size ($downloadedSize) does not match expected size ($totalBytes)');
    }

    // Verify it's a valid ZIP file before renaming
   //log.log('Verifying ZIP integrity...', level: LogLevel.info);
    print('Verifying ZIP integrity...');
    
    try {
      final testResult = await Process.run('unzip', ['-t', tempFilePath]);
      if (testResult.exitCode != 0) {
       //log.log('Downloaded ZIP file is corrupted: ${testResult.stderr}', level: LogLevel.error);
        print('Downloaded ZIP file is corrupted: ${testResult.stderr}');
        await tempFile.delete();
        return false;
      }
     //log.log('ZIP integrity verified successfully', level: LogLevel.info);
      print('ZIP integrity verified successfully');
    } catch (e) {
     //log.log('Could not verify ZIP integrity: $e', level: LogLevel.warning);
      print('Could not verify ZIP integrity: $e');
      // Continue anyway if unzip command is not available
    }

    // Rename temp file to final destination
    if (!downloadCancelled) {
      await tempFile.rename(destPath);
     //log.log('Successfully downloaded and verified update to $destPath', level: LogLevel.info);
      print('Successfully downloaded and verified update to $destPath');
      
      if (onProgress != null) {
        onProgress(1.0);
      }
    }

    return !downloadCancelled;
  } catch (e) {
   //log.log('Error downloading update: $e', level: LogLevel.error);
    print('Error downloading update: $e');

    // Clean up temp file on error
    final tempFilePath = '$destPath.temp';
    final tempFile = File(tempFilePath);
    if (await tempFile.exists()) {
      await tempFile.delete();
    }

    return false;
  } finally {
    try {
      if (sink != null) {
        await sink.close();
      }
    } catch (e) {
     //log.log('Error closing sink: $e', level: LogLevel.info);
      print('Error closing sink: $e');
    }

    if (client != null) {
      client.close();
    }
  }
}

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

  Future<List<Map<String, dynamic>>> fetchProducts({int? storeCode}) async {
  try {
    final response = await http.get(
      Uri.parse('$baseUrl/api/products'
          '${storeCode != null ? "?storeCode=$storeCode" : ""}'),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> responseData = jsonDecode(response.body);

      if (responseData.containsKey('products') &&
          responseData['products'] is List) {
        final List<Map<String, dynamic>> products =
            List<Map<String, dynamic>>.from(responseData['products']);

        for (var product in products) {
          // Only inject if backend didn't send storeCodes
          if (!product.containsKey('storeCodes') && storeCode != null) {
            product['storeCodes'] = [storeCode.toString()];
          }
          if (!product.containsKey('last_updated')) {
            product['last_updated'] = DateTime.now().toIso8601String();
          }
        }
        return products;
      } else {
        throw Exception('Invalid API response format');
      }
    } else {
      throw Exception('Failed to load products: ${response.statusCode}');
    }
  } catch (e) {
    throw Exception('Failed to fetch products: $e');
  }
}
  Future<List<Map<String, dynamic>>> fetchCategories() async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/api/categories'));
      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = jsonDecode(response.body);

        if (responseData.containsKey('categories') && responseData['categories'] is List) {
          final List<Map<String, dynamic>> categories = List<Map<String, dynamic>>.from(responseData['categories']);

          for (var category in categories) {
            if (!category.containsKey('last_updated')) {
              category['last_updated'] = DateTime.now().toIso8601String();
            }
          }

          return categories;
        } else {
          throw Exception('Invalid API response format: Expected a list of categories');
        }
      } else {
        throw Exception('Failed to load categories: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Failed to fetch categories: $e');
    }
  }

  Future<List<Map<String, dynamic>>> fetchUpdatedProducts(
    String lastUpdated, {int? storeCode}) async {
  try {
    final response = await http.get(
      Uri.parse(
        '$baseUrl/api/products/updated'
        '?last_updated=$lastUpdated'
        '${storeCode != null ? "&storeCode=$storeCode" : ""}',
      ),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> responseData = jsonDecode(response.body);
      final products = List<Map<String, dynamic>>
          .from(responseData['products']);

      // ── DO NOT overwrite storeCodes from backend ──────────────
      // Backend already returns storeCodes as ["3","4"] via GROUP_CONCAT
      // Only inject storeCode if backend didn't send storeCodes at all
      for (var product in products) {
        if (!product.containsKey('storeCodes') && storeCode != null) {
          product['storeCodes'] = [storeCode.toString()];
        }
      }
      return products;
    } else {
      throw Exception(
          'Failed to load updated products: ${response.statusCode}');
    }
  } catch (e) {
    throw Exception('Failed to fetch updated products: $e');
  }
}
  Future<List<Map<String, dynamic>>> fetchUpdatedCategories(String lastUpdated) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/categories/updated?last_updated=$lastUpdated'),
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(responseData['categories']);
      } else {
        throw Exception('Failed to load updated categories: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Failed to fetch updated categories: $e');
    }
  }
  Future<String?> checkAndDownloadCategoryImage(String categoryCode) async {
    try {
      final appDir = Directory.current.path;

      final String imagePath = '$appDir/drovver/images/categories/$categoryCode.png';
      final directory = Directory('$appDir/drovver/images/categories/');
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final file = File(imagePath);
      /*if (await file.exists()) {
       //log.log('Category image already exists: $imagePath', level: LogLevel.info);
        return imagePath;
      }*/

      bool downloadResult = await downloadCategoryImage(categoryCode, imagePath);
      if (downloadResult) {
       //log.log('Category image downloaded successfully: $imagePath', level: LogLevel.info);
        return imagePath;
      } else {
       //log.log('Failed to download category image: $categoryCode', level: LogLevel.warning);
        return null;
      }
    } catch (e) {
     //log.log('Error checking/downloading category image: $e', level: LogLevel.error);
      return null;
    }
  }
  Future<bool> downloadCategoryImage(String categorycode, String savePath) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/category_images/$categorycode.png'),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {
        final file = File(savePath);
        await file.writeAsBytes(response.bodyBytes);
        return true;
      } else {
       //log.log('Failed to download category image: ${response.statusCode}', level: LogLevel.warning);
        return false;
      }
    } catch (e) {
     //log.log('Error downloading category image: $e', level: LogLevel.error);
      return false;
    }
  }
  Future<String?> checkAndDownloadProductImage(String barcode) async {
    try {
      final appDir = Directory.current.path;

      final String imagePath = '$appDir/drovver/images/products/$barcode.png';
      final directory = Directory('$appDir/drovver/images/products/');
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final file = File(imagePath);
      /*if (await file.exists()) {
       //log.log('Product image already exists: $imagePath', level: LogLevel.info);
        return imagePath;
      }*/

      bool downloadResult = await downloadProductImage(barcode, imagePath);
      if (downloadResult) {
       //log.log('Product image downloaded successfully: $imagePath', level: LogLevel.info);
        return imagePath;
      } else {
       //log.log('Failed to download product image: $barcode', level: LogLevel.warning);
        return null;
      }
    } catch (e) {
     //log.log('Error checking/downloading product image: $e', level: LogLevel.error);
      return null;
    }
  }

  Future<bool> downloadProductImage(String barcode, String savePath) async {
  try {
    final imageUrl = '$baseUrl/api/product_images/$barcode.png';
   //log.log('Downloading product image: $imageUrl', level: LogLevel.info);
    
    final response = await http.get(Uri.parse(imageUrl)).timeout(
      const Duration(seconds: 10),
    );

    if (response.statusCode == 200) {
      final file = File(savePath);
      await file.writeAsBytes(response.bodyBytes);
     //log.log('Successfully downloaded image for barcode: $barcode', level: LogLevel.info);
      return true;
    } else if (response.statusCode == 404) {
     //log.log('Image not found for barcode: $barcode (404)', level: LogLevel.warning);
      return false;
    } else {
     //log.log('Failed to download image for barcode: $barcode - Status: ${response.statusCode}',             level: LogLevel.error);
      return false;
    }
  } catch (e) {
   //log.log('Error downloading product image for barcode $barcode: $e', level: LogLevel.error);
    return false;
  }
}
  Future<bool> downloadProductImagesZip(String saveDir) async {
  try {
    // Download the ZIP file from the server
    final response = await http.get(
      Uri.parse('$baseUrl/api/product_images/zip'),
      headers: {'Content-Type': 'application/json'},
    );

    if (response.statusCode == 200) {
      // Get the ZIP file bytes
      final Uint8List zipBytes = response.bodyBytes;

      // Decode the ZIP file
      final Archive archive = ZipDecoder().decodeBytes(zipBytes);

      // Ensure the save directory exists
      final Directory directory = Directory(saveDir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      // Extract each file in the ZIP archive
      for (final ArchiveFile file in archive) {
        if (file.isFile) {
          final String filePath = '$saveDir/${file.name}';
          final File outputFile = File(filePath);

          // Write the file to disk
          await outputFile.writeAsBytes(file.content as List<int>);
        }
      }

     //log.log('Product images ZIP downloaded and extracted successfully to: $saveDir', level: LogLevel.info);
      return true;
    } else {
     //log.log('Failed to download product images ZIP: ${response.statusCode}', level: LogLevel.warning);
      return false;
    }
  } catch (e) {
   //log.log('Error downloading or extracting product images ZIP: $e', level: LogLevel.error);
    return false;
  }
}
////////////////////////////////////////////language/////////////////////////////////////
// In api_service.dart
Future<void> syncLanguages(String cartSerialNumber) async {
  try {
    final response = await http.get(Uri.parse('$baseUrl/api/languages'));
    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      final List<dynamic> languages = data['languages']; // ✅ Access the nested array

      final db = await dbHelper.database;

      await db.transaction((txn) async {
        await txn.delete('tblLanguage');
        for (var lang in languages) {
          await txn.insert('tblLanguage', {
            'code': lang['code'],
            'description': lang['description'],
            'countryCodeDomain': lang['countryCodeDomain']
          });
        }
      });
    }
  } catch (e) {
    //log.log('Error syncing languages: $e', level: LogLevel.error);
  }
}

  Future<int?> getStoreLanguageCode(String? cartSerialNumber) async {  // Add parameter here
    try {
      if (cartSerialNumber == null) {
       //log.log('Cannot get store language: cartSerialNumber is null', level: LogLevel.error);
        return null;
      }
      
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.languageCode 
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [cartSerialNumber]);
      
      if (result.isNotEmpty) {
        return result.first['languageCode'] as int?;
      }
      return null;
    } catch (e) {
     //log.log('Error getting store language: $e', level: LogLevel.error);
      return null;
    }
  }
//////////////////////////////////////////////////////Layolty///////////////////////////////////////////////////
Future<void> syncLoyaltyData(String codeCart) async {
  try {
    final response = await http.get(Uri.parse('$baseUrl/api/loyalty'));
    if (response.statusCode == 200) {
      final List<dynamic> loyaltyData = jsonDecode(response.body);
      final db = await dbHelper.database;
      
      await db.transaction((txn) async {
        await txn.delete('tblLoyalty');
        for (var loyalty in loyaltyData) {
          await txn.insert('tblLoyalty', {
            'loyaltyCode': loyalty['loyaltyCode'],
            'name': loyalty['name'],
            'lastName': loyalty['lastName'],
            'cellNo': loyalty['cellNo']
          });
        }
      });
    }
  } catch (e) {
   //log.log('Error syncing loyalty data: $e', level: LogLevel.error);
  }
}

Future<int?> getStoreLoyaltyCode(String codeCart) async {
  try {
    final db = await dbHelper.database;
    final result = await db.rawQuery('''
      SELECT s.loyaltyCode 
      FROM tblStore s
      JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
      WHERE sc.cartCode = ?
    ''', [codeCart]);
    
    if (result.isNotEmpty) {
      return result.first['loyaltyCode'] as int?;
    }
    return null;
  } catch (e) {
   //log.log('Error getting store loyalty code: $e', level: LogLevel.error);
    return null;
  }
}
//////////////////////////////////////////////////start time for Update background///////////////////////////////////

  Future<int?> getUpdateTimeDelay(String codeCart) async {
    try {
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.updateTime
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [codeCart]);
      
      if (result.isNotEmpty) {
        return result.first['updateTime'] as int?;
      }
      return null;
    } catch (e) {
     //log.log('Error getting store loyalty code: $e', level: LogLevel.error);
      return null;
    }
  }
//////////////////////////////////////////////////start time for Ads///////////////////////////////////

  Future<int?> getStoretimeDelayAds(String codeCart) async {
    try {
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.timeDelayAds 
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [codeCart]);
      
      if (result.isNotEmpty) {
        return result.first['timeDelayAds'] as int?;
      }
      return null;
    } catch (e) {
     //log.log('Error getting store loyalty code: $e', level: LogLevel.error);
      return null;
    }
  }

  Future<int?> getStoreapiUrl(String codeCart) async {
    try {
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT s.apiUrl
        FROM tblStore s
        JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
        WHERE sc.cartCode = ?
      ''', [codeCart]);
      
      if (result.isNotEmpty) {
        return result.first['apiUrl'] as int?;
      }
      return null;
    } catch (e) {
     //log.log('Error getting store loyalty code: $e', level: LogLevel.error);
      return null;
    }
  }
  /////////////////////////////////////////////////////checkLogo update////////////////////////////////////
  Future<bool> updateCheckLogo(String cartCode) async {
    try {
      final url = Uri.parse('$baseUrlApi/api/update_check_logo');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'cartCode': cartCode}),
      );

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(response.body);
        if (jsonResponse['success'] == true) {
          print('Successfully updated checkLogo to 1 for cart $cartCode');
          return true;
        } else {
          print('Failed to update checkLogo: ${jsonResponse['error']}');
          return false;
        }
      } else {
        print('Server error updating checkLogo: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      print('Error updating checkLogo: $e');
      return false;
    }
  }
  ///////////////////////////////////////////////////////////end checkLogo update///////////////////////////////////////////////////////
  Future<bool> updateCartPosition({
  required String cartSerialNumber,
  required double x,
  required double y,
    }) async {
      try {
        final response = await http.post(
          Uri.parse('$baseUrl/api/carts/position'),
          body: jsonEncode({
            'cartSerialNumber': cartSerialNumber,
            'x': x,
            'y': y,
            'timestamp': DateTime.now().toIso8601String(),
          }),
          headers: {'Content-Type': 'application/json'},
        );

        return response.statusCode == 200;
      } catch (e) {
        print('Error updating cart position: $e');
        return false;
      }
    }


/////////////////////////////////////////////mean_weight///////////////////////////////
Future<bool> sendWeightMeasurement({
      required String cartSerialNumber,
      required String barcode,
      required double weight,
    }) async {
      try {
        final response = await http.post(
          Uri.parse('$baseUrl/api/weight_measurements'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'cartSerialNumber': cartSerialNumber,
            'barcode': barcode,
            'weight': weight,
          }),
        );

        return response.statusCode == 200;
      } catch (e) {
       //log.log('Error sending weight measurement: $e', level: LogLevel.error);
        return false;
      }
    }
    Future<Map<String, dynamic>?> fetchCustomer({String? cellNo, String? loyaltyCode}) async {
    try {
      final Map<String, dynamic> body = {};
      if (cellNo != null && cellNo.isNotEmpty) {
        body['cellNo'] = cellNo;
      } else if (loyaltyCode != null && loyaltyCode.isNotEmpty) {
        body['loyaltyCode'] = loyaltyCode;
      } else {
       //log.log('No cellNo or loyaltyCode provided', level: LogLevel.error);
        return null;
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/get_customer'), // Adjust if endpoint name differs
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == false) {
         //log.log('Customer not found: ${data['error']}', level: LogLevel.error);
          return null;
        }
        return data;
      } else {
       //log.log('Failed to fetch customer: ${response.statusCode}', level: LogLevel.error);
        return null;
      }
    } catch (e) {
     //log.log('Error fetching customer: $e', level: LogLevel.error);
      return null;
    }
  }
  Future<List<Map<String, dynamic>>?> searchCustomersByLoyaltyPattern(String partialCode, int storeCode) async {
  try {
    final response = await http.post(
      Uri.parse('$baseUrl/search_customers_pattern.php'),
      body: jsonEncode({
        'store_code': storeCode,
        'pattern': partialCode,
      }),
      headers: {'Content-Type': 'application/json'},
    ).timeout(Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data['success'] == true) {
        return List<Map<String, dynamic>>.from(data['customers'] ?? []);
      }
    }
    return null;
  } catch (e) {
    print('Error searching pattern: $e');
    return null;
  }
}
  Future<void> syncManagers(String cartSerialNumber) async {
    try {
      // Skip syncing if in offline mode
      if (_offlineMode) {
       //log.log('Offline mode: Skipping manager data sync', level: LogLevel.info);
        print('Offline mode: Skipping manager data sync');
        return;
      }

      // Fetch storeCode for the cart
      final db = await dbHelper.database;
      final result = await db.rawQuery('''
        SELECT storeCode FROM tblStoreCart WHERE cartCode = ?
      ''', [cartSerialNumber]);
      
      if (result.isEmpty) {
       //log.log('No store found for cart: $cartSerialNumber', level: LogLevel.error);
        print('No store found for cart: $cartSerialNumber');
        return;
      }
      
      final storeCode = result.first['storeCode'].toString();

      // Fetch manager data from the server
      //log.log('Fetching managers for storeCode: $storeCode from: $baseUrl/api/managers?storeCode=$storeCode', level: LogLevel.info);
      print('Fetching managers for storeCode: $storeCode from: $baseUrl/api/managers?storeCode=$storeCode');

      final response = await http.get(
        Uri.parse('$baseUrl/api/managers_for_start?storeCode=$storeCode'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        //final List<dynamic> managers = jsonDecode(response.body);
        final decoded = jsonDecode(response.body);
        List<dynamic> managersList = [];

        if (decoded is Map<String, dynamic>) {
          managersList = decoded['managers'] as List<dynamic>? ?? [];
        } else if (decoded is List) {
          managersList = decoded;
        }

        /*if (managersList.isEmpty) {

          print('No managers received');
          return;
        }*/

        await db.transaction((txn) async {
          // Clear existing managers for this store (Optional - see note below)
          // await txn.delete('tblManager', where: 'storeCode = ?', whereArgs: [storeCode]);
          if (managersList.isEmpty) 
            {
              await txn.delete(
                    'tblManager');
                  
            }else{
              for (var m in managersList) {
                final existing = await txn.query(
                  'tblManager',
                  where: 'barcode = ?',
                  whereArgs: [m['barcode']],
                );

                if (existing.isNotEmpty) {
                  // Update
                  await txn.update(
                    'tblManager',
                    {
                      'storeCode': m['storeCode'],
                      'role':m['role']
                      // add other fields
                    },
                    where: 'barcode = ?',
                    whereArgs: [m['barcode']],
                  );
                } else {
                  // Insert
                  await txn.insert('tblManager', {
                    'code': m['code'],
                    'barcode': m['barcode'],
                    'storeCode': m['storeCode'],
                    'role':m['role']
                  });
                }
              }
            }
        });

        //log.log('Synced ${managers.length} managers for storeCode: $storeCode', level: LogLevel.info);
        print('Synced ${managersList.length} managers for storeCode: $storeCode');
      } else {
        //log.log('Failed to sync managers: ${response.statusCode}', level: LogLevel.error);
        print('Failed to sync managers: ${response.statusCode}');
      }
    } catch (e) {
      //log.log('Error syncing managers: $e', level: LogLevel.error);
      print('Error syncing managers: $e');
    }
  }
  ////////////////////////////////////////////////////////////////////MyShoppingList/////////////////////////////////////////////////////////////
  // Add this method to your ApiService class
  Future<List<Map<String, dynamic>>> fetchShoppingList(String loyaltyCode) async {
    try {
      if (_offlineMode) {
       //log.log('Offline mode: Cannot fetch shopping list', level: LogLevel.info);
        return [];
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/get_shopping_list'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'loyaltyCode': loyaltyCode}),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['shoppingList'] != null) {
          return List<Map<String, dynamic>>.from(data['shoppingList']);
        } else {
         //log.log('Shopping list fetch failed: ${data['error'] ?? 'Unknown error'}', level: LogLevel.error);
          return [];
        }
      } else {
       //log.log('Failed to fetch shopping list: ${response.statusCode}', level: LogLevel.error);
        return [];
      }
    } catch (e) {
     //log.log('Error fetching shopping list: $e', level: LogLevel.error);
      return [];
    }
  }

  /////////////////////////////////////////////////////////////////update mean weight //////////////////////////////////////////////
  ///
  /// Record a weight measurement for a product
/// 
/// Parameters:
/// - productId: The ID of the product
/// - barcode: The product barcode
/// - weight: The measured weight in kilograms
/// 
/// Returns a Map with status, slot_index, total_recordings, mean_weight, and learning_stage
// Update in api_service.dart - the recordProductWeight method

Future<Map<String, dynamic>?> recordProductWeight({
  required int productId,
  required String barcode,
  required double weight,
}) async {
  try {
    if (_offlineMode) {
     //log.log('Offline mode: Cannot record weight to server', level: LogLevel.info);
      print('Offline mode: Cannot record weight to server');
      return null;
    }

   //log.log('Recording weight for product $productId (barcode: $barcode): ${weight.toStringAsFixed(4)}kg',    level: LogLevel.info);
    print('Recording weight for product $productId (barcode: $barcode): ${weight.toStringAsFixed(4)}kg');

    final response = await http.post(
      Uri.parse('$baseUrl/api/product/record-weight'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'product_id': productId.toString(),
        'barcode': barcode,
        'weight': weight.toString(),
      },
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      
      if (data['status'] == 'success') {
       /*log.log(
          'Weight recorded successfully: Slot w${data['slot_index']}, '
          'Total recordings: ${data['total_recordings']}, '
          'Mean weight: ${data['mean_weight']}, '
          'Learning stage: ${data['learning_stage']}',
          level: LogLevel.info
        );*/
        print(
          '✅ Weight recorded: Slot w${data['slot_index']}, '
          'Count: ${data['total_recordings']}, '
          'Mean: ${data['mean_weight']}, '
          'Stage: ${data['learning_stage']}'
        );
        
        return {
          'success': true,
          'slot_index': data['slot_index'],
          'recorded_weight': data['recorded_weight'],
          'total_recordings': data['total_recordings'],
          'mean_weight': data['mean_weight'],
          'all_weights': data['all_weights'],
          'learning_stage': data['learning_stage'],
          'message': data['message'],
        };
      } else {
       //log.log('Server error recording weight: ${data['error']}', level: LogLevel.error);
        print('❌ Server error: ${data['error']}');
        
        // Return error details for inconsistency errors
        return {
          'success': false,
          'error': data['error'],
          'message': data['message'],
          'details': data['details'],
        };
      }
    } else if (response.statusCode == 400) {
      // Bad request - likely a consistency error
      final data = jsonDecode(response.body);
     //log.log('Weight validation failed: ${data['message']}', level: LogLevel.warning);
      print('⚠️ Weight validation failed: ${data['message']}');
      
      return {
        'success': false,
        'error': data['error'],
        'message': data['message'],
        'details': data['details'],
      };
    } else {
     //log.log('Failed to record weight: HTTP ${response.statusCode}', level: LogLevel.error);
      print('❌ HTTP error: ${response.statusCode}');
      return {
        'success': false,
        'error': 'HTTP error: ${response.statusCode}',
      };
    }
  } catch (e) {
   //log.log('Error recording weight: $e', level: LogLevel.error);
    print('❌ Error recording weight: $e');
    return {
      'success': false,
      'error': e.toString(),
    };
  }
}

/// Get weight data for a specific product
Future<Map<String, dynamic>?> getProductWeightData(int productId) async {
  try {
    if (_offlineMode) {
     //log.log('Offline mode: Cannot fetch weight data from server', level: LogLevel.info);
      return null;
    }

    final response = await http.get(
      Uri.parse('$baseUrl/api/product/weight-data/$productId'),
      headers: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      
      if (data['status'] == 'success') {
        return data;
      } else {
       //log.log('Error fetching weight data: ${data['error']}', level: LogLevel.error);
        return null;
      }
    } else {
     //log.log('Failed to fetch weight data: HTTP ${response.statusCode}', level: LogLevel.error);
      return null;
    }
  } catch (e) {
   //log.log('Error fetching weight data: $e', level: LogLevel.error);
    return null;
  }
}

/// Get weight learning statistics
Future<Map<String, dynamic>?> getWeightStatistics() async {
  try {
    if (_offlineMode) {
     //log.log('Offline mode: Cannot fetch weight statistics', level: LogLevel.info);
      return null;
    }

    final response = await http.get(
      Uri.parse('$baseUrl/api/product/weight-statistics'),
      headers: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      
      if (data['status'] == 'success') {
        return data;
      } else {
       //log.log('Error fetching statistics: ${data['error']}', level: LogLevel.error);
        return null;
      }
    } else {
     //log.log('Failed to fetch statistics: HTTP ${response.statusCode}', level: LogLevel.error);
      return null;
    }
  } catch (e) {
   //log.log('Error fetching statistics: $e', level: LogLevel.error);
    return null;
  }
}

/// Get learning dashboard data
Future<Map<String, dynamic>?> getLearningDashboard() async {
  try {
    if (_offlineMode) {
     //log.log('Offline mode: Cannot fetch learning dashboard', level: LogLevel.info);
      return null;
    }

    final response = await http.get(
      Uri.parse('$baseUrl/api/product/learning-dashboard'),
      headers: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      
      if (data['status'] == 'success') {
        return data;
      } else {
       //log.log('Error fetching dashboard: ${data['error']}', level: LogLevel.error);
        return null;
      }
    } else {
     //log.log('Failed to fetch dashboard: HTTP ${response.statusCode}', level: LogLevel.error);
      return null;
    }
  } catch (e) {
   //log.log('Error fetching dashboard: $e', level: LogLevel.error);
    return null;
  }
}

/// Reset weight data for a product (for re-learning)
Future<bool> resetProductWeight(int productId) async {
  try {
    if (_offlineMode) {
     //log.log('Offline mode: Cannot reset weight data', level: LogLevel.info);
      return false;
    }

    final response = await http.delete(
      Uri.parse('$baseUrl/api/product/reset-weight/$productId'),
      headers: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      
      if (data['status'] == 'success') {
       //log.log('Weight data reset successfully for product $productId', level: LogLevel.info);
        return true;
      } else {
       //log.log('Error resetting weight: ${data['error']}', level: LogLevel.error);
        return false;
      }
    } else {
     //log.log('Failed to reset weight: HTTP ${response.statusCode}', level: LogLevel.error);
      return false;
    }
  } catch (e) {
   //log.log('Error resetting weight: $e', level: LogLevel.error);
    return false;
  }
}
/////////////////////////////////////////////////////////////////////Main ADV///////////////////////////////////////

// Add this method after the fetchUpdatedCategories method (around line 700)

Future<List<String>> fetchMainAdvFiles() async {
  try {
    final response = await http.get(
      Uri.parse('$baseUrl/api/mainAdv/files'),
    ).timeout(const Duration(seconds: 30));
    
    if (response.statusCode == 200) {
      final Map<String, dynamic> responseData = jsonDecode(response.body);
      if (responseData.containsKey('files') && responseData['files'] is List) {
        return List<String>.from(responseData['files']);
      } else {
        throw Exception('Invalid API response format: Expected a list of files');
      }
    } else {
      log.log('Failed to load mainAdv files: ${response.statusCode}', level: LogLevel.error);
      return [];
    }
  } catch (e) {
    log.log('Failed to fetch mainAdv files: $e', level: LogLevel.error);
    return [];
  }
}

Future<bool> downloadAdvFile(String fileName, String savePath) async {
  try {
    log.log('Downloading advertisement file: $fileName', level: LogLevel.info);
    
    final response = await http.get(
      Uri.parse('$baseUrl/api/mainAdv/$fileName'),
    ).timeout(const Duration(seconds: 120)); // Longer timeout for video files

    if (response.statusCode == 200) {
      final directory = Directory(savePath).parent;
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final file = File(savePath);
      await file.writeAsBytes(response.bodyBytes);
      log.log('Advertisement file downloaded: $fileName (${_formatBytes(response.bodyBytes.length)})', level: LogLevel.info);
      return true;
    } else {
      log.log('Failed to download advertisement file $fileName: ${response.statusCode}', level: LogLevel.error);
      return false;
    }
  } catch (e) {
    log.log('Error downloading advertisement file $fileName: $e', level: LogLevel.error);
    return false;
  }
}

Future<void> syncSpecialOffers() async {
  try {
    log.log('🎬 Starting special offers sync...', level: LogLevel.info);
    
    // Get list of files from server
    final List<String> serverFiles = await fetchMainAdvFiles();
    if (serverFiles.isEmpty) {
      log.log('⚠️ No files found on server or error fetching files', level: LogLevel.warning);
      return;
    }
    
    log.log('📁 Found ${serverFiles.length} files on server', level: LogLevel.info);
    
    // Get local directory
    final appDir = Directory.current.path;
    final String localDir = '$appDir/drovver/images/specialOffers/';
    final directory = Directory(localDir);
    
    // Create directory if it doesn't exist
    if (!await directory.exists()) {
      await directory.create(recursive: true);
      log.log('📂 Created specialOffers directory: $localDir', level: LogLevel.info);
    }
    
    // Get list of local files
    final List<FileSystemEntity> localEntities = await directory.list().toList();
    final List<String> localFiles = localEntities
        .whereType<File>()
        .map((file) => path.basename(file.path))
        .toList();
    
    log.log('📱 Found ${localFiles.length} local files', level: LogLevel.info);
    
    // Download missing/new files
    int downloadedCount = 0;
    for (String serverFile in serverFiles) {
      if (!localFiles.contains(serverFile)) {
        log.log('⬇️ Downloading missing file: $serverFile', level: LogLevel.info);
        final String savePath = '$localDir$serverFile';
        bool success = await downloadAdvFile(serverFile, savePath);
        if (success) downloadedCount++;
      }
    }
    
    // Delete files that are not on server
    int deletedCount = 0;
    for (String localFile in localFiles) {
      if (!serverFiles.contains(localFile)) {
        log.log('🗑️ Deleting extra local file: $localFile', level: LogLevel.info);
        final file = File('$localDir$localFile');
        if (await file.exists()) {
          await file.delete();
          deletedCount++;
          log.log('✅ Deleted: $localFile', level: LogLevel.info);
        }
      }
    }
    
    log.log('✅ Special offers sync completed: $downloadedCount downloaded, $deletedCount deleted', level: LogLevel.info);
  } catch (e) {
    log.log('❌ Error syncing special offers: $e', level: LogLevel.error);
  }
}
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//////////////////////////////////////////////////Store Info/////////////////////////////////////////////
  Future<Map<String, dynamic>?> fetchStoreInfo(int storeCode) async {
    try {
      log.log('📡 Fetching store info for code: $storeCode', level: LogLevel.info);
      
      final response = await http.get(
        Uri.parse('$baseUrl/api/stores'),
      ).timeout(const Duration(seconds: 30));
      
      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = jsonDecode(response.body);
        
        if (responseData['success'] == true && responseData['stores'] != null) {
          final List<dynamic> stores = responseData['stores'];
          
          // Find the specific store by storeCode
          final storeData = stores.firstWhere(
            (store) => store['storeCode'].toString() == storeCode.toString(),
            orElse: () => null,
          );
          
          if (storeData != null) {
            log.log('✅ Store info fetched successfully for code: $storeCode', level: LogLevel.info);
            return Map<String, dynamic>.from(storeData);
          } else {
            log.log('⚠️ Store not found with code: $storeCode', level: LogLevel.warning);
            return null;
          }
        } else {
          log.log('❌ Invalid response format from server', level: LogLevel.error);
          return null;
        }
      } else {
        log.log('❌ Failed to fetch stores: ${response.statusCode}', level: LogLevel.error);
        return null;
      }
    } catch (e) {
      log.log('❌ Error fetching store info: $e', level: LogLevel.error);
      return null;
    }
  }
  // New method for submitting rating
  Future<bool> submitRating(String receiptNumber, String rating) async {
    try {
      final payload = {
        'receipt_number': receiptNumber,
        'rating': rating,
        'rated_at': DateTime.now().toIso8601String(),
      };

      final response = await http.post(
        Uri.parse('$baseUrl/api/submit-rating'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          log.log('Rating submitted successfully', level: LogLevel.info);
          return true;
        } else {
          log.log('Failed to submit rating: ${data['message']}', level: LogLevel.error);
          return false;
        }
      } else {
        log.log('Server error: ${response.statusCode}', level: LogLevel.error);
        return false;
      }
    } catch (e) {
      log.log('Error submitting rating: $e', level: LogLevel.error);
      return false;
    }
  }
  // Add these methods inside your existing ApiService class

  // ─── 1. Send Help Request ────────────────────────────────────────────────────
  Future<Map<String, dynamic>?> sendHelpRequest({
    required String cartCode,
    required String message,
  }) async {
    try {
      print('📨 Sending help request: cart=$cartCode');

      final response = await http
          .post(
            Uri.parse('$baseUrl/api/messages/send'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'cartCode': cartCode,
              'message':  message,
            }),
          )
          .timeout(const Duration(seconds: 5));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode == 200 || response.statusCode == 201) {
        print('✅ Help request response: $body');
        return body;
      }

      print('❌ sendHelpRequest HTTP ${response.statusCode}: $body');
      return null;

    } on TimeoutException {
      print('⏱️ sendHelpRequest timed out');
      return null;
    } catch (e) {
      print('❌ sendHelpRequest error: $e');
      return null;
    }
  }

  // ─── 2. Cancel Help Request ──────────────────────────────────────────────────
  Future<bool> cancelHelpRequest({required String cartCode}) async {
    try {
      print('🚫 Cancelling help request for cart=$cartCode');

      final response = await http
          .put(Uri.parse('$baseUrl/api/messages/cart/$cartCode/cancel'))
          .timeout(const Duration(seconds: 5));

      final success = response.statusCode == 200;
      print(success
          ? '✅ Help request cancelled'
          : '❌ Cancel failed: ${response.statusCode}');

      return success;

    } on TimeoutException {
      print('⏱️ cancelHelpRequest timed out');
      return false;
    } catch (e) {
      print('❌ cancelHelpRequest error: $e');
      return false;
    }
  }

  // ─── 3. Poll Cart Status ─────────────────────────────────────────────────────
  Future<Map<String, dynamic>?> getCartHelpStatus({
    required String cartCode,
  }) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/messages/cart/$cartCode/status'))
          .timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;

    } on TimeoutException {
      print('⏱️ getCartHelpStatus timed out');
      return null;
    } catch (e) {
      print('❌ getCartHelpStatus error: $e');
      return null;
    }
  }

  // ─── 4. Get Unread Count (optional badge use) ────────────────────────────────
  Future<int> getUnreadMessageCount() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/messages/unread/count'))
          .timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return (body['count'] as num?)?.toInt() ?? 0;
      }
      return 0;

    } catch (e) {
      print('❌ getUnreadMessageCount error: $e');
      return 0;
    }
  }
}