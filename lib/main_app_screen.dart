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
import 'setting.dart'; // Import the SettingsPage
import 'package:smart_shopping_cart/logging_service.dart';
import 'api_service.dart'; // Import ApiService
import 'version_manager.dart'; // Import VersionManager
import 'main.dart'; // Import NetworkStatusService (defined in main.dart)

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
  final LoggingService log = LoggingService();
  late NetworkStatusService _networkMonitor;
  int batteryPercentage = 100;
  String currentTime = '';
  String? invoiceCartSerialNumber; // Renamed variable
  Locale _currentLocale = const Locale('en', ''); // Default locale
  late Timer _timer;
  late AnimationController _rotationController; // Controller for rotation animation

  Timer? _inactivityTimer;
  bool _debugTimerActive = false; // Debug flag to show timer status

  @override
  void initState() {
    super.initState();
    _networkMonitor = NetworkStatusService(
      apiService: widget.apiService,
      onNetworkAvailable: _handleNetworkAvailable,
    );
    _networkMonitor.startMonitoring();
    // Start updating time
    updateTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) => updateTime());

    // Fetch battery level
    _fetchBatteryLevel();

    // Initialize rotation animation controller
    _rotationController = AnimationController(
      duration: const Duration(seconds: 5), // Duration of one full rotation
      vsync: this,
    )..repeat(); // Repeat the animation indefinitely

    // Start inactivity timer
    _startInactivityTimer();
  }
  void _handleNetworkAvailable() {
    // Network is now available, sync with server
    _syncDataWithServer();
  }
  Future<void> _syncDataWithServer() async {
    try {
      await widget.apiService.syncCartInfo(invoiceCartSerialNumber!);

      await widget.versionManager.checkAndHandleUpdates(
        invoiceCartSerialNumber!,
        context,
        onDownloadProgress: (progress) {
          // Handle download progress
        },
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Connected to server. Data synced successfully.'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      log.log('Error syncing data when network became available: $e', level: LogLevel.info);
      print('Error syncing data when network became available: $e');
    }
  }
  @override
  void dispose() {
    _timer.cancel();
    _rotationController.dispose(); // Dispose of the animation controller
    _inactivityTimer?.cancel(); // Cancel inactivity timer
    _networkMonitor.stopMonitoring();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reset the inactivity timer when the widget is resumed or rebuilt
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
        if (mounted) {
          setState(() {
            batteryPercentage = percentage ?? 100;
          });
        }
      } else {
        print("Battery capacity file not found.");
      }
    } catch (e) {
      print("Error fetching battery level: $e");
    }
  }

  void _resetInactivityTimer() {
    print("Inactivity timer reset at ${DateTime.now()}");
    _inactivityTimer?.cancel();
    setState(() {
      _debugTimerActive = true; // For visual feedback during development
    });
    _startInactivityTimer();
  }

  void _startInactivityTimer() {
    // Use seconds: 5 for testing, minutes: 5 for production
    _inactivityTimer = Timer(const Duration(minutes: 5), () {
      if (mounted) {
        print("Inactivity detected, showing ad at ${DateTime.now()}");
        setState(() {
          _debugTimerActive = false;
        });
        _fetchAndDisplayMedia();
      }
    });
  }

  Future<void> _fetchAndDisplayMedia() async {
    // Define the URL for the ad server
    final url = Uri.parse('http://localhost:5000/ads'); // Replace with your ad server URL

    try {
      // Make an HTTP GET request to the ad server
      final response = await http.get(url);

      // Check if the response status code is 200 (OK)
      if (response.statusCode == 200) {
        // Parse the JSON response
        final data = json.decode(response.body);

        // Extract the image URL from the response
        final imageUrl = data['image_url'];

        // Navigate to the FullScreenMedia screen with the ad details
        if (mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => FullScreenMedia(
                imageUrl: imageUrl,
              ),
            ),
          );

          // Explicitly reset timer after returning from ad
          _resetInactivityTimer();
        }
      } else {
        print('Failed to fetch ad: HTTP ${response.statusCode}');
      }
    } catch (e) {
      print('Error fetching ad: $e');
      // Even if ad fetch fails, reset the timer
      _resetInactivityTimer();
    }
  }

  void _changeLanguage(Locale locale) {
    if (!mounted) return;

    setState(() {
      _currentLocale = locale;
    });

    // Find the MyApp widget's state to update the locale
    final appState = context.findAncestorStateOfType<_MyAppState>();
    if (appState != null) {
      appState.setLocale(locale); // Notify MyApp to update the locale
    } else {
      print("Could not find MyApp state to update locale.");
      // Fallback: Replace the current route with a new MaterialApp
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => MaterialApp(
            title: 'Language Selector',
            supportedLocales: [
              const Locale('en', ''),
              const Locale('es', ''),
            ],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            locale: locale,
            home: MainAppScreen(apiService: apiService, // Pass apiService
              versionManager: versionManager,),
          ),
        ),
      );
    }
  }
  void _showLanguageMenu(BuildContext context) {
    _resetInactivityTimer(); // Reset timer when language menu is opened

    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(200, 50, 0, 0), // Position near the top-right
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: Colors.white.withOpacity(0.9),
      items: [
        PopupMenuItem(
          value: const Locale('en', ''),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 20,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey, width: 0.5),
                  image: const DecorationImage(
                    image: AssetImage('images/flag_usa.png'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                AppLocalizations.of(context)?.translate('language_english') ?? 'English',
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: const Locale('es', ''),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 20,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey, width: 0.5),
                  image: const DecorationImage(
                    image: AssetImage('images/flag_spain.png'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                AppLocalizations.of(context)?.translate('language_spanish') ?? 'Español',
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    ).then((Locale? locale) {
      if (locale != null) {
        _changeLanguage(locale);
      }
      // Reset timer again when menu is closed
      _resetInactivityTimer();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Listener detects all pointer events across the entire screen
      onPointerDown: (_) => _resetInactivityTimer(),
      onPointerMove: (_) => _resetInactivityTimer(),
      child: Scaffold(
        appBar: null,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Background image
            Container(
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('images/SplashBackground.png'),
                  fit: BoxFit.cover,
                ),
              ),
            ),
            // Semi-transparent overlay
            Container(
              color: Colors.black.withOpacity(0.2),
            ),
            // Battery indicator
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.battery_full,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      AppLocalizations.of(context)?.translate('battery_percentage').replaceAll('%s', '$batteryPercentage') ??
                          '$batteryPercentage%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Current time display
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  AppLocalizations.of(context)?.translate('current_time').replaceAll('%s', currentTime) ?? currentTime,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            // Language icon in top-right
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: AnimatedBuilder(
                  animation: _rotationController,
                  builder: (context, child) {
                    return Transform(
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001) // Add perspective
                        ..rotateY(_rotationController.value * 2 * math.pi), // Rotate around Y axis
                      alignment: Alignment.center,
                      child: GestureDetector(
                        onTap: () => _showLanguageMenu(context),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.0),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.language, color: Colors.white, size: 40),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            // Main buttons
            Align(
              alignment: Alignment.center,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 200, // Fixed width for both buttons
                      child: SimpleButton(
                        icon: Icons.shopping_cart,
                        text: AppLocalizations.of(context)?.translate('start_shopping') ?? 'Start Shopping',
                        onPressed: () {
                          _resetInactivityTimer(); // Reset timer on button press
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const InvoiceList(),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 200, // Fixed width for both buttons
                      child: SimpleButton(
                        icon: Icons.help,
                        text: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                        onPressed: () {
                          _resetInactivityTimer(); // Reset timer on button press
                          // Your help logic
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Settings button in bottom-right
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: GestureDetector(
                  onTap: () {
                    _resetInactivityTimer(); // Reset timer on button press
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>  SettingsPage(),
                      ),
                    );
                  },
                  //backgroundColor: Colors.blue.shade800,
                  child: const Icon(Icons.settings, color: Colors.white,size: 40),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SimpleButton extends StatelessWidget {
  final IconData? icon;
  final String text;
  final VoidCallback onPressed;

  const SimpleButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12), // Match the button's border radius
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.5), // Shadow color
            blurRadius: 10, // Shadow blur
            offset: const Offset(4, 4), // Shadow position
          ),
        ],
        gradient: LinearGradient(
          colors: [
            Colors.blue.shade800, // Start color of the gradient
            Colors.blue.shade700, // End color of the gradient
          ],
          begin: Alignment.topLeft, // Gradient start point
          end: Alignment.bottomRight, // Gradient end point
        ),
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent, // Make button background transparent
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), // Rounded corners
          ),
          minimumSize: const Size.fromHeight(40), // Ensures consistent height
          elevation: 0, // Disable default button elevation
          shadowColor: Colors.transparent, // Disable default shadow
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center, // Center the content horizontally
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white, size: 24), // Button icon
              const SizedBox(width: 10), // Spacing between icon and text
            ],
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center, // Center text
                overflow: TextOverflow.ellipsis, // Handle overflow with ellipsis
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// For reference - include a stub for _MyAppState
// This assumes your app is structured with a stateful MyApp widget
class _MyAppState extends State<StatefulWidget> {
  void setLocale(Locale locale) {
    setState(() {
      // This would update the locale in your actual MyApp implementation
    });
  }

  @override
  Widget build(BuildContext context) {
    // Implementation in your actual MyApp class
    return Container();
  }
}