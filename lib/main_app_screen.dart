import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'localization.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'dart:math' as math;

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Language Selector',
      supportedLocales: [
        const Locale('en', ''), // English
        const Locale('es', ''), // Spanish
      ],
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: (locale, supportedLocales) {
        for (var supportedLocale in supportedLocales) {
          if (supportedLocale.languageCode == locale?.languageCode) {
            return supportedLocale;
          }
        }
        return supportedLocales.first;
      },
      home: MainAppScreen(),
    );
  }
}

class MainAppScreen extends StatefulWidget {
  const MainAppScreen({super.key});

  @override
  _MainAppScreenState createState() => _MainAppScreenState();
}

class _MainAppScreenState extends State<MainAppScreen> with TickerProviderStateMixin {
  int batteryPercentage = 100;
  double _opacity = 0.8; // Opacity for fade-in effect
  String currentTime = '';
  Locale _currentLocale = const Locale('en', ''); // Default locale
  late Timer _timer;

  late AnimationController _rotationController; // Controller for rotation animation

  @override
  void initState() {
    super.initState();

    // Initialize fade-in animation
    Future.delayed(Duration.zero, () {
      setState(() {
        _opacity = 1.0; // Set opacity to fully visible
      });
    });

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
  }

  @override
  void dispose() {
    _timer.cancel();
    _rotationController.dispose(); // Dispose of the animation controller
    super.dispose();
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

  void _changeLanguage(Locale locale) {
    if (!mounted) return;
    setState(() {
      _currentLocale = locale;
    });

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
          home: MainAppScreen(),
        ),
      ),
    );
  }

  void _showLanguageMenu(BuildContext context) {
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(200, 50, 0, 0), // Position near the bottom right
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
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _opacity, // Bind to the opacity state
      duration: Duration(seconds: 5), // Animation duration
      curve: Curves.elasticOut, // Smooth easing curve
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
              color: Colors.black.withOpacity(0.5),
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
                      AppLocalizations.of(context)?.translate('battery_percentage').replaceAll('%s', '$batteryPercentage') ?? 'Battery: $batteryPercentage%',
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
                  AppLocalizations.of(context)?.translate('current_time').replaceAll('%s', currentTime) ?? 'Time: $currentTime',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            // Language icon in top right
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
                padding: const EdgeInsets.all(20.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedButton(
                      icon: Icons.shopping_cart,
                      text: AppLocalizations.of(context)?.translate('start_shopping') ?? 'Start Shopping',
                      onPressed: () {},
                    ),
                    const SizedBox(width: 20),
                    AnimatedButton(
                      icon: Icons.help,
                      text: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// Custom Animated Button Widget remains unchanged
class AnimatedButton extends StatefulWidget {
  final IconData? icon;
  final String text;
  final VoidCallback onPressed;

  const AnimatedButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
  });

  @override
  _AnimatedButtonState createState() => _AnimatedButtonState();
}

class _AnimatedButtonState extends State<AnimatedButton>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _gradientAnimation;
  late AnimationController _pressController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    );
    _gradientAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    )..addListener(() {
      if (mounted) setState(() {});
    });
    _controller.repeat(reverse: true);

    _pressController = AnimationController(
      duration: const Duration(milliseconds: 100),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _pressController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _pressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (details) {
        _pressController.forward();
      },
      onTapUp: (details) {
        _pressController.reverse();
        widget.onPressed.call();
      },
      onTapCancel: () {
        _pressController.reverse();
      },
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: Container(
          width: 200,
          height: 60,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.blue.shade800.withOpacity(_gradientAnimation.value),
                Colors.blue.shade400.withOpacity(_gradientAnimation.value),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.blue.shade900.withOpacity(0.5),
                blurRadius: 10,
                offset: const Offset(4, 4),
              ),
            ],
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  color: Colors.white,
                  size: 24,
                ),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  widget.text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}