import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'  ;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'database_helper.dart';
import 'bluetooth_service.dart';
import 'dart:ui' as ui;
import 'logging_service.dart';
import 'package:http/http.dart' as http;
import 'custom_numeric_keyboard.dart';
import 'api_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:smart_shopping_cart/custom_just_numeric_keyboard.dart';
import 'localization.dart';
import 'main_app_screen.dart' as globals;
import 'main.dart' as mainglobals;
import 'them_manager.dart';
import 'camera_view.dart';
import 'weight_display.dart';
import 'weight_converter.dart';
import 'dart:math';
import 'wifi_setting.dart';
import 'widgets/store_layout_widget.dart';
import 'package:flutter/foundation.dart'; // For compute()
import 'checkout_page.dart';
import 'inactivity_service.dart';
import 'ad_controller.dart';
import 'optimized_camera_view.dart';


String cartSerialNumber = "";
int storeCode = 0;
double tax = 0.0;

final DatabaseHelper dbHelper = DatabaseHelper();

class InvoiceList extends StatefulWidget {
  final ApiService apiService;
  final BluetoothService bluetoothService; // Added required parameter
  final Locale currentlocal;
  final double taringWeight;
  final VoidCallback onNavigateBack; // ✅ Back to MainApp
   // ✅ FIX: Change to a simpler callback type
  final void Function({
    required List<Map<String, dynamic>> products,
    required double total,
    required double taxAmount,
    required double discountAmount,
    required double originalPrice,
    Map<String, dynamic>? customerInfo,
    required double totalWeight,
  }) onNavigateToCheckout;
  final void Function(void Function({bool? shouldTriggerLogin})) onReturnFromCheckout; // ✅ Add this
  final void Function(VoidCallback) onRegisterReset; // ✅ ADD THIS
  final bool isActive; // ✅ ADD THIS
  


  const InvoiceList({
    super.key,
    required this.apiService,
    required this.bluetoothService, // Make BluetoothService required
    required this.currentlocal,
    required this.taringWeight,
    required this.onNavigateBack,
    required this.onNavigateToCheckout,
    required this.onReturnFromCheckout, // ✅ Add this
    required this.onRegisterReset, // ✅ ADD THIS
    this.isActive = false, // ✅ ADD THIS
  });

  @override
  _InvoiceListState createState() => _InvoiceListState();
}
enum BarcodeContext {
    productScanning,
    loyaltyScanning,
    managerOverride,
    removalDialog,
    searchDialog,
    couponScanning,
  }


class _InvoiceListState extends State<InvoiceList> with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  
  bool _isHelpActive = false;  // ✅ Add this
  bool _isStreaming = false;
  RawDatagramSocket? _udpSocket;
  final List<Map<String, dynamic>> _products = [];
  bool _isNegativeWeightDialogShowing = false;
  OverlayEntry? _negativeWeightOverlay;
  List<Map<String, dynamic>> _offerProducts = [];
  double _total = 0.0;
  int cameraSwitchTime = 8;
  double productWeightReal=0.0;
  Timer? _switchTimer;
  bool _isDisposed = false;
  bool _isLayoutComplete = false;
  //final GlobalKey _scaffoldKey = GlobalKey();
  double _taxAmount = 0.0;
  double _originalPrice=0.0;
  bool _isScanning = false;
  final FocusNode _barcodeFocusNode = FocusNode();
  final TextEditingController _barcodeController = TextEditingController();
  String _currentInvoiceCode = '';
  bool _invoiceInitialized = false;
  bool _showProductPopup = false;
  bool _showMapPopup = false;
  Map<String, dynamic>? _currentScannedProduct;
  Map<String, dynamic>? _currentMapProduct;
  double _discountAmount = 0.0;
  double totalPricePluBeforeDiscount=0.0;
  late AnimationController _popupAnimationController;
  late Animation<double> _opacityAnimation;
  late Animation<double> _scaleAnimation;
  late Animation<Offset> _slideAnimation;

  // Slider-related variables
  List<Map<String, dynamic>> _sliderMedia = [];
  PageController? _pageController;
  Timer? _sliderTimer;
  int _currentPage = 0;
  List<Player?> _videoPlayers = [];
  List<VideoController?> _videoControllers = [];
  StreamSubscription<Map<String, CartPosition>>? _positionSubscription;
  Timer? _positionUpdateTimer;
  final LoggingService log = LoggingService();
  List<dynamic> beacons = [];
  double cartX = 0.0;
  double cartY = 0.0;
  ui.Image? mapImage;
  bool isLoading = true;
  String errorMessage = '';
  final String apiUrl = 'http://localhost:8001/beacons';
  // Update interval in seconds
  final int updateInterval = 1;
  bool isRequesting = false;
  // Timer for periodic updates
  Timer? _timer;
  bool _showOfferPopup = false;
  Map<String, dynamic>? _currentOfferProduct;
  Timer? _proximityCheckTimer;
  final Set<int> _dismissedOfferIds = {};
  List<Offset> _navigationPath = [];
  bool _isLoadingPath = false;
  double _routeDistance = 0.0;
  double? _currentWeight;  
   // Polling interval for fetching weight (in milliseconds)
  Map<String, dynamic>? _currentProduct;
  double _totalWeight = 0.0; // Total weight of all products in the basket
  // Weight polling logic
  Timer? _weightPollingTimer;
   Timer? _weightValidationTimer;
  bool _isIncorrectProductDialogShowing = false;
  bool _isProductRemovalDialogShowing = false;
  List<Map<String, dynamic>> _productsPendingRemoval = [];
  List<Map<String, dynamic>> _productsPendingRemovalOriginally = [];
  List<Map<String, dynamic>> _productsPendingRemovalLast = [];
  Process? _libcameraProcess1;  // Camera 1 process
  Process? _libcameraProcess2; // Camera 2 process
  RawDatagramSocket? _udpSocket1; // Camera 1 socket
  RawDatagramSocket? _udpSocket2; // Camera 2 socket
  Uint8List? _currentFrame1; // Camera 1 frame
  Uint8List? _currentFrame2; // Camera 2 frame
  OverlayEntry? _unscannedOverlay;
  OverlayEntry? _incorrectOverlay;
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearchDialogOpen = false;
  bool _showKeyboard = false;
  bool _isValidating = false; // Add this to _InvoiceListState class
  bool _isLoyaltyScanMode = false;
  double couponPriceOrigin = 0.0;
  final FocusNode _dialogBarcodeFocusNode = FocusNode();
  double diffrenceWeightTolerance=0.0;
  List<Map<String, dynamic>> _candidates = [];
  // Enhanced position smoothing variables
  List<Map<String, double>> _positionHistory = [];
  static const int _maxHistorySize = 8;
  static const double _outlierThreshold = 5.0; // meters
  // Add these variables to your widget class
  
  bool _showDebugGrid = false; // Toggle for debug grid
  Timer? _pathUpdateTimer;
  bool _isNavigating = false;
  double _routeProgress = 0.0;
  int _currentWaypointIndex = 0;
  late AnimationController _animationController;
  Map<String, dynamic>? _currentRoute;
  String? _navigationError;
  StreamSubscription? _navigationSubscription;
  Color get color => _isNavigating ? Colors.green : Colors.blue;
  Map<String, dynamic>? _storeLayout;
  bool _isRouteInfoExpanded = false;
  Timer? weightPollingTimer;
  bool _showpluweighting=false;
  bool _isNonPluPopupOpen = false;
  double _basketFillPercentage = 0.0;
  double? _expectedProductWeight; // Store expected weight for validation
  Map<String, dynamic>? _productBeingValidated; // Store product being validated
  // Zero threshold - treat readings within ±5g as zero
  static const double _zeroThreshold = 0.003;
  // Tolerance for weight comparisons
  static const double _weightTolerance = 0.005;
  // Map layout state variables
  double _storeWidth = 0.0;
  double _storeHeight = 0.0;
  List<Map<String, dynamic>> _obstacles = [];
  Map<String, dynamic>? _currentCartPosition;
  bool _isLoadingMap = false;
  // ✅ ADD: Prevent duplicate return from checkout calls
  bool _isHandlingReturnFromCheckout = false;
  // Add these class-level variables
  StreamSubscription? _socketSubscription1;
  StreamSubscription? _socketSubscription2;
  DateTime _lastFrameTime1 = DateTime.now();
  DateTime _lastFrameTime2 = DateTime.now();
   // ===== ADD THESE NEW VARIABLES ====
  // Camera watchdog
  Timer? _cameraWatchdog;
  DateTime _lastFrameReceived1 = DateTime.now();
  DateTime _lastFrameReceived2 = DateTime.now();
  
  int _buildCount=0;
   // Throttling state
  Uint8List? _latestFrame1;  // ← Buffer for latest frame
  Uint8List? _latestFrame2;
  Timer? _frameUpdateTimer;   // ← Single timer for both cameras
  final StreamController<Uint8List?> _camera1Controller = StreamController<Uint8List?>.broadcast();
  final StreamController<Uint8List?> _camera2Controller = StreamController<Uint8List?>.broadcast();
  final StreamController<double> _weightController = StreamController<double>.broadcast();
 

  final List<OverlayEntry> _activeOverlays = [];
  bool _ageVerified = false;
  bool _hasWineProducts = false;
  bool _wineNotificationShown = false;
  BarcodeContext _currentBarcodeContext = BarcodeContext.productScanning;
  Timer? _bagRemovalTimeoutTimer;
  final Duration _bagRemovalTimeout = const Duration(minutes: 2);
  final GlobalKey<NavigatorState> _dialogNavigatorKey = GlobalKey<NavigatorState>();
  BuildContext? _dialogContext;
   bool _isDialogShowing = false;
  bool fromCondidateOrScan=false;
  

  @override
  bool get wantKeepAlive => true; // ✅ Keep alive
  @override
  void initState() {
    super.initState();
    try {
      WidgetsFlutterBinding.ensureInitialized();
      MediaKit.ensureInitialized();
    } catch (e, stackTrace) {
     //log.log('Error initializing media_kit: $e\nStack trace: $stackTrace', level: LogLevel.error);
    }
    
    //_tareLoadCell();
   /* _animationController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
     _initializeInvoice();
    
    _expectedWeight = 0.0;
    //_startWeightPolling();
    //_loadObstaclesGrid();
    try {
      WidgetsFlutterBinding.ensureInitialized();
      MediaKit.ensureInitialized();
    } catch (e, stackTrace) {
     //log.log('Error initializing media_kit: $e\nStack trace: $stackTrace', level: LogLevel.error);
    }

    _popupAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, -0.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeInOut,
    ));

    _opacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeInOut,
    ));

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeOut,
    ));

    _cleanupExistingCameraProcesses();
    if (globals.customerInfo != null) {
     //log.log('Customer: ${globals.customerInfo?["name"]}', level: LogLevel.info);
    }
    //#_getInfoNeeded();
    _startUdpStream();
    //_debugFrameStatus(); // ← ADD THIS
    _loadSliderMedia();
    _startFrameUpdateTimer();
    //_startMediaUpdateCheck(); 
    _fetchOfferProducts();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted && !_isDisposed) {
        InactivityService().reset();
        await dbHelper.clearUnpaidItems();
        _focusBarcodeField();
      }
    });
  _searchController.addListener(_onSearchChanged);

// Listen to navigation updates
    _navigationSubscription = widget.apiService.navigationStream.listen((data) {
      if (mounted) {
        setState(() {
          if (data['type'] == 'navigation_update') {
            _currentRoute = data['route'];
          } else if (data['type'] == 'navigation_completed') {
            _isNavigating = false;
            _currentRoute = null;
            _navigationPath = [];
            //_navigationPath = null;
            _showMessage(
            AppLocalizations.of(context)?.translate('destination_reached') ?? '🎯 Destination reached!', isError: false,
            );
            
          } else if (data['type'] == 'navigation_error') {
            _navigationError = data['error'];
            _isNavigating = false;
          }
        });
      }
    });
    // ✅ Register the reset callback
    widget.onRegisterReset(_resetInvoiceList);
  */
}
@override
  void didUpdateWidget(InvoiceList oldWidget) {
    super.didUpdateWidget(oldWidget);
    
    print('🔄 InvoiceList didUpdateWidget called');
    print('   Old isActive: ${oldWidget.isActive}');
    print('   New isActive: ${widget.isActive}');
    
    // ✅ Re-register callback if changed
    if (oldWidget.onReturnFromCheckout != widget.onReturnFromCheckout) {
      widget.onReturnFromCheckout(_handleReturnFromCheckout);
    }
    
    // Detect when screen becomes active
    if (!oldWidget.isActive && widget.isActive) {
      print('📄 InvoiceList became ACTIVE');
      _resetInvoiceList();
      _onScreenBecameActive();
    }
    
    // Detect when screen becomes inactive
    if (oldWidget.isActive && !widget.isActive) {
      print('📄 InvoiceList became INACTIVE');
      _onScreenBecameInactive();
    }
  }

  // ✅ ADD: Method to reset all invoice data
  void _resetInvoiceList() {
    print('🔄 Resetting InvoiceList - clearing all products and state');
    
    
    // ✅ First close all dialogs
    _closeAllDialogs();
    // Stop all ongoing operations
    _stopWeightPolling();

   // _weightPollingGeneration++;
   // _weightValidationGeneration++;
    
    // Clear all data
    setState(() {
     
      _searchController.clear();  // Clear text if needed
      _barcodeController.clear();
      _frameUpdateTimer?.cancel();
      if (completeCheckout) {
       _products.clear();
       _ageVerified = false;
      }
      _isHelpActive = false;  // ✅ Add this
      _isStreaming = false;
      _isNegativeWeightDialogShowing = false;
      _offerProducts.clear();
      _total = 0.0;
      cameraSwitchTime = 8;
      productWeightReal=0.0;
      _isDisposed = false;
      _isLayoutComplete = false;
      _taxAmount = 0.0;
      _originalPrice=0.0;
      _isScanning = false;
      _currentInvoiceCode = '';
      _invoiceInitialized = false;
      _showProductPopup = false;
      _showMapPopup = false;
      _discountAmount = 0.0;
      totalPricePluBeforeDiscount=0.0;
     _sliderMedia.clear();
     _currentPage = 0;
     _videoPlayers.clear();
     _videoControllers.clear();
     beacons.clear();
     cartX = 0.0;
     cartY = 0.0;
     isLoading = true;
     errorMessage = '';
     isRequesting = false;
     _showOfferPopup = false; 
     _navigationPath.clear();
     _isLoadingPath = false;
     _routeDistance = 0.0;
     _currentWeight=0.0;   
     _totalWeight = 0.0; 
     _isIncorrectProductDialogShowing = false;
     _isProductRemovalDialogShowing = false;
     _productsPendingRemoval.clear();
     _productsPendingRemovalOriginally.clear();
     _productsPendingRemovalLast.clear();
     _searchResults.clear();
     _isSearchDialogOpen = false;
     _showKeyboard = false;
     _isValidating = false; // Add this to _InvoiceListState class
     _isLoyaltyScanMode = false;
     couponPriceOrigin = 0.0; 
     diffrenceWeightTolerance=0.0;
     _candidates.clear();
     _positionHistory.clear();
     _showDebugGrid = false; // Toggle for debug grid
     _isNavigating = false;
     _routeProgress = 0.0;
     _currentWaypointIndex = 0;
     _storeLayout;
     _isRouteInfoExpanded = false;
     _showpluweighting=false;
     _isNonPluPopupOpen = false;
     _basketFillPercentage = 0.0;
     _expectedProductWeight=0.0; // Store expected weight for validation
     _storeWidth = 0.0;
     _storeHeight = 0.0;
     _obstacles.clear();
     _isLoadingMap = false;
     _isHandlingReturnFromCheckout = false;
     _activeOverlays.clear();
     
     _hasWineProducts = false;
     _wineNotificationShown = false;
      _calculateTotal();
      _calculateTotalWeight();
      _updateTotal();
      completeCheckout=false;
      // ✅ Cancel all timers
      _cancelBagRemovalTimeoutTimer();
      _cancelBagRemovalTimer();
      _cancelBagReturnTimer();
      _cancelUnscannedTimer();
      _dialogContext = null;
      //_focusBarcodeField();
    });
    
    // Clear global customer info if needed
    //globals.customerInfo = null;
    
    print('✅ InvoiceList reset complete - ready for next customer');
  }
  // ✅ Called when screen becomes visible
  // Called when screen becomes visible
  
  void _onScreenBecameActive() async {
    
    print('🔄 InvoiceList screen activated - resetting state');
    if (!widget.isActive) {
      print('⚠️ Screen not actually active, aborting activation');
      return;
    }
    _animationController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
    
    _popupAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, -0.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeInOut,
    ));

    _opacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeInOut,
    ));

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _popupAnimationController,
      curve: Curves.easeOut,
    ));
    _startUdpStream();
    _startFrameUpdateTimer();
    _loadSliderMedia();
    _fetchOfferProducts();
    
    
    // Reset navigation flag (only if not handling return from checkout)
    if (!_isHandlingReturnFromCheckout) {
      //_focusBarcodeField();
      _isNavigating = false;
      _isWeightPollingPaused = false;
      
      // Wait a moment for screen to be fully visible
      await Future.delayed(Duration(milliseconds: 300));
      
      if ( mounted && widget.isActive) {
        // Start weight polling
        print('▶️ Starting weight polling');
        _startWeightPolling();
        _searchController.addListener(_onSearchChanged);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isDisposed) {
            _focusBarcodeField();
          }
        });
      }
    }
    
    //FocusScope.of(context).requestFocus(_barcodeFocusNode);
  }

  // Called when screen becomes hidden
  void _onScreenBecameInactive() {
    print('⏸️ InvoiceList screen deactivated - stopping polling');
    _cancelBagRemovalTimeoutTimer();
    _cancelBagRemovalTimer();
    _cancelBagReturnTimer();
    _cancelUnscannedTimer();
    _dialogContext = null;
    _stopWeightPolling();
    //_weightController.close();
    //_camera1Controller.close();
    //_camera2Controller.close();
    _frameUpdateTimer?.cancel();
    _socketSubscription1?.cancel();
    _socketSubscription2?.cancel();
    _udpSocket1?.close();
    _udpSocket2?.close();
    _libcameraProcess1?.kill(ProcessSignal.sigkill);
    _libcameraProcess2?.kill(ProcessSignal.sigkill);
    _isLoadingMap = false;
    _mediaUpdateCheckTimer?.cancel();
    _isNavigating = true;
    _cancelAllSubscriptions();
    _navigationSubscription?.cancel();
    //_animationController.dispose();
    _pathUpdateTimer?.cancel();
    _searchController.removeListener(_onSearchChanged);
    //_searchController.dispose();
    _weightPollingTimer?.cancel();
    weightPollingTimer?.cancel();
    _weightValidationTimer?.cancel();
    _cancelIncorrectProductTimer(); // NEW
    _cancelUnscannedTimer(); // NEW
    _cancelBagRemovalTimer(); // ✅ ADD
    _cancelBagReturnTimer();  // ✅ ADD
    //_popupTimer?.cancel();
    //_popupAnimationController.dispose();
    //_barcodeController.dispose();
    //_barcodeFocusNode.dispose();
   // _dialogBarcodeFocusNode?.dispose();
      _isDisposed = true;
      _proximityCheckTimer?.cancel();
      _positionUpdateTimer?.cancel();
      _positionSubscription?.cancel();
      widget.bluetoothService.stopCartTracking();
      _sliderTimer?.cancel();
      //_pageController?.dispose();
      _dialogDebounceTimer?.cancel();

      for (var player in _videoPlayers) {
        try {
          player?.dispose();
        } catch (e) {
        //log.log('Error disposing player: $e', level: LogLevel.error);
        }
      }
      _videoPlayers.clear();
      _videoControllers.clear();

      //_isDisposed = true;
    
      // Close sockets
      _udpSocket?.close();
      _switchTimer?.cancel();
      _timer?.cancel();
      _closeAllDialogs(); 
      stopStream();
    // ✅ CRITICAL: Close all dialogs and overlays
    _closeAllDialogs();
  }
  // ✅ ADD: Method to close all dialogs and overlays
  void _closeAllDialogs() {
    print('🚪 Closing all dialogs and overlays...');
    
    if (!mounted) return;
    
    try {
      // 1. Close any showDialog dialogs by popping until we can't anymore
      int popCount = 0;
      while (Navigator.of(context).canPop() && popCount < 10) {
        Navigator.of(context).pop();
        popCount++;
        print('   Popped dialog #$popCount');
      }
      
      // 2. Remove any manual overlay entries
      for (var overlay in _activeOverlays) {
        try {
          overlay.remove();
          print('   Removed overlay entry');
        } catch (e) {
          print('   Error removing overlay: $e');
        }
      }
      _activeOverlays.clear();
      
      // 3. Reset any dialog state flags you might have
      if (mounted) {
        setState(() {
          _isNegativeWeightDialogShowing = false;
          // Add any other dialog state flags here
        });
      }
      
      print('✅ All dialogs closed');
    } catch (e) {
      print('❌ Error closing dialogs: $e');
    }
  }
  // ✅ Called when returning from checkout
  void _handleReturnFromCheckout({bool? shouldTriggerLogin}) async {
    print('🔙 _handleReturnFromCheckout called');
    print('   shouldTriggerLogin: $shouldTriggerLogin');
    _calculateTotalWeight();
    // ✅ Prevent duplicate calls
    if (_isHandlingReturnFromCheckout) {
      print('⚠️ Already handling return from checkout, skipping duplicate call');
      return;
    }
    
    _isHandlingReturnFromCheckout = true;
    
    try {
      // ✅ Check if user wants to login
      if (shouldTriggerLogin == true) {
        print('🔐 Login triggered from checkout page');
        
        // Important: Reset navigation flags FIRST
        _isNavigating = false;
        _isWeightPollingPaused = false;
        
        // Wait for screen to be fully visible
        await Future.delayed(Duration(milliseconds: 300));
        
        if (!_isDisposed && mounted) {
          // Trigger customer login
          await _triggerCustomerLoginFromCheckout();
        }
        
        return; // Don't restart polling yet
      }

      // Normal return (no login)
      print('🔄 Normal return from checkout - restarting polling');
      
      if (!_isDisposed && mounted) {
        _isNavigating = false;
        _isWeightPollingPaused = false;
        
        await Future.delayed(const Duration(milliseconds: 100));
        
        if (!_isDisposed && mounted && widget.isActive) {
          _startWeightPolling();
          print('✅ Weight polling restarted successfully');
        }
      }
    } finally {
      // ✅ Reset flag after a delay
      Future.delayed(Duration(seconds: 2), () {
        _isHandlingReturnFromCheckout = false;
      });
    }
  }
void _showMessage(String message, {bool isError = false,int secondsVariable=3}) {
  if (!mounted) return;
  if (_isDialogShowing) {
    return;  // Do nothing, ignore the scan
  }
  _isDialogShowing = true;
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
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
      // Auto dismiss after 3 seconds
      Future.delayed(Duration(seconds: secondsVariable), () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.4,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isError
                  ? [Colors.red.shade700, Colors.red.shade900]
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
              
             /* const SizedBox(height: 20),
              
              // Auto-dismiss indicator
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AppLocalizations.of(context)?.translate('tap_to_dismiss') ?? 
                  'Tap anywhere to dismiss',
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
  _isDialogShowing = false;
}

int _isWeightUnique(double weight) {
  if (weight <= 0) return 3;
  
  List<Map<String, dynamic>> matches = [];
  double tolerance = 0.004; // Increased tolerance to 3g, -4g
  
  // Round the target weight to 3 decimal places
  weight = double.parse(weight.toStringAsFixed(3));
  
  for (var product in _products) {
    final bool isPLU = product['isPlu'] ?? false;
    double productWeight = product['weight']?.toDouble() ?? 0.0;
    final int quantity = product['quantity']?.toInt() ?? 1;
    
    if (productWeight <= 0) continue;
    
    // Round product weight to 3 decimal places
    productWeight = double.parse(productWeight.toStringAsFixed(3));
    
    if (isPLU) {
      if ((productWeight - weight).abs() <= tolerance) {
        matches.add({...product, 'matchType': 'PLU'});
       //log.log(AppLocalizations.of(context)?.translate('found_plu_weight_match') ?? 'Found PLU weight match: ${product['name']}, Weight: $productWeight', level: LogLevel.debug);
      }
    } else {
      for (int i = 1; i <= quantity; i++) {
        double totalWeight = double.parse((productWeight * i).toStringAsFixed(3));
        if ((totalWeight - weight).abs() <= tolerance) {
          matches.add({...product, 'matchType': 'nonPLU', 'quantity': i});
         //log.log(AppLocalizations.of(context)?.translate('found_non_plu_weight_match') ?? 'Found non-PLU weight match: ${product['name']} x$i, Weight: $totalWeight', level: LogLevel.debug);
        }
      }
    }
  }
  
  // Log all matches for debugging
  if (matches.length > 1) {
    
   //log.log(AppLocalizations.of(context)?.translate('multiple_matches_found_weight') ?? 'Multiple matches found for weight $weight:', level: LogLevel.debug);
    for (var match in matches) {
     //log.log(AppLocalizations.of(context)?.translate('match_details') ?? 'Match: ${match['name']}, Type: ${match['matchType']}, Weight: ${match['weight']}', level: LogLevel.debug);
    }
  }
  
  return matches.length ;
}
  // Function to calculate total weight
  void _calculateTotalWeight() {
    double calculatedWeight = 0.0;
    for (var product in _products) {
      final weight = product['weight']?.toDouble() ?? 0.0;
      final quantity = product['quantity']?.toDouble() ?? 1.0;
      calculatedWeight += weight * quantity;
      //log.log('Product: ${product['name']}, weight=$weight, qty=$quantity, contribution=${weight * quantity}', level: LogLevel.debug);
    }

    setState(() {
      _totalWeight = double.parse(calculatedWeight.toStringAsFixed(3));
      _basketFillPercentage = (_totalWeight / 40.0).clamp(0.0, 1.0);
      // Only sync expected weight with current weight if valid and no discrepancies
      if (_currentWeight != null && _currentWeight! >= 0 && (_currentWeight! - _totalWeight).abs() <= 0.005) {
        _expectedWeight = _currentWeight!;
      } else {
        _expectedWeight = _totalWeight;
      }
      _previousWeight = _currentWeight ?? _totalWeight;
    });

   /*log.log(
      AppLocalizations.of(context)?.translate('calculated_weights_debug') ?? 'Calculated weights: _totalWeight=$_totalWeight, _expectedWeight=$_expectedWeight, _currentWeight=$_currentWeight',
      level: LogLevel.debug,
    );*/

    if (_totalWeight >= 40.0) {
      _showWeightLimitPopup();
    }
    
  }
 
  // Add this to your state variables

  void _showWeightLimitPopup() {
    showDialog(
    context: context,
    barrierDismissible: false,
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
              children: [
                // Close button spacing
                const SizedBox(height: 10),

                // Icon
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.orange.withOpacity(0.4),
                      width: 2,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.scale,
                        color: Colors.orange.shade300,
                        size: 60,
                      ),
                      Positioned(
                        right: -5,
                        top: -5,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.red.shade500,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withOpacity(0.3),
                              width: 2,
                            ),
                          ),
                          child: Icon(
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
                  AppLocalizations.of(context)?.translate('weight_limit_exceeded') ?? 
                  'Weight Limit Exceeded',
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
                      // Weight indicator
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.red.withOpacity(0.4),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.monitor_weight,
                              color: Colors.red.shade300,
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '≥ 40 kg',
                              style: TextStyle(
                                color: Colors.red.shade200,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.arrow_upward,
                              color: Colors.red.shade300,
                              size: 24,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Message text
                      Text(
                        AppLocalizations.of(context)?.translate('cart_weight_limit_message') ?? 
                        'The cart cannot continue as the total weight has reached or exceeded 40 kg. Please remove some items.',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w500,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 20),

                      // Visual progress bar
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '0 kg',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.6),
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  AppLocalizations.of(context)?.translate('limit') ?? 'LIMIT',
                                  style: TextStyle(
                                    color: Colors.red.shade300,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '40 kg',
                                  style: TextStyle(
                                    color: Colors.red.shade300,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: LinearProgressIndicator(
                                value: 1.0,
                                minHeight: 10,
                                backgroundColor: Colors.white.withOpacity(0.2),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.red.shade400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 25),

                // Action hint
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.amber.withOpacity(0.3),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.remove_shopping_cart_outlined,
                        color: Colors.amber.shade300,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          AppLocalizations.of(context)?.translate('remove_items_to_continue') ?? 
                          'Remove some items to continue',
                          style: TextStyle(
                            color: Colors.amber.shade200,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),

                // OK Button
                GestureDetector(
                  onTap: () {
                    InactivityService().reset();
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    height: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      gradient: LinearGradient(
                        colors: [
                          Colors.grey.shade400,
                          Colors.grey.shade600,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.3),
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
                            color: Colors.white,
                            size: 24,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 10),
              ],
            ),

            // Top right close button (X)
            Positioned(
              top: 0,
              right: 0,
              child: GestureDetector(
                onTap: () {
                  InactivityService().reset();
                  Navigator.pop(context);
                },
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.3),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.close,
                    color: Colors.white,
                    size: 28,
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

  void _showProductInfoPopup(Map<String, dynamic> product) async{

    InactivityService().reset();
   //log.log("Showing product popup for: ${product['name']}", level: LogLevel.info);
    if (_isDisposed || !mounted || _isValidating) return;
    setState(() {
      _showProductPopup = true;
      _currentScannedProduct = product;
    });
    await _playPriceAudio(product['price']-(product['discountPrice']+product['loyaltyPrice']+product['couponPrice']));
    _startWeightValidation(product);
  }

  bool _isWeightPollingPaused = false;
  bool _isUnscannedProductDialogShowing = false;
  double _expectedWeight = 0.0;
  // Add these variables to your state
  double _weightBeforeRemoval = 0.0;
 
  Timer? _dialogDebounceTimer;
  double _previousWeight = 0.0;
  bool _isIncorrectProductInBasket = false;
  final int _productAddCooldownMs = 5000;
  DateTime? _lastProductAddTime;
  bool _isProductAddCooldown = false;
  int stabilityHistorySize = 1;  
   int _weightPollingGeneration = 0;
  int _weightValidationGeneration = 0;
  // Update your _startWeightValidation method to integrate with the server validation
  bool _isRestartingPolling = false;
  // At the top of your class, replace fixed tolerance:
  static const double _minAbsoluteTolerance = 0.015; // 15g minimum
  static const double _percentageTolerance = 0.03;   // 3% of expected weight    // More readings for confidence
  Timer? _incorrectProductTimer;
  static const Duration _incorrectProductDelay = Duration(milliseconds: 1200); // NEW
void _startWeightValidation(Map<String, dynamic> product) {
  stabilityHistorySize=3;
  if (_isDisposed || !mounted || _isValidating || _isProductAddCooldown) {
   //log.log('Validation skipped', level: LogLevel.warning);
    if (_isProductAddCooldown) {
      _showCooldownMessage();
    }
    return;
  }

  _stopWeightValidation();
  _cancelIncorrectProductTimer();
  
  _weightValidationGeneration++;
  final currentGeneration = _weightValidationGeneration;

  // ✅ Store product and expected weight for validation
  _productBeingValidated = product;
  _expectedProductWeight = product['weight']?.toDouble();

  setState(() {
    _isValidating = true;
    _isRestartingPolling = false;
  });

  double initialWeight = _currentWeight ?? 0.0;
  double lastCheckedWeight = initialWeight;
  
  List<double> measurementHistory = [initialWeight];
  
  int validationStabilitySize = 3;
  final double validationStabilityThreshold = 0.005;
  
  bool productAdded = false;
  bool serverRequestInProgress = false;
 
  final meanWeight = product['weight']?.toDouble();
  final bool hasLearnedWeight = meanWeight != null && meanWeight > 0;
  
  /*log.log(
    hasLearnedWeight 
      ? '🎯 Product has learned weight: ${meanWeight!.toStringAsFixed(4)}kg - using local validation'
      : '📚 Product needs learning - will validate with server',
    level: LogLevel.info
  );*/

  _weightValidationTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) async {
    
    if (currentGeneration != _weightValidationGeneration) {
      _cancelIncorrectProductTimer();
      timer.cancel();
      return;
    }
    
    if (productAdded || _isDisposed || !mounted) {
      _cancelIncorrectProductTimer();
      timer.cancel();
      _weightValidationTimer?.cancel();
      _weightValidationTimer = null;
      setState(() {
        _isValidating = false;
      });
      return;
    }

    if (serverRequestInProgress) {
      return;
    }
    
    try {
      final currentWeight = _currentWeight ?? 0.0;
      
      if(!hasLearnedWeight) {
        validationStabilitySize = 5;
      } else {
        validationStabilitySize = 3;
      }
      
      if ((currentWeight - lastCheckedWeight).abs() > 0.001) {
        measurementHistory.add(currentWeight);
        
        if (measurementHistory.length > validationStabilitySize) {
          measurementHistory.removeAt(0);
        }
        
        if (measurementHistory.length >= validationStabilitySize) {
          double maxDiff = 0.0;
          for (int i = 1; i < measurementHistory.length; i++) {
            double diff = (measurementHistory[i] - measurementHistory[i-1]).abs();
            maxDiff = max(maxDiff, diff);
          }
          
          bool isStable = maxDiff < validationStabilityThreshold;
          
          if (isStable && !productAdded && !serverRequestInProgress) {
            double measuredWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
            measuredWeight = double.parse(measuredWeight.toStringAsFixed(3));
            
            if (currentGeneration != _weightValidationGeneration) {
              return;
            }
            
            print('Weight stabilized at: $measuredWeight kg');
            final actualWeightIncrease = double.parse((measuredWeight - initialWeight).toStringAsFixed(3));
            productWeightReal = actualWeightIncrease;
            
            // ✅ ENHANCED: Handle incorrect product removal OR weight correction
            if (_isIncorrectProductDialogShowing) {
              // Check if product was removed
              if (actualWeightIncrease <= 0.005) {
               //log.log('✅ Incorrect product removed', level: LogLevel.info);
                _cancelIncorrectProductTimer();
                _closeIncorrectProductDialog();
                lastCheckedWeight = currentWeight;
                _barcodeFocusNode.requestFocus();
                setState(() {
                  _isValidating = false;
                });
                return;
              }
              
              // ✅ NEW: Check if weight NOW matches expected weight
              if (hasLearnedWeight && meanWeight != null) {
                final weightDifference = (actualWeightIncrease - meanWeight).abs();
                final maxAllowedDifference = 0.01; // 10 grams tolerance
                
                if (weightDifference <= maxAllowedDifference) {
                  /*log.log(
                    '✅ Weight corrected! Initial mismatch resolved. '
                    'Expected: ${meanWeight.toStringAsFixed(4)}kg, '
                    'Got: ${actualWeightIncrease.toStringAsFixed(4)}kg, '
                    'Difference: ${weightDifference.toStringAsFixed(4)}kg',
                    level: LogLevel.info
                  );*/
                  
                  // ✅ Dismiss incorrect product dialog
                  _cancelIncorrectProductTimer();
                  _closeIncorrectProductDialog();
                  
                  // ✅ Add product
                  productAdded = true;
  
                  final actualCurrentWeight = _currentWeight ?? 0.0;
                  _handleProductAccepted(product);
                  // ✅ ADD THIS: Sync total weight with actual current weight
                  if (mounted) {
                    setState(() {
                      _totalWeight = actualCurrentWeight;
                      _expectedWeight = _totalWeight;
                    });
                  }

                  
                  timer.cancel();
                  _weightValidationTimer?.cancel();
                  _weightValidationTimer = null;
                  setState(() {
                    _isValidating = false;
                  });
                  
                  // Send to server in background
                  _sendWeightToServerInBackground(
                    barcode: product['barcode'],
                    measuredWeight: actualWeightIncrease,
                    productId: product['id'],
                    product: product,
                  );
                  
                  return;
                } else {
                  /*log.log(
                    '⚠️ Weight still mismatched: '
                    'Expected: ${meanWeight.toStringAsFixed(4)}kg, '
                    'Got: ${actualWeightIncrease.toStringAsFixed(4)}kg, '
                    'Difference: ${weightDifference.toStringAsFixed(4)}kg',
                    level: LogLevel.warning
                  );*/
                }
              }
              
              // Weight hasn't stabilized at correct value yet, keep waiting
              return;
            }
            
            // ✅ Validate weight increase
            if (actualWeightIncrease > 0.005) {
              
              // ========================================
              // ✅ LOCAL VALIDATION PATH WITH DEBOUNCING
              // ========================================
              if (hasLearnedWeight) {
                final weightDifference = (actualWeightIncrease - meanWeight!).abs();
                final maxAllowedDifference = 0.005; // 10 grams tolerance
                
                // Local consistency check
                if (weightDifference > maxAllowedDifference) {
                  /*log.log(
                    '⚠️ Weight mismatch detected: '
                    'Expected ~${meanWeight.toStringAsFixed(4)}kg, '
                    'Got ${actualWeightIncrease.toStringAsFixed(4)}kg, '
                    'Difference: ${weightDifference.toStringAsFixed(4)}kg',
                    level: LogLevel.warning
                  );*/
                  
                  // ✅ DEBOUNCE INCORRECT PRODUCT DETECTION
                  if (!_isIncorrectProductDialogShowing && 
                      (_incorrectProductTimer == null || !_incorrectProductTimer!.isActive)) {
                    
                    final capturedProduct = product;
                    final capturedActualWeight = actualWeightIncrease;
                    final capturedMeanWeight = meanWeight;
                    final capturedGeneration = currentGeneration;
                    
                    _incorrectProductTimer = Timer(_incorrectProductDelay, () {
                      if (capturedGeneration != _weightValidationGeneration) {
                        return;
                      }
                      
                      // Re-check if weight mismatch still exists
                      final currentActualWeight = _currentWeight ?? 0.0;
                      final currentIncrease = currentActualWeight - initialWeight;
                      final currentDifference = (currentIncrease - capturedMeanWeight).abs();
                      
                      if (currentDifference > maxAllowedDifference && 
                          !_isIncorrectProductDialogShowing &&
                          !productAdded) {
                        
                        /*log.log(
                          '❌ Weight mismatch confirmed after delay - showing dialog',
                          level: LogLevel.error
                        );*/
                        
                        _showIncorrectProductDialog(capturedProduct);
                      } else {
                        /*log.log(
                          '✅ Weight mismatch resolved - likely temporary fluctuation',
                          level: LogLevel.info
                        );*/
                      }
                    });
                  }
                  
                  return; // Don't proceed with validation
                }
                
                // ✅ Weight matches - cancel any pending incorrect product timer
                _cancelIncorrectProductTimer();
                
                // ✅ Local validation PASSED
                /*log.log(
                  '✅ Local weight validation passed: ${actualWeightIncrease.toStringAsFixed(4)}kg ≈ ${meanWeight.toStringAsFixed(4)}kg',
                  level: LogLevel.info
                );*/
                
                productAdded = true;

                final actualCurrentWeight = _currentWeight ?? 0.0;
                _handleProductAccepted(product);
                // ✅ ADD THIS: Sync total weight with actual current weight
                if (mounted) {
                  setState(() {
                    _totalWeight = actualCurrentWeight;
                    _expectedWeight = _totalWeight;
                  });
                }

                timer.cancel();
                _weightValidationTimer?.cancel();
                _weightValidationTimer = null;
                setState(() {
                  _isValidating = false;
                });
                
                _sendWeightToServerInBackground(
                  barcode: product['barcode'],
                  measuredWeight: actualWeightIncrease,
                  productId: product['id'],
                  product: product,
                );
                
                return;
              }
              
              // ========================================
              // ✅ SERVER VALIDATION PATH (LEARNING)
              // ========================================
              else {
                serverRequestInProgress = true;
                
               //log.log('📊 Sending weight to server for learning: ${actualWeightIncrease.toStringAsFixed(4)}kg', level: LogLevel.info);
                
                final serverResponse = await _sendWeightToServer(
                  barcode: product['barcode'],
                  measuredWeight: actualWeightIncrease,
                  productId: product['id']
                );
                
                if (currentGeneration != _weightValidationGeneration) {
                  return;
                }
                
                serverRequestInProgress = false;
                
                if (productAdded || _isDisposed || !mounted) {
                  timer.cancel();
                  _weightValidationTimer?.cancel();
                  _weightValidationTimer = null;
                  setState(() {
                    _isValidating = false;
                  });
                  return;
                }
                
                if (serverResponse != null && 
                    serverResponse['success'] == false && 
                    serverResponse['error'] == 'incorrect_product') {
                  
                 //log.log('❌ Server rejected: Weight inconsistency detected', level: LogLevel.warning);
                  
                  if (!_isIncorrectProductDialogShowing) {
                    _showIncorrectProductDialog(product);
                  }
                  //lastCheckedWeight = currentWeight;
                  return;
                }
                
                if (serverResponse != null && serverResponse['success'] == true) {
                  final totalRecordings = serverResponse['total_recordings'] ?? 0;
                  final newMeanWeight = serverResponse['mean_weight'];
                  final meanWeightUpdated = serverResponse['mean_weight_updated'] ?? false;
                  
                 //log.log('✅ Weight recorded: Slot w${serverResponse['slot_index']}, Count: $totalRecordings/11, Stage: ${serverResponse['learning_stage']}', level: LogLevel.info);
                  
                  if (meanWeightUpdated && newMeanWeight != null) {
                    product['mean_weight'] = newMeanWeight;
                    product['weight'] = newMeanWeight;
                    
                    await dbHelper.updateProductWeight(product['id'], newMeanWeight);
                    
                   //log.log('📝 Updated local product weight to ${newMeanWeight.toStringAsFixed(4)}kg ($totalRecordings recordings)', level: LogLevel.info);
                  }
                  
                  productAdded = true;
                  _handleProductAccepted(product);
                  
                  timer.cancel();
                  _weightValidationTimer?.cancel();
                  _weightValidationTimer = null;
                  setState(() {
                    _isValidating = false;
                  });
                  return;
                }
              }
            } else {
              _cancelIncorrectProductTimer();
            }
            lastCheckedWeight = currentWeight;
          }
        }
        
        
      }
      //lastCheckedWeight = currentWeight; // ✅ IMPORTANT: Update last checked weight
    } catch (e) {
      serverRequestInProgress = false;
      
      if (currentGeneration != _weightValidationGeneration) {
        return;
      }
      
     //log.log('Exception in weight validation: $e', level: LogLevel.error);
    }
  });
}
// Cancel incorrect product timer
void _cancelIncorrectProductTimer() {
  _incorrectProductTimer?.cancel();
  _incorrectProductTimer = null;
}

// ✅ NEW: Background weight recording (non-blocking)
void _sendWeightToServerInBackground({
  required String barcode,
  required double measuredWeight,
  required int productId,
  required Map<String, dynamic> product,
}) async {
  try {
   //log.log('📤 Sending weight to server in background for continuous learning...', level: LogLevel.info);
    
    final response = await widget.apiService.recordProductWeight(
      productId: productId,
      barcode: barcode,
      weight: measuredWeight,
    );
    
    if (response != null && response['success'] == true) {
      final totalRecordings = response['total_recordings'] ?? 0;
      final newMeanWeight = response['mean_weight'];
      final meanWeightUpdated = response['mean_weight_updated'] ?? false;
      final slotIndex = response['slot_index'];
      
     /*log.log(
        '✅ Background weight recorded: '
        'Slot w$slotIndex, '
        'Count: $totalRecordings/11, '
        'Mean: ${newMeanWeight?.toStringAsFixed(4) ?? 'calculating...'}, '
        'Stage: ${response['learning_stage']}',
        level: LogLevel.info
      );*/
      
      // Update local database if mean_weight was updated
      if (meanWeightUpdated && newMeanWeight != null) {
        await dbHelper.updateProductWeight(productId, newMeanWeight);
        
        // Update the product data in memory (if still exists)
        if (!_isDisposed && mounted) {
          // Find and update the product in the basket
          final productIndex = _products.indexWhere((p) => p['id'] == productId);
          if (productIndex != -1) {
            setState(() {
              _products[productIndex]['weight'] = newMeanWeight;
              _products[productIndex]['mean_weight'] = newMeanWeight;
            });
          }
        }
        
       /*log.log(
          '💾 Background update: mean_weight = ${newMeanWeight.toStringAsFixed(4)}kg',
          level: LogLevel.info
        );*/
      }
    } else if (response != null && response['success'] == false) {
      /*log.log(
        '⚠️ Background weight recording failed: ${response['error']}',
        level: LogLevel.warning
      );*/
    }
  } catch (e) {
   //log.log('⚠️ Error in background weight recording: $e', level: LogLevel.warning);
    // Don't show error to user - this is background operation
  }
}

Future<Map<String, dynamic>?> _sendWeightToServer({
  required String barcode,
  required double measuredWeight,
  required int productId
}) async {
  try {
    final response = await widget.apiService.recordProductWeight(
      productId: productId,
      barcode: barcode,
      weight: measuredWeight,
    );
    
    if (response != null) {
      // Check if it's an incorrect product error (weight inconsistency)
      if (response['success'] == false && response['error'] == 'incorrect_product') {
        final details = response['details'];
        final difference = details['difference'];
        final expectedWeight = details['expected_weight'];
        final newWeight = details['new_weight'];
        
        /*log.log(
          '❌ Weight inconsistency detected: '
          'Expected ~${expectedWeight.toStringAsFixed(4)}kg, '
          'Got ${newWeight.toStringAsFixed(4)}kg, '
          'Difference: ${difference.toStringAsFixed(4)}kg (max: 0.010kg)',
          level: LogLevel.warning
        );*/
        
        // Return error to trigger incorrect product dialog
        return {
          'success': false,
          'error': 'incorrect_product',
          'weight_inconsistency': true,
          'details': details
        };
      }
      
      // Success case
      if (response['success'] == true) {
        final totalRecordings = response['total_recordings'] ?? 0;
        final meanWeight = response['mean_weight'];
        final meanWeightUpdated = response['mean_weight_updated'] ?? false;
        final slotIndex = response['slot_index'];
        
        /*log.log(
          '✅ Weight recorded successfully: '
          'Slot w$slotIndex, '
          'Count: $totalRecordings/11, '
          'Mean: ${meanWeight?.toStringAsFixed(4) ?? 'calculating...'}, '
          'Stage: ${response['learning_stage']}',
          level: LogLevel.info
        );*/
        
        // Update local database if mean_weight was updated
        if (meanWeightUpdated && meanWeight != null) {
          await dbHelper.updateProductWeight(productId, meanWeight);
          
          // Update the product data in memory
          setState(() {
            if (_currentScannedProduct != null) {
              _currentScannedProduct!['weight'] = meanWeight;
              _currentScannedProduct!['mean_weight'] = meanWeight;
            }
          });
          
          /*log.log(
            '💾 Updated database: mean_weight = ${meanWeight.toStringAsFixed(4)}kg',
            level: LogLevel.info
          );*/
        }
        
        return response;
      }
    }
    
    /*log.log('Failed to record weight: ${response?['error'] ?? 'Unknown error'}', 
      level: LogLevel.error);*/
    return null;
    
  } catch (e) {
   //log.log('Error in _sendWeightToServer: $e', level: LogLevel.error);
    return null;
  }
}

void _handleProductAccepted(Map<String, dynamic> product) {
  _popupAnimationController.reverse().then((_) async{
    if (mounted && !_isDisposed) {
      setState(() {
        //_showProductPopup = false;
        //_currentScannedProduct = null;
        _isIncorrectProductDialogShowing = false;
      });
      if (_incorrectOverlay != null) {
        _incorrectOverlay?.remove();
        _incorrectOverlay = null;
        try {
          final response = await http
              .get(Uri.parse('http://localhost:8001/led/yellow/off'))
              .timeout(Duration(milliseconds: 500));

          if (response.statusCode == 200) {
            final data = json.decode(response.body);
            print('🔴 LED OFF: $data'); 
            if (mounted && !_isDisposed) {
              setState(() {
                _isYellowLedOn = false;
              });
            }                                       
          }
        } catch (e) {
          print('❌ Error turning OFF LED: $e');
        }

      }
    }
  });
  
  _addProduct(product);
  _currentProduct = product;
  _hideProductPopup();
  _barcodeFocusNode.requestFocus();
  stabilityHistorySize=1;
}
bool _isYellowLedOn = false;
void _showIncorrectProductDialog(Map<String, dynamic> product) async{
  _playAudio("incorrect_product_audio");
  InactivityService().reset();
  try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/led/yellow/on'))
            .timeout(Duration(milliseconds: 500));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          print('🔴 LED ON: $data'); 
          if (mounted && !_isDisposed) {
            setState(() {
              _isYellowLedOn = true;
            });
          }                                      
        }
      } catch (e) {
        print('❌ Error turning ON LED: $e');
      }
      if (!mounted || _isDisposed) return; // ✅ Safety check after async
      final Uint8List? snapshot = _latestFrame1; // Get current frame
      setState(() {
        _isIncorrectProductDialogShowing = true;
      });
   
  _incorrectOverlay?.remove();
  _incorrectOverlay = OverlayEntry(
    builder: (context) => _IncorrectProductPanel(
      product: product,
      cameraSnapshot: snapshot,
      onClose: () {
        if (_isDisposed || !mounted) return;
        _closeIncorrectProductDialog();

      },
    ),
  );
  Overlay.of(context).insert(_incorrectOverlay!);
}

void _closeIncorrectProductDialog() async{
  InactivityService().reset();
  if (_isDisposed || !mounted) return;
  setState(() {
    _isIncorrectProductDialogShowing = false;
    //_showProductPopup = false;
    //_currentScannedProduct = null;
  });
  if (_incorrectOverlay != null) {
    _incorrectOverlay?.remove();
    _incorrectOverlay = null;
    try {
          final response = await http
              .get(Uri.parse('http://localhost:8001/led/yellow/off'))
              .timeout(Duration(milliseconds: 500));

          if (response.statusCode == 200) {
            final data = json.decode(response.body);
            print('🔴 LED OFF: $data'); 
            if (mounted && !_isDisposed) {
              setState(() {
                _isYellowLedOn = false;
              });
            }                                       
          }
        } catch (e) {
          print('❌ Error turning OFF LED: $e');
        }
   //log.log('Closed incorrect product dialog', level: LogLevel.info);
  }
}
// Weight polling variables
List<double> _measurementHistory = [];
double? _lastStableWeight;
double? _lastReportedWeight; // 🔥 NEW: For immediate change detection
int _failureCount = 0;
int _consecutiveFailures = 0;
DateTime? _lastStateUpdate;
DateTime? _lastSuccessfulRequest;

bool _isWeightIncreasing = false; // 🔥 NEW: Track weight trend

bool _isRemovalDialogShowing = false;

// 🔥 OPTIMIZED CONSTANTS FOR FAST DETECTION
static const int _maxConsecutiveFailures = 5;
static const Duration _minStateUpdateInterval = Duration(milliseconds: 200); // 🔥 Reduced from 500ms


static const double _significantChangeThreshold = 0.01; // 🔥 NEW: 10g minimum change
//static const double _stabilityThreshold = 0.002; // 🔥 2g variance for stability


void _startWeightPolling() {
  if (!widget.isActive) {
    print('⚠️ InvoiceList is not active - NOT starting weight polling');
    return;
  }
  
  if (_isDisposed || !mounted) return;
  
  _stopWeightPolling();
  _stopWeightValidation();
  _cleanupWeightPolling();
  
  _weightPollingGeneration++;
  _weightValidationGeneration++;
  final currentGeneration = _weightPollingGeneration;
  
  setState(() {
    _isWeightPollingPaused = false;
  });
  
  final double stabilityThreshold = 0.002;
  
  print('🚀 Weight polling started (Generation: $currentGeneration)');
  
  // Recursive timer with dynamic interval
  void scheduleNextPoll() {
    // ✅ CHECK GENERATION IMMEDIATELY
    if (currentGeneration != _weightPollingGeneration) {
      print('⚠️ Generation mismatch, stopping poll');
      return;
    }
    if (_isDisposed || !mounted || _isWeightPollingPaused) {
      print('⚠️ Disposed/unmounted/paused, stopping poll');
      return;
    }
    
    _weightPollingTimer = Timer(_getPollingInterval(), () async {
      _ensureBarcodeFieldFocus();
      // ✅ CHECK GENERATION AT START OF CALLBACK
      if (currentGeneration != _weightPollingGeneration) {
        print('⚠️ Callback cancelled - generation changed');
        return;
      }
      if (_isDisposed || !mounted || _isWeightPollingPaused || _isNavigating) {  // ✅ ADD _isNavigating
        _weightPollingTimer = null;
        _cleanupWeightPolling();
        return;
      }

      try {
        final response = await http
          .get(Uri.parse('http://localhost:8001/weight'))
          .timeout(const Duration(milliseconds: 1000));
        
        // ✅ CHECK GENERATION AFTER ASYNC OPERATION
        if (currentGeneration != _weightPollingGeneration) {
          print('⚠️ Response discarded - generation changed');
          return;
        }
        if (_isDisposed || !mounted || _isWeightPollingPaused) return;
        
        if (response.statusCode == 200) {
          // ✅ SUCCESS - Reset failure counters
          _consecutiveFailures = 0;
          _lastSuccessfulRequest = DateTime.now();
          
          final data = json.decode(response.body);
          
          // ✅ CHECK GENERATION AFTER JSON DECODE
          if (currentGeneration != _weightPollingGeneration) return;
          
          double rawMeasuredWeight = 0.0;
          if (data['weight'] is double) {
            rawMeasuredWeight = (data['weight'] as double);
          } else if (data['weight'] is int) {
            rawMeasuredWeight = (data['weight'] as int).toDouble();
          }
        
          // Update measurement history
          _measurementHistory.add(rawMeasuredWeight);
          if (_measurementHistory.length > stabilityHistorySize) {
            _measurementHistory.removeAt(0);
          }
          
          // Calculate smoothed weight
          double smoothedWeight = _measurementHistory.reduce((a, b) => a + b) / 
                                  _measurementHistory.length;
          smoothedWeight = double.parse(smoothedWeight.toStringAsFixed(3));
          smoothedWeight = _applyZeroThreshold(smoothedWeight);
          
          // Check stability
          bool isStable = false;
          if (_measurementHistory.length >= stabilityHistorySize) {
            double maxDiff = 0.0;
            for (int i = 1; i < _measurementHistory.length; i++) {
              double diff = (_measurementHistory[i] - _measurementHistory[i-1]).abs();
              maxDiff = max(maxDiff, diff);
            }
            isStable = maxDiff < stabilityThreshold;
          }
         
          // Throttle setState calls
          bool shouldUpdate = _lastStableWeight == null || 
                             (_lastStateUpdate == null ||
                              DateTime.now().difference(_lastStateUpdate!) >= 
                              _minStateUpdateInterval);
          
          if (isStable && shouldUpdate) {
            _lastStableWeight = smoothedWeight;
            _lastStateUpdate = DateTime.now();
            

            // ✅ FINAL CHECK BEFORE setState
            if (currentGeneration != _weightPollingGeneration) {
              print('⚠️ setState cancelled - generation changed');
              return;
            }
            if (_isDisposed || !mounted || _isNavigating) {  // ✅ ADD _isNavigating
              print('⚠️ setState cancelled - widget disposed/unmounted/navigating');
              return;
            }
            if (mounted && !_isDisposed) {
              _currentWeight = smoothedWeight;
              _weightController.add(smoothedWeight); // ← Send to stream instead of setState!
            }
            
            // Print only significant changes
            if ((_currentWeight ?? 0.0) != (_lastStableWeight ?? 0.0)) {
              print('⚖️ Weight: $_currentWeight | Total: $_totalWeight');
            }
            
            // Handle weight conditions
            _handleWeightConditions();
          }
        } else {
          _handleHttpError(response.statusCode);
        }
      } on TimeoutException catch (e) {
        _handleError('Timeout: $e');
      } on SocketException catch (e) {
        _handleError('Network: $e');
      } catch (e) {
        _handleError('Error: $e');
      } finally {
        // ✅ CHECK GENERATION BEFORE SCHEDULING NEXT POLL
        if (currentGeneration == _weightPollingGeneration && 
            !_isDisposed && 
            mounted && 
            !_isWeightPollingPaused) {
          scheduleNextPoll();
        } else {
          print('⚠️ Polling stopped - generation: $currentGeneration vs $_weightPollingGeneration');
        }
      }
    });
  }
  scheduleNextPoll();
}
// ============================================================================
// 3️⃣ DYNAMIC POLLING INTERVAL (Backoff Strategy)
// ============================================================================

Duration _getPollingInterval() {
  if (_consecutiveFailures == 0) {
    return const Duration(milliseconds: 600); // Normal speed
  } else if (_consecutiveFailures < 3) {
    return const Duration(seconds: 1); // Slight slowdown
  } else if (_consecutiveFailures < 10) {
    return const Duration(seconds: 2); // Moderate slowdown
  } else if (_consecutiveFailures < 20) {
    return const Duration(seconds: 5); // Heavy slowdown
  } else {
    return const Duration(seconds: 10); // Max slowdown (still trying!)
  }
}
// ============================================================================
// 4️⃣ ERROR HANDLERS (DON'T STOP POLLING!)
// ============================================================================

void _handleHttpError(int statusCode) {
  _consecutiveFailures++;
  _failureCount++;
  
  // Log severe issues but DON'T stop polling
  if (_consecutiveFailures == _maxConsecutiveFailures) {
    print('⚠️ Persistent HTTP error ($statusCode), using fallback weight');
  } else if (_consecutiveFailures > _maxConsecutiveFailures && 
             _consecutiveFailures % 10 == 0) {
    print('🔴 Still failing: $statusCode (${_consecutiveFailures}x)');
  }
  
  if (_isDisposed || !mounted) return;
  
  // Fallback to last known weight
  setState(() {
    _currentWeight = _totalWeight;
  });
}

void _handleError(String error) {
  _consecutiveFailures++;
  _failureCount++;
  
  // Log periodically but NEVER stop polling
  if (_consecutiveFailures % 5 == 0) {
    print('⚠️ Connection issue (${_consecutiveFailures}x): $error');
    print('🔄 Polling interval: ${_getPollingInterval().inSeconds}s');
  }
  
  // Optional: Use last known weight as fallback
  if (_isDisposed || !mounted) return;
  if (_lastStableWeight != null && _consecutiveFailures > 3) {
    if (mounted) {
      setState(() {
        _currentWeight = _lastStableWeight;
      });
    }
  }
}

// ============================================================================
// 5️⃣ STOP & CLEANUP METHODS
// ============================================================================

void _stopWeightPolling() {
  _weightPollingTimer?.cancel();
  _weightPollingTimer = null;
  print('🛑 Weight polling stopped');
}


void _cleanupWeightPolling() {
  _cancelBagRemovalTimeoutTimer();
  _cancelBagRemovalTimer(); // ✅ ADD
  _cancelBagReturnTimer();  // ✅ ADD
  _measurementHistory.clear();
  _lastStableWeight = null;
  _failureCount = 0;
  _consecutiveFailures = 0;
  _lastStateUpdate = null;
  print('🧹 Weight polling cleaned up');
}
/// Apply zero threshold - treat small values as zero
double _applyZeroThreshold(double weight) {
  return weight.abs() <= _zeroThreshold ? 0.0 : weight;
}
void _startBagRemovalTimeoutTimer() {
  _cancelBagRemovalTimeoutTimer();
  
  print('⏱️ Starting bag removal timeout timer (${_bagRemovalTimeout.inMinutes} minutes)');
  
  _bagRemovalTimeoutTimer = Timer(_bagRemovalTimeout, () async {
    print('⏱️ Bag removal timeout triggered');
    
    // ✅ Check if still valid
    if (_isDisposed) {
      print('⚠️ Timeout callback cancelled - widget disposed');
      return;
    }
    
    if (!_isBagRemovalDialogShowing) {
      print('⚠️ Timeout callback cancelled - dialog already dismissed');
      return;
    }
    
    print('⏱️ Bag removal timeout reached - preparing to navigate home');
    
    // ✅ Set navigation flag FIRST
    _isNavigating = true;
    
    // ✅ Stop all weight polling immediately
    _stopWeightPolling();
    _stopWeightValidation();
    _cleanupWeightPolling();
    
    // ✅ Increment generations
    _weightPollingGeneration++;
    _weightValidationGeneration++;
    
    // ✅ Cancel all timers
    _cancelBagRemovalTimer();
    _cancelBagReturnTimer();
    _cancelUnscannedTimer();
    
    // ✅ Update flag BEFORE closing dialog
    _isBagRemovalDialogShowing = false;
    
    // ✅ Close dialog safely
    _safePopDialog();
    _dialogContext = null;
    
    // ✅ Clear products (must do BEFORE checking mounted for setState)
    _products.clear();
    _totalWeight = 0.0;
    _currentWeight = 0.0;
    _measurementHistory.clear();
    
    // ✅ Wait for dialog to close
    await Future.delayed(const Duration(milliseconds: 200));
    
    // ✅ Check if still valid after delay
    if (_isDisposed) {
      print('⚠️ Navigation cancelled - widget disposed after delay');
      return;
    }
    
    // ✅ Navigate to home
    await _navigateToHomeAfterTimeout();
  });
}

Future<void> _navigateToHomeAfterTimeout() async {
  print('🏠 Navigating to home after bag removal timeout');
  
  try {
    // Reset LEDs (don't wait too long)
    try {
      await http
        .get(Uri.parse('http://localhost:8001/led/red/off'))
        .timeout(const Duration(milliseconds: 500));
      print('✅ LEDs reset');
    } catch (e) {
      print('⚠️ Error with LEDs (continuing anyway): $e');
    }
    
    // Reset inactivity timer
    InactivityService().reset();
    
    // ✅ Check one more time before navigation
    if (_isDisposed) {
      print('⚠️ Cannot navigate - widget disposed');
      return;
    }
    
    // Navigate back
    print('🔄 Calling onNavigateBack callback');
    widget.onNavigateBack();
    
    print('✅ Successfully navigated to home');
  } catch (e) {
    print('❌ Error navigating to home: $e');
    _isNavigating = false;
  }
}

void _cancelBagRemovalTimeoutTimer() {
  if (_bagRemovalTimeoutTimer != null) {
    _bagRemovalTimeoutTimer!.cancel();
    _bagRemovalTimeoutTimer = null;
    print('⏱️ Bag removal timeout timer cancelled');
  }
}


// ============================================================================
// 6️⃣ WEIGHT CONDITION HANDLERS
// ============================================================================
// Add these class variables
Timer? _unscannedProductTimer;
DateTime? _lastWeightIncreaseTime;
// Bag removal detection
Timer? _bagRemovalTimer;
Timer? _bagReturnTimer;
bool _isBagRemovalDialogShowing = false;
final Duration _bagRemovalDetectionDelay = const Duration(seconds: 2);
final Duration _bagReturnDetectionDelay = const Duration(seconds: 1);
int _negativeWeightStableCount = 0; // NEW - count stable readings
int _positiveWeightStableCount = 0; // NEW - count stable readings

static const Duration _unscannedDetectionDelay = Duration(milliseconds: 1500);

void _handleWeightConditions() {
  if (_isDisposed || !mounted) return;
  
  final rawWeight = _currentWeight ?? 0.0;
  final currentWeight = _applyZeroThreshold(rawWeight);
  final bagWeight = widget.taringWeight.abs();
  
  print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  print('rawWeight = $rawWeight kg');
  print('currentWeight = $currentWeight kg');
  print('totalWeight = $_totalWeight kg');
  print('bagWeight = $bagWeight kg');
  print('taringWeight = ${widget.taringWeight} kg');
  
  // ========================================
  // IMPORTANT: Understanding tared weights
  // ========================================
  // - widget.taringWeight = stored bag weight (e.g., 0.045 kg)
  // - When bag is ON: rawWeight ≈ 0 (tared)
  // - When bag is REMOVED: rawWeight ≈ -bagWeight (negative!)
  // - Expected weight WITH bag: _totalWeight (products only, bag already tared)
  // - Expected weight WITHOUT bag: _totalWeight - bagWeight
  
  final expectedWeightWithBag = _totalWeight; // Bag is tared (invisible to scale)
  final expectedWeightWithoutBag = _totalWeight - bagWeight; // Bag removed = negative offset
 /* print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  print('expectedWithBag (tared) = $expectedWeightWithBag kg');
  print('expectedWithoutBag = $expectedWeightWithoutBag kg');*/
  
  // ========================================
  // 1. BAG REMOVAL DETECTION
  // ========================================
  // Bag removed = rawWeight drops by ~bagWeight (becomes negative)
  // Check: rawWeight ≈ -bagWeight (when _totalWeight = 0)
  // Or: rawWeight ≈ _totalWeight - bagWeight (when products exist)
  
  final bagRemovedWeight = expectedWeightWithoutBag;
  final weightMatchesBagRemoved = (rawWeight - bagRemovedWeight).abs() <= _weightTolerance;
  final bagWeightMatchCount = _isWeightUnique(bagWeight);
  final bagWeightMatchesProduct = bagWeightMatchCount > 0;
  /*print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  print('bagRemovedWeight = $bagRemovedWeight kg');
  print('weightMatchesBagRemoved = $weightMatchesBagRemoved');
  print('bagWeightMatchCount = $bagWeightMatchCount');*/
  
  // ✅ CONDITION: Weight matches "bag removed" state AND bag weight doesn't match any product
  if (weightMatchesBagRemoved &&
      !bagWeightMatchesProduct &&
      bagWeight > _weightTolerance && // Bag weight must be significant
      !_anyDialogShowing()) {
    InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
    if (_bagRemovalTimer == null || !_bagRemovalTimer!.isActive) {
      print('⚠️ Potential BAG removal detected (waiting for stability...)');
      
      _bagRemovalTimer = Timer(_bagRemovalDetectionDelay, () {
        final correctedWeight = _currentWeight ?? 0.0;
        final correctedExpectedWithoutBag = _totalWeight - bagWeight;
        final stillRemoved = (correctedWeight - correctedExpectedWithoutBag).abs() <= _weightTolerance;
        final stillNoMatch = _isWeightUnique(bagWeight) == 0;
        
        if (stillRemoved && stillNoMatch && !_anyDialogShowing()) {
          print('❌ BAG REMOVAL CONFIRMED - Showing dialog');
          _showBagRemovalDialog();
          _startBagRemovalTimeoutTimer();

          
          if (mounted) {
            setState(() {
              _isBagRemovalDialogShowing = true;
            });
          }
        }
      });
    }
    return; // Stop further checks
  } else {
    _cancelBagRemovalTimer();
  }
  
  // ========================================
  // 2. BAG RETURN DETECTION
  // ========================================
  if (_isBagRemovalDialogShowing) {
    InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
    // Bag returned = rawWeight returns to ~_totalWeight (back to tared state)
    final bagReturned = (rawWeight - expectedWeightWithBag).abs() <= _weightTolerance;
    
    print('Checking bag return: bagReturned = $bagReturned');
    
    if (bagReturned) {
      if (_bagReturnTimer == null || !_bagReturnTimer!.isActive) {
        print('✅ Potential BAG return detected (waiting for stability...)');
        
        _bagReturnTimer = Timer(_bagReturnDetectionDelay, () {
          final correctedWeight = _currentWeight ?? 0.0;
          final stillReturned = (correctedWeight - _totalWeight).abs() <= _weightTolerance;
          
          if (stillReturned && _isBagRemovalDialogShowing) {
            print('✅ BAG RETURN CONFIRMED - Dismissing dialog');
            _dismissBagRemovalDialog();
          }
        });
      }
      return; // Stop further checks
    } else {
      _cancelBagReturnTimer();
    }
  }
  
  // ========================================
  // 3. Unscanned product removed
  // ========================================
  if (_isUnscannedProductDialogShowing && 
      (currentWeight - _expectedWeight).abs() <= _weightTolerance) {
    InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    }    
    _cancelUnscannedTimer();
    _dismissUnscannedProductDialog();
    return;
  }

  // ========================================
  // 4. Unscanned product detected
  // ========================================
  // Product added WITHOUT scanning: rawWeight > _totalWeight
  if (!_anyDialogShowing() && 
      rawWeight > _totalWeight + _weightTolerance) { // Bag is already tared
    
    if (_unscannedProductTimer == null || !_unscannedProductTimer!.isActive) {
      _lastWeightIncreaseTime = DateTime.now();
      _unscannedProductTimer = Timer(_unscannedDetectionDelay, () {
        final correctedWeight = _currentWeight ?? 0.0;
        final stillIncreased = correctedWeight > _totalWeight + _weightTolerance;
        if (stillIncreased && !_anyDialogShowing()) {
           InactivityService().reset();
          if (adIsShowing) {
            closeAdOverlay();
            Future.delayed(const Duration(milliseconds: 80));
          } 
          _showUnscannedProductDialog();
        }
      });
    }
  } else {
    _cancelUnscannedTimer();
  }

  // ========================================
  // 5. Incorrect product removed
  // ========================================
  if (_isIncorrectProductDialogShowing && 
      (currentWeight - _totalWeight).abs() <= _weightTolerance) {
     InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
    _cancelUnscannedTimer();
    _dismissIncorrectProductDialog();
    return;
  }
   
  // ========================================
  // 6. Product removal detection
  // ========================================
  // Product removed: rawWeight < _totalWeight (but NOT bag removed)
  if (!_anyDialogShowing() &&
      _totalWeight > _weightTolerance &&
      rawWeight < (_totalWeight - _weightTolerance) &&
      !weightMatchesBagRemoved) { // ✅ Exclude bag removal case
     InactivityService().reset();
      if (adIsShowing) {
        closeAdOverlay();
        Future.delayed(const Duration(milliseconds: 80));
      } 
    _cancelUnscannedTimer();
    _handleProductRemoval();
    return;
  }

  // ========================================
  // 7. Product returned
  // ========================================
  if (_isProductRemovalDialogShowing && 
      rawWeight >= (_totalWeight - _weightTolerance)) {
     InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
    _dismissProductRemovalDialog();
    return;
  }
}
// Cancel bag removal timer
void _cancelBagRemovalTimer() {
  _bagRemovalTimer?.cancel();
  _bagRemovalTimer = null;
}

// Cancel bag return timer
void _cancelBagReturnTimer() {
  _bagReturnTimer?.cancel();
  _bagReturnTimer = null;
}

// Add this helper method
void _cancelUnscannedTimer() {
  _unscannedProductTimer?.cancel();
  _unscannedProductTimer = null;
  _lastWeightIncreaseTime = null;
}
void _showUnscannedProductDialog() async {
  _playAudio("unscanned_product_audio");
   InactivityService().reset();
    if (adIsShowing) {
      closeAdOverlay();
      Future.delayed(const Duration(milliseconds: 80));
    } 
  if (!mounted) return;
  try {
    final response = await http
        .get(Uri.parse('http://localhost:8001/led/yellow/on'))
        .timeout(Duration(milliseconds: 500));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print('🔴 LED ON: $data');  
      if (mounted && !_isDisposed) {
            setState(() {
              _isYellowLedOn = true;
            }); 
      }                                     
    }
  } catch (e) {
    print('❌ Error turning ON LED: $e');
  }
  
  if (!mounted || _isDisposed) return; // ✅ Safety check
  final Uint8List? snapshot = _latestFrame1; // Get current frame
  
  setState(() {
    _isUnscannedProductDialogShowing = true;
    _expectedWeight = _totalWeight;
  });

  print('⚠️ Unscanned product detected');

  _unscannedOverlay?.remove();
  _unscannedOverlay = OverlayEntry(
    builder: (context) => _UnscannedProductPanel(
      cameraSnapshot: snapshot,
      onClose: () {
        _dismissUnscannedProductDialog();
      },
    ),
  );
  
  if (mounted) {
    Overlay.of(context).insert(_unscannedOverlay!);
  }
}
void _handleProductRemoval() {
  if (!mounted) return;
  
  _weightBeforeRemoval = _totalWeight;
  
  print('⚠️ Product removal detected');
  
  _dialogDebounceTimer?.cancel();
  _dialogDebounceTimer = Timer(const Duration(milliseconds: 500), () {
    if (_isDisposed || !mounted) return;
    
    if (mounted) {
      setState(() {
        _isProductRemovalDialogShowing = true;
        _isIncorrectProductInBasket = false;
        _productsPendingRemoval.clear();
      });
    }
    
    _showSimplifiedRemovalDialog();
  });
   _barcodeFocusNode.requestFocus();
}

void _dismissUnscannedProductDialog() async{
  if (!mounted) return;
  
  print('✅ Unscanned product removed');
  
  _unscannedOverlay?.remove();
  _unscannedOverlay = null;
  
  if (mounted) {
     try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/led/yellow/off'))
            .timeout(Duration(milliseconds: 500));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          print('🔴 LED ON: $data');   
          if (mounted && !_isDisposed) {
            setState(() {
              _isYellowLedOn = false;
            });   
          }                                 
        }
      } catch (e) {
        print('❌ Error turning ON LED: $e');
      }
    setState(() {
      _isUnscannedProductDialogShowing = false;
      _expectedWeight < _totalWeight;
    });
  }
}

void _dismissIncorrectProductDialog() async{
  if (!mounted) return;
  
  print('✅ Incorrect product removed');
  
  _incorrectOverlay?.remove();
  _incorrectOverlay = null;
  
  if (mounted) {
    try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/led/yellow/off'))
            .timeout(Duration(milliseconds: 500));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          print('🔴 LED OFF: $data'); 
          if (mounted && !_isDisposed) {
            setState(() {
              _isYellowLedOn = false;
            });
          }                                       
        }
      } catch (e) {
        print('❌ Error turning OFF LED: $e');
      }
    setState(() {
      _isIncorrectProductDialogShowing = false;
    });
  }
}

void _dismissProductRemovalDialog() {
  if (!mounted) return;
  
  print('✅ Product removal resolved');
  
  if (Navigator.canPop(context)) {
    Navigator.pop(context);
  }
  
  if (mounted) {
    setState(() {
      _isProductRemovalDialogShowing = false;
      _isRemovalDialogShowing = false;
      _productsPendingRemoval.clear();
      _weightBeforeRemoval = _totalWeight;
    });
  }
}

// ============================================================================
// 9️⃣ HELPER METHODS
// ============================================================================

bool _anyDialogShowing() {
  return _isNegativeWeightDialogShowing ||
         _showpluweighting ||
         _isUnscannedProductDialogShowing ||
         _isIncorrectProductDialogShowing ||
         _isProductRemovalDialogShowing ||
         _isRemovalDialogShowing ||
         _isBagRemovalDialogShowing || // ✅ ADD THIS
         _showProductPopup;
}

String getConnectionStatus() {
  if (_consecutiveFailures == 0) {
    return '🟢 Connected';
  } else if (_consecutiveFailures < 5) {
    return '🟡 Reconnecting...';
  } else if (_consecutiveFailures < 20) {
    return '🟠 Connection Issues';
  } else {
    return '🔴 Severe Connection Problems';
  }
}  
 void _showBagRemovalDialog() {
  // ✅ Safety checks
  if (_isDisposed || !mounted || _isNavigating) {
    print('⚠️ Cannot show bag removal dialog - disposed/unmounted/navigating');
    return;
  }
  
  if (_isBagRemovalDialogShowing) {
    print('⚠️ Bag removal dialog already showing');
    return;
  }
  
  print('📢 Showing bag removal dialog');
  
  _playAudio('bag_removed_message_audio');
  
  final bagWeight = widget.taringWeight.abs();
  
  // ✅ Set flag BEFORE showing dialog
  _isBagRemovalDialogShowing = true;
  
  // ✅ Start timeout timer
  _startBagRemovalTimeoutTimer();
  
  // ✅ Store the navigator before showing dialog
  final NavigatorState? navigator = Navigator.of(context, rootNavigator: true);
  
  if (navigator == null) {
    print('❌ Navigator is null, cannot show dialog');
    _isBagRemovalDialogShowing = false;
    _cancelBagRemovalTimeoutTimer();
    return;
  }
  
  navigator.push(
    DialogRoute(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.5),
      builder: (BuildContext dialogContext) {
        // ✅ Store dialog context for later dismissal
        _dialogContext = dialogContext;
        
        return PopScope(
          canPop: false, // ✅ Prevent back button (replaces WillPopScope)
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: Container(
              width: MediaQuery.of(dialogContext).size.width * 0.4,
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
                    child: const Icon(
                      Icons.shopping_bag_outlined,
                      color: Colors.white,
                      size: 60,
                    ),
                  ),
                  
                  const SizedBox(height: 30),
                  
                  // Title
                  Text(
                    AppLocalizations.of(dialogContext)?.translate('bag_removed') ?? 
                    'Bag Removed',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 25),
                  
                  // Message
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
                    child: Text(
                      AppLocalizations.of(dialogContext)?.translate('bag_removed_message') ?? 
                      'Please return the bag (${bagWeight.toStringAsFixed(3)} kg) to the cart.',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        );
      },
    ),
  ).then((_) {
    // ✅ Dialog closed callback
    print('📢 Bag removal dialog closed');
    _dialogContext = null;
    if (!_isDisposed) {
      _isBagRemovalDialogShowing = false;
      _cancelBagRemovalTimeoutTimer();
    }
  });
  
  // ✅ Update state
  if (mounted && !_isDisposed) {
    setState(() {});
  }
}
// Dismiss bag removal dialog
void _dismissBagRemovalDialog() {
  print('🔄 Dismissing bag removal dialog');
  
  // ✅ Cancel timeout timer first
  _cancelBagRemovalTimeoutTimer();
  
  // ✅ Cancel related timers
  _cancelBagRemovalTimer();
  _cancelBagReturnTimer();
  
  // ✅ Check if dialog is actually showing
  if (!_isBagRemovalDialogShowing) {
    print('⚠️ Bag removal dialog not showing, nothing to dismiss');
    return;
  }
  
  // ✅ Update flag BEFORE closing dialog
  _isBagRemovalDialogShowing = false;
  
  // ✅ Close dialog safely using stored context or root navigator
  _safePopDialog();
  
  // ✅ Clear dialog context
  _dialogContext = null;
  
  // ✅ Update state
  if (mounted && !_isDisposed) {
    setState(() {});
  }
  
  print('✅ Bag removal dialog dismissed');
}

void _safePopDialog() {
  try {
    // Method 1: Use stored dialog context
    if (_dialogContext != null) {
      final navigator = Navigator.of(_dialogContext!, rootNavigator: true);
      if (navigator.canPop()) {
        navigator.pop();
        print('✅ Dialog popped using stored context');
        return;
      }
    }
    
    // Method 2: Use widget context with root navigator
    if (mounted) {
      final navigator = Navigator.of(context, rootNavigator: true);
      if (navigator.canPop()) {
        navigator.pop();
        print('✅ Dialog popped using root navigator');
        return;
      }
    }
    
    print('⚠️ No dialog to pop');
  } catch (e) {
    print('⚠️ Error popping dialog: $e');
  }
}
  bool _isAllPLU(List<Map<String, dynamic>> combination) {
    return combination.every((product) => product['isPlu'] == true);
  }

  bool notpartial =false;
  
  void _showSimplifiedRemovalDialog() {
  if (_isDisposed || !mounted || _isRemovalDialogShowing) {
   //log.log(AppLocalizations.of(context)?.translate('removal_dialog_already_showing') ?? 'Removal dialog already showing or widget disposed', level: LogLevel.info);
    return;
  }

  setState(() {
     _isRemovalDialogShowing = true;
    _isProcessingRemoval = false; // **RESET processing flag**
    _currentBarcodeContext = BarcodeContext.removalDialog; // ✅ ADD THIS
  });

  //log.log(AppLocalizations.of(context)?.translate('showing_removal_dialog') ?? 'Showing removal dialog', level: LogLevel.info);
  final TextEditingController barcodeController = TextEditingController();
  Timer? weightMonitorTimer; // ✅ Simple timer instead of HTTP operation
  Timer? weightStabilizationTimer;
  bool _showKeyboard = false;
  //CancelableOperation? stabilizationOperation;
  
  _productsPendingRemoval.clear();
  _productsPendingRemovalOriginally.clear();

  double weightDifference = double.parse((_weightBeforeRemoval - (_currentWeight ?? 0.0)).abs().toStringAsFixed(3));
  //log.log(AppLocalizations.of(context)?.translate('weight_difference_detected') ?? 'Weight difference detected: $weightDifference kg', level: LogLevel.debug);

  // Generate combinations of products (up to 4 products)
  List<List<Map<String, dynamic>>> generateCombinations(List<Map<String, dynamic>> products, double targetWeight) {
    List<List<Map<String, dynamic>>> validCombinations = [];
    Map<String, dynamic>? originalProduct;
    Set<String> seenCombinations = {}; // Track unique combinations
    // Helper to create a unique key for a combination
    String _getCombinationKey(List<Map<String, dynamic>> combination) {
      List<String> keys = combination
          .map((p) => '${p['barcode'] ?? p['name']}-${p['removeQuantity'] ?? 1}')
          .toList()
        ..sort(); // Sort to ensure consistent order
      return keys.join('|');
    }
    // Helper function to check if products can be combined
    bool canCombineProducts(List<Map<String, dynamic>> combination) {
      Map<String, int> usedQuantities = {};
      
      for (var product in combination) {
        String key = product['barcode'] ?? product['name'];
        int qty = product['removeQuantity'] ?? 1;
        usedQuantities[key] = (usedQuantities[key] ?? 0) + qty;
        
        // Check if we're exceeding the available quantity
        try {
          originalProduct = _products.firstWhere(
            (p) => (p['barcode'] ?? p['name']) == key,
          );
        } catch (e) {
          originalProduct = null;
        }
        if (originalProduct == null) return false;
        
        int maxQty = originalProduct?['quantity']?.toInt() ?? 1;
        if (usedQuantities[key]! > maxQty) return false;
      }
      
      return true;
    }

    // Helper function to check if all products in combination are PLU
    bool areAllProductsPLU(List<Map<String, dynamic>> combination) {
      return combination.every((product) => product['isPlu'] == true);
    }

    // Try combinations of 2 products
    for (int i = 0; i < products.length; i++) {
      for (int j = i + 1; j < products.length; j++) {
        var combination = [products[i], products[j]];
        if (canCombineProducts(combination) && areAllProductsPLU(combination)) {
          String comboKey = _getCombinationKey(combination);
          if (!seenCombinations.contains(comboKey)) {
            seenCombinations.add(comboKey);
            double combinedWeight = products[i]['effectiveWeight'] + products[j]['effectiveWeight'];
            if (combinedWeight <= targetWeight + 0.01) {
              validCombinations.add(combination);
            }
          }
        }
      }
    }
    
    // Try combinations of 3 products
    for (int i = 0; i < products.length; i++) {
      for (int j = i + 1; j < products.length; j++) {
        for (int k = j + 1; k < products.length; k++) {
          var combination = [products[i], products[j], products[k]];
          if (canCombineProducts(combination) && areAllProductsPLU(combination)) {
            String comboKey = _getCombinationKey(combination);
            if (!seenCombinations.contains(comboKey)) {
              seenCombinations.add(comboKey);
              double combinedWeight = products[i]['effectiveWeight'] + 
                                    products[j]['effectiveWeight'] + 
                                    products[k]['effectiveWeight'];
              if (combinedWeight <= targetWeight + 0.01) {
                validCombinations.add(combination);
              }
            }
          }
        }
      }
    }
    
    // Try combinations of 4 products
    for (int i = 0; i < products.length; i++) {
      for (int j = i + 1; j < products.length; j++) {
        for (int k = j + 1; k < products.length; k++) {
          for (int l = k + 1; l < products.length; l++) {
            var combination = [products[i], products[j], products[k], products[l]];
            if (canCombineProducts(combination) && areAllProductsPLU(combination)) {
              String comboKey = _getCombinationKey(combination);
              if (!seenCombinations.contains(comboKey)) {
                seenCombinations.add(comboKey);
                double combinedWeight = products[i]['effectiveWeight'] + 
                                      products[j]['effectiveWeight'] + 
                                      products[k]['effectiveWeight'] +
                                      products[l]['effectiveWeight'];
                if (combinedWeight <= targetWeight + 0.01) {
                  validCombinations.add(combination);
                }
              }
            }
          }
        }
      }
    }
    
    return validCombinations;
  }

  List<Map<String, dynamic>> availableProducts = [];
  
  void processCombinationSelection(Map<String, dynamic> selectedItem, StateSetter setDialogState) {
    if (selectedItem['isCombination'] == true) {
      // Add all products in the combination
      List<Map<String, dynamic>> combinationProducts = selectedItem['combinationProducts'] ?? [];
      for (var product in combinationProducts) {
        _productsPendingRemoval.add(product);
      }
     //log.log(AppLocalizations.of(context)?.translate('added_combination') ?? 'Added combination: ${selectedItem['name']}', level: LogLevel.debug);
      // Check if all products in the combination are PLU
      if (_isAllPLU(combinationProducts)) {
        setDialogState(() {
          availableProducts.clear(); // Clear available products
          _candidates.clear(); // Clear candidates if all are PLU
        });
      } else {
        setDialogState(() {
          availableProducts.clear(); // Clear available products only
        });
      }
    } else {
      // Add single product
      _productsPendingRemoval.add(selectedItem);
     //log.log(AppLocalizations.of(context)?.translate('added_single_product') ?? 'Added single product: ${selectedItem['name'] ?? 'Unknown'}', level: LogLevel.debug);
      // Check if the added product is PLU
      if (selectedItem['isPlu'] == true) {
        setDialogState(() {
          availableProducts.clear(); // Clear available products
          _candidates.clear(); // Clear candidates for PLU product
        });
      } else {
        setDialogState(() {
          availableProducts.clear(); // Clear available products only
        });
      }
    }
  }

  // Enhanced function to find all possible combinations
  List<Map<String, dynamic>> findProductCombinations(double targetWeight) {
    if (_productsPendingRemoval.isNotEmpty) {
      return [];
    }

    List<Map<String, dynamic>> allCandidates = [];
    
   //log.log(AppLocalizations.of(context)?.translate('finding_products_weight_difference') ?? 'Finding products for weight difference: $targetWeight', level: LogLevel.debug);

    // First check for unique matches (both PLU and non-PLU)
    for (var product in _products) {
      final bool isPLU = product['isPlu'] ?? false;
      final double productWeight = product['weight']?.toDouble() ?? 0.0;
      final int quantity = product['quantity']?.toInt() ?? 1;
      
      if (productWeight <= 0) continue;

      if (isPLU) {
        double totalWeight = productWeight;
        totalWeight = double.parse(totalWeight.toStringAsFixed(3));
        targetWeight = double.parse(targetWeight.toStringAsFixed(3));
        if((totalWeight - targetWeight).abs() > 0.003) notpartial = true;
        if ((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight) == 1) {
          _productsPendingRemoval.add({
            ...product,
            'effectiveWeight': totalWeight,
            'removeQuantity': 1,
            'maxRemovable': 1,
          });
          return [];
        }
      } else {
        for (int i = 1; i <= quantity; i++) {
          double totalWeight = productWeight * i;
          totalWeight = double.parse(totalWeight.toStringAsFixed(3));
          targetWeight = double.parse(targetWeight.toStringAsFixed(3));

          if ((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight) == 1) {
            _productsPendingRemoval.add({
              ...product,
              'effectiveWeight': totalWeight,
              'removeQuantity': i,
              'maxRemovable': quantity,
            });
            return [];
          } else if((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight) > 1) {
            _productsPendingRemovalOriginally.add({
              ...product,
              'effectiveWeight': totalWeight,
              'removeQuantity': i,
              'maxRemovable': quantity,
            });
          }
        }
      }
    }

    // If no unique match found, add only PLU products with similar weights to candidates
    for (var product in _products) {
      final bool isPLU = product['isPlu'] ?? false;
      final double productWeight = product['weight']?.toDouble() ?? 0.0;
      
      if (productWeight <= 0) continue;

      // Only add PLU products to candidates
      if (isPLU && (productWeight - targetWeight).abs() <= 0.005) {
        allCandidates.add({
          ...product,
          'effectiveWeight': productWeight,
          'removeQuantity': 1,
          'maxRemovable': 1,
        });
      }
    }

    // If no exact non-PLU match and no PLU candidates, prepare for combinations
    if (allCandidates.isEmpty && targetWeight > 0.05) {
      // Add all products for combinations
      for (var product in _products) {
        final bool isPLU = product['isPlu'] ?? false;
        final double productWeight = product['weight']?.toDouble() ?? 0.0;
        final int quantity = product['quantity']?.toInt() ?? 1;
        
        if (productWeight <= 0) continue;

        if (isPLU) {
          if (productWeight <= targetWeight + 0.01) {
            availableProducts.add({
              ...product,
              'effectiveWeight': productWeight,
              'removeQuantity': 1,
              'maxRemovable': 1,
            });
          }
        } else {
          for (int i = 1; i <= quantity; i++) {
            double totalWeight = productWeight * i;
            if (totalWeight <= targetWeight + 0.01) {
              availableProducts.add({
                ...product,
                'effectiveWeight': totalWeight,
                'removeQuantity': i,
                'maxRemovable': quantity,
                'forCombinationOnly': true,
              });
            }
          }
        }
      }

      // Generate combinations
      List<List<Map<String, dynamic>>> combinations = generateCombinations(availableProducts, targetWeight);
      
      // Create a list for combinations with their weights before adding to allCandidates
      List<Map<String, dynamic>> tempCombinations = [];
      
      for (var combination in combinations) {
        double totalWeight = combination.fold(0.0, (sum, item) => sum + item['effectiveWeight']);
        if ((totalWeight - targetWeight).abs() <= 0.01) {
          String combinationName = combination.map((p) => "${p['name']} (${p['removeQuantity']})").join(" + ");
          tempCombinations.add({
            'name': combinationName,
            'isCombination': true,
            'combinationProducts': combination,
            'weight': totalWeight,
            'removeQuantity': 1,
            'tax': combination.any((p) => p['tax'] == 1) ? 1 : 0,
          });
        }
      }

      // Sort combinations by total weight (closest to target weight first)
      tempCombinations.sort((a, b) {
        double diffA = (a['weight'] - targetWeight).abs();
        double diffB = (b['weight'] - targetWeight).abs();
        return diffA.compareTo(diffB);
      });

      if (tempCombinations.length == 1 && _isWeightUnique(_totalWeight) > 1) {
        Map<String, dynamic> singleCombination = tempCombinations.first;
        List<Map<String, dynamic>> combinationProducts = 
            singleCombination['combinationProducts'] as List<Map<String, dynamic>>;
        
        for (var product in combinationProducts) {
          _productsPendingRemoval.add(product);
        }
       //log.log('Automatically added single combination: ${singleCombination['name']}');
        return []; // Return empty list since products are already added to pending
      }
      // Add sorted combinations to allCandidates
      allCandidates.addAll(tempCombinations);
    }

    return allCandidates;
  }

  // Initialize candidates
  setState(() {
    _candidates = findProductCombinations(weightDifference);
  });
  
 //log.log('Found ${_candidates.length} candidates (including combinations)');
  
  barcodeController.clear();
  //_playAudio('please_remove_whole_item_audio');
  //_playAudio('we_have_detect_item_audio');
  
  
  showDialog(
  context: context,
  barrierDismissible: false,
  builder: (dialogContext) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dialogBarcodeFocusNode.canRequestFocus) {
        _dialogBarcodeFocusNode.requestFocus();
      }
    });
    bool audio_did =true;
    return WillPopScope(
      onWillPop: () async => false,
      child: StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          //Timer? weightMonitorTimer;
           // NEW: Stabilization timer
          double lastCheckedWeight = _currentWeight ?? 0.0;
          double lastStableWeight = _currentWeight ?? 0.0;
          int stableReadings = 0;
          const int requiredStableReadings = 3; // Must be stable for 3 readings (1.5 seconds)

          // Cancel previous timer if exists
          weightMonitorTimer?.cancel();
          // ignore: dead_code
          weightStabilizationTimer?.cancel();
          
          // ✅ Monitor weight changes every 500ms
          
          weightMonitorTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
            if (_isDisposed || !mounted || !_isRemovalDialogShowing) {
              timer.cancel();
              // ignore: dead_code
              weightStabilizationTimer?.cancel();
              return;
            }
           
            final currentWeight = _currentWeight ?? 0.0;
            final double updatedWeightDifference = (_weightBeforeRemoval - currentWeight).abs();

            // Check if weight has changed significantly (> 5g)
            if ((currentWeight - lastCheckedWeight).abs() > 0.005) {
              lastCheckedWeight = currentWeight;
              stableReadings = 0; // Reset stability counter
              
             //log.log('Weight changing: $currentWeight, difference: $updatedWeightDifference');

              // ✅ Auto-close if product returned
              if (updatedWeightDifference <= 0.01) {
                if (_isDisposed || !mounted || !_isRemovalDialogShowing) return;
                
                setState(() {
                  _isProductRemovalDialogShowing = false;
                  _isRemovalDialogShowing = false;
                  audio_did=true;
                });
                
                timer.cancel();
                // ignore: dead_code
                weightStabilizationTimer?.cancel();
                
                if (Navigator.canPop(dialogContext)) {
                  Navigator.pop(dialogContext);
                 //log.log('Dismissed removal dialog - products returned');
                }
                return;
              }

              // ✅ **CLEAR detection if weight is still changing**
              if (_productsPendingRemoval.isNotEmpty) {
               //log.log('Weight still changing - clearing previous detection');
                
                setDialogState(() {
                  _productsPendingRemoval.clear();
                  _productsPendingRemovalOriginally.clear();
                  availableProducts.clear();
                  _candidates.clear();
                });
              }

              // ✅ Cancel previous stabilization timer
              // ignore: dead_code
              weightStabilizationTimer?.cancel();
              
              // ✅ Start new stabilization timer
              lastStableWeight = currentWeight;
              audio_did=true;
              
            } else {
              // Weight hasn't changed significantly
              stableReadings++;
              
              // ✅ **ONLY DETECT AFTER WEIGHT IS STABLE**
              if (stableReadings >= requiredStableReadings && updatedWeightDifference > 0.01) {
                // Weight has been stable for required duration
                if (_candidates.isEmpty) {
                 //log.log('Weight stabilized at: $currentWeight, difference: $updatedWeightDifference - Running detection');
                  
                  setDialogState(() {
                    _candidates = findProductCombinations(updatedWeightDifference);
                    if(audio_did)
                    {
                      if(_productsPendingRemoval.isNotEmpty)
                      {
                        if(!fromCondidateOrScan)
                         _playAudio('we_have_detect_item_audio');

                      }else
                      { 
                        //_playAudio('addProduct_audio');
                        _playAudio('item_not_detected_audio');
                      }
                      audio_did=false;
                    } 
                   //log.log('Found ${_candidates.length} candidates after stabilization');
                  });
                  
                  stableReadings = 0; // Reset counter after detection
                }
              }
            }
           
          });
          /*if(_productsPendingRemoval.length==0)
            _playAudio('please_remove_whole_item_audio');*/

           return Stack(
            children: [
                // Background overlay
                Container(
                  color: Colors.black.withOpacity(0.6),
                ),
                
                // Main dialog
                Center(
                  child: Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: MediaQuery.of(context).size.width * 0.9,
                      height: MediaQuery.of(context).size.height * 0.9,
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
                              color: Colors.red.shade600,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(16),
                                topRight: Radius.circular(16),
                              ),
                            ),
                            child: Stack(
                              children: [
                                Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('product_removed') ?? 'Product Removed',
                                    style: const TextStyle(
                                      fontSize: 50,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.2,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                // Close button
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: GestureDetector(
                                    onTap: () {
                                     InactivityService().reset();
                                      setState(() {
                                        _isProductRemovalDialogShowing = false;
                                        _productsPendingRemoval.clear();
                                        _isWeightPollingPaused = false;
                                        _candidates.clear();
                                      });
                                      //stabilizationOperation?.cancel();
                                      Navigator.pop(dialogContext);
                                      //_startWeightPolling();
                                      _barcodeFocusNode.requestFocus();
                                    },
                                    child: Container(
                                      width: 50,
                                      height: 50,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.3),
                                        borderRadius: BorderRadius.circular(25),
                                      ),
                                      child: const Icon(
                                        Icons.close,
                                        color: Colors.white,
                                        size: 35,
                                      ),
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
                          
                          // Info message
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            margin: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.blue.shade200, width: 2),
                            ),
                            child: Text(
                              AppLocalizations.of(context)?.translate('please_remove_whole_item') ?? 'Please remove the whole item one by one',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w600,
                                color: Colors.blue.shade900,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          
                          // Main content area
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Left: Pending Removal List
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
                                          Text(
                                            AppLocalizations.of(context)?.translate('detected_removed_products') ?? 'Detected Removed Products',
                                            style: const TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 15),
                                          Expanded(
                                            child: _productsPendingRemoval.isEmpty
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
                                                          AppLocalizations.of(context)?.translate('no_products_selected_removal') ?? 'No products selected for removal.',
                                                          style: TextStyle(
                                                            fontSize: 25,
                                                            color: Colors.grey.shade600,
                                                            fontWeight: FontWeight.normal,
                                                          ),
                                                          textAlign: TextAlign.center,
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    key: ValueKey(_productsPendingRemoval.length),
                                                    shrinkWrap: true,
                                                    itemCount: _productsPendingRemoval.length,
                                                    itemBuilder: (context, index) {
                                                      final product = _productsPendingRemoval[index];
                                                      final price = product['price']?.toDouble() ?? 0.0;
                                                      final finalPrice = product['finalPrice']?.toDouble() ?? price;
                                                      final tax = product['tax'] ?? 0;
                                                      final isPLU = product['isPlu'];
                                                      final image = product['image'];
                                                      final isPerEach=product['isPerEach'];
                                                      final finalPricePlu = product['finalPricePlu'];
                                                      final isWeightBased = product['isPerEach'];
                                                      final quantityplu = product['quantityplu'];
                                                      final removeQuantity = product['removeQuantity']?.toInt() ?? 1;
                                                      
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
                                                              // Image
                                                              image != null && image.toString().isNotEmpty
                                                                  ? Container(
                                                                      width: 80,
                                                                      height: 80,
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
                                                                      width: 80,
                                                                      height: 80,
                                                                      decoration: BoxDecoration(
                                                                        color: Colors.grey.shade200,
                                                                        borderRadius: BorderRadius.circular(10),
                                                                        border: Border.all(color: Colors.grey.shade300),
                                                                      ),
                                                                      child: Center(
                                                                        child: Text(
                                                                          product['name']?.substring(0, 1) ?? '?',
                                                                          style: const TextStyle(
                                                                            fontSize: 32,
                                                                            color: Colors.black54,
                                                                            fontWeight: FontWeight.bold,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                              const SizedBox(width: 20),
                                                              // Product details
                                                              Expanded(
                                                                child: Column(
                                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                                  children: [
                                                                    Text(
                                                                      product['name'] ?? (AppLocalizations.of(context)?.translate('unknown_product') ?? 'Unknown Product'),
                                                                      style: const TextStyle(
                                                                        fontSize: 24,
                                                                        color: Colors.black87,
                                                                        fontWeight: FontWeight.bold,
                                                                      ),
                                                                      maxLines: 2,
                                                                      overflow: TextOverflow.ellipsis,
                                                                    ),
                                                                    const SizedBox(height: 8),
                                                                    if (price != double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPLU, isPerEach)))
                                                                      Text(
                                                                        '\$${price.toStringAsFixed(2)}',
                                                                        style: TextStyle(
                                                                          decoration: TextDecoration.lineThrough,
                                                                          fontSize: 20,
                                                                          color:Colors.red,
                                                                        ),
                                                                      ),
                                                                    Row(
                                                                      children: [
                                                                        Text(
                                                                          isPLU
                                                                            ? (!isWeightBased
                                                                                ? (mainglobals.weightUnitCode == 2 
                                                                                    ? '\$${finalPricePlu.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ?? 'per lbs'}'
                                                                                    : '\$${finalPricePlu.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ?? 'per kg'}')
                                                                                : '\$${finalPricePlu.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ?? 'each'}')
                                                                            : '\$${finalPrice.toStringAsFixed(2)}',
                                                                          style: const TextStyle(
                                                                            fontSize: 22,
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
                                                                                fontSize: 18,
                                                                                color: Colors.red.shade600,
                                                                                fontWeight: FontWeight.bold,
                                                                              ),
                                                                            ),
                                                                          ),
                                                                      ],
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                              // Quantity and total
                                                              Column(
                                                                crossAxisAlignment: CrossAxisAlignment.end,
                                                                mainAxisAlignment: MainAxisAlignment.center,
                                                                children: [
                                                                  Text(
                                                                    isPLU
                                                                      ? (!isWeightBased
                                                                          ? ''
                                                                          : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $quantityplu')
                                                                          : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $removeQuantity',
                                                                    style: const TextStyle(
                                                                      fontSize: 20,
                                                                      color: Colors.black87,
                                                                      fontWeight: FontWeight.w600,
                                                                    ),
                                                                  ),
                                                                  const SizedBox(height: 8),
                                                                  Text(
                                                                    isPLU
                                                                      ? (!isWeightBased
                                                                          ? '\$${(finalPrice).toStringAsFixed(2)}'
                                                                          : '\$${(finalPrice).toStringAsFixed(2)}')
                                                                      : '\$${(removeQuantity * finalPrice).toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      fontSize: 26,
                                                                      color: Colors.green.shade700,
                                                                      fontWeight: FontWeight.bold,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ],
                                                          ),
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
                                  
                                  // Right: Candidates and Barcode Input
                                  Expanded(
                                    flex: 3,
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
                                            AppLocalizations.of(context)?.translate('select_products_or_scan') ?? 'Select Products or Scan Barcode',
                                            style: const TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 20),
                                          
                                          // Barcode Input
                                          Container(
                                            width: double.infinity,
                                            height: 90,
                                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                                            decoration: BoxDecoration(
                                              border: Border.all(color: Colors.blue.shade300, width: 3),
                                              borderRadius: BorderRadius.circular(12),
                                              color: Colors.white,
                                            ),
                                            child: Center(
                                              child: TextField(
                                                controller: barcodeController,
                                                focusNode: _dialogBarcodeFocusNode,
                                                showCursor: false,
                                                enableInteractiveSelection: false,
                                                style: const TextStyle(
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.black87,
                                                  letterSpacing: 2.0,
                                                ),
                                                textAlign: TextAlign.center,
                                                decoration: InputDecoration(
                                                  border: InputBorder.none,
                                                  focusedBorder: InputBorder.none,
                                                  enabledBorder: InputBorder.none,
                                                  hintText: AppLocalizations.of(context)?.translate('enter_barcode') ?? 'Scan or enter barcode',
                                                  hintStyle: TextStyle(
                                                    color: Colors.grey.shade400,
                                                    fontSize: 24,
                                                    fontWeight: FontWeight.normal,
                                                  ),
                                                ),
                                                keyboardType: TextInputType.none,
                                                onChanged: (value) {
                                                  handleBarcodeInput(value, setDialogState);
                                                  InactivityService().reset();
                                                },
                                                onSubmitted: (barcode) {
                                                 //log.log('TextField submitted barcode: $barcode');
                                                  if (barcode.isNotEmpty) {
                                                    setState(() {
                                                      _isWeightPollingPaused = true;
                                                    });
                                                    _processBarcodeForRemoval(barcode, setDialogState, _dialogBarcodeFocusNode);
                                                    barcodeController.clear();
                                                    setState(() {
                                                      _isWeightPollingPaused = false;
                                                    });
                                                    _dialogBarcodeFocusNode.requestFocus();
                                                  }
                                                },
                                              ),
                                            ),
                                          ),
                                          
                                          // Keyboard toggle button
                                          Align(
                                            alignment: Alignment.centerRight,
                                            child: TextButton.icon(
                                              onPressed: () {
                                                InactivityService().reset();
                                                setDialogState(() {
                                                  _showKeyboard = !_showKeyboard;
                                                });
                                                _dialogBarcodeFocusNode.requestFocus();
                                              },
                                              icon: Icon(
                                                _showKeyboard ? Icons.keyboard_hide : Icons.keyboard,
                                                color: Colors.blue.shade700,
                                                size: 28,
                                              ),
                                              label: Text(
                                                _showKeyboard ? (AppLocalizations.of(context)?.translate('hide_keyboard') ?? 'Hide Keyboard') : (AppLocalizations.of(context)?.translate('show_keyboard') ?? 'Show Keyboard'),
                                                style: TextStyle(
                                                  color: Colors.blue.shade700,
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                          
                                          if (_showKeyboard) ...[
                                            const SizedBox(height: 15),
                                            Container(
                                              height: 250,
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: Colors.grey.shade300, width: 2),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.all(10),
                                                child: CustomNumericKeyboard(
                                                  controller: barcodeController,
                                                  onKeyPress: (String value) {
                                                    handleBarcodeInput(barcodeController.text + value, setDialogState);
                                                  },
                                                ),
                                              ),
                                            ),
                                          ],
                                          
                                          const SizedBox(height: 15),
                                          
                                          // Candidates List
                                          Expanded(
                                            child: _candidates.isEmpty
                                                ? Center(
                                                    child: Column(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Icon(
                                                          Icons.search_off,
                                                          size: 80,
                                                          color: Colors.grey.shade400,
                                                        ),
                                                        const SizedBox(height: 20),
                                                        _productsPendingRemoval.isNotEmpty
                                                          ? Text(' ')
                                                          : Text(' '),
                                                        Text(
                                                          // Priority 1: Products already detected - no message
                                                          _productsPendingRemoval.isNotEmpty
                                                              ? ''
                                                              // Priority 2: Weight returned to normal - no message  
                                                              : ((_weightBeforeRemoval - (_currentWeight ?? 0.0)).abs() <= 0.01)
                                                                  ? ''
                                                                  // Priority 3: Candidates available - no message (user should select)
                                                                  : _candidates.isNotEmpty
                                                                      ? ''
                                                                      // Priority 4: Ambiguous matches exist
                                                                      : _productsPendingRemovalOriginally.isNotEmpty
                                                                          ? (AppLocalizations.of(context)?.translate('multiple_matches_scan_item') ?? 
                                                                              'Multiple items match this weight. Please scan the item barcode to identify it.')
                                                                          // Priority 5: Weight changed but couldn't detect (partial removal)
                                                                          : notpartial
                                                                              ? (AppLocalizations.of(context)?.translate('item_not_detected_remove_whole') ?? 
                                                                                  'Item not detected. Please remove the whole item one by one, or scan the item barcode.')
                                                                              // Priority 6: Still processing/detecting
                                                                              : (AppLocalizations.of(context)?.translate('waiting_for_detection') ?? 
                                                                                  'Detecting removed items...'),
                                                          style: TextStyle(
                                                            fontSize: 24,
                                                            color: (_productsPendingRemoval.isEmpty && 
                                                                    _productsPendingRemovalOriginally.isEmpty && 
                                                                    notpartial)
                                                                ? Colors.orange.shade700
                                                                : Colors.grey.shade600,
                                                            fontWeight: FontWeight.w500,
                                                          ),
                                                          textAlign: TextAlign.center,
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    shrinkWrap: true,
                                                    itemCount: _candidates.length,
                                                    itemBuilder: (context, index) {
                                                      final candidate = _candidates[index];
                                                      
                                                      final price = candidate['price']?.toDouble() ?? 0.0;
                                                      final finalPrice = candidate['finalPrice']?.toDouble() ?? price;
                                                      final finalPricePlu = candidate['finalPricePlu']?.toDouble();
                                                      final tax = candidate['tax'] ?? 0;
                                                      final image = candidate['image'];
                                                      final removeQuantity = candidate['removeQuantity']?.toInt() ?? 1;
                                                      final isCombination = candidate['isCombination'] ?? false;
                                                      final isPLU = candidate['isPlu'] ?? false;
                                                      final quantityplu = candidate['quantityplu'];
                                                      final isWeightBased = candidate['isPerEach'];

                                                      return Card(
                                                        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                                        color: isCombination 
                                                            ? Colors.blue.shade50
                                                            : Colors.white,
                                                        shape: RoundedRectangleBorder(
                                                          borderRadius: BorderRadius.circular(10.0),
                                                          side: BorderSide(
                                                            color: isCombination 
                                                                ? Colors.blue.shade300
                                                                : Colors.grey.shade300,
                                                            width: 2,
                                                          ),
                                                        ),
                                                        elevation: 2.0,
                                                        child: ListTile(
                                                          contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                                                          leading: isCombination
                                                              ? Container(
                                                                  width: 70,
                                                                  height: 70,
                                                                  decoration: BoxDecoration(
                                                                    color: Colors.blue.shade100,
                                                                    borderRadius: BorderRadius.circular(10),
                                                                    border: Border.all(color: Colors.blue.shade300),
                                                                  ),
                                                                  child: Icon(
                                                                    Icons.group_work,
                                                                    color: Colors.blue.shade700,
                                                                    size: 35,
                                                                  ),
                                                                )
                                                              : (image != null && image.toString().isNotEmpty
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
                                                                          candidate['name']?.substring(0, 1) ?? '?',
                                                                          style: const TextStyle(
                                                                            fontSize: 28,
                                                                            color: Colors.black54,
                                                                            fontWeight: FontWeight.bold,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    )),
                                                          title: Text(
                                                            candidate['name'] ?? (AppLocalizations.of(context)?.translate('unknown_product') ?? 'Unknown Product'),
                                                            style: TextStyle(
                                                              fontWeight: isCombination 
                                                                  ? FontWeight.bold
                                                                  : FontWeight.w600,
                                                              color: Colors.black87,
                                                              fontSize: 22,
                                                            ),
                                                            maxLines: 2,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                          subtitle: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              const SizedBox(height: 6),
                                                              if (isCombination)
                                                                Text(
                                                                  AppLocalizations.of(context)?.translate('product_combination') ?? 'Product Combination',
                                                                  style: TextStyle(
                                                                    fontSize: 18,
                                                                    fontStyle: FontStyle.italic,
                                                                    color: Colors.blue.shade700,
                                                                    fontWeight: FontWeight.w600,
                                                                  ),
                                                                )
                                                              else ...[
                                                                Text(
                                                                  isPLU
                                                                      ? (!isWeightBased ? (AppLocalizations.of(context)?.translate('weight_based_plu') ?? 'Weight-based PLU') : (AppLocalizations.of(context)?.translate('quantity_based_plu') ?? 'Quantity-based PLU'))
                                                                      : (AppLocalizations.of(context)?.translate('regular_product') ?? 'Regular Product'),
                                                                  style: TextStyle(
                                                                    fontSize: 16,
                                                                    color: Colors.grey.shade600,
                                                                  ),
                                                                ),
                                                                const SizedBox(height: 4),
                                                                if (price != double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPLU, isWeightBased)))
                                                                  Text(
                                                                    '\$${price.toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      decoration: TextDecoration.lineThrough,
                                                                      fontSize: 18,
                                                                      color: Colors.red,
                                                                    ),
                                                                  ),
                                                                Row(
                                                                  children: [
                                                                    Text(
                                                                      isPLU
                                                                        ? (!isWeightBased
                                                                            ? (mainglobals.weightUnitCode == 2 
                                                                                ? '\$${finalPricePlu?.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ?? 'per lbs'}'
                                                                                : '\$${finalPricePlu?.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ?? 'per kg'}')
                                                                            : '\$${finalPricePlu?.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ?? 'each'}')
                                                                        : '\$${finalPrice.toStringAsFixed(2)}',
                                                                      style: const TextStyle(
                                                                                                                                        fontSize: 20,
                                                                        color: Colors.black87,
                                                                        fontWeight: FontWeight.bold,
                                                                      ),
                                                                    ),
                                                                    if (tax == 1)
                                                                      Padding(
                                                                        padding: const EdgeInsets.only(left: 6.0),
                                                                        child: Text(
                                                                          '(A)',
                                                                          style: TextStyle(
                                                                            fontSize: 16,
                                                                            color: Colors.red.shade600,
                                                                            fontWeight: FontWeight.bold,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                  ],
                                                                ),
                                                              ],
                                                            ],
                                                          ),
                                                          trailing: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              if (!isCombination)
                                                                Padding(
                                                                  padding: const EdgeInsets.only(right: 15.0),
                                                                  child: Text(
                                                                    isPLU
                                                                        ? (!isWeightBased ? '' : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $quantityplu')
                                                                        : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $removeQuantity',
                                                                    style: const TextStyle(
                                                                      fontSize: 20,
                                                                      fontWeight: FontWeight.bold,
                                                                      color: Colors.black87,
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (!isCombination || 
                                                                  (isCombination && 
                                                                  (candidate['combinationProducts'] as List<Map<String, dynamic>>)
                                                                  .every((product) => product['isPlu'] == true)))
                                                                Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    color: Colors.green.shade600,
                                                                    borderRadius: BorderRadius.circular(10),
                                                                  ),
                                                                  child: IconButton(
                                                                    padding: EdgeInsets.zero,
                                                                    icon: const Icon(
                                                                      Icons.add_shopping_cart,
                                                                      color: Colors.white,
                                                                      size: 28,
                                                                    ),
                                                                    onPressed: () {
                                                                      InactivityService().reset();
                                                                      fromCondidateOrScan=true;
                                                                      processCombinationSelection(candidate, setDialogState);
                                                                    },
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    },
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
                          
                          // Action Buttons
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                              // Remove button
                              SizedBox(
                                height: 70,
                                child: ElevatedButton(
                                  onPressed: (_productsPendingRemoval.isNotEmpty && !_isProcessingRemoval)
                                      ? () async {
                                          InactivityService().reset();
                                          
                                          // **Update dialog state to show processing**
                                          setDialogState(() {
                                            _isProcessingRemoval = true;
                                          });
                                          
                                          setState(() {
                                            _isWeightPollingPaused = true;
                                          });
                                          
                                          //stabilizationOperation?.cancel();
                                          
                                          try {
                                           //log.log('Starting product removal...', level: LogLevel.info);
                                            
                                            // **Save the list before removal**
                                            _productsPendingRemovalLast = _productsPendingRemoval
                                                .map((map) => Map<String, dynamic>.from(map))
                                                .toList();
                                            
                                            // **AWAIT the removal operation**
                                            await _removeScannedProducts();
                                            _playAudio('product_removed_audio');
                                           //log.log('Products removed successfully', level: LogLevel.info);
                                            
                                            // **Update weight baseline to current weight**
                                            setState(() {
                                              _weightBeforeRemoval = _currentWeight ?? 0.0;
                                              _candidates.clear();
                                              _productsPendingRemoval.clear();
                                              _productsPendingRemovalOriginally.clear();
                                              notpartial = false;
                                              _isRemovalDialogShowing = false;
                                              _isProductRemovalDialogShowing = false;
                                            });
                                            
                                            // **Close the dialog**
                                            if (Navigator.canPop(dialogContext)) {
                                              
                                              Navigator.pop(dialogContext);
                                            }
                                            
                                            // **Add delay before resuming weight polling**
                                            //await Future.delayed(const Duration(milliseconds: 500));
                                            
                                            setState(() {
                                              _isWeightPollingPaused = false;
                                            });
                                            //_startWeightPolling();
                                            _barcodeFocusNode.requestFocus();
                                            
                                          } catch (e) {
                                           //log.log('Error during removal: $e', level: LogLevel.error);
                                            
                                            // **Reset processing state on error**
                                            if (mounted && !_isDisposed) {
                                              setDialogState(() {
                                                _isProcessingRemoval = false;
                                              });
                                              
                                              setState(() {
                                                _isWeightPollingPaused = false;
                                              });
                                            }
                                            
                                            // **Optionally show error message**
                                             _showMessage(
                                            AppLocalizations.of(context)?.translate('removal_failed') ?? 
                                                  'Failed to remove products. Please try again.', isError: false,
                                            );
                                            
                                          } finally {
                                            // **Ensure processing flag is reset**
                                            if (mounted && !_isDisposed) {
                                              setDialogState(() {
                                                _isProcessingRemoval = false;
                                              });
                                            }
                                          }
                                        }
                                      : null,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _productsPendingRemoval.isNotEmpty && !_isProcessingRemoval
                                        ? Colors.red.shade600 
                                        : Colors.grey.shade400,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 15),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    elevation: _productsPendingRemoval.isNotEmpty && !_isProcessingRemoval ? 5 : 0,
                                  ),
                                  child: _isProcessingRemoval
                                      ? const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 3,
                                          ),
                                        )
                                      : Text(
                                          AppLocalizations.of(context)?.translate('remove') ?? 'Remove',
                                          style: const TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                          ),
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
                ),
              ],
            );
          },
        ),
      );
    },
 ).whenComplete(() {

  weightMonitorTimer?.cancel();
  // ignore: dead_code
  weightStabilizationTimer?.cancel();
  barcodeController.dispose();
  _dialogBarcodeFocusNode.dispose();
  fromCondidateOrScan=false;
  setState(() {
    // ❌ REMOVE: _isWeightPollingPaused = false; // Don't unpause since we never paused
    _isProductRemovalDialogShowing = false;
    _isRemovalDialogShowing = false;
    _productsPendingRemoval.clear();
    _isProcessingRemoval = false;
    _candidates.clear();
    notpartial = false;
    _currentBarcodeContext = BarcodeContext.productScanning; // ✅ ADD THIS
  });
  _focusBarcodeField();
});

}

// Add this function near the top of your _showSimplifiedRemovalDialog method:
void handleBarcodeInput(String value, StateSetter setDialogState) {
  // Check if the input matches any product barcode
  if (value.isNotEmpty) {
    for (var product in _products) {
      String productBarcode = product['barcode']?.toString() ?? '';
      if (productBarcode == value) {
        setState(() {
          _isWeightPollingPaused = true;
        });
        
        _processBarcodeForRemoval(value, setDialogState, _dialogBarcodeFocusNode);
        _barcodeController.clear();
        setState(() {
          _isWeightPollingPaused = false;
        });
        break;
      }
    }
  }
}

  // Process a barcode for product removal
  void _processBarcodeForRemoval(String barcode, Function(void Function()) setDialogState, FocusNode dialogFocusNode) async {
   
   //log.log(AppLocalizations.of(context)?.translate('processing_barcode') ?? 'Processing barcode: $barcode', level: LogLevel.debug);
    if (_isDisposed || !mounted || barcode.isEmpty) {
     //log.log(AppLocalizations.of(context)?.translate('invalid_state_debug') ?? 'Invalid state: disposed=$_isDisposed, mounted=$mounted, barcode=$barcode', level: LogLevel.warning);
      return;
    }

    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
    bool isManagerBarcode = cleanedBarcode.startsWith('999');
    if (isManagerBarcode) {
   //log.log(AppLocalizations.of(context)?.translate('manager_barcode_detected') ?? 'Manager barcode detected: $cleanedBarcode', level: LogLevel.info);
    _showManagerOverrideDialog();
    return;
  }
    // Replace the "Invalid Barcode" dialog
  if (cleanedBarcode.isEmpty) {
    setState(() => _isScanning = false);
    if (_isDialogShowing) {
      debugPrint('Dialog already showing, ignoring new scan');
      return;
    }

    _isDialogShowing = true;
    await showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (BuildContext context) {
          Future.delayed(Duration(seconds: 3), () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              InactivityService().reset();
              _focusBarcodeField();
            }
          });

          return Dialog(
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Icon
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.2),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.red.withOpacity(0.4),
                        width: 2,
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_2,
                          color: Colors.red.shade300,
                          size: 60,
                        ),
                        Positioned(
                          right: -5,
                          bottom: -5,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.red.shade500,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withOpacity(0.3),
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              Icons.close,
                              color: Colors.white,
                              size: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Title
                  Text(
                    AppLocalizations.of(context)?.translate('invalid_barcode') ?? 
                    'Invalid Barcode',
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
                        // Invalid numeric data visual
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.red.withOpacity(0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.numbers,
                                color: Colors.red.shade300,
                                size: 26,
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '!@#\$%',
                                      style: TextStyle(
                                        color: Colors.red.shade200,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'monospace',
                                        decoration: TextDecoration.lineThrough,
                                        decorationColor: Colors.red.shade300,
                                        decorationThickness: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.block,
                                color: Colors.red.shade300,
                                size: 22,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Message text
                        Text(
                          AppLocalizations.of(context)?.translate('barcode_no_valid_numeric_data') ?? 
                          'The scanned barcode contains no valid numeric data.',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 20),

                        // Expected format hint
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.green.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.green.withOpacity(0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                color: Colors.green.shade300,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context)?.translate('expected_format') ?? 
                                'Expected:',
                                style: TextStyle(
                                  color: Colors.green.shade200,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.green.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '0123456789',
                                  style: TextStyle(
                                    color: Colors.green.shade300,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'monospace',
                                    letterSpacing: 1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 25),

                  // Retry hint
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.blue.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.refresh,
                          color: Colors.blue.shade300,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            AppLocalizations.of(context)?.translate('try_scanning_again') ?? 
                            'Please try scanning the barcode again',
                            style: TextStyle(
                              color: Colors.blue.shade200,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  /*const SizedBox(height: 25),

                  // Auto-close indicator
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white.withOpacity(0.7),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          AppLocalizations.of(context)?.translate('auto_closing') ?? 
                          'Auto closing in 3 seconds...',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),*/
                ],
              ),
            ),
          );
          _isDialogShowing = false;
        },
      );
    return;
  }

    try {
     //log.log(AppLocalizations.of(context)?.translate('querying_database_barcode') ?? 'Querying database for barcode: $cleanedBarcode', level: LogLevel.debug);
      final product = await dbHelper.getProductByBarcode(cleanedBarcode);

      if (_isDisposed || !mounted) {
       //log.log(AppLocalizations.of(context)?.translate('aborted_disposed_unmounted') ?? 'Aborted: disposed or unmounted', level: LogLevel.warning);
        return;
      }

      if (product != null) {
        final index = _products.indexWhere((p) => p['barcode'] == cleanedBarcode);
        if (index != -1) {
          _candidates.clear();
          final double productWeight = product['weight']?.toDouble() ?? 0.0;
          final currentQuantity = _products[index]['quantity']?.toInt() ?? 1;

          final double updatedWeightDifference = (_weightBeforeRemoval - (_currentWeight ?? 0.0)).abs();

          setDialogState(() {
            final pendingIndex = _productsPendingRemoval.indexWhere((p) => p['barcode'] == cleanedBarcode);
            if (pendingIndex != -1) {
              //_productsPendingRemoval[pendingIndex]['removeQuantity'] =
              //    (_productsPendingRemoval[pendingIndex]['removeQuantity'] ?? 1) + 1;
              if (_productsPendingRemoval[pendingIndex]['removeQuantity'] > currentQuantity) {
                _productsPendingRemoval[pendingIndex]['removeQuantity'] = currentQuantity;
              }
            } else {
              Map<String, dynamic> productToRemove = Map<String, dynamic>.from(_products[index]);
              productToRemove['removeQuantity'] = 1;
              _productsPendingRemoval.add(productToRemove);
              fromCondidateOrScan=true;
            }
            _productsPendingRemoval = List.from(_productsPendingRemoval);
          });

          try {
      
            final response = await http.get(Uri.parse('http://localhost:8001/weight')).timeout(
              Duration(seconds: 10),
              onTimeout: () {
                throw TimeoutException('Backend not responding');
              },
            );
            if (_isDisposed || !mounted) return;
            if (response.statusCode == 200) {
              final data = json.decode(response.body);
              final stabilizedWeight = double.parse(data['weight']?.toStringAsFixed(3) ?? '0.0');
              setState(() {
                _currentWeight = stabilizedWeight;
              });

              final newWeightDifference = (_weightBeforeRemoval - stabilizedWeight).abs();
             //log.log(AppLocalizations.of(context)?.translate('updated_weight_difference') ?? 'Updated weight difference: $newWeightDifference', level: LogLevel.debug);

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_isDisposed && dialogFocusNode != null) {
                  dialogFocusNode.requestFocus();
                }
              });
            }
          } catch (e) {
           //log.log(AppLocalizations.of(context)?.translate('error_fetching_weight') ?? 'Error fetching weight: $e', level: LogLevel.error);
          }
        } else {
          if (_isDialogShowing) {
              debugPrint('Dialog already showing, ignoring new scan');
              return;
            }

          _isDialogShowing = true;
         //log.log(AppLocalizations.of(context)?.translate('barcode_not_in_cart') ?? 'Barcode $cleanedBarcode not in cart', level: LogLevel.warning);
          await showDialog(
              context: context,
              barrierDismissible: false,
              barrierColor: Colors.black.withOpacity(0.5),
              builder: (BuildContext context) {
                // Auto-close after 3 seconds
                Future.delayed(Duration(seconds: 3), () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                });

                return Dialog(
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
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Icon
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.2),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.red.withOpacity(0.4),
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.search_off,
                            color: Colors.red.shade300,
                            size: 60,
                          ),
                        ),

                        const SizedBox(height: 30),

                        // Title
                        Text(
                          AppLocalizations.of(context)?.translate('product_not_found') ?? 
                          'Product Not Found',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 25),

                        // Message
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
                              // Database icon
                              Icon(
                                Icons.storage_outlined,
                                color: Colors.white.withOpacity(0.5),
                                size: 40,
                              ),
                              const SizedBox(height: 15),
                              
                              // Message text
                              Text(
                                AppLocalizations.of(context)?.translate('barcode_not_in_database_message')
                                    ?.replaceAll('{barcode}', cleanedBarcode) ??
                                    "Barcode $cleanedBarcode not in database",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w500,
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              
                              const SizedBox(height: 15),
                              
                              // Barcode display
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.red.withOpacity(0.3),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.qr_code,
                                      color: Colors.red.shade300,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      cleanedBarcode,
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.9),
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        fontFamily: 'monospace',
                                        letterSpacing: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        /*const SizedBox(height: 25),

                        // Info message
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.amber.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.amber.withOpacity(0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: Colors.amber.shade300,
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  AppLocalizations.of(context)?.translate('contact_support') ?? 
                                  'Please contact support to add this product',
                                  style: TextStyle(
                                    color: Colors.amber.shade200,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 25),

                        // Auto-close indicator
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white.withOpacity(0.7),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context)?.translate('auto_closing') ?? 
                                'Auto closing in 3 seconds...',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.7),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),*/
                      ],
                    ),
                  ),
                );
              },
            );
         _isDialogShowing = false;
        
        }
      } else {
               //log.log(AppLocalizations.of(context)?.translate('barcode_not_in_database') ?? "Barcode "+ cleanedBarcode +' not in database', level: LogLevel.warning);
         if (_isDialogShowing) {
            debugPrint('Dialog already showing, ignoring new scan');
            return;
          }

          _isDialogShowing = true;
         showDialog(
              context: context,
              barrierDismissible: false,
              barrierColor: Colors.black.withOpacity(0.5),
              builder: (BuildContext context) {
                Future.delayed(Duration(seconds: 3), () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                    InactivityService().reset();
                    _focusBarcodeField();
                  }
                });

                return Dialog(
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
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Icon
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.orange.withOpacity(0.2),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.orange.withOpacity(0.4),
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.search_off,
                            color: Colors.orange.shade300,
                            size: 60,
                          ),
                        ),

                        const SizedBox(height: 30),

                        // Title
                        Text(
                          AppLocalizations.of(context)?.translate('product_not_found') ?? 
                          'Product Not Found',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 25),

                        // Message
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
                              Icon(
                                Icons.qr_code_scanner,
                                color: Colors.white.withOpacity(0.5),
                                size: 40,
                              ),
                              const SizedBox(height: 15),
                              Text(
                                AppLocalizations.of(context)?.translate('barcode_not_found_in_cart')
                                    ?.replaceAll('{barcode}', cleanedBarcode) ??
                                    "Barcode $cleanedBarcode not found in the cart",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w500,
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 15),
                              // Barcode display
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(0.3),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.tag,
                                      color: Colors.white.withOpacity(0.7),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      cleanedBarcode,
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.9),
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        fontFamily: 'monospace',
                                        letterSpacing: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 30),

                        // Auto-close indicator
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white.withOpacity(0.7),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context)?.translate('auto_closing') ?? 
                                'Auto closing in 3 seconds...',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.7),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                );
              },
            );
           _isDialogShowing=false; 
          
      }
    } catch (e) {
      if (!_isDisposed && mounted) {
       //log.log(AppLocalizations.of(context)?.translate('error_processing_barcode') ?? 'Error processing barcode $cleanedBarcode: $e', level: LogLevel.error);
        if (_isDialogShowing) {
          debugPrint('Dialog already showing, ignoring new scan');
          return;
        }

        _isDialogShowing = true;
        showDialog(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black.withOpacity(0.5),
            builder: (BuildContext context) {
              Future.delayed(Duration(seconds: 3), () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                  InactivityService().reset();
                  _focusBarcodeField();
                }
              });

              return Dialog(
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Icon
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.2),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.red.withOpacity(0.4),
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          Icons.error_outline,
                          color: Colors.red.shade300,
                          size: 60,
                        ),
                      ),

                      const SizedBox(height: 30),

                      // Title
                      Text(
                        AppLocalizations.of(context)?.translate('error') ?? 'Error',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 25),

                      // Message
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
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.orange.shade300,
                              size: 28,
                            ),
                            const SizedBox(width: 15),
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context)?.translate('failed_to_process_barcode') ??
                                    'Failed to process barcode: ${e.toString()}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w500,
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.left,
                              ),
                            ),
                          ],
                        ),
                      ),

                      /*const SizedBox(height: 30),

                      // Auto-close indicator
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white.withOpacity(0.7),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              AppLocalizations.of(context)?.translate('auto_closing') ?? 
                              'Auto closing in 3 seconds...',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),*/
                    ],
                  ),
                ),
              );
            },
          );
          _isDialogShowing = false;
      }
    }
  }

  bool _isProcessingRemoval = false;

// Remove the scanned products
  Future<void> _removeScannedProducts() async {
  if (_productsPendingRemoval.isEmpty) {
   //log.log('No products to remove', level: LogLevel.warning);
    return;
  }

 //log.log('Removing ${_productsPendingRemoval.length} products', level: LogLevel.info);

  for (var productToRemove in _productsPendingRemoval) {
    final removeQuantity = productToRemove['removeQuantity']?.toInt() ?? 1;
    final productKey = productToRemove['barcode'] ?? productToRemove['name'];
    
    // Find and update the product in the main list
    final index = _products.indexWhere(
      (p) => (p['barcode'] ?? p['name']) == productKey
    );
    
    if (index != -1) {
      final currentQuantity = _products[index]['quantity']?.toInt() ?? 1;
      final newQuantity = currentQuantity - removeQuantity;
      
      if (newQuantity <= 0) {
        // Remove product completely
        setState(() {
          
          _products.removeAt(index);
          
         //_updateTotal();
        });
       //log.log('Removed product completely: ${productToRemove['name']}');
      } else {
        // Update quantity
        setState(() {
          setState(() {
          _products[index]['quantity'] = newQuantity;

        });

        });
       //log.log('Updated quantity for ${productToRemove['name']}: $newQuantity');
      }
    }
  }
  _calculateTotal();
  // Recalculate total
  _calculateTotalWeight();
  _updateTotal();
  _checkForWineProducts(); // Add this line
 //log.log('Product removal completed', level: LogLevel.info);
}

 void _stopWeightValidation() {
  _weightValidationTimer?.cancel();
  _weightValidationTimer = null;
  _cancelIncorrectProductTimer();
  
  // ✅ Clear validation state
  _expectedProductWeight = null;
  _productBeingValidated = null;
  
  if (mounted && !_isDisposed) {
    setState(() {
      _isValidating = false;
    });
  }
}
  // Show a message that the system is still processing the previous scan
  void _showCooldownMessage() {
    // Determine remaining cooldown time
    int remainingMs = 0;
    if (_lastProductAddTime != null) {
      remainingMs = _productAddCooldownMs - 
        DateTime.now().difference(_lastProductAddTime!).inMilliseconds;
      remainingMs = max(0, remainingMs);
    
    }
     _showMessage(
      'Please wait ${(remainingMs / 1000).toStringAsFixed(1)} seconds before scanning again', isError: false,
      );
    
    _barcodeFocusNode.requestFocus();
  }
 
  void _hideProductPopup() {
    if (_isDisposed || !mounted) return;
      if (mounted && !_isDisposed) {
        setState(() {
          _showProductPopup = false;
          _currentScannedProduct = null;
          _showDetails = false;
          //_startWeightPolling();
          _stopWeightValidation();
        });
       //log.log(AppLocalizations.of(context)?.translate('popup_hidden') ?? "Popup hidden", level: LogLevel.info);
      }
  }
  void _addProduct(Map<String, dynamic> product,[Map<String, dynamic>? productOrigin]) async {
    if (_isDisposed || !mounted) return;

   //log.log(AppLocalizations.of(context)?.translate('starting_add_product') ?? 'Starting _addProduct for product: ${product['name']}', level: LogLevel.debug);

    try {
      final id = product['id'];
      // Check if this is a wine product being added for the first time
      final isWineProduct = product['categories'] == 10;
      final shouldShowWineNotification = isWineProduct && !_wineNotificationShown;

      setState(() {
    
      double price = product['price'] ?? 0.0;
      final finalPrice = product['finalPrice'] ?? price;
      final tax = product['tax'] ?? 0;
      final isPlu = product['isPlu'] ?? false;
      final isPerEach = product['isPerEach']  ?? false;
      
      double weight = product['weight'] ;
      double totalPricePlu = 0.0;
      double totalPrice =product['total'] ?? 0.0;
      double quantityplu= product['quantityplu'] ?? 0.00;
      
      
      if(isPlu){
      
        if(isPerEach) {
          totalPricePluBeforeDiscount=quantityplu *price;
        } else {
          if(mainglobals.weightUnitCode == 2)
           {
            double kg = double.parse(weight.toStringAsFixed(3));
            double totalPounds = kg * WeightConverter.kgToPoundsFactor;
            totalPricePluBeforeDiscount=totalPounds *product['price'];
           }
            else
            {
              totalPricePluBeforeDiscount=weight *product['price'];
            }
        }
      } else {
        totalPricePluBeforeDiscount=1 * price;
      }
      
      if(globals.customerInfo==null) {
        totalPricePlu= totalPrice;
      } else {
         totalPricePlu=totalPrice;
      }
     
      bool found = false;
      int updatedIndex = -1; // Track the index of updated/added product
      Map<String, dynamic>? currentProduct; // Track the actual product
      
      if(isPlu) {
        for (var i = 0; i < _products.length; i++) {
          if (_products[i]['id'] == id) {
            if(isPerEach) {
              _products[i]['quantityplu'] += product['quantityplu'];
              _products[i]['total'] += totalPricePlu;
              _products[i]['weight'] += weight;
              quantityplu = _products[i]['quantityplu'];
              weight =_products[i]['weight'];
              totalPricePlu = _products[i]['total'];
              
              totalPricePluBeforeDiscount=quantityplu*_products[i]['price'];
              found = true;
              updatedIndex = i; // Save the index
              break;
            } else {
              _products[i]['weight'] += weight;
              weight= _products[i]['weight'];
              _products[i]['total'] += totalPricePlu;
              totalPricePlu=_products[i]['total'];
              if(mainglobals.weightUnitCode == 2)
              {
                double kg = double.parse(weight.toStringAsFixed(3));
                double totalPounds = kg * WeightConverter.kgToPoundsFactor;
                totalPricePluBeforeDiscount=totalPounds *product['price'];
              }
              else
              {
                totalPricePluBeforeDiscount=weight*_products[i]['price'];
              }
              found = true;
              updatedIndex = i; // Save the index
              break;
            }
          }
        }
      } else {
        for (var i = 0; i < _products.length; i++) {
          if (_products[i]['id'] == id) {
            _products[i]['quantity'] += 1;
            _products[i]['total'] = _products[i]['quantity'] * (_products[i]['finalPrice'] ?? 0.0);
            totalPricePluBeforeDiscount=_products[i]['quantity'] *_products[i]['price'];
            found = true;
            updatedIndex = i; // Save the index
            break;
          }
        }
      }
    
      if (!found) {
        // Calculate the total based on conditions
        double total;
        if (isPlu) {
          total = totalPricePlu;
        } else {
          total = finalPrice;
        }
        
        _products.add({
          'id': id,
          'name': product['name'],
          'barcode': product['barcode'],
          'price': price,
          'finalPrice': finalPrice,
          'tax': tax,
          'quantity': 1,
          'total': total,
          'weight': productWeightReal,
          'isPlu':isPlu,
          'isPerEach':isPerEach,
          'quantityplu':quantityplu,
          'image': product['image'] ?? 'assets/default_product.png',
          'description': product['description'] ?? '',
          'discountPrice': product['discountPrice'],
          'couponPrice': product['couponPrice'],
          'loyaltyPrice': product['loyaltyPrice'],
          'finalPricePlu': product['finalPrice'],
          'couponPriceOrigin':  couponPriceOrigin ,
          'barcodeCoupon':product['barcodeCoupon'],
          'totalPricePluBeforeDiscount':totalPricePluBeforeDiscount,
          'categories' : product['categories'],
        });
        
      }

      
      _calculateTotalWeight();
        _expectedWeight = _totalWeight; // Update expected weight when adding products
        if (!isPlu)
          diffrenceWeightTolerance =(_expectedWeight-_currentWeight!);
        _calculateTotal();
        //_stopWeightPolling();

       _updateShoppingListStatus();
       _checkForWineProducts(); // Add this line
      
    });

    try {
      await dbHelper.addToInvoice(_currentInvoiceCode, id);
     //log.log(AppLocalizations.of(context)?.translate('added_product_to_invoice') ?? 'Added product $id to invoice $_currentInvoiceCode', level: LogLevel.info);
    } catch (e) {
     //log.log(AppLocalizations.of(context)?.translate('error_adding_to_invoice') ?? 'Error adding to invoice: $e', level: LogLevel.error);
    }
     if (shouldShowWineNotification && mounted) {
      _wineNotificationShown = true;
      _playAudio('age_verification_required_message_audio');
      _showMessage(AppLocalizations.of(context)?.translate('age_verification_required_message') ?? 
                'AGE VERIFICATION IS REQUIRED FOR THIS PRODUCT, HELP IS ON THE WAY',isError: false,secondsVariable: 5);
       try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/led/purple/on'))
            .timeout(Duration(milliseconds: 500));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          print('🔴 LED ON: $data'); 
          if (mounted && !_isDisposed) {
           /* setState(() {
              _isYellowLedOn = true;
            });*/
          }                                      
        }
      } catch (e) {
        print('❌ Error turning ON LED: $e');
      }
    }
  } finally {
    couponPriceOrigin=0.0;
    _playAudio('addProduct_audio');
    setState(() => _isWeightPollingPaused = false);
   //log.log(AppLocalizations.of(context)?.translate('completed_add_product') ?? 'Completed _addProduct for product: ${product['name']}', level: LogLevel.debug);
  }
}
List<String> _breakDownPrice(double totalPrice) {
  final dollars = totalPrice.floor();
  final cents = ((totalPrice - dollars) * 100).round();
  
  List<String> audioKeys = [];
  
  if (dollars > 0) {
    final dollarParts = _breakDownDollars(dollars);
    audioKeys.addAll(dollarParts);
  }

  if (dollars > 1 && cents==0) {
    audioKeys.add('dollars');
  }
  if (dollars ==1 && cents==0) {
    audioKeys.add('dollar');
  }
  if (cents > 0) {
    final centParts = _breakDownCents(cents,dollars);
    audioKeys.addAll(centParts);
    
    // Add "cents" ONLY when no dollars (pure cents)
    if (dollars == 0 && cents>1) {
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
void _checkForWineProducts() {
  bool hasWine = false;
  for (var product in _products) {
    final categories = product['categories'];
    if (categories != null && categories == 10) {
      hasWine = true;
      break;
    }
  }
  
  if (mounted) {
    setState(() {
      _hasWineProducts = hasWine;
      // Reset verification if no wine products in cart
      if (!hasWine) {
        _ageVerified = false;
        _wineNotificationShown = false; // Reset notification flag
      }
    });
  }
}
void _showManagerOverrideDialog() async {  // ← Make it async
  if (_isDisposed || !mounted) {
   //log.log(AppLocalizations.of(context)?.translate('manager_override_dialog_not_shown') ?? 'Manager override dialog not shown: widget disposed', level: LogLevel.info);
    return;
  }
  _calculateTotalWeight();
  _stopWeightPolling();
  
   // ✅ Clear product popup if still showing
  if (_showProductPopup) {
    if (mounted) {
      setState(() {
        _showProductPopup = false;
        _isValidating = false;
        _currentScannedProduct = null;
      });
    }
    await Future.delayed(const Duration(milliseconds: 100));
  }
  
  // ✅ DISMISS NEGATIVE WEIGHT DIALOG FIRST using ROOT navigator
  if (_isNegativeWeightDialogShowing) {
    _isNegativeWeightDialogShowing = false;
    _negativeWeightOverlay?.remove();
    _negativeWeightOverlay = null;
    
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
      await Future.delayed(const Duration(milliseconds: 100));
    }
   //log.log('Cleared negative weight dialog via manager override', level: LogLevel.info);
  }
  
  // ✅ DISMISS PRODUCT REMOVAL DIALOG using ROOT navigator
  if (_isProductRemovalDialogShowing) {
    _isProductRemovalDialogShowing = false;
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
      await Future.delayed(const Duration(milliseconds: 100));
    }
   //log.log('Cleared removal dialog via manager override', level: LogLevel.info);
  }
  
  // Clear overlay-based dialogs
  if (_isUnscannedProductDialogShowing) {
    _isUnscannedProductDialogShowing = false;
    if (_unscannedOverlay != null) {
      _unscannedOverlay?.remove();
      _unscannedOverlay = null;
     //log.log(AppLocalizations.of(context)?.translate('cleared_unscanned_product_dialog_manager') ?? 'Cleared unscanned product dialog via manager override', level: LogLevel.info);
    }
  }
  
  if (_isIncorrectProductDialogShowing) {
    _isIncorrectProductDialogShowing = false;
    if (_incorrectOverlay != null) {
      _incorrectOverlay?.remove();
      _incorrectOverlay = null;
      try {
        final response = await http
            .get(Uri.parse('http://localhost:8001/led/yellow/off'))
            .timeout(Duration(milliseconds: 500));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          print('🔴 LED OFF: $data'); 
          if (mounted && !_isDisposed) {
            setState(() {
              _isYellowLedOn = false;
            });
          }                                       
        }
      } catch (e) {
        print('❌ Error turning OFF LED: $e');
      }
     //log.log(AppLocalizations.of(context)?.translate('cleared_incorrect_product_dialog_manager') ?? 'Cleared incorrect product dialog via manager override', level: LogLevel.info);
    }
  }

  if (!mounted) return;  // ← Check again after async operations

  setState(() {
    _isRemovalDialogShowing = true;
  });

 //log.log(AppLocalizations.of(context)?.translate('showing_manager_override_dialog') ?? 'Showing manager override dialog', level: LogLevel.info);
  
  // Now show manager dialog
  showDialog(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (dialogContext) {
      return WillPopScope(
        onWillPop: () async => false,
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final expectedWeight = _totalWeight;
            final currentWeight = _currentWeight ?? 0.0;
            double weightDifference = currentWeight - expectedWeight;
            double errorWeight = diffrenceWeightTolerance;
            if (weightDifference.abs() <= 0.002) {
              weightDifference = 0.0;
            
            }
            
            Color getWeightDifferenceColor() {
              if (weightDifference == 0.00 || weightDifference == -0.00) {
                return Colors.green.shade700;
              } else {
                return Colors.orange.shade700;
              }
            }
            
            Future<void> refreshWeights() async {
              try {
                InactivityService().reset();
               //log.log(AppLocalizations.of(context)?.translate('refreshing_weights') ?? 'Refreshing weights...', level: LogLevel.debug);
                
                final response = await http.get(Uri.parse('http://localhost:8001/weight')).timeout(
                    Duration(seconds: 10),
                    onTimeout: () {
                      throw TimeoutException('Backend not responding');
                    },
                  );
                  if (response.statusCode == 200) {
                  final data = json.decode(response.body);
                  if (data.containsKey('weight')) {
                    final newCurrentWeight = double.parse(data['weight']?.toStringAsFixed(3) ?? '0.0');
                    final newExpectedWeight = _expectedWeight;
                    
                    if (mounted && !_isDisposed) {
                      setState(() {
                        setDialogState(() {
                          _currentWeight = newCurrentWeight;
                        });
                      });
                      
                      /*log.log(
                        AppLocalizations.of(context)?.translate('weights_refreshed_debug') ?? 
                        'Weights refreshed - Expected: ${newExpectedWeight.toStringAsFixed(2)} kg, Current: ${newCurrentWeight.toStringAsFixed(2)} kg, Difference: ${(newCurrentWeight - newExpectedWeight).toStringAsFixed(2)} kg',
                        level: LogLevel.info
                      );*/
                    }
                  }
                } else {
                 //log.log(AppLocalizations.of(context)?.translate('failed_to_fetch_weight_status') ?? 'Failed to fetch weight: ${response.statusCode}', level: LogLevel.error);
                }
              } catch (e) {
               //log.log(AppLocalizations.of(context)?.translate('error_refreshing_weights') ?? 'Error refreshing weights: $e', level: LogLevel.error);
              }
            }
            
            return Stack(
              children: [
                // Background overlay
                Container(
                  color: Colors.black.withOpacity(0.6),
                ),
                
                // Main dialog
                Center(
                  child: Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: MediaQuery.of(context).size.width * 0.85,
                      height: MediaQuery.of(context).size.height * 0.85,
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
                                Icon(
                                  Icons.admin_panel_settings,
                                  color: Colors.white,
                                  size: 40,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('manager_override') ?? 'Manager Override',
                                    style: const TextStyle(
                                      fontSize: 50,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.2,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(width: 52), // Balance the icon
                              ],
                            ),
                          ),
                          
                          // Separator line
                          Container(
                            height: 1,
                            width: double.infinity,
                            color: Colors.grey.shade300,
                          ),
                          
                          // Weight Information Panel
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
                                // Expected Weight
                                Column(
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('expected_weight') ?? 'Expected Weight',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                   
                                    RepaintBoundary(
                                      child: StreamBuilder<double>(
                                        stream: _weightController.stream,
                                        initialData: _currentWeight ?? 0.0,
                                        builder: (context, snapshot) {
                                          
                                          return Text(
                                            mainglobals.weightUnitCode == 2 
                                              ? WeightConverter.formatWeight(double.parse(_totalWeight.toStringAsFixed(3)))
                                              : '${_totalWeight.toStringAsFixed(3)} kg',
                                            style: const TextStyle(
                                              fontSize: 28,
                                              color: Colors.black87,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                
                                // Divider
                                Container(
                                  height: 60,
                                  width: 2,
                                  color: Colors.blue.shade200,
                                ),
                                
                                // Current Weight
                                Column(
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('current_weight') ?? 'Current Weight',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    RepaintBoundary(
                                      child: StreamBuilder<double>(
                                        stream: _weightController.stream,
                                        initialData: _currentWeight ?? 0.0,
                                        builder: (context, snapshot) {
                                          final weight = snapshot.data ?? 0.0;
                                          return Text(
                                            mainglobals.weightUnitCode == 2 
                                              ? WeightConverter.formatWeight(double.parse(_currentWeight!.toStringAsFixed(3)))
                                              : '${_currentWeight!.toStringAsFixed(3)} kg',
                                            style: const TextStyle(
                                              fontSize: 28,
                                              color: Colors.black87,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                
                                // Divider
                                Container(
                                  height: 60,
                                  width: 2,
                                  color: Colors.blue.shade200,
                                ),
                                
                                // Weight Difference
                                Column(
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('weight_difference') ?? 'Weight Difference',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    RepaintBoundary(
                                      child: StreamBuilder<double>(
                                        stream: _weightController.stream,
                                        initialData: _currentWeight ?? 0.0,
                                        builder: (context, snapshot) {
                                          final currentWeight = snapshot.data ?? 0.0;
                                          final weightDifference = currentWeight - _totalWeight;
                                          
                                          Color getColor() {
                                            if (weightDifference.abs() <= 0.002) return Colors.green.shade700;
                                            return Colors.orange.shade700;
                                          }
                                          
                                          return Text(
                                            mainglobals.weightUnitCode == 2 
                                              ? WeightConverter.formatWeight(double.parse(weightDifference.toStringAsFixed(3)))
                                              : '${weightDifference.toStringAsFixed(3)} kg',
                                            style: TextStyle(
                                              fontSize: 28,
                                              color: getColor(),
                                              fontWeight: FontWeight.bold,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                 // Divider
                                Container(
                                  height: 60,
                                  width: 2,
                                  color: Colors.blue.shade200,
                                ),
                                
                                // Weight Difference
                                Column(
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('error_weighting') ?? 'Weight Error',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      mainglobals.weightUnitCode == 2 
                                        ? WeightConverter.formatWeight(double.parse(diffrenceWeightTolerance.toStringAsFixed(3)))
                                        : '${diffrenceWeightTolerance.toStringAsFixed(3)} kg',
                                      style: TextStyle(
                                        fontSize: 28,
                                        color: getWeightDifferenceColor(),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                // Refresh Button
                                ElevatedButton.icon(
                                  onPressed: refreshWeights,
                                  icon: const Icon(Icons.refresh, color: Colors.white, size: 28),
                                  label: Text(
                                    AppLocalizations.of(context)?.translate('refresh') ?? 'Refresh',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blue.shade600,
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    elevation: 3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          
                          // Main content area
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Left: Current Cart Products
                                  Expanded(
                                    flex: 3,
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
                                            '${AppLocalizations.of(context)?.translate('cart_products') ?? 'Cart Items'} (${_products.length})',
                                            style: const TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 15),
                                          Expanded(
                                            child: _products.isEmpty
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
                                                            fontSize: 25,
                                                            color: Colors.grey.shade600,
                                                            fontWeight: FontWeight.normal,
                                                          ),
                                                          textAlign: TextAlign.center,
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    shrinkWrap: true,
                                                    itemCount: _products.length,
                                                    itemBuilder: (context, index) {
                                                      final product = _products[index];
                                                      final price = product['price']?.toDouble() ?? 0.0;
                                                      final finalPrice = product['finalPrice']?.toDouble() ?? price;
                                                      final tax = product['tax'] ?? 0;
                                                      final isPLU = product['isPlu'] ?? false;
                                                      final image = product['image'];
                                                      final finalPricePlu=product['finalPricePlu'];
                                                      final isWeightBased = product['isPerEach'] ?? false;
                                                      int quantity = (isPLU && isWeightBased)
                                                          ? (product['quantityplu']?.toInt() ?? 1)
                                                          : (product['quantity']?.toInt() ?? 1);
                                                      final bool isPluWeightBased = isPLU && !isWeightBased;
                                                      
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
                                                              // Image
                                                              image != null && image.toString().isNotEmpty
                                                                  ? Container(
                                                                      width: 80,
                                                                      height: 80,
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
                                                                      width: 80,
                                                                      height: 80,
                                                                      decoration: BoxDecoration(
                                                                        color: Colors.grey.shade200,
                                                                        borderRadius: BorderRadius.circular(10),
                                                                        border: Border.all(color: Colors.grey.shade300),
                                                                      ),
                                                                      child: Center(
                                                                        child: Text(
                                                                          product['name']?.substring(0, 1) ?? '?',
                                                                          style: const TextStyle(
                                                                            fontSize: 32,
                                                                            color: Colors.black54,
                                                                            fontWeight: FontWeight.bold,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                              const SizedBox(width: 20),
                                                              // Product details
                                                              Expanded(
                                                                child: Column(
                                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                                  children: [
                                                                    Text(
                                                                      product['name'] ?? (AppLocalizations.of(context)?.translate('unknown_product') ?? 'Unknown Product'),
                                                                      style: const TextStyle(
                                                                        fontSize: 24,
                                                                        color: Colors.black87,
                                                                        fontWeight: FontWeight.bold,
                                                                      ),
                                                                      maxLines: 2,
                                                                      overflow: TextOverflow.ellipsis,
                                                                    ),
                                                                    const SizedBox(height: 8),
                                                                    if (price != double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPLU, isWeightBased)))
                                                                      Text(
                                                                        '\$${price.toStringAsFixed(2)}',
                                                                        style: TextStyle(
                                                                          decoration: TextDecoration.lineThrough,
                                                                          fontSize: 20,
                                                                          color:  Colors.red,
                                                                        ),
                                                                      ),
                                                                    Row(
                                                                      children: [
                                                                        Text(
                                                                          isPLU
                                                                            ? (!isWeightBased
                                                                                ? (mainglobals.weightUnitCode == 2 
                                                                                    ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ?? 'per lbs'}'
                                                                                    : '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ?? 'per kg'}')
                                                                                : '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ?? 'each'}')
                                                                            : '\$${finalPrice.toStringAsFixed(2)}',
                                                                          style: const TextStyle(
                                                                            fontSize: 22,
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
                                                                                fontSize: 18,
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
                                                              // Quantity controls and delete
                                                              Row(
                                                                children: [
                                                                  if (isPluWeightBased) ...[
                                                                    Icon(
                                                                      Icons.scale,
                                                                      size: 20,
                                                                      color: Colors.blue.shade700,
                                                                    ),
                                                                    const SizedBox(width: 8),
                                                                    Text(
                                                                      mainglobals.weightUnitCode == 2 
                                                                        ? WeightConverter.formatWeight(double.parse(product['weight']?.toStringAsFixed(3)))
                                                                        : '${product['weight']?.toStringAsFixed(3) ?? '0.000'} kg',
                                                                      style: const TextStyle(
                                                                        fontSize: 20,
                                                                        color: Colors.black87,
                                                                        fontWeight: FontWeight.w600,
                                                                      ),
                                                                    ),
                                                                    const SizedBox(width: 10),
                                                                  ] else ...[
                                                                    Container(
                                                                      decoration: BoxDecoration(
                                                                        border: Border.all(color: Colors.grey.shade300, width: 2),
                                                                        borderRadius: BorderRadius.circular(8),
                                                                      ),
                                                                      child: Row(
                                                                        children: [
                                                                          SizedBox(
                                                                            width: 40,
                                                                            height: 40,
                                                                            child: IconButton(
                                                                              padding: EdgeInsets.zero,
                                                                              icon: const Icon(Icons.remove, size: 20),
                                                                              onPressed: quantity <= 1
                                                                                  ? null
                                                                                  : () {
                                                                                    InactivityService().reset();
                                                                                    setState(() {
                                                                                      setDialogState(() {
                                                                                        if (isPLU && isWeightBased) {
                                                                                          product['quantityplu'] = quantity - 1;
                                                                                        } else {
                                                                                          product['quantity'] = quantity - 1;
                                                                                        }
                                                                                        _calculateTotalWeight();
                                                                                        _updateTotal();
                                                                                       //log.log(AppLocalizations.of(context)?.translate('decreased_quantity_for_product') ?? 'Decreased quantity for ${product['name']} to ${product['quantity']}', level: LogLevel.debug);
                                                                                      });
                                                                                    });
                                                                                  },
                                                                            ),
                                                                          ),
                                                                          Container(
                                                                            padding: const EdgeInsets.symmetric(horizontal: 12),
                                                                            child: Text(
                                                                              '$quantity',
                                                                              style: const TextStyle(
                                                                                fontSize: 20,
                                                                                color: Colors.black87,
                                                                                fontWeight: FontWeight.bold,
                                                                              ),
                                                                            ),
                                                                          ),
                                                                          SizedBox(
                                                                            width: 40,
                                                                            height: 40,
                                                                            child: IconButton(
                                                                              padding: EdgeInsets.zero,
                                                                              icon: const Icon(Icons.add, size: 20),
                                                                              onPressed: () {
                                                                                InactivityService().reset();
                                                                                setState(() {
                                                                                  setDialogState(() {
                                                                                    if (isPLU && isWeightBased) {
                                                                                      product['quantityplu'] = quantity + 1;
                                                                                    } else {
                                                                                      product['quantity'] = quantity + 1;
                                                                                    }
                                                                                    _calculateTotalWeight();
                                                                                    _updateTotal();
                                                                                   //log.log(AppLocalizations.of(context)?.translate('increased_quantity_for_product') ?? 'Increased quantity for ${product['name']} to ${product['quantity']}', level: LogLevel.debug);
                                                                                  });
                                                                                });
                                                                              },
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                    const SizedBox(width: 10),
                                                                  ],
                                                                  // Delete button
                                                                  Container(
                                                                    width: 45,
                                                                    height: 45,
                                                                    decoration: BoxDecoration(
                                                                      color: Colors.red.shade600,
                                                                      borderRadius: BorderRadius.circular(8),
                                                                    ),
                                                                    child: IconButton(
                                                                      padding: EdgeInsets.zero,
                                                                      icon: const Icon(Icons.delete, color: Colors.white, size: 24),
                                                                      onPressed: () {
                                                                        InactivityService().reset();
                                                                        setState(() {
                                                                          setDialogState(() {
                                                                            _productsPendingRemoval.add({
                                                                              ...product,
                                                                              'removeQuantity': quantity,
                                                                              'effectiveWeight': (product['weight']?.toDouble() ?? 0.0) * quantity,
                                                                            });
                                                                            _products.removeAt(index);
                                                                            _calculateTotalWeight();
                                                                            _updateTotal();
                                                                            _checkForWineProducts(); // Add this line
                                                                           //log.log(AppLocalizations.of(context)?.translate('removed_product_from_cart') ?? 'Removed ${product['name']} from cart', level: LogLevel.debug);
                                                                          });
                                                                        });
                                                                      },
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ],
                                                          ),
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
                                  
                                  // Right: Removed Products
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
                                          Text(
                                            AppLocalizations.of(context)?.translate('removed_products') ?? 'Removed Products',
                                            style: const TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 15),
                                          Expanded(
                                            child: _productsPendingRemoval.isEmpty
                                                ? Center(
                                                    child: Column(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Icon(
                                                          Icons.remove_shopping_cart_outlined,
                                                          size: 80,
                                                          color: Colors.grey.shade400,
                                                        ),
                                                        const SizedBox(height: 20),
                                                        Text(
                                                          AppLocalizations.of(context)?.translate('no_products_removed') ?? 'No products removed.',
                                                          style: TextStyle(
                                                            fontSize: 25,
                                                            color: Colors.grey.shade600,
                                                            fontWeight: FontWeight.normal,
                                                          ),
                                                          textAlign: TextAlign.center,
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    key: UniqueKey(),
                                                    shrinkWrap: true,
                                                    itemCount: _productsPendingRemoval.length,
                                                    itemBuilder: (context, index) {
                                                      final product = _productsPendingRemoval[index];
                                                      final price = product['price']?.toDouble() ?? 0.0;
                                                      final finalPrice = product['finalPrice']?.toDouble() ?? price;
                                                      final tax = product['tax'] ?? 0;
                                                      final isPLU = product['isPlu'] ?? false;
                                                      final image = product['image'];
                                                      final finalPricePlu=product['finalPricePlu'];
                                                      final isWeightBased = product['isPerEach'] ?? false;
                                                      final quantityplu = product['quantityplu'] ?? 1;
                                                      final removeQuantity = product['removeQuantity']?.toInt() ?? 1;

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
                                                              // Image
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
                                                                      product['name'] ?? (AppLocalizations.of(context)?.translate('unknown_product') ?? 'Unknown Product'),
                                                                      style: const TextStyle(
                                                                        fontSize: 22,
                                                                        color: Colors.black87,
                                                                        fontWeight: FontWeight.bold,
                                                                      ),
                                                                      maxLines: 2,
                                                                      overflow: TextOverflow.ellipsis,
                                                                    ),
                                                                    const SizedBox(height: 6),
                                                                     if (price != double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPLU, isWeightBased)))
                                                                      Text(
                                                                        '\$${price.toStringAsFixed(2)}',
                                                                        style: TextStyle(
                                                                          decoration: TextDecoration.lineThrough,
                                                                          fontSize: 18,
                                                                          color: Colors.red,
                                                                        ),
                                                                      ),
                                                                    Row(
                                                                      children: [
                                                                        Text(
                                                                          isPLU
                                                                            ? (!isWeightBased
                                                                                ? (mainglobals.weightUnitCode == 2 
                                                                                    ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ?? 'per lbs'}'
                                                                                    : '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ?? 'per kg'}')
                                                                                : '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ?? 'each'}')
                                                                            : '\$${finalPrice.toStringAsFixed(2)}',
                                                                          style: const TextStyle(
                                                                            fontSize: 20,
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
                                                                                fontSize: 16,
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
                                                              // Quantity and total
                                                              Column(
                                                                crossAxisAlignment: CrossAxisAlignment.end,
                                                                mainAxisAlignment: MainAxisAlignment.center,
                                                                children: [
                                                                  Text(
                                                                    isPLU
                                                                        ? (!isWeightBased
                                                                            ? ''
                                                                            : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $quantityplu')
                                                                        : '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: $removeQuantity',
                                                                    style: const TextStyle(
                                                                      fontSize: 20,
                                                                      color: Colors.black87,
                                                                      fontWeight: FontWeight.w600,
                                                                    ),
                                                                  ),
                                                                  const SizedBox(height: 8),
                                                                  Text(
                                                                    '\$${(removeQuantity * finalPrice).toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      fontSize: 24,
                                                                      color: Colors.green.shade700,
                                                                      fontWeight: FontWeight.bold,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    },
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
                          
                          // Action Buttons
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Age Verification button (only show if wine products in cart)
                                if (_hasWineProducts)
                                  SizedBox(
                                    height: 70,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _ageVerified 
                                            ? Colors.green[800]! // Darker for verified
                                            : Colors.orange[600], // Original color for unverified
                                        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 15),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        elevation: 5,
                                      ),
                                      icon: Icon(
                                        _ageVerified ? Icons.verified_user : Icons.warning,
                                        color: Colors.white,
                                        size: 32,
                                      ),
                                      label: Text(
                                        _ageVerified
                                            ? (AppLocalizations.of(context)?.translate('age_verified') ?? 'Age Verified ✓')
                                            : (AppLocalizations.of(context)?.translate('age_verification') ?? 'Age Verification'),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 28,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      onPressed: _ageVerified ? null : () async {
                                        InactivityService().reset();
                                        setState(() {
                                          setDialogState(() {
                                            _ageVerified = true;
                                          });
                                        });
                                        //log.log(AppLocalizations.of(context)?.translate('age_verified_success') ?? 'Age verified for wine purchase', level: LogLevel.info);
                                        try {
                                          final response = await http
                                              .get(Uri.parse('http://localhost:8001/led/purple/off'))
                                              .timeout(Duration(milliseconds: 500));

                                          if (response.statusCode == 200) {
                                            final data = json.decode(response.body);
                                            print('🔴 LED ON: $data'); 
                                            if (mounted && !_isDisposed) {
                                            /* setState(() {
                                                _isYellowLedOn = true;
                                              });*/
                                            }                                      
                                          }
                                        } catch (e) {
                                          print('❌ Error turning ON LED: $e');
                                        }
                                       
                                      },
                                    ),
                                  ),
                                
                                const Spacer(),
                                
                                // Confirm button
                                SizedBox(
                                  height: 70,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green.shade600,
                                      padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 15),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      elevation: 5,
                                    ),
                                    onPressed: () async {
                                      InactivityService().reset();
                                      if (_isDisposed || !mounted) return;
                                      bool wasRemovalDialogShowing = _isProductRemovalDialogShowing;
                                      setState(() {
                                        _isRemovalDialogShowing = false;
                                        _isProductRemovalDialogShowing = false;
                                      });
                                      _barcodeFocusNode.requestFocus();
                                      _startWeightPolling();
                                      
                                      Navigator.pop(dialogContext);
                                      try {
                                        final response = await http
                                            .get(Uri.parse('http://localhost:8001/led/yellow/off'))
                                            .timeout(Duration(milliseconds: 500));

                                        if (response.statusCode == 200) {
                                          final data = json.decode(response.body);
                                          print('🔴 LED OFF: $data'); 
                                          if (mounted && !_isDisposed) {
                                            setState(() {
                                              _isYellowLedOn = false;
                                              _isHelpActive=false;
                                            });
                                          }                                       
                                        }
                                      } catch (e) {
                                        print('❌ Error turning OFF LED: $e');
                                      }
                                      
                                      if (wasRemovalDialogShowing && Navigator.canPop(context)) {
                                        Navigator.pop(context);
                                      }
                                    },
                                    child: const Text(
                                      'Confirm',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 28,
                                        fontWeight: FontWeight.bold,
                                      ),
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
                ),
              ],
            );
          },
        ),
      );
    },
  );
}
void _showManagerSettingsDialog() {
  if (_isDisposed || !mounted) {
   //log.log(AppLocalizations.of(context)?.translate('manager_settings_dialog_not_shown') ?? 'Manager settings dialog not shown: widget disposed', level: LogLevel.info);
    return;
  }
  
  //_stopWeightPolling();

  setState(() {
    _isRemovalDialogShowing = true;
  });

 //log.log(AppLocalizations.of(context)?.translate('showing_manager_settings_dialog') ?? 'Showing manager settings dialog', level: LogLevel.info);
  
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 5000),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
        ),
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
          constraints: const BoxConstraints(
            maxWidth: 650,
            minWidth: 600,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(int.parse('0xFF1976D2')),
                Color(int.parse('0xFF0D47A1')),
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          padding: const EdgeInsets.all(20),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 5),
                  
                  // Header
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 20),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.settings,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Text(
                          AppLocalizations.of(context)?.translate('manager_settings') ?? 'Manager Settings',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  
                  // Settings options container
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.95),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // WiFi Settings
                        _buildSettingOption(
                          icon: Icons.wifi,
                          iconColor: Colors.blue.shade600,
                          title: AppLocalizations.of(context)?.translate('wifi_settings') ?? 'WiFi Settings',
                          subtitle: AppLocalizations.of(context)?.translate('configure_network_connection') ?? 'Configure network connection',
                          onTap: () {
                            InactivityService().reset();
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => WifiSettingPage(),
                              ),
                            ).then((_) {
                              setState(() {
                                _isRemovalDialogShowing = false;
                              });
                              _startWeightPolling();
                              _focusBarcodeField();
                            });
                          },
                        ),
                        
                       /* const SizedBox(height: 12),
                        
                        // Calibration
                        _buildSettingOption(
                          icon: Icons.balance,
                          iconColor: Colors.orange.shade600,
                          title: AppLocalizations.of(context)?.translate('scale_calibration') ?? 'Scale Calibration',
                          subtitle: AppLocalizations.of(context)?.translate('calibrate_weight_scale') ?? 'Calibrate weight scale',
                          onTap: () {
                            InactivityService().reset();
                            Navigator.pop(context);
                            _showLoadcellCalibrationDialog();
                          },
                        ),*/
                        
                        const SizedBox(height: 12),
                        
                        // Reboot System
                        _buildSettingOption(
                          icon: Icons.restart_alt,
                          iconColor: Colors.red.shade600,
                          title: AppLocalizations.of(context)?.translate('reboot_system') ?? 'Reboot System',
                          subtitle: AppLocalizations.of(context)?.translate('restart_the_application') ?? 'Restart the application',
                          onTap: () {
                            InactivityService().reset();
                            _showRebootConfirmationDialog(context);
                          },
                        ),
                      ],
                    ),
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
                      if (_isDisposed || !mounted) return;
                      setState(() {
                        _isRemovalDialogShowing = false;
                      });
                      _barcodeFocusNode.requestFocus();
                      _startWeightPolling();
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

Widget _buildSettingOption({
  required IconData icon,
  required Color iconColor,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.grey.shade50,
              Colors.grey.shade100,
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.grey.shade200,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    iconColor.withOpacity(0.15),
                    iconColor.withOpacity(0.08),
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: iconColor.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Icon(
                icon,
                color: iconColor,
                size: 42,
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 18,
                      color: Colors.grey.shade600,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.arrow_forward_ios,
                color: Colors.grey.shade600,
                size: 18,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void _showRebootConfirmationDialog(BuildContext parentContext) {
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 300),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
        ),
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
          constraints: const BoxConstraints(
            maxWidth: 500,
            minWidth: 400,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(int.parse('0xFF1976D2')),
                Color(int.parse('0xFF0D47A1')),
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          padding: const EdgeInsets.all(24),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  
                  // Warning Icon
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade400,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.orange.withOpacity(0.4),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.warning_rounded,
                      color: Colors.white,
                      size: 40,
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  
                  Text(
                    AppLocalizations.of(context)?.translate('confirm_reboot') ?? 'Confirm Reboot',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 20),
                  
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.95),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      AppLocalizations.of(context)?.translate('reboot_confirmation_message') ?? 
                      'Are you sure you want to reboot the system? This will restart the application.',
                      style: const TextStyle(
                        fontSize: 16,
                        color: Colors.black87,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  
                  const SizedBox(height: 24),
                  
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            InactivityService().reset();
                            Navigator.pop(context);
                            Navigator.pop(parentContext);
                            _performReboot();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            elevation: 5,
                            shadowColor: Colors.red.withOpacity(0.5),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            AppLocalizations.of(context)?.translate('reboot') ?? 'Reboot',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              
              Positioned(
                top: 0,
                right: 0,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      InactivityService().reset();
                      Navigator.pop(context);
                      if (_isDisposed || !mounted) return;
                      setState(() {
                        _isRemovalDialogShowing = false;
                      });
                    },
                    borderRadius: BorderRadius.circular(25),
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(25),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.4),
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 30,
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

void _performReboot() async {
 //log.log(AppLocalizations.of(context)?.translate('system_rebooting') ?? 'System rebooting...', level: LogLevel.info);
  
  // Show loading dialog
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: '',
    barrierColor: Colors.black87,
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, animation, secondaryAnimation) {
      return WillPopScope(
        onWillPop: () async => false,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(int.parse('0xFF1976D2')),
                  Color(int.parse('0xFF0D47A1')),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 60,
                  height: 60,
                  child: CircularProgressIndicator(
                    strokeWidth: 5,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  AppLocalizations.of(context)?.translate('rebooting') ?? 'Rebooting...',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(context)?.translate('please_wait') ?? 'Please wait',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white.withOpacity(0.8),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  
  // Wait a moment then restart the app
  await Future.delayed(const Duration(seconds: 2));
  await rebootSystem();
  
  if (mounted && !_isDisposed) {
    setState(() {
      _isRemovalDialogShowing = false;
    });
    _startWeightPolling();
    _focusBarcodeField();
  }
}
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
void _onBarcodeSubmitted(String barcode) async {
  _barcodeController.clear();
  
  if (adIsShowing) {
    print("InvoiceList scan → closing ad via global controller");
    closeAdOverlay();
    await Future.delayed(const Duration(milliseconds: 100));
  }
  
  // ✅ ROUTE BARCODE BASED ON CONTEXT
  switch (_currentBarcodeContext) {
    case BarcodeContext.loyaltyScanning:
      await _handleLoyaltyBarcode(barcode);
      break;
      
    case BarcodeContext.removalDialog:
      _handleRemovalDialogBarcode(barcode);
      break;
      
    case BarcodeContext.searchDialog:
      _closeAllDialogsAndProcessBarcode(barcode);
      break;
      
    case BarcodeContext.couponScanning:
      await _handleCouponBarcode(barcode);
      break;
      
    case BarcodeContext.managerOverride:
    case BarcodeContext.productScanning:
    default:
      // Handle manager barcodes first
      String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
      if (cleanedBarcode.startsWith('999')) {
        await _handleManagerBarcode(barcode);
        break;
      }
      
      // Regular product scanning
      if (_isNonPluPopupOpen) {
        _handleBarcodeInNonPluPopup(barcode);
      } else {
        await _handleProductBarcode(barcode);
      }
      break;
  }
  
  // ✅ Always restore focus after handling
  _ensureBarcodeFieldFocus();
}
/// Ensures the correct barcode field has focus based on current context
void _ensureBarcodeFieldFocus() {
  if (!mounted || _isDisposed) return;
  
  // Priority 1: Dialog barcode field (if removal dialog is showing)
  if (_isRemovalDialogShowing && _dialogBarcodeFocusNode != null) {
    if (!_dialogBarcodeFocusNode.hasFocus) {
      _dialogBarcodeFocusNode.requestFocus();
    }
    return;
  }
  
  // Priority 2: Main barcode field (default)
  if (!_barcodeFocusNode.hasFocus) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isDisposed && !_barcodeFocusNode.hasFocus) {
        FocusScope.of(context).requestFocus(_barcodeFocusNode);
      }
    });
  }
}
// ========================================
// BARCODE HANDLERS
// ========================================

/// Handle loyalty/customer barcode
Future<void> _handleLoyaltyBarcode(String barcode) async {
  final cleanBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  
  final customer = await widget.apiService.fetchCustomer(
    loyaltyCode: cleanBarcode.length > 10 ? cleanBarcode : null,
    cellNo: cleanBarcode.length == 10 ? cleanBarcode : null,
  );
  
  if (customer != null && mounted) {
    
    setState(() {
      globals.customerInfo = customer;
     
      _currentBarcodeContext = BarcodeContext.productScanning; // ✅ Reset
      _isLoyaltyScanMode = false;
    });
    // loyaltyNo=globals.customerInfo?['loyaltyCode'];
    // Close dialog if open
    if (Navigator.canPop(context)) {
      Navigator.pop(context, customer);
    }
    
    _recalculateProductPrices();
    _updateTotal();
    _showCustomerInfoDialog();
  } else {
    _playAudio('customer_not_found_audio');
    _showMessage(AppLocalizations.of(context)?.translate('customer_not_found') ?? '', isError: false);
  }
}

/// Handle manager barcode
Future<void> _handleManagerBarcode(String barcode) async {
  final cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  
  if (!cleanedBarcode.startsWith('999')) {
    return; // Not a manager barcode
  }
  
  final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);
  
  if (managerData != null) {
    setState(() {
      _currentBarcodeContext = BarcodeContext.productScanning; // ✅ Reset
    });
    
    final int managerCode = managerData['code'] ?? 0;
    if (managerCode == 1) {
      _showManagerSettingsDialog();
    } else if (managerCode == 2) {
      _showManagerOverrideDialog();
    }
  } else {
    _showMessage('Invalid manager barcode', isError: false);
  }
}

/// Handle product barcode (your existing logic)
Future<void> _handleProductBarcode(String barcode) async {
  // ✅ Your existing _onBarcodeSubmitted logic (product scanning part)
  // Copy the logic from your current _onBarcodeSubmitted starting from:
  // "if (_isLoyaltyScanMode) { ... }"
  // down to the product/coupon handling
  
  if (_isValidating || _isProductAddCooldown) {
    if (_isProductAddCooldown) {
      _showCooldownMessage();
    }
    _focusBarcodeField();
    return;
  }

  String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  
  if (cleanedBarcode.isEmpty) {
    setState(() => _isScanning = false);
    if (_isDialogShowing) {
      debugPrint('Dialog already showing, ignoring new scan');
      return;
    }

    _isDialogShowing = true;
    await showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.5),
      builder: (BuildContext context) {
        Future.delayed(Duration(seconds: 3), () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
            InactivityService().reset();
            _focusBarcodeField();
          }
        });

        return Dialog(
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.red.withOpacity(0.4),
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    Icons.error_outline,
                    color: Colors.red.shade300,
                    size: 60,
                  ),
                ),

                const SizedBox(height: 30),

                // Title
                Text(
                  AppLocalizations.of(context)?.translate('invalid_barcode') ?? 
                  'Invalid Barcode',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 25),

                // Message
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
                      // Barcode error icon
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.barcode_reader,
                              color: Colors.red.shade300,
                              size: 28,
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              Icons.close,
                              color: Colors.red.shade300,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                      
                      const SizedBox(height: 20),
                      
                      // Message text
                      Text(
                        AppLocalizations.of(context)?.translate('barcode_no_valid_numeric_data') ?? 
                        'The scanned barcode contains no valid numeric data.',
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

                const SizedBox(height: 25),

                // Help hint
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.blue.withOpacity(0.3),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lightbulb_outline,
                        color: Colors.blue.shade300,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          AppLocalizations.of(context)?.translate('try_scanning_again') ?? 
                          'Please try scanning the barcode again',
                          style: TextStyle(
                            color: Colors.blue.shade200,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

               /* const SizedBox(height: 25),

                // Auto-close indicator
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white.withOpacity(0.7),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        AppLocalizations.of(context)?.translate('auto_closing') ?? 
                        'Auto closing in 3 seconds...',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),*/
              ],
            ),
          ),
        );
      },
    );
    _isDialogShowing = false;
    return;
  }

  try {
    setState(() => _isScanning = true);

    final coupon = await dbHelper.getCouponByBarcode(cleanedBarcode);

    if (_isDisposed || !mounted) return;

    if (coupon != null) {
      if (globals.customerInfo == null) {
        _applyCoupon(coupon);
        _updateTotal();
      } else {
        _showMessage('Coupon barcodes are ignored when customer is logged in.', isError: false);
      }
      _focusBarcodeField();
    } else {
      final product = await dbHelper.getProductByBarcode(cleanedBarcode);

      if (product != null) {
        double couponPrice = product['couponPrice'] ?? 0.0;
        double loyalty = product['loyaltyPrice'] ?? 0.0;
        couponPriceOrigin = product['couponPrice'];
        
        if (globals.customerInfo == null) {
          couponPrice = 0.0;
          loyalty = 0.0;
        }
        
        product['couponPrice'] = couponPrice;
        product['loyaltyPrice'] = loyalty;
        product['finalPrice'] = _calculateFinalPrice(
          product['total'] ?? 0.0,
          product['price'] ?? 0.0,
          product['discountPrice'] ?? 0.0,
          couponPrice,
          loyalty,
          product['isPlu'] ?? false,
          product['isPerEach'] ?? false,
        );
        
        int quantity = product['quantity'] ?? 1;
        product['total'] = product['finalPrice'] * quantity;
        _showProductInfoPopup(product);
      } else {
        if (_isDialogShowing) {
          debugPrint('Dialog already showing, ignoring new scan');
          return;
        }

        _isDialogShowing = true;
        await showDialog(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black.withOpacity(0.5),
          builder: (BuildContext context) {
            Future.delayed(Duration(seconds: 3), () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            });

            return Dialog(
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Icon
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.2),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.orange.withOpacity(0.4),
                          width: 2,
                        ),
                      ),
                      child: Icon(
                        Icons.search_off,
                        color: Colors.orange.shade300,
                        size: 60,
                      ),
                    ),

                    const SizedBox(height: 30),

                    // Title
                    Text(
                      AppLocalizations.of(context)?.translate('product_not_found') ?? 
                      'Product Not Found',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 25),

                    // Message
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
                          // Database icon
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.orange.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.storage_outlined,
                                  color: Colors.orange.shade300,
                                  size: 28,
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.help_outline,
                                  color: Colors.orange.shade300,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Message text
                          Text(
                            AppLocalizations.of(context)?.translate('barcode_not_in_database_message')
                                ?.replaceAll('{barcode}', cleanedBarcode) ?? 
                            "Barcode $cleanedBarcode not in database",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                              height: 1.5,
                            ),
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 15),

                          // Barcode display
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.orange.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.orange.withOpacity(0.3),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.qr_code,
                                  color: Colors.orange.shade300,
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  cleanedBarcode,
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.9),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    fontFamily: 'monospace',
                                    letterSpacing: 2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    /*const SizedBox(height: 25),

                    // Info message
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.amber.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.support_agent,
                            color: Colors.amber.shade300,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(context)?.translate('contact_support_to_add') ?? 
                              'Contact support to add this product',
                              style: TextStyle(
                                color: Colors.amber.shade200,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 25),

                    // Auto-close indicator
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white.withOpacity(0.7),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            AppLocalizations.of(context)?.translate('auto_closing') ?? 
                            'Auto closing in 3 seconds...',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.7),
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),*/
                  ],
                ),
              ),
            );
          },
        );
        _isDialogShowing = false;
      }
    }
  } catch (e) {
    if (!mounted || _isDisposed) return;
    _showMessage('Failed to process barcode', isError: true);
  } finally {
    if (mounted && !_isDisposed) {
      setState(() => _isScanning = false);
      _focusBarcodeField();
    }
  }
}

/// Handle removal dialog barcode
void _handleRemovalDialogBarcode(String barcode) {
  _processBarcodeForRemoval(barcode, setState, _dialogBarcodeFocusNode);
}

/// Handle coupon barcode
Future<void> _handleCouponBarcode(String barcode) async {
  // Coupon validation logic is handled in _promptForCouponBarcode dialog
  // This is just a placeholder for context reset
  setState(() {
    _currentBarcodeContext = BarcodeContext.productScanning;
  });
}


 /*void _onBarcodeSubmitted1(String barcode) async {
  _barcodeController.clear();
  if (adIsShowing) {
    print("InvoiceList scan → closing ad via global controller");
    closeAdOverlay();
    await Future.delayed(const Duration(milliseconds: 100));
  }
  if (_isLoyaltyScanMode) {
    widget.apiService.fetchCustomer(loyaltyCode: barcode).then((customer) {
      setState(() {
        _isLoyaltyScanMode = false;
      });
      if (customer != null && mounted) {
        globals.customerInfo = customer;
        Navigator.of(context).pop();
        _showCustomerInfoDialog();
        _recalculateProductPrices();
        _updateTotal();
       //log.log(AppLocalizations.of(context)?.translate('customer_info_updated_from_barcode') ?? 'Customer info updated from barcode: $customer', level: LogLevel.debug);
      } else {
        _playAudio('customer_not_found_audio');
        _showMessage(
             AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Invalid loyalty code', isError: false,
            );
        
      }
    });
    return;
  }

  // ✅ Allow manager barcode even during validation if product popup is showing
  if (_isValidating || _isProductAddCooldown) {
    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
    bool isManagerBarcode = cleanedBarcode.startsWith('999');
    
    if (!isManagerBarcode) {
     /*log.log(
        AppLocalizations.of(context)?.translate('scan_ignored_validation_cooldown') ?? 'Scan ignored: validating=$_isValidating, cooldown=$_isProductAddCooldown, barcode=$barcode',
        level: LogLevel.warning,
      );*/
      if (_isProductAddCooldown) {
        _showCooldownMessage();
      }
      _focusBarcodeField();
      return;
    }
  }

  String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  
  // Check if it's a manager barcode (starts with 999)
  bool isManagerBarcode = cleanedBarcode.startsWith('999');
  if (isManagerBarcode) {
   //log.log(AppLocalizations.of(context)?.translate('manager_barcode_detected') ?? 'Manager barcode detected: $cleanedBarcode', level: LogLevel.info);
    
    // Validate manager barcode from database and get the code
    final managerData = await dbHelper.getManagerByBarcode(cleanedBarcode);
    
    if (managerData != null) {
      final int managerCode = managerData['code'] ?? 0;
      
      // Determine which manager dialog to show based on code field
      if (managerCode == 1) {
        // Code 1 = Settings Dialog
       //log.log(AppLocalizations.of(context)?.translate('manager_settings_barcode') ?? 'Manager settings barcode (code=1): $cleanedBarcode', level: LogLevel.info);
        _showManagerSettingsDialog();
      } else if (managerCode == 2) {
            // Code 2 = Override Dialog
           //log.log(AppLocalizations.of(context)?.translate('manager_override_barcode') ?? 'Manager override barcode (code=2): $cleanedBarcode', level: LogLevel.info);
            
            // ✅ If product popup is showing, close it WITHOUT adding to basket
            if (_showProductPopup && _currentScannedProduct != null) {
             //log.log('Product popup is showing, closing it without adding to basket', level: LogLevel.info);
              
              // Stop weight validation
              _stopWeightPolling();
              
              // Close the product popup WITHOUT adding the product
              if (mounted) {
                setState(() {
                  _showProductPopup = false;
                  _isValidating = false;
                  _currentScannedProduct = null; // Clear the current product
                  _isProductAddCooldown = false; // Clear cooldown flag
                });
              }
              
              // Wait for UI to fully update
              await Future.delayed(const Duration(milliseconds: 300));
            }
            
            // Ensure we're mounted before showing the dialog
            if (!mounted) return;
            
            _showManagerOverrideDialog();
          }else {
        // Unknown code type
       //log.log(AppLocalizations.of(context)?.translate('unknown_manager_code') ?? 'Unknown manager code: $managerCode', level: LogLevel.warning);
        _showMessage(
            AppLocalizations.of(context)?.translate('unknown_manager_type') ?? 'Unknown manager barcode type', isError: false,
            );
        
        _focusBarcodeField();
      }
    } else {
      // Manager barcode not found in database or wrong store
     //log.log(AppLocalizations.of(context)?.translate('invalid_manager_barcode_log') ?? 'Invalid manager barcode or wrong store: $cleanedBarcode', level: LogLevel.warning);
      _showMessage(
            AppLocalizations.of(context)?.translate('invalid_manager_barcode') ?? 'Invalid manager barcode', isError: false,
            );
      
      _focusBarcodeField();
    }
    return;
  }
  
  if (cleanedBarcode.isEmpty) {

    setState(() => _isScanning = false);
    if (_isDialogShowing) {
      debugPrint('Dialog already showing, ignoring new scan');
      return;
    }

    _isDialogShowing = true;
     await showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (BuildContext context) {
          Future.delayed(Duration(seconds: 3), () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              InactivityService().reset();
              _focusBarcodeField();
            }
          });

          return Dialog(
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Icon
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.2),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.red.withOpacity(0.4),
                        width: 2,
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_2,
                          color: Colors.red.shade300,
                          size: 60,
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.red.shade400,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Title
                  Text(
                    AppLocalizations.of(context)?.translate('invalid_barcode') ?? 
                    'Invalid Barcode',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 25),

                  // Message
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
                        // Invalid data icon
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.numbers,
                                color: Colors.red.shade300,
                                size: 28,
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.block,
                                color: Colors.red.shade300,
                                size: 22,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Message text
                        Text(
                          AppLocalizations.of(context)?.translate('barcode_no_valid_numeric_data') ?? 
                          'The scanned barcode contains no valid numeric data.',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 15),

                        // Visual indicator of invalid data
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.red.withOpacity(0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.text_fields,
                                color: Colors.red.shade300,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '# ? ! @',
                                style: TextStyle(
                                  color: Colors.red.shade200,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: 'monospace',
                                  letterSpacing: 3,
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: Colors.red.shade300,
                                  decorationThickness: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.arrow_forward,
                                color: Colors.white.withOpacity(0.5),
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '123456',
                                style: TextStyle(
                                  color: Colors.green.shade300,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: 'monospace',
                                  letterSpacing: 2,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.check_circle_outline,
                                color: Colors.green.shade300,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 25),

                  // Help hint
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.blue.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.replay,
                          color: Colors.blue.shade300,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            AppLocalizations.of(context)?.translate('try_scanning_again') ?? 
                            'Please try scanning the barcode again',
                            style: TextStyle(
                              color: Colors.blue.shade200,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 25),

                  // Auto-close indicator
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white.withOpacity(0.7),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          AppLocalizations.of(context)?.translate('auto_closing') ?? 
                          'Auto closing in 3 seconds...',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      );
      _isDialogShowing = false;
    return;
  }

  try {
    setState(() => _isScanning = true);

   //log.log(AppLocalizations.of(context)?.translate('processing_barcode') ?? 'Processing barcode: $cleanedBarcode', level: LogLevel.debug);

    final coupon = await dbHelper.getCouponByBarcode(cleanedBarcode);

    if (_isDisposed || !mounted) {
     //log.log(AppLocalizations.of(context)?.translate('aborted_disposed_unmounted') ?? 'Aborted: disposed or unmounted', level: LogLevel.warning);
      return;
    }

    if (coupon != null) {
      if (globals.customerInfo == null) {
        _applyCoupon(coupon);
        _updateTotal();
      } else {
        _showMessage(
            AppLocalizations.of(context)?.translate('coupon_ignored_customer_exists') ??
                  'Coupon barcodes are ignored when customer is logged in.', isError: false,
            );
        
      }
      _focusBarcodeField();
    } else {
      final product = await dbHelper.getProductByBarcode(cleanedBarcode);

      if (product != null) {
          double coupon = product['couponPrice'] ?? 0.0;
          double loyalty = product['loyaltyPrice'] ?? 0.0;
          couponPriceOrigin = product['couponPrice'];
          if (globals.customerInfo == null) {
            coupon = 0.0;
            loyalty = 0.0;
          }
          product['couponPrice'] = coupon;
          product['loyaltyPrice'] = loyalty;
         
          product['finalPrice'] = _calculateFinalPrice(
            product['total'] ?? 0.0,
            product['price'] ?? 0.0,
            product['discountPrice'] ?? 0.0,
            coupon,
            loyalty,
            product['isPlu'] ?? false,
            product['isPerEach'] ?? false,
          );
        int quantity = product['quantity'] ?? 1;
        product['total'] = product['finalPrice'] * quantity;
        _showProductInfoPopup(product);
      } else {
        if (_isDialogShowing) {
          debugPrint('Dialog already showing, ignoring new scan');
          return;
        }

        _isDialogShowing = true;
        await showDialog(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black.withOpacity(0.5),
          builder: (BuildContext context) {
            // Auto-close after 3 seconds
            Future.delayed(Duration(seconds: 3), () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            });

            return Dialog(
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Icon
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.2),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.orange.withOpacity(0.4),
                          width: 2,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            color: Colors.orange.shade300,
                            size: 60,
                          ),
                          Positioned(
                            right: -5,
                            bottom: -5,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.orange.shade400,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.3),
                                  width: 2,
                                ),
                              ),
                              child: Icon(
                                Icons.question_mark,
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
                      AppLocalizations.of(context)?.translate('product_not_found') ?? 
                      'Product Not Found',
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
                          // Database search icon
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.orange.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.storage_outlined,
                                  color: Colors.orange.shade300,
                                  size: 26,
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.search_off,
                                  color: Colors.orange.shade300,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Message text
                          Text(
                            AppLocalizations.of(context)?.translate('barcode_not_in_database_message')
                                ?.replaceAll('{barcode}', cleanedBarcode) ?? 
                            "Barcode $cleanedBarcode not in database",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                              height: 1.5,
                            ),
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 20),

                          // Barcode display
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                            decoration: BoxDecoration(
                              color: Colors.orange.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.orange.withOpacity(0.3),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Icon(
                                    Icons.qr_code_scanner,
                                    color: Colors.orange.shade300,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  cleanedBarcode,
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.95),
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: 'monospace',
                                    letterSpacing: 3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                   /*const SizedBox(height: 25),

                    // Info/Help message
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.amber.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.support_agent_outlined,
                            color: Colors.amber.shade300,
                            size: 24,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(context)?.translate('contact_support_add_product') ?? 
                              'Please contact support to add this product',
                              style: TextStyle(
                                color: Colors.amber.shade200,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 25),

                    // Auto-close indicator
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white.withOpacity(0.7),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            AppLocalizations.of(context)?.translate('auto_closing') ?? 
                            'Auto closing in 3 seconds...',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.7),
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),*/
                  ],
                ),
              ),
            );
          },
        );
        _isDialogShowing = false;
      }
    }
  } catch (e) {
    if (!mounted || _isDisposed) return;
    
   //log.log(AppLocalizations.of(context)?.translate('error_processing_barcode') ?? 'Error processing barcode $cleanedBarcode: $e', level: LogLevel.error);
    await showDialog(
        context: context,
        barrierDismissible: false,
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
                  children: [
                    // Close button spacing
                    const SizedBox(height: 10),

                    // Icon
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.2),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.red.withOpacity(0.4),
                          width: 2,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            Icons.qr_code_scanner,
                            color: Colors.red.shade300,
                            size: 60,
                          ),
                          Positioned(
                            right: -5,
                            bottom: -5,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.red.shade500,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.3),
                                  width: 2,
                                ),
                              ),
                              child: Icon(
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
                      AppLocalizations.of(context)?.translate('error') ?? 'Error',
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
                          // Error type icon
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.wifi_off,
                                  color: Colors.red.shade300,
                                  size: 24,
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.sync_problem,
                                  color: Colors.red.shade300,
                                  size: 24,
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Message text
                          Text(
                            AppLocalizations.of(context)?.translate('failed_to_check_barcode') ?? 
                            'Failed to check barcode',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                              height: 1.5,
                            ),
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 15),

                          // Error details
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.red.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.red.withOpacity(0.3),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.bug_report_outlined,
                                  color: Colors.red.shade300,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    e.toString(),
                                    style: TextStyle(
                                      color: Colors.red.shade200,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w400,
                                      fontFamily: 'monospace',
                                    ),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 25),

                    // Help/Retry hint
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.amber.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lightbulb_outline,
                            color: Colors.amber.shade300,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(context)?.translate('try_again_or_contact_support') ?? 
                              'Please try again or contact support',
                              style: TextStyle(
                                color: Colors.amber.shade200,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 30),

                    // Close Button
                    GestureDetector(
                      onTap: () {
                        InactivityService().reset();
                        Navigator.pop(context);
                        _focusBarcodeField();
                      },
                      child: Container(
                        width: double.infinity,
                        height: 60,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: LinearGradient(
                            colors: [
                              Colors.grey.shade500,
                              Colors.grey.shade700,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.3),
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
                                Icons.close,
                                color: Colors.white,
                                size: 24,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context)?.translate('close') ?? 'Close',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),
                  ],
                ),

                // Top right close button (X)
                Positioned(
                  top: 0,
                  right: 0,
                  child: GestureDetector(
                    onTap: () {
                      InactivityService().reset();
                      Navigator.pop(context);
                      _focusBarcodeField();
                    },
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.15),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withOpacity(0.3),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.2),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    
    
  } finally {
    if (mounted && !_isDisposed) {
      setState(() => _isScanning = false);
      _focusBarcodeField();
    }
  }
}*/

void _focusBarcodeField() {
  if (_isDisposed || !mounted) return;
   _barcodeFocusNode.requestFocus();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_isDisposed || !mounted) return;
    try {
      if (!_barcodeFocusNode.hasFocus) {
        FocusScope.of(context).requestFocus(_barcodeFocusNode);
      }
    } catch (e) {
     //log.log(AppLocalizations.of(context)?.translate('error_focusing_barcode_field') ?? 'Error focusing barcode field: $e', level: LogLevel.error);
    }
  });
}

Widget _buildBarcodeField() {
  return SizedBox(
    width: 0,
    height: 0,
    child: TextField(
      controller: _barcodeController,
      focusNode: _barcodeFocusNode,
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
       //log.log(AppLocalizations.of(context)?.translate('barcode_submitted') ?? 'Barcode submitted: ' + barcode, level: LogLevel.debug);
        
        // Check if non-PLU popup is open
        if (_isNonPluPopupOpen) {
         //log.log(AppLocalizations.of(context)?.translate('barcode_scanned_non_plu_popup_open') ?? 'Barcode scanned while non-PLU popup is open: $barcode', level: LogLevel.debug);
          _handleBarcodeInNonPluPopup(barcode);
        } else if (_isSearchDialogOpen) {
         //log.log(AppLocalizations.of(context)?.translate('barcode_scanned_search_dialog_open') ?? 'Barcode scanned while search dialog is open: $barcode', level: LogLevel.debug);
          _closeAllDialogsAndProcessBarcode(barcode);
        } else {
                   //log.log(AppLocalizations.of(context)?.translate('normal_barcode_processing') ?? 'Normal barcode processing: $barcode', level: LogLevel.debug);
          _onBarcodeSubmitted(barcode);
        }
      },
      onTap: () {
        InactivityService().reset();
       //log.log(AppLocalizations.of(context)?.translate('inactivity_timer_reset_barcode_tap') ?? 'Inactivity timer reset due to barcode field tap', level: LogLevel.debug);
      },
    ),
  );
}

void _handleBarcodeInNonPluPopup(String barcode) {
 //log.log(AppLocalizations.of(context)?.translate('handling_barcode_non_plu_popup') ?? 'Handling barcode in non-PLU popup: $barcode', level: LogLevel.debug);
  
  // Close the non-PLU popup
  if (_isNonPluPopupOpen) {
    Navigator.of(context).pop();
    setState(() {
      _isNonPluPopupOpen = false;
    });
  }
  
  // Close search dialog if it's open
  if (_isSearchDialogOpen) {
    Navigator.of(context).pop();
    setState(() {
      _isSearchDialogOpen = false;
      _showKeyboard = false;
    });
  }
  
  // Process the barcode after dialogs are closed
  WidgetsBinding.instance.addPostFrameCallback((_) {
   //log.log(AppLocalizations.of(context)?.translate('processing_barcode_after_closing_non_plu') ?? 'Processing barcode after closing non-PLU popup: $barcode', level: LogLevel.debug);
    _onBarcodeSubmitted(barcode);
  });
}

void _closeAllDialogsAndProcessBarcode(String barcode) {
 //log.log(AppLocalizations.of(context)?.translate('closing_all_dialogs_processing_barcode') ?? 'Closing all dialogs and processing barcode: $barcode', level: LogLevel.debug);
  
  if (_isNonPluPopupOpen) {
   //log.log(AppLocalizations.of(context)?.translate('closing_non_plu_popup') ?? 'Closing non-PLU popup', level: LogLevel.debug);
    Navigator.of(context).pop();
    setState(() {
      _isNonPluPopupOpen = false;
    });
  }
  
  if (_isSearchDialogOpen) {
   //log.log(AppLocalizations.of(context)?.translate('closing_search_dialog') ?? 'Closing search dialog', level: LogLevel.debug);
    Navigator.of(context).pop();
    setState(() {
      _isSearchDialogOpen = false;
      _showKeyboard = false;
    });
  }
  
  WidgetsBinding.instance.addPostFrameCallback((_) {
   //log.log(AppLocalizations.of(context)?.translate('processing_barcode_after_dialog_closure') ?? 'Processing barcode after dialog closure: $barcode', level: LogLevel.debug);
    _onBarcodeSubmitted(barcode);
  });
}

bool _showDetails = false; // Add this as a class variable

Widget _buildProductInfoPopup() {
  final product = _currentScannedProduct!;
  final image = product['image'];
  
  return Positioned(
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    child: Stack(
      children: [
         Container(color: ThemeManager.instance.getColor('ProductInfoPopup.container.background.color')?.withOpacity(
          ThemeManager.instance.getOpacity('ProductInfoPopup.container.background.opacity') ?? 0.6
        ) ?? Colors.black.withOpacity(0.6)),
        Center(
          child: Material(
            elevation: ThemeManager.instance.getElevation('ProductInfoPopup.container.productCard.elevation') ?? 8,
            borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
            child: Container(
              width: MediaQuery.of(context).size.width * 0.85,
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
              ),
              child: Column(
                children: [
                  // Product Name Section
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade600,
                    ),
                    child: Text(
                      product['name'] ?? (AppLocalizations.of(context)?.translate('product_details') ?? 'Product Details'),
                      style: TextStyle(
                        fontSize: ThemeManager.instance.getFontSize('ProductInfoPopup.container.mainTitle.fontSize') ?? 50,
                        fontWeight: ThemeManager.instance.getFontWeight('ProductInfoPopup.container.mainTitle.fontWeight') ?? FontWeight.bold,
                        color: ThemeManager.instance.getColor('ProductInfoPopup.container.mainTitle.color') ?? Colors.white,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  
                  // Gray line separator
                  Container(
                    height: 1,
                    width: double.infinity,
                    color: ThemeManager.instance.getColor('ProductInfoPopup.container.separator.background.color')?.withOpacity(0.3) ?? Colors.grey.shade300,
                  ),
                  
                  // Main content area with sliding animation
                  Expanded(
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 10000),
                        transitionBuilder: (Widget child, Animation<double> animation) {
                          final offsetAnimation = Tween<Offset>(
                            begin: _showDetails ? const Offset(-1.0, 0.0) : const Offset(1.0, 0.0),
                            end: Offset.zero,
                          ).animate(animation);
                          
                          return SlideTransition(
                            position: offsetAnimation,
                            child: child,
                          );
                        },
                        child: _showDetails 
                            ? _buildDetailsView(product)
                            : _buildMainView(product, image),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildMainView(Map<String, dynamic> product, String? image) {
  return Row(
    key: const ValueKey('main_view'),
    children: [
      // Right part - Price Information (moved to left)
      Expanded(
        flex: 2,
        child: Container(
          padding: const EdgeInsets.all(25),
          child: Column(
            children: [
              // Top part - Price and Savings
              Expanded(
                flex: 1,
                child: Row(
                  children: [
                    // Price section
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            AppLocalizations.of(context)?.translate('price') ?? 'Price',
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '\$${(product['price'] ?? 0.0).toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 80,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Vertical separator
                    Container(
                      width: 1,
                      height: 350,
                      color: Colors.grey.shade300,
                    ),
                    // Savings section
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            AppLocalizations.of(context)?.translate('saving') ?? 'Saving',
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '\$${((product['price'] ?? 0.0) - (product['finalPrice'] ?? 0.0)).toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 80,
                              fontWeight: FontWeight.bold,
                              color: Colors.green.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              
              // Bottom part - Final Price with timer
              Expanded(
                flex: 1,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        AppLocalizations.of(context)?.translate('final_price') ?? 'Final Price',
                        style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '\$${(product['finalPrice'] ?? 0.0).toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 200,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                     /* const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)?.translate('final_price_timer_message') ?? 'Final Price will Apply after 10S, Please drop product in Cart before 10S',
                        style: TextStyle(
                          fontSize: 25,
                          color: Colors.grey.shade600,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),*/
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      
      // Left part - Image and Buttons (moved to right)
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Product Image
              Container(
                height: 600,
                width: 500,
                decoration: BoxDecoration(
                  image: image != null && image.isNotEmpty
                      ? DecorationImage(
                          image: FileImage(File(image)),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: image == null || image.isEmpty
                    ? Icon(
                        Icons.image,
                        size: ThemeManager.instance.getIconSize('ProductInfoPopup.container.left.image.icon.size') ?? 80,
                        color: ThemeManager.instance.getColor('ProductInfoPopup.container.left.image.icon.color') ?? Colors.grey,
                      )
                    : null,
              ),
              
              const SizedBox(height: 20),
              
              // Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Cancel Button
                  ElevatedButton(
                    onPressed: () {
                      InactivityService().reset();
                      setState(() {
                        _showProductPopup = false;
                        _currentScannedProduct = null;
                        _showDetails = false;
                        _stopWeightValidation();
                        //_startWeightPolling();
                      });
                     //log.log(AppLocalizations.of(context)?.translate('product_popup_dismissed_cancel') ?? "Product popup dismissed via Cancel button", level: LogLevel.info);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey.shade600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  
                  // Details Button
                  ElevatedButton(
                    onPressed: () {
                      InactivityService().reset();
                      setState(() {
                        _showDetails = true;
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue.shade600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      AppLocalizations.of(context)?.translate('details') ?? 'Details',
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.bold,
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
  );
}

Widget _buildDetailsView(Map<String, dynamic> product) {
  final image = product['image'];
  
  return Container(
    key: const ValueKey('details_view'),
    child: Row(
      children: [
        // Left part - Description and Nutrition (2/3 of popup)
        Expanded(
          flex: 2,
          child: Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Scrollable content
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Description section
                        Text(
                          AppLocalizations.of(context)?.translate('description') ?? 'Description',
                          style: TextStyle(
                            fontSize: 35,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey.shade800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          product['description'] ?? (AppLocalizations.of(context)?.translate('no_description_available') ?? 'No description available'),
                          style: TextStyle(
                            fontSize: 28,
                            color: Colors.grey.shade700,
                            height: 1.5,
                          ),
                        ),
                        
                        const SizedBox(height: 24),
                        
                        // Nutrition Information
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.7),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                ),
                                child: Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('nutrition_information') ?? 'Nutrition Information',
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('calories') ?? 'Calories',
                                product['calories']?.toString() ?? (AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'),
                                Icons.local_fire_department,
                                Colors.orange,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('protein') ?? 'Protein',
                                product['protein']?.toString() ?? (AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'),
                                Icons.fitness_center,
                                Colors.blue,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('carbohydrates') ?? 'Carbohydrates',
                                product['carbohydrates']?.toString() ?? (AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'),
                                Icons.bakery_dining,
                                Colors.amber,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('sugar') ?? 'Sugar',
                                product['sugar']?.toString() ?? (AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'),
                                Icons.cake,
                                Colors.red,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('fat') ?? 'Fat',
                                product['fat']?.toString() ?? (AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'),
                                Icons.opacity,
                                Colors.purple,
                                isLast: true,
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
        
        // Right part - Image and Back button (1/3 of popup)
        Expanded(
          flex: 1,
          child: Container(
            padding: const EdgeInsets.all(5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Product Image
                Container(
                  height: 600,
                  width: 500,
                  decoration: BoxDecoration(
                    image: image != null && image.isNotEmpty
                        ? DecorationImage(
                            image: FileImage(File(image)),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: image == null || image.isEmpty
                      ? Icon(
                          Icons.image,
                          size: ThemeManager.instance.getIconSize('ProductInfoPopup.container.left.image.icon.size') ?? 80,
                          color: ThemeManager.instance.getColor('ProductInfoPopup.container.left.image.icon.color') ?? Colors.grey,
                        )
                      : null,
                ),
                
                const SizedBox(height: 20),
                
                // Back button - styled same as Cancel and Details
                ElevatedButton(
                  onPressed: () {
                    InactivityService().reset();
                    setState(() {
                      _showDetails = false;
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    AppLocalizations.of(context)?.translate('back') ?? 'Back',
                    style: const TextStyle(
                      fontSize: 40,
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
  );
}

void _handleCheckout() async {
    print('💳 Navigating to checkout');
    
    // Stop weight polling
    _stopWeightPolling();
    
    // Reset inactivity timer
    InactivityService().reset();
     if (!mounted) return;
    _isNavigating = true;
    _weightPollingGeneration++;
    _weightValidationGeneration++;

    // Calculate totals
    //_calculateTotals();
    WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      // Switch to checkout screen
      widget.onNavigateToCheckout(
        products: List.from(_products),
        total: _total,
        taxAmount: _taxAmount,
        discountAmount: _discountAmount,
        originalPrice: _originalPrice,
        customerInfo: globals.customerInfo,
        totalWeight: _totalWeight,
      );
      }
    });
    print('✅ Switched to Checkout');
  }

// ✅ Add this method to handle return from checkout
void onReturnFromCheckout({bool? shouldTriggerLogin}) async {
  print('🔙 Returned from checkout');
  
  // ✅ Check if user wants to login
  if (shouldTriggerLogin == true) {
    print('🔐 Login triggered from checkout page');
    
    // Trigger customer login
    await _triggerCustomerLoginFromCheckout();
    
    // Don't restart weight polling yet
    return;
  }

  // When user returns from checkout normally, restart weight polling
  if (!_isDisposed && mounted && !_isNavigating) {
    print('🔄 Restarting weight polling');
    
    // Reset the paused flag
    setState(() {
      _isWeightPollingPaused = false;
      _isNavigating = false; // Reset navigation flag
    });
    
    // Small delay to ensure page is fully visible and stable
    await Future.delayed(const Duration(milliseconds: 100));
    
    // Restart weight polling
    if (!_isDisposed && mounted) {
      _startWeightPolling();
      print('✅ Weight polling restarted successfully');
    }
  }
}

// ✅ Add this new method to handle login triggered from checkout
// ✅ Trigger customer login from checkout
Future<void> _triggerCustomerLoginFromCheckout() async {
  print('🔐 _triggerCustomerLoginFromCheckout called');
  
  if (!mounted || _isDisposed) {
    print('⚠️ Cannot show login - disposed or not mounted');
    return;
  }
  
  try {
    // Show customer login dialog
    print('📱 Showing customer login dialog...');
    
    // ✅ Pass required parameters
    final result = await _promptForCustomerInfo(context, false);
    
    print('   Login result: $result');
    
    // ✅ If login successful, go back to checkout with customer info
    if (result != null) {
      setState(() {
        globals.customerInfo = result;
        _recalculateProductPrices();
        
        //_updateTotal();
      });
      //await _recalculateProductPrices();
      await _calculateTotal_for_profile();
      
      print('✅ Customer info updated: ${result['name']}');
      
      // ✅ Navigate back to checkout with updated info
      print('🔄 Navigating back to checkout with customer info...');
      
      // Stop weight polling before going to checkout
      _stopWeightPolling();
      _isNavigating = true;
      //_weightPollingGeneration++;
      //_weightValidationGeneration++;
      
      // Calculate totals again (may have changed with customer discounts)
      
      
      // Navigate back to checkout
      widget.onNavigateToCheckout(
        products: List.from(_products),
        total: _total,
        taxAmount: _taxAmount,
        discountAmount: _discountAmount,
        originalPrice: _originalPrice,
        customerInfo: result, // ✅ Pass updated customer info
        totalWeight: _totalWeight,
      );
      
      print('✅ Returned to checkout with customer info');
    } else {
      print('⚠️ Login cancelled or failed');
      
      // Login cancelled - restart weight polling
      if (mounted && !_isDisposed) {
        setState(() {
          _isNavigating = false;
          _isWeightPollingPaused = false;
        });
        
        await Future.delayed(Duration(milliseconds: 100));
        
        if (mounted && widget.isActive) {
          _startWeightPolling();
          print('✅ Weight polling restarted after cancelled login');
        }
      }
    }
  } catch (e) {
    print('❌ Error in login process: $e');
    
    // Even if error, reset state
    if (mounted && !_isDisposed) {
      setState(() {
        _isNavigating = false;
        _isWeightPollingPaused = false;
      });
      
      if (widget.isActive) {
        _startWeightPolling();
      }
    }
  }
}

 double subtotal = 0;
 double taxFromDatabase=0.0;
void _calculateTotal() async{
  if (_isDisposed || !mounted) return;

  subtotal = 0;
  _discountAmount = 0;
  _taxAmount = 0;
  _originalPrice=0;
  final cartSerialNumber = await dbHelper.getRaspberryPiSerial();
  Map<String, dynamic> storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber!) ?? {};
  final  taxFromDatabase=storeDetails['tax'];
  for (var product in _products) {
    final price = product['price'] ?? 0.0;
    final totalPricePluBeforeDiscount = product['totalPricePluBeforeDiscount'];
    final quantity = product['quantity'] ?? 1;
    final quantityplu = product['quantityplu'] ?? 1;
    final taxDatabase = product['tax'] ?? 0;
    final isPlu = product['isPlu'] ?? false;
    final isPerEach = product['isPerEach'] ?? false;
    final total = product['total'] ?? 0;
    final weight = product['weight'] ?? 0;
    final couponPrice=product['couponPrice'] ?? 0.0;
    final loyaltyPrice=product['loyaltyPrice'] ?? 0.0;
    final discountPrice=product['discountPrice'] ?? 0.0;
    double productTotal=0.0;
    if(isPlu)
    { 
      if(isPerEach)
      {
        _discountAmount += quantityplu * (discountPrice+couponPrice+loyaltyPrice);
        productTotal=quantityplu*(price-discountPrice-couponPrice-loyaltyPrice);
      }else
      {
         if(mainglobals.weightUnitCode == 2)
           {
            double kg = double.parse(weight.toStringAsFixed(3));
            double totalPounds = kg * WeightConverter.kgToPoundsFactor;
            productTotal=totalPounds* (price-discountPrice-couponPrice-loyaltyPrice);
            _discountAmount += totalPounds * (discountPrice+couponPrice+loyaltyPrice);
             
           }else
           {
              productTotal=total;
              _discountAmount += weight * (discountPrice+couponPrice+loyaltyPrice);
           }
      }
    }else
    {
      productTotal = quantity * (price-discountPrice-couponPrice-loyaltyPrice);
      _discountAmount += quantity * (discountPrice+couponPrice+loyaltyPrice);
    }
    subtotal += productTotal;
    
    if (taxDatabase == 1) {
      _taxAmount += productTotal * (taxFromDatabase / 100);
    }
   
    _originalPrice +=totalPricePluBeforeDiscount;
  }

  setState(() {
    _total = subtotal + _taxAmount;
  });
}
Future<void> _calculateTotal_for_profile() async{
  //if (_isDisposed || !mounted) return;

  subtotal = 0;
  _discountAmount = 0;
  _taxAmount = 0;
  _originalPrice=0;
  //final cartSerialNumber =  dbHelper.getRaspberryPiSerial();
  Map<String, dynamic> storeDetails = await dbHelper.getStoreDetailsByCodeCart(mainglobals.cartSerialNumber!) ?? {};
  final  taxFromDatabase=storeDetails['tax'];
  for (var product in _products) {
    final price = product['price'] ?? 0.0;
    final totalPricePluBeforeDiscount = product['totalPricePluBeforeDiscount'];
    final quantity = product['quantity'] ?? 1;
    final quantityplu = product['quantityplu'] ?? 1;
    final taxDatabase = product['tax'] ?? 0;
    final isPlu = product['isPlu'] ?? false;
    final isPerEach = product['isPerEach'] ?? false;
    final total = product['total'] ?? 0;
    final weight = product['weight'] ?? 0;
    final couponPrice=product['couponPrice'] ?? 0.0;
    final loyaltyPrice=product['loyaltyPrice'] ?? 0.0;
    final discountPrice=product['discountPrice'] ?? 0.0;
    double productTotal=0.0;
    if(isPlu)
    { 
      if(isPerEach)
      {
        _discountAmount += quantityplu * (discountPrice+couponPrice+loyaltyPrice);
      }else
      {
         if(mainglobals.weightUnitCode == 2)
           {
            double kg = double.parse(weight.toStringAsFixed(3));
            double totalPounds = kg * WeightConverter.kgToPoundsFactor;
            productTotal=totalPounds* (price-discountPrice-couponPrice-loyaltyPrice);
            _discountAmount += totalPounds * (discountPrice+couponPrice+loyaltyPrice);
             
           }else
           {
              productTotal=total;
              _discountAmount += weight * (discountPrice+couponPrice+loyaltyPrice);
           }
      }
    }else
    {
      productTotal = quantity * (price-discountPrice-couponPrice-loyaltyPrice);
      _discountAmount += quantity * (discountPrice+couponPrice+loyaltyPrice);
    }
    subtotal += productTotal;
    
    

    if (taxDatabase == 1) {
      _taxAmount += productTotal * (taxFromDatabase / 100);
    }
    _originalPrice +=totalPricePluBeforeDiscount;
  }

  setState(() {
    _total = subtotal + _taxAmount;
  });
}
Future<void> _cleanupExistingCameraProcesses() async {
  try {
    final result = await Process.run('killall', ['-9', 'rpicam-vid']); // Use -9 for force kill
    if (result.exitCode == 0) {
      await Future.delayed(const Duration(seconds: 2));
    }
    
    // Verify processes are actually dead
    final checkResult = await Process.run('pgrep', ['-f', 'rpicam-vid']);
    if (checkResult.exitCode == 0) {
      // Still running, force kill by PID
      final pids = checkResult.stdout.toString().trim().split('\n');
      for (var pid in pids) {
        await Process.run('kill', ['-9', pid]);
      }
      await Future.delayed(const Duration(seconds: 1));
    }
  } catch (e) {
    //print('Error cleaning up processes: $e');
  }
}

// ==================== DEBUG COUNTERS ====================
  int _frameCount1 = 0;
  int _frameCount2 = 0;
// ✅ SOLUTION: Fixed-rate UI update (independent of camera FPS)
  // ==================== FIXED-RATE UI UPDATE (10 FPS) ====================
  void _startFrameUpdateTimer() {
  _frameUpdateTimer = Timer.periodic(
    const Duration(milliseconds: 150), // ← Reduced from 100ms to 200ms (5 FPS is enough)
    (_) {
      if (!mounted) return;
      
      // ✅ Send to streams instead of setState!
      if (_latestFrame1 != null) {
        _camera1Controller.add(_latestFrame1);
      }
      
      if (_latestFrame2 != null) {
        _camera2Controller.add(_latestFrame2);
      }
    },
  );
}
Future<void> _startUdpStream() async {
    try {
      print('🔌 Starting UDP stream...');
      
      // Clean up existing
      await _cancelSocketSubscriptions();
      await _cleanupExistingCameraProcesses();
      await Future.delayed(const Duration(milliseconds: 500));
      
      // Bind sockets
      _udpSocket1 = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        8080,
        reuseAddress: true,
        reusePort: true,
      );
      print('✅ Socket 1 bound to port 8080');
      
      _udpSocket2 = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        8081,
        reuseAddress: true,
        reusePort: true,
      );
      print('✅ Socket 2 bound to port 8081');
      
      // Start cameras FIRST
      await _startCamera(0, isCamera1: true);
      await Future.delayed(const Duration(seconds: 2));
      await _startCamera(1, isCamera1: false); // Uncomment for Camera 2
      
      // NOW start listening
      print('👂 Starting socket listeners...');
      
      _socketSubscription1 = _udpSocket1!.listen(
        (event) {
          if (event == RawSocketEvent.read) {
            final dg = _udpSocket1!.receive();
            if (dg != null) {
              _processIncomingFrame(dg.data, isCamera1: true);
            }
          }
        },
        onError: (e) => print('❌ Socket 1 error: $e'),
        cancelOnError: false,
      );
      
      _socketSubscription2 = _udpSocket2!.listen(
        (event) {
          if (event == RawSocketEvent.read) {
            final dg = _udpSocket2!.receive();
            if (dg != null) {
              _processIncomingFrame(dg.data, isCamera1: false);
            }
          }
        },
        onError: (e) => print('❌ Socket 2 error: $e'),
        cancelOnError: false,
      );
      
      setState(() => _isStreaming = true);
      print('✅ UDP streaming active');
      
    } catch (e, trace) {
      print('❌ UDP stream error: $e\n$trace');
      setState(() => _isStreaming = false);
    }
  }
  // ==================== PROCESS INCOMING FRAMES (NO setState!) ====================
  void _processIncomingFrame(List<int> buffer, {required bool isCamera1}) {
    try {
      // Extract JPEG from UDP packet
      final jpegFrame = _extractJpegFromBuffer(buffer);
      
      if (jpegFrame != null && jpegFrame.isNotEmpty) {
        // Store in buffer - timer will pick it up
        if (isCamera1) {
          _latestFrame1 = jpegFrame;
          _frameCount1++;
          if (_frameCount1 % 60 == 0) {
            //print('📦 Camera 1: $_frameCount1 frames received (${jpegFrame.length} bytes)');
          }
        } else {
          _latestFrame2 = jpegFrame;
          _frameCount2++;
          if (_frameCount2 % 60 == 0) {
            //print('📦 Camera 2: $_frameCount2 frames received (${jpegFrame.length} bytes)');
          }
        }
      }
    } catch (e) {
      // Silently ignore corrupted frames
    }
  }
  
  // ==================== EXTRACT JPEG FROM UDP BUFFER ====================
  Uint8List? _extractJpegFromBuffer(List<int> buffer) {
    int start = -1;
    int end = -1;
    
    // Find JPEG markers (0xFFD8 = start, 0xFFD9 = end)
    for (int i = 0; i < buffer.length - 1; i++) {
      if (buffer[i] == 0xFF) {
        if (buffer[i + 1] == 0xD8 && start == -1) {
          start = i;
        } else if (buffer[i + 1] == 0xD9 && start != -1) {
          end = i + 2;
          break;
        }
      }
    }
    
    // Validate
    if (start != -1 && end != -1 && end > start && (end - start) > 100) {
      return Uint8List.fromList(buffer.sublist(start, end));
    }
    
    return null;
  }
  // ✅ Fast JPEG extraction (keep your existing code)
  Uint8List? _extractJpegFrameFast(List<int> buffer) {
    int start = -1;
    int end = -1;
    
    for (int i = 0; i < buffer.length - 1; i++) {
      if (buffer[i] == 0xFF) {
        if (buffer[i + 1] == 0xD8 && start == -1) {
          start = i;
        } else if (buffer[i + 1] == 0xD9 && start != -1) {
          end = i + 2;
          break;
        }
      }
    }
    
    if (start != -1 && end != -1 && end > start && (end - start) > 100) {
      return Uint8List.fromList(buffer.sublist(start, end));
    }
    
    return null;
  }
// Cancel socket subscriptions
Future<void> _cancelSocketSubscriptions() async {
    _socketSubscription1?.cancel();
    _socketSubscription2?.cancel();
    _udpSocket1?.close();
    _udpSocket2?.close();
    _socketSubscription1 = null;
    _socketSubscription2 = null;
    _udpSocket1 = null;
    _udpSocket2 = null;
  }

// ==================== START CAMERA PROCESS ====================
  Future<void> _startCamera(int cameraIndex, {required bool isCamera1}) async {
    try {
      print('🎥 Starting camera $cameraIndex...');
      final args = <String>[
        '-t', '0',
        '--width', '480',
        '--height', '320',
        '--framerate', '10',
        '--codec', 'mjpeg',
        '--camera', cameraIndex.toString(),
        '--nopreview',
        '--denoise', 'off',
        '--quality', '60',
      ];

      // Apply hflip ONLY for camera 1 (horizontal mirror / left-right flip)
      if (!isCamera1) {
        args.add('--hflip');
        // Optional: add '--vflip' here too if you also want vertical flip for camera 1
      }
      // For camera 2: do nothing → no flip
      // Or add different flags if needed, e.g.:
      // else {
      //   args.add('--vflip');  // example: only vertical flip for camera 2
      // }

      args.addAll([
        '-o', isCamera1 ? 'udp://127.0.0.1:8080' : 'udp://127.0.0.1:8081',
      ]);
      final process = await Process.start('rpicam-vid', args);
      
      if (isCamera1) {
        _libcameraProcess1 = process;
      } else {
        _libcameraProcess2 = process;
      }
      
      // Monitor stderr for errors
      process.stderr.transform(utf8.decoder).listen((data) {
        if (data.contains('ERROR') || data.contains('error')) {
          print('⚠️ Camera $cameraIndex: $data');
        }
      });
      
      print('✅ Camera $cameraIndex started (PID: ${process.pid})');
      
    } catch (e) {
      print('❌ Camera $cameraIndex error: $e');
    }
  }

void stopStream() async {
  print('🛑 Stopping camera streams...');
  
  // Cancel watchdog
  _cameraWatchdog?.cancel();
  _cameraWatchdog = null;
  
  // Cancel subscriptions
  await _cancelSocketSubscriptions();
  
  // Kill processes
  _libcameraProcess1?.kill(ProcessSignal.sigkill);
  _libcameraProcess2?.kill(ProcessSignal.sigkill);
  
  await Future.delayed(Duration(milliseconds: 500));
  
  _libcameraProcess1 = null;
  _libcameraProcess2 = null;
  
  // Close sockets
  _udpSocket1?.close();
  _udpSocket2?.close();
  _udpSocket1 = null;
  _udpSocket2 = null;
  
  if (mounted) {
    setState(() => _isStreaming = false);
  }
  
  print('✅ Streams stopped');
}
// Add these as class variables at the top of your class
  List<StreamSubscription?> _errorSubscriptions = List.generate(4, (_) => null);
  List<StreamSubscription?> _playingSubscriptions = List.generate(4, (_) => null);
  List<StreamSubscription?> _completedSubscriptions = List.generate(4, (_) => null);
///  Timer? _sliderTimer;
  
  // ✅ ADD: Simple periodic check
  Timer? _mediaUpdateCheckTimer;
  int _lastMediaCount = 0;
  String _lastMediaHash = '';


Future<void> _loadSliderMedia() async {
  try {
    final appDir = Directory.current.path;
    final directory = Directory('$appDir/drovver/images/specialOffers');

    if (!await directory.exists()) {
     //log.log(AppLocalizations.of(context)?.translate('directory_does_not_exist') ?? 'Directory does not exist: ${directory.path}', level: LogLevel.warning);
      if (mounted) {
        setState(() {
          _sliderMedia = List.generate(4, (_) => {'path': '', 'isVideo': false});
        });
      }
      return;
    }

    final files = await directory
        .list()
        .where((file) => file is File)
        .cast<File>()
        .toList();

    List<Map<String, dynamic>> media = files
        .where((file) {
          final ext = file.path.toLowerCase().substring(file.path.lastIndexOf('.'));
          return ['.jpg', '.jpeg', '.png', '.mp4'].contains(ext);
        })
        .map((file) => {
              'path': file.path,
              'isVideo': file.path.toLowerCase().endsWith('.mp4'),
            })
        .toList();

   //log.log(AppLocalizations.of(context)?.translate('found_media_files') ?? 'Found ${media.length} media files: ${media.map((m) => m['path']).toList()}', level: LogLevel.info);

    if (media.isEmpty) {
      media = List.generate(4, (_) => {'path': '', 'isVideo': false});
    } else if (media.length < 4) {
      final needed = 4 - media.length;
      for (int i = 0; i < needed; i++) {
        media.add(media[i % media.length]);
      }
    } else if (media.length > 4) {
      media = media.sublist(0, 4);
    }

    // Stop existing timer first
    _sliderTimer?.cancel();
    _sliderTimer = null;

    // Cancel existing subscriptions first
    await _cancelAllSubscriptions();

    // Dispose existing video players
    for (var player in _videoPlayers) {
      try {
        await player?.dispose();
      } catch (e) {
       //log.log(AppLocalizations.of(context)?.translate('error_disposing_player') ?? 'Error disposing player: $e', level: LogLevel.error);
      }
    }

    // Check if still mounted after async operations
    if (!mounted) return;

    // Reset everything
    _videoPlayers = List.generate(4, (_) => null);
    _videoControllers = List.generate(4, (_) => null);
    _errorSubscriptions = List.generate(4, (_) => null);
    _playingSubscriptions = List.generate(4, (_) => null);
    _completedSubscriptions = List.generate(4, (_) => null);

    // Initialize video players
    for (int i = 0; i < media.length; i++) {
      // Check mounted status in each iteration
      if (!mounted) return;
      
      if (media[i]['isVideo']) {
        try {
             final player = Player(
                  configuration: PlayerConfiguration(
                    title: 'Video $i',
                    logLevel: MPVLogLevel.error,  // Only show errors
                  ),
             );        
          final controller = VideoController(player);
          final file = File(media[i]['path']);
          
          if (!await file.exists()) {
           //log.log(AppLocalizations.of(context)?.translate('video_file_does_not_exist') ?? 'Video file does not exist: ${media[i]['path']}', level: LogLevel.warning);
            media[i] = {'path': '', 'isVideo': false};
            continue;
          }

          // Check mounted again after async file check
          if (!mounted) {
            await player.dispose();
            return;
          }

          await player.open(Media(media[i]['path']));
          
          // Check mounted again after async open
          if (!mounted) {
            await player.dispose();
            return;
          }
          
         //log.log(AppLocalizations.of(context)?.translate('successfully_initialized_video') ?? 'Successfully initialized video: ${media[i]['path']}', level: LogLevel.info);
          
          // Capture the current index to avoid closure issues
          final currentIndex = i;
          
          // Set up error stream listener with additional safety
          _errorSubscriptions[currentIndex] = player.stream.error.listen((error) {
            if (mounted && currentIndex < _sliderMedia.length) {
              try {
                setState(() {
                  _sliderMedia[currentIndex] = {'path': '', 'isVideo': false};
                  _videoPlayers[currentIndex] = null;
                  _videoControllers[currentIndex] = null;
                });
              } catch (e) {
                // Silently handle setState errors
              }
            }
          });
          
          // Set up playing stream listener
          _playingSubscriptions[currentIndex] = player.stream.playing.listen((playing) {
            // Handle playing state if needed - no setState required here
            if (mounted) {
              // Only log or handle non-UI updates here
            }
          });
          
          // Set up completed stream listener
          _completedSubscriptions[currentIndex] = player.stream.completed.listen((_) {
            // Handle completion if needed - no setState required here
            if (mounted) {
              // Only log or handle non-UI updates here
            }
          });
          
          _videoPlayers[i] = player;
          _videoControllers[i] = controller;
          
        } catch (e, stackTrace) {
         //log.log(AppLocalizations.of(context)?.translate('error_initializing_video') ?? 'Error initializing video ${media[i]['path']}: $e\nStack trace: $stackTrace', level: LogLevel.error);
          media[i] = {'path': '', 'isVideo': false};
        }
      }
    }

    // Final mounted check before updating state
    if (!mounted) return;

    // Update state only if widget is still mounted
    setState(() {
      _sliderMedia = media;
    });

    // Initialize page controller and start timer only if mounted
    if (mounted) {
      _pageController ??= PageController(initialPage: 0);
      _currentPage = 0;
      _startSliderTimer();
    }
    
  } catch (e, stackTrace) {
   //log.log(AppLocalizations.of(context)?.translate('error_loading_slider_media') ?? 'Error loading slider media: $e\nStack trace: $stackTrace', level: LogLevel.error);
    if (mounted) {
      try {
        setState(() {
          _sliderMedia = List.generate(4, (_) => {'path': '', 'isVideo': false});
          _videoPlayers = List.generate(4, (_) => null);
          _videoControllers = List.generate(4, (_) => null);
        });
      } catch (e) {
        // Silently handle setState errors in error handler
      }
    }
  }
}

// Add this helper method to cancel all subscriptions
Future<void> _cancelAllSubscriptions() async {
    for (int i = 0; i < _errorSubscriptions.length; i++) {
      try {
        await _errorSubscriptions[i]?.cancel();
        _errorSubscriptions[i] = null;
      } catch (e) {
        print('Error cancelling error subscription $i: $e');
      }
    }
    
    for (int i = 0; i < _playingSubscriptions.length; i++) {
      try {
        await _playingSubscriptions[i]?.cancel();
        _playingSubscriptions[i] = null;
      } catch (e) {
        print('Error cancelling playing subscription $i: $e');
      }
    }
    
    for (int i = 0; i < _completedSubscriptions.length; i++) {
      try {
        await _completedSubscriptions[i]?.cancel();
        _completedSubscriptions[i] = null;
      } catch (e) {
        print('Error cancelling completed subscription $i: $e');
      }
    }
  }

// Update your _startSliderTimer method to be safer
// Update your _startSliderTimer method to be safer
void _startSliderTimer() {
  _sliderTimer?.cancel(); // Cancel existing timer
  
  _sliderTimer = Timer.periodic(Duration(seconds: 10), (timer) {
    if (!mounted) {
      timer.cancel();
      return;
    }
    
    try {
      if (_pageController != null && _pageController!.hasClients) {
        final nextPage = (_currentPage + 1) % _sliderMedia.length;
        _pageController!.animateToPage(
          nextPage,
          duration: Duration(milliseconds: 3000),
          curve: Curves.easeInOut,
        );
        if (mounted) {
          setState(() {
            _currentPage = nextPage;
          });
        }
      }
    } catch (e) {
      // Silently handle timer errors
      timer.cancel();
    }
  });
}

Future<void> _initializeInvoice() async {
  if (!_invoiceInitialized) {
    await dbHelper.createInvoiceTable();
    await dbHelper.clearUnpaidItems();
    _currentInvoiceCode = await dbHelper.generateInvoiceCode();
    _invoiceInitialized = true;
   //log.log(AppLocalizations.of(context)?.translate('initialized_new_invoice') ?? 'Initialized new invoice with code: $_currentInvoiceCode', level: LogLevel.info);
  }
}

void _checkAdvertisementProximity() {
  /*if (_isDisposed || !mounted || _showOfferPopup || _showMapPopup ) {
   //log.log('Skipping proximity check: disposed, not mounted, or another popup active', level: LogLevel.debug);
    return;
  }*/

  const double proximityThreshold = 2;
  Map<String, dynamic>? closestOffer;
  double minDistance = double.infinity;

  //log.log('Current cart position: cartX=$cartX, cartY=$cartY', level: LogLevel.debug);
  //log.log('Offer products count: ${_offerProducts.length}', level: LogLevel.debug);

  for (var offer in _offerProducts) {
    final adv = offer['adv'] as int?;
    final productX = offer['productX']?.toDouble();
    final productY = offer['productY']?.toDouble();
    final barcode = offer['barcode'] as String?;
    final id = offer['id'] as int;
    if (adv != 1 || productX == null || productY == null || productX <= 0 || productY <= 0 || barcode == null || _dismissedOfferIds.contains(id)) {
      /*log.log(
        'Skipping product ${offer['name']}: adv=$adv, productX=$productX, productY=$productY, barcode=$barcode, dismissed=${_dismissedOfferIds.contains(id)}',
        level: LogLevel.debug,
      );*/
      continue;
    }

    final distance = sqrt(pow(cartX - productX, 2) + pow(cartY - productY, 2));
    /*log.log(
      'Product ${offer['name']}: distance=$distance, productX=$productX, productY=$productY',
      level: LogLevel.debug,
    );*/
    if (distance < proximityThreshold && distance < minDistance) {
      minDistance = distance;
      closestOffer = offer;
    }
  }

  if (closestOffer != null) {
   /*log.log(
      AppLocalizations.of(context)?.translate('found_closest_offer') ?? 'Found closest offer: ${closestOffer['name']}, distance=$minDistance',
      level: LogLevel.info,
    );*/
    _showAdvertisementPopup(closestOffer);
  } else {
    /*log.log(
      'No qualifying offer products within $proximityThreshold meters',
      level: LogLevel.debug,
    );*/
  }
}

void _showAdvertisementPopup(Map<String, dynamic> offer) {
 //log.log(AppLocalizations.of(context)?.translate('showing_advertisement_popup') ?? 'Showing advertisement popup for: ${offer['name']}', level: LogLevel.info);

  if (_isDisposed || !mounted) {
   //log.log(AppLocalizations.of(context)?.translate('cannot_show_popup_disposed') ?? 'Cannot show popup: disposed or not mounted', level: LogLevel.error);
    return;
  }

  // Stop any ongoing animation
  _popupAnimationController.stop();
  _popupAnimationController.reset();

  setState(() {
    _showOfferPopup = true;
    _currentOfferProduct = offer;
   //log.log(AppLocalizations.of(context)?.translate('set_show_offer_popup') ?? 'Set _showOfferPopup=true, _currentOfferProduct=${offer['name']}', level: LogLevel.debug);
  });

  // Start the animation
  _popupAnimationController.forward().then((_) {
   //log.log(AppLocalizations.of(context)?.translate('advertisement_popup_animation_completed') ?? 'Advertisement popup animation completed', level: LogLevel.debug);
  });

  // Add to dismissed offers with 3-minute timeout
  final id = offer['id'] as int;
  _dismissedOfferIds.add(id);
  Timer(const Duration(minutes: 3), () {
    if (mounted && !_isDisposed) {
      setState(() {
        _dismissedOfferIds.remove(id);
       //log.log(AppLocalizations.of(context)?.translate('removed_offer_from_dismissed_list') ?? 'Removed offer $id from dismissed list', level: LogLevel.debug);
      });
    }
  });
}

Widget _buildAdvertisementPopup() {
  // SAFETY CHECKS: Validate state before proceeding
  if (_currentOfferProduct == null) {
   //log.log(AppLocalizations.of(context)?.translate('error_current_offer_product_null') ?? 'Error: _currentOfferProduct is null', level: LogLevel.error);
    return const SizedBox.shrink();
  }

  final offer = _currentOfferProduct!;
  final barcode = offer['barcode'] as String?;

  // SAFETY: Check barcode validity
  if (barcode == null || barcode.isEmpty) {
   //log.log(AppLocalizations.of(context)?.translate('error_barcode_null_empty') ?? 'Error: barcode is null or empty for product ${offer['name']}', level: LogLevel.error);
    _dismissPopupSafely();
    return const SizedBox.shrink();
  }

  final sanitizedBarcode = barcode.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');

  // SAFETY: Check if sanitized barcode is valid
  if (sanitizedBarcode.isEmpty) {
   //log.log(AppLocalizations.of(context)?.translate('error_sanitized_barcode_empty') ?? 'Error: sanitized barcode is empty', level: LogLevel.error);
    _dismissPopupSafely();
    return const SizedBox.shrink();
  }

  final imageName = '${sanitizedBarcode}adv';
  final pngUrl = 'http://api.aptinet.com/DroApi/advImages/$imageName.png';
  final jpgUrl = 'http://api.aptinet.com/DroApi/advImages/$imageName.jpg';

  return Positioned.fill(
    child: Stack(
      children: [
        // Background overlay with tap to dismiss
        GestureDetector(
          onTap:(){ _dismissPopupSafely;InactivityService().reset();},
          child: Container(color: Colors.black.withOpacity(0.6)),
        ),
                // Animated popup content
        Center(
          child: AnimatedBuilder(
            animation: _popupAnimationController,
            builder: (context, child) {
              return SlideTransition(
                position: _slideAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: FadeTransition(
                    opacity: _opacityAnimation,
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: MediaQuery.of(context).size.width * 0.9,
                        constraints: BoxConstraints(
                          maxWidth: 500,
                          maxHeight: MediaQuery.of(context).size.height * 0.8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _buildSimpleImage(pngUrl, jpgUrl),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

Widget _buildSimpleImage(String pngUrl, String jpgUrl) {
  return CachedNetworkImage(
    imageUrl: pngUrl,
    fit: BoxFit.fitWidth,
    placeholder: (context, url) => const Center(
      child: Padding(
        padding: EdgeInsets.all(40.0),
        child: CircularProgressIndicator(),
      ),
    ),
    errorWidget: (context, url, error) {
     //log.log(AppLocalizations.of(context)?.translate('png_load_failed_trying_jpg') ?? 'PNG load failed, trying JPG: $error', level: LogLevel.info);
      return CachedNetworkImage(
        imageUrl: jpgUrl,
        fit: BoxFit.fitWidth,
        placeholder: (context, url) => const Center(
          child: Padding(
            padding: EdgeInsets.all(40.0),
            child: CircularProgressIndicator(),
          ),
        ),
        errorWidget: (context, url, error) {
         //log.log(AppLocalizations.of(context)?.translate('both_png_jpg_failed') ?? 'Both PNG and JPG failed: $error', level: LogLevel.error);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Text(
                AppLocalizations.of(context)?.translate('image_not_available') ?? 'Image not available',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          );
        },
      );
    },
  );
}

// Safe dismissal helper method
void _dismissPopupSafely() {
  if (!mounted || _isDisposed) return;

  // Reverse the animation and remove the popup only after completion
  _popupAnimationController.reverse().then((_) {
    if (mounted && !_isDisposed) {
      setState(() {
        _showOfferPopup = false;
        _currentOfferProduct = null;
      });
     //log.log(AppLocalizations.of(context)?.translate('advertisement_popup_dismissed') ?? 'Advertisement popup dismissed', level: LogLevel.info);
    }
  }).catchError((e) {
   //log.log(AppLocalizations.of(context)?.translate('animation_error_during_dismissal') ?? 'Animation error during dismissal: $e', level: LogLevel.error);
  });
}

// Make sure this is being called periodically
Future<void> _fetchBeaconData() async {
  if (isRequesting) return;
  setState(() {
    isRequesting = true;
  });

  try {
    final response = await http.get(Uri.parse(apiUrl)).timeout(
    Duration(seconds: 10),
    onTimeout: () {
      throw TimeoutException('Backend not responding');
    },
  );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      
      // Debug: Log the full response
     //log.log(AppLocalizations.of(context)?.translate('beacon_api_response') ?? "Beacon API response: $data", level: LogLevel.debug);
      
      if (data.containsKey('error') && data['error'] != null && data['error'].toString().isNotEmpty) {
        print(AppLocalizations.of(context)?.translate('api_returned_error') ?? "API returned error: ${data['error']}");
        if (data.containsKey('beacons') && data['beacons'].isNotEmpty) {
          setState(() {
            beacons = data['beacons'];
            _updateCartPositionFromAPI(data);
            errorMessage = '';
          });
        } else {
          throw Exception(data['error']);
        }
      } else {
        setState(() {
          beacons = data['beacons'];
          _updateCartPositionFromAPI(data);
          errorMessage = '';
        });
      }
    } else {
      setState(() {
        errorMessage = AppLocalizations.of(context)?.translate('server_error_status') ?? 'Server error: ${response.statusCode}';
      });
    }
  } catch (e) {
    print(AppLocalizations.of(context)?.translate('error_fetching_beacon_data') ?? "Error fetching beacon data: $e");
    setState(() {
      if (beacons.isEmpty) {
        errorMessage = AppLocalizations.of(context)?.translate('connection_error') ?? 'Connection error: $e';
      } else {
        errorMessage = AppLocalizations.of(context)?.translate('update_failed_using_last_position') ?? 'Update failed: $e - Using last known position';
      }
    });
  } finally {
    setState(() {
      isRequesting = false;
    });
  }
}

// Update cart position from API response
void _updateCartPositionFromAPI(Map<String, dynamic> data) {
  try {
    // Check if cart_position exists in the API response
    if (data.containsKey('cart_position') && data['cart_position'] != null) {
      final cartPosition = data['cart_position'];
      
      if (cartPosition.containsKey('x') && cartPosition.containsKey('y')) {
        final newX = cartPosition['x'].toDouble();
        final newY = cartPosition['y'].toDouble();
        
        // Validate the coordinates are reasonable
        if (newX >= 0 && newX <= 200 && newY >= 0 && newY <= 100) {
          // Apply minimal smoothing only if the jump is too large
          if (cartX > 0 && cartY > 0) {
            final distance = sqrt(pow(newX - cartX, 2) + pow(newY - cartY, 2));
            
            // If the position jump is too large (more than 5 meters), apply smoothing
            if (distance > 5.0) {
              final smoothingFactor = 0.3;
              cartX = cartX + (newX - cartX) * smoothingFactor;
              cartY = cartY + (newY - cartY) * smoothingFactor;
            } else {
              cartX = newX;
              cartY = newY;
            }
          } else {
            // First position, use directly
            cartX = newX;
            cartY = newY;
          }
          
          print(AppLocalizations.of(context)?.translate('cart_position_updated_from_api') ?? "Cart position updated from API: ($cartX, $cartY)");
          errorMessage = '';
        } else {
          print(AppLocalizations.of(context)?.translate('invalid_cart_coordinates_from_api') ?? "Invalid cart coordinates from API: ($newX, $newY)");
          setState(() {
            errorMessage = AppLocalizations.of(context)?.translate('invalid_cart_position_received') ?? 'Invalid cart position received';
          });
        }
      } else {
        print(AppLocalizations.of(context)?.translate('cart_position_missing_coordinates') ?? "Cart position missing x or y coordinates");
        setState(() {
          errorMessage = AppLocalizations.of(context)?.translate('incomplete_position_data') ?? 'Incomplete position data';
        });
      }
    } else {
      // No cart position in response, check if we have enough beacons
      if (beacons.length < 3) {
        setState(() {
          errorMessage = AppLocalizations.of(context)?.translate('need_at_least_3_beacons') ?? 'Need at least 3 beacons for positioning (found ${beacons.length})';
        });
      } else {
        setState(() {
          errorMessage = AppLocalizations.of(context)?.translate('position_calculation_in_progress') ?? 'Position calculation in progress...';
        });
      }
    }
  } catch (e) {
    print(AppLocalizations.of(context)?.translate('error_updating_cart_position_from_api') ?? "Error updating cart position from API: $e");
    setState(() {
      errorMessage = AppLocalizations.of(context)?.translate('position_update_error') ?? 'Position update error: $e';
    });
  }
}

Widget _buildNutritionRowImproved(
    String label, String value, IconData icon, Color iconColor, {bool isLast = false}) {
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
    decoration: BoxDecoration(
      color: Colors.white,
      border: !isLast
          ? Border(bottom: BorderSide(color: Colors.grey.shade200, width: 1))
          : null,
      borderRadius:
          isLast ? const BorderRadius.vertical(bottom: Radius.circular(12)) : null,
    ),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            color: iconColor,
            size: 35,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 28,
              //fontWeight: FontWeight.w500,
              color: Colors.grey.shade800,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade700,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildSpecialOffersSlider() {
  return RepaintBoundary( // 🔧 ADD THIS WRAPPER
      child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.2),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 10,
                offset: const Offset(4, 4),
              ),
            ],
          ),
      child: _sliderMedia.isEmpty
        ? Center(child: Text(AppLocalizations.of(context)?.translate('no_media_available') ?? 'No media available',style: TextStyle(fontSize: 25)))
        : PageView.builder(
            controller: _pageController,
            itemCount: _sliderMedia.length,
            onPageChanged: (index) {
             if (!mounted) return;
  
              // 🔧 PAUSE ALL OTHER VIDEOS
              for (int i = 0; i < _videoPlayers.length; i++) {
                if (i != index && _videoPlayers[i] != null) {
                  try {
                    _videoPlayers[i]?.pause();
                  } catch (e) {
                    // Handle error silently
                  }
                }
              }
              
              // 🔧 PLAY CURRENT VIDEO
              if (_videoPlayers[index] != null && _sliderMedia[index]['isVideo']) {
                try {
                  _videoPlayers[index]?.play();
                } catch (e) {
                  // Handle error silently
                }
              }
              setState(() => _currentPage = index);
              _startSliderTimer();
            },
            itemBuilder: (context, index) {
              final media = _sliderMedia[index];

              if (media['isVideo']) {
                final player = _videoPlayers[index];
                final controller = _videoControllers[index];
                if (player == null || controller == null) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error, color: Colors.red, size: 40),
                        const SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context)?.translate('video_error') ?? 'Video error',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  );
                }

                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Material( // Add Material wrapper to fix overlay context
                    color: Colors.transparent,
                    child: Container(
                      color: Colors.white,
                      child: RepaintBoundary(
                        key: ValueKey('video_${index}_${DateTime.now().millisecondsSinceEpoch}'), // Fixed: removed underscore
                        child: Video(
                          controller: controller,
                          controls: NoVideoControls,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                );
              } else {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(media['path']),
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: const Icon(Icons.broken_image, size: 40),
                      );
                    },
                  ),
                );
              }
            },
          ),
      ),
  );
}

// Enhanced navigation with real-time updates
void _startNavigation(double productX, double productY) async {
  setState(() {
    _isNavigating = true;
    _routeProgress = 0.0;
    _currentWaypointIndex = 0;
  });

  // Calculate initial path
  await _calculateNavigationPath(productX, productY);
  
  // Start real-time path updates
  _pathUpdateTimer?.cancel();
  _pathUpdateTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
    if (!_isNavigating || _navigationPath.isEmpty) {
      timer.cancel();
      return;
    }
    
    // Recalculate path with current position
    await _calculateNavigationPath(productX, productY);
    _updateNavigationProgress();
  });
}

void _updateNavigationProgress() {
  if (_navigationPath.isEmpty || cartX <= 0 || cartY <= 0) return;
  
  final cartPosition = Offset(_convertX(cartX), _convertY(cartY));
  
  // Find closest waypoint
  double minDistance = double.infinity;
  int closestIndex = 0;
  
  for (int i = 0; i < _navigationPath.length; i++) {
    final distance = (cartPosition - _navigationPath[i]).distance;
    if (distance < minDistance) {
      minDistance = distance;
      closestIndex = i;
    }
  }
  
  setState(() {
    _currentWaypointIndex = closestIndex;
    _routeProgress = closestIndex / _navigationPath.length;
  });
  
  // Check if destination reached
  if (closestIndex >= _navigationPath.length - 2) {
    _stopNavigation();
    _showDestinationReachedDialog();
  }
}

void _stopNavigation() {
  InactivityService().reset();
  setState(() {
    _isNavigating = false;
    _routeProgress = 0.0;
    _currentWaypointIndex = 0;
  });
  _pathUpdateTimer?.cancel();
  
}

void _showDestinationReachedDialog() {
  if (!mounted) return;
  InactivityService().reset();
  showDialog(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => Dialog(
      backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        constraints: const BoxConstraints(
          maxWidth: 500,
          minWidth: 400,
        ),
        padding: const EdgeInsets.all(20),
        child: Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 30),
                
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      color: Colors.white,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                       child: Text(
                        AppLocalizations.of(context)?.translate('destination_reached') ?? '🎯 Destination Reached!',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                
                const SizedBox(height: 20),
                
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    AppLocalizations.of(context)?.translate('you_have_arrived_at') ?? 'You have arrived at ${_currentMapProduct?['name'] ?? 'your destination'}',
                    style: const TextStyle(
                      fontSize: 18,
                      color: Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                
                const SizedBox(height: 20),
                
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      _startWeightPolling();
                      InactivityService().reset();
                      Navigator.of(context).pop();
                      
                      setState(() {
                        _showMapPopup = false;
                        _currentMapProduct = null;
                        _navigationPath.clear();
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.blue.shade900,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      AppLocalizations.of(context)?.translate('close') ?? 'Close',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            
            Positioned(
              top: 0,
              right: 0,
              child: GestureDetector(
                onTap: () {
                  InactivityService().reset();
                  Navigator.of(context).pop();
                  setState(() {
                    _showMapPopup = false;
                    _currentMapProduct = null;
                    _navigationPath.clear();
                  });
                },
                child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(35),
                          border: Border.all(color: Colors.white.withOpacity(0.3)),
                        ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 45,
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

Future<Map<String, double>?> fetchCartPosition() async {
  try {
    // Use the new smoothed endpoint
    final url = 'http://localhost:8001/cart-position-smooth';
    print(AppLocalizations.of(context)?.translate('making_request_to') ?? '🌐 Making request to: $url');
    
    final response = await http.get(Uri.parse(url)).timeout(
    Duration(seconds: 10),
    onTimeout: () {
      throw TimeoutException('Backend not responding');
    },
  );
    
    if (_isDisposed || !mounted) return null;
    
    print(AppLocalizations.of(context)?.translate('response_status') ?? '📡 Response status: ${response.statusCode}');
    
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      print(AppLocalizations.of(context)?.translate('parsed_data') ?? '📊 Parsed data: $data');
      
      if (data['position'] != null) {
        final position = <String, double>{
          'x': (data['position']['x'] as num?)?.toDouble() ?? 0.0,
          'y': (data['position']['y'] as num?)?.toDouble() ?? 0.0,
        };
        
        // Log confidence if available
        if (data['confidence'] != null) {
          print(AppLocalizations.of(context)?.translate('position_confidence') ?? '🎯 Position confidence: ${data['confidence']}');
        }
        
        print(AppLocalizations.of(context)?.translate('extracted_position') ?? '✅ Extracted position: $position');
        return position;
      }
    }
    
    return null;
  } catch (e) {
    print(AppLocalizations.of(context)?.translate('exception_in_fetch_cart_position') ?? '❌ Exception in fetchCartPosition: $e');
    return null;
  }
}

Map<String, double>? _smoothPosition(Map<String, double> newPosition) {
  final now = DateTime.now();

  // Step 1: Outlier detection
  if (_positionHistory.length >= 3) {
    final recentPositions = _positionHistory.take(5).toList();
    final xValues = recentPositions.map((p) => p['x']!).toList()..sort();
    final yValues = recentPositions.map((p) => p['y']!).toList()..sort();
    final medianX = xValues[xValues.length ~/ 2];
    final medianY = yValues[yValues.length ~/ 2];

    final distanceFromMedian = sqrt(pow(newPosition['x']! - medianX, 2) + pow(newPosition['y']! - medianY, 2));
    if (distanceFromMedian > _outlierThreshold) {
      print(AppLocalizations.of(context)?.translate('rejecting_outlier') ?? '🚫 Rejecting outlier: ${distanceFromMedian.toStringAsFixed(1)}m from median');
      return _positionHistory.isNotEmpty ? _positionHistory.last : newPosition;
    }
  }

  // Step 2: Add to history
  _positionHistory.insert(0, newPosition);
  if (_positionHistory.length > _maxHistorySize) {
    _positionHistory.removeLast();
  }

  // Step 3: Apply smoothing algorithm
  return _applyAdvancedSmoothing();
}

Map<String, double> _applyAdvancedSmoothing() {
  double totalWeight = 0;
  double weightedX = 0;
  double weightedY = 0;

  for (int i = 0; i < _positionHistory.length; i++) {
    double weight = exp(-i * 0.5); // Exponential decay factor
    weightedX += _positionHistory[i]['x']! * weight;
    weightedY += _positionHistory[i]['y']! * weight;
    totalWeight += weight;
  }

  final smoothed = {
    'x': weightedX / totalWeight,
    'y': weightedY / totalWeight,
  };
  print(AppLocalizations.of(context)?.translate('smoothed_position') ?? '📍 Smoothed: (${smoothed['x']!.toStringAsFixed(2)}, ${smoothed['y']!.toStringAsFixed(2)})');
  return smoothed;
}

// Add validation before showing map popup
void _showMapPopupDialog(Map<String, dynamic> product) {
  if (_isDisposed || !mounted) return;
  
  print(AppLocalizations.of(context)?.translate('map_button_pressed_for_product') ?? 'Map button pressed for product: ${product['name']}');
  
  if (product['productX'] == null || product['productY'] == null) {
    print(AppLocalizations.of(context)?.translate('error_invalid_product_coordinates') ?? 'Error: Invalid product coordinates');
     _showMessage(
           AppLocalizations.of(context)?.translate('cannot_show_map_location_not_available') ?? 'Cannot show map: Product location not available', isError: false,
       );
    
    return;
  }

  setState(() {
    _currentMapProduct = product;
    _showMapPopup = true;
    
    // Clear previous navigation data
    _navigationPath.clear();
    _isNavigating = false;
    _routeProgress = 0.0;
    
    // Start fetching cart position
    _fetchAndUpdateCartPosition();
    _positionUpdateTimer?.cancel();
    _positionUpdateTimer = Timer.periodic(const Duration(seconds: 3), (timer) {

      _fetchAndUpdateCartPosition();
    });
  });
}

// Enhanced position fetching with retry logic
Future<void> _fetchAndUpdateCartPosition() async {
  if (_isDisposed || !mounted) return;
  
  try {
    final rawPosition = await fetchCartPosition();
    if (rawPosition != null && mounted) {
      final smoothedPosition = _smoothPosition(rawPosition);
      if (smoothedPosition != null) {
        setState(() {
          cartX = smoothedPosition['x']!;
          cartY = smoothedPosition['y']!;
        });
        print(AppLocalizations.of(context)?.translate('updated_cart_position') ?? '🎯 Updated cart: (${cartX.toStringAsFixed(2)}, ${cartY.toStringAsFixed(2)})');
      }
    }
  } catch (e) {
    print(AppLocalizations.of(context)?.translate('error_fetching_cart_position') ?? '❌ Error fetching cart position: $e');
  }
}

Future<bool> _calculateNavigationPath(double productX, double productY) async {
  try {
    setState(() {
      _isLoadingPath = true;
      _navigationError = null;
    });

    // Use current cart position instead of fetching new position
    if (cartX <= 0 || cartY <= 0) {
      throw Exception(AppLocalizations.of(context)?.translate('cart_position_not_available') ?? 'Cart position not available. Please wait for cart tracking.');
    }

    final startX = cartX; // Use current cart position
    final startY = cartY;

    //print(AppLocalizations.of(context)?.translate('calculating_path_from_cart_to_product') ?? '🎯 Calculating path from cart ($startX, $startY) to product ($productX, $productY)');

    // Calculate path using the API
    final response = await http.post(
      Uri.parse('${widget.apiService.baseUrlApiNav}/navigation/calculate-path'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'start_x': startX.toString(),
        'start_y': startY.toString(),
        'end_x': productX.toString(),
        'end_y': productY.toString(),
      },
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data['status'] == 'success' && data['path'] != null) {
        // Convert API coordinates to canvas coordinates
        List<Offset> pathPoints = [];
        for (var point in data['path']) {
          double x = (point['x'] as num?)?.toDouble() ?? 0.0;
          double y = (point['y'] as num?)?.toDouble() ?? 0.0;
          
          // Convert from meters to canvas pixels
          pathPoints.add(Offset(_convertX(x), _convertY(y)));
        }

        setState(() {
          _navigationPath = pathPoints;
          _routeDistance = (data['distance'] as num?)?.toDouble() ?? 0.0;
          _isLoadingPath = false;
        });

        //print(AppLocalizations.of(context)?.translate('navigation_path_calculated') ?? '✅ Navigation path calculated: ${pathPoints.length} waypoints');
        //print(AppLocalizations.of(context)?.translate('route_distance') ?? '📏 Route distance: $_routeDistance meters');

        // Show success message
        if (mounted) {

           //_showMessage(
           //AppLocalizations.of(context)?.translate('route_calculated_distance') ?? 'Route calculated: ${_routeDistance.toStringAsFixed(1)}m', isError: false,
       //);
          
        }

        return true;
      } else {
        throw Exception(data['error'] ?? (AppLocalizations.of(context)?.translate('failed_to_calculate_path') ?? 'Failed to calculate path'));
      }
    } else {
            throw Exception(AppLocalizations.of(context)?.translate('http_error_response') ?? 'HTTP ${response.statusCode}: ${response.body}');
    }
  } catch (e) {
    //print(AppLocalizations.of(context)?.translate('navigation_error') ?? '❌ Navigation error: $e');
    setState(() {
      _navigationError = e.toString();
      _isLoadingPath = false;
      _navigationPath.clear();
    });
    
    if (mounted) {
       _showMessage(
           AppLocalizations.of(context)?.translate('navigation_error_message') ?? 'Navigation error: ${e.toString()}', isError: false,
       );
      
    }
    return false;
  }
}

Widget _buildMapMarker({required IconData icon, required Color color}) {
  return Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: color.withOpacity(0.8),
      shape: BoxShape.circle,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.3),
          blurRadius: 4,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Icon(
      icon,
      color: Colors.white,
      size: 18,
    ),
  );
}

// Update your existing _convertX and _convertY methods to use the new canvas size
double _convertX(double xMeters) {
  const double storeWidthMeters = 20.0;
  const canvasWidth = 1500.0; // Updated from 1100.0 to 1500.0
  
  // Direct conversion without wrong offset
  double clampedX = xMeters.clamp(0.0, storeWidthMeters);
  double pixelX = (clampedX / storeWidthMeters) * canvasWidth;
  return pixelX.clamp(20.0, canvasWidth - 20.0);
}

double _convertY(double yMeters) {
  const double storeHeightMeters = 12.0;
  const canvasHeight = 800.0; // Updated from 700.0 to 800.0
  
  // Direct conversion without wrong offset
  double clampedY = yMeters.clamp(0.0, storeHeightMeters);
  double pixelY = (clampedY / storeHeightMeters) * canvasHeight;
  return pixelY.clamp(20.0, canvasHeight - 20.0);
}

Future<void> _fetchStoreLayout1() async {
  try {
    final response = await http.get(Uri.parse('http://localhost:8001/store-layout')).timeout(
    Duration(seconds: 10),
    onTimeout: () {
      throw TimeoutException('Backend not responding');
    },
  );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      setState(() {
        _storeLayout = data['layout'];
      });
      print(AppLocalizations.of(context)?.translate('fetched_store_layout') ?? '✅ Fetched store layout: ${data['layout']}');
    } else {
      print(AppLocalizations.of(context)?.translate('failed_to_fetch_store_layout') ?? '❌ Failed to fetch store layout: ${response.statusCode}');
    }
  } catch (e) {
    print(AppLocalizations.of(context)?.translate('error_fetching_store_layout') ?? '❌ Error fetching store layout: $e');
  }
}

Widget _buildSimpleMap(double productX, double productY, String aisle, String shelf, String productName) {
  const double storeWidthMeters = 20.0;
  const double storeHeightMeters = 12.0;
  const canvasWidth = 1500.0;  // Changed from 1100.0 to 1500.0
  const canvasHeight = 800.0;  // Changed from 700.0 to 800.0

  // Fetch store layout if not already loaded
  if (_storeLayout == null) {
    _fetchStoreLayout1();
  }

  return Container(
    width: canvasWidth,
    height: canvasHeight,
    decoration: BoxDecoration(
      color: Colors.grey[100], // Simple background color instead of image
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.grey.shade300),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // Store layout (aisles in gray)
          if (_storeLayout != null)
            Positioned.fill(
              child: CustomPaint(
                size: const Size(canvasWidth, canvasHeight),
                painter: StoreLayoutPainter(
                  aisles: _storeLayout!['aisles'] ?? [],
                  storeWidthMeters: storeWidthMeters,
                  storeHeightMeters: storeHeightMeters,
                  canvasWidth: canvasWidth,
                  canvasHeight: canvasHeight,
                ),
              ),
            ),
            
          // Navigation path overlay
          if (_navigationPath.isNotEmpty && !_isLoadingPath)
            Positioned.fill(
              child: CustomPaint(
                size: const Size(canvasWidth, canvasHeight),
                painter: NavigationPathPainter(
                  pathPoints: _navigationPath,
                  showDirections: true,
                ),
              ),
            ),
            
          // Debug grid
          if (_showDebugGrid)
            Positioned.fill(
              child: CustomPaint(
                size: const Size(canvasWidth, canvasHeight),
                painter: CoordinateGridPainter(),
              ),
            ),
            
          // Loading overlay
          if (_isLoadingPath)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)?.translate('calculating_optimal_route') ?? 'Calculating optimal route...',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            
          // Product marker
          Positioned(
            left: _convertX(productX) - 15, // Use the updated _convertX method
            top: _convertY(productY) - 15,  // Use the updated _convertY method
            child: _buildMapMarker(
              icon: Icons.local_offer,
              color: Colors.red,
            ),
          ),

          // Cart marker
          if (cartX > 0 && cartY > 0)
            Positioned(
              left: _convertX(cartX) - 15,  // Use the updated _convertX method
              top: _convertY(cartY) - 15,   // Use the updated _convertY method
              child: _buildMapMarker(
                icon: Icons.shopping_cart,
                color: Colors.blue,
              ),
            ),
            
          // Route information panel
          if (_navigationPath.isNotEmpty && !_isLoadingPath)
            Positioned(
              top: 10,
              right: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: canvasWidth * 0.25, // Adjusted for larger canvas
                  maxHeight: canvasHeight * 0.7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (_isRouteInfoExpanded)
                      Container(
                        constraints: BoxConstraints(
                          maxHeight: canvasHeight * 0.6,
                        ),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.95),
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.15),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.green.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Icon(
                                      Icons.route,
                                      color: Colors.green,
                                      size: 14,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      AppLocalizations.of(context)?.translate('route_details') ?? 'Route Details',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _buildCompactRouteMetric(
                                icon: Icons.straighten,
                                label: AppLocalizations.of(context)?.translate('distance') ?? 'Distance',
                                value: '${_routeDistance.toStringAsFixed(1)}m',
                                color: Colors.blue,
                              ),
                              const SizedBox(height: 8),
                              _buildCompactRouteMetric(
                                icon: Icons.location_on,
                                label: AppLocalizations.of(context)?.translate('waypoints') ?? 'Waypoints',
                                value: '${_navigationPath.length}',
                                color: Colors.orange,
                              ),
                              const SizedBox(height: 8),
                              _buildCompactRouteMetric(
                                icon: Icons.access_time,
                                label: AppLocalizations.of(context)?.translate('est_time') ?? 'Est. Time',
                                value: '${(_routeDistance / 1.2).ceil()}s',
                                color: Colors.purple,
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('route_summary') ?? 'Route Summary',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 11,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      AppLocalizations.of(context)?.translate('from_cart_coordinates') ?? 'From: Cart (${cartX.toStringAsFixed(1)}, ${cartY.toStringAsFixed(1)})',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey.shade600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      AppLocalizations.of(context)?.translate('to_product_name') ?? 'To: $productName',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey.shade600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      AppLocalizations.of(context)?.translate('aisle_location') ?? 'Aisle: $aisle',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey.shade600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    GestureDetector(
                      onTap: () {
                        InactivityService().reset();
                        setState(() {
                          _isRouteInfoExpanded = !_isRouteInfoExpanded;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.2),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.route, color: Colors.green, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              '${_routeDistance.toStringAsFixed(1)}m',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _isRouteInfoExpanded
                                  ? Icons.keyboard_arrow_up
                                  : Icons.keyboard_arrow_down,
                              size: 14,
                              color: Colors.grey.shade600,
                            ),
                          ],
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
  );
}

// Compact helper widget for route metrics
Widget _buildCompactRouteMetric({
  required IconData icon,
  required String label,
  required String value,
  required Color color,
}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Icon(icon, color: color, size: 12),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      Text(
        value,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  );
}

// Add method to toggle debug grid
void _toggleDebugGrid() {
  InactivityService().reset();
  setState(() {
    _showDebugGrid = !_showDebugGrid;
  });
}

Widget _buildMapPopup() {
  if (_currentMapProduct == null) {
    print(AppLocalizations.of(context)?.translate('warning_current_map_product_null') ?? 'Warning: _currentMapProduct is null in _buildMapPopup');
    return const SizedBox.shrink();
  }

  final product = _currentMapProduct!;
  final productX = product['productX']?.toDouble() ?? 0.0;
  final productY = product['productY']?.toDouble() ?? 0.0;
  final aisle = product['aisle']?.toString() ?? (AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown');
  final shelf = product['shelve']?.toString() ?? (AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown');
  final productName = product['name']?.toString() ?? (AppLocalizations.of(context)?.translate('unknown_product') ?? 'Unknown Product');

  print(AppLocalizations.of(context)?.translate('building_map_popup_for_product') ?? 'Building map popup for $productName at ($productX, $productY)');

  return Positioned.fill(
    child: Container(
      color: Colors.black.withOpacity(0.7),
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 1850,
            height: 960,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF1E3A8A), // Deep blue
                  const Color(0xFF3B82F6), // Bright blue
                  const Color(0xFF1E40AF), // Medium blue
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                  spreadRadius: 5,
                ),
              ],
              border: Border.all(
                color: Colors.white.withOpacity(0.2),
                width: 2,
              ),
            ),
            padding: const EdgeInsets.all(5),
            child: Stack(
              children: [
                // Main layout: Left panel (full height) and Right side (header + map)
                Row(
                  children: [
                    // Left Panel - Controls and Information Only (Full Height)
                    Expanded(
                      flex: 1,
                      child: Container(
                        margin: const EdgeInsets.only(right: 5),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.3),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.1),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Navigation status info
                            if (_isNavigating)
                              Container(
                                padding: const EdgeInsets.all(16),
                                margin: const EdgeInsets.only(bottom: 16),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.green.withOpacity(0.2),
                                      Colors.green.withOpacity(0.1),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.green.withOpacity(0.4), width: 2),
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: Colors.green.withOpacity(0.3),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(Icons.navigation, color: Colors.white, size: 24),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      AppLocalizations.of(context)?.translate('navigation_active') ?? 'Navigation Active',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      AppLocalizations.of(context)?.translate('percent_complete') ?? '${(_routeProgress * 100).toInt()}% Complete',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // Route info
                            if (_navigationPath.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.all(16),
                                margin: const EdgeInsets.only(bottom: 20),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.blue.withOpacity(0.2),
                                      Colors.blue.withOpacity(0.1),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.blue.withOpacity(0.4), width: 2),
                                ),
                                child: Column(
                                  children: [
                                    _buildRouteInfoItem(
                                      icon: Icons.straighten,
                                      label: AppLocalizations.of(context)?.translate('distance') ?? 'Distance',
                                      value: '${_routeDistance.toStringAsFixed(1)}m',
                                      color: Colors.blue,
                                    ),
                                    const SizedBox(height: 16),
                                    _buildRouteInfoItem(
                                      icon: Icons.timeline,
                                      label: AppLocalizations.of(context)?.translate('waypoints') ?? 'Waypoints',
                                      value: '${_navigationPath.length}',
                                      color: Colors.orange,
                                    ),
                                    const SizedBox(height: 16),
                                    _buildRouteInfoItem(
                                      icon: Icons.timer,
                                      label: AppLocalizations.of(context)?.translate('est_time') ?? 'Est. Time',
                                      value: '${(_routeDistance / 1.2).ceil()}s',
                                      color: Colors.purple,
                                    ),
                                  ],
                                ),
                              ),

                            // Control buttons
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  // Find Route button
                                  if (cartX > 0 && cartY > 0)
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      child: _buildStyledButton(
                                        onPressed: (_isLoadingPath || _isNavigating) ? null : () async {
                                          InactivityService().reset();
                                          final success = await _calculateNavigationPath(productX, productY);
                                          if (success) {
                                            print(AppLocalizations.of(context)?.translate('route_calculated_successfully') ?? 'Route calculated successfully');
                                          }
                                        },
                                        icon: _isLoadingPath ? null : Icons.route,
                                        label: _isLoadingPath ? (AppLocalizations.of(context)?.translate('calculating') ?? 'Calculating...') : (AppLocalizations.of(context)?.translate('find_route') ?? 'Find Route'),
                                        color: Colors.green,
                                        isLoading: _isLoadingPath,
                                      ),
                                    ),

                                  // Start Navigation button
                                  if (_navigationPath.isNotEmpty && !_isNavigating)
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      child: _buildStyledButton(
                                        onPressed: () {
                                          InactivityService().reset();
                                          _startNavigation(productX, productY);
                                        },
                                        icon: Icons.navigation,
                                        label: AppLocalizations.of(context)?.translate('start_navigation') ?? 'Start Navigation',
                                        color: Colors.blue,
                                      ),
                                    ),

                                  // Stop Navigation button
                                  if (_isNavigating)
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      child: _buildStyledButton(
                                        onPressed: _stopNavigation,
                                        icon: Icons.stop,
                                        label: AppLocalizations.of(context)?.translate('stop_navigation') ?? 'Stop Navigation',
                                        color: Colors.red,
                                      ),
                                    ),

                                  // Clear Route button
                                  if (_navigationPath.isNotEmpty)
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      child: _buildStyledButton(
                                        onPressed: () {
                                          InactivityService().reset();
                                          setState(() {
                                            _navigationPath.clear();
                                            _routeDistance = 0.0;
                                            _isNavigating = false;
                                            _routeProgress = 0.0;
                                            _currentWaypointIndex = 0;
                                          });
                                        },
                                        icon: Icons.clear,
                                        label: AppLocalizations.of(context)?.translate('clear_route') ?? 'Clear Route',
                                        color: Colors.orange,
                                      ),
                                    ),

                                  // Debug Grid Toggle button
                                  Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 20),
                                    child: _buildStyledButton(
                                      onPressed: _toggleDebugGrid,
                                      icon: _showDebugGrid ? Icons.grid_off : Icons.grid_on,
                                      label: _showDebugGrid ? (AppLocalizations.of(context)?.translate('hide_grid') ?? 'Hide Grid') : (AppLocalizations.of(context)?.translate('show_grid') ?? 'Show Grid'),
                                      color: _showDebugGrid ? Colors.orange : Colors.grey[600]!,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Cart status info
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: cartX <= 0 || cartY <= 0
                                      ? [
                                          Colors.orange.withOpacity(0.2),
                                          Colors.orange.withOpacity(0.1),
                                        ]
                                      : [
                                          Colors.green.withOpacity(0.2),
                                          Colors.green.withOpacity(0.1),
                                        ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: cartX <= 0 || cartY <= 0
                                      ? Colors.orange.withOpacity(0.4)
                                      : Colors.green.withOpacity(0.4),
                                  width: 2,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: cartX <= 0 || cartY <= 0
                                          ? Colors.orange.withOpacity(0.3)
                                          : Colors.green.withOpacity(0.3),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      cartX <= 0 || cartY <= 0 ? Icons.warning : Icons.shopping_cart,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    cartX <= 0 || cartY <= 0
                                        ? (AppLocalizations.of(context)?.translate('waiting_for_cart_position') ?? 'Waiting for cart position...')
                                        : (AppLocalizations.of(context)?.translate('cart_position') ?? 'Cart Position'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  if (cartX > 0 && cartY > 0)
                                    Text(
                                      '(${cartX.toStringAsFixed(1)}, ${cartY.toStringAsFixed(1)})',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    
                    // Right Side - Product Header + Map
                    Expanded(
                      flex: 6,
                      child: Column(
                        children: [
                          // Product Info Section (moved back to right side top)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 32),
                            margin: const EdgeInsets.only(bottom: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.3),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.1),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.location_on,
                                        color: Colors.white,
                                        size: 32,
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Text(
                                        '$productName Location',
                                        style: const TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                                                                    letterSpacing: 0.5,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    'Aisle: $aisle | Shelf: $shelf',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          
                          // Map Panel
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.fromLTRB(5, 0, 0, 0),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.3),
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.2),
                                    blurRadius: 15,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(17),
                                child: _buildSimpleMap(
                                  productX,
                                  productY,
                                  aisle,
                                  shelf,
                                  productName,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                
                // Enhanced Close button (X) in top right corner
                Positioned(
                  top: 0,
                  right: 0,
                  child: GestureDetector(
                    onTap: () {
                      InactivityService().reset();
                      if (_isDisposed || !mounted) return;
                      setState(() {
                        _showMapPopup = false;
                        _currentMapProduct = null;
                        _positionUpdateTimer?.cancel();
                        _pathUpdateTimer?.cancel();
                        _navigationPath.clear();
                        _isNavigating = false;
                      });
                    },
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(35),
                          border: Border.all(color: Colors.white.withOpacity(0.3)),
                        ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 45,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// Helper method for route info items
Widget _buildRouteInfoItem({
  required IconData icon,
  required String label,
  required String value,
  required Color color,
}) {
  return Column(
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          color: Colors.white,
          size: 24,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        label,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.white70,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    ],
  );
}

// Helper method for styled buttons
Widget _buildStyledButton({
  required VoidCallback? onPressed,
  IconData? icon,
  required String label,
  required Color color,
  bool isLoading = false,
}) {
  return ElevatedButton(
    onPressed: onPressed,
    style: ElevatedButton.styleFrom(
      backgroundColor: color,
      disabledBackgroundColor: Colors.grey[600],
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      elevation: 8,
      shadowColor: color.withOpacity(0.4),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isLoading)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        else if (icon != null)
          Icon(
            icon,
            color: Colors.white,
            size: 20,
          ),
        if (icon != null || isLoading) const SizedBox(width: 12),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
///////////////////////////////////////////////////////////////////////////
 @override
void dispose() {
  _isDisposed = true;
  _isNavigating = true; // ✅ Prevent any new operations
  
  // ✅ Cancel all timers
  _cancelBagRemovalTimeoutTimer();
  _cancelBagRemovalTimer();
  _cancelBagReturnTimer();
  _cancelUnscannedTimer();
  
  // ✅ Stop polling
  _cleanupWeightPolling();
  
  // ✅ Clear dialog context
  _dialogContext = null;
  
  // ✅ Close weight controller
  _weightController.close();
  _camera1Controller.close();
  _camera2Controller.close();
  _frameUpdateTimer?.cancel();
  _socketSubscription1?.cancel();
  _socketSubscription2?.cancel();
  _udpSocket1?.close();
  _udpSocket2?.close();
  _libcameraProcess1?.kill(ProcessSignal.sigkill);
  _libcameraProcess2?.kill(ProcessSignal.sigkill);
  _isLoadingMap = false;
  _mediaUpdateCheckTimer?.cancel();
  _cancelAllSubscriptions();
  _navigationSubscription?.cancel();
  _animationController.dispose();
  _pathUpdateTimer?.cancel();
  _searchController.removeListener(_onSearchChanged);
  _searchController.dispose();
  _weightPollingTimer?.cancel();
  weightPollingTimer?.cancel();
  _weightValidationTimer?.cancel();
  _cancelIncorrectProductTimer(); // NEW
  //_popupTimer?.cancel();
  _popupAnimationController.dispose();
  _barcodeController.dispose();
  _barcodeFocusNode.dispose();
  _dialogBarcodeFocusNode?.dispose();

    _proximityCheckTimer?.cancel();
    _positionUpdateTimer?.cancel();
    _positionSubscription?.cancel();
    widget.bluetoothService.stopCartTracking();
    _sliderTimer?.cancel();
    _pageController?.dispose();
    _dialogDebounceTimer?.cancel();

    for (var player in _videoPlayers) {
      try {
        player?.dispose();
      } catch (e) {
       //log.log('Error disposing player: $e', level: LogLevel.error);
      }
    }
    _videoPlayers.clear();
    _videoControllers.clear();

    _isDisposed = true;
  
    // Close sockets
    _udpSocket?.close();
    _switchTimer?.cancel();
    _timer?.cancel();
    _closeAllDialogs(); 
    stopStream();
    super.dispose();
  }

// Add this method to handle search within dialog
void _onSearchChangedInDialog(StateSetter setDialogState) async {
  if (_isDisposed || !mounted) return;
  final query = _searchController.text.trim().toLowerCase();
  
  if (query.isEmpty && _selectedCategories.isEmpty) {
    setDialogState(() {
      _searchResults = [];
    });
    return;
  }

  try {
    final allProducts = await dbHelper.getAllProducts();
    
    List<Map<String, dynamic>> filtered = allProducts;
    
    // First filter by categories if any are selected
    if (_selectedCategories.isNotEmpty) {
      filtered = filtered.where((product) {
        final productCategory = product['categories'];
        if (productCategory == null) return false;
        return _selectedCategories.contains(productCategory);
      }).toList();
    }
    
    // Then filter by search text if provided
    if (query.isNotEmpty) {
      filtered = filtered.where((product) {
        final name = product['name']?.toString().toLowerCase() ?? '';
        final barcode = product['barcode']?.toString().toLowerCase() ?? '';
        
        // ✅ FIX: Check if ANY word in the name starts with the query
        final nameWords = name.split(RegExp(r'\s+')); // Split by whitespace
        final matchesName = nameWords.any((word) => word.startsWith(query));
        
        return matchesName || barcode.startsWith(query);
      }).toList();
    }

    if (mounted) {
      setDialogState(() {
        _searchResults = filtered;
      });
    }
  } catch (e) {
   //log.log('Error searching products: $e', level: LogLevel.error);
  }
}
List<int> _selectedCategories = [];
Timer? _debounce;
void _onSearchChanged() async {
  if (_isDisposed || !mounted) return;
  final query = _searchController.text.trim().toLowerCase();
  
  if (query.isEmpty && _selectedCategories.isEmpty) {
    setState(() {
      _searchResults = [];
    });
    return;
  }

  try {
    final allProducts = await dbHelper.getAllProducts();
    
    List<Map<String, dynamic>> filtered = allProducts;
    
    // First filter by categories if any are selected
    if (_selectedCategories.isNotEmpty) {
      filtered = filtered.where((product) {
        final productCategory = product['categories'];
        if (productCategory == null) return false;
        return _selectedCategories.contains(productCategory);
      }).toList();
    }
    
    // Then filter by search text if provided
    if (query.isNotEmpty) {
      filtered = filtered.where((product) {
        final name = product['name']?.toString().toLowerCase() ?? '';
        final barcode = product['barcode']?.toString().toLowerCase() ?? '';
        
        // ✅ FIX: Check if ANY word in the name starts with the query
        final nameWords = name.split(RegExp(r'\s+')); // Split by whitespace
        final matchesName = nameWords.any((word) => word.startsWith(query));
        
        return matchesName || barcode.startsWith(query);
      }).toList();
    }

    if (mounted) {
      setState(() {
        _searchResults = filtered;
      });
    }
  } catch (e) {
   //log.log('Error searching products: $e', level: LogLevel.error);
  }
}

List<Map<String, dynamic>>? _cachedCategoriesPLU;
Future<List<Map<String, dynamic>>> _loadCategoriesPLU() async {
  // Return cached data if available
  if (_cachedCategoriesPLU != null) {
    return _cachedCategoriesPLU!;
  }
  
  try {
    // Get all categories
    final allCategories = await dbHelper.getCategories();
    
    // Get all PLU products
    final allProducts = await dbHelper.getAllProducts();
    final pluProducts = allProducts.where((product) => product['plu'] == 1).toList();
    
    // Get unique category codes that have PLU products
    final categoriesWithProducts = <dynamic>{};
    for (final product in pluProducts) {
      final productCategory = product['categories'];
      if (productCategory != null) {
        categoriesWithProducts.add(productCategory);
      }
    }
    
    // Filter categories to only include those with PLU products
    final filteredCategories = allCategories.where((category) {
      return category['code'] != null && categoriesWithProducts.contains(category['code']);
    }).toList();
    
    // Cache the filtered result
    _cachedCategoriesPLU = filteredCategories;
    return _cachedCategoriesPLU!;
  } catch (e) {
   //log.log('Error loading categories: $e', level: LogLevel.error);
    return [];
  }
}

List<Map<String, dynamic>>? _cachedCategories;
Future<List<Map<String, dynamic>>> _loadCategories() async {
  // Return cached data if available
  if (_cachedCategories != null) {
    return _cachedCategories!;
  }
  
  try {
    // Get all categories
    final allCategories = await dbHelper.getCategories();
    
    // Get all PLU products
    final allProducts = await dbHelper.getAllProducts();
    
    // Get unique category codes that have PLU products
    final categoriesWithProducts = <dynamic>{};
    for (final product in allProducts) {
      final productCategory = product['categories'];
      if (productCategory != null) {
        categoriesWithProducts.add(productCategory);
      }
    }
    
    // Filter categories to only include those with PLU products
    final filteredCategories = allCategories.where((category) {
      return category['code'] != null && categoriesWithProducts.contains(category['code']);
    }).toList();
    
    // Cache the filtered result
    _cachedCategories = filteredCategories;
    return _cachedCategories!;
  } catch (e) {
   //log.log('Error loading categories: $e', level: LogLevel.error);
    return [];
  }
}

void _onLookUpSearchChanged(StateSetter setDialogState) async {
  if (_isDisposed || !mounted) return;
  final query = _searchController.text.trim().toLowerCase();
  
  // Show PLU products if categories are selected OR if there's search text
  if (query.isEmpty && _selectedCategories.isEmpty) {
    setDialogState(() {
      _searchResults = [];
    });
    return;
  }

  try {
    final allProducts = await dbHelper.getAllProducts();
    
    // First filter to get only PLU products (plu = 1)
    List<Map<String, dynamic>> pluProducts = allProducts.where((product) {
      final isPlu = product['plu'] == 1;
      return isPlu;
    }).toList();
    
    List<Map<String, dynamic>> filtered = pluProducts;
    
    // Then filter by categories if any are selected
    if (_selectedCategories.isNotEmpty) {
      filtered = filtered.where((product) {
        final productCategory = product['categories'];
        if (productCategory == null) return false;
        
        // Check if product's category matches any selected category
        return _selectedCategories.contains(productCategory);
      }).toList();
    }
    
    // Then filter by search text if provided
    if (query.isNotEmpty) {
      filtered = filtered.where((product) {
        final name = product['name']?.toString().toLowerCase() ?? '';
        final barcode = product['barcode']?.toString().toLowerCase() ?? '';
        return name.startsWith(query) || barcode.startsWith(query);
      }).toList();
    }

    if (mounted) {
      setDialogState(() {
        _searchResults = filtered;
      });
    }
  } catch (e) {
   //log.log('Error searching PLU products: $e', level: LogLevel.error);
  }
}
bool _hasTriggeredInitialPluSearch = false;
// New Look Up Dialog Method - Shows only PLU products without categories
void _showLookUpDialog() {
  InactivityService().reset();
  if (_isSearchDialogOpen) return;
  setState(() {
    _isSearchDialogOpen = true;
    _showKeyboard = false;
    _searchController.clear();
    _searchResults = [];
    _selectedCategories = [4]; // Add this for category filtering
    _hasTriggeredInitialPluSearch = false;
  });

  final focusNode = FocusNode();

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      // Existing keyboard logic remains unchanged
      if (_showKeyboard) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showKeyboard) {
      showModalBottomSheet(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.9,
          minWidth: MediaQuery.of(context).size.width * 0.9,
        ),
        builder: (context) => Container(
          padding: const EdgeInsets.all(16),
          child: CustomKeyboard(
            controller: _searchController,
            onDone: () {
              Navigator.pop(context);
              _showKeyboard = false;
              focusNode.requestFocus();
            },
            locale: widget.currentlocal,
          ),
        ),
      ).whenComplete(() {
        if (mounted) {
          _showKeyboard = false;
          focusNode.requestFocus();
        }
      });
    }
        });
      }

      return StatefulBuilder(
        builder: (context, setDialogState) {
           // Trigger initial search with pre-selected Fruits category
          // Then inside showDialog builder, BEFORE return WillPopScope:
          if (!_hasTriggeredInitialPluSearch && _selectedCategories.isNotEmpty) {
            _hasTriggeredInitialPluSearch = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _onLookUpSearchChanged(setDialogState);
              }
            });
          }
          void textChangeListener() {
            try {
             //log.log('Look Up text changed: "${_searchController.text}"', level: LogLevel.debug);
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 500), () {
                _onLookUpSearchChanged(setDialogState); // New method for PLU search
              });
            } catch (e, stackTrace) {
             //log.log('Error in Look Up textChangeListener: $e\n$stackTrace', level: LogLevel.error);
            }
          }

          _searchController.removeListener(textChangeListener);
          _searchController.addListener(textChangeListener);

          return WillPopScope(
            onWillPop: () async => false,
            child: AlertDialog(
              contentPadding: const EdgeInsets.all(16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.9,
                height: MediaQuery.of(context).size.height * 0.95,
                child: Stack(
                  children: [
                    Column(
                      children: [
                        const SizedBox(height: 60),
                        // Search TextField
                        TextField(
                          controller: _searchController,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)?.translate('search_plu_products') ?? 'Search PLU Products',
                            border: const OutlineInputBorder(),
                            filled: true,
                            labelStyle: TextStyle(fontSize: 25),
                            fillColor: Colors.grey.shade50,
                            prefixIcon: const Icon(Icons.search_outlined),
                            contentPadding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                          ),
                          style: const TextStyle(fontSize: 40),
                          onTap: () {
                            InactivityService().reset();
                            if (!_showKeyboard) {
                              setDialogState(() {
                                _showKeyboard = true;
                              });
                              showModalBottomSheet(
                                context: context,
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                                ),
                                isScrollControlled: true,
                                constraints: BoxConstraints(
                                  maxWidth: MediaQuery.of(context).size.width * 0.9,
                                  minWidth: MediaQuery.of(context).size.width * 0.9,
                                ),
                                builder: (context) => Container(
                                  padding: const EdgeInsets.all(16),
                                  
                                  child: CustomKeyboard(
                                    controller: _searchController,
                                    onDone: () {
                                      Navigator.pop(context);
                                      setDialogState(() {
                                        _showKeyboard = false;
                                      });
                                      focusNode.requestFocus();
                                    },
                                    locale: widget.currentlocal,
                                  ),
                                ),
                              ).whenComplete(() {
                                setDialogState(() {
                                  _showKeyboard = false;
                                });
                                focusNode.requestFocus();
                              });
                            }
                          },
                          onChanged: (value) {
                            try {
                              InactivityService().reset();
                             //log.log('Look Up TextField onChanged: "$value"', level: LogLevel.debug);
                              _searchController.text = value;
                              _searchController.selection = TextSelection.fromPosition(
                                TextPosition(offset: value.length),
                              );
                            } catch (e, stackTrace) {
                             //log.log('Error in Look Up onChanged: $e\n$stackTrace', level: LogLevel.error);
                            }
                          },
                          onSubmitted: (value) {
                            focusNode.requestFocus();
                          },
                        ),
                         const SizedBox(height: 16),
                        
                        // Main content area with categories (30%) and PLU products (70%)
                        Expanded(
                          child: Row(
                            children: [
                              // Categories Section - 30% width
                              Container(
                                width: MediaQuery.of(context).size.width * 0.9 * 0.1,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    
                                    Expanded(
                                      child: FutureBuilder<List<Map<String, dynamic>>>(
                                        future: _loadCategoriesPLU(),
                                        builder: (context, snapshot) {
                                          if (snapshot.connectionState == ConnectionState.waiting) {
                                            return const Center(child: CircularProgressIndicator());
                                          }
                                          
                                          if (!snapshot.hasData || snapshot.data!.isEmpty) {
                                            return Center(
                                              child: Text(
                                                AppLocalizations.of(context)?.translate('no_categories_found') ?? 'No categories found',style: TextStyle(fontSize: 25),
                                              )
                                            );
                                          }

                                          // Deduplicate by 'code'
                                          final seen = <dynamic>{};
                                          final categories = snapshot.data!
                                              .where((c) => c['code'] != null)
                                              .where((c) => seen.add(c['code']))
                                              .toList();
                                          final appDir = Directory.current.path;
                                          
                                          return ListView.builder(
                                            physics: const AlwaysScrollableScrollPhysics(),
                                            itemCount: categories.length,
                                            itemBuilder: (context, index) {
                                              final category = categories[index];
                                              final isSelected = _selectedCategories.contains(category['code']);
                                              
                                              return GestureDetector(
                                                onTap: () {
                                                  InactivityService().reset();
                                                  setDialogState(() {
                                                    if (isSelected) {
                                                      _selectedCategories.remove(category['code']);
                                                    } else {
                                                      _selectedCategories.add(category['code']);
                                                    }
                                                  });
                                                  // Trigger search with new category filter
                                                  _onLookUpSearchChanged(setDialogState);
                                                  // Keep focus on text field after category selection
                                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                                    if (mounted) {
                                                      focusNode.requestFocus();
                                                    }
                                                  });
                                                },
                                                child: Container(
                                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                                  padding: const EdgeInsets.all(5),
                                                  decoration: BoxDecoration(
                                                    border: Border.all(
                                                      color: isSelected ? Colors.blue : Colors.grey,
                                                      width: isSelected ? 3 : 1,
                                                    ),
                                                    borderRadius: BorderRadius.circular(8),
                                                    color: isSelected ? Colors.blue.shade50 : Colors.white,
                                                  ),
                                                  child: Column(
                                                    children: [
                                                      // Category Image
                                                      Container(
                                                        height: 120,
                                                        width: 120,
                                                        child: Image.file(
                                                          File('$appDir/drovver/images/categories/${category['code']}.png'),
                                                          fit: BoxFit.fill,
                                                          errorBuilder: (context, error, stackTrace) {
                                                            return const Icon(Icons.category, size: 40);
                                                          },
                                                        ),
                                                      ),
                                                      const SizedBox(height: 8),
                                                      // Category Description
                                                      Text(
                                                        category['description'] ?? '',
                                                        style: TextStyle(
                                                          fontSize: 20,
                                                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                          color: isSelected ? Colors.blue : Colors.black,
                                                        ),
                                                        textAlign: TextAlign.center,
                                                        maxLines: 2,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              
                              const SizedBox(width: 16),
                              
                              // PLU Products Grid - 70% width
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    InactivityService().reset();
                                   //log.log('PLU product list tapped', level: LogLevel.debug);
                                    focusNode.requestFocus();
                                  },
                                  child: _searchResults.isEmpty
                                      ? Center(
                                          child: Text(
                                            _selectedCategories.isNotEmpty 
                                              ? AppLocalizations.of(context)?.translate('no_plu_products_in_categories') ?? 'No PLU products found in selected categories'
                                              : AppLocalizations.of(context)?.translate('no_plu_products_found') ?? 'No PLU products found',
                                            style: const TextStyle(fontSize: 25)
                                          )
                                        )
                                      : GridView.builder(
                                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: _calculateCrossAxisCount(context) - 1, // Adjust for smaller space
                                            crossAxisSpacing: 12,
                                            mainAxisSpacing: 12,
                                            childAspectRatio: 0.9, // Adjusted for simpler layout
                                          ),
                                          itemCount: _searchResults.length,
                                          itemBuilder: (context, index) {
                                            try {
                                              final product = _searchResults[index];
                                              
                                              return GestureDetector(
                                                onTap: () {
                                                  InactivityService().reset();
                                                 //log.log('PLU Product tapped: ${product['name']}', level: LogLevel.debug);
                                                  _showPluProductPopup(context, product);
                                                },
                                                child: Card(
                                                  elevation: 5,
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10.0),
                                                    child: Column(
                                                      children: [
                                                        // Product Image
                                                        Expanded(
                                                          flex: 3,
                                                          child: Container(
                                                            width: double.infinity,
                                                            child: _buildProductImage(product['barcode'], product['image']),
                                                          ),
                                                        ),
                                                        const SizedBox(height: 10),
                                                        // Product Name
                                                        Expanded(
                                                          flex: 1,
                                                          child: Text(
                                                            (product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed').length > 20 
                                                              ? '${(product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed').substring(0, 15)}...' 
                                                              : (product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed'),
                                                            style: const TextStyle(
                                                              fontSize: 24,
                                                              fontWeight: FontWeight.w600,
                                                            ),
                                                            textAlign: TextAlign.center,
                                                            maxLines: 2,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            } catch (e, stackTrace) {
                                             //log.log('Error building PLU GridView item: $e\n$stackTrace', level: LogLevel.error);
                                              return const SizedBox.shrink();
                                            }
                                          },
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    // X button in top right corner
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        onPressed: () {
                          InactivityService().reset();
                          Navigator.pop(context);
                          setState(() {
                            _isSearchDialogOpen = false;
                            _showKeyboard = false;
                            _selectedCategories = [];
                            _hasTriggeredInitialPluSearch = false;
                          });
                        },
                        icon: const Icon(Icons.close),
                        iconSize: 45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  ).whenComplete(() {
    _debounce?.cancel();
    _searchController.removeListener(() {});
    _searchController.clear();
    focusNode.dispose();
    _barcodeFocusNode.requestFocus();
    if (mounted) {
      setState(() {
        _isSearchDialogOpen = false;
        _showKeyboard = false;
        _selectedCategories = [];
        _hasTriggeredInitialPluSearch = false; 
      });
    }
  });

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      focusNode.requestFocus();
    }
  });
}

void _showSearchDialog() {
  InactivityService().reset();
  if (_isSearchDialogOpen) return;
  setState(() {
    _isSearchDialogOpen = true;
    _showKeyboard = false; // Change this to false
    _searchController.clear();
    _searchResults = [];
    _selectedCategories = [];
  });
  final appDir = Directory.current.path;
  final focusNode = FocusNode();

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      // Existing keyboard logic remains unchanged
      if (_showKeyboard) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showKeyboard) {
            showModalBottomSheet(
              context: context,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              isScrollControlled: true,
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.9,
                minWidth: MediaQuery.of(context).size.width * 0.9,
              ),
              builder: (context) => Container(
                padding: const EdgeInsets.all(16),
                child: CustomKeyboard(
                  controller: _searchController,
                  onDone: () {
                    Navigator.pop(context);
                    _showKeyboard = false;
                    focusNode.requestFocus();
                  },
                  locale: widget.currentlocal,
                ),
              ),
            ).whenComplete(() {
              if (mounted) {
                _showKeyboard = false;
                focusNode.requestFocus();
              }
            });
          }
        });
      }

      return StatefulBuilder(
        builder: (context, setDialogState) {
          void textChangeListener() {
            try {
             //log.log('Text changed: "${_searchController.text}"', level: LogLevel.debug);
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 500), () {
                _onSearchChangedInDialog(setDialogState); // Use the new method
              });
            } catch (e, stackTrace) {
             //log.log('Error in textChangeListener: $e\n$stackTrace', level: LogLevel.error);
            }
          }

          _searchController.removeListener(textChangeListener);
          _searchController.addListener(textChangeListener);

          return WillPopScope(
            onWillPop: () async => false,
            child: AlertDialog(
              contentPadding: const EdgeInsets.all(10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.9,
                height: MediaQuery.of(context).size.height * 0.95,
                child: Stack(
                  children: [
                    Column(
                      children: [
                        // Categories Section
                        Container(
                          height: 195,
                          child: FutureBuilder<List<Map<String, dynamic>>>(
                            future: _loadCategories(),
                            builder: (context, snapshot_new) {
                              if (snapshot_new.connectionState == ConnectionState.waiting) {
                                return const Center(child: CircularProgressIndicator());
                              }
                              
                              if (!snapshot_new.hasData || snapshot_new.data!.isEmpty) {
                                return Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('no_categories_found') ?? 'No categories found',style: TextStyle(fontSize: 25),
                                  )
                                );
                              }

                              // Deduplicate by 'code'
                             final categories = snapshot_new.data!
                              .where((c) => c['code'] != null)
                              .toList();

                              return ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                scrollDirection: Axis.horizontal,
                                itemCount: categories.length,
                                itemBuilder: (context, index) {
                                  final category = categories[index];
                                  final isSelected = _selectedCategories.contains(category['code']);
                                  
                                  return GestureDetector(
                                    onTap: () {
                                      InactivityService().reset();
                                      setDialogState(() {
                                        if (isSelected) {
                                          _selectedCategories.remove(category['code']);
                                        } else {
                                          _selectedCategories.add(category['code']);
                                        }
                                      });
                                      // Trigger search with new category filter and keep focus
                                      _onSearchChangedInDialog(setDialogState); // Use the new method
                                      // Keep focus on text field after category selection
                                      WidgetsBinding.instance.addPostFrameCallback((_) {
                                        if (mounted) {
                                          focusNode.requestFocus();
                                        }
                                      });
                                    },
                                    child: Container(
                                        width: 140,
                                        constraints: const BoxConstraints(
                                          minHeight: 200,  // 👈 Minimum height
                                          maxHeight: 300,  // 👈 Maximum height
                                        ),
                                        margin: const EdgeInsets.symmetric(horizontal: 2),
                                        clipBehavior: Clip.hardEdge,
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: isSelected ? Colors.blue : Colors.grey,
                                            width: isSelected ? 3 : 1,
                                          ),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                height: 120,
                                                width: double.infinity,
                                                clipBehavior: Clip.hardEdge,
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Image.file(
                                                  File('$appDir/drovver/images/categories/${category['code']}.png'),
                                                  fit: BoxFit.fill,
                                                  errorBuilder: (context, error, stackTrace) {
                                                    return const Icon(Icons.category, size: 40);
                                                  },
                                                ),
                                              ),
                                              const SizedBox(height: 0),
                                              Text(
                                                category['description'] ?? '',
                                                style: TextStyle(
                                                  fontSize: 20,
                                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                  color: isSelected ? Colors.blue : Colors.grey.shade700,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                        
                        // Search TextField with category indicators
                        Row(
                          children: [
                            // Selected category indicators
                            if (_selectedCategories.isNotEmpty)
                              Container(
                                height: 100,
                                child: ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  scrollDirection: Axis.horizontal,
                                  shrinkWrap: true,
                                  itemCount: _selectedCategories.length,
                                  itemBuilder: (context, index) {
                                    final categoryCode = _selectedCategories[index];
                                    return Container(
                                      margin: const EdgeInsets.only(right: 8),
                                      child: Stack(
                                        children: [
                                          Container(
                                            width: 100,
                                            height: 200,
                                            decoration: BoxDecoration(
                                              border: Border.all(color: Colors.blue, width: 2),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Image.file(
                                              File('$appDir/drovver/images/categories/$categoryCode.png'),
                                              fit: BoxFit.cover,
                                              errorBuilder: (context, error, stackTrace) {
                                                return const Icon(Icons.category, size: 30);
                                              },
                                            ),
                                          ),
                                          
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                            
                            // Search TextField
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                focusNode: focusNode,
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.of(context)?.translate('search_products') ?? 'Search Products',
                                  labelStyle: TextStyle(fontSize: 25),
                                  border: const OutlineInputBorder(),
                                  filled: true,
                                  fillColor: Colors.grey.shade50,
                                  prefixIcon: const Icon(Icons.search),
                                  contentPadding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                                ),
                                style: const TextStyle(fontSize: 40),
                                onTap: () {
                                  InactivityService().reset();
                                  if (!_showKeyboard) {
                                    setDialogState(() {
                                      _showKeyboard = true;
                                    });
                                    showModalBottomSheet(
                                      context: context,
                                      shape: const RoundedRectangleBorder(
                                        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                                      ),
                                      isScrollControlled: true,
                                      constraints: BoxConstraints(
                                        maxWidth: MediaQuery.of(context).size.width * 0.9,
                                        minWidth: MediaQuery.of(context).size.width * 0.9,
                                      ),
                                      builder: (context) => Container(
                                        padding: const EdgeInsets.all(16),
                                        child: CustomKeyboard(
                                          controller: _searchController,
                                          onDone: () {
                                            Navigator.pop(context);
                                            setDialogState(() {
                                              _showKeyboard = false;
                                            });
                                            focusNode.requestFocus();
                                          },
                                           locale: widget.currentlocal,
                                        ),
                                      ),
                                    ).whenComplete(() {
                                      setDialogState(() {
                                        _showKeyboard = false;
                                      });
                                      focusNode.requestFocus();
                                    });
                                  }
                                },
                                onChanged: (value) {
                                  try {
                                    InactivityService().reset();
                                   //log.log('TextField onChanged: "$value"', level: LogLevel.debug);
                                    _searchController.text = value;
                                    _searchController.selection = TextSelection.fromPosition(
                                      TextPosition(offset: value.length),
                                    );
                                  } catch (e, stackTrace) {
                                   //log.log('Error in onChanged: $e\n$stackTrace', level: LogLevel.error);
                                  }
                                },
                                onSubmitted: (value) {
                                  focusNode.requestFocus();
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        
                        // Products Grid
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              InactivityService().reset();
                             //log.log('Product list tapped', level: LogLevel.debug);
                              focusNode.requestFocus();
                            },
                            child: _searchResults.isEmpty
                                ? Center(
                                    child: Text(
                                      _selectedCategories.isNotEmpty 
                                        ? AppLocalizations.of(context)?.translate('no_products_in_categories') ?? 'No products found in selected categories'
                                        : AppLocalizations.of(context)?.translate('no_products_found') ?? 'No products found',
                                      style: const TextStyle(fontSize: 25)
                                    )
                                  )
                                : GridView.builder(
                                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: _calculateCrossAxisCount(context),
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      childAspectRatio: 0.77,
                                    ),
                                    itemCount: _searchResults.length,
                                    itemBuilder: (context, index) {
                                      // Your existing itemBuilder code remains the same
                                      try {
                                        final product = _searchResults[index];
                                        
                                        return GestureDetector(
                                          onTap: () {
                                            InactivityService().reset();
                                           //log.log('Product tapped: ${product['name']}', level: LogLevel.debug);
                                            if (product['plu'] == 1) {
                                              _showPluProductPopup(context, product);
                                            } else {
                                              _showNonPluProductInfoPopup(context, product);
                                            }
                                          },
                                          child: Card(
                                            elevation: 5,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                            child: Padding(
                                              padding: const EdgeInsets.all(10.0),
                                              child: Column(
                                                children: [
                                                  // Your existing product card content
                                                  SizedBox(
                                                    height: 200,
                                                    width: 350,
                                                    child: _buildProductImage(product['barcode'], product['image']),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Text(
                                                    (product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed').length > 20 
                                                      ? '${(product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed').substring(0, 15)}...' 
                                                      : (product['name'] ?? AppLocalizations.of(context)?.translate('unnamed') ?? 'Unnamed'),
                                                    style: const TextStyle(
                                                      fontSize: 30,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                  const SizedBox(height: 15),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      // Aisle and Shelf info
                                                      Expanded(
                                                        child: Row(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                           
                                                                // Price - Made larger and removed "Price:" prefix
                                                                Text(
                                                                  '\$${product['price']?.toStringAsFixed(2) ?? AppLocalizations.of(context)?.translate('not_available') ?? 'N/A'}',
                                                                  style:  TextStyle(
                                                                    fontSize: 30, // Increased font size
                                                                    fontWeight: FontWeight.bold,
                                                                    //color: Colors.black87,
                                                                    decoration: product['final_price'] < product['price'] 
                                                                    ? TextDecoration.lineThrough
                                                                    : TextDecoration.none,
                                                                    color: product['final_price'] < product['price']
                                                                      ? Colors.red 
                                                                      : Colors.green,
                                                                  ),
                                                                ),
                                                                const SizedBox(width: 20),
                                                              
                                                               if (product['final_price'] < product['price']) ...[
                                                                // Final Price
                                                                Text(
                                                                  _getPriceText(product),
                                                                     style: TextStyle(
                                                                    fontSize: 30,
                                                                    color: product['final_price'] != null &&
                                                                            product['final_price'] < product['price']
                                                                        ? Colors.green
                                                                        : Colors.black87,
                                                                  ),
                                                                ),
                                                              ],
                                                           ],
                                                          ),
                                                         ),
                                                       ],
                                                   ),

                                                  const SizedBox(height: 15),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      // Aisle and Shelf info
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            Text(
                                                              '${AppLocalizations.of(context)?.translate('aisle') ?? 'Aisle'}: ${product['aisle'] ?? ''}',
                                                              style: const TextStyle(fontSize: 25, color: Color.fromARGB(255, 61, 61, 61)),
                                                            ),
                                                            Text(
                                                              '${AppLocalizations.of(context)?.translate('shelf') ?? 'Shelf'}: ${product['shelve'] ?? ''}',
                                                              style: const TextStyle(fontSize: 25, color: Color.fromARGB(255, 61, 61, 61)),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      // Location button
                                                      IconButton(
                                                        onPressed: () {
                                                          InactivityService().reset();
                                                          Navigator.of(context).pop();
                                                          _showMapPopupDialog(product);
                                                        },
                                                        icon: const Icon(Icons.location_on),
                                                        iconSize: 70,
                                                        color: Colors.blue.shade600,
                                                        padding: EdgeInsets.zero,
                                                        constraints: const BoxConstraints(),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      } catch (e, stackTrace) {
                                       //log.log('Error building GridView item: $e\n$stackTrace', level: LogLevel.error);
                                        return const SizedBox.shrink();
                                      }
                                    },
                                  ),
                          ),
                        ),
                      ],
                    ),
                    // X button in top right corner
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        onPressed: () {
                          InactivityService().reset();
                          Navigator.pop(context);
                          setState(() {
                            _isSearchDialogOpen = false;
                            _showKeyboard = false;
                            _selectedCategories = [];
                          });
                        },
                        icon: const Icon(Icons.close),
                        iconSize: 45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  ).whenComplete(() {
    _debounce?.cancel();
    _searchController.removeListener(() {});
    _searchController.clear();
    focusNode.dispose();
    _barcodeFocusNode.requestFocus();
    if (mounted) {
      setState(() {
        _isSearchDialogOpen = false;
        _showKeyboard = false;
        _selectedCategories = [];
      });
    }
  });

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      focusNode.requestFocus();
    }
  });
}

String _getPriceText(Map<String, dynamic> product) {
  double finalPrice = (product['price'] ?? 0.0).toDouble();
  if(globals.customerInfo==null){
    finalPrice = product['price']-product['discountPrice'];
  }else{
    finalPrice = product['price']-(product['discountPrice']+product['couponPrice']+product['loyaltyPrice']);
  }
  if (product['plu']==1 && product['perEachPLU']==1){
    return "\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ?? 'each'}";
  }else if(product['plu']==1 && product['perEachPLU']==0 ){
    String unit = mainglobals.weightUnitCode == 2 
      ? ' ${AppLocalizations.of(context)?.translate('per_lbs') ?? 'per lbs'}' 
      : ' ${AppLocalizations.of(context)?.translate('per_kg') ?? 'per kg'}';
    return '\$${finalPrice.toStringAsFixed(2)}$unit';
  }else if(product['plu']==0 && product['perEachPLU']==0 ){
    return '\$${finalPrice.toStringAsFixed(2)}';
  }else{
    return '';
  }
}

Widget _buildProductImage(String? barcode, String? productName) {
  if (barcode == null || barcode.isEmpty) {
    return _buildPlaceholderImage(productName);
  }
  final appDir = Directory.current.path;
  final imagePath = "$appDir/drovver/images/products/$barcode.png"; // Use absolute path
  final file = File(imagePath);

  // Check if file exists
  if (file.existsSync()) {
    return Image.file(
      file,
      width: 200, // Reduced size for better grid fit
      height: 200,
      fit: BoxFit.contain, // Use contain to avoid stretching
      errorBuilder: (context, error, stackTrace) {
       //log.log('Failed to load image at $imagePath: $error', level: LogLevel.error);
        return _buildPlaceholderImage(productName);
      },
    );
  } else {
   //log.log('Image file not found at $imagePath', level: LogLevel.warning);
    return _buildPlaceholderImage(productName);
  }
}
Widget _buildPlaceholderImage(String? productName) {
  return Container(
    width: 200,
    height: 200,
    color: Colors.white,
    child: Center(
      child: Text(
        productName?.substring(0, 1).toUpperCase() ?? '?',
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
    ),
  );
}
// Helper method to calculate responsive crossAxisCount
int _calculateCrossAxisCount(BuildContext context) {
  final width = MediaQuery.of(context).size.width;
  if (width > 1200) return 5; // Large screens
  if (width > 800) return 4; // Medium screens
  if (width > 600) return 3; // Small tablets
  return 2; // Mobile
}
void _showNonPluProductInfoPopup(BuildContext context, Map<String, dynamic> product) {
 //log.log('Opening non-PLU product popup for: ${product['name']}', level: LogLevel.debug);
  
  setState(() {
    _isNonPluPopupOpen = true; // Set flag when dialog opens
  });
  
  // Ensure the main barcode field keeps focus
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _barcodeFocusNode.requestFocus();
  });
  _playAudio("you_should_scan_this_product_audio");
  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black54,
    builder: (BuildContext context) {
      return WillPopScope(
        onWillPop: () async {
         //log.log('Non-PLU popup closed via back button', level: LogLevel.debug);
          setState(() {
            _isNonPluPopupOpen = false;
          });
          return true;
        },
        child: GestureDetector(
          onTap: () {
            InactivityService().reset();
           //log.log('Non-PLU popup closed via outside tap', level: LogLevel.debug);
            setState(() {
              _isNonPluPopupOpen = false;
            });
            Navigator.of(context).pop();
          },
          child: Stack(
            children: [
              Container(
                color: ThemeManager.instance.getColor('ProductInfoPopup.container.background.color')?.withOpacity(
                  ThemeManager.instance.getOpacity('ProductInfoPopup.container.background.opacity') ?? 0.6
                ) ?? Colors.black.withOpacity(0.6)
              ),
              Center(
                child: GestureDetector(
                  onTap: () {
                    InactivityService().reset();
                    // Keep focus on barcode field when tapping dialog content
                    _barcodeFocusNode.requestFocus();
                  },
                  child: Material(
                    elevation: ThemeManager.instance.getElevation('ProductInfoPopup.container.productCard.elevation') ?? 8,
                    borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                    child: Container(
                      width: MediaQuery.of(context).size.width * 0.36,
                      height: MediaQuery.of(context).size.height * 0.15,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                      ),
                      child: Column(
                        children: [
                          // Product Name Section
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade600,
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                                topRight: Radius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                              ),
                            ),
                            child: Text(
                              product['name'] ?? AppLocalizations.of(context)?.translate('product_details') ?? 'Product Details',
                              style: TextStyle(
                                fontSize: ThemeManager.instance.getFontSize('ProductInfoPopup.container.mainTitleNonPlu.fontSize') ?? 50,
                                fontWeight: ThemeManager.instance.getFontWeight('ProductInfoPopup.container.mainTitleNonPlu.fontWeight') ?? FontWeight.bold,
                                color: ThemeManager.instance.getColor('ProductInfoPopup.container.mainTitleNonPlu.color') ?? Colors.white,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          
                          // Gray line separator
                          Container(
                            height: 1,
                            width: double.infinity,
                            color: ThemeManager.instance.getColor('ProductInfoPopup.container.separator.background.color')?.withOpacity(0.3) ?? Colors.grey.shade300,
                          ),
                          
                          const SizedBox(height: 20),
                          
                          // Main message
                          Text(
                            AppLocalizations.of(context)?.translate('you_should_scan_this_product') ?? 'You should scan this product',
                            style: TextStyle(
                              fontSize: 25,
                              color: Colors.black87,
                              fontWeight: FontWeight.w500,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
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
  ).whenComplete(() {
   //log.log('Non-PLU popup dialog completed', level: LogLevel.debug);
    if (mounted) {
      setState(() {
        _isNonPluPopupOpen = false;
      });
      // Ensure barcode field gets focus back
      _barcodeFocusNode.requestFocus();
    }
  });
}

List<double> _weightReadings = [];
static const int _requiredStableReadings = 3; // Increased from 3 to 8
static const double _stabilityTolerance = 0.005; // Reduced from 0.005 to 0.002 (2g)
DateTime? _firstStableTime;
static const Duration _requiredStableDuration = Duration(milliseconds: 800); // Increased from 250ms to 800ms
static const double _maxConsecutiveVariance = 0.001; // New: Max change between consecutive readings

bool _checkWeightStability(double currentWeight) {
  final isPerEach = _currentScannedProduct?['perEachPLU'] == 1;
  
  // ⭐ For per-each items, just verify item is on scale
  if (isPerEach) {
    // Item must have minimum weight (at least 10g)
    if (currentWeight < 0.010) {
      _weightReadings.clear();
      _firstStableTime = null;
      return false;
    }
    
    // Require stable readings showing weight
    _weightReadings.add(currentWeight);
    if (_weightReadings.length > _requiredStableReadings) {
      _weightReadings.removeAt(0);
    }
    
    // Need enough readings
    if (_weightReadings.length < _requiredStableReadings) {
      _firstStableTime = null;
      return false;
    }
    
    // All readings must show weight above threshold
    bool allAboveThreshold = _weightReadings.every((w) => w >= 0.010);
    
    if (allAboveThreshold) {
      _firstStableTime ??= DateTime.now();
      
      // Check duration requirement
      if (DateTime.now().difference(_firstStableTime!) >= _requiredStableDuration) {
        return true;
      }
    } else {
      _firstStableTime = null;
    }
    
    return false;
  }

  // ⭐ For weight-based items, ENHANCED stability check
  if (currentWeight < 0.005) {
    _weightReadings.clear();
    _firstStableTime = null;
    return false;
  }

  _weightReadings.add(currentWeight);
  
  if (_weightReadings.length > _requiredStableReadings) {
    _weightReadings.removeAt(0);
  }

  if (_weightReadings.length < _requiredStableReadings) {
    _firstStableTime = null;
    return false;
  }

  // ⭐ NEW: Check for consecutive variance (weight still settling)
  bool hasExcessiveConsecutiveChange = false;
  for (int i = 1; i < _weightReadings.length; i++) {
    if ((_weightReadings[i] - _weightReadings[i - 1]).abs() > _maxConsecutiveVariance) {
      hasExcessiveConsecutiveChange = true;
      break;
    }
  }
  
  if (hasExcessiveConsecutiveChange) {
    _firstStableTime = null;
    return false;
  }

  // Check average stability
  double sum = _weightReadings.reduce((a, b) => a + b);
  double average = sum / _weightReadings.length;
  
  bool allStable = _weightReadings.every((reading) {
    return (reading - average).abs() <= _stabilityTolerance;
  });

  if (allStable) {
    _firstStableTime ??= DateTime.now();
    
    // ⭐ Check if stable duration has been met
    if (DateTime.now().difference(_firstStableTime!) >= _requiredStableDuration) {
      return true;
    }
  } else {
    _firstStableTime = null;
  }

  return false;
}
bool _wasStableforPerEach = false;
void _showPluProductPopup(BuildContext context, Map<String, dynamic> product) async{
  _showpluweighting = true;
  
  // ⭐ CLEAR PREVIOUS WEIGHT READINGS
  _weightReadings.clear();
  _firstStableTime = null;
  
  final isPerEach = product['perEachPLU'] == 1;
  double quantityplu = 1.0;
  double finalPrice = (product['final_price'] ?? 0.0).toDouble();
  
  if (globals.customerInfo == null) {
    finalPrice = product['price'] - product['discountPrice']  ?? 0.0;
  } else {
    finalPrice = product['price'] - (product['discountPrice'] ?? 0.0 + product['couponPrice'] ?? 0.0 + product['loyaltyPrice'] ?? 0.0);
  }
  
  bool isDialogMounted = true;
  bool _showDetails = false;

  setState(() {
    _currentScannedProduct = product;
  });

  final appDir = Directory.current.path;
  final image = "$appDir/drovver/images/products/${product['barcode']}.png";
  showDialog(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => StreamBuilder<double>(
      stream: _weightController.stream, // ← Listen to weight changes
      builder: (context, snapshot) {
        // Calculate everything here without dialogSetState
        final valueofweight = (_currentWeight ?? 0.0) - (_totalWeight);
        double quantityOrWeight = max(0.0, valueofweight);
        if (quantityOrWeight <= 0.005) quantityOrWeight = 0.000;
        
        bool isStable = _checkWeightStability(quantityOrWeight);
        
        double totalPrice;
        if (!isPerEach) {
          if(mainglobals.weightUnitCode == 2)
           {
            double kg = double.parse(quantityOrWeight.toStringAsFixed(3));
            double totalPounds = kg * WeightConverter.kgToPoundsFactor;
            totalPrice = totalPounds * finalPrice;
             
           }else
           {
             totalPrice = quantityOrWeight * finalPrice;
           }
        } else {
          totalPrice = quantityplu * finalPrice;
        }
        if (isPerEach) {
          if (isStable && quantityplu > 0 && !_wasStableforPerEach) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _playPriceAudio(double.parse(totalPrice.toStringAsFixed(2)));
            });
          }
        }
        _wasStableforPerEach=isStable;
        return Stack(
          // ... rest of UI code
          children: [
            Container(
              color: ThemeManager.instance.getColor('ProductInfoPopup.container.background.color')?.withOpacity(
                ThemeManager.instance.getOpacity('ProductInfoPopup.container.background.opacity') ?? 0.6
              ) ?? Colors.black.withOpacity(0.6)
            ),
            Center(
              child: Material(
                elevation: ThemeManager.instance.getElevation('ProductInfoPopup.container.productCard.elevation') ?? 8,
                borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.85,
                  height: MediaQuery.of(context).size.height * 0.85,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(ThemeManager.instance.getBorderRadius('ProductInfoPopup.container.borderRadius') ?? 16),
                  ),
                  child: Column(
                    children: [
                      // Product Name Section
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade600,
                        ),
                        child: Text(
                          product['name'] ?? AppLocalizations.of(context)?.translate('product_details') ?? 'Product Details',
                          style: TextStyle(
                            fontSize: ThemeManager.instance.getFontSize('ProductInfoPopup.container.mainTitle.fontSize') ?? 50,
                            fontWeight: ThemeManager.instance.getFontWeight('ProductInfoPopup.container.mainTitle.fontWeight') ?? FontWeight.bold,
                            color: ThemeManager.instance.getColor('ProductInfoPopup.container.mainTitle.color') ?? Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      
                      // Gray line separator
                      Container(
                        height: 1,
                        width: double.infinity,
                        color: ThemeManager.instance.getColor('ProductInfoPopup.container.separator.background.color')?.withOpacity(0.3) ?? Colors.grey.shade300,
                      ),
                      
                      // Main content area with sliding animation
                      Expanded(
                        child: ClipRect(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 5000),
                            transitionBuilder: (Widget child, Animation<double> animation) {
                              final offsetAnimation = Tween<Offset>(
                                begin: _showDetails ? const Offset(-1.0, 0.0) : const Offset(1.0, 0.0),
                                end: Offset.zero,
                              ).animate(animation);
                              
                              return SlideTransition(
                                position: offsetAnimation,
                                child: child,
                              );
                            },
                            child: _showDetails 
                                ? _buildDetailsViewPlu(product, image, () => setState(() => _showDetails = false))
                                : _buildMainViewPlu(product, image, isPerEach, quantityplu, quantityOrWeight, finalPrice, totalPrice, isStable, 
                                    () => setState(() => _showDetails = true),
                                    () {
                                      isDialogMounted = false;
                                     // dialogUpdateTimer?.cancel();
                                      //_startWeightPolling();
                                      Navigator.pop(dialogContext);
                                    },
                                    () {
                                      final productToAdd = Map<String, dynamic>.from(product);
                                      productToAdd['quantity'] = 1.0;
                                      productToAdd['weight'] = quantityOrWeight;
                                      productWeightReal=quantityOrWeight;
                                      productToAdd['finalPrice'] = finalPrice;
                                      productToAdd['total'] = totalPrice;
                                      couponPriceOrigin = product['couponPrice'];
                                      if (globals.customerInfo == null) {
                                        productToAdd['couponPrice'] = 0.0;
                                        productToAdd['loyaltyPrice'] = 0.0;
                                      } else {
                                        productToAdd['couponPrice'] = product['couponPrice'];
                                        productToAdd['loyaltyPrice'] = product['loyaltyPrice'];
                                      }
                                      productToAdd['image'] = image;
                                      productToAdd['isPlu'] = true;
                                      productToAdd['isPerEach'] = isPerEach;
                                      productToAdd['quantityplu'] = quantityplu;
                                      
                                      _addProduct(productToAdd, product);
                                      isDialogMounted = false;
                                     // dialogUpdateTimer?.cancel();
                                      Navigator.pop(dialogContext);
                                      Navigator.pop(dialogContext);
                                      _barcodeFocusNode.requestFocus();
                                    },
                                    (value) => setState(() => quantityplu = value),
                                    !isPerEach, // useLoadCell
                                    (value) => setState(() {
                                      // This is for manual weight input when not using load cell
                                    })
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  ).whenComplete(() {
    _showpluweighting = false;
    isDialogMounted = false;
    //dialogUpdateTimer?.cancel();
    _wasStable = false;
    _weightReadings.clear();
    _firstStableTime = null;
  });
}
bool _wasStable = false;
Widget _buildMainViewPlu(
  Map<String, dynamic> product, 
  String? image, 
  bool isPerEach, 
  double quantityplu, 
  double quantityOrWeight, 
  double finalPrice, 
  double totalPrice, 
  bool isStable,
  VoidCallback onShowDetails,
  VoidCallback onCancel,
  VoidCallback onAddToList,
  Function(double) onQuantityChanged,
  bool useLoadCell,
  Function(String) onWeightChanged
) {
  return Row(
    key: const ValueKey('main_view'),
    children: [
      // Left part - Price Information
      Expanded(
        flex: 2,
        child: Container(
          padding: const EdgeInsets.all(25),
          child: Column(
            children: [
              // Top part - Original Price and Weight
              Expanded(
                flex: 1,
                child: Row(
                  children: [
                    // Original Price section
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            AppLocalizations.of(context)?.translate('original') ?? 'Original',
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (product['price'] == finalPrice)
                          Text(
                              isPerEach
                                  ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ??  'each'}'
                                  : (mainglobals.weightUnitCode == 2 
                                      ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ??  'per lbs'}'
                                      :'\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ??  'per kg'}'),
                              style: TextStyle(
                                fontSize: 80,
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade600,
                              ),
                            )
                          else  
                            Text(
                              '\$${(product['price'] ?? 0.0).toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 50,
                                fontWeight: FontWeight.bold,
                                decoration: TextDecoration.lineThrough,
                                color: Colors.red.shade700,
                              ),
                            ),
                          if (product['price'] != finalPrice) ...[
                            const SizedBox(height: 4),
                           
                            Text(
                              isPerEach
                                  ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('each') ??  'each'}'
                                  : (mainglobals.weightUnitCode == 2 
                                      ? '\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_lbs') ??  'per lbs'}'
                                      :'\$${finalPrice.toStringAsFixed(2)} ${AppLocalizations.of(context)?.translate('per_kg') ??  'per kg'}'),
                              style: TextStyle(
                                fontSize: 80,
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Vertical separator
                    Container(
                      width: 1,
                      height: 350,
                      color: Colors.grey.shade300,
                    ),
                    // Weight section
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                              isPerEach
                                  ? AppLocalizations.of(context)?.translate('quantity') ?? 'Quantity'
                                  : AppLocalizations.of(context)?.translate('weight') ?? 'Weight',
                              style: TextStyle(
                                fontSize: 40,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          const SizedBox(height: 8),
                          if (isPerEach) ...[

                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove, size: 50),
                                  onPressed: () {
                                    InactivityService().reset();
                                    if (quantityplu > 1) {
                                      onQuantityChanged(quantityplu - 1);
                                      _wasStableforPerEach=false;
                                    }
                                  },
                                ),
                                Text(
                                  '${quantityplu.toInt()}',
                                  style: const TextStyle(
                                    fontSize: 60,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black87,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add, size: 50),
                                  onPressed: () {
                                    InactivityService().reset();
                                    if (quantityplu < 100) {
                                      onQuantityChanged(quantityplu + 1);
                                      _wasStableforPerEach=false;
                                      
                                    }
                                  },
                                ),
                              ],
                            ),
                          ] else ...[
                            RepaintBoundary(
                                child: StreamBuilder<double>(
                                  stream: _weightController.stream,
                                  initialData: _currentWeight ?? 0.0,
                                  builder: (context, snapshot) {
                                    final currentWeight = snapshot.data ?? 0.0;
                                    final valueofweight = currentWeight - _totalWeight;
                                    double quantityOrWeight = max(0.0, valueofweight);
                                    if (quantityOrWeight <= 0.005) quantityOrWeight = 0.000;
                                    
                                    bool isStable = _checkWeightStability(quantityOrWeight);
                                    if (isStable && !_wasStable) {
                                      WidgetsBinding.instance.addPostFrameCallback((_) {
                                        _playPriceAudio(double.parse(totalPrice.toStringAsFixed(2)));
                                      });
                                    }
                                    _wasStable =isStable;
                                    return Text(
                                      '${mainglobals.weightUnitCode == 2 ? WeightConverter.formatWeight(double.parse(quantityOrWeight.toStringAsFixed(3))) : quantityOrWeight.toStringAsFixed(3) + ' kg'} ${isStable ? '✓' : ''}',
                                      style: TextStyle(
                                        fontSize: 50,
                                        fontWeight: FontWeight.bold,
                                        color: isStable ? Colors.green.shade700 : Colors.red.shade900,
                                      ),
                                      textAlign: TextAlign.center,
                                    );
                                  },
                                ),
                              ),
                            if (!useLoadCell) ...[
                              const SizedBox(height: 16),
                              SizedBox(
                                width: 200,
                                child: TextField(
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: mainglobals.weightUnitCode == 2 
                                      ? (AppLocalizations.of(context)?.translate('weight_lbs') ?? 'Weight (lbs)')
                                      : (AppLocalizations.of(context)?.translate('weight_kg') ?? 'Weight (kg)'),

                                    border: const OutlineInputBorder(),
                                    filled: true,
                                    fillColor: Colors.grey.shade50,
                                  ),
                                  onChanged: onWeightChanged,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              
              // Bottom part - Total Price
              Expanded(
                flex: 1,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                          AppLocalizations.of(context)?.translate('total') ?? 'Total',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      const SizedBox(height: 5),
                      Text(
                        '\$${totalPrice.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 200,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      /*const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)?.translate('final_price_timer_message') ?? 'Final Price will Apply after 10S, Please drop product in Cart before 10S',
                        style: TextStyle(
                          fontSize: 25,
                          color: Colors.grey.shade600,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),*/
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      
      // Right part - Image and Buttons
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Product Image
              Container(
                height: 600,
                width: 500,
                decoration: BoxDecoration(
                  image: image != null && image.isNotEmpty
                      ? DecorationImage(
                          image: FileImage(File(image)),
                          fit: BoxFit.fill,
                        )
                      : null,
                ),
                child: image == null || image.isEmpty
                    ? Icon(
                        Icons.image,
                        size: ThemeManager.instance.getIconSize('ProductInfoPopup.container.left.image.icon.size') ?? 80,
                        color: ThemeManager.instance.getColor('ProductInfoPopup.container.left.image.icon.color') ?? Colors.grey,
                      )
                    : null,
              ),
              
              const SizedBox(height: 20),
              
              // Buttons
              Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      // Cancel Button
                      ElevatedButton(
                        onPressed: onCancel,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.grey.shade600,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      
                      // Details Button
                      ElevatedButton(
                        onPressed: onShowDetails,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade600,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)?.translate('details') ?? 'Details',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Add to List Button
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: (isPerEach ? (isStable && quantityplu > 0) : (isStable && quantityOrWeight > 0)) 
                          ? Colors.green.shade600 
                          : Colors.grey,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 20),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: (isPerEach ? (isStable && quantityplu > 0) : (isStable && quantityOrWeight > 0)) 
                        ? onAddToList 
                        : null,
                    child: Text(
                      AppLocalizations.of(context)?.translate('add_to_cart') ?? 'Add to Cart',
                      style: TextStyle(
                        fontSize: 45,
                        fontWeight: FontWeight.bold,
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
  );
}

Widget _buildDetailsViewPlu(Map<String, dynamic> product, String? image, VoidCallback onBack) {
  return Container(
    key: const ValueKey('details_view'),
    child: Row(
      children: [
        // Left part - Description and Nutrition (2/3 of popup)
        Expanded(
          flex: 2,
          child: Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Scrollable content
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Description section
                        Text(
                            AppLocalizations.of(context)?.translate('description') ?? 'Description',
                            style: TextStyle(
                              fontSize: 35,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          product['description'] ?? (AppLocalizations.of(context)?.translate('no_description_available') ?? 'No description available'),
                          style: TextStyle(
                            fontSize: 28,
                            color: Colors.grey.shade700,
                            height: 1.5,
                          ),
                        ),
                        
                        const SizedBox(height: 24),
                        
                        // Nutrition Information
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.7),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                ),
                                child: Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('nutrition_information') ?? 'Nutrition Information',
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('calories') ?? 'Calories',
                                product['calories']?.toString() ?? 'N/A',
                                Icons.local_fire_department,
                                Colors.orange,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('protein') ?? 'Protein',
                                product['protein']?.toString() ?? 'N/A',
                                Icons.fitness_center,
                                Colors.blue,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('carbohydrates') ?? 'Carbohydrates',
                                product['carbohydrates']?.toString() ?? 'N/A',
                                Icons.bakery_dining,
                                Colors.amber,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('sugar') ?? 'Sugar',
                                product['sugar']?.toString() ?? 'N/A',
                                Icons.cake,
                                Colors.red,
                              ),
                              _buildNutritionRowImproved(
                                AppLocalizations.of(context)?.translate('fat') ?? 'Fat',
                                product['fat']?.toString() ?? 'N/A',
                                Icons.opacity,
                                Colors.purple,
                                isLast: true,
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
        
        // Right part - Image and Back button (1/3 of popup)
        Expanded(
          flex: 1,
          child: Container(
            padding: const EdgeInsets.all(5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Product Image
                Container(
                  height: 600,
                  width: 500,
                  decoration: BoxDecoration(
                    image: image != null && image.isNotEmpty
                        ? DecorationImage(
                            image: FileImage(File(image)),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: image == null || image.isEmpty
                      ? Icon(
                          Icons.image,
                          size: ThemeManager.instance.getIconSize('ProductInfoPopup.container.left.image.icon.size') ?? 80,
                          color: ThemeManager.instance.getColor('ProductInfoPopup.container.left.image.icon.color') ?? Colors.grey,
                        )
                      : null,
                ),
                
                const SizedBox(height: 20),
                
                // Back button - styled same as Cancel and Details
                ElevatedButton(
                  onPressed: onBack,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    AppLocalizations.of(context)?.translate('back') ?? 'Back',
                    style: TextStyle(
                      fontSize: 40,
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
  );
}
////////////////////////////////////////////////////loyalty section//////////////////////////////

void showCustomCustomerInfoDialog(BuildContext context) {
  if (_isDialogShowing) {
  return;  // Do nothing, ignore the scan
}
_isDialogShowing = true;
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 5000),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
        ),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return Dialog(
        backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
        elevation: 0,
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: 650,
            minWidth: 600,
          ),
          padding: const EdgeInsets.all(20),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 65),
                   // Add the title here
                    Center(
                      child: Text(
                        AppLocalizations.of(context)?.translate('your_profile') ?? 'YOUR PROFILE',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  // Customer details container with image
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300, width: 2),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Customer details on the left
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow(
                                AppLocalizations.of(context)?.translate('name') ?? 'Name',
                                globals.customerInfo?['name'] ?? 'N/A',
                              ),
                              _buildInfoRow(
                                AppLocalizations.of(context)?.translate('last_name') ?? 'Last Name',
                                globals.customerInfo?['lastName'] ?? 'N/A',
                              ),
                              _buildInfoRow(
                                AppLocalizations.of(context)?.translate('phone_number') ?? 'Phone Number',
                                globals.customerInfo?['cellNo'] ?? 'N/A',
                              ),
                              _buildInfoRow(
                                AppLocalizations.of(context)?.translate('loyalty_number') ?? 'Loyalty Number',
                                globals.customerInfo?['loyaltyCode']?.toString() ?? ''
                              ),
                            ],
                          ),
                        ),
                        
                        const SizedBox(width: 20),
                        
                        // Customer image on the right
                        Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300, width: 2),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: _buildCustomerImage(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Close button
                  
                ],
              ),
              
              // Close button (X) in top right corner
              Positioned(
                top: 0,
                right: 0,
                child: GestureDetector(
                  onTap: () {
                    _isDialogShowing = false;
                    Navigator.of(context).pop();
                    InactivityService().reset();
                    debugPrint('Inactivity timer reset due to dialog close');
                  },
                  child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(35),
                          border: Border.all(color: Colors.white.withOpacity(0.3)),
                        ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 45,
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

// Updated _buildInfoRow method
Widget _buildInfoRow(String label, String value) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 200,
        child: Text(
          '$label:',
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: const TextStyle(
            fontSize: 25,
            color: Colors.black87,
          ),
        ),
      ),
    ],
  );
}
void _showCustomerInfoDialog() {
  if (globals.customerInfo == null) return;
  showCustomCustomerInfoDialog(context);
  
}
Future<Map<String, dynamic>?> _promptForCustomerInfo(BuildContext context, bool checkfix) async {
  final cellNoController = TextEditingController();
  final cellNoFocusNode = FocusNode();
  bool keyboardVisible = true; // Show keyboard by default
  String statusMessage = ''; // For displaying messages instead of SnackBar
  _playAudio('scan_your_loyalty_card_or_enter_your_phone_number_audio');
  // ✅ SET BARCODE CONTEXT TO LOYALTY SCANNING
  if (mounted) {
    setState(() {
      _currentBarcodeContext = BarcodeContext.loyaltyScanning;
      _isLoyaltyScanMode = true;
    });
  }

  // Enhanced phone number formatting method
  String _formatPhoneNumber(String input) {
    final digitsOnly = input.replaceAll(RegExp(r'[^0-9]'), '');
    
    if (digitsOnly.length <= 10) {
      if (digitsOnly.length <= 3) {
        return digitsOnly;
      } else if (digitsOnly.length <= 6) {
        return '${digitsOnly.substring(0, 3)}-${digitsOnly.substring(3)}';
      } else if (digitsOnly.length <= 10) {
        return '${digitsOnly.substring(0, 3)}-${digitsOnly.substring(3, 6)}-${digitsOnly.substring(6)}';
      }
    }
    
    return digitsOnly;
  }

  void _focusDialogInputField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!cellNoFocusNode.hasFocus) {
        FocusScope.of(context).requestFocus(cellNoFocusNode);
      }
    });
  }

  void _onDialogInputSubmitted(String input, StateSetter setDialogState) async {
    
    if (input.trim().isEmpty) {
      _playAudio('please_enter_cell_number_audio');
      setDialogState(() {
        statusMessage = AppLocalizations.of(context)?.translate('please_enter_cell_number') ?? 
                       'Please enter cell number';
      });
      return;
    }

    setDialogState(() {
      statusMessage = AppLocalizations.of(context)?.translate('searching') ?? 'Searching...';
    });

    // Determine if input is a phone number or loyalty code
    final cleanInput = input.trim().replaceAll(RegExp(r'[^0-9]'), '');
    
    // Phone numbers are typically 10 digits, loyalty codes are usually longer or different format
    final bool isPhoneNumber = cleanInput.length == 10;
    
    final customer = await widget.apiService.fetchCustomer(
      cellNo: isPhoneNumber ? cleanInput : null,
      loyaltyCode: !isPhoneNumber ? cleanInput : null,
    );
    
    if (customer != null) {
      
      if (mounted) {
        setState(() {
          _isLoyaltyScanMode = false;
          _currentBarcodeContext = BarcodeContext.productScanning; // ✅ Reset context
        });
      }
      
      globals.customerInfo = customer;
      //loyaltyNo=globals.customerInfo?['loyaltyCode'];
      // Clear the input field before closing
      cellNoController.clear();
      
      Navigator.pop(context, customer);
    } else {
      _playAudio('customer_not_found_audio');
      
      // Clear the input field so user can try again
      cellNoController.clear();
      
      setDialogState(() {
        statusMessage = AppLocalizations.of(context)?.translate('customer_not_found') ?? '';
      });
      
      // Re-focus the input field for next scan/input
      _focusDialogInputField();
    }
  }

  // Trigger barcode scanning
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      _focusBarcodeField(); // Trigger barcode scanning for main field (will route to loyalty handler)
    }
  });

  Map<String, dynamic>? result = await showGeneralDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: checkfix,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 500),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
        ),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return Dialog(
        backgroundColor: ThemeManager.instance.getColor(
          'dialog.removal.container.background.gradient.startColor'
        ),
        elevation: 0,
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _focusDialogInputField();
            });

            return Container(
              constraints: const BoxConstraints(
                maxWidth: 650,
                minWidth: 600,
              ),
              padding: const EdgeInsets.all(20),
              child: Stack(
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 60), // Space for close button
                      
                      // Input instruction text
                      Text(
                        AppLocalizations.of(context)?.translate('scan_loyalty_or_enter_phone') ?? 
                        'Scan loyalty code or enter phone number',
                        style: const TextStyle(
                          fontSize: 28,
                          color: Colors.white,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 15),

                      // Enhanced Input Display Area
                      Container(
                        width: double.infinity,
                        height: 100,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300, width: 2),
                          borderRadius: BorderRadius.circular(12),
                          color: Colors.white,
                        ),
                        child: Center(
                          child: TextField(
                            controller: cellNoController,
                            focusNode: cellNoFocusNode,
                            showCursor: false,
                            enableInteractiveSelection: false,
                            style: const TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                              letterSpacing: 2.0,
                            ),
                            textAlign: TextAlign.center,
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              hintText: AppLocalizations.of(context)?.translate('enter_phone_or_loyalty') ?? 
                                       'Enter phone or loyalty code',
                              hintStyle: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 22,
                                fontWeight: FontWeight.normal,
                              ),
                            ),
                            keyboardType: TextInputType.none,
                            onSubmitted: (value) => _onDialogInputSubmitted(value, setDialogState),
                            onChanged: (value) {
                              InactivityService().reset();
                              
                              // Clear status message when user starts typing
                              if (statusMessage.isNotEmpty) {
                                setDialogState(() {
                                  statusMessage = '';
                                });
                              }
                              
                              // Enhanced phone number formatting
                              final digitsOnly = value.replaceAll(RegExp(r'[^0-9]'), '');
                              
                              // Only format if it looks like a phone number (10 digits or less)
                              if (digitsOnly.length <= 10) {
                                final formatted = _formatPhoneNumber(value);
                                if (formatted != value) {
                                  // Calculate new cursor position
                                  int newCursorPosition = formatted.length;
                                  
                                  cellNoController.value = TextEditingValue(
                                    text: formatted,
                                    selection: TextSelection.collapsed(
                                      offset: newCursorPosition,
                                    ),
                                  );
                                }
                              } else {
                                // For loyalty numbers (more than 10 digits), don't format
                                if (digitsOnly != value) {
                                  cellNoController.value = TextEditingValue(
                                    text: digitsOnly,
                                    selection: TextSelection.collapsed(
                                      offset: digitsOnly.length,
                                    ),
                                  );
                                }
                              }
                            },
                            onTap: () {
                              setDialogState(() {
                                keyboardVisible = true;
                              });
                              InactivityService().reset();
                            },
                          ),
                        ),
                      ),
                      
                      const SizedBox(height: 15),

                      // Status Message Area (replaces SnackBar)
                      Container(
                        width: double.infinity,
                        height: 50,
                        child: Center(
                          child: statusMessage.isNotEmpty
                              ? Text(
                                  statusMessage,
                                  style: TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w600,
                                    color: statusMessage.contains('not found') || 
                                           statusMessage.contains('enter') 
                                        ? Colors.red.shade300 
                                        : Colors.white70,
                                  ),
                                  textAlign: TextAlign.center,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),

                      const SizedBox(height: 5),

                      // Enhanced Custom numeric keyboard
                      if (keyboardVisible) ...[
                        Container(
                          height: 610,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: Colors.grey.shade300, width: 2),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: CustomJustNumericKeyboard(
                              controller: cellNoController,
                              onFocusRequest: _focusDialogInputField,
                              formatPhoneNumber: _formatPhoneNumber,
                              onSubmit: () => _onDialogInputSubmitted(
                                cellNoController.text, 
                                setDialogState
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  
                  // Close button (X) in top right corner
                  Positioned(
                    top: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () {
                        // ✅ RESET CONTEXT WHEN CLOSING
                        if (mounted) {
                          setState(() {
                            _currentBarcodeContext = BarcodeContext.productScanning;
                            _isLoyaltyScanMode = false;
                          });
                        }
                        
                        Navigator.pop(dialogContext);
                        InactivityService().reset();
                      },
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(35),
                          border: Border.all(color: Colors.white.withOpacity(0.3)),
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 45,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  // ✅ CLEANUP AND RESET CONTEXT
  cellNoController.dispose();
  cellNoFocusNode.dispose();
  
  if (mounted) {
    setState(() {
      _currentBarcodeContext = BarcodeContext.productScanning;
      _isLoyaltyScanMode = false;
    });
  }

  return result;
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
  /////////////////////////////////////////////////////////////
  Future<void> _fetchOfferProducts() async {
    try {
      final products = await dbHelper.getOfferProducts();
      if (mounted && !_isDisposed) {
        setState(() {
          _offerProducts = products;
        });
      }
    } catch (e) {
     //log.log('Error fetching offer products: $e', level: LogLevel.error);
    }
  }
/////////////////////////////////////////////////////////////my Shopping List /////////////////////////////////////////
// Add these variables to your class
List<Map<String, dynamic>> _shoppingListProducts = [];
bool _showShoppingList1 = false;

// Add the shopping list button handler
void _showShoppingList() async {
  InactivityService().reset();
  
  // Check if customer is logged in
  if (globals.customerInfo == null) {
    final customer = await _promptForCustomerInfo(context, false);
    if (customer != null && mounted) {
      setState(() {
        globals.customerInfo = customer;
        _recalculateProductPrices();
        _updateTotal();
      });
    } else {
      return; // User cancelled or no customer found
    }
  }
  
  // If we have customer info, show shopping list
  if (globals.customerInfo != null) {
    await _loadAndShowShoppingList();
  }
}

Future<void> _loadAndShowShoppingList() async {
  try {
    final loyaltyCode = globals.customerInfo?['loyaltyCode']?.toString() ?? '';
    if (loyaltyCode.isEmpty) {
      _showMessage(
           AppLocalizations.of(context)?.translate('no_loyalty_code') ?? 'No loyalty code found', isError: false,
       );
      
      return;
    }
    
    // Fetch shopping list from server
    final shoppingListItems = await widget.apiService.fetchShoppingList(loyaltyCode);
    
    if (shoppingListItems.isNotEmpty && mounted) {
      // Get product details from local database for each shopping list item
      final List<Map<String, dynamic>> enrichedItems = [];
      
      for (final item in shoppingListItems) {
        final productId = item['id_product'];
        final product = await dbHelper.getProductById(productId);
        
        if (product != null) {
          // Check if this product is already in the cart
          bool isInCart = _products.any((cartProduct) => 
            cartProduct['id'].toString() == productId.toString()
          );
          
          final appDir = Directory.current.path;
          enrichedItems.add({
            'code': item['code'],
            'id_product': productId,
            'loyaltyCode': item['loyaltyCode'],
            'id': product['id'],
            'name': product['name'],
            'price': product['price'],
            'final_price': product['final_price'],
            'image': '$appDir/drovver/images/products/${product['barcode']}.png',
            'barcode': product['barcode'],
            'description': product['description'],
            'tax': product['tax'],
            'aisle': product['aisle'],
            'shelve': product['shelve'],
            'productX': product['productX'],
            'productY': product['productY'],
            'adv': product['adv'],
            'discountPrice': product['discountPrice'],
            'loyaltyPrice': product['loyaltyPrice'],
            'couponPrice': product['couponPrice'],
            'isInCart': isInCart,
          });
        }
      }
      
      setState(() {
        _shoppingListProducts = enrichedItems;
        _showShoppingList1 = true;
      });
      
      // Hide shopping list after 20 seconds and show daily offers again
      Timer(const Duration(seconds: 20), () {
        if (mounted) {
          setState(() {
            _showShoppingList1 = false;
          });
        }
      });
      
     //log.log('Shopping list loaded with ${_shoppingListProducts.length} items', level: LogLevel.info);
    } else {
      // Show message that shopping list is empty
      _showMessage(
           AppLocalizations.of(context)?.translate('shopping_list_empty') ?? 'Your shopping list is empty', isError: false,
       );
      
    }
  } catch (e) {
   //log.log('Error loading shopping list: $e', level: LogLevel.error);
    _showMessage(
            AppLocalizations.of(context)?.translate('error_loading_shopping_list') ?? 'Error loading shopping list', isError: false,
       );
    
  }
}
// Update the shopping list status checking method to be more efficient:
void _updateShoppingListStatus() {
  if (_showShoppingList1 && _shoppingListProducts.isNotEmpty) {
    setState(() {
      for (int i = 0; i < _shoppingListProducts.length; i++) {
        final productId = _shoppingListProducts[i]['id_product'];
        bool isInCart = _products.any((cartProduct) => 
          cartProduct['id'].toString() == productId.toString()
        );
        _shoppingListProducts[i]['isInCart'] = isInCart;
      }
    });
  }
}
//bool _isNavigating = false; // Add this flag

void _handleGoHome() async {
    print('🏠 Home button pressed');
    
    // Reset inactivity timer
    InactivityService().reset();
    
    // Check conditions
    if (!mounted || _isNavigating) {
      print('⚠️ Already navigating or not mounted');
      return;
    }
    
    if (_products.isNotEmpty) {
      print('⚠️ Products list not empty, cannot go home');
      return;
    }
    
    print('✅ Conditions met, navigating to home');
    
    // Set navigation flag
    _isNavigating = true;
    _weightPollingGeneration++;
    _weightValidationGeneration++;
    
    // Stop weight polling
    _stopWeightPolling();
    
    try {
      // Reset LEDs
      try {
       
        await http
          .get(Uri.parse('http://localhost:8001/led/red/off'))
          .timeout(Duration(milliseconds: 1000));
        
        print('✅ LEDs reset');
      } catch (e) {
        print('❌ Error with LEDs: $e');
      }
     
      // Navigate back
      print('🔄 Calling onNavigateBack callback');
      widget.onNavigateBack();
      
      print('✅ Successfully navigated to home');
    } catch (e) {
      print('❌ Error navigating to home: $e');
      
      // Reset flag if navigation fails
      _isNavigating = false;
      
      if (mounted && widget.isActive) {
        _startWeightPolling();
      }
    }
  }

///////////////////////////////////////////////////////////////////Widget Main/////////////////////////////////////////////
@override
Widget build(BuildContext context) {
  return LayoutBuilder(
    builder: (context, constraints) {
      if (!_isLayoutComplete) { 
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_isDisposed && mounted) {
          setState(() => _isLayoutComplete = true);
        }
      });
      }
      return GestureDetector(
        onTap: () {
          if (!_isDisposed && mounted) {
            InactivityService().reset();
            if (_isRemovalDialogShowing && _dialogBarcodeFocusNode != null) {
              if (!_dialogBarcodeFocusNode.hasFocus) {  
                _dialogBarcodeFocusNode.requestFocus();
              }
            } else {
              _focusBarcodeField();
            }
          }
        },
        onPanDown: (_) {
          if (!_isDisposed && mounted) {
            InactivityService().reset();
            if (_isRemovalDialogShowing && _dialogBarcodeFocusNode != null) {
              if (!_dialogBarcodeFocusNode.hasFocus) {  
                _dialogBarcodeFocusNode.requestFocus();
              }
            } else {
              _focusBarcodeField();
            }
          }
        },
        behavior: HitTestBehavior.opaque,
        child: Stack(
        children: [
          Scaffold(
         // key: _scaffoldKey,
          body: SafeArea(
            child: Column(
              children: [
                // Taskbar
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.blue.shade600,
                        Colors.blue.shade800,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Left side buttons
                      Row(
                        children: [
                          _buildTaskbarStaticButton(
                            icon: Icons.shopping_basket_outlined,
                            label: AppLocalizations.of(context)?.translate('look_up') ?? 'Look Up',
                            onPressed: () {
                              if (!_isValidating) {
                                _showLookUpDialog();
                              }
                            },
                          ),
                          const SizedBox(width: 15),
                          _buildTaskbarStaticButton(
                            icon: Icons.search,
                            label: AppLocalizations.of(context)?.translate('search') ?? 'Search',
                            onPressed: () {
                              if (!_isValidating) {
                                _showSearchDialog();
                              }
                            },
                          ),
                          const SizedBox(width: 15),
                          _buildTaskbarStaticButton(
                            icon: Icons.shopping_cart_outlined,
                            label: AppLocalizations.of(context)?.translate('shopping_list') ?? 'Shopping List',
                            onPressed: _showShoppingList,
                          ),
                          const SizedBox(width: 15),
                          if (_products.isEmpty)
                            _buildTaskbarStaticButton(
                              icon: Icons.arrow_back,
                              label: AppLocalizations.of(context)?.translate('home') ?? 'Home',
                              onPressed: () => _handleGoHome(),
                            ),
                        ],
                      ),
                      
                      // Right side buttons
                      Row(
                        children: [
  
                          _buildProfileButton(),
                          const SizedBox(width: 15),
                          // ✅ NEW: Map button
                          _buildTaskbarStaticButton(
                            icon: Icons.map,
                            label: AppLocalizations.of(context)?.translate('map') ?? 'Map',
                            onPressed: () {
                              InactivityService().reset();
                              _showMapLayoutDialog();
                            },
                          ),
                          const SizedBox(width: 15),
                         _buildTaskbarStaticButton(
                            icon: Icons.help,
                            label: AppLocalizations.of(context)?.translate('help') ?? 'Help',
                            backgroundColor: _isHelpActive ? Colors.red : null,
                            onPressed: () async {
                              InactivityService().reset();
                              
                              print('🔘 CLICKED! _isHelpActive before: $_isHelpActive');
                              
                              // Store what we want to do
                              final shouldTurnOn = !_isHelpActive;
                              
                              // Update state immediately
                              setState(() {
                                _isHelpActive = !_isHelpActive;
                              });
                              
                              print('🔄 State changed! _isHelpActive after: $_isHelpActive');
                              if(shouldTurnOn)
                              {
                                _showMessage(
                                    AppLocalizations.of(context)?.translate('help_is_on_the_way') ?? 'Help is on the way. Please continue shopping.', isError: false,
                                );
                              _playAudio("help_is_on_the_way_audio");
                              }
                              // Make HTTP call (don't revert on error)
                              try {
                                final url = shouldTurnOn 
                                    ? 'http://localhost:8001/led/red/on'
                                    : 'http://localhost:8001/led/red/off';
                                
                                print('📡 HTTP: $url');
                                
                                final response = await http.get(Uri.parse(url)).timeout(
                                  const Duration(milliseconds: 500),
                                  onTimeout: () {
                                      throw TimeoutException('Backend not responding');
                                    },
                                );
                                
                                print('✅ Response: ${response.statusCode} - ${response.body}');
                                
                              } catch (e) {
                                print('❌ HTTP Error: $e');
                                // DON'T revert state - just log the error
                              }
                            },
                          ),
                          const SizedBox(width: 15),
                          // Date and Time Widget
                          _buildDateTimeWidget(),
                          const SizedBox(width: 15),      
                          _buildCameraPreviewButton(),    
                        ],
                      ),
                    ],
                  ),
                ),
                
                // Main content area (rest remains the same)
                Expanded(
                  child: Stack(
                    children: [
                      Container(
                        margin: const EdgeInsets.fromLTRB(5,5,5,10),
                        child: Row(
                          children: [
                            // Left side - 45% (Daily Offers + Special Offers Slider)
                            Expanded(
                              flex: 45,
                              child: Column(
                                children: [
                                  // Daily Offers / Shopping List - Top section
                                  Expanded(
                                    flex: 5,
                                    child: Container(
                                      width: double.infinity,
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
                                      child: Column(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: _showShoppingList1 
                                                  ? Colors.green.withOpacity(0.7) 
                                                  : const Color(0xFF2196F3).withOpacity(0.7),
                                              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                            ),
                                            child: Center(
                                              child: Text(
                                                _showShoppingList1 
                                                    ? (AppLocalizations.of(context)?.translate('my_shopping_list') ?? 'My Shopping List')
                                                    : (AppLocalizations.of(context)?.translate('daily_offers') ?? 'Daily Offers'),
                                                style: const TextStyle(
                                                  fontSize: 25,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: _showShoppingList1
                                                ? _buildShoppingListView()
                                                : _buildDailyOffersView(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  
                                  const SizedBox(height: 5),
                                  
                                  // Special Offers Slider - Bottom section
                                  Expanded(
                                    flex: 5,
                                    child: Container(
                                      width: double.infinity,
                                      child: _buildSpecialOffersSlider(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            
                            const SizedBox(width: 5),
                            
                            // Right side - 55% (Product List + Bottom section)
                            Expanded(
                              flex: 55,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.8),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.5),
                                      offset: const Offset(4, 4),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: [
                                    // Header with columns
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.blue.withOpacity(0.7),
                                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                      ),
                                      child: Row(
                                        children: [
                                          const Expanded(
                                            flex: 4,
                                            child: Text(
                                              '',
                                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                              textAlign: TextAlign.left,
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              AppLocalizations.of(context)?.translate('coupon') ?? 'Coupon',
                                              style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Colors.white),
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              AppLocalizations.of(context)?.translate('loyalty') ?? 'Loyalty',
                                              style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Colors.white),
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              AppLocalizations.of(context)?.translate('qty') ?? 'QTY',
                                              style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Colors.white),
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              AppLocalizations.of(context)?.translate('price') ?? 'Price',
                                              style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Colors.white),
                                              textAlign: TextAlign.right,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    
                                    // Product List
                                    Expanded(
                                      child: _products.isEmpty
                                          ? Center(
                                              child: Text(
                                                AppLocalizations.of(context)?.translate('your_cart_is_empty') ?? 'Your cart is empty',
                                                style: TextStyle(fontSize: 32,fontWeight: FontWeight.bold),
                                              ),
                                            )
                                          : ListView.builder(
                                              physics: const AlwaysScrollableScrollPhysics(),
                                              itemCount: _products.length,
                                              itemBuilder: (context, index) {
                                                final product = _products[_products.length - 1 - index];
                                                final price = product['price'] ?? 0.0;
                                                bool isPlu = product['isPlu'] ?? false;
                                                bool isPerEach = product['isPerEach'] ?? false;
                                                final tax = product['tax'] ?? 0;
                                                final image = product['image'];
                                                double discount = product['discountPrice'] ?? 0.0;
                                                double coupon = product['caouponPrice'] ?? 0.0;
                                                double loyalty = product['loyaltyPrice'] ?? 0.0;
                                                double totalplu = product['total'] ?? 0.0;
                                                final finalPricePlu= product['finalPricePlu'] ?? 0.0;
                                                
                                                if (globals.customerInfo == null) {
                                                  coupon = product['couponPrice'] ?? 0.0;
                                                  loyalty = 0.0;
                                                }
                                                
                                                double finalPrice = _calculateFinalPrice(totalplu,price, discount, 0.0, 0.0, isPlu, isPerEach);
                                                product['finalPrice'] = finalPrice;
                                                product['couponPrice'] = coupon;
                                                product['loyaltyPrice'] = loyalty;
                                                int quantity = product['quantity'] ?? 1;
                                                final total = _calculateFinalPrice(totalplu,price, discount,coupon, loyalty, isPlu, isPerEach) * quantity;

                                                return Card(
                                                  margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
                                                  elevation: 2,
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                                    child: Row(
                                                      crossAxisAlignment: CrossAxisAlignment.center,
                                                      children: [
                                                        // Product info (image + name + price)
                                                        Expanded(
                                                          flex: 4,
                                                          child: Row(
                                                            children: [
                                                              // Image
                                                              image != null && image.isNotEmpty
                                                                  ? Container(
                                                                      width: 100,
                                                                      height: 100,
                                                                      decoration: BoxDecoration(
                                                                        borderRadius: BorderRadius.circular(8),
                                                                        image: DecorationImage(
                                                                          image: FileImage(File(image)),
                                                                          fit: BoxFit.cover,
                                                                        ),
                                                                      ),
                                                                    )
                                                                  : Container(
                                                                      width: 100,
                                                                      height: 100,
                                                                      decoration: BoxDecoration(
                                                                        color: Colors.grey.shade200,
                                                                        borderRadius: BorderRadius.circular(8),
                                                                      ),
                                                                      child: Center(
                                                                        child: Text(
                                                                          product['name']?.substring(0, 1) ?? '?',
                                                                          style: const TextStyle(fontSize: 24),
                                                                        ),
                                                                      ),
                                                                    ),
                                                              const SizedBox(width: 8),
                                                              // Name and Price Details
                                                              Expanded( 
                                                                child: 
                                                                Column( 
                                                                  crossAxisAlignment: CrossAxisAlignment.start, 
                                                                  mainAxisAlignment: MainAxisAlignment.center, 
                                                                  children: [ 
                                                                    Text( product['name'] ?? (AppLocalizations.of(context)?.translate('unnamed_product') ?? 'Unnamed Product'), 
                                                                    style: const TextStyle(fontSize: 30), overflow: TextOverflow.ellipsis, ), // Original price (no strikethrough if same as final) 
                                                                    if (price == double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPlu, isPerEach)))
                                                                    Text(
                                                                        _getFinalPrice(finalPrice, finalPricePlu, isPlu, isPerEach),
                                                                        style: const TextStyle(fontSize: 25),
                                                                      )
                                                                    else
                                                                    Text( '\$${price.toStringAsFixed(2)}', 
                                                                    style: TextStyle( decoration: price == double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPlu, isPerEach)) ? null : TextDecoration.lineThrough, 
                                                                    color: price == double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPlu, isPerEach)) ? null : Colors.red, fontSize: 25, ), ), // Always show tax indicator if tax == 1 
                                                                    if (tax == 1) 
                                                                    const Padding( 
                                                                      padding: EdgeInsets.only(left: 4.0), 
                                                                      child: Text('(A)', style: TextStyle(fontSize: 12, color: Colors.grey)), ),
                                                                       // Final price (only show if different from original) 
                                                                    if (price != double.parse(_getFinalPrice_Compare(finalPrice, finalPricePlu, isPlu, isPerEach))) 
                                                                      Text( _getFinalPrice(finalPrice, finalPricePlu, isPlu, isPerEach), 
                                                                      style: const TextStyle(fontSize: 25),
                                                                      ), 
                                                                     ],
                                                                    ),
                                                                 )
                                                            ],
                                                          ),
                                                        ),
                                                        
                                                        // Coupon
                                                        Expanded(
                                                          flex: 2,
                                                          child: GestureDetector(
                                                            onTap: () {
                                                              if (!_isDisposed && mounted) {
                                                                InactivityService().reset();
                                                                _promptForCouponBarcode(context, product).then((couponPrice) {
                                                                  if (couponPrice != null && mounted) {
                                                                    setState(() {
                                                                      product['couponPrice'] = couponPrice;
                                                                      final price = product['price'] ?? 0.0;
                                                                      final discount = product['discountPrice'] ?? 0.0;
                                                                      final loyalty = product['loyaltyPrice'] ?? 0.0;
                                                                      final isPlu = product['isPlu'] ?? false;
                                                                      final isPerEach = product['isPerEach'] ?? false;
                                                                      final totalplu = product['total'] ?? 0.0;
                                                                      product['finalPrice'] = _calculateFinalPrice(totalplu, price, discount, 0.0, 0.0, isPlu, isPerEach);
                                                                      _updateTotal();
                                                                    });
                                                                  }
                                                                });
                                                              }
                                                            },
                                                            child: Column(
                                                              mainAxisAlignment: MainAxisAlignment.center,
                                                              children: [
                                                                Icon(
                                                                  Icons.local_offer,
                                                                  color: (product['couponPrice'] ?? 0.0) == 0.0 ? Colors.grey : Colors.red,
                                                                  size: 35,
                                                                ),
                                                                const SizedBox(height: 4),
                                                                Text(
                                                                  '\$${(product['couponPriceOrigin'] ?? 0.0).toStringAsFixed(2)}',
                                                                   style: TextStyle(
                                                                      fontSize:  (product['couponPrice'] ?? 0.0) == 0.0 ? 24 : 26,
                                                                      color: (product['couponPrice'] ?? 0.0) == 0.0 ? Colors.grey : Colors.red,
                                                                    ),
                                                                  textAlign: TextAlign.center,
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        ),
                                                        
                                                        // Loyalty
                                                        Expanded(
                                                          flex: 2,
                                                          child: Text(
                                                            '\$${loyalty.toStringAsFixed(2)}',
                                                            style: const TextStyle(fontSize: 26),
                                                            textAlign: TextAlign.center,
                                                          ),
                                                        ),
                                                        
                                                        // Quantity
                                                        Expanded(
                                                          flex: 2,
                                                          child: Text(
                                                            _getDisplayText(product, isPlu, isPerEach),
                                                            style: const TextStyle(fontSize: 26),
                                                            textAlign: TextAlign.center,
                                                          ),
                                                        ),
                                                        
                                                        // Total Price
                                                        Expanded(
                                                          flex: 2,
                                                          child: Text(
                                                            '\$${total.toStringAsFixed(2)}',
                                                            style: const TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
                                                            textAlign: TextAlign.right,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                    ),
                                    
                                    // Bottom section with cameras and summary
                                    Container(
                                      height: 320,
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade100,
                                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                                      ),
                                      child: Row(
                                        children: [
                                          // Left side - Summary and Checkout
                                          Expanded(
                                            flex: 3,
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                // Summary information
                                                Column(
                                                  children: [
                                                    // Number of items
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                                      decoration: BoxDecoration(
                                                        color: Colors.white,
                                                        borderRadius: BorderRadius.circular(8),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black.withOpacity(0.1),
                                                            blurRadius: 3,
                                                            offset: const Offset(1, 1),
                                                          ),
                                                        ],
                                                      ),
                                                      child: Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          Text(
                                                                AppLocalizations.of(context)?.translate('items') ?? 'Items:',
                                                                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w500),
                                                              ),
                                                          Text(
                                                            '${_products.length}',
                                                            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    
                                                    const SizedBox(height: 8),
                                                    
                                                    // Savings
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                                      decoration: BoxDecoration(
                                                        color: Colors.white,
                                                        borderRadius: BorderRadius.circular(8),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black.withOpacity(0.1),
                                                            blurRadius: 3,
                                                            offset: const Offset(1, 1),
                                                          ),
                                                        ],
                                                      ),
                                                      child: Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          Text(
                                                              AppLocalizations.of(context)?.translate('savings') ?? 'Savings:',
                                                              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w500),
                                                            ),
                                                          Text(
                                                            '\$${_discountAmount.toStringAsFixed(2)}',
                                                            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Colors.green),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    
                                                    const SizedBox(height: 8),
                                                    
                                                    // Subtotal
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                                      decoration: BoxDecoration(
                                                        color: Colors.white,
                                                        borderRadius: BorderRadius.circular(8),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black.withOpacity(0.1),
                                                            blurRadius: 3,
                                                            offset: const Offset(1, 1),
                                                          ),
                                                        ],
                                                      ),
                                                      child: Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          Text(
                                                              AppLocalizations.of(context)?.translate('subtotal_invoice') ?? 'Subtotal:',
                                                              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w500),
                                                            ),
                                                          Text(
                                                            '\$${subtotal.toStringAsFixed(2)}',
                                                            style: const TextStyle(fontSize: 35, fontWeight: FontWeight.bold),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                
                                                const SizedBox(height: 16),
                                                
                                                // Checkout button with basket icon
                                                Row(
                                                  children: [
                                                    // Basket icon on the left
                                                    FilledBasketIcon(
                                                      fillPercentage: _basketFillPercentage,
                                                      size: 72,
                                                      fillColor: Colors.blue,
                                                      emptyColor: Colors.grey.shade400,
                                                    ),
                                                    const SizedBox(width: 12),
                                                    // Checkout button
                                                    Expanded(
                                                      child: ElevatedButton(
                                                        style: ElevatedButton.styleFrom(
                                                          backgroundColor: (_totalWeight >= 40.0 || _products.isEmpty || (_hasWineProducts && !_ageVerified)) 
                                                              ? Colors.grey
                                                              : Colors.blue,
                                                          padding: const EdgeInsets.symmetric(vertical: 15),
                                                          shape: RoundedRectangleBorder(
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                        ),
                                                       onPressed: () {
                                                            if (_products.isEmpty) {
                                                              // optional: show "Cart is empty"
                                                              return;
                                                            }
                                                            
                                                            if (_totalWeight >= 40.0) {
                                                              // optional: show "Basket too heavy"
                                                              return;
                                                            }
                                                            
                                                            if (_hasWineProducts && !_ageVerified) {
                                                              _playAudio('age_verification_required_message_audio');
                                                              _showMessage(AppLocalizations.of(context)?.translate('age_verification_required_message') ?? 
                                                                 'AGE VERIFICATION IS REQUIRED FOR THIS PRODUCT, HELP IS ON THE WAY.',isError: false,secondsVariable: 5); 
                                                                return;
                                                            }
                                                            _handleCheckout();
                                                          },
                                                          child: Row(
                                                          mainAxisAlignment: MainAxisAlignment.center,
                                                          children: [
                                                            if (_hasWineProducts && !_ageVerified)
                                                              Padding(
                                                                padding: const EdgeInsets.only(right: 10),
                                                                child: Icon(
                                                                  Icons.wine_bar,
                                                                  color: Colors.black87,
                                                                  size: 45,
                                                                ),
                                                              ),
                                                            Column(
                                                              mainAxisSize: MainAxisSize.min,
                                                              children: [
                                                                Text(
                                                                  AppLocalizations.of(context)?.translate('checkout') ?? 'Checkout',
                                                                  style: const TextStyle(fontSize: 30, color: Colors.white),
                                                                ),
                                                                if (_hasWineProducts && !_ageVerified)
                                                                  Padding(
                                                                    padding: const EdgeInsets.only(top: 2),
                                                                    child: Text(
                                                                      AppLocalizations.of(context)?.translate('age_verification_required') ?? 'Age Verification Required',
                                                                      style: const TextStyle(fontSize: 18, color: Colors.black87),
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
                                              ],
                                            ),
                                          ),
                                          
                                          const SizedBox(width: 16),
                                          
                                          // Right side - Cameras
                                          // Right side - Cameras
                                          Expanded(
                                            flex: 2,
                                            child: RepaintBoundary( // ✅ ADD: Isolate from parent rebuilds
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withOpacity(0.7),
                                                  borderRadius: BorderRadius.circular(8),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black.withOpacity(0.3),
                                                      blurRadius: 5,
                                                      offset: const Offset(2, 2),
                                                    ),
                                                  ],
                                                ),
                                                child: Stack(
                                                  children: [
                                                    // Main camera (Camera 1) - OPTIMIZED
                                                    OptimizedCameraView( // ✅ REPLACED
                                                      frameStream: _camera1Controller.stream,
                                                      width: 480,  // Match your container width
                                                      height: 300, // Match your container height
                                                      borderRadius: BorderRadius.circular(8),
                                                      fit: BoxFit.cover,
                                                      noStreamMessage: AppLocalizations.of(context)?.translate('no_stream_available_camera_1') ?? 
                                                                      'No stream available (Camera 1)',
                                                    ),
                                                  ],
                                                ),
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
                      
                      // Overlay elements
                      if (_isLayoutComplete) _buildBarcodeField(),
                      if (_showProductPopup && _currentScannedProduct != null) _buildProductInfoPopup(),      
                      if (_showMapPopup && _currentMapProduct != null) _buildMapPopup(),
                      if (_showOfferPopup && _currentOfferProduct != null) _buildAdvertisementPopup(),
                    ],
                  ),
                ),
              ],
            ),
          ),
         ),
         // ✅ Red light frame overlay
        if (_isHelpActive)
          IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 5000),
              opacity: 1.0,
              child: CustomPaint(
                painter: RedGlowPainter(),
                child: Container(),
              ),
            ),
          ),
           if (_isYellowLedOn)
          IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 5000),
              opacity: 1.0,
              child: CustomPaint(
                painter: YellowGlowPainter(),
                child: Container(),
              ),
            ),
          ),
        ],
       ),
      );
    },
  );
}

//////////////////////////////////////////////////Map//////////////////////////////////////////////////
bool _hasEverLoadedMap = false;     // true after first successful load
bool _isBackgroundRefreshing = false; // true during periodic fetch, false otherwise

void _showMapLayoutDialog() {
  Timer? refreshTimer;
  bool isDialogActive = true;
  final transformationController = TransformationController();

  // Safe state update helper
  void safeSetState(StateSetter setDialogState, VoidCallback fn) {
    if (isDialogActive && mounted) {
      try {
        setDialogState(fn);
      } catch (e) {
        print('Error updating dialog state: $e');
      }
    }
  }

  // Safe fetch with control over whether it's initial or background
  Future<void> safeFetchLayout(StateSetter setDialogState, {bool isInitial = false}) async {
    if (!isDialogActive) return;

    try {
      await _fetchStoreLayout(isInitial: isInitial);
      safeSetState(setDialogState, () {
        // State updated successfully
      });
    } catch (e) {
      print('Error fetching layout: $e');
    }
  }

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          // Initial setup – only once
          if (refreshTimer == null) {
            // First-time full load if we have no data yet
            if (!_hasEverLoadedMap && _storeWidth == 0.0 && !_isLoadingMap) {
              safeFetchLayout(setDialogState, isInitial: true);
            }

            // Start background refresh timer (silent updates)
            refreshTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
              if (!isDialogActive || !mounted) {
                timer.cancel();
                return;
              }
              safeFetchLayout(setDialogState, isInitial: false);
            });
          }

          return WillPopScope(
            onWillPop: () async {
              isDialogActive = false;
              refreshTimer?.cancel();
              refreshTimer = null;
              return true;
            },
            child: Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.all(20),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.95,
                height: MediaQuery.of(context).size.height * 0.9,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Header
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.blue.shade700, Colors.blue.shade900],
                        ),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.map, color: Colors.white, size: 28),
                              const SizedBox(width: 12),
                              Text(
                                AppLocalizations.of(context)?.translate('store_map') ?? 'Store Map',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              // Zoom In
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline, color: Colors.white, size: 45),
                                tooltip: 'Zoom In',
                                onPressed: () {
                                  try {
                                    final matrix = transformationController.value.clone();
                                    matrix.scale(1.2);
                                    transformationController.value = matrix;
                                  } catch (e) {
                                    print('Zoom in error: $e');
                                  }
                                },
                              ),
                              // Zoom Out
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline, color: Colors.white, size: 45),
                                tooltip: 'Zoom Out',
                                onPressed: () {
                                  try {
                                    final matrix = transformationController.value.clone();
                                    matrix.scale(0.8);
                                    transformationController.value = matrix;
                                  } catch (e) {
                                    print('Zoom out error: $e');
                                  }
                                },
                              ),
                              // Reset Zoom
                              IconButton(
                                icon: const Icon(Icons.center_focus_strong, color: Colors.orange, size: 45),
                                tooltip: 'Reset Zoom',
                                onPressed: () {
                                  try {
                                    transformationController.value = Matrix4.identity();
                                  } catch (e) {
                                    print('Reset zoom error: $e');
                                  }
                                },
                              ),
                              // Close
                              IconButton(
                                icon: const Icon(Icons.close, color: Colors.white, size: 45),
                                onPressed: () {
                                  isDialogActive = false;
                                  refreshTimer?.cancel();
                                  refreshTimer = null;
                                  Navigator.of(dialogContext).pop();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Map content area
                    Expanded(
                      child: _isLoadingMap && !_hasEverLoadedMap
                          ?  Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 16),
                                  Text(
                                      AppLocalizations.of(context)?.translate('loading_map') ?? 'Loading map...',
                                     style: TextStyle(fontSize: 20)),
                                ],
                              ),
                            )
                          : _storeWidth == 0.0 || _storeHeight == 0.0
                              ? Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.map_outlined, size: 80, color: Colors.grey.shade400),
                                      const SizedBox(height: 16),
                                      Text(
                                        AppLocalizations.of(context)?.translate('map_not_available') ??
                                            'Map not available',
                                        style: TextStyle(fontSize: 20, color: Colors.grey.shade600),
                                      ),
                                    ],
                                  ),
                                )
                              : Container(
                                  color: Colors.grey.shade100,
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        transformationController: transformationController,
                                        minScale: 0.5,
                                        maxScale: 5.0,
                                        boundaryMargin: const EdgeInsets.all(double.infinity),
                                        child: StoreLayoutWidget(
                                          storeWidth: _storeWidth,
                                          storeHeight: _storeHeight,
                                          obstacles: _obstacles,
                                          currentCartPosition: _currentCartPosition,
                                        ),
                                      ),

                                      // Optional: subtle background refresh indicator
                                      if (_isBackgroundRefreshing)
                                        Positioned(
                                          top: 16,
                                          right: 16,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(0.65),
                                              borderRadius: BorderRadius.circular(20),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withOpacity(0.3),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                            ),
                                            child:  Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2.5,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                                SizedBox(width: 8),
                                                Text(
                                                   AppLocalizations.of(context)?.translate('updating') ??
                                                     'Updating...',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w500,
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

                    // Footer info
                    if (!_isLoadingMap && _storeWidth > 0)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(20),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildMapInfoChip(
                              AppLocalizations.of(context)?.translate('size') ??
                                                     'Size',
                              '${_storeWidth.toStringAsFixed(1)}m × ${_storeHeight.toStringAsFixed(1)}m',
                              Icons.straighten,
                            ),
                            _buildMapInfoChip(
                              AppLocalizations.of(context)?.translate('shelves') ??
                                                     'Shelves',
                              '${_obstacles.length}',
                              Icons.shelves,
                            ),
                            _buildMapInfoChip(
                              AppLocalizations.of(context)?.translate('cart') ??
                                                     'Cart',
                              mainglobals.cartCode ?? 'Unknown',
                              Icons.shopping_cart,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  ).then((_) {
    // Cleanup
    isDialogActive = false;
    refreshTimer?.cancel();
    refreshTimer = null;
    print('Map dialog closed, timer cancelled');
  });
}

Widget _buildMapInfoChip(String label, String value, IconData icon) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.blue.shade300),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 30, color: Colors.blue.shade700),
        const SizedBox(width: 6),
        Text(
          '$label: ',
          style: TextStyle(fontSize: 18, color: Colors.grey.shade600),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.blue.shade700,
          ),
        ),
      ],
    ),
  );
}
 
Future<void> _fetchStoreLayout({bool isInitial = false}) async {
  // Prevent overlapping calls (already good)
  if (_isLoadingMap) {
    print('Already loading map, skipping...');
    return;
  }

  if (!mounted) return;

  // Only show full loading UI on initial load
  if (isInitial) {
    setState(() {
      _isLoadingMap = true;
    });
  } else {
    // For background → just mark we're refreshing (optional visual hint later)
    setState(() {
      _isBackgroundRefreshing = true;
    });
  }

  try {
    // ── your existing fetch logic ──
    final storeCode = mainglobals.storeCode ?? 1;
    final layoutUrl = Uri.parse('http://api.aptinet.com:3002/api/stores/$storeCode/layout');
    final layoutResponse = await http.get(layoutUrl).timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw TimeoutException('Request timeout'),
    );

    if (layoutResponse.statusCode == 200) {
      final layoutData = json.decode(layoutResponse.body);

      if (!mounted) return;

      setState(() {
        _storeWidth  = _toDouble(layoutData['store']['layoutWidth']);
        _storeHeight = _toDouble(layoutData['store']['layoutHeight']);
        _obstacles   = List<Map<String, dynamic>>.from(layoutData['obstacles']);

        // Mark success
        _hasEverLoadedMap = true;
        _isLoadingMap = false;
        _isBackgroundRefreshing = false;
      });

      print('✅ Layout loaded: ${_storeWidth}m × ${_storeHeight}m, ${_obstacles.length} shelves');

      // non-blocking cart position
      _fetchCartPosition();
    } else {
      print('❌ Failed: ${layoutResponse.statusCode}');
    }
  } catch (e) {
    print('❌ Error: $e');
  } finally {
    if (mounted) {
      setState(() {
        _isLoadingMap = false;
        _isBackgroundRefreshing = false;
      });
    }
  }
}

Future<void> _fetchCartPosition() async {
  if (!mounted) return;

  try {
    final cartCode = mainglobals.cartCode ?? 'CART001';
    final storeCode = mainglobals.storeCode ?? 1;
    
    final posUrl = Uri.parse('http://api.aptinet.com:3002/api/cart/positions/store/$storeCode');
    final posResponse = await http.get(posUrl).timeout(
      const Duration(seconds: 3),
      onTimeout: () {
        throw TimeoutException('Position fetch timeout');
      },
    );

    if (posResponse.statusCode == 200) {
      final posData = json.decode(posResponse.body);
      final positions = posData['positions'] as List;
      
      final myPosition = positions.firstWhere(
        (pos) => pos['cartCode'] == cartCode,
        orElse: () => null,
      );

      if (!mounted) return; // ✅ Check before setState

      if (myPosition != null) {
        setState(() {
          _currentCartPosition = myPosition;
        });
        print('✅ Cart at (${myPosition['positionX']}, ${myPosition['positionY']})');
      } else {
        // Set default position
        setState(() {
          _currentCartPosition = {
            'cartCode': cartCode,
            'positionX': _storeWidth / 2,
            'positionY': _storeHeight / 2,
            'status': 'unknown',
            'batteryLevel': 100,
          };
        });
        print('⚠️ Cart not found, using center position');
      }
    }
  } on TimeoutException catch (e) {
    print('⏱️ Position fetch timeout: $e');
  } catch (e) {
    print('❌ Error fetching position: $e');
  }
}



double _toDouble(dynamic value) {
  if (value == null) return 0.0;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0.0;
  return 0.0;
}

// Helper method to build date and time widget - matching button size
Widget _buildDateTimeWidget() {
  return Container(
    height: 80, // Match typical button height
    width: 158,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.15),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.white.withOpacity(0.3), width: 1),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Date
        Text(
          _getCurrentDate(),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            height: 2.1,
          ),
        ),
        const SizedBox(height: 2),
        // Time
        Text(
          _getCurrentTime(),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: Colors.white,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

// Helper method to build camera preview button - matching button size
Widget _buildCameraPreviewButton() {
  return RepaintBoundary( // ✅ ADD: Extra isolation
    child: Container(
      height: 83,
      width: 158,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withOpacity(0.3), width: 2),
      ),
      child: OptimizedCameraView( // ✅ REPLACED
        frameStream: _camera2Controller.stream,
        width: 158,
        height: 83,
        borderRadius: BorderRadius.circular(6),
        fit: BoxFit.cover,
        noStreamMessage: '',
      ),
    ),
  );
}

// Helper method to get current date in MM/DD/YYYY format
String _getCurrentDate() {
  final now = DateTime.now();
    final monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  
  return '${monthNames[now.month - 1]}  ${now.day.toString().padLeft(2, '0')}';
}

// Helper method to get current time in HH:MM:SS AM/PM format
String _getCurrentTime() {
  final now = DateTime.now();
  int hour = now.hour;
  String period = hour >= 12 ? 'PM' : 'AM';
  
  if (hour > 12) {
    hour -= 12;
  } else if (hour == 0) {
    hour = 12;
  }
  
  return '${hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} $period';
}

//String  loyaltyNo ="";

Widget _buildProfileButton() {
  return GestureDetector(
    onTap: () {
      InactivityService().reset();
      if (globals.customerInfo != null) {
        _showCustomerInfoDialog();
      } else {
        _promptForCustomerInfo(context, false).then((customer) {
          if (customer != null && mounted) {
            setState(() {
              globals.customerInfo = customer;
              _recalculateProductPrices();
              _calculateTotal_for_profile();
              _updateTotal();
            });
            _showCustomerInfoDialog();
          }
        });
      }
    },
    child: Container(
      width: 158, // Same fixed width as other buttons
      height: 80, // Same fixed height as other buttons
      padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withOpacity(0.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildProfileIcon(),
          const SizedBox(height: 4),
          Text(
            AppLocalizations.of(context)?.translate('profile') ?? 'Profile',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildProfileIcon() {
  final hasCustomer = globals.customerInfo != null;
  final loyaltyCode = globals.customerInfo?['loyaltyCode'];
  
  if (hasCustomer && loyaltyCode != null) {
    // Show customer image
    final imageUrl = '${widget.apiService.baseUrl}/api/loyalty_images/$loyaltyCode.png';
    
    return Container(
      width: 35,
      height: 35,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1),
      ),
      child: ClipOval(
        child: Image.network(
          imageUrl,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return const Icon(
              Icons.person,
              color: Colors.white,
              size: 35,
            );
          },
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return const Icon(
              Icons.person,
              color: Colors.white,
              size: 35,
            );
          },
        ),
      ),
    );
  } else {
    // Show default person icon
    return const Icon(
      Icons.person,
      color: Colors.white,
      size: 35,
    );
  }
}

// Helper method to build customer image for dialog
Widget _buildCustomerImage() {
  final loyaltyCode = globals.customerInfo?['loyaltyCode'];
  
  if (loyaltyCode == null) {
    return Container(
      color: Colors.grey.shade200,
      child: const Icon(
        Icons.person,
        size: 60,
        color: Colors.grey,
      ),
    );
  }

  // Construct the image URL
  final imageUrl = '${widget.apiService.baseUrl}/api/loyalty_images/$loyaltyCode.png';
  
  return Image.network(
    imageUrl,
    fit: BoxFit.cover,
    errorBuilder: (context, error, stackTrace) {
      return Container(
        color: Colors.grey.shade200,
        child: const Icon(
          Icons.person,
          size: 60,
          color: Colors.grey,
        ),
      );
    },
    loadingBuilder: (context, child, loadingProgress) {
      if (loadingProgress == null) return child;
      return Container(
        color: Colors.grey.shade200,
        child: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    },
  );
}

Widget _buildShoppingListView() {
  if (_shoppingListProducts.isEmpty) {
    return Center(
      child: Text(
        AppLocalizations.of(context)?.translate('shopping_list_empty') ?? 'Your shopping list is empty',
        style: const TextStyle(fontSize: 18),
      ),
    );
  }
  
  return ListView.builder(
    physics: const AlwaysScrollableScrollPhysics(),
    itemCount: _shoppingListProducts.length,
    itemBuilder: (context, index) {
      final item = _shoppingListProducts[index];
      final image = item['image'];
      final isInCart = item['isInCart'] ?? false;
      
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
        elevation: 2,
        color: isInCart ? Colors.green.shade50 : Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Image
              image != null && image.isNotEmpty && File(image).existsSync()
                  ? Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        image: DecorationImage(
                          image: FileImage(File(image)),
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  : Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          item['name']?.substring(0, 1) ?? 
                          (AppLocalizations.of(context)?.translate('unknown_item_placeholder') ?? '?'),
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
                    ),
              
              const SizedBox(width: 12),
              
              // Product info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item['name'] ?? (AppLocalizations.of(context)?.translate('unnamed_product') ?? 'Unnamed Product'),
                      style: TextStyle(
                        fontSize: 30, 
                        fontWeight: FontWeight.w500,
                        color: isInCart ? Colors.green.shade700 : Colors.black,
                        decoration: isInCart ? TextDecoration.lineThrough : null,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '\$${(item['price'] ?? 0.0).toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 25, 
                        color: isInCart ? Colors.green.shade600 : Colors.green, 
                        fontWeight: FontWeight.bold,
                        decoration: isInCart ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Aisle and Shelve information
                    Text(
                      '${AppLocalizations.of(context)?.translate('aisle') ?? 'Aisle'}: ${item['aisle'] ?? 'N/A'} | ${AppLocalizations.of(context)?.translate('shelve') ?? 'Shelve'}: ${item['shelve'] ?? 'N/A'}',
                      style: TextStyle(
                        fontSize: 18,
                        color: isInCart ? Colors.grey.shade600 : Colors.grey.shade700,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                    if (isInCart)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          AppLocalizations.of(context)?.translate('added_to_cart') ?? 'Added to Cart',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.green.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              
              // Check mark indicator and Map button
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Check mark indicator (visual only)
                  Container(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: isInCart
                          ? Icon(
                              Icons.check_circle,
                              color: Colors.green,
                              size: 40,
                            )
                          : Icon(
                              Icons.radio_button_unchecked,
                              color: Colors.grey.shade400,
                              size: 40,
                            ),
                    ),
                  ),
                  
                  const SizedBox(width: 8),
                  
                  // Map button
                  IconButton(
                    icon: const Icon(Icons.location_on, size: 50),
                    color: isInCart ? Colors.green.shade700 : Colors.blue,
                    onPressed: () {
                      InactivityService().reset();
                      if (_isDisposed || !mounted) return;
                      print('${AppLocalizations.of(context)?.translate('map_icon_clicked_for_product') ?? 'Map icon clicked for product'}: ${item['name']}');
                      _showMapPopupDialog(item);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
Widget _buildDailyOffersView() {
  if (_offerProducts.isEmpty) {
    return Center(
      child: Text(
        AppLocalizations.of(context)?.translate('no_offers_available') ?? 'No offers available',style: TextStyle(fontSize: 25),
      )
    );
  }
  
  return ListView.builder(
    physics: const AlwaysScrollableScrollPhysics(),
    itemCount: _offerProducts.length,
    itemBuilder: (context, index) {
      final product = _offerProducts[index];
      final image = product['image'];
      
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Image with custom height
              image != null && image.isNotEmpty
                  ? Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        image: DecorationImage(
                          image: FileImage(File(image)),
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  : Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          product['name']?.substring(0, 1) ?? 
                          (AppLocalizations.of(context)?.translate('unknown_item_placeholder') ?? '?'),
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
                    ),
              
              const SizedBox(width: 12),
              
              // Product info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      product['name'] ?? (AppLocalizations.of(context)?.translate('unnamed_product') ?? 'Unnamed Product'),
                      style: const TextStyle(fontSize: 30),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '\$${(product['price']-product['discountPrice']-product['loyaltyPrice']-product['couponPrice'])?.toStringAsFixed(2) ?? '0.00'}',
                      style: const TextStyle(
                        fontSize: 25, 
                        color: Colors.green, 
                        fontWeight: FontWeight.bold
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Aisle and Shelve information
                    Text(
                      '${AppLocalizations.of(context)?.translate('aisle') ?? 'Aisle'}: ${product['aisle'] ?? 'N/A'} | ${AppLocalizations.of(context)?.translate('shelve') ?? 'Shelve'}: ${product['shelve'] ?? 'N/A'}',
                      style: TextStyle(
                        fontSize: 18,
                        color: Colors.grey.shade700,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              
              // Map button
              IconButton(
                icon: const Icon(Icons.location_on, size: 50),
                onPressed: () {
                  InactivityService().reset();
                  if (_isDisposed || !mounted) return;
                  print('${AppLocalizations.of(context)?.translate('map_icon_clicked_for_product') ?? 'Map icon clicked for product'}: ${product['name']}');
                  _showMapPopupDialog(product);
                },
                
              ),
            ],
          ),
        ),
      );
    },
  );
}
/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Helper method to calculate total savings

// Taskbar Static Button Builder Method - Exactly like your _buildStaticButton but smaller
Widget _buildTaskbarStaticButton({
  required dynamic icon, // Changed from IconData to dynamic to handle both IconData and Widget
  required String label,
  required VoidCallback onPressed,
  Color? backgroundColor, // Add this parameter
}) {
  return Semantics(
    button: true,
    label: '${AppLocalizations.of(context)?.translate('button') ?? 'Button'}: $label',
    onTap: onPressed,
    child: GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 158, // Fixed width for all buttons
        height: 80, // Fixed height for all buttons
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
        decoration: BoxDecoration(
          color: backgroundColor ?? Colors.white.withOpacity(0.2), // Use custom color or default
          //color: Colors.white.withOpacity(0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withOpacity(0.3)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle both IconData and Widget
            icon is IconData 
              ? Icon(
                  icon, 
                  color: Colors.white, 
                  size: 35,
                  semanticLabel: AppLocalizations.of(context)?.translate('button_icon') ?? 'Button Icon',
                )
              : icon as Widget,
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
  );
}

Future<double?> _promptForCouponBarcode(BuildContext context, Map<String, dynamic> product) async {
  // ✅ SET CONTEXT
  if (mounted) {
    setState(() {
      _currentBarcodeContext = BarcodeContext.couponScanning;
    });
  }
  final barcodeController = TextEditingController();
  final barcodeFocusNode = FocusNode();
  bool keyboardVisible = true; // Show keyboard by default

  String? barcode = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true, // Allow dismissing by tapping outside, consistent with previous dialogs
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54, // Dark overlay for emphasis
    transitionDuration: const Duration(milliseconds: 500),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
        ),
        child: FadeTransition(
          opacity: animation,
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return Dialog(
        backgroundColor: Colors.transparent, // Transparent to use custom container
        elevation: 0,
        child: GestureDetector(
          // Capture taps outside the text field
          onTap: () {
            if (!barcodeFocusNode.hasFocus) {
              barcodeFocusNode.requestFocus(); // Return focus to text field
            }
          },
          behavior: HitTestBehavior.opaque, // Detect touches in empty areas
          child: StatefulBuilder(
            builder: (dialogContext, setState) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                barcodeFocusNode.requestFocus(); // Auto-focus TextField
              });

              final productName = product['name'] ?? (AppLocalizations.of(context)?.translate('product') ?? 'Product');
              final dialogTitle = '${AppLocalizations.of(context)?.translate('enter_coupon_barcode_for') ?? 'Enter Coupon Barcode for'} $productName';

              return Semantics(
                label: AppLocalizations.of(context)?.translate('coupon_barcode_dialog') ?? 'Coupon Barcode Dialog',
                child: Container(
                  constraints: const BoxConstraints(
                    maxWidth: 320, // Fixed max width for compact dialog
                    minWidth: 280, // Minimum width to ensure content fits
                  ),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.blue.shade700, Colors.blue.shade900], // Blue gradient
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20), // Rounded corners
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 10,
                        spreadRadius: 2,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header with icon
                      Row(
                        children: [
                          Icon(
                            Icons.qr_code_scanner,
                            color: Colors.white,
                            size: 30,
                            semanticLabel: AppLocalizations.of(context)?.translate('barcode_scanner_icon') ?? 'Barcode Scanner Icon',
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              dialogTitle,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // Barcode input
                      Semantics(
                        label: AppLocalizations.of(context)?.translate('barcode_input_field') ?? 'Barcode Input Field',
                        child: TextField(
                          controller: barcodeController,
                          focusNode: barcodeFocusNode,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)?.translate('barcode') ?? 'Barcode',
                            hintText: AppLocalizations.of(context)?.translate('scan_or_enter_barcode') ?? 'Scan or enter barcode',
                            labelStyle: const TextStyle(color: Colors.white70),
                            hintStyle: const TextStyle(color: Colors.white54),
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.1),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          style: const TextStyle(color: Colors.white),
                          showCursor: true,
                          keyboardType: TextInputType.text,
                          onSubmitted: (value) {
                            Navigator.pop(dialogContext, value);
                          },
                          onTap: () {
                            InactivityService().reset();
                            setState(() {
                              keyboardVisible = true;
                            });
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Custom numeric keyboard
                      if (keyboardVisible) ...[
                        Semantics(
                          label: AppLocalizations.of(context)?.translate('custom_keyboard') ?? 'Custom Keyboard',
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: CustomNumericKeyboard(
                              controller: barcodeController,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      // Actions
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Semantics(
                            button: true,
                            label: AppLocalizations.of(context)?.translate('cancel_button') ?? 'Cancel Button',
                            child: TextButton(
                              onPressed: () {
                                InactivityService().reset();
                                Navigator.pop(dialogContext);
                              },
                              child: Text(
                                AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                                style: const TextStyle(
                                  fontSize: 16,
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Semantics(
                            button: true,
                            label: AppLocalizations.of(context)?.translate('submit_button') ?? 'Submit Button',
                            child: ElevatedButton(
                              onPressed: () {
                                InactivityService().reset();
                                final trimmedBarcode = barcodeController.text.trim();
                                if (trimmedBarcode.isEmpty) {
                                  // Show validation message
                                  _showMessage(
                                  AppLocalizations.of(context)?.translate('barcode_cannot_be_empty') ?? 'Barcode cannot be empty', isError: false,
                                  );
                                  
                                  return;
                                }
                                Navigator.pop(dialogContext, trimmedBarcode);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.blue.shade900,
                                padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 5,
                                shadowColor: Colors.black.withOpacity(0.3),
                              ),
                              child: Text(
                                AppLocalizations.of(context)?.translate('submit') ?? 'Submit',
                                style: const TextStyle(
                                  fontSize: 16,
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
              );
            },
          ),
        ),
      );
    },
  );

  // Clean up
  barcodeController.dispose();
  barcodeFocusNode.dispose();
  // ✅ RESET CONTEXT
  if (mounted) {
    setState(() {
      _currentBarcodeContext = BarcodeContext.productScanning;
    });
  }

  if (barcode != null && barcode.isNotEmpty) {
    if (product['barcodeCoupon'] == barcode) {
      // Log successful coupon application
     /*log.log(
        '${AppLocalizations.of(context)?.translate('coupon_barcode_matched') ?? 'Coupon barcode matched'}: $barcode ${AppLocalizations.of(context)?.translate('for_product') ?? 'for product'} ${product['name'] ?? (AppLocalizations.of(context)?.translate('unnamed_product') ?? 'Unnamed Product')}',
        level: LogLevel.debug,
      );*/
      return product['couponPriceOrigin']; // Return the original coupon price
    } else {
      // Log failed coupon application
      /*log.log(
        '${AppLocalizations.of(context)?.translate('coupon_barcode_mismatch') ?? 'Coupon barcode mismatch'}: $barcode ${AppLocalizations.of(context)?.translate('for_product') ?? 'for product'} ${product['name'] ?? (AppLocalizations.of(context)?.translate('unnamed_product') ?? 'Unnamed Product')}',
        level: LogLevel.warning,
      );*/
      
      // Show error message to user
      if (context.mounted) {
         _showMessage(
                AppLocalizations.of(context)?.translate('invalid_coupon_barcode') ?? 'Invalid coupon barcode for this product', isError: false,
                );
        
      }
    }
  }
  return null;
}
Future<void> _recalculateProductPrices() async {
  if (_isDisposed || !mounted) return;

  for (var product in _products) {
    double coupon = product['couponPrice'] ?? 0.0;
    double loyalty = product['loyaltyPrice'] ?? 0.0;

    if (globals.customerInfo == null) {
      // Preserve barcode-applied couponPrice, reset loyaltyPrice
      coupon = product['couponPrice'] ?? 0.0;
      loyalty = 0.0;

    } else {
      // Fetch updated values from database
      try {
        final updatedProduct = await dbHelper.getProductById(product['id']);
        if (updatedProduct != null) {
          coupon = updatedProduct['couponPrice'] as double? ?? 0.0;
          loyalty = updatedProduct['loyaltyPrice'] as double? ?? 0.0;
          if(product['isPlu'] && !product['isPerEach'])
          {
           product['total']=(product['price']-(updatedProduct['discountPrice']+updatedProduct['couponPrice']+updatedProduct['loyaltyPrice']))*product['weight'];
           product['finalPricePlu']=(product['price']-(updatedProduct['discountPrice']+updatedProduct['couponPrice']+updatedProduct['loyaltyPrice']));
          }else if(product['isPlu'] && product['isPerEach'])
          {
            product['total']=(product['price']-(updatedProduct['discountPrice']+updatedProduct['couponPrice']+updatedProduct['loyaltyPrice']))*product['quantityplu'];
            product['finalPricePlu']=(product['price']-(updatedProduct['discountPrice']+updatedProduct['couponPrice']+updatedProduct['loyaltyPrice']));
          }
        } else {
          coupon = 0.0;
          loyalty = 0.0;
          //product['total']=(product['price']-(product['discountPrice']))*product['weight'];
        }
      } catch (e) {
       //log.log('Error fetching product ${product['id']}: $e', level: LogLevel.error);
        coupon = 0.0;
        loyalty = 0.0;
      }
    }

    setState(() {
      product['couponPrice'] = coupon;
      product['loyaltyPrice'] = loyalty;

      product['finalPrice'] = _calculateFinalPrice( product['total'] ?? 0.0,
        product['price'] ?? 0.0,
        product['discountPrice'] ?? 0.0,
        0.0,
        0.0,
        product['isPlu'] ?? false,
        product['isPerEach'] ?? false,
      );
      int quantity = product['quantity'] ?? 1;
      if(!product['isPlu'])
      {
        product['total'] = _calculateFinalPrice( product['total'] ?? 0.0,
        product['price'] ?? 0.0,
        product['discountPrice'] ?? 0.0,
        coupon,
        loyalty,
        product['isPlu'] ?? false,
        product['isPerEach'] ?? false,
      ) * quantity;
      }

     /*log.log(
        'Recalculated product ${product['name']}: finalPrice=${product['finalPrice']}, '
        'couponPrice=$coupon, loyaltyPrice=$loyalty, quantity=$quantity, total=${product['total']}',
        level: LogLevel.debug,
      );*/
    });
  }

  if (mounted && !_isDisposed) {
    _updateTotal();
  }
}
void _updateTotal() {
  setState(() {
    _total = _products.fold(0.0, (sum, p) {
      double finalPrice = p['finalPrice'] ?? 0.0;
      int quantity = p['quantity'] ?? 1;
      return sum + (finalPrice * quantity);
    });
  });
}
void _applyCoupon(Map<String, dynamic> coupon) {
  if (_isDisposed || !mounted) return;

  final productId = coupon['productId'];
  final couponPrice = coupon['couponPrice'];
  setState(() {
    bool applied = false;
    for (var product in _products) {
      if (product['id'] == productId) {
        product['couponPrice'] = (couponPrice ?? 0.0);
        if(globals.customerInfo==null)
        {  
          if(product['isPlu'] &&  !product['isPerEach'])
          {
            product['total']=(product['price']-(product['discountPrice']+product['couponPrice']))*product['weight'];
            product['finalPricePlu']=(product['price']-(product['discountPrice']+product['couponPrice']));
          }else if(product['isPlu'] &&  product['isPerEach'])
          {
            product['total']=(product['price']-(product['discountPrice']+product['couponPrice']))*product['quantityplu'];
            product['finalPricePlu']=(product['price']-(product['discountPrice']+product['couponPrice']));
          }
        }
        product['finalPrice'] = _calculateFinalPrice(product['total'] ?? 0.0,
          product['price'] ?? 0.0,
          product['discountPrice'] ?? 0.0,
          0.0,
          0.0,
          product['isPlu'] ?? false,
          product['isPerEach'] ?? false,
        );
        int quantity = product['quantity'] ?? 1;
        if(!product['isPlu'])
        {
         product['total'] = _calculateFinalPrice(product['total'] ?? 0.0,
          product['price'] ?? 0.0,
          product['discountPrice'] ?? 0.0,
          product['couponPrice'] ?? 0.0,
          product['loyaltyPrice'] ?? 0.0,
          product['isPlu'] ?? false,
          product['isPerEach'] ?? false,
        ) * quantity;
        }
        applied = true;
       //log.log('Coupon applied: $coupon for product $productId', level: LogLevel.debug);
        break;
      }
    }
    if (!applied) {
       _showMessage(
                AppLocalizations.of(context)?.translate('coupon_product_not_in_cart') ??
                'Coupon product not in cart.', isError: false,
                );
      
      
    }
  });
}
double _calculateFinalPrice(double totalplu,double price, double discount, double coupon, double loyalty, bool isPlu, bool isPerEach) {
  double finalPrice = price;
  if(isPlu)
  {
    finalPrice=totalplu;
    if(coupon!=0.0)
    {
      //finalPrice=totalplu-coupon;
    }
  }
  else
  {
  if (globals.customerInfo == null) {

    // Only apply discount and coupon (from barcode)
    finalPrice -= (discount + coupon);
  } else {
    // Apply all discounts (discount, coupon, loyalty)
    finalPrice -= (discount + coupon + loyalty);
  }
  }

  // Ensure final price is not negative
  return finalPrice < 0 ? 0.0 : finalPrice;
}
String _getFinalPrice_Compare(double finalPrice,double finalPricePlu, bool isPlu, bool isPerEach) {
  if (isPlu) {
    // When isPlu=true and isPerEach=false, display weight
    return finalPricePlu.toStringAsFixed(2);
  } else{
    return finalPrice.toStringAsFixed(2);
  }
}
String _getFinalPrice(double finalPrice,double finalPricePlu, bool isPlu, bool isPerEach) {
  String weightUnit = mainglobals.weightUnitCode == 2 ? ' per lbs' : ' per kg';
  if (isPlu) {
    // When isPlu=true and isPerEach=false, display weight
    return '\$${finalPricePlu.toStringAsFixed(2)}${isPlu ? (isPerEach ? ' each' : weightUnit) : ''}';
  } else{
    return '\$${finalPrice.toStringAsFixed(2)}${isPlu ? (isPerEach ? ' each' : weightUnit) : ''}';
  }
}
  // Helper function to determine the correct text
String _getDisplayText(Map<String, dynamic> product, bool isPlu, bool isPerEach) {
  if (isPlu && !isPerEach) {
    // When isPlu=true and isPerEach=false, display weight
    return '${mainglobals.weightUnitCode == 2 ?  WeightConverter.formatWeight(double.parse(product['weight'].toStringAsFixed(3))) : product['weight'].toStringAsFixed(3) +'kg'}';
  } else if (isPlu && isPerEach){
    // When (isPlu=true and isPerEach=true) OR (isPlu=false and isPerEach=false), display quantity
    return '   ${product['quantityplu'].toStringAsFixed(0)}';
  } else if (!isPlu && !isPerEach) {
    return '   ${product['quantity'].toStringAsFixed(0)}';
  }else{
    // Default case (shouldn't happen based on your conditions)
    return '${product['quantity']}';
  }
}
  String _getPriceDisplayText(Map<String, dynamic> product,  double total,double finalPrice, bool isPlu, bool isPerEach) {
    if (isPlu && !isPerEach) {
      // When isPlu=true and isPerEach=false, display just the final price
      return '\$${total.toStringAsFixed(2)}';
    } else if (isPlu && isPerEach) {
      // When isPlu=true and isPerEach=true, display just the final price
      return '\$${total.toStringAsFixed(2)}';
    } else {
      // When isPlu=false and isPerEach=false (or any other case)
      double total = product['quantity'] * finalPrice;
      return '\$${total.toStringAsFixed(2)}';
    }
  }
}

class FloorPlanPainter extends CustomPainter {
  final ui.Image image;
  final BuildContext? context; // Add context for localization

  FloorPlanPainter(this.image, {this.context});

  @override
  void paint(Canvas canvas, Size size) {
    // Use localized debug messages if context is available
    if (context != null) {
      print('${AppLocalizations.of(context!)?.translate('floor_plan_painter_called') ?? 'FloorPlanPainter.paint called with size'}: $size');
      print('${AppLocalizations.of(context!)?.translate('image_dimensions') ?? 'Image dimensions'}: ${image.width}x${image.height}');
    } else {
      print('FloorPlanPainter.paint called with size: $size');
      print('Image dimensions: ${image.width}x${image.height}');
    }
    
    // Draw the image to fill the entire canvas
    final paint = Paint()..filterQuality = FilterQuality.high;
    
    // Calculate how to fit the image in the canvas
    final imageRatio = image.width / image.height;
    final canvasRatio = size.width / size.height;
    
    Rect srcRect = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    Rect dstRect;
    
    if (canvasRatio > imageRatio) {
      // Canvas is wider than image ratio
      final scaledWidth = size.height * imageRatio;
      final offsetX = (size.width - scaledWidth) / 2;
      dstRect = Rect.fromLTWH(offsetX, 0, scaledWidth, size.height);
    } else {
      // Canvas is taller than image ratio
      final scaledHeight = size.width / imageRatio;
      final offsetY = (size.height - scaledHeight) / 2;
      dstRect = Rect.fromLTWH(0, offsetY, size.width, scaledHeight);
    }
    
    if (context != null) {
      print('${AppLocalizations.of(context!)?.translate('drawing_image_from_to') ?? 'Drawing image from'} $srcRect ${AppLocalizations.of(context!)?.translate('to') ?? 'to'} $dstRect');
    } else {
      print('Drawing image from $srcRect to $dstRect');
    }
    canvas.drawImageRect(image, srcRect, dstRect, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! FloorPlanPainter || oldDelegate.image != image;
  }
}

class GridPainter extends CustomPainter {
  final BuildContext? context; // Add context for localization

  GridPainter({this.context});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..strokeWidth = 1;

    const storeWidthMeters = 20.0;
    const storeHeightMeters = 12.0;
    const imageWidthPixels = 2000.0 * 0.65;
    const imageHeightPixels = 1000.0 * 0.65;

    final pixelsPerMeterX = imageWidthPixels / storeWidthMeters;
    final pixelsPerMeterY = imageHeightPixels / storeHeightMeters;

    // Draw vertical grid lines
    for (int x = 0; x <= storeWidthMeters; x++) {
      final xPos = x * pixelsPerMeterX;
      canvas.drawLine(
        Offset(xPos, 0),
        Offset(xPos, size.height),
        paint,
      );

      // Add labels every 5 meters
      if (x % 5 == 0) {
        final meterUnit = context != null 
          ? (AppLocalizations.of(context!)?.translate('meter_unit') ?? 'm')
          : 'm';
        
        final textPainter = TextPainter(
          text: TextSpan(
            text: '$x$meterUnit',
            style: const TextStyle(color: Colors.black87, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, Offset(xPos + 2, 2));
      }
    }

    // Draw horizontal grid lines
    for (int y = 0; y <= storeHeightMeters; y++) {
      final yPos = y * pixelsPerMeterY;
      canvas.drawLine(
        Offset(0, yPos),
        Offset(size.width, yPos),
        paint,
      );

      // Add labels every 5 meters
      if (y % 5 == 0) {
        final meterUnit = context != null 
          ? (AppLocalizations.of(context!)?.translate('meter_unit') ?? 'm')
          : 'm';
        
        final textPainter = TextPainter(
          text: TextSpan(
            text: '$y$meterUnit',
            style: const TextStyle(color: Colors.black87, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, Offset(2, yPos + 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class DistanceLinePainter extends CustomPainter {
  final Offset productPos;
  final Offset cartPos;
  final BuildContext? context; // Add context for localization
  
  // Add these parameters to properly calculate real-world distance
  final double storeWidthMeters;
  final double storeHeightMeters;
  final double canvasWidth;
  final double canvasHeight;
  final double offsetX;
  final double offsetY;
  
  DistanceLinePainter({
    required this.productPos, 
    required this.cartPos,
    required this.storeWidthMeters,
    required this.storeHeightMeters,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.offsetX,
    required this.offsetY,
    this.context,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.purple.withOpacity(0.5)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    
    // Draw line between cart and product
    canvas.drawLine(cartPos, productPos, paint);
    
    // Calculate the effective width and height of the image
    final destWidth = canvasWidth - (offsetX * 2);
    final destHeight = canvasHeight - (offsetY * 2);
    
    // Convert screen pixel distance to meter distance
    // First convert from screen to scaled coordinates (removing offset)
    final cartPosScaled = Offset(
      (cartPos.dx - offsetX) / destWidth * storeWidthMeters,
      (cartPos.dy - offsetY) / destHeight * storeHeightMeters
    );
    
    final productPosScaled = Offset(
      (productPos.dx - offsetX) / destWidth * storeWidthMeters,
      (productPos.dy - offsetY) / destHeight * storeHeightMeters
    );
    
    // Calculate the Euclidean distance in meters
    final distanceMeters = sqrt(
      pow(cartPosScaled.dx - productPosScaled.dx, 2) +
      pow(cartPosScaled.dy - productPosScaled.dy, 2)
    ).toStringAsFixed(1);
    
    // Get localized meter unit
    final meterUnit = context != null 
      ? (AppLocalizations.of(context!)?.translate('meter_unit') ?? 'm')
      : 'm';
    
    // Draw distance text
    final textPainter = TextPainter(
      text: TextSpan(
        text: '$distanceMeters$meterUnit',
        style: const TextStyle(
          color: Colors.purple,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              color: Colors.white,
              blurRadius: 2,
              offset: Offset(1, 1),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    // Position text at midpoint
    final midpoint = Offset(
      (cartPos.dx + productPos.dx) / 2,
      (cartPos.dy + productPos.dy) / 2,
    );
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class MapPainter extends CustomPainter {
  final ui.Image mapImage;
  final double cartX;
  final double cartY;
  final List<dynamic> beacons;
  final BuildContext? context; // Add context for localization
  
  MapPainter({
    required this.mapImage,
    required this.cartX,
    required this.cartY,
    required this.beacons,
    this.context,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    // Define scale factors to map coordinates to screen
    // Assuming the map coordinates are in meters and we need to scale to screen pixels
    
    // Calculate scaling factors
    final double scaleX = size.width / 20.0;  // Assuming map width is 25 meters
    final double scaleY = size.height / 12.0; // Assuming map height is 15 meters
    
    // Draw the map image as background
    paintImage(
      canvas: canvas,
      rect: Rect.fromLTWH(0, 0, size.width, size.height),
      image: mapImage,
      fit: BoxFit.cover,
    );
    
    // Draw beacons
    final beaconPaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.fill;
      
    final beaconStrokePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    
    for (var beacon in beacons) {
      final x = beacon['position']['x'].toDouble() * scaleX;
      final y = beacon['position']['y'].toDouble() * scaleY;
      
      // Draw beacon
      canvas.drawCircle(Offset(x, y), 6, beaconPaint);
      canvas.drawCircle(Offset(x, y), 6, beaconStrokePaint);
      
      // Draw beacon range circle
      final rangePaint = Paint()
        ..color = Colors.blue.withOpacity(0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      
      final distance = beacon['distance'].toDouble() * scaleX;
      canvas.drawCircle(Offset(x, y), distance, rangePaint);
      
      // Draw beacon label with localized name if available
      String beaconName = beacon['position']['name'];
      if (context != null) {
        // Try to get localized beacon name
        beaconName = AppLocalizations.of(context!)?.translate('beacon_${beacon['position']['name'].toLowerCase()}') ?? beacon['position']['name'];
      }
      
      final textPainter = TextPainter(
        text: TextSpan(
          text: beaconName,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(x - textPainter.width / 2, y - 20));
    }
    
    // Draw cart position
    final cartPaint = Paint()
      ..color = Colors.red
      ..style = PaintingStyle.fill;
    
    final cartStrokePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    
    // Scale cart coordinates to screen
    final cartScreenX = cartX * scaleX;
    final cartScreenY = cartY * scaleY;
    
    // Draw cart icon
    canvas.drawCircle(Offset(cartScreenX, cartScreenY), 10, cartPaint);
    canvas.drawCircle(Offset(cartScreenX, cartScreenY), 10, cartStrokePaint);
    
    // Draw cart label with localization
    final youLabel = context != null 
      ? (AppLocalizations.of(context!)?.translate('you_label') ?? 'YOU')
      : 'YOU';
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: youLabel,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(
      canvas, 
      Offset(cartScreenX - textPainter.width / 2, cartScreenY - textPainter.height / 2)
    );
  }
  
  @override
  bool shouldRepaint(MapPainter oldDelegate) {
    return oldDelegate.cartX != cartX || 
           oldDelegate.cartY != cartY || 
           oldDelegate.beacons != beacons;
  }
}

// Helper class for creating localized painters
class LocalizedPainterFactory {
  static FloorPlanPainter createFloorPlanPainter(ui.Image image, BuildContext context) {
    return FloorPlanPainter(image, context: context);
  }
  
  static GridPainter createGridPainter(BuildContext context) {
    return GridPainter(context: context);
  }
  
  static DistanceLinePainter createDistanceLinePainter({
    required Offset productPos,
    required Offset cartPos,
    required double storeWidthMeters,
    required double storeHeightMeters,
    required double canvasWidth,
    required double canvasHeight,
    required double offsetX,
    required double offsetY,
    required BuildContext context,
  }) {
    return DistanceLinePainter(
      productPos: productPos,
      cartPos: cartPos,
      storeWidthMeters: storeWidthMeters,
      storeHeightMeters: storeHeightMeters,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      offsetX: offsetX,
      offsetY: offsetY,
      context: context,
    );
  }
  
  static MapPainter createMapPainter({
    required ui.Image mapImage,
    required double cartX,
    required double cartY,
    required List<dynamic> beacons,
    required BuildContext context,
  }) {
    return MapPainter(
      mapImage: mapImage,
      cartX: cartX,
      cartY: cartY,
      beacons: beacons,
      context: context,
    );
  }
}

// Enhanced distance calculation with localization
class LocalizedDistanceCalculator {
  final BuildContext context;
  
  LocalizedDistanceCalculator(this.context);
  
  String formatDistance(double distanceInMeters) {
    final meterUnit = AppLocalizations.of(context)?.translate('meter_unit') ?? 'm';
    
    if (distanceInMeters < 1.0) {
      final centimeters = (distanceInMeters * 100).round();
            final cmUnit = AppLocalizations.of(context)?.translate('centimeter_unit') ?? 'cm';
      return '$centimeters$cmUnit';
    } else if (distanceInMeters >= 1000.0) {
      final kilometers = (distanceInMeters / 1000).toStringAsFixed(2);
      final kmUnit = AppLocalizations.of(context)?.translate('kilometer_unit') ?? 'km';
      return '$kilometers$kmUnit';
    } else {
      return '${distanceInMeters.toStringAsFixed(1)}$meterUnit';
    }
  }
  
  String getDistanceDescription(double distanceInMeters) {
    if (distanceInMeters < 2.0) {
      return AppLocalizations.of(context)?.translate('very_close') ?? 'Very close';
    } else if (distanceInMeters < 5.0) {
      return AppLocalizations.of(context)?.translate('nearby') ?? 'Nearby';
    } else if (distanceInMeters < 10.0) {
      return AppLocalizations.of(context)?.translate('moderate_distance') ?? 'Moderate distance';
    } else {
      return AppLocalizations.of(context)?.translate('far_away') ?? 'Far away';
    }
  }
}

// Enhanced beacon information with localization
class LocalizedBeaconInfo {
  final BuildContext context;
  
  LocalizedBeaconInfo(this.context);
  
  String getBeaconDisplayName(String beaconName) {
    // Convert beacon name to lowercase for consistent key lookup
    final key = 'beacon_${beaconName.toLowerCase().replaceAll(' ', '_')}';
    return AppLocalizations.of(context)?.translate(key) ?? beaconName;
  }
  
  String getBeaconDescription(Map<String, dynamic> beacon) {
    final name = getBeaconDisplayName(beacon['position']['name']);
    final distance = beacon['distance'].toDouble();
    final distanceCalculator = LocalizedDistanceCalculator(context);
    final formattedDistance = distanceCalculator.formatDistance(distance);
    
    return '${AppLocalizations.of(context)?.translate('beacon_info') ?? 'Beacon'}: $name (${AppLocalizations.of(context)?.translate('range') ?? 'Range'}: $formattedDistance)';
  }
}

// Accessibility helper for painters
class PainterAccessibilityHelper {
  final BuildContext context;
  
  PainterAccessibilityHelper(this.context);
  
  String getFloorPlanDescription() {
    return AppLocalizations.of(context)?.translate('floor_plan_description') ?? 
           'Store floor plan showing layout and product locations';
  }
  
  String getGridDescription() {
    return AppLocalizations.of(context)?.translate('grid_description') ?? 
           'Grid overlay showing distance measurements in meters';
  }
  
  String getDistanceLineDescription(double distance) {
    final distanceCalculator = LocalizedDistanceCalculator(context);
    final formattedDistance = distanceCalculator.formatDistance(distance);
    return '${AppLocalizations.of(context)?.translate('distance_line_description') ?? 'Distance line showing'} $formattedDistance ${AppLocalizations.of(context)?.translate('between_cart_and_product') ?? 'between cart and product'}';
  }
  
  String getMapDescription(int beaconCount) {
    return '${AppLocalizations.of(context)?.translate('map_description') ?? 'Store map with your location and'} $beaconCount ${AppLocalizations.of(context)?.translate('beacons') ?? 'beacons'}';
  }
}

// Usage example widget showing how to use the localized painters
class LocalizedMapWidget extends StatelessWidget {
  final ui.Image mapImage;
  final double cartX;
  final double cartY;
  final List<dynamic> beacons;
  final Offset? productPosition;
  
  const LocalizedMapWidget({
    Key? key,
    required this.mapImage,
    required this.cartX,
    required this.cartY,
    required this.beacons,
    this.productPosition,
  }) : super(key: key);
  
  @override
  Widget build(BuildContext context) {
    final accessibilityHelper = PainterAccessibilityHelper(context);
    
    return Semantics(
      label: accessibilityHelper.getMapDescription(beacons.length),
      child: CustomPaint(
        painter: LocalizedPainterFactory.createMapPainter(
          mapImage: mapImage,
          cartX: cartX,
          cartY: cartY,
          beacons: beacons,
          context: context,
        ),
        child: productPosition != null
          ? CustomPaint(
              painter: LocalizedPainterFactory.createDistanceLinePainter(
                productPos: productPosition!,
                cartPos: Offset(cartX, cartY),
                storeWidthMeters: 20.0,
                storeHeightMeters: 12.0,
                canvasWidth: MediaQuery.of(context).size.width,
                canvasHeight: MediaQuery.of(context).size.height,
                offsetX: 0,
                offsetY: 0,
                context: context,
              ),
            )
          : null,
      ),
    );
  }
}
// A* Pathfinding Implementation for Map Navigation

// Node class for A* algorithm
class PathNode {
  final int x;
  final int y;
  double gScore = double.infinity;
  double fScore = double.infinity;
  PathNode? parent;
  
  PathNode(this.x, this.y);
  
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PathNode) return false;
    return x == other.x && y == other.y;
  }
  
  @override
  int get hashCode => x.hashCode ^ y.hashCode;
}

// A* Pathfinding algorithm
class AStar {
  final List<List<int>> grid; // 0 for walkable, 1 for obstacle
  final int rows;
  final int cols;
  final BuildContext? context; // Add context for localization

  AStar(this.grid, {this.context})
      : rows = grid.length,
        cols = grid[0].length;

  List<PathNode> findPath(int startX, int startY, int endX, int endY) {
    // Ensure start and end are within bounds
    if (!_isValid(startX, startY) || !_isValid(endX, endY)) {
      final errorMessage = context != null 
        ? (AppLocalizations.of(context!)?.translate('invalid_start_end_position') ?? 'Invalid start or end position')
        : 'Invalid start or end position';
     //log.log(errorMessage, level: LogLevel.error);
      return [];
    }

    // Ensure start and end are not obstacles
    if (grid[startY][startX] == 1 || grid[endY][endX] == 1) {
      final errorMessage = context != null 
        ? (AppLocalizations.of(context!)?.translate('start_end_position_obstacle') ?? 'Start or end position is an obstacle')
        : 'Start or end position is an obstacle';
     //log.log(errorMessage, level: LogLevel.error);
      return [];
    }

    // Initialize open and closed sets
    final openSet = <PathNode>[];
    final closedSet = <PathNode>[];
    final startNode = PathNode(startX, startY);
    final endNode = PathNode(endX, endY);

    // Initialize start node
    startNode.gScore = 0;
    startNode.fScore = _heuristic(startNode, endNode);
    openSet.add(startNode);

    while (openSet.isNotEmpty) {
      // Get node with lowest fScore
      openSet.sort((a, b) => a.fScore.compareTo(b.fScore));
      final current = openSet.removeAt(0);

      // Check if we reached the goal
      if (current.x == endNode.x && current.y == endNode.y) {
        return _reconstructPath(current);
      }

      closedSet.add(current);

      // Check all neighbors
      for (final dir in _directions) {
        final nx = current.x + dir[0];
        final ny = current.y + dir[1];

        // Skip invalid or obstacle cells
        if (!_isValid(nx, ny) || grid[ny][nx] == 1) continue;

        final neighbor = PathNode(nx, ny);
        
        // Skip if in closed set
        if (closedSet.any((n) => n == neighbor)) continue;

        // Calculate g score for this path
        final tentativeGScore = current.gScore + 1.0;

        // Check if this path to neighbor is better
        final inOpenSet = openSet.indexWhere((n) => n == neighbor);
        if (inOpenSet == -1) {
          // New node discovered
          neighbor.parent = current;
          neighbor.gScore = tentativeGScore;
          neighbor.fScore = tentativeGScore + _heuristic(neighbor, endNode);
          openSet.add(neighbor);
        } else if (tentativeGScore < openSet[inOpenSet].gScore) {
          // Better path found
          openSet[inOpenSet].parent = current;
          openSet[inOpenSet].gScore = tentativeGScore;
          openSet[inOpenSet].fScore = tentativeGScore + _heuristic(openSet[inOpenSet], endNode);
        }
      }
    }

    // No path found
    final warningMessage = context != null 
      ? (AppLocalizations.of(context!)?.translate('no_path_found_cart_to_product') ?? 'No path found from cart to product')
      : 'No path found from cart to product';
   //log.log(warningMessage, level: LogLevel.warning);
    return [];
  }

  // Allowed movement directions (8-way: horizontal, vertical, diagonal)
  final List<List<int>> _directions = [
    [0, 1],   // down
    [1, 0],   // right
    [0, -1],  // up
    [-1, 0],  // left
    [1, 1],   // down-right
    [-1, 1],  // down-left
    [1, -1],  // up-right
    [-1, -1], // up-left
  ];

  // Manhattan distance heuristic
  double _heuristic(PathNode a, PathNode b) {
    return (a.x - b.x).abs().toDouble() + (a.y - b.y).abs().toDouble();
  }

  // Check if position is valid
  bool _isValid(int x, int y) {
    return x >= 0 && x < cols && y >= 0 && y < rows;
  }

  // Reconstruct path from end to start
  List<PathNode> _reconstructPath(PathNode end) {
    final path = <PathNode>[];
    PathNode? current = end;
    
    while (current != null) {
      path.add(current);
      current = current.parent;
    }
    
    // Return path from start to end
    return path.reversed.toList();
  }
}

Future<Map<String, dynamic>> loadStoreLayout() async {
  // Load the JSON file
  final String response = await rootBundle.loadString('theme/store_layout.json');
  
  // Decode the JSON data
  final Map<String, dynamic> data = json.decode(response);
  
  return data;
}

class StoreLayoutPainter extends CustomPainter {
  final List<dynamic> aisles;
  final double storeWidthMeters;
  final double storeHeightMeters;
  final double canvasWidth;
  final double canvasHeight;
  final BuildContext? context; // Add context for localization

  StoreLayoutPainter({
    required this.aisles,
    this.storeWidthMeters = 20.0,
    this.storeHeightMeters = 12.0,
    this.canvasWidth = 1100.0,
    this.canvasHeight = 700.0,
    this.context,
  });

  double _convertX(double xMeters) {
    double clampedX = xMeters.clamp(0.0, storeWidthMeters);
    double pixelX = (clampedX / storeWidthMeters) * canvasWidth;
    return pixelX.clamp(20.0, canvasWidth - 20.0);
  }

  double _convertY(double yMeters) {
    double clampedY = yMeters.clamp(0.0, storeHeightMeters);
    double pixelY = (clampedY / storeHeightMeters) * canvasHeight;
    return pixelY.clamp(20.0, canvasHeight - 20.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    for (var aisle in aisles) {
      final startX = _convertX(aisle['start']['x'].toDouble());
      final startY = _convertY(aisle['start']['y'].toDouble());
      final endX = _convertX(aisle['end']['x'].toDouble());
      final endY = _convertY(aisle['end']['y'].toDouble());
      final widthMeters = aisle['width'].toDouble().clamp(0.1, storeWidthMeters);

      if (startY == endY) {
        // Horizontal aisle: extend along x-axis, width along y-axis
        final widthPixels = (widthMeters / storeHeightMeters) * canvasHeight;
        canvas.drawRect(
          Rect.fromLTRB(
            startX,
            startY - widthPixels / 2,
            endX,
            startY + widthPixels / 2,
          ),
          paint,
        );
      } else if (startX == endX) {
        // Vertical aisle: extend along y-axis, width along x-axis
        final widthPixels = (widthMeters / storeWidthMeters) * canvasWidth;
        canvas.drawRect(
          Rect.fromLTRB(
            startX - widthPixels / 2,
            startY,
            startX + widthPixels / 2,
            endY,
          ),
          paint,
        );
      } else {
        // Warn for invalid (diagonal) aisles
        final warningMessage = context != null 
          ? '${AppLocalizations.of(context!)?.translate('warning_aisle_not_horizontal_vertical') ?? 'Warning: Aisle'} ${aisle['id']} ${AppLocalizations.of(context!)?.translate('is_neither_horizontal_nor_vertical') ?? 'is neither horizontal nor vertical'} '
            '(${AppLocalizations.of(context!)?.translate('start') ?? 'start'}: (${aisle['start']['x']}, ${aisle['start']['y']}), '
            '${AppLocalizations.of(context!)?.translate('end') ?? 'end'}: (${aisle['end']['x']}, ${aisle['end']['y']}))'
          : 'Warning: Aisle ${aisle['id']} is neither horizontal nor vertical '
            '(start: (${aisle['start']['x']}, ${aisle['start']['y']}), '
            'end: (${aisle['end']['x']}, ${aisle['end']['y']}))';
        print(warningMessage);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    if (oldDelegate is StoreLayoutPainter) {
      return aisles != oldDelegate.aisles;
    }
    return true;
  }
}

// Placeholder for NavigationPathPainter
class NavigationPathPainter extends CustomPainter {
  final List<Offset> pathPoints;
  final bool showDirections;
  final BuildContext? context; // Add context for localization

  NavigationPathPainter({
    required this.pathPoints,
    this.showDirections = true,
    this.context,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (pathPoints.length < 2) return;

    // Adjust path points to match icon centers
    // Icons are positioned with -75 offset, so we need to adjust the path accordingly
    final adjustedPathPoints = pathPoints.map((point) {
      return Offset(point.dx, point.dy); // Half of the 75px offset to center on icon
    }).toList();

    // Path line paint
    final pathPaint = Paint()
      ..color = Colors.green.withOpacity(0.8)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Draw path with adjusted points
    final path = Path();
    path.moveTo(adjustedPathPoints.first.dx, adjustedPathPoints.first.dy);
    for (int i = 1; i < adjustedPathPoints.length; i++) {
      path.lineTo(adjustedPathPoints[i].dx, adjustedPathPoints[i].dy);
    }
    canvas.drawPath(path, pathPaint);

    // Draw waypoint markers (intermediate points only) with adjusted positions
    final waypointPaint = Paint()
      ..color = Colors.green
      ..style = PaintingStyle.fill;

    for (int i = 1; i < adjustedPathPoints.length - 1; i++) {
      canvas.drawCircle(adjustedPathPoints[i], 3, waypointPaint);
    }

    // Draw direction arrows with adjusted positions
    if (showDirections) {
      _drawDirectionArrows(canvas, adjustedPathPoints);
    }
  }

  void _drawDirectionArrows(Canvas canvas, List<Offset> points) {
    if (points.length < 2) return;

    final arrowPaint = Paint()
      ..color = Colors.green.shade700
      ..strokeWidth = 2
      ..style = PaintingStyle.fill;

    // Draw arrows every few points
    for (int i = 0; i < points.length - 1; i += 3) {
      if (i + 1 >= points.length) continue;

      final start = points[i];
      final end = points[i + 1];
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final angle = atan2(dy, dx);

      // Arrow position (midpoint)
      final arrowPos = Offset(
        start.dx + dx * 0.5,
        start.dy + dy * 0.5,
      );

      // Draw arrow head
      const arrowSize = 8.0;
      final path = Path();
      path.moveTo(
        arrowPos.dx + arrowSize * cos(angle),
        arrowPos.dy + arrowSize * sin(angle),
      );
      path.lineTo(
        arrowPos.dx + arrowSize * cos(angle - 2.5),
        arrowPos.dy + arrowSize * sin(angle - 2.5),
      );
      path.lineTo(
        arrowPos.dx + arrowSize * cos(angle + 2.5),
        arrowPos.dy + arrowSize * sin(angle + 2.5),
      );
      path.close();

      canvas.drawPath(path, arrowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// Helper to convert grid to real scale
List<Offset> convertPathToRealCoordinates(
  List<PathNode> path,
  double storeWidthMeters,
  double storeHeightMeters,
    int gridWidth,
  int gridHeight,
  double canvasWidth,
  double canvasHeight,
  double offsetX,
  double offsetY
) {
  if (path.isEmpty) return [];
  
  final destWidth = canvasWidth - (offsetX * 2);
  final destHeight = canvasHeight - (offsetY * 2);
  
  return path.map((node) {
    // Convert grid coordinates to meter coordinates
    final xMeters = (node.x / gridWidth) * storeWidthMeters;
    final yMeters = (node.y / gridHeight) * storeHeightMeters;
    
    // Convert meter coordinates to canvas coordinates
    return Offset(
      (xMeters / storeWidthMeters) * destWidth + offsetX,
      (yMeters / storeHeightMeters) * destHeight + offsetY
    );
  }).toList();
}

// Function to load and parse the obstacles JSON file
Future<List<List<int>>> loadObstaclesGrid() async {
  try {
    // Default grid if file can't be loaded
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    List<List<int>> defaultGrid = List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
    
    // Try to read the JSON file
    final appDir = Directory.current.path;
    final String obstaclesPath = '$appDir/drovver/json/store_grid.json';
    final file = File(obstaclesPath);
    
    if (await file.exists()) {
      final jsonString = await file.readAsString();
      final jsonData = json.decode(jsonString);
      
      // Check if it's a valid format (array of arrays)
      if (jsonData is List) {
        List<List<int>> grid = [];
        
        for (var row in jsonData) {
          if (row is List) {
            List<int> gridRow = [];
            for (var cell in row) {
              // Convert to int (0 for walkable, 1 for obstacle)
              gridRow.add(cell == 1 ? 1 : 0);
            }
            grid.add(gridRow);
          }
        }
        
        if (grid.isNotEmpty && grid[0].isNotEmpty) {
         //log.log('Obstacles grid loaded successfully: ${grid.length}x${grid[0].length}', level: LogLevel.info);
          return grid;
        }
      }
      
     //log.log('Invalid obstacles grid format, using default grid', level: LogLevel.error);
    } else {
     //log.log('Obstacles file not found at $obstaclesPath, using default grid', level: LogLevel.warning);
    }
    
    return defaultGrid;
  } catch (e) {
   //log.log('Error loading obstacles grid: $e', level: LogLevel.error);
    
    // Return a default grid with no obstacles
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    return List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
  }
}

class CoordinateGridPainter extends CustomPainter {
  final BuildContext? context; // Add context for localization

  CoordinateGridPainter({this.context});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..strokeWidth = 1;
    
    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );
    
    final meterUnit = context != null 
      ? (AppLocalizations.of(context!)?.translate('meter_unit') ?? 'm')
      : 'm';
    
    // Draw vertical lines every 100px (representing ~3.125m)
    for (int i = 0; i <= 8; i++) {
      double x = (i * size.width) / 8;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      
      // Add meter labels
      double meters = (i * 20.0) / 8; // 25m total width
      textPainter.text = TextSpan(
        text: '${meters.toStringAsFixed(1)}$meterUnit',
        style: const TextStyle(color: Colors.black, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(x + 2, 2));
    }
    
    // Draw horizontal lines every 100px (representing ~2m)
    for (int i = 0; i <= 6; i++) {
      double y = (i * size.height) / 6;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      
      // Add meter labels
      double meters = (i * 12.0) / 6; // 12m total height
      textPainter.text = TextSpan(
        text: '${meters.toStringAsFixed(1)}$meterUnit',
        style: const TextStyle(color: Colors.black, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(2, y + 2));
    }
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// Enhanced navigation path painter
class EnhancedNavigationPathPainter extends CustomPainter {
  final List<Offset> pathPoints;
  final int currentWaypointIndex;
  final bool isNavigating;
  final double progress;
  final BuildContext? context; // Add context for localization

  EnhancedNavigationPathPainter({
    required this.pathPoints,
    this.currentWaypointIndex = 0,
    this.isNavigating = false,
    this.progress = 0.0,
    this.context,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (pathPoints.isEmpty) return;

    // Path line paint
    final pathPaint = Paint()
      ..color = isNavigating ? Colors.blue : Colors.green
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Draw path
    final path = Path();
    path.moveTo(pathPoints.first.dx, pathPoints.first.dy);
    
    for (int i = 1; i < pathPoints.length; i++) {
      path.lineTo(pathPoints[i].dx, pathPoints[i].dy);
    }
    
    canvas.drawPath(path, pathPaint);

    // Draw waypoint markers
    final waypointPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final waypointBorderPaint = Paint()
      ..color = isNavigating ? Colors.blue : Colors.green
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < pathPoints.length; i++) {
      if (i % 3 == 0 || i == pathPoints.length - 1) { // Show every 3rd waypoint + destination
        canvas.drawCircle(pathPoints[i], 6, waypointPaint);
        canvas.drawCircle(pathPoints[i], 6, waypointBorderPaint);
      }
    }

    // Highlight current waypoint if navigating
    if (isNavigating && currentWaypointIndex < pathPoints.length) {
      final currentPaint = Paint()
        ..color = Colors.orange
        ..style = PaintingStyle.fill;
      
      canvas.drawCircle(pathPoints[currentWaypointIndex], 8, currentPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _UnscannedProductPanel extends StatefulWidget {
  final Uint8List? cameraSnapshot; // ✅ Changed from Stream to single image
  final VoidCallback onClose;

  const _UnscannedProductPanel({
    this.cameraSnapshot, // ✅ Single frame snapshot
    required this.onClose
  });

  @override
  _UnscannedProductPanelState createState() => _UnscannedProductPanelState();
}

class _UnscannedProductPanelState extends State<_UnscannedProductPanel> 
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 500), // ✅ Fixed from 5000ms
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: const Offset(0.0, 0.0),
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final panelWidth = screenWidth < 400 ? screenWidth * 0.5 : 650.0;
    
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Semi-transparent background
          GestureDetector(
            onTap: () {}, // Non-dismissible by background tap
            child: Container(
              color: Colors.black.withOpacity(0.4),
            ),
          ),
          
          // Full-height sliding panel
          SlideTransition(
            position: _slideAnimation,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: panelWidth,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: ThemeManager.instance.getColor(
                    'dialog.removal.container.background.gradient.startColor'
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(-2, 0),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)?.translate('unscanned_product') ?? 
                              'Unscanned Product',
                              style: const TextStyle(
                                fontSize: 35,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    
                    // Content
                    Expanded(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16.0, 
                            vertical: 8.0
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('unscanned_product_message') ?? 
                                'You cannot place an item in the basket without scanning it. Please remove all unscanned items.',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 30
                                ),
                              ),
                              const SizedBox(height: 40),
                              
                              // ✅ MODIFIED: Static snapshot instead of live stream
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.grey[700]!,
                                    width: 2.0,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.3),
                                      blurRadius: 8,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: panelWidth - 32,
                                    height: 400,
                                    child: widget.cameraSnapshot != null
                                        ? Image.memory(
                                            widget.cameraSnapshot!,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true, // ✅ Smooth rendering
                                            errorBuilder: (context, error, stackTrace) {
                                              return _buildNoFeedWidget(context);
                                            },
                                          )
                                        : _buildNoFeedWidget(context),
                                  ),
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
          ),
        ],
      ),
    );
  }

  // ✅ Helper widget for "no feed" state
  Widget _buildNoFeedWidget(BuildContext context) {
    return Container(
      color: Colors.grey[200],
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.videocam_off,
              size: 60,
              color: Colors.grey,
            ),
            const SizedBox(height: 10),
            Text(
              AppLocalizations.of(context)?.translate('no_camera_available') ?? 
              'No camera available',
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _IncorrectProductPanel extends StatefulWidget {
  final Uint8List? cameraSnapshot; // ✅ Changed from Stream to single image
  final VoidCallback onClose;
  final Map<String, dynamic> product;

  const _IncorrectProductPanel({
    required this.product, 
    this.cameraSnapshot, // ✅ Single frame snapshot
    required this.onClose
  });

  @override
  _IncorrectProductPanelState createState() => _IncorrectProductPanelState();
}

class _IncorrectProductPanelState extends State<_IncorrectProductPanel> 
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    
    _controller = AnimationController(
      duration: const Duration(milliseconds: 500), // ✅ Fixed from 5000ms
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: const Offset(0.0, 0.0),
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.product['image'];
    final screenWidth = MediaQuery.of(context).size.width;
    final panelWidth = screenWidth < 400 ? screenWidth * 0.5 : 650.0;

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Semi-transparent background
          GestureDetector(
            onTap: () {}, 
            child: Container(
              color: Colors.black.withOpacity(0.4),
            ),
          ),
          
          // Full-height sliding panel
          SlideTransition(
            position: _slideAnimation,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: panelWidth,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: ThemeManager.instance.getColor(
                    'dialog.removal.container.background.gradient.startColor'
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(-2, 0),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Center(
                        child: Text(
                          AppLocalizations.of(context)?.translate('incorrect_product') ?? 'Incorrect Product',
                          style: const TextStyle(
                            fontSize: 35,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    
                    // Content
                    Expanded(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16.0, 
                            vertical: 8.0
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('incorrect_product_message') ?? 
                                'The scanned product does not match the expected weight. Please remove the incorrect item.',
                                style: const TextStyle(color: Colors.white, fontSize: 25),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              
                              // ✅ MODIFIED: Static snapshot instead of live stream
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.grey[700]!,
                                    width: 2.0,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.3),
                                      blurRadius: 8,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: panelWidth - 32,
                                    height: 400,
                                    child: widget.cameraSnapshot != null
                                        ? Image.memory(
                                            widget.cameraSnapshot!,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true, // ✅ Smooth rendering
                                            errorBuilder: (context, error, stackTrace) {
                                              return _buildNoFeedWidget(context);
                                            },
                                          )
                                        : _buildNoFeedWidget(context),
                                  ),
                                ),
                              ),
                              
                              const SizedBox(height: 20),
                              
                              // Incorrect product indicator
                              Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.arrow_upward, color: Colors.red, size: 36), // Larger icon
                                    const SizedBox(width: 12),
                                    Text(
                                      AppLocalizations.of(context)?.translate('this_is_incorrect_product') ?? 'This is the incorrect product',
                                      style: const TextStyle(
                                        fontSize: 22, // Larger font size
                                        fontWeight: FontWeight.bold,
                                        color: Colors.red,
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 20),
                              
                              // Expected product section
                              Text(
                                AppLocalizations.of(context)?.translate('expected_product') ?? 
                                'Expected Product:',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 10),
                              
                              // Product name
                              Text(
                                widget.product['name'] ?? 
                                (AppLocalizations.of(context)?.translate('product_name') ?? 'Product Name'),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              
                              // Product image
                              Container(
                                width: 250,
                                height: 250,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.1),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                  border: Border.all(color: Colors.grey.shade200, width: 2),
                                  image: image != null && image.isNotEmpty
                                      ? DecorationImage(
                                          image: FileImage(File(image)),
                                          fit: BoxFit.cover,
                                        )
                                      : null,
                                ),
                                child: image == null || image.isEmpty
                                    ? Icon(
                                        Icons.image, 
                                        size: 50, 
                                        color: Colors.grey,
                                      )
                                    : null,
                              ),
                              
                              const SizedBox(height: 16),
                              
                              // Price information
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (widget.product['price'] != widget.product['finalPrice'])
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12, 
                                        vertical: 6
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.red.shade50,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        '\$${(widget.product['price'] ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 16,
                                          decoration: TextDecoration.lineThrough,
                                          color: Colors.red.shade700,
                                        ),
                                      ),
                                    ),
                                  if (widget.product['price'] != widget.product['finalPrice']) 
                                    const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12, 
                                      vertical: 6
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text(
                                      '\$${(widget.product['finalPrice'] ?? 0.0).toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green.shade700,
                                      ),
                                    ),
                                  ),
                                ],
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
          ),
        ],
      ),
    );
  }

  // ✅ Helper widget for "no feed" state
  Widget _buildNoFeedWidget(BuildContext context) {
    return Container(
      color: Colors.grey[200],
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.videocam_off,
              size: 60,
              color: Colors.grey,
            ),
            const SizedBox(height: 10),
            Text(
              AppLocalizations.of(context)?.translate('no_camera_available') ?? 
              'No camera available',
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

// Enhanced Custom Numeric Keyboard Widget with Phone Number Formatting
class CustomJustNumericKeyboard extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onSubmit;
  final VoidCallback? onFocusRequest;
  final String Function(String)? formatPhoneNumber;
  final BuildContext? context; // Add context for localization

  const CustomJustNumericKeyboard({
    super.key,
    required this.controller,
    this.onSubmit,
    this.onFocusRequest,
    this.formatPhoneNumber,
    this.context,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.36,
      mainAxisSpacing: 8, // Reduced spacing
      crossAxisSpacing: 8, // Reduced spacing
      children: [
        // Numbers 1-9
        for (int i = 1; i <= 9; i++)
          _buildKeyButton(
            context,
            i.toString(),
            () {
              _onNumberPressed(i.toString());
              onFocusRequest?.call();
            },
          ),
        
        // Backspace button - Fixed color
        _buildKeyButton(
          context,
          '⌫',
          () {
            _onBackspacePressed();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.grey.shade300, // Changed to grey
          textColor: Colors.black87,
          semanticLabel: AppLocalizations.of(context)?.translate('backspace_button') ?? 'Backspace',
        ),
        
        // Zero
        _buildKeyButton(
          context,
          '0',
          () {
            _onNumberPressed('0');
            onFocusRequest?.call();
          },
        ),
        
        // Submit/Enter button - Fixed color
        _buildKeyButton(
          context,
          '↵',
          () {
            onSubmit?.call();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.blue.shade600, // Changed to grey
          textColor: const Color.fromARGB(255, 255, 255, 255),
          fontSize: 60,
          semanticLabel: AppLocalizations.of(context)?.translate('submit_enter_button') ?? 'Submit/Enter',
        ),
      ],
    );
  }

  void _onNumberPressed(String number) {
    final currentText = controller.text;
    final newText = currentText + number;
    
    // Apply phone number formatting if function is provided
    if (formatPhoneNumber != null) {
      final formatted = formatPhoneNumber!(newText);
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    } else {
      controller.text = newText;
    }
  }

  void _onBackspacePressed() {
    if (controller.text.isNotEmpty) {
      final currentText = controller.text;
      final newText = currentText.substring(0, currentText.length - 1);
      
      // Apply phone number formatting if function is provided
      if (formatPhoneNumber != null) {
        final formatted = formatPhoneNumber!(newText);
        controller.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      } else {
        controller.text = newText;
      }
    }
  }

  Widget _buildKeyButton(
    BuildContext context,
    String text,
    VoidCallback onPressed, {
    Color? backgroundColor,
    Color? textColor,
    double? fontSize, // Add this parameter
    String? semanticLabel,
  }) {
    return Semantics(
      button: true,
      label: semanticLabel ?? '${AppLocalizations.of(context)?.translate('number_key') ?? 'Number key'} $text',
      onTap: onPressed,
      child: Material(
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
              border: Border.all(color: Colors.grey.shade300),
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
                  fontSize: fontSize ?? 42, // Use custom fontSize or default
                  fontWeight: FontWeight.w600,
                  color: textColor ?? Colors.black87,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SimpleBackgroundPainter extends CustomPainter {
  final BuildContext? context; // Add context for localization

  SimpleBackgroundPainter({this.context});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.shade200
      ..strokeWidth = 1;

    // Draw a simple grid
    const gridSpacing = 50.0;
    
    // Vertical lines
    for (double x = 0; x <= size.width; x += gridSpacing) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        paint,
      );
    }
    
    // Horizontal lines
    for (double y = 0; y <= size.height; y += gridSpacing) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// Helper class for creating localized navigation components
class LocalizedNavigationFactory {
  static AStar createAStar(List<List<int>> grid, BuildContext context) {
        return AStar(grid, context: context);
  }
  
  static StoreLayoutPainter createStoreLayoutPainter({
    required List<dynamic> aisles,
    double storeWidthMeters = 20.0,
    double storeHeightMeters = 12.0,
    double canvasWidth = 1100.0,
    double canvasHeight = 700.0,
    required BuildContext context,
  }) {
    return StoreLayoutPainter(
      aisles: aisles,
      storeWidthMeters: storeWidthMeters,
      storeHeightMeters: storeHeightMeters,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      context: context,
    );
  }
  
  static NavigationPathPainter createNavigationPathPainter({
    required List<Offset> pathPoints,
    bool showDirections = true,
    required BuildContext context,
  }) {
    return NavigationPathPainter(
      pathPoints: pathPoints,
      showDirections: showDirections,
      context: context,
    );
  }
  
  static EnhancedNavigationPathPainter createEnhancedNavigationPathPainter({
    required List<Offset> pathPoints,
    int currentWaypointIndex = 0,
    bool isNavigating = false,
    double progress = 0.0,
    required BuildContext context,
  }) {
    return EnhancedNavigationPathPainter(
      pathPoints: pathPoints,
      currentWaypointIndex: currentWaypointIndex,
      isNavigating: isNavigating,
      progress: progress,
      context: context,
    );
  }
  
  static CoordinateGridPainter createCoordinateGridPainter(BuildContext context) {
    return CoordinateGridPainter(context: context);
  }
  
  static SimpleBackgroundPainter createSimpleBackgroundPainter(BuildContext context) {
    return SimpleBackgroundPainter(context: context);
  }
}

// Enhanced pathfinding helper with localization
class LocalizedPathfindingHelper {
  final BuildContext context;
  
  LocalizedPathfindingHelper(this.context);
  
  String getPathfindingStatus(List<PathNode> path) {
    if (path.isEmpty) {
      return AppLocalizations.of(context)?.translate('no_path_found') ?? 'No path found';
    } else if (path.length == 1) {
      return AppLocalizations.of(context)?.translate('already_at_destination') ?? 'Already at destination';
    } else {
      final stepsCount = path.length - 1;
      return '${AppLocalizations.of(context)?.translate('path_found_with_steps') ?? 'Path found with'} $stepsCount ${AppLocalizations.of(context)?.translate('steps') ?? 'steps'}';
    }
  }
  
  String getNavigationInstruction(int currentIndex, List<PathNode> path) {
    if (currentIndex >= path.length - 1) {
      return AppLocalizations.of(context)?.translate('destination_reached') ?? 'Destination reached';
    }
    
    final remaining = path.length - currentIndex - 1;
    return '${remaining} ${AppLocalizations.of(context)?.translate('steps_remaining') ?? 'steps remaining'}';
  }
  
  String getDirectionInstruction(PathNode current, PathNode next) {
    final dx = next.x - current.x;
    final dy = next.y - current.y;
    
    if (dx > 0 && dy == 0) {
      return AppLocalizations.of(context)?.translate('go_right') ?? 'Go right';
    } else if (dx < 0 && dy == 0) {
      return AppLocalizations.of(context)?.translate('go_left') ?? 'Go left';
    } else if (dx == 0 && dy > 0) {
      return AppLocalizations.of(context)?.translate('go_down') ?? 'Go down';
    } else if (dx == 0 && dy < 0) {
      return AppLocalizations.of(context)?.translate('go_up') ?? 'Go up';
    } else if (dx > 0 && dy > 0) {
      return AppLocalizations.of(context)?.translate('go_down_right') ?? 'Go down-right';
    } else if (dx < 0 && dy > 0) {
      return AppLocalizations.of(context)?.translate('go_down_left') ?? 'Go down-left';
    } else if (dx > 0 && dy < 0) {
      return AppLocalizations.of(context)?.translate('go_up_right') ?? 'Go up-right';
    } else if (dx < 0 && dy < 0) {
      return AppLocalizations.of(context)?.translate('go_up_left') ?? 'Go up-left';
    }
    
    return AppLocalizations.of(context)?.translate('continue_forward') ?? 'Continue forward';
  }
}

// Enhanced error handling with localization
class LocalizedErrorHandler {
  final BuildContext context;
  
  LocalizedErrorHandler(this.context);
  
  String getObstacleGridError(String error) {
    if (error.contains('file not found')) {
      return AppLocalizations.of(context)?.translate('obstacle_file_not_found') ?? 'Obstacle file not found, using default grid';
    } else if (error.contains('invalid format')) {
      return AppLocalizations.of(context)?.translate('invalid_obstacle_format') ?? 'Invalid obstacle grid format, using default grid';
    } else {
      return '${AppLocalizations.of(context)?.translate('error_loading_obstacles') ?? 'Error loading obstacles grid'}: $error';
    }
  }
  
  String getStoreLayoutError(String error) {
    return '${AppLocalizations.of(context)?.translate('error_loading_store_layout') ?? 'Error loading store layout'}: $error';
  }
  
  String getNavigationError(String error) {
    return '${AppLocalizations.of(context)?.translate('navigation_error') ?? 'Navigation error'}: $error';
  }
}

// Enhanced loading function with localization
Future<List<List<int>>> loadObstaclesGridWithLocalization(BuildContext context) async {
  final errorHandler = LocalizedErrorHandler(context);
  
  try {
    // Default grid if file can't be loaded
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    List<List<int>> defaultGrid = List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
    
    // Try to read the JSON file
    final appDir = Directory.current.path;
    final String obstaclesPath = '$appDir/drovver/json/store_grid.json';
    final file = File(obstaclesPath);
    
    if (await file.exists()) {
      final jsonString = await file.readAsString();
      final jsonData = json.decode(jsonString);
      
      // Check if it's a valid format (array of arrays)
      if (jsonData is List) {
        List<List<int>> grid = [];
        
        for (var row in jsonData) {
          if (row is List) {
            List<int> gridRow = [];
            for (var cell in row) {
              // Convert to int (0 for walkable, 1 for obstacle)
              gridRow.add(cell == 1 ? 1 : 0);
            }
            grid.add(gridRow);
          }
        }
        
        if (grid.isNotEmpty && grid[0].isNotEmpty) {
          final successMessage = '${AppLocalizations.of(context)?.translate('obstacles_grid_loaded_successfully') ?? 'Obstacles grid loaded successfully'}: ${grid.length}x${grid[0].length}';
         //log.log(successMessage, level: LogLevel.info);
          return grid;
        }
      }
      
     //log.log(errorHandler.getObstacleGridError('invalid format'), level: LogLevel.error);
    } else {
     //log.log(errorHandler.getObstacleGridError('file not found'), level: LogLevel.warning);
    }
    
    return defaultGrid;
  } catch (e) {
   //log.log(errorHandler.getObstacleGridError(e.toString()), level: LogLevel.error);
    
    // Return a default grid with no obstacles
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    return List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
  }
}

// Usage example widget with localization
class LocalizedNavigationWidget extends StatefulWidget {
  final List<Offset> pathPoints;
  final bool isNavigating;
  final int currentWaypointIndex;
  
  const LocalizedNavigationWidget({
    Key? key,
    required this.pathPoints,
    this.isNavigating = false,
    this.currentWaypointIndex = 0,
  }) : super(key: key);
  
  @override
  _LocalizedNavigationWidgetState createState() => _LocalizedNavigationWidgetState();
}

class _LocalizedNavigationWidgetState extends State<LocalizedNavigationWidget> {
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppLocalizations.of(context)?.translate('navigation_view') ?? 'Navigation view',
      child: Column(
        children: [
          // Navigation status
          Container(
            padding: const EdgeInsets.all(16),
            child: Text(
              widget.isNavigating 
                ? (AppLocalizations.of(context)?.translate('navigation_active') ?? 'Navigation active')
                : (AppLocalizations.of(context)?.translate('navigation_inactive') ?? 'Navigation inactive'),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: widget.isNavigating ? Colors.green : Colors.grey,
              ),
            ),
          ),
          // Navigation canvas
          Expanded(
            child: CustomPaint(
              painter: LocalizedNavigationFactory.createEnhancedNavigationPathPainter(
                pathPoints: widget.pathPoints,
                currentWaypointIndex: widget.currentWaypointIndex,
                isNavigating: widget.isNavigating,
                context: context,
              ),
              child: Container(),
            ),
          ),
        ],
      ),
    );
  }
}

class AnimatedFilledBasketIcon extends StatelessWidget {
  final double fillPercentage;
  final double size;
  final Color fillColor;
  final Color emptyColor;

  const AnimatedFilledBasketIcon({
    Key? key,
    required this.fillPercentage,
    this.size = 40.0,
    this.fillColor = Colors.blue,
    this.emptyColor = Colors.grey,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          // Grey background basket
          Icon(
            Icons.shopping_cart_outlined,
            size: size,
            color: emptyColor,
          ),
          // Animated blue filled portion
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            child: ClipRect(
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: fillPercentage,
                child: Icon(
                  Icons.shopping_cart_outlined,
                  size: size,
                  color: fillColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
class FilledBasketIcon extends StatelessWidget {
  final double fillPercentage; // 0.0 to 1.0
  final double size;
  final Color fillColor;
  final Color emptyColor;

  const FilledBasketIcon({
    Key? key,
    required this.fillPercentage,
    this.size = 40.0,
    this.fillColor = Colors.blue,
    this.emptyColor = Colors.grey,
  }) : super(key: key);

  String _getCartImage() {
    // Convert fillPercentage (0.0 to 1.0) to actual percentage
    double percentage = fillPercentage * 100;
    
    if (percentage < 25) {
      return 'images/cart.jpeg';
    } else if (percentage < 50) {
      return 'images/cart1.jpeg';
    } else if (percentage < 75) {
      return 'images/cart2.jpeg';
    } else if (percentage < 100) {
      return 'images/cart3.jpeg';
    } else {
      return 'images/cart4.jpeg';
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        _getCartImage(),
        width: size,
        height: size,
        fit: BoxFit.contain,
      ),
    );
  }
}

// Also update BasketWithWeight if needed
class BasketWithWeight extends StatelessWidget {
  final double fillPercentage;
  final double totalWeight;

  const BasketWithWeight({
    Key? key,
    required this.fillPercentage,
    required this.totalWeight,
  }) : super(key: key);

  String _getCartImage() {
    double percentage = fillPercentage * 100;
    
    if (percentage < 25) {
      return 'images/cart.jpeg';
    } else if (percentage < 50) {
      return 'images/cart1.jpeg';
    } else if (percentage < 75) {
      return 'images/cart2.jpeg';
    } else if (percentage < 100) {
      return 'images/cart3.jpeg';
    } else {
      return 'images/cart4.jpeg';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          _getCartImage(),
          width: 28.0,
          height: 28.0,
          fit: BoxFit.contain,
        ),
        const SizedBox(height: 4),
        Text(
          '${totalWeight.toStringAsFixed(1)}kg',
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
class RedGlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const glowWidth = 30.0;
    
    // Top glow
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, glowWidth),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.red.withOpacity(0.8),
            Colors.red.withOpacity(0.5),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, glowWidth)),
    );
    
    // Bottom glow
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - glowWidth, size.width, glowWidth),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.red.withOpacity(0.8),
            Colors.red.withOpacity(0.5),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, size.height - glowWidth, size.width, glowWidth)),
    );
    
    // Left glow
    canvas.drawRect(
      Rect.fromLTWH(0, 0, glowWidth, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.red.withOpacity(0.8),
            Colors.red.withOpacity(0.5),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, glowWidth, size.height)),
    );
    
    // Right glow
    canvas.drawRect(
      Rect.fromLTWH(size.width - glowWidth, 0, glowWidth, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: [
            Colors.red.withOpacity(0.8),
            Colors.red.withOpacity(0.5),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(size.width - glowWidth, 0, glowWidth, size.height)),
    );
    
    // Soft corner blending with radial gradients
    final cornerRadius = glowWidth * 1.5; // Larger radius for softer corners
    
    // Top-Left Corner
    final topLeftRect = Rect.fromLTWH(0, 0, cornerRadius, cornerRadius);
    canvas.drawRect(
      topLeftRect,
      Paint()
        ..blendMode = BlendMode.screen // Blend mode for smooth mixing
        ..shader = RadialGradient(
          center: Alignment.topLeft,
          radius: 1.0,
          colors: [
            Colors.red.withOpacity(0.6),
            Colors.red.withOpacity(0.4),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(topLeftRect),
    );
    
    // Top-Right Corner
    final topRightRect = Rect.fromLTWH(size.width - cornerRadius, 0, cornerRadius, cornerRadius);
    canvas.drawRect(
      topRightRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.topRight,
          radius: 1.0,
          colors: [
            Colors.red.withOpacity(0.6),
            Colors.red.withOpacity(0.4),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(topRightRect),
    );
    
    // Bottom-Left Corner
    final bottomLeftRect = Rect.fromLTWH(0, size.height - cornerRadius, cornerRadius, cornerRadius);
    canvas.drawRect(
      bottomLeftRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.bottomLeft,
          radius: 1.0,
          colors: [
            Colors.red.withOpacity(0.6),
            Colors.red.withOpacity(0.4),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(bottomLeftRect),
    );
    
    // Bottom-Right Corner
    final bottomRightRect = Rect.fromLTWH(size.width - cornerRadius, size.height - cornerRadius, cornerRadius, cornerRadius);
    canvas.drawRect(
      bottomRightRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.bottomRight,
          radius: 1.0,
          colors: [
            Colors.red.withOpacity(0.6),
            Colors.red.withOpacity(0.4),
            Colors.red.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(bottomRightRect),
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
class YellowGlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const glowWidth = 30.0;
    
    // Top glow
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, glowWidth),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.yellow.withOpacity(0.8),
            Colors.yellow.withOpacity(0.5),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, glowWidth)),
    );
    
    // Bottom glow
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - glowWidth, size.width, glowWidth),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.yellow.withOpacity(0.8),
            Colors.yellow.withOpacity(0.5),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, size.height - glowWidth, size.width, glowWidth)),
    );
    
    // Left glow
    canvas.drawRect(
      Rect.fromLTWH(0, 0, glowWidth, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.yellow.withOpacity(0.8),
            Colors.yellow.withOpacity(0.5),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, glowWidth, size.height)),
    );
    
    // Right glow
    canvas.drawRect(
      Rect.fromLTWH(size.width - glowWidth, 0, glowWidth, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: [
            Colors.yellow.withOpacity(0.8),
            Colors.yellow.withOpacity(0.5),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(size.width - glowWidth, 0, glowWidth, size.height)),
    );
    
    // Soft corner blending with radial gradients
    final cornerRadius = glowWidth * 1.5; // Larger radius for softer corners
    
    // Top-Left Corner
    final topLeftRect = Rect.fromLTWH(0, 0, cornerRadius, cornerRadius);
    canvas.drawRect(
      topLeftRect,
      Paint()
        ..blendMode = BlendMode.screen // Blend mode for smooth mixing
        ..shader = RadialGradient(
          center: Alignment.topLeft,
          radius: 1.0,
          colors: [
            Colors.yellow.withOpacity(0.6),
            Colors.yellow.withOpacity(0.4),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(topLeftRect),
    );
    
    // Top-Right Corner
    final topRightRect = Rect.fromLTWH(size.width - cornerRadius, 0, cornerRadius, cornerRadius);
    canvas.drawRect(
      topRightRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.topRight,
          radius: 1.0,
          colors: [
            Colors.yellow.withOpacity(0.6),
            Colors.yellow.withOpacity(0.4),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(topRightRect),
    );
    
    // Bottom-Left Corner
    final bottomLeftRect = Rect.fromLTWH(0, size.height - cornerRadius, cornerRadius, cornerRadius);
    canvas.drawRect(
      bottomLeftRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.bottomLeft,
          radius: 1.0,
          colors: [
            Colors.yellow.withOpacity(0.6),
            Colors.yellow.withOpacity(0.4),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(bottomLeftRect),
    );
    
    // Bottom-Right Corner
    final bottomRightRect = Rect.fromLTWH(size.width - cornerRadius, size.height - cornerRadius, cornerRadius, cornerRadius);
    canvas.drawRect(
      bottomRightRect,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          center: Alignment.bottomRight,
          radius: 1.0,
          colors: [
            Colors.yellow.withOpacity(0.6),
            Colors.yellow.withOpacity(0.4),
            Colors.yellow.withOpacity(0.2),
            Colors.transparent,
          ],
          stops: [0.0, 0.4, 0.7, 1.0],
        ).createShader(bottomRightRect),
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
