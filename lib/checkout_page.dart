import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:smart_shopping_cart/invoice_list.dart';
import 'dart:convert';
import 'dart:async';
import 'main.dart' as mainglobals;
import 'package:http/http.dart' as http;
import 'custom_just_numeric_keyboard.dart';
import 'logging_service.dart';
import 'localization.dart';
import 'them_manager.dart';
import 'dart:math';  // Add this for Random
import 'package:qr_flutter/qr_flutter.dart';
import 'inactivity_service.dart';
import 'ad_controller.dart';
import 'manager_override_dialog.dart';
import 'manager_barcode_service.dart';
import 'manager_settings_helper.dart';

bool completeCheckout=false;
bool _isShowingWeightWarning = false;
bool _isManagerDialogShowing = false;
class CheckoutPage extends StatefulWidget {
  final List<Map<String, dynamic>> products;
  final double total;
  final double taxAmount;
  final double discountAmount;
  final double originalPrice;
  final Map<String, dynamic>? customerInfo;
  final double totalWeight;
  final void Function({bool? triggerLogin}) onNavigateBack; // ✅ Updated
  final VoidCallback onNavigateToMain; // ✅ ADD THIS
  
  final bool isActive; // ✅ ADD THIS
  


  const CheckoutPage({
    super.key,
    required this.products,
    required this.total,
    required this.taxAmount,
    required this.originalPrice,
    required this.discountAmount,
    this.customerInfo,
    required this.totalWeight,
    required this.onNavigateBack,
    required this.onNavigateToMain, // ✅ ADD THIS
    this.isActive = false, // ✅ ADD THIS

  });

  @override
  _CheckoutPageState createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> 
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _couponController = TextEditingController();
  final FocusNode _couponFocusNode = FocusNode();
  double _finalTotal = 0.0;
  double _totalDiscount = 0.0;
  double _totalWeight=0.0;
  double _totalCouponDiscount = 0.0;
  double _totalLoyaltyDiscount = 0.0;
  double _finalCouponDiscount = 0.0;
  bool _isProcessingCoupon = false;
  bool _showKeyboard = true;
  bool _isDisposed = false;
  final LoggingService log = LoggingService();
  Map<String, dynamic>? _currentCustomerInfo; // ✅ Track customer info
  // ✅ ADD: Weight monitoring variables
  Timer? _weightMonitorTimer;
  double? _initialWeight;
  double? _currentWeight;
  
  bool _paymentCompleted = false; // ✅ NEW: Track payment completion
  static const double _weightTolerance = 0.005; // 10g tolerance
  static const int _stabilityReadings = 3;
  List<double> _weightHistory = [];
  OverlayEntry? _weightWarningOverlay; // ✅ NEW: For dismissible overlay
  bool _isProcessingActivation = false; // ✅ ADD THIS
  Timer? _activationDebounceTimer;     // ✅ ADD THIS
  final Object _managerScannerOwner = Object();
  
  bool _isHandlingManagerBarcode = false;
  @override
  bool get wantKeepAlive => true; // ✅ Keep alive
  @override
  void initState() {
    super.initState();
    /*_calculateTotals();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCouponField();
       // ✅ ADD THIS
    });*/
  }
  void _activateManagerScanner() {
  ManagerBarcodeService.instance.activate(
    owner: _managerScannerOwner,
    onManagerScan: _onManagerBarcodeScanned,
  );
}

void _deactivateManagerScanner() {
  ManagerBarcodeService.instance.deactivate(_managerScannerOwner);
}

Future<double> _getLiveWeight() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/weight'))
        .timeout(const Duration(milliseconds: 1000));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return (data['weight'] as num?)?.toDouble() ?? (_currentWeight ?? _totalWeight);
    }
  } catch (_) {}
  return _currentWeight ?? _totalWeight;
}

Future<void> _dismissBlockingDialogsForManager() async {
  if (!mounted) return;

  if (_isShowingWeightWarning) {
    print('🔑 Closing weight warning before manager dialog');

    try {
     _dismissWeightWarning();
    } catch (_) {}
 
    if (mounted) {
      setState(() {
        _isShowingWeightWarning = false;
      });
    }
  }
}

// ==================== MANAGER BARCODE HANDLER ====================

Future<void> _onManagerBarcodeScanned(String barcode) async {
  if (!mounted) return;
  if (_isHandlingManagerBarcode || _isManagerDialogShowing) return;

  print('🔑 Manager barcode in CheckoutPage: $barcode');

  _isHandlingManagerBarcode = true;

  try {
    _stopWeightMonitoring();
    final liveWeight = await _getLiveWeight();

    if (!mounted) return;
    _isManagerDialogShowing = true;

    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');

    final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);

    if (managerData != null) {
      final int managerRole = managerData['role'] ?? 0;

      if (managerRole == 0) {
        // Role 0 → Direct Weight Override
        showManagerOverrideDialogInPlace(
          context: context,
          products: widget.products,
          currentWeight: liveWeight,
          expectedWeight: _totalWeight,
          diffrenceWeightTolerance: _weightTolerance,
        );
      } else {
        // Role > 0 → Show Manager Menu
        _showManagerMenu(liveWeight: liveWeight);
      }
    } else {
      _showMessage(
        AppLocalizations.of(context)?.translate('invalid_manager_barcode') ?? 
        'Invalid manager barcode',
        isError: true,
      );
    }
  } finally {
    _isManagerDialogShowing = false;
    _isHandlingManagerBarcode = false;

    if (mounted && widget.isActive && !_paymentCompleted) {
      _startWeightMonitoring();
      _focusCouponField();
    }
  }
}
// ==================== MANAGER MENU ====================

void _showManagerMenu({required double liveWeight}) {
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withOpacity(0.7),
    pageBuilder: (context, _, __) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.blue.shade800, Colors.indigo.shade900],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.admin_panel_settings, size: 60, color: Colors.white),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)?.translate('manager_menu') ?? 'Manager Menu',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            const SizedBox(height: 24),

            // Weight Override
            _buildManagerOption(
              icon: Icons.scale,
              title: AppLocalizations.of(context)?.translate('weight_override') ?? 'Weight Override',
              subtitle: AppLocalizations.of(context)?.translate('handle_weight_discrepancy') ?? 'Handle weight discrepancy',
              onTap: () {
                Navigator.pop(context);
                showManagerOverrideDialogInPlace(
                  context: context,
                  products: widget.products,
                  currentWeight: liveWeight,
                  expectedWeight: _totalWeight,
                  diffrenceWeightTolerance: _weightTolerance,
                );
              },
            ),

            const SizedBox(height: 12),

            // System Settings
            _buildManagerOption(
              icon: Icons.settings,
              title: AppLocalizations.of(context)?.translate('system_settings') ?? 'System Settings',
              subtitle: AppLocalizations.of(context)?.translate('wifi_reboot_tools') ?? 'WiFi, Reboot, Tools',
              onTap: () {
                Navigator.pop(context);
                ManagerSettingsHelper.instance.showManagerSettingsDialog(
                  context: context,
                  onClosed: () {
                    InactivityService().reset();
                    if (mounted && widget.isActive && !_paymentCompleted) {
                      _startWeightMonitoring();
                      _focusCouponField();
                    }
                  },
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

// ==================== HELPER WIDGET ====================

Widget _buildManagerOption({
  required IconData icon,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return Material(
    color: Colors.white.withOpacity(0.15),
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: Colors.white, size: 32),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, 
                      style: const TextStyle(
                        fontSize: 20, 
                        fontWeight: FontWeight.bold, 
                        color: Colors.white
                      )),
                  Text(subtitle, 
                      style: TextStyle(
                        fontSize: 15, 
                        color: Colors.white.withOpacity(0.8)
                      )),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios, color: Colors.white70),
          ],
        ),
      ),
    ),
  );
}
  ///////////////////////////////////////////weight/////////////////////////////////////////////
 void _startWeightMonitoring() {
  if (!mounted || _paymentCompleted ) {
    print('💳 Payment completed - not starting weight monitoring');
    return;
  }
  
  print('🔍 Starting weight monitoring in checkout');
  
  _stopWeightMonitoring(); // Clean up any existing timer
  
  // Get initial weight
  //_fetchInitialWeight();
  
  // Start periodic monitoring
  _weightMonitorTimer = Timer.periodic(
    const Duration(milliseconds: 800),
    (_) => _checkWeightChange(),
  );
}

// ✅ Stop weight monitoring
void _stopWeightMonitoring() {
  if (!mounted) return;
  print('🛑 Stopping weight monitoring in checkout');
  _weightMonitorTimer?.cancel();
  _weightMonitorTimer = null;
  _weightHistory.clear();
}

// ✅ Fetch initial weight
Future<void> _fetchInitialWeight() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/weight'))
        .timeout(const Duration(milliseconds: 1000));
    
    if (response.statusCode == 200 && mounted) {
      final data = json.decode(response.body);
      final weight = (data['weight'] as num?)?.toDouble() ?? 0.0;
      
      setState(() {
        _initialWeight = double.parse(weight.toStringAsFixed(3));
        _currentWeight = _initialWeight;
      });
      
      print('⚖️ Initial checkout weight: $_initialWeight kg');
    }
  } catch (e) {
    print('❌ Error fetching initial weight: $e');
  }
}
// ✅ ADD this method in _CheckoutPageState
void _cleanupAfterCompletion() {
  print('🧹 _cleanupAfterCompletion called');
  
  // Stop weight monitoring
  _stopWeightMonitoring();
  
  // Reset payment completed flag
  if (mounted) {
    setState(() {
      _paymentCompleted = false;
      _isShowingWeightWarning = false;
    });
  }
  
  // Dismiss any warnings
  _dismissWeightWarning();
  
  print('✅ Cleanup complete - weight monitoring stopped, flags reset');
}
Future<void> _playAudio(String audioKey) async {
    try {
      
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
      final result = await Process.run(
        'mpg123',
        ['-a', 'bluealsa:HCI=hci0,NAME="TSCO-TS2321",PROFILE=a2dp', fullPath],
        runInShell: true,
      );
      if (result.exitCode != 0) {
        print('Playback failed: ${result.stderr}');
        await Process.run('paplay', [fullPath]);
      }
    } catch (e) {
      print('Audio playback error: $e');
    }
  }
// ✅ Check for weight changes
Future<void> _checkWeightChange() async {
  if (!mounted ) {
    return;
  }
  
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/weight'))
        .timeout(const Duration(milliseconds: 1000));
    
    if (response.statusCode == 200 && mounted) {
      final data = json.decode(response.body);
      final rawWeight = (data['weight'] as num?)?.toDouble() ?? 0.0;
      final weight = double.parse(rawWeight.toStringAsFixed(3));
      
      // Update weight history
      _weightHistory.add(weight);
      if (_weightHistory.length > _stabilityReadings) {
        _weightHistory.removeAt(0);
      }
      
      // Check if weight is stable
      if (_weightHistory.length >= _stabilityReadings) {
        final isStable = _isWeightStable();
        
        if (isStable) {
          final avgWeight = _weightHistory.reduce((a, b) => a + b) / _weightHistory.length;
          final weightChange = avgWeight - _totalWeight;
          
          setState(() {
            _currentWeight = avgWeight;
          });
          
          if (!_paymentCompleted) {
            // ✅ BEFORE PAYMENT: Block BOTH add AND remove
            if (weightChange.abs() > _weightTolerance  && !_isShowingWeightWarning ) {
              print('⚠️ Weight change detected (before payment): ${weightChange.toStringAsFixed(3)} kg');
              _showProductChangeWarning(isIncrease: weightChange > 0);
            } else if (weightChange.abs() <= _weightTolerance && _isShowingWeightWarning) {
              print('✅ Weight normalized');
              _dismissWeightWarning();
            }
          } else {
            // ✅ AFTER PAYMENT: ONLY check if weight INCREASED (adding products)
            // DO NOT show warning for decreases - user is removing items (allowed)
            if (weightChange > _weightTolerance) {
              // Weight is HIGHER than payment baseline → User trying to ADD
              if (!_isShowingWeightWarning) {
                print('⚠️ User trying to ADD product after payment: ${weightChange.toStringAsFixed(3)} kg');
                _showProductAddedAfterPaymentWarning();
              }
            } else if (weightChange < -_weightTolerance) {
              // ✅ Weight DECREASED - user is removing items (ALLOWED)
              // Update baseline to new lower weight as user removes items
              if (_isShowingWeightWarning) {
                print('✅ Product removed - dismissing warning');
                _dismissWeightWarning();
              }
              // ✅ IMPORTANT: Update baseline to track ongoing removal
              //_initialWeight = avgWeight;
              print('📊 Updated baseline weight to: ${_initialWeight!.toStringAsFixed(3)} kg (item removed)');
            } else {
              // Weight is stable around baseline
              if (_isShowingWeightWarning) {
                _dismissWeightWarning();
              }
            }
          }
        }
      }
    }
  } catch (e) {
    // Silent fail
  }
}
// ✅ NEW: Warning for adding products AFTER payment
void _showProductAddedAfterPaymentWarning() async {
  if (_isShowingWeightWarning || !mounted || _isManagerDialogShowing) return;
  
  setState(() {
    _isShowingWeightWarning = true;
  });
  
  // Turn on yellow LED
  try {
    await http.get(Uri.parse('http://localhost:8001/led/yellow/on'))
        .timeout(const Duration(milliseconds: 500));
  } catch (e) {
    print('❌ Error turning on LED: $e');
  }
  
  if (!mounted) return;
  
  String message = AppLocalizations.of(context)?.translate('cannot_add_after_payment') ??
      'Payment completed!\n\nYou cannot add new products.\n\nPlease remove the item.';
  InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
   _playAudio("product_add_after_payment_audio");
  _showMessage(message, isError: true);
}
// ✅ Check if weight readings are stable
bool _isWeightStable() {
  if (_weightHistory.length < _stabilityReadings) return false;
  
  double maxDiff = 0.0;
  for (int i = 1; i < _weightHistory.length; i++) {
    final diff = (_weightHistory[i] - _weightHistory[i - 1]).abs();
    maxDiff = max(maxDiff, diff);
  }
  
  return maxDiff < 0.003; // 3g stability threshold
}

// ✅ REPLACE _showProductAddedWarning with this:
void _showProductChangeWarning({required bool isIncrease}) async {
  InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
  if (_isShowingWeightWarning || !mounted || _paymentCompleted || _isManagerDialogShowing) return;
  
  setState(() {
    _isShowingWeightWarning = true;
  });
  
  // Turn on yellow LED
  try {
    await http.get(Uri.parse('http://localhost:8001/led/yellow/on'))
        .timeout(const Duration(milliseconds: 500));
  } catch (e) {
    print('❌ Error turning on LED: $e');
  }
  
  if (!mounted) return;
  
  String message;
  if (isIncrease) {
    _playAudio("product_add_after_checkout_audio");
    message = AppLocalizations.of(context)?.translate('cannot_add_product_in_checkout') ??
        'You cannot add products during checkout!\n\nPlease remove the item and go back to the shopping screen.';
     _showMessage(message, isError: true);    
  } else {
    
    message = AppLocalizations.of(context)?.translate('cannot_remove_product_in_checkout') ??
        'You cannot remove products during checkout!\n\nPlease return the item to complete checkout.';
     _playAudio("product_remove_after_checkout_audio");   
     _showMessage(message, isError: true);
  }
  
 
}
// ✅ Dismiss warning when weight returns to normal
void _dismissWeightWarning() async {
  if (!_isShowingWeightWarning || !mounted) return;
  
  print('✅ Dismissing weight warning - product removed');
  if(!_isManagerDialogShowing)
  {
    // Close any open dialogs
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    
    // Turn off yellow LED
    try {
      await http.get(Uri.parse('http://localhost:8001/led/yellow/off'))
          .timeout(const Duration(milliseconds: 500));
    } catch (e) {
      print('❌ Error turning off LED: $e');
    }
    
    if (mounted) {
      setState(() {
        _isShowingWeightWarning = false;
      });
    }
    
    // Reset weight monitoring with current weight as new baseline
    _resetWeightMonitoring();
  }
}

// ✅ Reset weight monitoring after warning
void _resetWeightMonitoring() {
  _weightHistory.clear();
  //_fetchInitialWeight(); // Re-fetch current weight as new baseline
}

// ✅ ADD: Styled message dialog (same as your _showMessage)
void _showMessage(String message, {bool isError = false}) {
  if (!mounted) return;
  InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.4),
    transitionDuration: const Duration(milliseconds: 300),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.3),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        )),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      // ✅ REMOVED: Auto dismiss timer (will dismiss when weight normalizes)
      
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isError
                  ? [ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                    ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),]
                  : [
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(25),
            boxShadow: [
              BoxShadow(
                color: isError 
                    ? Colors.red.withOpacity(0.4)
                    : Colors.black.withOpacity(0.3),
                blurRadius: 25,
                offset: const Offset(0, 10),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  isError ? Icons.error_outline : Icons.info_outline,
                  color: Colors.white,
                  size: 50,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 20),
              
              // Auto-dismiss indicator
              /*Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('remove_product_to_continue') ?? 
                  'Remove the product to continue',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 14,
                  ),
                ),
              ),*/
            ],
          ),
        ),
      );
    },
  );
}

///////////////////////////////////////////////////////////////////////////////////////////////
  // ✅ Detect when customer info changes
  @override
  void didUpdateWidget(CheckoutPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    
    print('🔄 CheckoutPage didUpdateWidget');
    print('   Old customer: ${oldWidget.customerInfo}');
    print('   New customer: ${widget.customerInfo}');
    
    // Check if customer info changed (user just logged in)
    if (oldWidget.customerInfo == null && widget.customerInfo != null ) {
      print('✅ Customer just logged in!');
      _onCustomerLoggedIn();
    }
    // ✅ Detect when screen becomes active
    if (!oldWidget.isActive && widget.isActive ) {
      print('✅ CheckoutPage became ACTIVE');
      _activationDebounceTimer?.cancel();
      _activationDebounceTimer = Timer(Duration(milliseconds: 100), () {
        if (mounted && widget.isActive) {
          _onScreenBecameActive();
        }
      });
      
    }
    if (oldWidget.isActive && !widget.isActive) {
      print('⚠️ CheckoutPage became INACTIVE');
      _onScreenBecameInactive();
    }
  }
  // ✅ ADD: Called when screen becomes visible
 void _onScreenBecameActive() async{
    print('🔄 CheckoutPage screen activated');
    
    if ( _isProcessingActivation) {
      print('⚠️ Screen not actually active, aborting');
      _isProcessingActivation = false;
      return;
    }
    _isProcessingActivation = true;
     try {
      _activateManagerScanner(); // ✅ ADD
      _initializeCheckout();
      _calculateTotals();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusCouponField();
        // ✅ ADD THIS
      });
      // ✅ Only start monitoring if payment not completed
      if (!_paymentCompleted  && mounted) {
        print('▶️ Starting weight monitoring (payment not completed)');
        _startWeightMonitoring();
      } else {
        print('⏹️ Payment completed - NOT starting weight monitoring');
      }
     } finally {
      _isProcessingActivation = false;

    }
     await _playAudio('your_total_is');
     await _playPriceAudio(_finalTotal);
      await _playAudio('if_you_have_any_coupon');
  }
  List<String> _breakDownPrice(double totalPrice) {
  final dollars = totalPrice.floor();
  final cents = ((totalPrice - dollars) * 100).round();
  
  List<String> audioKeys = [];
  
  if (dollars > 0) {
    final dollarParts = _breakDownDollars(dollars);
    audioKeys.addAll(dollarParts);
  }

  if (dollars > 1) {
    audioKeys.add('dollars');
  }
  if (dollars ==1 && cents==0) {
    audioKeys.add('dollar');
  }
  if (cents > 0) {
    final centParts = _breakDownCents(cents,dollars);
    audioKeys.addAll(centParts);
    
    // Add "cents" ONLY when no dollars (pure cents)
    if (cents>1) {
      audioKeys.add('cents');
    }
    if (dollars == 0 && cents==0) {
      audioKeys.add('cent');
    }
  }
  
  return audioKeys;
}

List<String> _breakDownDollars(int dollars) {
  List<String> parts = [];
  
  // Thousands (1000-9999)
  if (dollars >= 1000) {
    final thousands = dollars ~/ 1000;
    parts.add('${thousands}_thousand');
    dollars %= 1000;
  }
  
  // Hundreds (100-999)
  if (dollars >= 100) {
    final hundreds = dollars ~/ 100;
    parts.add('${hundreds}_hundred');
    dollars %= 100;
  }
  
  // Tens + Ones (1-99)
  if (dollars > 0) {
    parts.add(dollars.toString().padLeft(2, '0')); // Ensures "05" format
  }
  
  return parts;
}

List<String> _breakDownCents(int cents,int dollars) {
  // Always 0-99, return as 2-digit string key
  String key = cents.toString().padLeft(2, '0');
  
  // Convert 00-09 to "oh_X" format
  if(dollars>0)
  {
    if (cents < 10) {
      key = 'o_$key';
    }
  }
 return [key]; 
}

Future<void> _playPriceAudio(double totalPrice) async {
  if (totalPrice <= 0) return; // Skip zero prices
  
  try {
    final audioKeys = _breakDownPrice(totalPrice);
    if (audioKeys.isEmpty) return;
    
    for (String key in audioKeys) {
      await _playAudio(key);
      //await Future.delayed(Duration(milliseconds: 200));
    }
  } catch (e) {
    print('Price audio error: $e');
  }
}
  // ✅ ADD: Called when screen becomes hidden
 void _onScreenBecameInactive() {
  ManagerBarcodeService.instance.deactivate(this);
  print('⏸️ CheckoutPage screen deactivated');
  _deactivateManagerScanner(); // ✅ ADD
  _stopWeightMonitoring();
  // ✅ DON'T stop weight monitoring - let it continue running in background
  // This allows monitoring to continue even when EmailReceiptPage is shown
  _finalTotal=0.0;
  _totalDiscount=0.0;
  _totalCouponDiscount=0.0;
  _totalLoyaltyDiscount=0.0;
   tax=0.0;
  _closeAllDialogs();
  _couponFocusNode.unfocus();
}
  // ✅ ADD: Reset checkout state when navigating away
void _resetCheckoutState() {
  print('🔄 Resetting checkout state');
  
  if (mounted) {
    setState(() {
      _paymentCompleted = false;
      _isShowingWeightWarning = false;
      _finalCouponDiscount = 0.0;
      _couponController.clear();
    });
  }
  
  _stopWeightMonitoring();
  _dismissWeightWarning();
}
void _initializeCheckout() {
  if (!mounted) return;
    print('🔄 Initializing checkout...');
    print('   Products: ${widget.products.length}');
    print('   Total: ${widget.total}');
    print('   Customer: ${widget.customerInfo?['name']}');
    
    _calculateTotals();
    if (mounted) {
      // Focus coupon field after frame is built
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActive) {
          _focusCouponField();
        }
      });
    }
  }
  void _closeAllDialogs() {
    print('🚪 Closing all dialogs in checkout...');
    
    if (!mounted) return;
    
    try {
      int popCount = 0;
      while (Navigator.of(context).canPop() && popCount < 10) {
        Navigator.of(context).pop();
        popCount++;
        print('   Popped dialog #$popCount');
      }
      print('✅ All dialogs closed');
    } catch (e) {
      print('❌ Error closing dialogs: $e');
    }
  }
  // ✅ Handle customer login
  void _onCustomerLoggedIn() {
    setState(() {
      _currentCustomerInfo = widget.customerInfo;
      
      // Recalculate with loyalty discounts
      _applyLoyaltyDiscount();
    });
    
    print('✅ Customer info updated in checkout');
    print('   Name: ${_currentCustomerInfo?['name']}');
    print('   Phone: ${_currentCustomerInfo?['phone']}');
  }

  // ✅ Apply loyalty discount
  void _applyLoyaltyDiscount() {
    if (_currentCustomerInfo == null) {
      _totalLoyaltyDiscount = 0.0;
      _finalTotal = widget.total;
      return;
    }
    
    // Get loyalty discount percentage (example: 10% for loyalty customers)
    double loyaltyDiscountPercent = double.tryParse(
      _currentCustomerInfo?['loyalty_discount']?.toString() ?? '0'
    ) ?? 0.0;
    
    if (loyaltyDiscountPercent > 0) {
      _totalLoyaltyDiscount = widget.total * (loyaltyDiscountPercent / 100);
      _finalTotal = widget.total - _totalLoyaltyDiscount;
      
      print('💰 Loyalty discount applied: $_totalLoyaltyDiscount');
      print('   New total: $_finalTotal');
    }
  }
  // ✅ Handle back button
  void _handleGoBack() {
    InactivityService().reset();
    
    // ✅ Reset state when going back
    _resetCheckoutState();
    
    widget.onNavigateBack(triggerLogin: false);
  }
   // ✅ Handle login trigger
  void _handleLoginTrigger() {
    InactivityService().reset();
    widget.onNavigateBack(triggerLogin: true); // Trigger login
  }
  void _calculateTotals() {
    _totalDiscount = widget.discountAmount;
    _finalTotal = widget.total - _finalCouponDiscount;
    _totalWeight= widget.totalWeight;
  }

  void _focusCouponField() {
    if (!_isDisposed && mounted) {
      _couponFocusNode.requestFocus();
    }
  }

  void handleBarcodeInput(String barcode) async {
    if (_isProcessingCoupon || _isDisposed || !mounted) return;
    // ✅ Detect manager barcode - same logic as invoice_list
    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanedBarcode.startsWith('999')) {
      print('🔑 Manager barcode detected in CheckoutPage');
      _couponController.clear();
      return;
    }

    setState(() => _isProcessingCoupon = true);
    
   /* _showLoadingDialog(
      AppLocalizations.of(context)?.translate('processing_coupon') ?? 'Processing coupon...'
    );*/

    try {
     //log.log('Processing final coupon barcode: $barcode', level: LogLevel.debug);

      await Future.delayed(const Duration(milliseconds: 500));

      if (barcode == '1234567890123456789') {
        setState(() {
          _finalCouponDiscount = widget.total * 0.10;
          _finalTotal = widget.total - _finalCouponDiscount;
        });
        
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        
        _showMessage(
          AppLocalizations.of(context)?.translate('coupon_applied') ?? 'Coupon applied: 10% off total'
        );
       //log.log('Final coupon applied: 10% discount, amount: $_finalCouponDiscount', level: LogLevel.info);
        setState(() {
          _couponController.clear();
        });
      } else if (barcode.length >= 19) {
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        
        _showMessage(
          AppLocalizations.of(context)?.translate('invalid_coupon') ?? 'Invalid coupon code'
        );
       //log.log('Invalid coupon barcode: $barcode', level: LogLevel.warning);
        setState(() => _couponController.clear());
      } else {
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      }
    } catch (e) {
     //log.log('Error applying final coupon: $e', level: LogLevel.error);
      
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      
      _showMessage(
        AppLocalizations.of(context)?.translate('error_applying_coupon') ?? 'Error applying coupon'
      );
      setState(() => _couponController.clear());
    } finally {
      if (mounted && !_isDisposed) {
        setState(() => _isProcessingCoupon = false);
        _focusCouponField();
      }
    }
  }
  
  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green.shade600,
                Colors.green.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.check_circle,
                  color: Colors.green.shade600,
                  size: 50,
                ),
              ),
              const SizedBox(height: 25),
              Text(
                AppLocalizations.of(context)?.translate('success') ?? 'Success',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 15),
              Text(
                message,
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    _focusCouponField();
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.red.shade600,
                Colors.red.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.red.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.error,
                  color: Colors.red.shade600,
                  size: 50,
                ),
              ),
              const SizedBox(height: 25),
              Text(
                AppLocalizations.of(context)?.translate('error') ?? 'Error',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 15),
              Text(
                message,
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.red.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    _focusCouponField();
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _processPayment() {
  InactivityService().reset();
  _deactivateManagerScanner();
  print('🔵 _processPayment called');
  
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => PaymentPanel(
      totalAmount: _finalTotal,
      subtotal: widget.originalPrice - (_totalDiscount + _totalCouponDiscount + _totalLoyaltyDiscount + _finalCouponDiscount),
      taxAmount: widget.taxAmount,
      originalPrice: widget.originalPrice,
      discountAmount: _totalDiscount + _totalCouponDiscount + _totalLoyaltyDiscount + _finalCouponDiscount,
      cartItems: widget.products,
      customerInfo: widget.customerInfo,
      totalWeight:widget.totalWeight,
      onNavigateToMain: widget.onNavigateToMain,
      onCleanupCheckout: _cleanupAfterCompletion,
      // ✅ ADD: Pass discount breakdown
      productDiscount: _totalDiscount,
      couponDiscount: _totalCouponDiscount,
      loyaltyDiscount: _totalLoyaltyDiscount,
      finalCouponDiscount: _finalCouponDiscount,
      onClose: () {
        print('🔵 PaymentPanel onClose called');

        Navigator.pop(context);
        InactivityService().reset();
      },
      onPaymentComplete: () async {
        print('🎯 onPaymentComplete CALLBACK CALLED');
        
        if (mounted) {
          setState(() {
            _paymentCompleted = true;
          });
        }
      },
    ),
  ).then((_) {
   
  });
}

void _showPaymentSuccessDialog() async {
  // Turn on green LED
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/green/on'))
        .timeout(Duration(milliseconds: 500));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🟢 Green LED ON: $data');                                       
    }
  } catch (e) {
    print('❌ Error turning ON green LED: $e');
  }
  
  if (!mounted) return;
  
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (context) => WillPopScope(
      onWillPop: () async => false, // ✅ Prevent back button
      child: Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green.shade600,
                Colors.green.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.check_circle,
                  color: Colors.green.shade600,
                  size: 60,
                ),
              ),
              const SizedBox(height: 25),
              Text(
                AppLocalizations.of(context)?.translate('payment_successful') ?? 'Payment Successful',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 15),
              Text(
                AppLocalizations.of(context)?.translate('remove_all_items_to_continue') ?? 
                'Please remove all items and your bag from the scale to continue',
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () async {
                    // Turn off green LED
                    try {
                      final response = await http
                          .get(Uri.parse('http://localhost:8001/led/green/off'))
                          .timeout(Duration(milliseconds: 500));

                      if (response.statusCode == 200) {
                        final data = json.decode(response.body);
                        print('🟢 Green LED OFF: $data');                                       
                      }
                    } catch (e) {
                      print('❌ Error turning OFF green LED: $e');
                    }
                    
                    if (!mounted) return;
                    
                    // Close success dialog
                    Navigator.pop(context);
                    
                    // ✅ Navigate to email receipt page
                    //_navigateToCashReceiptPage();
                    
                    print('✅ Proceeding to receipt page - weight monitoring continues');
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

  Widget _buildCouponField() {
    return SizedBox(
      width: 0,
      height: 0,
      child: TextField(
        controller: _couponController,
        focusNode: _couponFocusNode,
        autofocus: true,
        keyboardType: TextInputType.text,
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        style: const TextStyle(fontSize: 1, color: Colors.transparent),
        showCursor: false,
        onSubmitted: (barcode) {
          InactivityService().reset();
          if (adIsShowing) {
            closeAdOverlay();
            Future.delayed(const Duration(milliseconds: 80));
          } 
          handleBarcodeInput(barcode);
        },
        onTap: () {
          InactivityService().reset();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // ✅ Required for KeepAlive
    final currencyFormat = NumberFormat.currency(symbol: '\$');
    final originalPrice = widget.originalPrice ;
    final allDiscounts = _totalDiscount + _totalCouponDiscount + _totalLoyaltyDiscount + _finalCouponDiscount;

    return GestureDetector(
      onTap: () {
        if (!_isDisposed && mounted) {
          if (mounted) InactivityService().reset();
          _focusCouponField();
        }
      },
      onPanDown: (_) {
        if (mounted) InactivityService().reset();
      },
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        body: Stack(
          children: [
            // Background overlay
            Container(
              color: Colors.black.withOpacity(0.6),
            ),
            
            // Main dialog-style container
            Center(
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.95,
                  height: MediaQuery.of(context).size.height * 0.95,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      // Header
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade700,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(16),
                            topRight: Radius.circular(16),
                          ),
                        ),
                        child: Row(
                          children: [
                            // Back button
                            GestureDetector(
                              onTap: () {
                                InactivityService().reset();
                                _handleGoBack();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white.withOpacity(0.3)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.arrow_back,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      AppLocalizations.of(context)?.translate('back') ?? 'Back',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 20),
                            Icon(
                              Icons.shopping_cart_checkout,
                              color: Colors.white,
                              size: 40,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context)?.translate('checkout') ?? 'Checkout',
                                style: const TextStyle(
                                  fontSize: 42,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.2,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(width: 150), // Balance the back button
                          ],
                        ),
                      ),
                      
                      // Separator line
                      Container(
                        height: 1,
                        width: double.infinity,
                        color: Colors.grey.shade300,
                      ),
                      
                      // Order Summary Information Panel
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        margin: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.blue.shade200, width: 2),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            // Subtotal
                            _buildSummaryInfoColumn(
                              AppLocalizations.of(context)?.translate('originalprice') ?? 'Original Price',
                              currencyFormat.format(originalPrice),
                              Colors.black87,
                            ),
                            
                           // _buildVerticalDivider(),
                            
                           
                            
                            _buildVerticalDivider(),
                            
                            // Discounts
                            _buildSummaryInfoColumn(
                              AppLocalizations.of(context)?.translate('discounts') ?? 'Discounts',
                              allDiscounts > 0 ? '-${currencyFormat.format(allDiscounts)}' : currencyFormat.format(0),
                              allDiscounts > 0 ? Colors.red.shade700 : Colors.black87,
                            ),
                            
                            _buildVerticalDivider(),
                            
                            // Items Count
                            _buildSummaryInfoColumn(
                              AppLocalizations.of(context)?.translate('subtotal') ?? 'Subtotal',
                              '${currencyFormat.format(originalPrice-allDiscounts)}',
                              Colors.black87,
                            ),
                            
                            _buildVerticalDivider(),
                             // Tax
                            _buildSummaryInfoColumn(
                              AppLocalizations.of(context)?.translate('tax') ?? 'Tax',
                              currencyFormat.format(widget.taxAmount),
                              Colors.black87,
                            ),
                            _buildVerticalDivider(),
                            // Total
                            Column(
                              children: [
                                Text(
                                  AppLocalizations.of(context)?.translate('total') ?? 'Total',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.blue.shade900,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  currencyFormat.format(_finalTotal),
                                  style: TextStyle(
                                    fontSize: 32,
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      
                      // Main content area
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Left: Coupon Entry with Keyboard at bottom
                              Expanded(
                                flex: 2,
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.grey.shade300, width: 2),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Header
                                      Text(
                                        AppLocalizations.of(context)?.translate('coupon_code') ?? 'Coupon Code',
                                        style: const TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      const SizedBox(height: 15),
                                      
                                      // Coupon Display Field
                                      Container(
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: Colors.blue.shade300, width: 2),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.blue.withOpacity(0.1),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(Icons.qr_code_scanner, color: Colors.blue.shade700, size: 32),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Text(
                                                _couponController.text.isEmpty 
                                                  ? (AppLocalizations.of(context)?.translate('scan_or_enter_coupon') ?? 'Scan or enter coupon code')
                                                  : _couponController.text,
                                                style: TextStyle(
                                                  fontSize: 24,
                                                  color: _couponController.text.isEmpty ? Colors.grey.shade500 : Colors.black87,
                                                  fontWeight: _couponController.text.isEmpty ? FontWeight.normal : FontWeight.bold,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (_couponController.text.isNotEmpty)
                                              IconButton(
                                                onPressed: () {
                                                  setState(() {
                                                    _couponController.clear();
                                                  });
                                                },
                                                icon: Icon(Icons.clear, color: Colors.grey.shade600, size: 28),
                                              ),
                                          ],
                                        ),
                                      ),
                                      
                                      const SizedBox(height: 15),
                                      
                                      // Coupon Instructions
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: Colors.blue.shade100,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(Icons.info_outline, color: Colors.blue.shade700, size: 24),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                AppLocalizations.of(context)?.translate('coupon_instructions_short') ?? 
                                                'Enter code and press ↵ to apply',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  color: Colors.blue.shade900,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      
                                      // Spacer to push keyboard to bottom
                                      //const Spacer(),
                                      const SizedBox(height: 10),
                                      // Custom Keyboard at bottom
                                      SizedBox(
                                        height: 510,
                                        child: CustomNumericKeyboard_checkout(
                                          controller: _couponController,
                                          onSubmit: () {
                                            if (_couponController.text.isNotEmpty) {
                                              handleBarcodeInput(_couponController.text);
                                            }
                                          },
                                          onFocusRequest: _focusCouponField,
                                          onTextChanged: () {
                                            setState(() {});
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              
                              const SizedBox(width: 20),
                              
                              // Right: Products List, Customer Info & Payment Button
                              Expanded(
                                flex: 3,
                                child: Column(
                                  children: [
                                    // Products Container
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.all(20),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade50,
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: Colors.grey.shade300, width: 2),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // Products header
                                            // In the products header section (around line 850)
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                '${AppLocalizations.of(context)?.translate('cart_items') ?? 'Cart Items'} (${widget.products.length})',
                                                style: const TextStyle(
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.black87,
                                                ),
                                              ),
                                              
                                              // ✅ Modified customer info section
                                              if (widget.customerInfo != null)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                                  decoration: BoxDecoration(
                                                    color: Colors.green.shade100,
                                                    borderRadius: BorderRadius.circular(20),
                                                    border: Border.all(color: Colors.green.shade300),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.person, color: Colors.green.shade700, size: 20),
                                                      const SizedBox(width: 8),
                                                      Text(
                                                        widget.customerInfo!['name']+' '+widget.customerInfo!['lastName'] ?? 'Customer',
                                                        style: TextStyle(
                                                          fontSize: 16,
                                                          fontWeight: FontWeight.w600,
                                                          color: Colors.green.shade800,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                )
                                              else
                                                // ✅ Login button when no customer info
                                                GestureDetector(
                                                  onTap: _handleLoginRequest,
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                                    decoration: BoxDecoration(
                                                      color: Colors.orange.shade100,
                                                      borderRadius: BorderRadius.circular(20),
                                                      border: Border.all(color: Colors.orange.shade300, width: 2),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.person_add, color: Colors.orange.shade700, size: 20),
                                                        const SizedBox(width: 8),
                                                        Text(
                                                          AppLocalizations.of(context)?.translate('login_for_discounts') ?? 'Login for Discounts',
                                                          style: TextStyle(
                                                            fontSize: 16,
                                                            fontWeight: FontWeight.w600,
                                                            color: Colors.orange.shade800,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                            
                                            const SizedBox(height: 15),
                                            
                                            // Products List
                                            Expanded(
                                              child: widget.products.isEmpty
                                                ? Center(
                                                    child: Column(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Icon(
                                                          Icons.shopping_cart_outlined,
                                                          size: 80,
                                                          color: Colors.grey.shade400,
                                                        ),
                                                        const SizedBox(height: 20),
                                                        Text(
                                                          AppLocalizations.of(context)?.translate('no_products_in_cart') ?? 'No products in cart.',
                                                          style: TextStyle(
                                                            fontSize: 24,
                                                            color: Colors.grey.shade600,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    itemCount: widget.products.length,
                                                    itemBuilder: (context, index) {
                                                      final product = widget.products[index];
                                                      return _buildProductCard(product, currencyFormat);
                                                    },
                                                  ),
                                            ),
                                            
                                            // Discount breakdown if any
                                           /* if (allDiscounts > 0) ...[
                                              const SizedBox(height: 15),
                                              Container(
                                                padding: const EdgeInsets.all(12),
                                                decoration: BoxDecoration(
                                                  color: Colors.green.shade50,
                                                  borderRadius: BorderRadius.circular(8),
                                                  border: Border.all(color: Colors.green.shade200),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      AppLocalizations.of(context)?.translate('savings') ?? 'Your Savings',
                                                      style: TextStyle(
                                                        fontSize: 18,
                                                        fontWeight: FontWeight.bold,
                                                        color: Colors.green.shade800,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    if (_totalDiscount > 0)
                                                      _buildDiscountRow(
                                                        AppLocalizations.of(context)?.translate('product_discounts') ?? 'Product Discounts',
                                                        currencyFormat.format(_totalDiscount),
                                                      ),
                                                    if (_totalCouponDiscount > 0)
                                                      _buildDiscountRow(
                                                        AppLocalizations.of(context)?.translate('product_coupons') ?? 'Product Coupons',
                                                        currencyFormat.format(_totalCouponDiscount),
                                                      ),
                                                    if (_totalLoyaltyDiscount > 0)
                                                      _buildDiscountRow(
                                                        AppLocalizations.of(context)?.translate('loyalty_discounts') ?? 'Loyalty Discounts',
                                                        currencyFormat.format(_totalLoyaltyDiscount),
                                                      ),
                                                    if (_finalCouponDiscount > 0)
                                                      _buildDiscountRow(
                                                        AppLocalizations.of(context)?.translate('final_coupon') ?? 'Final Coupon',
                                                        currencyFormat.format(_finalCouponDiscount),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ],*/
                                          ],
                                        ),
                                      ),
                                    ),
                                    
                                    const SizedBox(height: 20),
                                    
                                    // Payment Button - Full width of right panel
                                    SizedBox(
                                      width: double.infinity,
                                      height: 90,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.blue.shade600,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          elevation: 5,
                                        ),
                                        onPressed: _processPayment,
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            const Icon(Icons.payment, size: 40),
                                            const SizedBox(width: 16),
                                            Text(
                                              AppLocalizations.of(context)?.translate('proceed_to_payment') ?? 'PROCEED TO PAYMENT',
                                              style: const TextStyle(
                                                fontSize: 26,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(width: 20),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withOpacity(0.2),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                currencyFormat.format(_finalTotal),
                                                style: const TextStyle(
                                                  fontSize: 30,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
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
                      
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
            
            // Hidden coupon field for barcode scanner
            Positioned(
              left: -100,
              top: -100,
              child: _buildCouponField(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryInfoColumn(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w600,
            color: Colors.blue.shade900,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 30,
            color: valueColor,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      height: 60,
      width: 2,
      color: Colors.blue.shade200,
    );
  }

  Widget _buildProductCard(Map<String, dynamic> product, NumberFormat currencyFormat) {
    final price = product['price']?.toDouble() ?? 0.0;
    final total = product['total'];
    final finalPrice = product['price']- product['discountPrice'];
    final quantity = product['quantity']?.toInt() ?? 1;
    final image = product['image'];
    final isPLU = product['isPlu'] ?? false;
    final isWeightBased = product['isPerEach'] ?? false;
    final tax = product['tax'] ?? 0;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      elevation: 3.0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12.0),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Product Image
            image != null && image.toString().isNotEmpty
                ? Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                      image: DecorationImage(
                        image: FileImage(File(image.toString())),
                        fit: BoxFit.cover,
                      ),
                    ),
                  )
                : Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Center(
                      child: Text(
                        product['name']?.substring(0, 1) ?? '?',
                        style: const TextStyle(
                          fontSize: 28,
                          color: Colors.black54,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
            const SizedBox(width: 15),
            
            // Product details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product['name'] ?? 'Unknown Product',
                    style: const TextStyle(
                      fontSize: 20,
                      color: Colors.black87,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (price != finalPrice)
                        Text(
                          currencyFormat.format(price),
                          style: TextStyle(
                            decoration: TextDecoration.lineThrough,
                            fontSize: 16,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      if (price != finalPrice) const SizedBox(width: 8),
                      Text(
                        currencyFormat.format(finalPrice),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.black87,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (tax == 1)
                        Padding(
                          padding: const EdgeInsets.only(left: 6.0),
                          child: Text(
                            '(A)',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.orange.shade700,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            
            // Quantity and Total
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [  
                Text(
                  currencyFormat.format(total),
                  style: TextStyle(
                    fontSize: 22,
                    color: Colors.black87,  // ✅ Visible color
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  // Helper method for benefit rows
Widget _buildBenefitRow(BuildContext context, IconData icon, Color color, String text) {
  return Row(
    children: [
      Icon(
        icon,
        color: color,
        size: 20,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white.withOpacity(0.9),
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}
  Widget _buildDiscountRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 16,
              color: Colors.green.shade700,
            ),
          ),
          Text(
            '-$value',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.green.shade700,
            ),
          ),
        ],
      ),
    );
  }
  void _handleLoginRequest() {
  InactivityService().reset();
  _playAudio("login_for_special_pricing_audio");
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.5),
    builder: (BuildContext context) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
              
              // Icon
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.blue.withOpacity(0.2),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.blue.withOpacity(0.4),
                    width: 2,
                  ),
                ),
                child: Stack(

                  alignment: Alignment.center,
                  children: [
                    
                    Icon(
                      Icons.person_outline,
                      color: Colors.blue.shade300,
                      size: 60,
                    ),
                    
                    

                  ],
                ),
              ),
               const SizedBox(height: 30),

                    // Title
                    Text(
                      AppLocalizations.of(context)?.translate('customer_login_required') ?? 
                      'Customer Login',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                      textAlign: TextAlign.center,
                    ),
             
              const SizedBox(height: 25),

              // Message Container
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Column(
                  children: [
                    // Message text
                    Text(
                      AppLocalizations.of(context)?.translate('login_for_special_pricing') ?? 
                      'Login to access customer pricing and exclusive discounts',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              // Buttons
              Row(
                children: [
                 

                  // Login Button
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        _handleLoginTrigger();
                      },
                      child: Container(
                        height: 65,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: LinearGradient(
                            colors: [
                              Colors.blue.shade400,
                              Colors.blue.shade600,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.blue.withOpacity(0.4),
                              blurRadius: 15,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.login,
                                color: Colors.white,
                                size: 24,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context)?.translate('login') ?? 'Login',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(
                                Icons.arrow_forward,
                                color: Colors.white,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                         
                      ),
                      
                    ),
                  ),
                ],
              ),
             const SizedBox(height: 10),
            ],
          ),
           // Close button (X) in top right corner
              Positioned(
                top: 0,
                right: 0,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      InactivityService().reset();
                     // if (_isDisposed || !mounted) return  
                        Navigator.pop(context);
                     //log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_closed') ?? 'Manager settings dialog closed', level: LogLevel.info);
                    },
                    borderRadius: BorderRadius.circular(30),
                    child: Container(
                      width: 55,
                      height: 55,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.4),
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 35,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
  @override
  void dispose() {
    _deactivateManagerScanner(); // ✅ ADD
    _activationDebounceTimer?.cancel();
     _stopWeightMonitoring(); // ✅ ADD THIS
     _weightWarningOverlay?.remove();
    _isDisposed = true;
    _couponController.dispose();
    _couponFocusNode.dispose();

    super.dispose();
  }
}

// Enhanced Custom Numeric Keyboard Widget
class CustomNumericKeyboard_checkout extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onSubmit;
  final VoidCallback? onFocusRequest;
  final VoidCallback? onTextChanged;

  const CustomNumericKeyboard_checkout({
    super.key,
    required this.controller,
    this.onSubmit,
    this.onFocusRequest,
    this.onTextChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.8,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        // Numbers 1-9
        for (int i = 1; i <= 9; i++)
          _buildKeyButton(
            context,
            i.toString(),
            () => _onNumberPressed(i.toString()),
          ),
        
        // Backspace button
        _buildKeyButton(
          context,
          '⌫',
          _onBackspacePressed,
          backgroundColor: Colors.grey.shade300,
          textColor: Colors.black87,
        ),
        
        // Zero
        _buildKeyButton(
          context,
          '0',
          () => _onNumberPressed('0'),
        ),
        
        // Submit/Enter button
        _buildKeyButton(
          context,
          '↵',
          () {
            onSubmit?.call();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.blue.shade600,
          textColor: Colors.white,
          fontSize: 40,
        ),
      ],
    );
  }

  void _onNumberPressed(String number) {
    controller.text = controller.text + number;
    onTextChanged?.call();
    onFocusRequest?.call();
  }

  void _onBackspacePressed() {
    if (controller.text.isNotEmpty) {
      controller.text = controller.text.substring(0, controller.text.length - 1);
      onTextChanged?.call();
    }
    onFocusRequest?.call();
  }

  Widget _buildKeyButton(
    BuildContext context,
    String text,
    VoidCallback onPressed, {
    Color? backgroundColor,
    Color? textColor,
    double? fontSize,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.blue.withOpacity(0.2),
        highlightColor: Colors.blue.withOpacity(0.05),
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor ?? Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.2),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontSize: fontSize ?? 32,
                fontWeight: FontWeight.w600,
                color: textColor ?? Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Payment Panel - Dialog Style
// In PaymentPanel class definition, add these parameters:
class PaymentPanel extends StatefulWidget {
  final double totalAmount;
  final double subtotal;
  final double taxAmount;
  final double originalPrice;
  final double discountAmount;
  final List<Map<String, dynamic>> cartItems;
  final Map<String, dynamic>? customerInfo;
  final double totalWeight;
  final VoidCallback onClose;
  final VoidCallback? onPaymentComplete;
  final VoidCallback onNavigateToMain;
  final VoidCallback? onCleanupCheckout;
  final VoidCallback? resetInactivityTimer;
  
  // ✅ ADD: Discount breakdown
  final double productDiscount;
  final double couponDiscount;
  final double loyaltyDiscount;
  final double finalCouponDiscount;

  const PaymentPanel({
    super.key,
    this.resetInactivityTimer,
    required this.totalAmount,
    required this.subtotal,
    required this.taxAmount,
    required this.originalPrice,
    required this.discountAmount,
    required this.cartItems,
    this.customerInfo,
    required this.totalWeight,
    required this.onClose,
    this.onPaymentComplete,
    required this.onNavigateToMain,
    this.onCleanupCheckout,
    // ✅ ADD: Discount breakdown with defaults
    this.productDiscount = 0.0,
    this.couponDiscount = 0.0,
    this.loyaltyDiscount = 0.0,
    this.finalCouponDiscount = 0.0,
  });

  @override
  _PaymentPanelState createState() => _PaymentPanelState();
}

class _PaymentPanelState extends State<PaymentPanel>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // Card reading state
  bool _isReadingCard = false;
  bool _isProcessingPayment = false;
  bool _paymentSuccessful = false;
  bool _showPinInput = false;
  String _pinInput = '';
  String _statusMessage = '';
  Map<String, dynamic>? _cardData;
  Timer? _redirectTimer;
  Timer? _cardReadingTimer;
  bool _showCashQRCode = false;
  String _qrCodeData = '';
  Timer? _qrScanCheckTimer;  // ADD THIS - for polling QR scan status
  String _receiptNumber = '';

  // API base URL
  final String _apiBaseUrl = 'http://api.aptinet.com:3002';
  final String _apiBaseUrlLocal = 'http://localhost:8001';
  final LoggingService log = LoggingService();
  // Add fields
  final TextEditingController _managerBarcodeController = TextEditingController();
  final FocusNode _managerBarcodeFocusNode = FocusNode();
  final Object _managerScannerOwner = Object();
 
  bool _isHandlingManagerBarcode = false;
  @override
  void initState() {
    super.initState();

    _statusMessage = '';
    // Pulse animation for NFC/card icons
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _pulseAnimation = Tween<double>(
      begin: 0.9,
      end: 1.1,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _pulseController.repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _managerBarcodeFocusNode.requestFocus();
    });
  }


Future<double> _getLiveWeight() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/weight'))
        .timeout(const Duration(milliseconds: 1000));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return (data['weight'] as num?)?.toDouble() ?? widget.totalWeight;
    }
  } catch (_) {}
  return widget.totalWeight;
}


  @override
void didChangeDependencies() {
  super.didChangeDependencies();

  if (_statusMessage.isEmpty) {
    _playAudio('please_place_your_card_audio');
    _statusMessage =
        AppLocalizations.of(context)?.translate('place_card_message') ??
            'Please place your card on the reader or insert it...';
  }
  
  // ✅ ADD THIS: Start card reading only if not showing QR code
  if (!_showCashQRCode && !_isReadingCard && !_paymentSuccessful) {
    _connectToCardReader();
  }
}

  @override
  void dispose() {
    _pulseController.dispose();
    _redirectTimer?.cancel();
    _cardReadingTimer?.cancel();
    _qrScanCheckTimer?.cancel();  // ADD THIS
    _disconnectCardReader();
    _managerBarcodeController.dispose(); // ✅ ADD
    _managerBarcodeFocusNode.dispose();  // ✅ ADD  
    super.dispose();
  }
  /*void _handleManagerBarcodeInPayment(String barcode) async {
    if (!mounted) return;

    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
    if (!cleanedBarcode.startsWith('999')) return;

    print('🔑 Manager barcode detected in PaymentPanel');
    final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);
    if (managerData != null) {
      final int managerCode = managerData['role'] ?? 0;
      if (managerCode == 0) {
        _showManagerDialogInPayment();
      
      } else if (managerCode >= 1) {
        ManagerSettingsHelper.instance.showManagerSettingsDialog(
        context: context,
        onClosed: () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        },
        onAfterWifiNav: () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        },
        );
      }
    } 
  }

  void _showManagerDialogInPayment() {
    if (!mounted) return;

    // Pause card reading temporarily
    _cardReadingTimer?.cancel();

    showManagerOverrideDialogInPlace(
      context: context,
      products: widget.cartItems,
      currentWeight: widget.totalWeight,
      expectedWeight: widget.totalWeight,
      diffrenceWeightTolerance: 0.000,
      onConfirm: () {
        _isManagerDialogShowing = false;
        print('✅ Manager confirmed in PaymentPanel');
        // Resume card reading if payment not done
        if (mounted && !_paymentSuccessful && !_showCashQRCode) {
          _startCardReading();
        }
        // Re-focus manager barcode field
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        });
      },
    );
  }
  Widget _buildHiddenManagerBarcodeField() {
    return SizedBox(
      width: 0,
      height: 0,
      child: TextField(
        controller: _managerBarcodeController,
        focusNode: _managerBarcodeFocusNode,
        autofocus: true,
        style: const TextStyle(fontSize: 1, color: Colors.transparent),
        showCursor: false,
        decoration: const InputDecoration(border: InputBorder.none),
        onSubmitted: (barcode) {
          _handleManagerBarcodeInPayment(barcode);
          _managerBarcodeController.clear();
          Future.delayed(const Duration(milliseconds: 100), () {
            if (mounted) _managerBarcodeFocusNode.requestFocus();
          });
        },
      ),
    );
  }*/
  String _generateCashPaymentQRCode() {
  final dateFormatter = DateFormat('MM/dd/yyyy');
  final timeFormatter = DateFormat('h:mm a');
  
  final items = widget.cartItems.map((item) {
    final nameStr = item['name'].toString();
    final maxLen = nameStr.length < 20 ? nameStr.length : 20;
    return {
      'name': nameStr.substring(0, maxLen),
      'qty': item['quantity'],
      'price': item['total_price'] ?? item['total'],
    };
  }).toList();

  final qrContent = {
    'store': mainglobals.storeName ?? 'Store Name',
    'address': mainglobals.address ?? 'Store Address',
    'date': dateFormatter.format(DateTime.now()),
    'time': timeFormatter.format(DateTime.now()),
    'receipt': _receiptNumber,  // ✅ CORRECT - uses the same receipt number!
    'items': items,
    'subtotal': widget.subtotal,
    'tax': widget.taxAmount,
    'discount': widget.discountAmount,
    'total': widget.totalAmount,
    'payment_method': 'CASH',
    'status': 'PENDING',
  };
  
  return json.encode(qrContent);
}
  void _handleCashPayment() {
  if (!mounted) return;

  // ✅ ADD THIS: Stop card reading when switching to cash
  _cardReadingTimer?.cancel();
  _isReadingCard = false;

  // Generate receipt number FIRST
  _receiptNumber = _generateReceiptNumber();
  
  setState(() {
    _showCashQRCode = true;
    _qrCodeData = _generateCashPaymentQRCode();
    _statusMessage = AppLocalizations.of(context)
            ?.translate('waiting_for_qr_scan') ??
        'Waiting for QR code scan...';
  });

  // Start checking for QR code scan
  _startQRScanDetection();
}
  Future<void> _startQRScanDetection() async {
    if (!mounted) return;

    // Poll every 2 seconds to check if QR code was scanned
    _qrScanCheckTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted || !_showCashQRCode || _paymentSuccessful) {
        timer.cancel();
        return;
      }

      try {
        final response = await http.post(
          Uri.parse('$_apiBaseUrl/payment/check-qr-scan'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'receipt_number': _receiptNumber,
            'qr_data': _qrCodeData,
          }),
        );

        if (response.statusCode == 200) {
          final result = json.decode(response.body);

          if (result['success'] && result['scanned'] == true) {
            timer.cancel();
            if (mounted) {
              _onQRCodeScanned(result);
            }
          }
        }
      } catch (e) {
        log.log('Error checking QR scan status: $e', level: LogLevel.error);
      }
    });

    // Timeout after 5 minutes
    Timer(const Duration(minutes: 5), () {
      if (_qrScanCheckTimer?.isActive == true && mounted) {
        _qrScanCheckTimer?.cancel();
        setState(() {
          _showCashQRCode = false;
          _statusMessage = AppLocalizations.of(context)
                  ?.translate('qr_scan_timeout') ??
              'QR code scan timeout. Please try again.';
        });
      }
    });
  }

  void _onQRCodeScanned(Map<String, dynamic> scanResult) {
  if (!mounted) return;

  print('💵 _onQRCodeScanned started');

  setState(() {
    _isProcessingPayment = true;
    _statusMessage = AppLocalizations.of(context)
            ?.translate('qr_scanned_processing') ??
        'QR code scanned! Processing cash payment...';
  });

  Timer(const Duration(seconds: 2), () {
    if (!mounted) return;

    print('💵 Cash payment processing complete');

    setState(() {
      _isProcessingPayment = false;
      _paymentSuccessful = true;
      _statusMessage = AppLocalizations.of(context)
              ?.translate('payment_successful') ??
          'Payment Successful!';
    });

    // ✅ Call onPaymentComplete callback
    print('🟢 About to call widget.onPaymentComplete');
    if (widget.onPaymentComplete != null) {
      print('🟢 widget.onPaymentComplete is NOT NULL - calling it now');
      widget.onPaymentComplete!();
      print('🟢 widget.onPaymentComplete called successfully');
    } else {
      print('🔴 ERROR: widget.onPaymentComplete is NULL!');
    }

    _redirectTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        print('💵 Navigating to cash receipt page');
        _navigateToCashReceiptPage();
      }
    });
  });
}
  void _completeCashPayment() {
    if (!mounted) return;

    setState(() {
      _isProcessingPayment = true;
      _statusMessage = AppLocalizations.of(context)
              ?.translate('processing_cash_payment') ??
          'Processing cash payment...';
    });

    Timer(const Duration(seconds: 2), () {
      if (!mounted) return;

      setState(() {
        _isProcessingPayment = false;
        _paymentSuccessful = true;
        _statusMessage = AppLocalizations.of(context)
                ?.translate('payment_successful') ??
            'Payment Successful!';
      });

      _redirectTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          _isShowingWeightWarning=false;
          _navigateToCashReceiptPage();
        }
      });
    });
  }

  void _navigateToCashReceiptPage() {
  if (!mounted ) return;

  final referenceNumber = _generateReferenceNumber();
  final paymentDateTime = DateTime.now();

  _turnOnGreenLED();

  Navigator.pushReplacement(
    context,
    MaterialPageRoute(
      builder: (context) => EmailReceiptPage(
        totalAmount: widget.totalAmount,
        subtotal: widget.subtotal,
        taxAmount: widget.taxAmount,
        originalPrice: widget.originalPrice,
        discountAmount: widget.discountAmount,
        cartItems: widget.cartItems,
        totalWeight:widget.totalWeight,
        cardData: {
          'payment_method': 'CASH',
          'card_type': 'CASH',
          'card_brand': 'Cash Payment',
          'cardholder_name': widget.customerInfo?['name'] ?? 'Cash Customer',
          'pan': 'N/A',
          'entry_method': 'QR Code',
          'card_entry': 'QR Code',
        },
        isCredit: null,
        customerInfo: widget.customerInfo,
        referenceNumber: referenceNumber,
        paymentDateTime: paymentDateTime,
        onNavigateToMain: widget.onNavigateToMain,
        onCleanupCheckout: widget.onCleanupCheckout,
        // ✅ ADD: Pass discount breakdown
        productDiscount: widget.productDiscount,
        couponDiscount: widget.couponDiscount,
        loyaltyDiscount: widget.loyaltyDiscount,
        finalCouponDiscount: widget.finalCouponDiscount,
      ),
    ),
  );
}
  String _generateReceiptNumber() {
    final now = DateTime.now();
    final datePart = DateFormat('yyyyMMdd').format(now);
    final timePart = DateFormat('HHmmss').format(now);
    final random = Random().nextInt(9999).toString().padLeft(4, '0');
    return '$datePart$timePart$random';
  }
  Future<void> _connectToCardReader() async {
  try {
    setState(() {
      _statusMessage =
          AppLocalizations.of(context)?.translate('connecting_card_reader') ??
              'Connecting to card reader...';
    });

    final response = await http.post(
      Uri.parse('$_apiBaseUrlLocal/card/connect'),
      headers: {'Content-Type': 'application/json'},
    );

    if (response.statusCode == 200) {
      final result = json.decode(response.body);
      if (result['success']) {
        if (mounted) {
          setState(() {
            _statusMessage = AppLocalizations.of(context)
                    ?.translate('card_reader_connected') ??
                'Card reader connected. Please place your card.';
          });
          // ✅ Make sure this is called:
          _startCardReading();
        }
      } else {
        if (mounted) {
          setState(() {
            _statusMessage = AppLocalizations.of(context)
                    ?.translate('card_reader_connection_failed') ??
                'Failed to connect card reader: ${result['message']}';
          });
        }
      }
    } else {
      if (mounted) {
        setState(() {
          _statusMessage = AppLocalizations.of(context)
                  ?.translate('card_reader_service_error') ??
              'Error connecting to card reader service';
        });
      }
    }
  } catch (e) {
    if (mounted) {
      setState(() {
        _statusMessage = AppLocalizations.of(context)
                ?.translate('card_reader_connection_error') ??
            'Error connecting to card reader: $e';
      });
    }
  }
}

  Future<void> _disconnectCardReader() async {
    try {
      await http.post(
        Uri.parse('$_apiBaseUrlLocal/card/disconnect'),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
     //log.log('Error disconnecting card reader: $e', level: LogLevel.error);
    }
  }

  Future<void> _startCardReading() async {
  if (!mounted) return;

  print('🔄 _startCardReading called');
  print('   _isReadingCard: $_isReadingCard');
  print('   _paymentSuccessful: $_paymentSuccessful');
  print('   _showCashQRCode: $_showCashQRCode');

  // ✅ Don't start if already reading or if showing cash QR
  if (_isReadingCard || _showCashQRCode) {
    print('⚠️ Not starting card reading - already reading or showing QR');
    return;
  }

  setState(() {
    _isReadingCard = true;
    _statusMessage =
        AppLocalizations.of(context)?.translate('place_card_message') ?? 
        'Please place your card on the reader or insert it...';
  });

  print('✅ Starting card reading timer');

  // 🔥 KEY CHANGE: Longer intervals for mobile detection
  _cardReadingTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
    if (!mounted || !_isReadingCard || _paymentSuccessful || _showCashQRCode) {
      timer.cancel();
      return;
    }

    try {
      final response = await http.post(
        Uri.parse('$_apiBaseUrlLocal/card/read'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 5)); // 🔥 Increased timeout

      if (response.statusCode == 200) {
        final result = json.decode(response.body);

        if (result['success']) {
          print('✅ Card/Mobile detected!');
          print('📋 Card data: $result');
          timer.cancel();
          
          if (mounted) {
            setState(() {
              _cardData = result;
              _isReadingCard = false;
            });
            _processCardData(result);
          }
        }
      }
    } catch (e) {
      print('❌ Error reading: $e');
    }
  });

  // Timeout after 60 seconds
  // Extended timeout for mobile payments
 // Timeout after 90 seconds
  Timer(const Duration(seconds: 90), () {
    if (_cardReadingTimer?.isActive == true && mounted) {
      _cardReadingTimer?.cancel();
      setState(() {
        _isReadingCard = false;
        _statusMessage = AppLocalizations.of(context)?.translate('card_reading_timeout') ??
            'Timeout. Please try again.';
      });
      
      // ✅ Play the failure audio here
      _playAudio('payment_faield_please_try_again_audio');
    }
  });
}

  void _processCardData(Map<String, dynamic> cardData) {
    if (!mounted) return;

    final isCredit = cardData['is_credit_card'] ?? true;
    final cardType = cardData['card_type'] ??
        AppLocalizations.of(context)?.translate('unknown') ??
        'Unknown';
    final applicationLabel = cardData['application_label'] ?? '';
    final cardholderName = cardData['cardholder_name'] ??
        AppLocalizations.of(context)?.translate('unknown') ??
        'Unknown';

    setState(() {
      _statusMessage =
          '${AppLocalizations.of(context)?.translate('card_detected') ?? 'Card detected'}: $cardholderName\n${AppLocalizations.of(context)?.translate('card') ?? 'Card'}: $cardType';
    });

    if (isCredit) {
      _processCreditCardPayment(cardData);
    } else {
      setState(() {
        _showPinInput = true;
        _statusMessage =
            AppLocalizations.of(context)?.translate('enter_pin_message') ??
                'Debit card detected. Please enter your 4-digit PIN:';
      });
    }
  }

  void _processCreditCardPayment(Map<String, dynamic> cardData) {
  if (!mounted) return;

  print('💳 _processCreditCardPayment started');

  setState(() {
    _isProcessingPayment = true;
    _statusMessage =
        AppLocalizations.of(context)?.translate('processing_credit_payment') ??
            'Processing credit card payment...';
  });

  Timer(const Duration(seconds: 2), () {
    if (!mounted) return;

    print('💳 Credit payment processing complete');

    setState(() {
      _isProcessingPayment = false;
      _paymentSuccessful = true;
      _statusMessage =
          AppLocalizations.of(context)?.translate('payment_successful') ??
              'Payment Successful!';
    });

    // ✅ Call onPaymentComplete callback
    print('🟢 About to call widget.onPaymentComplete');
    if (widget.onPaymentComplete != null) {
      print('🟢 widget.onPaymentComplete is NOT NULL - calling it now');
      widget.onPaymentComplete!();
      print('🟢 widget.onPaymentComplete called successfully');
    } else {
      print('🔴 ERROR: widget.onPaymentComplete is NULL!');
    }

    _redirectTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        print('💳 Navigating to email page');
        _isShowingWeightWarning=false;
        _navigateToEmailPage(cardData, isCredit: true);
      }
    });
  });
}

  void _processDebitCardPayment(Map<String, dynamic> cardData, String pin) {
  if (!mounted) return;

  print('💳 _processDebitCardPayment started');

  setState(() {
    _isProcessingPayment = true;
    _showPinInput = false;
    _statusMessage =
        AppLocalizations.of(context)?.translate('verifying_pin_processing') ??
            'Verifying PIN and processing payment...';
  });

  Timer(const Duration(seconds: 2), () {
    if (!mounted) return;

    if (pin.length == 4) {
      print('💳 Debit payment processing complete');

      setState(() {
        _isProcessingPayment = false;
        _paymentSuccessful = true;
        _statusMessage =
            AppLocalizations.of(context)?.translate('payment_successful') ??
                'Payment Successful!';
      });

      // ✅ Call onPaymentComplete callback
      print('🟢 About to call widget.onPaymentComplete');
      if (widget.onPaymentComplete != null) {
        print('🟢 widget.onPaymentComplete is NOT NULL - calling it now');
        widget.onPaymentComplete!();
        print('🟢 widget.onPaymentComplete called successfully');
      } else {
        print('🔴 ERROR: widget.onPaymentComplete is NULL!');
      }

      _redirectTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) {
          print('💳 Navigating to email page');
          _isShowingWeightWarning=false;
          _navigateToEmailPage(cardData, isCredit: false);
        }
      });
    } else {
      setState(() {
        _isProcessingPayment = false;
        _statusMessage =
            AppLocalizations.of(context)?.translate('invalid_pin_try_again') ??
                'Invalid PIN. Please try again.';
        _showPinInput = true;
        _pinInput = '';
      });
    }
  });
}

  void _navigateToEmailPage(Map<String, dynamic> cardData, {required bool isCredit}) {
  if (!mounted) return;

  final referenceNumber = _generateReferenceNumber();
  final paymentDateTime = DateTime.now();

  _turnOnGreenLED();

  Navigator.pushReplacement(
    context,
    MaterialPageRoute(
      builder: (context) => EmailReceiptPage(
        totalAmount: widget.totalAmount,
        subtotal: widget.subtotal,
        taxAmount: widget.taxAmount,
        originalPrice: widget.originalPrice,
        discountAmount: widget.discountAmount,
        cartItems: widget.cartItems,
        cardData: cardData,
        isCredit: isCredit,
        customerInfo: widget.customerInfo,
        totalWeight:widget.totalWeight,
        referenceNumber: referenceNumber,
        paymentDateTime: paymentDateTime,
        onNavigateToMain: widget.onNavigateToMain,
        onCleanupCheckout: widget.onCleanupCheckout,
        // ✅ ADD: Pass discount breakdown
        productDiscount: widget.productDiscount,
        couponDiscount: widget.couponDiscount,
        loyaltyDiscount: widget.loyaltyDiscount,
        finalCouponDiscount: widget.finalCouponDiscount,
      ),
    ),
  );
}
// ✅ ADD this method to PaymentPanel class
Future<void> _turnOnGreenLED() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/green/on'))
        .timeout(Duration(milliseconds: 500));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🟢 Green LED ON: $data');
    }
  } catch (e) {
    print('❌ Error turning ON green LED: $e');
  }
}

String _generateReferenceNumber() {
  final random = Random();
  final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
  final randomPart = random.nextInt(999999).toString().padLeft(6, '0');
  return '${timestamp.substring(timestamp.length - 11)}${randomPart}C';
}

  void _onPinDigitPressed(String digit) {
    if (_pinInput.length < 4) {
      setState(() {
        _pinInput += digit;
      });

      if (_pinInput.length == 4) {
        _processDebitCardPayment(_cardData!, _pinInput);
      }
    }
  }

  void _onPinBackspace() {
    if (_pinInput.isNotEmpty) {
      setState(() {
        _pinInput = _pinInput.substring(0, _pinInput.length - 1);
      });
    }
  }
   //_playAudio('payment_faield_please_try_again_audio');
  @override
  Widget build(BuildContext context) {
    
    final currencyFormat = NumberFormat.currency(symbol: '\$');

    return Material(
      color: Colors.transparent,
      child: Listener(  // ← ADD THIS: Global listener for all pointer events
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        if (mounted) {
          InactivityService().reset();
        }
      },
      onPointerMove: (_) {  // Optional but recommended for drags/scrolls
        if (mounted) {
          InactivityService().reset();
        }
      },
      child: Stack(
        children: [
          // Background overlay
          Container(
            color: Colors.black.withOpacity(0.6),
          ),

          // Main dialog-style container
          Center(
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.85,
                height: MediaQuery.of(context).size.height * 0.90,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    // Header
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _paymentSuccessful
                              ? [Colors.green.shade600, Colors.green.shade800]
                              : [Colors.blue.shade700, Colors.blue.shade900],
                        ),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(16),
                          topRight: Radius.circular(16),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _paymentSuccessful
                                ? Icons.check_circle
                                : Icons.payment,
                            color: Colors.white,
                            size: 40,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              _paymentSuccessful
                                  ? AppLocalizations.of(context)
                                          ?.translate('payment_complete') ??
                                      'Payment Complete'
                                  : AppLocalizations.of(context)
                                          ?.translate('payment_required') ??
                                      'Payment Required',
                              style: const TextStyle(
                                fontSize: 36,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          if (!_paymentSuccessful)
                            GestureDetector(
                              onTap: widget.onClose,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Separator line
                    Container(
                      height: 1,
                      width: double.infinity,
                      color: Colors.grey.shade300,
                    ),

                    // Payment Amount Panel
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      margin: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _paymentSuccessful
                            ? Colors.green.shade50
                            : Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _paymentSuccessful
                              ? Colors.green.shade200
                              : Colors.blue.shade200,
                          width: 2,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            AppLocalizations.of(context)
                                    ?.translate('amount_to_pay') ??
                                'Amount to Pay',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              color: _paymentSuccessful
                                  ? Colors.green.shade900
                                  : Colors.blue.shade900,
                            ),
                          ),
                          const SizedBox(width: 30),
                          Container(
                            height: 50,
                            width: 2,
                            color: _paymentSuccessful
                                ? Colors.green.shade200
                                : Colors.blue.shade200,
                          ),
                          const SizedBox(width: 30),
                          Text(
                            currencyFormat.format(widget.totalAmount),
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.bold,
                              color: _paymentSuccessful
                                  ? Colors.green.shade700
                                  : Colors.green.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Main content area
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: _showPinInput
                            ? _buildPinInputSection()
                            : _paymentSuccessful
                                ? _buildSuccessSection()
                                : _buildPaymentMethodsSection(),
                      ),
                    ),

                    // Bottom buttons
                    if (!_paymentSuccessful)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: const BorderRadius.only(
                            bottomLeft: Radius.circular(16),
                            bottomRight: Radius.circular(16),
                          ),
                        ),
                        child: Row(
                          children: [
                            // Retry button
                            if (!_isReadingCard && !_isProcessingPayment)
                              
                              Expanded(
                                child: SizedBox(
                                  height: 70,
                                  child: ElevatedButton.icon(
                                    onPressed: _startCardReading,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.blue.shade600,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      elevation: 3,
                                    ),
                                    icon: const Icon(Icons.refresh, size: 28),
                                    label: Text(
                                      AppLocalizations.of(context)
                                              ?.translate('retry') ??
                                          'Retry',
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (!_isReadingCard && !_isProcessingPayment)
                              const SizedBox(width: 20),

                            // Cancel button
                            Expanded(
                              child: SizedBox(
                                height: 70,
                                child: ElevatedButton.icon(
                                  onPressed: widget.onClose,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.grey.shade600,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 3,
                                  ),
                                  icon: const Icon(Icons.close, size: 28),
                                  label: Text(
                                    AppLocalizations.of(context)
                                            ?.translate('cancel') ??
                                        'Cancel',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
          // ✅ ADD hidden manager barcode field
          /*Positioned(
            left: -200,
            top: -200,
            child: _buildHiddenManagerBarcodeField(),
          ),*/
        ],
      ),
      ),
    );
  }

  Widget _buildPaymentMethodsSection() {
  // ✅ This should already be at the top, but verify:
  if (_showCashQRCode) {
    return _buildCashQRCodeSection();
  }

  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.grey.shade50,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.grey.shade300, width: 2),
    ),
    child: Column(
      children: [
        // Status message
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 20),
          decoration: BoxDecoration(
            color: Colors.blue.shade100,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.blue.shade300),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isReadingCard || _isProcessingPayment) ...[
                SizedBox(
                  width: 30,
                  height: 30,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(Colors.blue.shade600),
                  ),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Text(
                  _statusMessage,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.blue.shade900,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),

        // Card info if available
        if (_cardData != null) ...[
          _buildCardInfoPanel(),
          const SizedBox(height: 20),
        ],

        // Payment methods - 3 OPTIONS
        Expanded(
          child: Row(
            children: [
              // NFC Payment
              Expanded(
                child: _buildPaymentMethodCard(
                  color: Colors.blue,
                  icon: Icons.nfc,
                  title: AppLocalizations.of(context)
                          ?.translate('tap_your_phone') ??
                      'Tap Your Phone',
                  subtitle: AppLocalizations.of(context)
                          ?.translate('nfc_instruction') ??
                      'Hold your phone close to the reader',
                  animation: _pulseAnimation,
                ),
              ),

              const SizedBox(width: 16),

              // Card Payment
              Expanded(
                child: _buildPaymentMethodCard(
                  color: Colors.green,
                  icon: Icons.credit_card,
                  title: AppLocalizations.of(context)
                          ?.translate('insert_tap_card') ??
                      'Insert/Tap Card',
                  subtitle: AppLocalizations.of(context)
                          ?.translate('card_payment_instruction') ??
                      'Insert or tap your card on the reader',
                  animation: _pulseAnimation,
                  isCard: true,
                ),
              ),

              const SizedBox(width: 16),

              // Cash Payment with QR Code
              Expanded(
                child: _buildCashPaymentCard(),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildPaymentMethodCard({
  required MaterialColor color,  // Changed from Color to MaterialColor
  required IconData icon,
  required String title,
  required String subtitle,
  required Animation<double> animation,
  bool isCard = false,
}) {
  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: color.shade50,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.shade300, width: 2),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            return Transform.scale(
              scale: animation.value,
              child: Container(
                width: isCard ? 120 : 100,
                height: isCard ? 80 : 100,
                decoration: BoxDecoration(
                  color: color.shade100,
                  borderRadius: isCard ? BorderRadius.circular(12) : null,
                  shape: isCard ? BoxShape.rectangle : BoxShape.circle,
                  border: Border.all(
                    color: color.shade600,
                    width: 4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: color.withOpacity(0.3),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: Icon(
                  icon,
                  size: isCard ? 45 : 50,
                  color: color.shade700,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: color.shade800,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade700,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}


Widget _buildCashPaymentCard() {
  return InkWell(
    onTap: _handleCashPayment,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orange.shade300, width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return Transform.scale(
                scale: _pulseAnimation.value,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    color: Colors.orange.shade100,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.orange.shade600,
                      width: 4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.orange.withOpacity(0.3),
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.qr_code_2,
                    size: 50,
                    color: Colors.orange.shade700,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            AppLocalizations.of(context)?.translate('cash_payment') ??
                'Cash Payment',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.orange.shade800,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)?.translate('scan_qr_code') ??
                'Click to generate QR code receipt',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey.shade700,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}
Widget _buildCashQRCodeSection() {
  final currencyFormat = NumberFormat.currency(symbol: '\$');

  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.grey.shade50,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.grey.shade300, width: 2),
    ),
    child: Row(
      children: [
        // Left side - Receipt Preview
        Expanded(
          flex: 3,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300, width: 2),
            ),
            child: Column(
              children: [
                // Header
                Text(
                  mainglobals.storeName ?? 'Store Name',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade800,
                  ),
                ),
                Text(
                  mainglobals.address ?? 'Store Address',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 10),
                Divider(color: Colors.grey.shade400, thickness: 2),
                const SizedBox(height: 10),

                // Date & Time
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DateFormat('MM/dd/yyyy').format(DateTime.now()),
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    Text(
                      DateFormat('h:mm a').format(DateTime.now()),
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(color: Colors.grey.shade300),

                // Items List
                Expanded(
                  child: ListView.builder(
                    itemCount: widget.cartItems.length,
                    itemBuilder: (context, index) {
                      final item = widget.cartItems[index];
                      final quantity = item['quantity'] ?? 1;
                      final name = item['name'] ?? 'Unknown Item';
                      final total = item['total_price'] ?? item['total'] ?? 0.0;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$quantity x ',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                name,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                            ),
                            Text(
                              currencyFormat.format(total),
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                Divider(color: Colors.grey.shade300),
                const SizedBox(height: 10),

                // Totals
                _buildReceiptLine(
                  'Subtotal',
                  currencyFormat.format(widget.subtotal),
                ),
                if (widget.discountAmount > 0)
                  _buildReceiptLine(
                    'Discount',
                    '-${currencyFormat.format(widget.discountAmount)}',
                    color: Colors.red,
                  ),
                _buildReceiptLine(
                  'Tax',
                  currencyFormat.format(widget.taxAmount),
                ),
                const SizedBox(height: 8),
                Divider(color: Colors.grey.shade400, thickness: 2),
                const SizedBox(height: 8),
                _buildReceiptLine(
                  'TOTAL',
                  currencyFormat.format(widget.totalAmount),
                  isBold: true,
                  fontSize: 20,
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade300),
                  ),
                  child: Text(
                    'PAYMENT METHOD: CASH',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(width: 20),

        // Right side - QR Code (FIXED LAYOUT)
        Expanded(
          flex: 2,
          child: Container(
            padding: const EdgeInsets.all(16),  // Reduced from 20
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.shade300, width: 3),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,  // Changed
              children: [
                // Top Section - Icon and Title
                Column(
                  children: [
                    AnimatedBuilder(
                      animation: _pulseAnimation,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: _pulseAnimation.value,
                          child: Icon(
                            Icons.qr_code_scanner,
                            size: 40,  // Reduced from 50
                            color: Colors.orange.shade700,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),  // Reduced from 16
                    Text(
                      AppLocalizations.of(context)?.translate('scan_qr_receipt') ??
                          'Scan QR Code',
                      style: TextStyle(
                        fontSize: 22,  // Reduced from 24
                        fontWeight: FontWeight.bold,
                        color: Colors.orange.shade800,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),  // Reduced from 8
                    /*Text(
                      AppLocalizations.of(context)
                              ?.translate('receipt_details_qr') ??
                          'Receipt details included',
                      style: TextStyle(
                        fontSize: 14,  // Reduced from 16
                        color: Colors.grey.shade600,
                      ),
                      textAlign: TextAlign.center,
                    ),*/
                  ],
                ),

                // Middle Section - QR Code (takes available space)
                Expanded(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),  // Reduced from 16
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300, width: 2),
                      ),
                      child: QrImageView(
                        data: _qrCodeData,
                        version: QrVersions.auto,
                        size: 200,  // Reduced from 250
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),

                // Bottom Section - Status, Receipt Number, and Back Button
                Column(
                  children: [
                    // Waiting for scan indicator
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),  // Reduced padding
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.orange.shade300, width: 2),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 20,  // Reduced from 24
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,  // Reduced from 3
                              valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.orange.shade600),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(context)
                                      ?.translate('waiting_for_scan') ??
                                  'Waiting for scan...',
                              style: TextStyle(
                                fontSize: 14,  // Reduced from 16
                                fontWeight: FontWeight.w600,
                                color: Colors.orange.shade800,
                              ),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),  // Reduced from 12

                    // Receipt Number Display
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),  // Reduced padding
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        children: [
                          Text(
                            AppLocalizations.of(context)
                                    ?.translate('receipt_number') ??
                                'Receipt #',
                            style: TextStyle(
                              fontSize: 11,  // Reduced from 12
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _receiptNumber,
                              style: TextStyle(
                                fontSize: 14,  // Reduced from 16
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade800,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),  // Reduced from 12

                    // Back Button
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _qrScanCheckTimer?.cancel();  // Cancel QR scan polling
                          setState(() {
                            _showCashQRCode = false;
                            _statusMessage = AppLocalizations.of(context)
                                    ?.translate('select_payment_method') ??
                                'Please select a payment method';
                          });
                          // ✅ ADD THIS: Resume card reading when going back
                          _startCardReading();
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.grey.shade700,
                          side: BorderSide(color: Colors.grey.shade400, width: 2),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: Text(
                          AppLocalizations.of(context)?.translate('back') ?? 'Back',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
Widget _buildReceiptLine(String label, String value,
    {bool isBold = false, double fontSize = 14, Color? color}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: color ?? Colors.grey.shade700,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: color ?? Colors.grey.shade700,
          ),
        ),
      ],
    ),
  );
}
  Widget _buildCardInfoPanel() {
    if (_cardData == null) return const SizedBox();

    final cardType = _cardData!['card_type'] ?? 'Unknown';
    final cardholderName = _cardData!['cardholder_name'] ?? 'Unknown';
    final pan = _cardData!['pan'] ?? 'Unknown';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.shade300, width: 2),
      ),
      child: Row(
        children: [
          Icon(Icons.credit_card, color: Colors.green.shade600, size: 40),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cardholderName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '$cardType • $pan',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.check_circle, color: Colors.green.shade600, size: 32),
        ],
      ),
    );
  }

  Widget _buildPinInputSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300, width: 2),
      ),
      child: Row(
        children: [
          // Left side - Card info and status
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_cardData != null) _buildCardInfoPanel(),
                const SizedBox(height: 30),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orange.shade300, width: 2),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.lock, color: Colors.orange.shade700, size: 50),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)
                                ?.translate('debit_card_detected') ??
                            'Debit Card Detected',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Colors.orange.shade800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppLocalizations.of(context)
                                ?.translate('enter_4_digit_pin') ??
                            'Please enter your 4-digit PIN',
                        style: TextStyle(
                          fontSize: 20,
                          color: Colors.orange.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 30),

          // Right side - PIN pad
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // PIN display
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (index) {
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: index < _pinInput.length
                            ? Colors.blue.shade600
                            : Colors.grey.shade300,
                        boxShadow: index < _pinInput.length
                            ? [
                                BoxShadow(
                                  color: Colors.blue.withOpacity(0.3),
                                  blurRadius: 8,
                                ),
                              ]
                            : null,
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 30),

                // PIN Keypad
                Expanded(
                  child: _buildPinKeypad(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPinKeypad() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final availableWidth = constraints.maxWidth;
        final buttonHeight = (availableHeight - 24) / 4;
        final horizontalSpacing = 8.0;

        return Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildPinKeyRow(['1', '2', '3'], buttonHeight, horizontalSpacing),
            _buildPinKeyRow(['4', '5', '6'], buttonHeight, horizontalSpacing),
            _buildPinKeyRow(['7', '8', '9'], buttonHeight, horizontalSpacing),
            Row(
              children: [
                Expanded(
                  child: SizedBox(height: buttonHeight),
                ),
                SizedBox(width: horizontalSpacing),
                Expanded(
                  child: _buildPinKeyButton('0', buttonHeight),
                ),
                SizedBox(width: horizontalSpacing),
                Expanded(
                  child: _buildPinKeyButton(
                    '⌫',
                    buttonHeight,
                    isBackspace: true,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildPinKeyRow(
      List<String> keys, double buttonHeight, double spacing) {
    return Row(
      children: [
        Expanded(child: _buildPinKeyButton(keys[0], buttonHeight)),
        SizedBox(width: spacing),
        Expanded(child: _buildPinKeyButton(keys[1], buttonHeight)),
        SizedBox(width: spacing),
        Expanded(child: _buildPinKeyButton(keys[2], buttonHeight)),
      ],
    );
  }

  Widget _buildPinKeyButton(String text, double height,
      {bool isBackspace = false}) {
    return SizedBox(
      height: height,
      child: ElevatedButton(
        onPressed: () {
          if (isBackspace) {
            _onPinBackspace();
          } else {
            _onPinDigitPressed(text);
          }
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: isBackspace ? Colors.orange.shade100 : Colors.white,
          foregroundColor: isBackspace ? Colors.orange.shade800 : Colors.black87,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 2,
          side: BorderSide(color: Colors.grey.shade300, width: 2),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: height * 0.4,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
  void _turnOnLED() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/green/on'))
        .timeout(Duration(milliseconds: 500));
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🔴 LED ON: $data');
    }
  } catch (e) {
    print('❌ Error turning ON LED: $e');
  }
}
Future<void> _playAudio(String audioKey) async {
    try {
      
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
      final result = await Process.run(
        'mpg123',
        ['-a', 'bluealsa:HCI=hci0,NAME="TSCO-TS2321",PROFILE=a2dp', fullPath],
        runInShell: true,
      );
      if (result.exitCode != 0) {
        print('Playback failed: ${result.stderr}');
        await Process.run('paplay', [fullPath]);
      }
    } catch (e) {
      print('Audio playback error: $e');
    }
  }
  Widget _buildSuccessSection() {
    _playAudio("thank_you_payment_successful_audio");
    return Container(
      padding: const EdgeInsets.all(40),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade300, width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.green.withOpacity(0.3),
                  blurRadius: 20,
                ),
              ],
            ),
            child: Icon(
              Icons.check_circle,
              color: Colors.green.shade600,
              size: 80,
            ),
          ),
          const SizedBox(height: 30),
          Text(
            AppLocalizations.of(context)?.translate('payment_successful') ??
                'Payment Successful!',
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.bold,
              color: Colors.green.shade800,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            AppLocalizations.of(context)?.translate('thank_you_for_purchase') ??
                'Thank you for your purchase!',
            style: TextStyle(
              fontSize: 24,
              color: Colors.green.shade700,
            ),
          ),
          const SizedBox(height: 30),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.green.shade100,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(
              AppLocalizations.of(context)
                      ?.translate('redirecting_to_receipt') ??
                  'Redirecting to receipt page...',
              style: TextStyle(
                fontSize: 20,
                color: Colors.green.shade800,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==================== EMAIL RECEIPT PAGE ====================

class EmailReceiptPage extends StatefulWidget {
  final double totalAmount;
  final double subtotal;
  final double taxAmount;
  final double originalPrice;
  final double discountAmount;
  final List<Map<String, dynamic>> cartItems;
  final Map<String, dynamic> cardData;
  final bool? isCredit;
  final Map<String, dynamic>? customerInfo;
  final double totalWeight;
  final String? referenceNumber;
  final DateTime paymentDateTime;
  final VoidCallback onNavigateToMain;
  final VoidCallback? onCleanupCheckout;
  
  // ✅ ADD: Discount breakdown
  final double productDiscount;
  final double couponDiscount;
  final double loyaltyDiscount;
  final double finalCouponDiscount;

  const EmailReceiptPage({
    Key? key,
    required this.totalAmount,
    required this.subtotal,
    required this.taxAmount,
    required this.originalPrice,
    required this.discountAmount,
    required this.cartItems,
    required this.cardData,
    required this.isCredit,
    this.customerInfo,
    required this.totalWeight,
    this.referenceNumber,
    required this.paymentDateTime,
    required this.onNavigateToMain,
    this.onCleanupCheckout,
    // ✅ ADD: Discount breakdown with defaults
    this.productDiscount = 0.0,
    this.couponDiscount = 0.0,
    this.loyaltyDiscount = 0.0,
    this.finalCouponDiscount = 0.0,
  }) : super(key: key);

  @override
  _EmailReceiptPageState createState() => _EmailReceiptPageState();
}

class _EmailReceiptPageState extends State<EmailReceiptPage> {
  final TextEditingController _emailController = TextEditingController();
  bool _isSendingEmail = false;
  bool _emailSent = false;
  String _statusMessage = '';
// ✅ Simple weight checking for Done button
  Timer? _weightCheckTimer;
  double? _currentWeight;
  bool _allItemsRemoved = false;
  bool _hasHandledDone = false; // New flag to prevent multiple calls
  
  final String _apiBaseUrl = 'http://localhost:8001';
  final String _apiBaseUrlServer = 'http://api.aptinet.com:3002';
  final LoggingService log = LoggingService();
  final TextEditingController _managerBarcodeController = TextEditingController();
  final FocusNode _managerBarcodeFocusNode = FocusNode();
  final Object _managerScannerOwner = Object();
  
  bool _isHandlingManagerBarcode = false;
  bool _isThankYouDialogShowing = false; // optional if you want to track your own dialogs
 // _paymentCompleted=true;
  @override
  void dispose() {
    _emailController.dispose();
    _weightCheckTimer?.cancel();  // ✅ ADD    
    _managerBarcodeController.dispose(); // ✅ ADD
    _managerBarcodeFocusNode.dispose();  // ✅ ADD
    super.dispose();
  }
  @override
  void initState() {
    super.initState();
    
    // ✅ Set default email from customer info
    final customerEmail = widget.customerInfo?['email']?.toString().trim() ?? '';
    if (customerEmail.isNotEmpty) {
      _emailController.text = customerEmail;
    }
    // ✅ ADD: Start monitoring weight for removal
    _startWeightMonitoring_after_peyment();
    
    // ✅ Focus for manager barcode
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _managerBarcodeFocusNode.requestFocus();
    });
  }
  

Future<double> _getLiveWeight() async {
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/weight'))
        .timeout(const Duration(milliseconds: 1000));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return (data['weight'] as num?)?.toDouble() ?? (_currentWeight ?? 0.0);
    }
  } catch (_) {}
  return _currentWeight ?? 0.0;
}
  // ✅ ADD THIS METHOD - Called by EmailReceiptPage after payment
 /* void _handleManagerBarcodeInEmailPage(String barcode) async{
  if (!mounted) return;

  String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  if (!cleanedBarcode.startsWith('999')) return;

  print('🔑 Manager barcode detected in EmailReceiptPage');
  final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);
    if (managerData != null) {
      final int managerCode = managerData['role'] ?? 0;
      if (managerCode == 0) {
        _showManagerDialogInEmailPage();
      
      } else if (managerCode >= 1) {
        ManagerSettingsHelper.instance.showManagerSettingsDialog(
        context: context,
        onClosed: () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        },
        onAfterWifiNav: () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        },
        );
      }
    } 
}

void _showManagerDialogInEmailPage() {
  if (!mounted) return;

  showManagerOverrideDialogInPlace(
    context: context,
    products: widget.cartItems,
    currentWeight: _currentWeight ?? 0.0,
    expectedWeight: 0.0, // After payment, expected is 0 (all removed)
    diffrenceWeightTolerance: 0.000,
    onConfirm: () {
      _isManagerDialogShowing = false;
      print('✅ Manager confirmed in EmailReceiptPage');
      // Re-focus manager barcode field
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) _managerBarcodeFocusNode.requestFocus();
      });
    },
  );
}

Widget _buildHiddenManagerBarcodeField() {
  return SizedBox(
    width: 0,
    height: 0,
    child: TextField(
      controller: _managerBarcodeController,
      focusNode: _managerBarcodeFocusNode,
      autofocus: true,
      style: const TextStyle(fontSize: 1, color: Colors.transparent),
      showCursor: false,
      decoration: const InputDecoration(border: InputBorder.none),
      onSubmitted: (barcode) {
        _handleManagerBarcodeInEmailPage(barcode);
        _managerBarcodeController.clear();
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) _managerBarcodeFocusNode.requestFocus();
        });
      },
    ),
  );
}*/
  // ✅ NEW: Monitor weight to check if all items removed
void _startWeightMonitoring_after_peyment() {
  _weightCheckTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      
      try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/weight'))
            .timeout(const Duration(milliseconds: 1000));
        
        if (response.statusCode == 200 && mounted) {
          final data = json.decode(response.body);
          final weight = (data['weight'] as num?)?.toDouble() ?? 0.0;
          
          setState(() {
            _currentWeight = weight;
            // ✅ All items removed if weight < 50g
            _allItemsRemoved = weight < 0.005;
          });
          
          print('⚖️ Current weight: ${weight.toStringAsFixed(3)} kg - All removed: $_allItemsRemoved');
          
          // Automatic handle done when items removed
          if (_allItemsRemoved && !_hasHandledDone) {
            _hasHandledDone = true;
            _handleDoneButton();
          }
        }
      } catch (e) {
        // Silent fail
      }
    });
  }


// ✅ NEW: Show warning if items not removed
void _showRemoveItemsWarning() {
  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withOpacity(0.5),
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        width: MediaQuery.of(context).size.width * 0.4,
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: Colors.red.withOpacity(0.4),
              blurRadius: 30,
              offset: const Offset(0, 15),
            ),
          ],
          border: Border.all(
            color: Colors.white.withOpacity(0.2),
            width: 2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.15),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withOpacity(0.3),
                  width: 2,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Icon(
                    Icons.shopping_cart_outlined,
                    color: Colors.white,
                    size: 60,
                  ),
                  Positioned(
                    right: -5,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade600,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withOpacity(0.3),
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        Icons.priority_high,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 30),

            // Title
            Text(
              AppLocalizations.of(context)?.translate('remove_all_items') ??
              'Please Remove All Items',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
              textAlign: TextAlign.center,
            ),

            const SizedBox(height: 25),

            // Message Container
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.1),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                  color: Colors.white.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Column(
                children: [
                  // Items to remove visual
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.2),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          color: Colors.white.withOpacity(0.9),
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '+',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          Icons.shopping_bag_outlined,
                          color: Colors.white.withOpacity(0.9),
                          size: 24,
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          Icons.arrow_forward,
                          color: Colors.white.withOpacity(0.5),
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.green.withOpacity(0.3),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check,
                            color: Colors.green.shade300,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Message text
                  Text(
                    AppLocalizations.of(context)?.translate('remove_items_and_bag') ??
                    'Please remove all products AND your bag from the scale before continuing.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 20),

                  // Current weight display
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.amber.withOpacity(0.5),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.amber.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.scale,
                            color: Colors.amber.shade300,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context)?.translate('current_weight') ?? 
                              'Current Weight',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${(_currentWeight ?? 0).toStringAsFixed(3)} kg',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                                letterSpacing: 1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          Icons.arrow_downward,
                          color: Colors.amber.shade300,
                          size: 24,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 25),

            // Target hint
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.green.withOpacity(0.3),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.scale,
                    color: Colors.green.shade300,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    AppLocalizations.of(context)?.translate('target_weight') ?? 
                    'Target: 0.000 kg',
                    style: TextStyle(
                      color: Colors.green.shade200,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 30),

            // OK Button
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: double.infinity,
                height: 65,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: Colors.red.shade700,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
  bool _isValidEmail(String email) {
    return RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(email);
  }

  String _maskCardNumber(String pan) {
    if (pan.isEmpty || pan == 'N/A') return '**** **** **** ****';
    final cleanPan = pan.replaceAll(RegExp(r'[\s-]'), '');
    if (cleanPan.length < 4) return '**** **** **** ****';
    final lastFour = cleanPan.substring(cleanPan.length - 4);
    return '**** **** **** $lastFour';
  }

  String _generateReferenceNumber() {
    final random = Random();
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final randomPart = random.nextInt(999999).toString().padLeft(6, '0');
    return '${timestamp.substring(timestamp.length - 11)}${randomPart}C';
  }

  String _generateReceiptNumber() {
    final now = DateTime.now();
    final datePart = DateFormat('yyyyMMdd').format(now);
    final timePart = DateFormat('HHmmss').format(now);
    final random = Random().nextInt(9999).toString().padLeft(4, '0');
    return '$datePart$timePart$random';
  }

  String _generateQRCodeData(List<Map<String, dynamic>> items) {
    final qrContent = {
      'store': mainglobals.storeName ?? 'Store Name',
      'addr': mainglobals.address ?? 'Store Address',
      'date': DateFormat('MM/dd/yyyy').format(widget.paymentDateTime),
      'time': DateFormat('h:mm a').format(widget.paymentDateTime),
      'rcpt': _generateReceiptNumber(),
      'items': items.map((item) {
        final nameStr = item['name'].toString();
        final maxLen = nameStr.length < 15 ? nameStr.length : 15;
        return {
          'n': nameStr.substring(0, maxLen),
          'q': item['quantity'],
          'p': item['total_price'],
        };
      }).toList(),
      'sub': widget.subtotal,
      'tax': widget.taxAmount,
      'tot': widget.totalAmount,
      'pay': widget.isCredit == null ? 'CASH' : (widget.isCredit! ? 'CR' : 'DB'),  // ✅ UPDATED
      'last4': widget.isCredit == null ? 'N/A' : _maskCardNumber(widget.cardData['pan'] ?? '').split(' ').last,  // ✅ UPDATED
    };
    return json.encode(qrContent);
  }

  // ✅ NEW: Helper method to get payment info
  Map<String, String> _getPaymentInfo() {
    if (widget.isCredit == null) {
      // Cash payment
      return {
        'type': 'CASH',
        'display': 'Cash Payment',
        'method': 'Cash',
        'card_type': 'Cash',
      };
    } else if (widget.isCredit == true) {
      // Credit card
      return {
        'type': 'CREDIT_CARD',
        'display': 'Credit Card',
        'method': 'Credit Card',
        'card_type': widget.cardData['card_type'] ?? 
                     widget.cardData['card_brand'] ?? 
                     widget.cardData['application_label'] ?? 
                     'Credit',
      };
    } else {
      // Debit card
      return {
        'type': 'DEBIT_CARD',
        'display': 'Debit Card',
        'method': 'Debit Card',
        'card_type': widget.cardData['card_type'] ?? 
                     widget.cardData['card_brand'] ?? 
                     widget.cardData['application_label'] ?? 
                     'Debit',
      };
    }
  }

  Map<String, dynamic> _buildReceiptData() {
  final dateFormatter = DateFormat('MM/dd/yyyy');
  final timeFormatter = DateFormat('h:mm:ss a');
  final dateTimeFormatter = DateFormat('MM/dd/yyyy h:mm a');

  // ✅ Build items list with ALL discount details from each item
  final items = widget.cartItems.map((item) {
    // ✅ SAFE TYPE CONVERSIONS - use .toInt() and .toDouble()
    final quantity = ((item['quantity'] ?? 1) as num).toInt();
    final quantityplu = ((item['quantityplu'] ?? 1) as num).toInt();
    final weight = ((item['weight'] ?? 0.0) as num).toDouble();
    final isPlu = item['isPlu'] ?? false;
    final isPerEach = item['isPerEach'] ?? false;
    
    final originalUnitPrice = ((item['price'] ?? 0.0) as num).toDouble();
    
    // ✅ GET INDIVIDUAL DISCOUNTS FROM ITEM - safe conversion
    final discountPrice = ((item['discountPrice'] ?? 0.0) as num).toDouble();
    final couponPrice = ((item['couponPrice'] ?? 0.0) as num).toDouble();
    final loyaltyPrice = ((item['loyaltyPrice'] ?? 0.0) as num).toDouble();
    
    // Total discount per unit
    final totalDiscountPerUnit = discountPrice + couponPrice + loyaltyPrice;
    final finalUnitPrice = originalUnitPrice - totalDiscountPerUnit;
    
    final hasTax = (item['tax'] ?? 0) == 1;
    final totalPricePluBeforeDiscount = ((item['totalPricePluBeforeDiscount'] ?? 0.0) as num).toDouble();
    final lineTotal = ((item['total'] ?? 0.0) as num).toDouble();
    
    // ✅ Calculate line-level discounts based on PLU/quantity
    double effectiveQuantity;
    if (isPlu) {
      effectiveQuantity = isPerEach ? quantityplu.toDouble() : weight;
    } else {
      effectiveQuantity = quantity.toDouble();
    }
    
    final lineDiscountAmount = discountPrice * effectiveQuantity;
    final lineCouponAmount = couponPrice * effectiveQuantity;
    final lineLoyaltyAmount = loyaltyPrice * effectiveQuantity;
    final lineTotalDiscount = lineDiscountAmount + lineCouponAmount + lineLoyaltyAmount;
    
    // Calculate discount percentages
    double? discountPercentage;
    double? couponPercentage;
    double? loyaltyPercentage;
    
    if (originalUnitPrice > 0) {
      if (discountPrice > 0) {
        discountPercentage = (discountPrice / originalUnitPrice) * 100;
      }
      if (couponPrice > 0) {
        couponPercentage = (couponPrice / originalUnitPrice) * 100;
      }
      if (loyaltyPrice > 0) {
        loyaltyPercentage = (loyaltyPrice / originalUnitPrice) * 100;
      }
    }

    return {
      // Basic item info
      'name': item['name'] ?? 'Unknown Item',
      'barcode': item['barcode'] ?? '',
      'sku': item['sku'] ?? item['barcode'] ?? '',
      'isPlu': isPlu,
      'isPerEach': isPerEach,
      
      // Quantity info
      'quantity': quantity,
      'quantityplu': quantityplu,
      'weight': weight,
      'effective_quantity': effectiveQuantity,
      
      // ✅ ORIGINAL PRICING (before any discounts)
      'original_unit_price': originalUnitPrice,
      'original_line_total': totalPricePluBeforeDiscount,
      
      // ✅ INDIVIDUAL DISCOUNTS PER UNIT
      'discounts': {
        'product_discount': {
          'per_unit': discountPrice,
          'line_total': lineDiscountAmount,
          'percentage': discountPercentage != null 
              ? double.parse(discountPercentage.toStringAsFixed(2)) 
              : null,
          'has_discount': discountPrice > 0,
        },
        'coupon_discount': {
          'per_unit': couponPrice,
          'line_total': lineCouponAmount,
          'percentage': couponPercentage != null 
              ? double.parse(couponPercentage.toStringAsFixed(2)) 
              : null,
          'has_discount': couponPrice > 0,
        },
        'loyalty_discount': {
          'per_unit': loyaltyPrice,
          'line_total': lineLoyaltyAmount,
          'percentage': loyaltyPercentage != null 
              ? double.parse(loyaltyPercentage.toStringAsFixed(2)) 
              : null,
          'has_discount': loyaltyPrice > 0,
        },
        // Combined totals
        'total_discount_per_unit': totalDiscountPerUnit,
        'total_line_discount': lineTotalDiscount,
        'has_any_discount': lineTotalDiscount > 0,
      },
      
      // ✅ FINAL PRICING (after all discounts)
      'final_unit_price': finalUnitPrice,
      'final_line_total': lineTotal,
      
      // For backward compatibility
      'unit_price': finalUnitPrice,
      'total_price': lineTotal,
      'price': finalUnitPrice,
      'discount': totalDiscountPerUnit,
      'discountPrice': discountPrice,
      'couponPrice': couponPrice,
      'loyaltyPrice': loyaltyPrice,
      
      // Tax info
      'has_tax': hasTax,
      'tax_indicator': hasTax ? 'A' : '',
      
      // ✅ Display-ready strings
      'display': {
        'original_price': '\$${originalUnitPrice.toStringAsFixed(2)}',
        'final_price': '\$${finalUnitPrice.toStringAsFixed(2)}',
        'line_total': '\$${lineTotal.toStringAsFixed(2)}',
        'quantity_line': isPlu 
            ? (isPerEach 
                ? '$quantityplu x \$${finalUnitPrice.toStringAsFixed(2)}'
                : '${weight.toStringAsFixed(3)} kg x \$${finalUnitPrice.toStringAsFixed(2)}')
            : '$quantity x \$${finalUnitPrice.toStringAsFixed(2)}',
        // Individual discount displays
        'product_discount': discountPrice > 0 
            ? '-\$${discountPrice.toStringAsFixed(2)}' 
            : null,
        'coupon_discount': couponPrice > 0 
            ? '-\$${couponPrice.toStringAsFixed(2)}' 
            : null,
        'loyalty_discount': loyaltyPrice > 0 
            ? '-\$${loyaltyPrice.toStringAsFixed(2)}' 
            : null,
        'total_discount': lineTotalDiscount > 0 
            ? '-\$${lineTotalDiscount.toStringAsFixed(2)}' 
            : null,
      },
    };
  }).toList();

  // ✅ Calculate summary totals from items - SAFE CONVERSION
  double totalProductDiscount = 0.0;
  double totalCouponDiscount = 0.0;
  double totalLoyaltyDiscount = 0.0;
  int itemsWithProductDiscount = 0;
  int itemsWithCouponDiscount = 0;
  int itemsWithLoyaltyDiscount = 0;
  
  for (var item in items) {
    final discounts = item['discounts'] as Map<String, dynamic>;
    
    // ✅ SAFE: Cast to num first, then toDouble()
    final productDiscountLine = (discounts['product_discount']['line_total'] as num).toDouble();
    final couponDiscountLine = (discounts['coupon_discount']['line_total'] as num).toDouble();
    final loyaltyDiscountLine = (discounts['loyalty_discount']['line_total'] as num).toDouble();
    
    totalProductDiscount += productDiscountLine;
    totalCouponDiscount += couponDiscountLine;
    totalLoyaltyDiscount += loyaltyDiscountLine;
    
    if (productDiscountLine > 0) itemsWithProductDiscount++;
    if (couponDiscountLine > 0) itemsWithCouponDiscount++;
    if (loyaltyDiscountLine > 0) itemsWithLoyaltyDiscount++;
  }
  
  final totalAllDiscounts = totalProductDiscount + totalCouponDiscount + totalLoyaltyDiscount;

  // Generate receipt number
  final referenceNumber = widget.referenceNumber ?? _generateReferenceNumber();
  final receiptNumber = _generateReceiptNumber();

  // Get payment info
  final paymentInfo = _getPaymentInfo();

  // Get logo as base64
  final logoData = _getLogoData();

  // Generate QR code with discount info
  final qrData = _generateQRCodeDataWithItemDiscounts(items, receiptNumber);

  // ✅ SAFE: Calculate total quantity with safe type conversion
  int totalQuantity = 0;
  for (var item in widget.cartItems) {
    totalQuantity += ((item['quantity'] ?? 1) as num).toInt();
  }

  return {
    'email': _emailController.text.trim(),

    // 1. Store info with logo
    'store': {
      'name': mainglobals.storeName ?? 'Store Name',
      'address': mainglobals.address ?? 'Store Address',
      //'phone': mainglobals.storePhone ?? '',
      'phone': '855-221-1254',
      'logo_url': mainglobals.logoPath ?? '',
      'logo_base64': logoData['base64'] ?? '',
      'logo_mime_type': logoData['mimeType'] ?? 'image/png',
    },

    // 2. Transaction date/time
    'transaction': {
      'date': dateFormatter.format(widget.paymentDateTime),
      'time': timeFormatter.format(widget.paymentDateTime),
      'datetime': dateTimeFormatter.format(widget.paymentDateTime),
      'timestamp': widget.paymentDateTime.toIso8601String(),
    },

    // 3. Customer info
    'customer': {
      'loyalty_code': widget.customerInfo?['loyaltyCode'] ??
          widget.customerInfo?['loyalty_code'] ?? '',
      'name': widget.customerInfo?['name'] ?? 'Guest',
      'last_name': widget.customerInfo?['lastName'] ?? '',
      'phone': widget.customerInfo?['phone'] ?? '',
      'email': widget.customerInfo?['email'] ?? _emailController.text.trim(),
      'is_loyalty_member': widget.customerInfo != null,
    },

    // 4. ✅ Items list with FULL discount details for each item
    'items': items,
    'items_count': widget.cartItems.length,
    'total_quantity': totalQuantity,  // ✅ FIXED

    // 5. ✅ Totals with discount summary
    'totals': {
      'original_price': widget.originalPrice,
      'subtotal': widget.subtotal,
      'tax_amount': widget.taxAmount,
      'total': widget.totalAmount,
      'discount_amount': widget.discountAmount,
      
      // ✅ Discount summary (calculated from items)
      'discount_summary': {
        'product_discounts': {
          'total': totalProductDiscount,
          'items_count': itemsWithProductDiscount,
          'label': 'Product Discounts',
        },
        'coupon_discounts': {
          'total': totalCouponDiscount,
          'items_count': itemsWithCouponDiscount,
          'label': 'Coupon Savings',
        },
        'loyalty_discounts': {
          'total': totalLoyaltyDiscount,
          'items_count': itemsWithLoyaltyDiscount,
          'label': 'Loyalty Discounts',
        },
        'total_all_discounts': totalAllDiscounts,
        'has_discounts': totalAllDiscounts > 0,
      },
      
      // ✅ You saved display
      'you_saved': totalAllDiscounts,
      'you_saved_display': '\$${totalAllDiscounts.toStringAsFixed(2)}',
    },

    // 6. Payment info
    'payment': {
      'payment_type': paymentInfo['type'],
      'card_number_masked': widget.isCredit == null 
          ? 'N/A' 
          : _maskCardNumber(widget.cardData['pan'] ?? ''),
      'card_type': paymentInfo['method'],
      'card_brand': paymentInfo['card_type'],
      'card_entry': widget.isCredit == null
          ? 'QR Code'
          : (widget.cardData['entry_method'] ?? widget.cardData['card_entry'] ?? 'Chip'),
      'datetime': dateTimeFormatter.format(widget.paymentDateTime),
      'reference_number': referenceNumber,
      'authorization_code': widget.cardData['auth_code'] ?? '',
      'status': 'APPROVED',
      'cardholder_name': widget.cardData['cardholder_name'] ?? '',
    },

    // 7. Thank you message
    'message': {
      'primary': 'THANK YOU',
      'secondary': 'HAVE A NICE DAY',
    },

    // 8. QR code
    'qr_code': {
      'data': qrData,
      'format': 'json',
      'include_in_email': true,
    },

    // Receipt metadata
    'receipt_metadata': {
      'receipt_number': receiptNumber,
      'terminal_id': 'TERM001',
      'cashier_id': '',
      'version': '1.0',
      'generated_at': DateTime.now().toIso8601String(),
    },
  };
}

// ✅ Helper: Get logo as base64
Map<String, String> _getLogoData() {
  try {
    final logoPath = mainglobals.logoPath;
    
    if (logoPath == null || logoPath.isEmpty) {
      return {'base64': '', 'mimeType': ''};
    }

    final file = File(logoPath);
    
    if (!file.existsSync()) {
      print('⚠️ Logo file not found: $logoPath');
      return {'base64': '', 'mimeType': ''};
    }

    final bytes = file.readAsBytesSync();
    final base64String = base64Encode(bytes);

    String mimeType = 'image/png';
    final extension = logoPath.toLowerCase().split('.').last;
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        mimeType = 'image/jpeg';
        break;
      case 'png':
        mimeType = 'image/png';
        break;
      case 'gif':
        mimeType = 'image/gif';
        break;
      case 'webp':
        mimeType = 'image/webp';
        break;
    }

    return {
      'base64': base64String,
      'mimeType': mimeType,
    };
  } catch (e) {
    print('❌ Error loading logo: $e');
    return {'base64': '', 'mimeType': ''};
  }
}

// ✅ Generate QR code with item discount info
String _generateQRCodeDataWithItemDiscounts(
  List<Map<String, dynamic>> items, 
  String receiptNumber
) {
  final dateFormatter = DateFormat('MM/dd/yyyy');
  final timeFormatter = DateFormat('h:mm a');

  // Compact items with discount info
  final compactItems = items.map((item) {
    final name = item['name'].toString();
    final maxLen = name.length < 18 ? name.length : 18;
    final discounts = item['discounts'] as Map<String, dynamic>;
    
    return {
      'n': name.substring(0, maxLen),                           // name
      'q': item['effective_quantity'],                          // quantity
      'op': item['original_unit_price'],                        // original price
      'fp': item['final_unit_price'],                           // final price
      't': item['final_line_total'],                            // total
      // ✅ Individual discounts
      'd': {
        'p': discounts['product_discount']['line_total'],       // product discount
        'c': discounts['coupon_discount']['line_total'],        // coupon discount
        'l': discounts['loyalty_discount']['line_total'],       // loyalty discount
      },
    };
  }).toList();

  final qrContent = {
    'str': mainglobals.storeName ?? 'Store',
    'addr': mainglobals.address ?? '',
    'dt': dateFormatter.format(widget.paymentDateTime),
    'tm': timeFormatter.format(widget.paymentDateTime),
    'rcpt': receiptNumber,
    'items': compactItems,
    'sub': widget.subtotal,
    'disc': widget.discountAmount,
    'tax': widget.taxAmount,
    'tot': widget.totalAmount,
    'pay': widget.isCredit == null ? 'CASH' : (widget.isCredit! ? 'CR' : 'DB'),
    'last4': widget.isCredit == null 
        ? 'N/A' 
        : _maskCardNumber(widget.cardData['pan'] ?? '').split(' ').last,
  };

  return json.encode(qrContent);
}

  Future<void> _sendEmail() async {
    if (_emailController.text.trim().isEmpty) {
      _playAudio('enter_email_address_audio');
      setState(() {
        
        _statusMessage =
            AppLocalizations.of(context)?.translate('enter_email_address') ??
                'Please enter your email address';
      });
      return;
    }

    if (!_isValidEmail(_emailController.text.trim())) {
      setState(() {
        _statusMessage =
            AppLocalizations.of(context)?.translate('invalid_email_format') ??
                'Please enter a valid email address';
      });
      return;
    }

    setState(() {
      _isSendingEmail = true;
      _statusMessage =
          AppLocalizations.of(context)?.translate('sending_receipt') ??
              'Sending receipt...';
    });

    try {
      final receiptData = _buildReceiptData();

      final response = await http.post(
        Uri.parse('$_apiBaseUrl/payment/send-email'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(receiptData),
      );

      final result = json.decode(response.body);

      if (response.statusCode == 200 && result['success'] == true) {
        setState(() {
          _isSendingEmail = false;
          _emailSent = true;
          _statusMessage =
              '${AppLocalizations.of(context)?.translate('receipt_sent_successfully') ?? 'Receipt sent to'} ${_emailController.text}';
        });
      } else {
        setState(() {
          _isSendingEmail = false;
          _statusMessage = result['message'] ?? 'Failed to send email';
        });
      }
    } catch (e) {
      setState(() {
        _isSendingEmail = false;
        _statusMessage = 'Error: $e';
      });
     //log.log('Error sending email: $e', level: LogLevel.error);
    }
  }

  // New: Print Receipt method
  Future<void> _printReceipt() async {
    /*setState(() {
      _statusMessage = 'Printing receipt...';
    });

    try {
      final receiptData = _buildReceiptData();

      final response = await http.post(
        Uri.parse('$_apiBaseUrl/payment/print-receipt'), // Assuming this endpoint exists
        headers: {'Content-Type': 'application/json'},
        body: json.encode(receiptData),
      );

      final result = json.decode(response.body);

      if (response.statusCode == 200 && result['success'] == true) {
        setState(() {
          _statusMessage = 'Receipt printed successfully';
        });
      } else {
        setState(() {
          _statusMessage = result['message'] ?? 'Failed to print receipt';
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'Error: $e';
      });
    }*/
  }

  void _onEmailKeyPressed(String key) {
    setState(() {
      _emailController.text = _emailController.text + key;
    });
  }

  void _onEmailBackspace() {
    if (_emailController.text.isNotEmpty) {
      setState(() {
        _emailController.text =
            _emailController.text.substring(0, _emailController.text.length - 1);
      });
    }
  }

  Widget _buildSummaryColumn(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: Colors.green.shade900,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  Widget _buildVerticalDivider(Color color) {
    return Container(
      height: 50,
      width: 2,
      color: color,
    );
  }

  Widget _buildItemCard(Map<String, dynamic> item, NumberFormat currencyFormat) {
    final price = item['price']?.toDouble() ?? 0.0;
    final quantity = item['quantity']?.toInt() ?? 1;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['name'] ?? 'Unknown',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'Qty: $quantity × ${currencyFormat.format(price)}',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              currencyFormat.format(price * quantity),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.green.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }
    bool _isZeroing = false;
  int _zeroAttempt = 0;
Future<void> _zeroLoadCell() async {
  const int maxRetries = 25;
  const Duration timeout = Duration(seconds: 5);
  
  if (mounted) {
    setState(() {
      _isZeroing = true;
      _zeroAttempt = 0;
    });
  }
  
  try {
    const serverUrl = 'http://localhost:8001/zero-calibration';
    
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      if (mounted) {
        setState(() {
          _zeroAttempt = attempt;
        });
      }
      
      try {
       //log.log('🔄 Zero calibration attempt $attempt/$maxRetries', level: LogLevel.info);
       //log.log('   URL: $serverUrl', level: LogLevel.debug);
        
        final response = await http.post(
          Uri.parse(serverUrl),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ).timeout(timeout);
        
       print('   Response status: ${response.statusCode}');
       print('   Response body: ${response.body}');
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          bool isSuccess = (data['success'] == true);
          
          if (isSuccess) {
            if (mounted) {
              setState(() {
                _isZeroing = false;
              });
            }
            
            final message = data['message'] ?? 'Zero calibration successful';
           //log.log('✅ Zero calibration successful!', level: LogLevel.info);
            
            if (mounted) {
              /*ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(message),
                  backgroundColor: Colors.green,
                  duration: Duration(seconds: 2),
                ),
              );*/
            }
            
            return;
          } else {
            final error = data['error'] ?? 'Unknown error';
           //log.log('❌ Zero calibration failed: $error', level: LogLevel.warning);
            
            if (mounted) {
              /*ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Zero failed: $error'),
                  backgroundColor: Colors.orange,
                ),
              );*/
            }
          }
        } else {
         //log.log('❌ HTTP ${response.statusCode}: ${response.body}',                level: LogLevel.warning);
        }
        
      } on TimeoutException catch (e) {
       //log.log('⏱️ Timeout on attempt $attempt: $e', level: LogLevel.warning);
      } on SocketException catch (e) {
       //log.log('🔌 Network error on attempt $attempt: $e', level: LogLevel.error);
       //log.log('   Check if server is running and accessible', level: LogLevel.error);
      } catch (e) {
       //log.log('💥 Exception on attempt $attempt: $e', level: LogLevel.error);
      }
      
      if (attempt < maxRetries) {
        final delay = Duration(milliseconds: 1000 * attempt);
       //log.log('⏳ Waiting ${delay.inSeconds}s before retry...',                level: LogLevel.info);
        await Future.delayed(delay);
      }
    }
    
   //log.log('🚫 Zero calibration failed after $maxRetries attempts', level: LogLevel.error);
    
    if (mounted) {
      /*ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Zero calibration failed after $maxRetries attempts'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );*/
    }
    
    throw Exception('Zero calibration failed after $maxRetries attempts');
    
  } catch (e) {
   //log.log('💀 Fatal zero calibration error: $e', level: LogLevel.error);
    // Don't rethrow to prevent app crash
  } finally {
    if (mounted) {
      setState(() {
        _isZeroing = false;
        _zeroAttempt = 0;
      });
    }
  }
}
  // ✅ NEW: Validate weight before allowing "Done"
  void _handleDoneButton() async {
    if (!_allItemsRemoved) {
      _showRemoveItemsWarning();
      return;
    }
    // ✅ FIRST: Call cleanup to stop CheckoutPage monitoring
    if (widget.onCleanupCheckout != null) {
      print('🧹 Calling onCleanupCheckout to stop weight monitoring');
      widget.onCleanupCheckout!();
  }
  print('✅ Done button pressed - all items removed - navigating to MainApp');
  
  // Stop local weight checking
   _zeroLoadCell();
  _weightCheckTimer?.cancel();
  completeCheckout=true;
 // ✅ Show loading overlay to prevent seeing CheckoutPage
  if (mounted) {
    /*showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black87,
      builder: (context) => WillPopScope(
        onWillPop: () async => false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                strokeWidth: 3,
              ),
              SizedBox(height: 20),
              Text(
                AppLocalizations.of(context)?.translate('returning_to_shop') ?? 
                'Returning to new shop...',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );*/
  }
  
  // Turn off green LED
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/green/off'))
        .timeout(Duration(milliseconds: 500));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🔴 Green LED OFF: $data');
    }
  } catch (e) {
    print('❌ Error turning OFF green LED: $e');
  }
  
  // Turn on blue LED
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/blue/on'))
        .timeout(Duration(milliseconds: 500));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🔵 Blue LED ON: $data');
    }
  } catch (e) {
    print('❌ Error turning ON blue LED: $e');
  }
  
  // ✅ Small delay for LEDs to switch
  await Future.delayed(Duration(milliseconds: 100));
  
  // ✅ Call cleanup to stop CheckoutPage monitoring
  if (widget.onCleanupCheckout != null) {
    print('🧹 Calling onCleanupCheckout to stop weight monitoring');
    widget.onCleanupCheckout!();
  }
  
  // ✅ Close loading dialog if still mounted
  if (mounted && Navigator.of(context).canPop()) {
    Navigator.of(context).pop(); // Close loading dialog
  }
  
  // ✅ Pop all routes back to first (MainApp screen)
  if (mounted) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
  
  // ✅ Small delay to ensure clean navigation
  await Future.delayed(Duration(milliseconds: 50));
  
  // ✅ Trigger reset in MainApp
  widget.onNavigateToMain();
  
  print('✅ Navigation to MainApp completed');
}
  @override
  Widget build(BuildContext context) {
    
    final currencyFormat = NumberFormat.currency(symbol: '\$');
    final paymentInfo = _getPaymentInfo();  // ✅ Get payment info once

    return Listener(
    onPointerDown: (_) {
      if (mounted) {
        InactivityService().reset();
      }
    },
    onPointerMove: (_) {
      if (mounted ) {
        InactivityService().reset();
      }
    },
    child: Scaffold(
      body: Stack(
        children: [
          // Background overlay
          Container(
            color: Colors.black.withOpacity(0.6),
          ),

          // Main dialog-style container
          Center(
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.92,
                height: MediaQuery.of(context).size.height * 0.92,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    // Header
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.green.shade600,
                            Colors.green.shade800
                          ],
                        ),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(16),
                          topRight: Radius.circular(16),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle,
                            color: Colors.white,
                            size: 40,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)
                                      ?.translate('payment_complete') ??
                                  'Payment Complete',
                              style: const TextStyle(
                                fontSize: 36,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(width: 56),
                        ],
                      ),
                    ),

                    // Separator line
                    Container(
                      height: 1,
                      width: double.infinity,
                      color: Colors.grey.shade300,
                    ),

                    // Success Summary Panel - ✅ UPDATED
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      margin: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: Colors.green.shade200, width: 2),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildSummaryColumn(
                            AppLocalizations.of(context)
                                    ?.translate('amount_paid') ??
                                'Amount Paid',
                            currencyFormat.format(widget.totalAmount),
                            Colors.green.shade700,
                          ),
                          _buildVerticalDivider(Colors.green.shade200),
                          _buildSummaryColumn(
                            AppLocalizations.of(context)
                                    ?.translate('payment_method') ??
                                'Payment Method',
                            paymentInfo['method']!,  // ✅ "Cash Payment", "Credit Card", or "Debit Card"
                            Colors.black87,
                          ),
                          _buildVerticalDivider(Colors.green.shade200),
                          _buildSummaryColumn(
                            AppLocalizations.of(context)
                                    ?.translate('card_type') ??
                                'Type',
                            paymentInfo['card_type']!,  // ✅ Card type or "Cash"
                            Colors.black87,
                          ),
                          _buildVerticalDivider(Colors.green.shade200),
                          _buildSummaryColumn(
                            AppLocalizations.of(context)
                                    ?.translate('items') ??
                                'Items',
                            '${widget.cartItems.length}',
                            Colors.black87,
                          ),
                        ],
                      ),
                    ),

                    // Main content area
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Left: Email input with keyboard
                            Expanded(
                              flex: 2,
                              child: Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: Colors.blue.shade200, width: 2),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.email,
                                            color: Colors.blue.shade700,
                                            size: 28),
                                        const SizedBox(width: 12),
                                        Text(
                                          AppLocalizations.of(context)
                                                  ?.translate('email_receipt') ??
                                              'Email Receipt',
                                          style: TextStyle(
                                            fontSize: 26,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue.shade900,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      AppLocalizations.of(context)?.translate(
                                              'enter_email_for_receipt') ??
                                          'Enter your email to receive a receipt:',
                                      style: TextStyle(
                                        fontSize: 18,
                                        color: Colors.blue.shade800,
                                      ),
                                    ),
                                    const SizedBox(height: 16),

                                    // Email display field
                                    Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color: Colors.blue.shade300,
                                            width: 2),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(Icons.alternate_email,
                                              color: Colors.blue.shade600,
                                              size: 28),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                // ✅ Add label if email is from customer info
                                                if (_emailController.text.isNotEmpty && 
                                                    _emailController.text == widget.customerInfo?['email'])
                                                  Text(
                                                    'Customer Email',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.blue.shade700,
                                                      fontWeight: FontWeight.w500,
                                                    ),
                                                  ),
                                                Text(
                                                  _emailController.text.isEmpty
                                                      ? 'example@email.com'
                                                      : _emailController.text,
                                                  style: TextStyle(
                                                    fontSize: 22,
                                                    color: _emailController.text.isEmpty
                                                        ? Colors.grey.shade500
                                                        : Colors.black87,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (_emailController.text.isNotEmpty)
                                              IconButton(
                                                onPressed: () {
                                                  setState(() {
                                                    _emailController.clear();
                                                  });
                                                },
                                                icon: Icon(Icons.clear,
                                                    color: Colors.grey.shade600),
                                                tooltip: 'Clear email',
                                              ),
                                          ],
                                        ),
                                      ),

                                    // Status message
                                    if (_statusMessage.isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: _emailSent
                                              ? Colors.green.shade100
                                              : Colors.orange.shade100,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              _emailSent
                                                  ? Icons.check_circle
                                                  : Icons.info,
                                              color: _emailSent
                                                  ? Colors.green.shade700
                                                  : Colors.orange.shade700,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                _statusMessage,
                                                style: TextStyle(
                                                  color: _emailSent
                                                      ? Colors.green.shade900
                                                      : Colors.orange.shade900,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],

                                    const SizedBox(height: 16),

                                    // Email keyboard
                                    Expanded(
                                      child: EmailKeyboard(
                                        controller: _emailController,
                                        onTextChanged: () => setState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const SizedBox(width: 20),

                            // Right: Survey instead of order summary
                            Expanded(
                              flex: 3,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade50,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: Colors.grey.shade300, width: 2),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            AppLocalizations.of(context)?.translate('rate_your_experience') ?? 'Rate Your Experience',
                                            style: const TextStyle(
                                              fontSize: 26,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 180),
                                          // Survey icons
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                            children: [
                                              _buildSurveyOption(
                                                icon: Icons.sentiment_very_dissatisfied,
                                                color: Colors.red,
                                                label: AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'bad') ??
                                                          'UNSATISFIED',
                                                isSelected: _selectedRating == 'BAD',
                                              ),
                                              _buildSurveyOption(
                                                icon: Icons.sentiment_dissatisfied,
                                                color: Colors.orange,
                                                label: AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'not_good') ??
                                                          'AVERAGE',
                                                isSelected: _selectedRating == 'NOT GOOD',
                                              ),
                                              _buildSurveyOption(
                                                icon: Icons.sentiment_neutral,
                                                color: Colors.yellow,
                                                label: AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'good') ??
                                                          'GOOD',
                                                isSelected: _selectedRating == 'GOOD',
                                              ),
                                              _buildSurveyOption(
                                                icon: Icons.sentiment_satisfied,
                                                color: Colors.lightGreen,
                                                label: AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'very_good') ??
                                                          'VERY GOOD',
                                                isSelected: _selectedRating == 'VERY GOOD',
                                              ),
                                              _buildSurveyOption(
                                                icon: Icons.sentiment_very_satisfied,
                                                color: Colors.green,
                                                label: AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'excelent') ??
                                                          'EXCELLENT',
                                                isSelected: _selectedRating == 'EXCELLENT',
                                              ),
                                            ],
                                          ),
                                        const SizedBox(height: 20),
                                        const Divider(thickness: 2, height: 24),

                                        // Optional: show selected feedback
                                        if (_selectedRating != null)
                                          Center(
                                            child: Padding(
                                              padding: const EdgeInsets.only(top: 16),
                                              child: Text('${AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'you_selected') ??
                                                          'EXCELLENT'}:{$_selectedRating}',
                                                style: TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w600,
                                                  color: _getColorForRating(_selectedRating!),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  // Action buttons
                                  Row(
                                    children: [
                                      // Send Email button
                                      Expanded(
                                        child: SizedBox(
                                          height: 80,
                                          child: ElevatedButton.icon(
                                            onPressed: _emailSent || _isSendingEmail
                                                ? null
                                                : _sendEmail,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: _emailSent
                                                  ? Colors.green.shade600
                                                  : Colors.blue.shade600,
                                              foregroundColor: Colors.white,
                                              disabledBackgroundColor:
                                                  Colors.grey.shade400,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              elevation: 3,
                                            ),
                                            icon: _isSendingEmail
                                                ? const SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 3,
                                                      valueColor:
                                                          AlwaysStoppedAnimation<
                                                                  Color>(
                                                              Colors.white),
                                                    ),
                                                  )
                                                : Icon(
                                                    _emailSent
                                                        ? Icons.check
                                                        : Icons.send,
                                                    size: 28,
                                                  ),
                                            label: Text(
                                              _isSendingEmail
                                                  ? AppLocalizations.of(context)
                                                          ?.translate(
                                                              'sending') ??
                                                      'Sending...'
                                                  : _emailSent
                                                      ? AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'sent') ??
                                                          'Sent ✓'
                                                      : AppLocalizations.of(
                                                                  context)
                                                              ?.translate(
                                                                  'send_receipt') ??
                                                          'Send Receipt',
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 20),
                                      // Print Receipt button
                                      Expanded(
                                        child: SizedBox(
                                          height: 80,
                                          child: ElevatedButton.icon(
                                            onPressed: _printReceipt,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.blue.shade600,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                              elevation: 3,
                                            ),
                                            icon: Icon(Icons.print, size: 28),
                                            label: Text(
                                              AppLocalizations.of(context)?.translate('print_receipt') ?? 'Print Receipt',
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 20),
                                      // Print Receipt button
                                      Expanded(
                                        child: SizedBox(
                                          height: 80,
                                          child: ElevatedButton.icon(
                                            onPressed:() {
                                              _playAudio('thank_you_for_shopping_audio');
                                               InactivityService().reset();
                                                if (adIsShowing) {
                                                  closeAdOverlay();
                                                  Future.delayed(const Duration(milliseconds: 80));
                                                } 
                                              _showMessage_surgry(AppLocalizations.of(context)?.translate('thank_you_for_shopping') ?? 
                                                'THANK YOU FOR YOUR SHOPPING.\nYOU MAY NOW REMOVE ALL ITEMS FROM THE CART.');
                                              },  
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.blue.shade600,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                              elevation: 3,
                                            ),
                                            
                                            label: Text(
                                              AppLocalizations.of(context)?.translate('finish') ?? 'Finish',
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ),
          // ✅ ADD hidden manager barcode field
          /*Positioned(
            left: -200,
            top: -200,
            child: _buildHiddenManagerBarcodeField(),
          ),*/
        ],
      ),
     ),
    );
  }
  String? _selectedRating;
  Color _getColorForRating(String rating) {
  switch (rating) {
    case 'EXCELLENT':
      return Colors.green;
    case 'VERY GOOD':
      return Colors.lightGreen;
    case 'GOOD':
      return Colors.yellow.shade800;
    case 'NOT GOOD':
      return Colors.orange;
    case 'BAD':
      return Colors.red;
    default:
      return Colors.grey;
  }
}
Future<void> _playAudio(String audioKey) async {
    try {
      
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
      final result = await Process.run(
        'mpg123',
        ['-a', 'bluealsa:HCI=hci0,NAME="TSCO-TS2321",PROFILE=a2dp', fullPath],
        runInShell: true,
      );
      if (result.exitCode != 0) {
        print('Playback failed: ${result.stderr}');
        await Process.run('paplay', [fullPath]);
      }
    } catch (e) {
      print('Audio playback error: $e');
    }
  }
  // New: Build survey option widget
  Widget _buildSurveyOption({
    required IconData icon,
    required Color color,
    required String label,
    required bool isSelected,
  }) {
    // Define sizes and opacity based on selection
    final double iconSize = isSelected ? 140 : 120;
    final double opacity = isSelected ? 1.0 : 0.4;
    final Color effectiveColor = isSelected ? color : Colors.grey;

    return GestureDetector(
      onTap: () async {
        setState(() {
          _selectedRating = label; // Update selected state
        });
        // Send to server (use the exact string expected by backend)
        final receiptNumber = widget.referenceNumber;  // or your real receipt number
        final success = await _submitRating(receiptNumber!, label);

        if (success) {
          _playAudio('message_rating_audio');
           InactivityService().reset();
          if (adIsShowing) {
            closeAdOverlay();
            Future.delayed(const Duration(milliseconds: 80));
          } 
          _showMessage_surgry(AppLocalizations.of(context)?.translate('message_rating') ?.replaceAll('{rating}', label) ?? 'THANK YOU FOR YOUR FEEDBACK: $label, NOW YOU CAN REMOVE ALL ITEMS FROM THE CART');
        }
      },
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 300),
        opacity: opacity,
        child: Column(
          children: [
            AnimatedScale(
              scale: isSelected ? 1.15 : 1.0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              child: Icon(
                icon,
                size: iconSize,
                color: effectiveColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: isSelected ? 24 : 22,
                color: effectiveColor,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
}
  
  Future<bool> _submitRating(String receiptNumber, String rating) async {
  try {
    final payload = {
      'receipt_number': receiptNumber,
      'rating': rating,
      'rated_at': DateTime.now().toUtc().toIso8601String(),
      // Optional extra fields you might want:
      // 'total_amount': widget.totalAmount,
      // 'payment_method': _getPaymentInfo()['method'],
      // 'customer_email': _emailController.text.trim(),
    };

    final response = await http.post(
     Uri.parse('$_apiBaseUrlServer/api/submit-rating'), // ← change to your real endpoint
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: json.encode(payload),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      print('Rating saved successfully: $rating for receipt $receiptNumber');
      return true;
      // Optional: show success message or disable survey
    } else {
      print('Failed to save rating: ${response.statusCode} ${response.body}');
      // Optional: show error to user
      return false;
    }
  } catch (e) {
    print('Error submitting rating: $e');
    return false;
  }
}
  void _showMessage_surgry(String message) {
  if (!mounted) return;
   InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.4),
    transitionDuration: const Duration(milliseconds: 300),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.3),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        )),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      
      
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
                      ThemeManager.instance.getColor('dialog.removal.container.background.gradient.endColor'),
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(25),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 25,
                offset: const Offset(0, 10),
              ),
            ],
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 2,
                  ),
                ),
                child: Icon(
                  Icons.info_outline,
                  color: Colors.white,
                  size: 50,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Message
              Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    },
  );
}
}

// ==================== EMAIL KEYBOARD WIDGET ====================

class EmailKeyboard extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onTextChanged;

  const EmailKeyboard({
    super.key,
    required this.controller,
    this.onTextChanged,
  });

  void _onKeyPressed(String key) {
    controller.text = controller.text + key;
    onTextChanged?.call();
  }

  void _onBackspace() {
    if (controller.text.isNotEmpty) {
      controller.text =
          controller.text.substring(0, controller.text.length - 1);
      onTextChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final rowHeight = (availableHeight - 32) / 5; // 5 rows with spacing

        return Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Row 1: Numbers
            _buildKeyRow(
                ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'], rowHeight),
            // Row 2: QWERTY
            _buildKeyRow(
                ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'], rowHeight),
            // Row 3: ASDF
            _buildKeyRow(
                ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '@'], rowHeight),
            // Row 4: ZXCV
            _buildKeyRow(
                ['z', 'x', 'c', 'v', 'b', 'n', 'm', '.', '_', '-'], rowHeight),
            // Row 5: Special keys
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _buildSpecialKey('.com', rowHeight,fontSize: 25),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _buildSpecialKey('.net', rowHeight,fontSize: 25),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _buildSpecialKey('@gmail.com', rowHeight,
                      fontSize: 25),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: rowHeight,
                    child: ElevatedButton(
                      onPressed: _onBackspace,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade100,
                        foregroundColor: Colors.orange.shade800,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      child: const Icon(Icons.backspace, size: 45),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildKeyRow(List<String> keys, double height) {
    return SizedBox(
      height: height,
      child: Row(
        children: keys.map((key) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SizedBox(
                height: height,
                child: ElevatedButton(
                  onPressed: () => _onKeyPressed(key),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: EdgeInsets.zero,
                    elevation: 1,
                  ),
                  child: Text(
                    key,
                    style: TextStyle(
                      fontSize: height * 0.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSpecialKey(String text, double height, {double? fontSize}) {
    return SizedBox(
      height: height,
      child: ElevatedButton(
        onPressed: () => _onKeyPressed(text),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.blue.shade100,
          foregroundColor: Colors.blue.shade800,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          padding: EdgeInsets.zero,
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: fontSize ?? 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}