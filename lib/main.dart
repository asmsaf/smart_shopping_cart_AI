import 'package:flutter/material.dart';
import 'main_app_screen.dart'; // Import the separate file for MainAppScreen
import 'package:window_manager/window_manager.dart'; // Import window_manager

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized(); // Initialize window manager
// Apply critical frameless settings immediately
  await windowManager.setAsFrameless();
  await windowManager.setTitle('');
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);

  // Set window settings
  WindowOptions windowOptions = WindowOptions(
    size: Size(800, 600), // Set initial window size
    center: true, // Center the window on the screen
    backgroundColor: Colors.transparent, // Transparent background
    skipTaskbar: false, // Show in taskbar
    titleBarStyle: TitleBarStyle.hidden,
    title: '',
    // Hide the title bar
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setTitle('');
    await windowManager.setResizable(true);
    await windowManager.setAsFrameless();
    await windowManager.show(); // Show the window
    await windowManager.focus(); // Focus on the window
    await windowManager.setFullScreen(true);
  });

  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '',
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
  // Define the opacity level for the fade-in animation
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
    Future.delayed(Duration(seconds: 3), () {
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
            // Use AnimatedOpacity to create the fade-in effect
            opacity: _opacity, // Bind to the opacity state
            duration: Duration(seconds: 2), // Animation duration
            curve: Curves.easeInOut, // Smooth easing curve
            child: Image.asset('images/logo.png'), // Your logo image
          ),
        ),
      ),
    );
  }
}