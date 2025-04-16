import 'package:flutter/material.dart';
import 'wifi_setting.dart';
import 'localization.dart'; // Import localization file
import 'dart:io';
import 'dart:convert';
import 'database_helper.dart'; // Add this import

class SettingsPage extends StatelessWidget {
  final DatabaseHelper dbHelper = DatabaseHelper(); // Add this line
   SettingsPage({super.key});

  Future<void> rebootSystem() async {
    try {
      // Start the process
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/reboot'], // -S option to read password from stdin
        environment: Platform.environment,
      );

      // Provide the password to the process's stdin
      process.stdin.writeln('Asmsaf1657\$'); // Replace with the actual password
      await process.stdin.flush(); // Ensure the password is sent

      // Wait for the process to complete
      final exitCode = await process.exitCode;
      final stdout = await process.stdout.transform(utf8.decoder).join();
      final stderr = await process.stderr.transform(utf8.decoder).join();

      // Log the results
      print('Exit Code: $exitCode');
      print('Stdout: $stdout');
      print('Stderr: $stderr');

      if (exitCode != 0) {
        print('Reboot failed with exit code $exitCode');
      }
    } catch (e) {
      print('Error during reboot: $e');
    }
  }

  Future<void> powerOffSystem() async {
    try {
      Map<String, String> env = Platform.environment;
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/shutdown', '-h', 'now'], // -S option to read password from stdin
        environment: Platform.environment,
      );
      process.stdin.writeln('Asmsaf1657\$');
      // Log the results
      print('Exit Code: $exitCode');
      print('Stdout: $stdout');
      print('Stderr: $stderr');
      if (exitCode != 0) {
        print('Power off failed with exit code $exitCode');
      }
    } catch (e) {
      print('Error during power off: $e');
    }
  }

  Future<void> _confirmAndReboot(BuildContext context) async {
    final localizations = AppLocalizations.of(context);
    bool confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title:  Text(localizations?.translate('confirmreboot') ?? 'Confirm Reboot'),
        content:  Text(localizations?.translate('areyousurereboot') ?? 'Are you sure you want to reboot the system?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(localizations?.translate('cancel') ?? 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(localizations?.translate('reboot') ?? 'Reboot'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await rebootSystem();
    }
  }

  Future<void> _confirmAndPowerOff(BuildContext context) async {
    final localizations = AppLocalizations.of(context);
    bool confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title:  Text(localizations?.translate('confirmpoweroff') ?? 'Confirm Power Off'),
        content:  Text(localizations?.translate('areyousurepoweroff') ?? 'Are you sure you want to power off the system?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(localizations?.translate('cancel') ?? 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(localizations?.translate('poweroff') ?? 'Power Off'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await powerOffSystem();
    }
  }
  /*Future<void> _changeLogoAndReboot(BuildContext context) async {
  final localizations = AppLocalizations.of(context);
  bool confirm = await showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(localizations?.translate('confirmlogocharge') ?? 'Confirm Logo Change'),
      content: Text(localizations?.translate('areyousurelogochange') ?? 'Are you sure you want to change the logo? This will delete the current logo and reboot the system.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(localizations?.translate('cancel') ?? 'Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(localizations?.translate('change') ?? 'Change'),
        ),
      ],
    ),
  );

  if (confirm == true) {
    try {
      // Get store code from database
      final String codeCart = await dbHelper.getRaspberryPiSerial();
      final String codeStore = await dbHelper.getcodestore(codeCart);
       log.log('codeStore= $codeStore', level: LogLevel.info);
      if (codeStore != '') {
        final String logoFileName = 'logo$codeStore.png';
        final String logoPath = '/home/asmsaf/drovver/images/$logoFileName'; // Assuming this is the actual file name to delete
         log.log('logoPath= $logoPath', level: LogLevel.info);
        // Delete the logo file
        File logoFile = File(logoPath);
        if (await logoFile.exists()) {
          await logoFile.delete();
          print('Logo file $logoPath deleted successfully');
        } else {
          print('Logo file $logoPath not found');
        }
        
        // Reboot the system
        await rebootSystem();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cart info not found in local database.')),
        );
      }
    } catch (e) {
      print('Error during logo change: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error changing logo: $e')),
      );
    }
  }
}*/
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
                 /* const SizedBox(width: 20),
                  SizedBox(
                    width: 200, // Fixed width for both buttons
                    child: SimpleButton(
                      icon: Icons.reset_tv,
                      text: AppLocalizations.of(context)?.translate('logo') ?? 'Logo Update',
                      onPressed: () async {
                        // Fetch cart info from the local database
                        final String codeCart = await dbHelper.getRaspberryPiSerial();
                        final cartInfo = await dbHelper.getCartInfo(codeCart);
                        if (cartInfo != null) {
                          final int codeStore = cartInfo['code_store'];
                          // Navigate to LogoUploadPage with codeCart and codeStore
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => LogoUploadPage(
                                codeCart: codeCart,
                                codeStore: codeStore,
                              ),
                            ),
                          );
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Cart info not found in local database.')),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 200,
                    child: SimpleButton(
                      icon: Icons.image,
                      text: AppLocalizations.of(context)?.translate('change_logo') ?? 'Change Logo',
                      onPressed: () => _changeLogoAndReboot(context),
                    ),
                  ),*/
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 200, // Fixed width for both buttons
                    child: SimpleButton(
                      icon: Icons.reset_tv,
                      text: AppLocalizations.of(context)?.translate('reset') ?? 'Reboot',
                      onPressed: () => _confirmAndReboot(context),
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 200, // Fixed width for both buttons
                    child: SimpleButton(
                      icon: Icons.power_off,
                      text: AppLocalizations.of(context)?.translate('power_off') ?? 'Power Off',
                      onPressed: () => _confirmAndPowerOff(context),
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