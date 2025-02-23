import 'package:flutter/material.dart';
import 'main_app_screen.dart'; // Import the separate file for MainAppScreen
import 'package:window_manager/window_manager.dart'; // Import window_manager
import 'localization.dart'; // Import localization file
import 'package:flutter_localizations/flutter_localizations.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized(); // Initialize window manager

  // Apply critical frameless settings immediately
  await windowManager.setAsFrameless();
  await windowManager.setTitle('');
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);

  // Set window settings
  WindowOptions windowOptions = WindowOptions(
    size: Size(1200, 800), // Set initial window size
    center: true, // Center the window on the screen
    backgroundColor: Colors.transparent, // Transparent background
    skipTaskbar: false, // Show in taskbar
    titleBarStyle: TitleBarStyle.hidden,
    title: '',
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setTitle('');
    await windowManager.setResizable(true);
    await windowManager.setAsFrameless();
    await windowManager.show(); // Show the window
    await windowManager.focus(); // Focus on the window
    await windowManager.setFullScreen(true);
  });

  runApp(MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  Locale? _locale; // Current locale

  void setLocale(Locale locale) {
    setState(() {
      _locale = locale; // Update the locale
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '',
      supportedLocales: [
        const Locale('en', ''), // English
        const Locale('es', ''), // Spanish
      ],
      localizationsDelegates: [
        AppLocalizations.delegate, // Your custom delegate
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: _locale, // Use the selected locale
      home: SplashScreen(),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  double _opacity = 0.0;

  @override
  void initState() {
    super.initState();

    // Start the fade-in animation
    Future.delayed(Duration.zero, () {
      setState(() {
        _opacity = 1.0; // Set opacity to fully visible
      });
    });

    // Navigate to the MainAppScreen after 3 seconds
    Future.delayed(const Duration(seconds: 3), () {
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => MainAppScreen(),
          transitionDuration: Duration.zero,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: null, // No app bar
      body: Container(
        color: Colors.white, // White background
        child: Center(
          child: AnimatedOpacity(
            opacity: _opacity, // Bind to the opacity state
            duration: const Duration(seconds: 2), // Animation duration
            curve: Curves.easeInOut, // Smooth easing curve
            child: Image.asset('images/logo.png'), // Your logo image
          ),
        ),
      ),
    );
  }
}