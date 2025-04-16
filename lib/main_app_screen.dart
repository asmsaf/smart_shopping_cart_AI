  import 'dart:async';
  import 'dart:convert';
  import 'dart:io';
  import 'package:flutter/material.dart';
  import 'package:http/http.dart' as http;
  import 'localization.dart';
  import 'package:flutter_localizations/flutter_localizations.dart';
  import 'dart:math' as math;
  import 'full_screen_media.dart';
  import 'invoice_list.dart';
  import 'setting.dart';
  import 'package:smart_shopping_cart/logging_service.dart';
  import 'api_service.dart';
  import 'version_manager.dart';
  import 'main.dart' as globals;
  import 'network_connectivity_service.dart';
  import 'database_helper.dart';
  import 'package:country_flags/country_flags.dart';
  import 'package:audioplayers/audioplayers.dart';
  import 'map_screen.dart'; // Import the MapScreen

  class MainAppScreen extends StatefulWidget {
    final ApiService apiService;
    final VersionManager versionManager;
    const MainAppScreen({
      super.key,
      required this.apiService,
      required this.versionManager,
    });
    @override
    _MainAppScreenState createState() => _MainAppScreenState();
  }

  class _MainAppScreenState extends State<MainAppScreen> with TickerProviderStateMixin {
    final AudioPlayer _audioPlayer = AudioPlayer();
    final LoggingService log = LoggingService();
    final DatabaseHelper dbHelper = DatabaseHelper();
    late NetworkConnectivityService _networkMonitor;
    int batteryPercentage = 100;
    String currentTime = '';
    Locale _currentLocale = const Locale('es', '');
    late Timer _timer;
    late AnimationController _rotationController;
    Timer? _inactivityTimer;
    bool _debugTimerActive = false;
    final bool _keyboardVisible = false;
    bool _isServerReady = false;
    Process? _serverProcess;
    double _currentVolume = 50.0;
    bool _isMuted = false;
    double _lastNonZeroVolume = 50.0;

    @override
    void initState() {
      super.initState();
      _networkMonitor = NetworkConnectivityService(
        apiService: widget.apiService,
        onNetworkAvailable: _handleNetworkAvailable,
      );
      _networkMonitor.startMonitoring();
      updateTime();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) => updateTime());
      _fetchBatteryLevel();
      _rotationController = AnimationController(
        duration: const Duration(seconds: 5),
        vsync: this,
      )..repeat();
      _startInactivityTimer();
      _startFlaskServer();
    }

    // Check if the server is already running
    Future<bool> _isServerRunning() async {
      try {
        final response = await http.get(Uri.parse('http://localhost:5000/ads'));
        return response.statusCode == 200;
      } catch (e) {
        return false;
      }
    }

    // Start the Flask server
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

    // Check server availability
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

    // Stop the Flask server
    Future<void> _stopFlaskServer() async {
      try {
        if (_serverProcess != null) {
          _serverProcess!.kill();
          await _serverProcess!.exitCode;
          _serverProcess = null;
          setState(() => _isServerReady = false);
          log.log('Flask server stopped', level: LogLevel.info);
        }
      } catch (e) {
        log.log('Error stopping Flask server: $e', level: LogLevel.error);
      }
    }

    Future<Map<String, dynamic>?> _promptForCustomerInfo(BuildContext context, bool checkfix) async {
      final cellNoController = TextEditingController();
      bool keyboardVisible = false;

      return showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: checkfix,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setState) {
              final doneText = AppLocalizations.of(context)?.translate('done') ?? 'Done';
              return AlertDialog(
                title: Text(AppLocalizations.of(context)?.translate('customer_information') ?? 'Customer Information'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: cellNoController,
                        decoration: InputDecoration(
                          labelText: AppLocalizations.of(context)?.translate('cell_information') ?? 'Cell Number',
                          hintText: AppLocalizations.of(context)?.translate('enter_your_cell_number') ?? 'Enter your cell number',
                        ),
                        showCursor: true,
                        readOnly: true,
                        onTap: () {
                          setState(() {
                            keyboardVisible = true;
                          });
                        },
                      ),
                      if (keyboardVisible) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: CustomNumericKeyboard(
                            controller: cellNoController,
                            onDone: () {
                              setState(() {
                                keyboardVisible = false;
                              });
                            },
                            doneText: doneText,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () async {
                      final cellNo = cellNoController.text.trim();
                      if (cellNo.isEmpty) {
                        _playAudio('please_enter_cell_number_audio');
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(AppLocalizations.of(context)?.translate('please_enter_cell_number') ?? 'Please enter cell number')),
                        );
                        return;
                      }
                      try {
                        final response = await http.post(
                          Uri.parse('${widget.apiService.baseUrl}/api/get_customer_by_cell'),
                          body: jsonEncode({'cellNo': cellNo}),
                          headers: {'Content-Type': 'application/json'},
                        );
                        if (response.statusCode == 200) {
                          Navigator.pop(dialogContext, jsonDecode(response.body));
                        } else {
                          _playAudio('customer_not_found_audio');
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Customer not found')),
                          );
                        }
                      } catch (e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(AppLocalizations.of(context)?.translate('error') ?? 'Error: $e')),
                        );
                      }
                    },
                    child: Text(AppLocalizations.of(context)?.translate('submit') ?? 'Submit'),
                  ),
                ],
              );
            },
          );
        },
      );
    }

    Future<void> _onStartShoppingPressed() async {
      _resetInactivityTimer();
      final loyaltyCode = await _getStoreLoyaltyCode();
      if (loyaltyCode == 0) {
        _navigateToInvoiceList();
      } else {
        final customerInfo = await _promptForCustomerInfo(context, false);
        if (customerInfo != null) {
          _navigateToInvoiceList(customerInfo: customerInfo);
        }
      }
    }

    Future<int> _getStoreLoyaltyCode() async {
      try {
        final db = await dbHelper.database;
        final result = await db.rawQuery('''
          SELECT s.loyaltyCode 
          FROM tblStore s
          JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
          WHERE sc.cartCode = ?
        ''', [globals.cartSerialNumber]);
        return result.isNotEmpty ? (result.first['loyaltyCode'] as int?) ?? 0 : 0;
      } catch (e) {
        log.log('Error checking loyalty code: $e', level: LogLevel.error);
        return 0;
      }
    }

    void _navigateToInvoiceList({Map<String, dynamic>? customerInfo}) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => InvoiceList(
            customerInfo: customerInfo,
            resetInactivityTimer: _resetInactivityTimer,
          ),
        ),
      );
    }

    void _navigateToMapScreen() {
      _resetInactivityTimer();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => MapScreen(
            bluetoothService: globals.bluetoothService, // Use global BluetoothService
          ),
        ),
      );
    }

    void _showDataErrorDialog() {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context)?.translate('connection_error') ?? 'Connection Error'),
          content: Text(AppLocalizations.of(context)?.translate('unable_to_load_product_data_or_images_Please_check_0your_connection') ??
              'Unable to load product data or images. Please check your connection.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context)?.translate('ok') ?? 'OK'),
            ),
          ],
        ),
      );
    }

    void _handleNetworkAvailable() {
      _syncDataWithServer();
    }

    Future<void> _syncDataWithServer() async {
      try {
        await widget.apiService.syncCartInfo(globals.cartSerialNumber!);
        await widget.versionManager.checkAndHandleUpdates(
          globals.cartSerialNumber!,
          context,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)?.translate('connected_to_server_data_synced_successfully') ?? 'Connected to server. Data synced successfully.'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
      } catch (e) {
        log.log('Error syncing data when network became available: $e', level: LogLevel.info);
      }
    }

    Future<void> _setVolume(double volume) async {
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
      } catch (e) {
        print('Error setting volume: $e');
      }
    }

    Future<void> _toggleMute() async {
      try {
        if (_isMuted) {
          await _setVolume(_lastNonZeroVolume);
        } else {
          await _setVolume(0.0);
        }
      } catch (e) {
        print('Error toggling mute: $e');
      }
    }
    bool _audioPlayerInitialized = false;
    
  Future<void> _playAudio(String audioKey) async {
  try {
    // Initialize AudioPlayer if not already done
    if (!_audioPlayerInitialized) {
      await _audioPlayer.setVolume(1.0);
      //await _audioPlayer.seek(Duration.zero);
      await _audioPlayer.setPlayerMode(PlayerMode.mediaPlayer);
      await Future.delayed(const Duration(milliseconds: 600)); // Increased delay
      _audioPlayerInitialized = true;
    }

    // Reset AudioPlayer state to ensure clean playback
    await _audioPlayer.stop();
    await _audioPlayer.release();
    await _audioPlayer.setPlayerMode(PlayerMode.mediaPlayer);

    // Set up debugging for duration and position
    _audioPlayer.onDurationChanged.listen((duration) {
      print('Audio duration: $duration');
    });
    _audioPlayer.onPositionChanged.listen((position) {
      print('Current position: $position');
    });
    _audioPlayer.onPlayerStateChanged.listen((state) {
      print('Player state: $state');
    });

    // Temporarily pause scanning to avoid Bluetooth interference
    final wasScanning = globals.bluetoothService.isScanning;
    if (wasScanning) {
      globals.bluetoothService.stopCartTracking();
      await Future.delayed(const Duration(milliseconds: 300)); // Increased delay
    }

    // Get the audio file path
    final audioFileName = AppLocalizations.of(context)?.translate(audioKey) ?? '';
    if (audioFileName.isEmpty) {
      print('No audio path for key: $audioKey');
      return;
    }

    final appDir = Directory.current.path;
    final audioDir = Directory('$appDir/drovver');
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }

    final fullPath = '${audioDir.path}/$audioFileName';
    if (!await File(fullPath).exists()) {
      print('Audio file not found: $fullPath');
      return;
    }

    // Preload the audio file
    try {
      await _audioPlayer.setSource(DeviceFileSource(fullPath));
      await Future.delayed(const Duration(milliseconds: 200)); // Increased delay for source readiness
      print('Audio source set successfully: $fullPath');
    } catch (e) {
      print('Failed to set audio source: $e');
      return;
    }

    // Get a list of available audio output devices
    final audioDevicesResult = await Process.run('pactl', ['list', 'sinks', 'short'], runInShell: true);
    final audioDevices = audioDevicesResult.stdout.toString().split('\n');
    print('Available audio devices: $audioDevices');

    // Try to detect connected audio devices
    final connectedDevices = <String>[];

    // Check for Bluetooth devices
    try {
      final btDevicesResult = await Process.run('bluetoothctl', ['devices'], runInShell: true);
      final btDevices = btDevicesResult.stdout.toString().split('\n');
      for (final device in btDevices) {
        if (device.isNotEmpty) {
          final connectionCheck = await Process.run('bluetoothctl', ['info', device.split(' ')[1]], runInShell: true);
          if (connectionCheck.stdout.toString().contains('Connected: yes')) {
            connectedDevices.add('bluetooth:${device.split(' ')[1]}');
          }
        }
      }
    } catch (e) {
      print('Error checking Bluetooth devices: $e');
    }

    // Check for USB audio devices
    try {
      final usbAudioResult = await Process.run('lsusb', ['-v'], runInShell: true);
      if (usbAudioResult.stdout.toString().contains('Audio')) {
        connectedDevices.add('usb');
      }
    } catch (e) {
      print('Error checking USB audio devices: $e');
    }

    print('Connected audio devices: $connectedDevices');

    // Try playback with the first available method
    bool played = false;

    // 1. Try AudioPlayer from audioplayers package first
    try {
      await _audioPlayer.play(DeviceFileSource(fullPath));
      played = true;
      print('Played using AudioPlayer');
    } catch (e) {
      print('AudioPlayer playback failed: $e');
    }

    // 2. If AudioPlayer failed, try Bluetooth if available
    if (!played && connectedDevices.any((device) => device.startsWith('bluetooth:'))) {
      try {
        for (final device in connectedDevices.where((d) => d.startsWith('bluetooth:'))) {
          final btMac = device.split(':')[1];
          final result = await Process.run(
            'mpg123',
            ['-a', 'bluealsa:HCI=hci0,DEV=$btMac,PROFILE=a2dp', fullPath],
            runInShell: true,
          );
          if (result.exitCode == 0) {
            played = true;
            print('Played using mpg123 with Bluetooth');
            break;
          }
        }
      } catch (e) {
        print('Bluetooth playback failed: $e');
      }
    }

    // 3. Try HDMI audio output
    if (!played && audioDevices.any((device) => device.contains('hdmi'))) {
      try {
        final hdmiSink = audioDevices.firstWhere((device) => device.contains('hdmi')).split('\t')[0];
        final result = await Process.run(
          'paplay',
          ['--device=$hdmiSink', fullPath],
          runInShell: true,
        );
        if (result.exitCode == 0) {
          played = true;
          print('Played using HDMI audio');
        }
      } catch (e) {
        print('HDMI playback failed: $e');
      }
    }

    // 4. Try USB audio if available
    if (!played && connectedDevices.contains('usb')) {
      try {
        final usbSink = audioDevices.firstWhere((device) => device.contains('usb')).split('\t')[0];
        final result = await Process.run(
          'paplay',
          ['--device=$usbSink', fullPath],
          runInShell: true,
        );
        if (result.exitCode == 0) {
          played = true;
          print('Played using USB audio');
        }
      } catch (e) {
        print('USB playback failed: $e');
      }
    }

    // 5. Fall back to default audio device
    if (!played) {
      try {
        final result = await Process.run('paplay', [fullPath], runInShell: true);
        if (result.exitCode == 0) {
          played = true;
          print('Played using default audio device');
        }
      } catch (e) {
        print('Default audio playback failed: $e');
      }
    }

    // 6. Last resort: aplay
    if (!played) {
      try {
        final result = await Process.run('aplay', [fullPath], runInShell: true);
        if (result.exitCode == 0) {
          played = true;
          print('Played using aplay');
        }
      } catch (e) {
        print('aplay playback failed: $e');
      }
    }

    if (!played) {
      print('Failed to play audio using any available method');
    }

    // Resume scanning if it was running before
    if (wasScanning) {
      await Future.delayed(const Duration(milliseconds: 300)); // Increased delay
      globals.bluetoothService.startCartTracking();
    }
  } catch (e) {
    print('Audio playback error: $e');
  }
}

    void _showVolumeSlider(BuildContext context) {
      _resetInactivityTimer();
      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          MediaQuery.of(context).size.width - 100,
          100,
          0,
          0,
        ),
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        color: Colors.white.withOpacity(0.9),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (BuildContext context, void Function(void Function()) popupSetState) {
                return Container(
                  width: 80,
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: () {
                          _toggleMute();
                          popupSetState(() {});
                          if (mounted) setState(() {});
                          Navigator.pop(context);
                        },
                        child: Icon(
                          _isMuted ? Icons.volume_off : Icons.volume_up,
                          color: Colors.black87,
                          size: 30,
                        ),
                      ),
                      const SizedBox(height: 10),
                      RotatedBox(
                        quarterTurns: 3,
                        child: Slider(
                          value: _currentVolume,
                          min: 0.0,
                          max: 100.0,
                          divisions: 100,
                          label: '${_currentVolume.round()}%',
                          activeColor: Colors.blue.shade700,
                          inactiveColor: Colors.grey.shade300,
                          onChanged: (value) {
                            popupSetState(() {
                              _currentVolume = value;
                              _isMuted = value == 0.0;
                            });
                            _setVolume(value);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${_currentVolume.round()}%',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    @override
    void dispose() {
      _audioPlayer.dispose();
      _timer.cancel();
      _rotationController.dispose();
      _inactivityTimer?.cancel();
      _networkMonitor.stopMonitoring();
      _stopFlaskServer();
      super.dispose();
    }

    @override
    void didChangeDependencies() {
      super.didChangeDependencies();
      _resetInactivityTimer();
    }

    void updateTime() {
      if (!mounted) return;
      setState(() {
        currentTime = DateTime.now().toString().split(' ')[1].substring(0, 8);
      });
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

    void _resetInactivityTimer() {
      if (!mounted) {
        log.log('MainAppScreen is not mounted, cannot reset timer', level: LogLevel.info);
        return;
      }
      log.log('Inactivity timer reset at ${DateTime.now()} from ${widget.runtimeType}', level: LogLevel.info);
      _inactivityTimer?.cancel();
      setState(() => _debugTimerActive = true);
      _startInactivityTimer();
    }

    void _startInactivityTimer() async {
      int? timeDelay = await widget.apiService.getStoretimeDelayAds(globals.cartSerialNumber!);
      int timeDelayAds = timeDelay ?? 5;
      _inactivityTimer = Timer(Duration(minutes: timeDelayAds), () {
        if (mounted) {
          print("Inactivity detected, showing ad at ${DateTime.now()}");
          setState(() => _debugTimerActive = false);
          _fetchAndDisplayMedia();
        }
      });
    }

    Future<void> _fetchAndDisplayMedia() async {
      if (!_isServerReady) {
        await _startFlaskServer();
        int attempts = 0;
        while (!_isServerReady && attempts < 5) {
          await Future.delayed(const Duration(seconds: 1));
          await _checkServerAvailability();
          attempts++;
        }
        if (!_isServerReady) {
          print('Server failed to start in time');
          _resetInactivityTimer();
          return;
        }
      }
      final url = Uri.parse('http://localhost:5000/ads');
      try {
        final response = await http.get(url);
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final imageUrl = data['image_url'];
          if (mounted) {
            await Navigator.of(context).push(
              PageRouteBuilder(
                pageBuilder: (context, animation, secondaryAnimation) => FullScreenMedia(imageUrl: imageUrl),
                transitionsBuilder: (context, animation, secondaryAnimation, child) {
                  if (animation.status == AnimationStatus.forward) {
                    const begin = Offset(-1.0, 0.0);
                    const end = Offset.zero;
                    const curve = Curves.easeInOut;
                    final tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
                    final offsetAnimation = animation.drive(tween);
                    return SlideTransition(position: offsetAnimation, child: child);
                  }
                  return child;
                },
                transitionDuration: const Duration(milliseconds: 3000),
                reverseTransitionDuration: const Duration(milliseconds: 0),
              ),
            );
            _resetInactivityTimer();
          }
        } else {
          print('Failed to fetch ad: HTTP ${response.statusCode}');
          _resetInactivityTimer();
        }
      } catch (e) {
        print('Error fetching ad: $e');
        _resetInactivityTimer();
      }
    }

    Future<List<Locale>> _fetchSupportedLocales() async {
      try {
        final db = await dbHelper.database;
        final languages = await db.query('tblLanguage');
        final locales = languages.map((lang) => Locale(lang['countryCodeDomain'] as String, '')).toList();
        return locales.isNotEmpty ? locales : [const Locale('es', '')];
      } catch (e) {
        log.log('Error fetching supported locales: $e', level: LogLevel.error);
        return [const Locale('es', '')];
      }
    }

    void _changeLanguage(Locale locale) async {
      if (!mounted) return;
      setState(() => _currentLocale = locale);
      try {
        final appState = context.findAncestorStateOfType<_MyAppState>();
        if (appState != null) {
          appState.setLocale(locale);
        } else {
          log.log("Could not find MyApp state to update locale", level: LogLevel.warning);
          final supportedLocales = await _fetchSupportedLocales();
          if (mounted) {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (context) => MaterialApp(
                  supportedLocales: supportedLocales,
                  localizationsDelegates: [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  locale: locale,
                  home: MainAppScreen(apiService: widget.apiService, versionManager: widget.versionManager),
                ),
              ),
              (route) => false,
            );
          }
        }
      } catch (e) {
        log.log('Error changing language: $e', level: LogLevel.error);
      }
    }

    void _showLanguageMenu(BuildContext context) async {
      _resetInactivityTimer();
      try {
        final db = await dbHelper.database;
        final languages = await db.query('tblLanguage');
        final menuItems = languages.map((lang) {
          final countryCode = lang['countryCodeDomain'] as String;
          final description = lang['description'] as String;
          return PopupMenuItem<Locale>(
            value: Locale(countryCode, ''),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.9),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.1), blurRadius: 4, offset: const Offset(0, 2))],
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: CountryFlag.fromCountryCode(getCountryCode(countryCode).toUpperCase(), height: 20, width: 30),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)?.translate(description.toLowerCase()) ?? description,
                      style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList();

        showMenu(
          context: context,
          position: RelativeRect.fromLTRB(200, 50, 0, 0),
          elevation: 8,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          color: Colors.white.withOpacity(0.9),
          items: menuItems,
        ).then((Locale? locale) {
          if (locale != null) _changeLanguage(locale);
          _resetInactivityTimer();
        });
      } catch (e) {
        log.log('Error showing language menu: $e', level: LogLevel.error);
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

    Future<void> _onStartShoppingWithLoyaltyPressed() async {
      _resetInactivityTimer();
      final customerInfo = await _promptForCustomerInfo(context, true);
      if (customerInfo != null) {
        _navigateToInvoiceList(customerInfo: customerInfo);
      }
    }

    @override
    Widget build(BuildContext context) {
      return Listener(
        onPointerDown: (_) => _resetInactivityTimer(),
        onPointerMove: (_) => _resetInactivityTimer(),
        child: Scaffold(
          appBar: null,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: const BoxDecoration(
                  image: DecorationImage(
                    image: AssetImage('images/SplashBackground.png'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              Container(color: Colors.black.withOpacity(0.2)),
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.battery_full, color: Colors.white, size: 20),
                      const SizedBox(width: 5),
                      Text(
                        AppLocalizations.of(context)?.translate('battery_percentage').replaceAll('%s', '$batteryPercentage') ?? '$batteryPercentage%',
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    AppLocalizations.of(context)?.translate('current_time').replaceAll('%s', currentTime) ?? currentTime,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(10.0),
                  child: AnimatedBuilder(
                    animation: _rotationController,
                    builder: (context, child) {
                      return Transform(
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.001)
                          ..rotateY(_rotationController.value * 2 * math.pi),
                        alignment: Alignment.center,
                        child: GestureDetector(
                          onTap: () => _showLanguageMenu(context),
                          child: Container(
                            decoration: BoxDecoration(color: Colors.white.withOpacity(0.0), shape: BoxShape.circle),
                            child: const Icon(Icons.language, color: Colors.white, size: 40),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 60.0, right: 10.0),
                  child: GestureDetector(
                    onTap: () => _showVolumeSlider(context),
                    child: Container(
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.0), shape: BoxShape.circle),
                      child: Icon(_isMuted ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 40),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.center,
                child: Padding(
                  padding: const EdgeInsets.all(10.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 200,
                        child: SimpleButton(
                          icon: Icons.shopping_cart,
                          text: AppLocalizations.of(context)?.translate('start_shopping') ?? 'Start Shopping',
                          onPressed: _onStartShoppingPressed,
                        ),
                      ),
                      const SizedBox(width: 20),
                      SizedBox(
                        width: 200,
                        child: SimpleButton(
                          icon: Icons.card_giftcard,
                          text: AppLocalizations.of(context)?.translate('start_shopping_loyalty') ?? 'Start Shopping with Loyalty',
                          onPressed: _onStartShoppingWithLoyaltyPressed,
                        ),
                      ),
                      const SizedBox(width: 20),
                      SizedBox(
                        width: 200,
                        child: SimpleButton(
                          icon: Icons.map, // New button for MapScreen
                          text: AppLocalizations.of(context)?.translate('view_cart_map') ?? 'View Cart Map',
                          onPressed: _navigateToMapScreen,
                        ),
                      ),
                      const SizedBox(width: 20),
                      SizedBox(
                        width: 200,
                        child: SimpleButton(
                          icon: Icons.help,
                          text: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                          onPressed: () {
                            _resetInactivityTimer();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: GestureDetector(
                    onTap: () {
                      _resetInactivityTimer();
                      Navigator.of(context).push(MaterialPageRoute(builder: (context) => SettingsPage()));
                    },
                    child: const Icon(Icons.settings, color: Colors.white, size: 40),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  // SimpleButton and CustomNumericKeyboard remain unchanged; included for completeness
  class SimpleButton extends StatelessWidget {
    final IconData? icon;
    final String text;
    final VoidCallback onPressed;

    const SimpleButton({super.key, required this.text, required this.onPressed, this.icon});

    @override
    Widget build(BuildContext context) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10, offset: const Offset(4, 4))],
          gradient: LinearGradient(colors: [Colors.blue.shade800, Colors.blue.shade700], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 25),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            minimumSize: const Size.fromHeight(40),
            elevation: 0,
            shadowColor: Colors.transparent,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, color: Colors.white, size: 24),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  text,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  class CustomNumericKeyboard extends StatelessWidget {
    final TextEditingController controller;
    final VoidCallback onDone;
    final String doneText;

    const CustomNumericKeyboard({super.key, required this.controller, required this.onDone, required this.doneText});

    void _onKeyPress(String value) {
      if (value == '⌫') {
        if (controller.text.isNotEmpty) controller.text = controller.text.substring(0, controller.text.length - 1);
      } else {
        controller.text += value;
      }
    }

    @override
    Widget build(BuildContext context) {
      return Container(
        width: 250,
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [_buildKey('1'), _buildKey('2'), _buildKey('3')]),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [_buildKey('4'), _buildKey('5'), _buildKey('6')]),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [_buildKey('7'), _buildKey('8'), _buildKey('9')]),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [_buildKey('0'), _buildKey('.'), _buildKey('⌫')]),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: onDone,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade700,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                  ),
                  child: Text(doneText, style: const TextStyle(color: Colors.white, fontSize: 16)),
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget _buildKey(String value) {
      return GestureDetector(
        onTap: () => _onKeyPress(value),
        child: Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.3), blurRadius: 4, offset: const Offset(0, 2))],
          ),
          child: Center(child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black))),
        ),
      );
    }
  }

  class _MyAppState extends State<StatefulWidget> {
    void setLocale(Locale locale) {
      setState(() {});
    }

    @override
    Widget build(BuildContext context) {
      return Container();
    }
  }