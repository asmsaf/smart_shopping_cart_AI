import 'package:flutter/material.dart';
import 'dart:io'; // For running Linux commands
import 'package:virtual_keyboard_custom_layout_onex/virtual_keyboard_custom_layout_onex.dart';
import 'dart:async';
import 'localization.dart';

class WifiSettingPage extends StatefulWidget {
  const WifiSettingPage({super.key});

  @override
  _WifiSettingPageState createState() => _WifiSettingPageState();
}

class _WifiSettingPageState extends State<WifiSettingPage> {
  bool shiftEnabled = false;
  bool isNumericMode = false;
  String _currentSSID = 'Loading...';
  List<String> _availableNetworks = [];
  String? _selectedNetwork;
  final TextEditingController _passwordController = TextEditingController();
  var isKeyboardVisible = false;
  var controllerKeyboard = TextEditingController();

  // custom sumit half specify keyboard default language layout
  TypeLayout typeLayout = TypeLayout.alphabet;

  // custom sumit
  late String userLanguage = "english";
  // custom ends

  final FocusNode _passwordFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _fetchCurrentSSID();
    _fetchAvailableNetworks();

    // Start a timer to update the network list every 10 seconds
    Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted) {
        _fetchAvailableNetworks();
      }
    });

    _passwordFocusNode.addListener(() {
      if (_passwordFocusNode.hasFocus) {
        isKeyboardVisible = true;
      } else {
       // isKeyboardVisible = false;
      }
    });
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    var isKeyboardVisible = false; // Hide keyboard when disposing
    super.dispose();
  }


  void _fetchCurrentSSID() async {
    try {
      final result = await Process.run('nmcli', ['-t', '-f', 'active,ssid', 'dev', 'wifi']);
      final output = result.stdout.toString().trim();
      final currentSSID = output.split('\n').firstWhere((line) => line.startsWith('yes')).split(':')[1];
      setState(() {
        _currentSSID = currentSSID;
      });
    } catch (e) {
      print("Error fetching current SSID: $e");
      setState(() {
        _currentSSID = AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';
      });
    }
  }

  void _fetchAvailableNetworks() async {
    try {
      final result = await Process.run('nmcli', ['-t', '-f', 'ssid', 'dev', 'wifi']);
      final output = result.stdout.toString().trim();
      setState(() {
        _availableNetworks = output.split('\n');
      });
    } catch (e) {
      print("Error fetching available networks: $e");
      setState(() {
        _availableNetworks = [];
      });
    }
  }

  void _connectToNetwork(String ssid, String password) async {
    try {
      // Attempt to connect to the network using the provided password
      final result = await Process.run('nmcli', ['dev', 'wifi', 'connect', ssid, 'password', password]);

      if (result.exitCode == 0) { // Successful connection
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context)?.translate('connectedto') ?? 'Connected to $ssid')),
          );
          setState(() {
            _currentSSID = ssid; // Set the selected SSID as the current SSID
          });
        }
      } else { // Failed connection
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text((AppLocalizations.of(context)?.translate('failedtoconnect') ?? 'Failed to connect to {ssid}:').replaceAll('{ssid}', ssid)
                +' '+
                AppLocalizations.of(context)!.translate('incorrectpassword') ?? 'Incorrect password'),)
            );

          setState(() {
            _currentSSID = AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'; // Set the current SSID to "Unknown"
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text((AppLocalizations.of(context)?.translate('failedtoconnect') ?? 'Failed to connect to {ssid}:').replaceAll('{ssid}',
              ssid)+' '+ e.toString()
           ),
          ),
        );
        setState(() {
          _currentSSID = AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';  // Set the current SSID to "Unknown" on error
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        setState(() {
          isKeyboardVisible = false;
        });
      },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          AppLocalizations.of(context)?.translate('wifi_setting') ?? 'WiFi Setting',
        ),

      backgroundColor: Colors.white54,
      ),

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
          Container(
            color: Colors.black.withOpacity(0.2),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                SizedBox(
                  width: 450,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.5),
                              blurRadius: 10,
                              offset: const Offset(4, 4),
                            ),
                          ],
                        ),
                        child: Text((AppLocalizations.of(context)?.translate('currentwifi') ?? 'Current Wi-Fi: {ssid}').replaceAll('{ssid}', _currentSSID),
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.5),
                                blurRadius: 10,
                                offset: const Offset(4, 4),
                              ),
                            ],
                          ),
                          child: ListView.builder(
                            itemCount: _availableNetworks.length,
                            itemBuilder: (context, index) {
                              final network = _availableNetworks[index];
                              return ListTile(
                                title: Text(
                                  network,
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 16,
                                  ),
                                ),
                                onTap: () {
                                  setState(() {
                                    _selectedNetwork = network;
                                  });
                                  FocusScope.of(context).requestFocus(_passwordFocusNode);
                                },
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.5),
                              blurRadius: 10,
                              offset: const Offset(4, 4),
                            ),
                          ],
                        ),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.text,
                          child: TextField(
                            controller: _passwordController,
                            focusNode: _passwordFocusNode,
                            obscureText: true,
                            enableInteractiveSelection: true,
                            enabled: true,
                            showCursor: true,
                            mouseCursor: WidgetStateMouseCursor.clickable,
                            onTap: (){
                                      setState(() {
                                      isKeyboardVisible = true;
                                      controllerKeyboard = _passwordController;
                                      });
                                      },
                            decoration: InputDecoration(
                              labelText: AppLocalizations.of(context)?.translate('password') ?? 'Password',
                              hintText: AppLocalizations.of(context)?.translate('enterwifipassword') ?? 'Enter Wi-Fi password',
                              border: const OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                  color: Theme.of(context).primaryColor,
                                  width: 2.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: 200, // Fixed width for both buttons
                        child: SimpleButton(
                          icon: Icons.wifi_find,
                          text: AppLocalizations.of(context)?.translate('connect') ?? 'Connect',
                          onPressed: () {
                            final password = _passwordController.text;
                            if (password.isNotEmpty && _selectedNetwork != null) {
                              _connectToNetwork(_selectedNetwork!, password);
                              isKeyboardVisible=false;
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                 SnackBar(content: Text(AppLocalizations.of(context)?.translate('pleaseenterapassword') ?? 'Please enter a password')),
                              );
                            }
                          },
                        ),
                      ),

                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isKeyboardVisible)
            Align(
              alignment: Alignment.bottomCenter,
              child: KeyboardAux(
                languageChangeCallback: () {
                  //showSelectionDialog();
                },
                controller: controllerKeyboard,
                typeLayout: typeLayout,
                keyboardLanguage: userLanguage,
              ),
            ),
        ],
      ),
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