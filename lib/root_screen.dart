import 'package:flutter/material.dart';
import 'main_app_screen.dart';
import 'invoice_list.dart';
import 'checkout_page.dart';
import 'api_service.dart';
import 'version_manager.dart';
import 'connectivity_service.dart';
import 'bluetooth_service.dart';

class RootScreen extends StatefulWidget {
  final ApiService apiService;
  final VersionManager versionManager;
  final ConnectivityService connectivityService;
  final Function(Locale) onLocaleChange; // ✅ ADD THIS

  const RootScreen({
    required this.apiService,
    required this.versionManager,
    required this.connectivityService,
    required this.onLocaleChange, // ✅ ADD THIS
    super.key,
  });

  @override
  _RootScreenState createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  int _currentIndex = 0; // 0 = MainApp, 1 = Invoice, 2 = Checkout
  
  // Data to pass between screens
  VoidCallback? _resetInactivityTimer;
  BluetoothService? _bluetoothService;
  Locale _currentLocale = Locale('en', '');
  double _taringWeight = 0.0;
  
  // Checkout data
  List<Map<String, dynamic>> _checkoutProducts = [];
  double _checkoutTotal = 0.0;
  double _checkoutTaxAmount = 0.0;
  double _checkoutDiscountAmount = 0.0;
  double _checkoutOriginalPrice = 0.0;
  Map<String, dynamic>? _customerInfo;
   double _totalWeight = 0.0;
  
  // ✅ Callback to notify invoice list when returning from checkout
  void Function({bool? shouldTriggerLogin})? _onReturnFromCheckout;
  VoidCallback? _onMainAppBecameActive;
  VoidCallback? _resetInvoiceList; // ✅ ADD THIS

  @override
  void initState() {
    super.initState();
    print('🏠 RootScreen initialized - starting at MainAppScreen');
  }

  // Navigate to InvoiceList from MainApp
  void showInvoice({
    VoidCallback? resetInactivityTimer,
    BluetoothService? bluetoothService,
    Locale? currentLocale,
    double taringWeight = 0.0,
    VoidCallback? onPaymentCompleted, // ✅ ADD THIS
  }) {
    print('📄 Switching to InvoiceList');
    if (mounted) {
      _resetInactivityTimer = resetInactivityTimer;
      _bluetoothService = bluetoothService;
      _currentLocale = currentLocale ?? Locale('en', '');
      _taringWeight = taringWeight;
      setState(() => _currentIndex = 1);
    }
  }

  // Navigate to Checkout from InvoiceList
  void showCheckout({
    required List<Map<String, dynamic>> products,
    required double total,
    required double taxAmount,
    required double discountAmount,
    required double originalPrice,
    Map<String, dynamic>? customerInfo,
    required double totalWeight,
  }) {
    print('💳 Switching to Checkout');
    if (mounted) {
      _checkoutProducts = products;
      _checkoutTotal = total;
      _checkoutTaxAmount = taxAmount;
      _checkoutDiscountAmount = discountAmount;
      _checkoutOriginalPrice = originalPrice;
      _customerInfo = customerInfo;
      _totalWeight=totalWeight;
      setState(() => _currentIndex = 2);
    }
  }
  void goToMainApp() {
    print('🏠 RootScreen.goToMainApp() called (after payment complete)');
    
    if (mounted) {
      // ✅ FIRST: Reset invoice list to clear all products
      print('🔄 Resetting invoice list before going to main...');
      _resetInvoiceList?.call();
      
      // THEN: Switch to main app
      setState(() => _currentIndex = 0);
      
      // FINALLY: Trigger scale reset dialog
      Future.delayed(Duration(milliseconds: 200), () {
        print('   Calling _onMainAppBecameActive callback');
        _onMainAppBecameActive?.call();
      });
    }
  }
  // ✅ Back to InvoiceList from Checkout
  void backToInvoice({bool? triggerLogin}) {
    print('🔙 Switching back to InvoiceList');
    if (mounted) {
      setState(() => _currentIndex = 1);
      
      // ✅ Call the callback if it exists
      Future.delayed(Duration(milliseconds: 100), () {
        _onReturnFromCheckout?.call(shouldTriggerLogin: triggerLogin);
      });
    }
  }

  // Back to MainApp from InvoiceList
  void backToMainApp() {
    print('🔙 RootScreen.backToMainApp() called');
    print('   Current index: $_currentIndex');
    
    if (mounted) {
      setState(() {
        print('   Setting index to 0 (MainApp)');
        _currentIndex = 0;
      });
      print('   ✅ Index set to: $_currentIndex');
      
      // ✅ Trigger callback after state update
      Future.delayed(Duration(milliseconds: 100), () {
        print('   Calling _onMainAppBecameActive callback');
        _onMainAppBecameActive?.call();
      });
    }
  }
  @override
  void dispose() {
    // Usually not much here, but if you add more listeners/timers later → clean them
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (_currentIndex == 2) {
          backToInvoice();
          return false;
        } else if (_currentIndex == 1) {
          backToMainApp();
          return false;
        }
        return false;
      },
      child: IndexedStack(
        index: _currentIndex,
        children: [
          // 0 - Main App Screen
          MainAppScreen(
            apiService: widget.apiService,
            versionManager: widget.versionManager,
            connectivityService: widget.connectivityService,
            onNavigateToInvoice: showInvoice,
            isActive: _currentIndex == 0,
            onBecameActive: (callback) { // ✅ Add this parameter
              _onMainAppBecameActive = callback;
            },
            onLocaleChange: widget.onLocaleChange,
          ),
          
          // 1 - Invoice List Screen
          InvoiceList(
            
            apiService: widget.apiService,
            bluetoothService: _bluetoothService ?? BluetoothService(),
            currentlocal: _currentLocale,
            taringWeight: _taringWeight,
            onNavigateBack: backToMainApp,
            onNavigateToCheckout: showCheckout,
            onReturnFromCheckout: (callback) { // ✅ Register callback
              _onReturnFromCheckout = callback;
            },
            onRegisterReset: (callback) { // ✅ ADD THIS
              _resetInvoiceList = callback;
            },
            isActive: _currentIndex == 1, // ✅ Pass active state
            onLocaleChange: widget.onLocaleChange,
          ),
          
          // 2 - Checkout Screen
          CheckoutPage(
            products: _checkoutProducts,
            total: _checkoutTotal,
            taxAmount: _checkoutTaxAmount,
            discountAmount: _checkoutDiscountAmount,
            originalPrice: _checkoutOriginalPrice,
            customerInfo: _customerInfo,
            totalWeight:_totalWeight,
            onNavigateBack: backToInvoice,
            onNavigateToMain: goToMainApp, // ✅ ADD THIS
            isActive: _currentIndex == 2, // ✅ ADD THIS
          ),
        ],
      ),
    );
  }
}