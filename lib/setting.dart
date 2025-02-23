import 'package:flutter/material.dart';
import 'wifi_setting.dart';
import 'localization.dart'; // Import localization file

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white54,
        title: Text(
          AppLocalizations.of(context)?.translate('settings_title') ?? 'System Settings',
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background image
          Container(
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('images/SplashBackground.png'), // Same background as main_app_screen.dart
                fit: BoxFit.cover,
              ),
            ),
          ),
          // Semi-transparent overlay
          Container(
            color: Colors.black.withOpacity(0.2),
          ),
          // Buttons in the center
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
                      icon: Icons.wifi,
                      text: AppLocalizations.of(context)?.translate('wifi_setting') ?? 'WiFi Setting',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const WifiSettingPage(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 200, // Fixed width for both buttons
                    child: SimpleButton(
                      icon: Icons.brightness_6,
                      text: AppLocalizations.of(context)?.translate('reset') ?? 'Reboot',
                      onPressed: () {

                      },
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 200, // Fixed width for both buttons
                    child: SimpleButton(
                      icon: Icons.restart_alt,
                      text: AppLocalizations.of(context)?.translate('power_off') ?? 'Power Off',
                      onPressed: () {
                        // Add functionality for Reset Preferences
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Reuse the SimpleButton widget from main_app_screen.dart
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