import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:async';
import 'localization.dart';
import 'custom_numeric_keyboard.dart';

class WifiSettingPage extends StatefulWidget {
  const WifiSettingPage({super.key});

  @override
  _WifiSettingPageState createState() => _WifiSettingPageState();
}

class _WifiSettingPageState extends State<WifiSettingPage> {
  String _currentSSID = 'Loading...';
  List<String> _availableNetworks = [];
  String? _selectedNetwork;
  final TextEditingController _passwordController = TextEditingController();
  bool isKeyboardVisible = false;
  Timer? _refreshTimer;
  bool _obscurePassword = true;

  final FocusNode _passwordFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _fetchCurrentSSID();
    _fetchAvailableNetworks();

    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted) {
        _fetchAvailableNetworks();
      }
    });

    _passwordFocusNode.addListener(() {
      if (_passwordFocusNode.hasFocus) {
        setState(() {
          isKeyboardVisible = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  void _fetchCurrentSSID() async {
    try {
      final result = await Process.run('nmcli', ['-t', '-f', 'active,ssid', 'dev', 'wifi']);
      final output = result.stdout.toString().trim();
      final currentSSID = output.split('\n').firstWhere((line) => line.startsWith('yes')).split(':')[1];
      if (mounted) {
        setState(() {
          _currentSSID = currentSSID;
        });
      }
    } catch (e) {
      print("Error fetching current SSID: $e");
      if (mounted) {
        setState(() {
          _currentSSID = AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';
        });
      }
    }
  }

  void _fetchAvailableNetworks() async {
    try {
      final result = await Process.run('nmcli', ['-t', '-f', 'ssid', 'dev', 'wifi']);
      final output = result.stdout.toString().trim();
      if (mounted) {
        setState(() {
          _availableNetworks = output.split('\n').where((ssid) => ssid.isNotEmpty).toList();
        });
      }
    } catch (e) {
      print("Error fetching available networks: $e");
      if (mounted) {
        setState(() {
          _availableNetworks = [];
        });
      }
    }
  }

  void _connectToNetwork(String ssid, String password) async {
    try {
      final result = await Process.run('nmcli', ['dev', 'wifi', 'connect', ssid, 'password', password]);
      if (result.exitCode == 0) {
        if (mounted) {
  
          setState(() {
            _currentSSID = ssid;
            _passwordController.clear();
            _selectedNetwork = null;
            isKeyboardVisible = false;
          });
          FocusScope.of(context).unfocus();


        }
      } else {
        if (mounted) {
          
        }
      }
    } catch (e) {
      if (mounted) {
        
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
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Background
            Container(
              decoration: const BoxDecoration(
               
              ),
            ),
            Container(
              color: Colors.black.withOpacity(0.3),
            ),

            // Main Content
            Column(
              children: [
                // Header
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade700,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white, size: 32),
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          Icons.wifi,
                          color: Colors.white,
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)?.translate('wifi_setting') ?? 'WiFi Settings',
                            style: const TextStyle(
                              fontSize: 36,
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        // Refresh button
                        ElevatedButton.icon(
                          onPressed: () {
                            _fetchCurrentSSID();
                            _fetchAvailableNetworks();
                          },
                          icon: const Icon(Icons.refresh, color: Colors.white, size: 24),
                          label: Text(
                            AppLocalizations.of(context)?.translate('refresh') ?? 'Refresh',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue.shade800,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            elevation: 3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Current WiFi Info Panel
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  margin: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.shade200, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.wifi_tethering,
                        size: 40,
                        color: Colors.blue.shade700,
                      ),
                      const SizedBox(width: 15),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.of(context)?.translate('current_network') ?? 'Current Network',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.blue.shade900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _currentSSID,
                            style: const TextStyle(
                              fontSize: 28,
                              color: Colors.black87,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Main Content Area
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Available Networks
                        Expanded(
                          flex: 3,
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.95),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.2),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.network_wifi,
                                      size: 32,
                                      color: Colors.blue.shade700,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      '${AppLocalizations.of(context)?.translate('available_networks') ?? 'Available Networks'} (${_availableNetworks.length})',
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 15),
                                Expanded(
                                  child: _availableNetworks.isEmpty
                                      ? Center(
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                Icons.wifi_off,
                                                size: 80,
                                                color: Colors.grey.shade400,
                                              ),
                                              const SizedBox(height: 20),
                                              Text(
                                                AppLocalizations.of(context)?.translate('no_networks_found') ?? 'No networks found',
                                                style: TextStyle(
                                                  fontSize: 22,
                                                  color: Colors.grey.shade600,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ],
                                          ),
                                        )
                                      : ListView.builder(
                                          physics: const AlwaysScrollableScrollPhysics(),
                                          itemCount: _availableNetworks.length,
                                          itemBuilder: (context, index) {
                                            final network = _availableNetworks[index];
                                            final isSelected = _selectedNetwork == network;
                                            final isConnected = _currentSSID == network;

                                            return Card(
                                              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                              elevation: isSelected ? 6.0 : 2.0,
                                              color: isSelected 
                                                  ? Colors.blue.shade50 
                                                  : (isConnected ? Colors.green.shade50 : Colors.white),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(10),
                                                side: BorderSide(
                                                  color: isSelected 
                                                      ? Colors.blue.shade400 
                                                      : (isConnected ? Colors.green.shade400 : Colors.grey.shade200),
                                                  width: isSelected || isConnected ? 2 : 1,
                                                ),
                                              ),
                                              child: ListTile(
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                                leading: Icon(
                                                  isConnected ? Icons.wifi : Icons.wifi_outlined,
                                                  color: isConnected 
                                                      ? Colors.green.shade700 
                                                      : (isSelected ? Colors.blue.shade700 : Colors.grey.shade600),
                                                  size: 32,
                                                ),
                                                title: Text(
                                                  network,
                                                  style: TextStyle(
                                                    color: Colors.black87,
                                                    fontSize: 20,
                                                    fontWeight: isSelected || isConnected ? FontWeight.bold : FontWeight.normal,
                                                  ),
                                                ),
                                                trailing: isConnected
                                                    ? Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                                        decoration: BoxDecoration(
                                                          color: Colors.green.shade600,
                                                          borderRadius: BorderRadius.circular(20),
                                                        ),
                                                        child: Text(
                                                          AppLocalizations.of(context)?.translate('connected') ?? 'Connected',
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 14,
                                                            fontWeight: FontWeight.bold,
                                                          ),
                                                        ),
                                                      )
                                                    : (isSelected 
                                                        ? Icon(Icons.check_circle, color: Colors.blue.shade700, size: 28)
                                                        : null),
                                                onTap: () {
                                                  setState(() {
                                                    _selectedNetwork = network;
                                                    isKeyboardVisible = true;
                                                  });
                                                  FocusScope.of(context).requestFocus(_passwordFocusNode);
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(width: 20),

                        // Right: Connection Panel
                        Expanded(
                          flex: 3,
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.95),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.2),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.lock,
                                      size: 32,
                                      color: Colors.blue.shade700,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.of(context)?.translate('connection_details') ?? 'Connection Details',
                                        style: const TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 20),

                                // Selected Network Display
                                if (_selectedNetwork != null) ...[
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade50,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.blue.shade200),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          AppLocalizations.of(context)?.translate('selected_network') ?? 'Selected Network',
                                          style: TextStyle(
                                            fontSize: 16,
                                            color: Colors.blue.shade900,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          _selectedNetwork!,
                                          style: const TextStyle(
                                            fontSize: 24,
                                            color: Colors.black87,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                ],

                                // Password Input
                                MouseRegion(
                                  cursor: SystemMouseCursors.text,
                                  child: TextField(
                                    controller: _passwordController,
                                    focusNode: _passwordFocusNode,
                                    obscureText: _obscurePassword,                    // ← dynamic
                                    enableInteractiveSelection: true,
                                    enabled: _selectedNetwork != null,
                                    showCursor: true,
                                    style: const TextStyle(fontSize: 20),
                                    onTap: () {
                                      setState(() {
                                        isKeyboardVisible = true;
                                      });
                                    },
                                    decoration: InputDecoration(
                                      labelText: AppLocalizations.of(context)?.translate('password') ?? 'Password',
                                      labelStyle: const TextStyle(fontSize: 22),
                                      hintText: AppLocalizations.of(context)?.translate('enterwifipassword') ?? 'Enter Wi-Fi password',
                                      hintStyle: TextStyle(fontSize: 20, color: Colors.grey.shade400),
                                      
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(color: Colors.grey.shade300, width: 2),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(color: Colors.grey.shade300, width: 2),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(
                                          color: Colors.blue.shade600,
                                          width: 2.5,
                                        ),
                                      ),
                                      
                                      filled: true,
                                      fillColor: _selectedNetwork != null ? Colors.white : Colors.grey.shade100,
                                      
                                      prefixIcon: Icon(
                                        Icons.lock_outline,
                                        color: _selectedNetwork != null ? Colors.blue.shade600 : Colors.grey.shade400,
                                        size: 30,
                                      ),
                                      
                                      // ── Added suffix with show/hide toggle ──
                                      suffixIcon: _selectedNetwork != null && _passwordController.text.isNotEmpty
                                          ? IconButton(
                                              icon: Icon(
                                                _obscurePassword ? Icons.visibility_off : Icons.visibility,
                                                color: Colors.blue.shade700,
                                                size: 30,
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  _obscurePassword = !_obscurePassword;
                                                });
                                              },
                                              
                                            )
                                          : null,
                                          
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 30),

                                // Connect Button
                                SizedBox(
                                  width: double.infinity,
                                  height: 60,
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.wifi_find, color: Colors.white, size: 28),
                                    label: Text(
                                      AppLocalizations.of(context)?.translate('connect') ?? 'Connect',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 24,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: (_selectedNetwork != null && _passwordController.text.isNotEmpty)
                                          ? Colors.blue.shade700
                                          : Colors.grey.shade400,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      elevation: 5,
                                    ),
                                    onPressed: (_selectedNetwork != null && _passwordController.text.isNotEmpty)
                                        ? () {
                                            final password = _passwordController.text;
                                            if (password.isNotEmpty && _selectedNetwork != null) {
                                              _connectToNetwork(_selectedNetwork!, password);
                                            }
                                          }
                                        : null,
                                  ),
                                ),

                                const Spacer(),

                                // Help Text
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.amber.shade200),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.info_outline, color: Colors.amber.shade700, size: 24),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          AppLocalizations.of(context)?.translate('wifi_help_text') ?? 
                                              'Select a network and enter the password to connect',
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Colors.amber.shade900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),

            // Custom Keyboard
            if (isKeyboardVisible)
              Align(
                alignment: Alignment.bottomCenter,
                child: CustomKeyboard(
                  controller: _passwordController,
                  onDone: () {
                    setState(() {
                      isKeyboardVisible = false;
                    });
                    FocusScope.of(context).unfocus();
                  },
                  locale: Localizations.localeOf(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}