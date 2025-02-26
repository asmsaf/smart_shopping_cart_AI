import 'package:flutter/material.dart';
import 'wifi_setting.dart';
import 'localization.dart'; // Import localization file
import 'dart:io';
import 'dart:convert';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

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