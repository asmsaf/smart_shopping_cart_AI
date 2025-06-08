import 'dart:async';
import 'package:async/async.dart'; // Add this import
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'database_helper.dart';
import 'bluetooth_service.dart';
import 'dart:ui' as ui;
import 'logging_service.dart';
import 'package:http/http.dart' as http;
import 'custom_numeric_keyboard.dart';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'api_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:smart_shopping_cart/custom_just_numeric_keyboard.dart';
import 'package:numberpicker/numberpicker.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'localization.dart';
import 'main_app_screen.dart' as globals;
import 'main.dart' as mainglobals;
import 'them_manager.dart';
import 'weight_converter.dart';

String cartSerialNumber = "";
int storeCode = 0;
double tax = 0.0;

final DatabaseHelper dbHelper = DatabaseHelper();

class InvoiceList extends StatefulWidget {
  final ApiService apiService;
  final VoidCallback? resetInactivityTimer;
  final BluetoothService bluetoothService; // Added required parameter

  const InvoiceList({
    super.key,
    required this.apiService,
    this.resetInactivityTimer,
    required this.bluetoothService, // Make BluetoothService required
  });

  @override
  _InvoiceListState createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> with SingleTickerProviderStateMixin {
  Process? _libcameraProcess;

  bool _isStreaming = false;
  RawDatagramSocket? _udpSocket;
  final List<Map<String, dynamic>> _products = [];

  List<Map<String, dynamic>> _offerProducts = [];
  double _total = 0.0;
  int cameraSwitchTime = 8;

  Timer? _switchTimer;
  bool _isDisposed = false;
  bool _isLayoutComplete = false;
  final GlobalKey _scaffoldKey = GlobalKey();
  double _taxAmount = 0.0;
  bool _isScanning = false;
  final FocusNode _barcodeFocusNode = FocusNode();
  final TextEditingController _barcodeController = TextEditingController();
  String _currentInvoiceCode = '';
  bool _invoiceInitialized = false;
  bool _showProductPopup = false;
  bool _showMapPopup = false;
  Map<String, dynamic>? _currentScannedProduct;
  Map<String, dynamic>? _currentMapProduct;
  Timer? _popupTimer;
  double _discountAmount = 0.0;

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

  // Map-related variables
  Future<ui.Image?>? _floorPlanFuture;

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
  // Add these properties to your class
  final List<double> _recentXValues = [];
  final List<double> _recentYValues = [];
  final int _filterWindow = 5; // Size of the moving average window
  final double _minimumMovementThreshold = 0.5; // Meters
  bool _showOfferPopup = false;
  Map<String, dynamic>? _currentOfferProduct;
  Timer? _proximityCheckTimer;
  final Set<int> _dismissedOfferIds = {};
  List<List<int>> _obstaclesGrid = [];
  List<Offset> _navigationPath = [];
  bool _isLoadingPath = false;
  double _routeDistance = 0.0;
  ui.Image? _floorPlanImage;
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
  int _productsPendingRemovalKey = 0;
  double diffrenceWeightTolerance=0.0;
  List<Map<String, dynamic>> _candidates = [];


  @override
  void initState() {
    super.initState();
     _initializeInvoice();
    _tareLoadCell();
    _expectedWeight = 0.0;
    _startWeightPolling();
    _loadObstaclesGrid();
    try {
      MediaKit.ensureInitialized();
    } catch (e, stackTrace) {
      log.log('Error initializing media_kit: $e\nStack trace: $stackTrace', level: LogLevel.error);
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
      log.log('Customer: ${globals.customerInfo?["name"]}', level: LogLevel.info);
    }
    //#_getInfoNeeded();
    _startUdpStream();
    _loadSliderMedia();
    _fetchOfferProducts();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted && !_isDisposed) {
        widget.resetInactivityTimer?.call();
        await dbHelper.clearUnpaidItems();
        _focusBarcodeField();
      }
    });

    //_loadMapImage();
    //#_fetchBeaconData();
    
   // Set up periodic updates with a more resilient approach
    _timer = Timer.periodic(Duration(seconds: updateInterval), (timer) {
      // Only request if not already requesting
      if (!mounted || _isDisposed) {
        timer.cancel();
        return;
      }
      if (!isRequesting) {
        //_fetchBeaconData();
      } else {
        print("Skipping request - previous request still in progress");
      }
    });
    // Start proximity check timer
  _proximityCheckTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
    if (!_isDisposed && mounted) {
      //log.log('Checking advertisement proximity', level: LogLevel.debug);
      _checkAdvertisementProximity();
    }
  });
  _searchController.addListener(_onSearchChanged);
}
  void _tareLoadCell() async {
    try {
      final response = await http.post(Uri.parse('http://localhost:8001/tare'));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'success' || data['status'] == 'partial') {
          log.log('Load cell tared, current weight: ${data['weight']}', level: LogLevel.info);
          setState(() {
            _currentWeight = 0.0;
            if (_totalWeight == 0.0) _expectedWeight = 0.0;
          });
        } else {
          log.log('Tare failed: ${data['error']}', level: LogLevel.error);
        }
      } else {
        log.log('HTTP error taring load cell: ${response.statusCode}', level: LogLevel.error);
      }
    } catch (e) {
      log.log('Error taring load cell: $e', level: LogLevel.error);
    }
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
        log.log('Found PLU weight match: ${product['name']}, Weight: $productWeight', level: LogLevel.debug);
      }
    } else {
      for (int i = 1; i <= quantity; i++) {
        double totalWeight = double.parse((productWeight * i).toStringAsFixed(3));
        if ((totalWeight - weight).abs() <= tolerance) {
          matches.add({...product, 'matchType': 'nonPLU', 'quantity': i});
          log.log('Found non-PLU weight match: ${product['name']} x$i, Weight: $totalWeight', level: LogLevel.debug);
        }
      }
    }
  }
  
  // Log all matches for debugging
  if (matches.length > 1) {
    
    log.log('Multiple matches found for weight $weight:', level: LogLevel.debug);
    for (var match in matches) {
      log.log('Match: ${match['name']}, Type: ${match['matchType']}, Weight: ${match['weight']}', level: LogLevel.debug);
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
      log.log('Product: ${product['name']}, weight=$weight, qty=$quantity, contribution=${weight * quantity}', level: LogLevel.debug);
    }

    setState(() {
      _totalWeight = double.parse(calculatedWeight.toStringAsFixed(3));
      // Only sync expected weight with current weight if valid and no discrepancies
      if (_currentWeight != null && _currentWeight! >= 0 && (_currentWeight! - _totalWeight).abs() <= 0.005+0.0000001) {
        _expectedWeight = _currentWeight!;
      } else {
        _expectedWeight = _totalWeight;
      }
      _previousWeight = _currentWeight ?? _totalWeight;
    });

    log.log(
      'Calculated weights: _totalWeight=$_totalWeight, _expectedWeight=$_expectedWeight, _currentWeight=$_currentWeight',
      level: LogLevel.debug,
    );

    if (_totalWeight >= 40.0) {
      _showWeightLimitPopup();
    }
  }
    
    void _showWeightLimitPopup() {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Weight Limit Exceeded'),
          content: const Text('The cart cannot continue as the total weight has reached or exceeded 40 kg. Please remove some items.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  void _showProductInfoPopup(Map<String, dynamic> product) {
    widget.resetInactivityTimer?.call();
    log.log("Showing product popup for: ${product['name']}", level: LogLevel.info);
    if (_isDisposed || !mounted || _isValidating) return;
     // Cancel any existing popup timer
    _popupTimer?.cancel();
    _popupTimer = null;
    setState(() {
      _showProductPopup = true;
      _currentScannedProduct = product;
    });

    _popupAnimationController.reset();
    log.log("Starting popup animation with duration: ${_popupAnimationController.duration!.inMilliseconds}ms", level: LogLevel.debug);
    _popupAnimationController.forward().then((_) {
      log.log("Popup animation completed", level: LogLevel.debug);
    });

  

    // Set a timer to hide the popup after 10 seconds
    _popupTimer?.cancel();
    _popupTimer = Timer(const Duration(seconds: 10), () {
      log.log("Timer complete - hiding popup", level: LogLevel.debug);
      if (mounted && !_isDisposed) {
        _hideProductPopup(); // Hide the popup
        _barcodeFocusNode.requestFocus();
        if (!_isIncorrectProductDialogShowing) {
          _stopWeightValidation();
          //_startWeightPolling();
        }
      }
    });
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
  void _startWeightValidation(Map<String, dynamic> product) {
    if (_isDisposed || !mounted || _isValidating || _isProductAddCooldown) {
      log.log(
        'Validation skipped: disposed=$_isDisposed, mounted=$mounted, validating=$_isValidating, cooldown=$_isProductAddCooldown',
        level: LogLevel.warning,
      );
      if (_isProductAddCooldown) {
        _showCooldownMessage();
      }
      return;
    }

    setState(() {
      _isValidating = true;
      _isWeightPollingPaused = true;
    });

    // Record the initial weight
    double initialWeight = _currentWeight ?? 0.0;
    
    // Create measurement history lists for stabilization detection
    List<double> measurementHistory = [];
    final int stabilityHistorySize = 5;
    final double stabilityThreshold = 0.002;
    bool isStable = false;
    bool productAdded = false;

    _weightValidationTimer?.cancel();
    _weightValidationTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      if (productAdded || _isDisposed || !mounted) {
        _stopWeightValidation();
        return;
      }

      try {
        final response = await http.get(Uri.parse('http://localhost:8001/weight'));
        if (_isDisposed || !mounted) {
          _stopWeightValidation();
          return;
        }
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data.containsKey('weight')) {
            final rawMeasuredWeight = double.tryParse(data['weight']?.toString() ?? '0.0') ?? 0.0;
            
            measurementHistory.add(rawMeasuredWeight);
            if (measurementHistory.length > stabilityHistorySize) {
              measurementHistory.removeAt(0);
            }
            
            if (measurementHistory.length >= stabilityHistorySize) {
              double maxDiff = 0.0;
              for (int i = 1; i < measurementHistory.length; i++) {
                double diff = (measurementHistory[i] - measurementHistory[i-1]).abs();
                maxDiff = max(maxDiff, diff);
              }
              
              isStable = maxDiff < stabilityThreshold;
              
              log.log(
                'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA Weight validation - Raw: $rawMeasuredWeight, Smoothed: ${measurementHistory.reduce((a, b) => a + b) / measurementHistory.length}, Stable: $isStable, MaxDiff: $maxDiff',
                level: LogLevel.debug,
              );
              
              if (isStable) {
                double measuredWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
                measuredWeight = double.parse(measuredWeight.toStringAsFixed(3));
                
                setState(() {
                  _currentWeight = measuredWeight;
                  
                });
                
                const double tolerance = 0.005;
                final expectedWeightIncrease = product['weight']?.toDouble() ?? 0.0;
                final actualWeightIncrease = double.parse((measuredWeight - initialWeight).toStringAsFixed(3));
               
                if ((actualWeightIncrease - expectedWeightIncrease).abs() <= 
                    tolerance+0.0000001+diffrenceWeightTolerance
                    && !productAdded && expectedWeightIncrease > 0.0) {
                  productAdded = true;
                  
                  // Set cooldown
                  setState(() {
                    _isProductAddCooldown = true;
                    _lastProductAddTime = DateTime.now();
                  });
                  
                  Timer(Duration(milliseconds: _productAddCooldownMs), () {
                    if (mounted) {
                      setState(() {
                        _isProductAddCooldown = false;
                      });
                    }
                  });
                  
                  _popupAnimationController.reverse().then((_) {
                    if (mounted && !_isDisposed) {
                      setState(() {
                        _showProductPopup = false;
                        _currentScannedProduct = null;
                        _isIncorrectProductDialogShowing = false;
                      });
                      if (_incorrectOverlay != null) {
                        _incorrectOverlay?.remove();
                        _incorrectOverlay = null;
                        log.log('Closed incorrect product dialog', level: LogLevel.info);
                      }
                    }
                  });
                  
                  _addProduct(product);
                  _currentProduct = product;
                  
                  _stopWeightValidation();
                } else if (actualWeightIncrease > 0.005 &&
                    (actualWeightIncrease - expectedWeightIncrease).abs() >= tolerance+0.0000001+diffrenceWeightTolerance) {
                   
                  if (!_isIncorrectProductDialogShowing) {
                    setState(() {
                      _isIncorrectProductDialogShowing = true;
                    });
                     
                    _incorrectOverlay?.remove();
                    _incorrectOverlay = OverlayEntry(
                      builder: (context) => _IncorrectProductPanel(
                        product:product,
                        imageData: _currentFrame1,
                        onClose: () {
                          if (_isDisposed || !mounted) return;
                          setState(() => _isIncorrectProductDialogShowing = false);
                          _incorrectOverlay?.remove();
                          _incorrectOverlay = null;
                          log.log('Incorrect product panel closed manually', level: LogLevel.info);
                        },
                      ),
                    );
                    Overlay.of(context).insert(_incorrectOverlay!);
                   
                    log.log('Showed incorrect product panel', level: LogLevel.info);
                  }
                }
                
                if (_isIncorrectProductDialogShowing &&
                    ((measuredWeight - _totalWeight).abs() <= 0.005+0.0000001+diffrenceWeightTolerance 
                    //|| (measuredWeight < _totalWeight + 0.005+0.0000001)
                    )) 
                {
                  
                  setState(() {
                    _isIncorrectProductDialogShowing = false;
                    _showProductPopup = false;
                    _currentScannedProduct = null;
                  });
                  if (_incorrectOverlay != null) {
                    _incorrectOverlay?.remove();
                    _incorrectOverlay = null;
                    log.log('Closed incorrect product dialog after removal', level: LogLevel.info);
                  }
                  _stopWeightValidation();
                }
              }
            }
          } else {
            log.log('Server error: ${data['error']}', level: LogLevel.error);
          }
        } else {
          log.log('HTTP error: ${response.statusCode}', level: LogLevel.error);
        }
      } catch (e) {
        log.log('Exception in weight validation: $e', level: LogLevel.error);
      }
    });
  }
  DateTime? _lastStableUpdateTime;
  void _startWeightPolling() {
    if (_isDisposed || !mounted) return;
    if (_weightPollingTimer != null) {
    print('Warning: Attempting to start polling while timer exists'); // Debug log
    _weightPollingTimer?.cancel();
    _weightPollingTimer = null;
  }

    // Create measurement history lists for stabilization detection
    List<double> measurementHistory = [];
    final int stabilityHistorySize = 5; // Number of readings to determine stability
    final double stabilityThreshold = 0.002; // Maximum variation for "stable" weight
    bool isStable = false;
    double? lastStableWeight;
    
    _weightPollingTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      if (_isDisposed || !mounted || _isWeightPollingPaused) {
        timer.cancel();
        return;
      }
      if (_isDisposed || !mounted || _isWeightPollingPaused) {
        _weightPollingTimer?.cancel();
        return;
      }

      try {
        final response = await http.get(Uri.parse('http://localhost:8001/weight'));
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final rawMeasuredWeight = double.tryParse(data['weight']?.toString() ?? '0.0') ?? 0.0;

          // Add to measurement history
          measurementHistory.add(rawMeasuredWeight);
          if (measurementHistory.length > stabilityHistorySize) {
            measurementHistory.removeAt(0);
          }
          
          // Calculate smoothed weight (simple average of recent readings)
          double smoothedWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
          smoothedWeight = double.parse(smoothedWeight.toStringAsFixed(3));

          // Check if readings are stable (only when we have enough history)
          if (measurementHistory.length >= stabilityHistorySize) {
            double maxDiff = 0.0;
            for (int i = 1; i < measurementHistory.length; i++) {
              double diff = (measurementHistory[i] - measurementHistory[i-1]).abs();
              maxDiff = max(maxDiff, diff);
            }
            
            isStable = maxDiff < stabilityThreshold;
            
            // Log stability information
            // Log stability information
            //log.log(
              //'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB  Weight polling - Raw: $rawMeasuredWeight, Smoothed: $smoothedWeight, Stable: $isStable, MaxDiff: $maxDiff, diffrenceWeightTolerance: $diffrenceWeightTolerance',
            //  level: LogLevel.debug,
            //);
            log.log(
              'BBBBBBBB diffrenceWeightTolerance: $diffrenceWeightTolerance',
              level: LogLevel.debug,
            );
          }
          
          // Only update the weight and check conditions if:
          // 1. Weight is stable now, OR
          // 2. We haven't had a stable reading in a while (>= 3 seconds)
          bool forceUpdate = lastStableWeight == null || 
                            DateTime.now().difference(_lastStableUpdateTime ?? DateTime.now()).inSeconds >= 3;
          
          if (isStable && forceUpdate) {
            if (isStable) {
              lastStableWeight = smoothedWeight;
              _lastStableUpdateTime = DateTime.now();
            }
            
            if (_isDisposed || !mounted) return;

            setState(() {
              _currentWeight = smoothedWeight;
            });

            log.log(
              'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC  _currentWeight: $_currentWeight, _totalWeight: $_totalWeight, _expectedWeight: $_expectedWeight, _weightBeforeRemoval: $_weightBeforeRemoval',
              level: LogLevel.debug,
            );

            // Check if unscanned product has been removed
            if (_isUnscannedProductDialogShowing && ((_currentWeight ?? 0.0) - _expectedWeight).abs() <= 0.002+diffrenceWeightTolerance) {
              if (_isDisposed || !mounted) return;
              setState(() {
                _isUnscannedProductDialogShowing = false;
                _expectedWeight = _totalWeight;
              });
              if (_unscannedOverlay!=null) {
              _unscannedOverlay?.remove();
              _unscannedOverlay = null;

                log.log('Closed unscanned product dialog', level: LogLevel.info);
              }
            }

            // Detect unscanned products
            if (!_isUnscannedProductDialogShowing &&
                !_isIncorrectProductDialogShowing &&
                !_isProductRemovalDialogShowing &&
                !_isRemovalDialogShowing &&
                !_showProductPopup &&
                (_currentWeight  ?? 0.0) > _totalWeight + 0.003+diffrenceWeightTolerance) {
              log.log(
                'Unscanned product detected: measured weight ($_currentWeight) > total weight ($_totalWeight)',
                level: LogLevel.warning,
              );
              _expectedWeight = _totalWeight;
              final double _currentPw=_currentProduct?['weight']?.toDouble() ?? 0.0;
              
                setState(() {
                _isUnscannedProductDialogShowing = true;
                _expectedWeight = _totalWeight; // Set expected weight to current total
              });  

                  // Remove any existing overlay
                _unscannedOverlay?.remove();
                _unscannedOverlay = null;
                // Show the unscanned product panel
                _unscannedOverlay = OverlayEntry(
                  builder: (context) => _UnscannedProductPanel(
                    imageData: _currentFrame1,
                    onClose: () {
                      if (_isDisposed || !mounted) return;
                      setState(() {
                        _isUnscannedProductDialogShowing = false;
                      });
                      _unscannedOverlay?.remove();
                      _unscannedOverlay = null;
                      log.log('Unscanned product panel closed manually', level: LogLevel.info);
                    },
                  ),
                );
                Overlay.of(context).insert(_unscannedOverlay!);
                
            }

            // Check if incorrect product has been removed
            if (_isIncorrectProductDialogShowing && ((_currentWeight  ?? 0.0) - _totalWeight).abs() <= 0.002+diffrenceWeightTolerance) {
              if (_isDisposed || !mounted) return;
              setState(() {
                _isIncorrectProductDialogShowing = false;
                _showProductPopup = false;
                _currentScannedProduct = null;
              });
              if (_incorrectOverlay!=null) {
                _incorrectOverlay?.remove();
                _incorrectOverlay = null;
                log.log('Closed incorrect product dialog', level: LogLevel.info);
              }
            }
           
            // Detect product removal with debounce
            if (!_isUnscannedProductDialogShowing &&
                !_isIncorrectProductDialogShowing &&
                !_isProductRemovalDialogShowing &&
                !_isRemovalDialogShowing &&
                !_showProductPopup &&
                _totalWeight > 0 &&
                (_currentWeight ?? 0.0) < _totalWeight -0.005 - diffrenceWeightTolerance 
                //3 - diffrenceWeightTolerance 
                )
                 {
              log.log(
                'Significant weight decrease detected: $_currentWeight < $_totalWeight',
                level: LogLevel.warning,
              );

              // Save initial weight before removal
              _weightBeforeRemoval = _totalWeight;

              if (_isDisposed || !mounted) return;

              // Debounce dialog trigger
              _dialogDebounceTimer?.cancel();
              _dialogDebounceTimer = Timer(const Duration(milliseconds: 500), () {
                if (_isDisposed || !mounted) return;
                setState(() {
                  _isProductRemovalDialogShowing = true;
                  _isIncorrectProductInBasket = false;
                  _productsPendingRemoval.clear();
                });
                _showSimplifiedRemovalDialog();
              });
            }

            // Auto-dismiss removal dialog if product was returned
            if (_isProductRemovalDialogShowing && ((_currentWeight ?? 0.0) >= _totalWeight - 0.005-diffrenceWeightTolerance)) {
              log.log(
                'Products returned to basket: measuredWeight=$_currentWeight, _totalWeight=${_totalWeight - 0.002 - diffrenceWeightTolerance}',
                level: LogLevel.info,
              );

              if (_isDisposed || !mounted) return;
              setState(() {
                _isProductRemovalDialogShowing = false;
                _isRemovalDialogShowing = false;
                _productsPendingRemoval.clear();
                _weightBeforeRemoval = _totalWeight;
              });
              if (Navigator.canPop(context)) {
                Navigator.pop(context);
                log.log('Closed product removal dialog', level: LogLevel.info);
              }
            }
          } else {
            // If weight is not stable, log but don't make decisions
            log.log('Weight not stable yet, waiting for stability...', level: LogLevel.debug);
          }
        } else {
          log.log('HTTP error: ${response.statusCode}', level: LogLevel.error);
          setState(() {
            _currentWeight = _totalWeight; // Fallback to last known weight
          });
        }
      } catch (e) {
        log.log('Exception in weight polling: $e', level: LogLevel.error);
        setState(() {
          _currentWeight = _totalWeight; // Fallback to last known weight
        });
      }
    });
  }

  void _showPartialRemovalPopup() {
  if (_isDisposed || !mounted) {
    log.log('Partial removal popup not shown: widget disposed', level: LogLevel.info);
    return;
  }

  log.log('Showing partial removal popup', level: LogLevel.info);

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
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
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: ThemeManager.instance.getColor('dialog.removal.container.boxShadow.color'),
                blurRadius: 10,
                spreadRadius: 2,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Message
              Text(
                AppLocalizations.of(context)?.translate('partial_items_removed') ??
                    'Partial item(s) removed, return it to basket or call manager for help',
                style: TextStyle(
                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.partialDialog.fontSize'),
                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.partialDialog.fontWeight'),
                  color: ThemeManager.instance.getColor('dialog.removal.mainTitle.color'),
                  letterSpacing: 1.2,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              // OK Button
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  if (_isDisposed || !mounted) return;
                  Navigator.pop(dialogContext);
                  log.log('Partial removal popup closed', level: LogLevel.info);
                },
                child: Text(
                  AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                  style: const TextStyle(fontSize: 16, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
  bool _isAllPLU(List<Map<String, dynamic>> combination) {
    return combination.every((product) => product['isPlu'] == true);
  }
  bool _isRemovalDialogShowing = false;
  bool notpartial =false;

  void _showSimplifiedRemovalDialog() {
    if (_isDisposed || !mounted || _isRemovalDialogShowing) {
      log.log('Removal dialog already showing or widget disposed', level: LogLevel.info);
      return;
    }

    setState(() {
      _isRemovalDialogShowing = true;
    });

    log.log('Showing removal dialog', level: LogLevel.info);
    final TextEditingController barcodeController = TextEditingController();
    
    bool _showKeyboard = false;
    CancelableOperation? stabilizationOperation;
    
    _productsPendingRemoval.clear();
    _productsPendingRemovalOriginally.clear();

    double weightDifference = double.parse((_weightBeforeRemoval - (_currentWeight ?? 0.0)).abs().toStringAsFixed(3));
    log.log('Weight difference detected: $weightDifference kg', level: LogLevel.debug);

    // Generate combinations of products (up to 4 products)
    List<List<Map<String, dynamic>>> generateCombinations(List<Map<String, dynamic>> products, double targetWeight) {
      List<List<Map<String, dynamic>>> validCombinations = [];
      Map<String, dynamic>? originalProduct;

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
            
            double combinedWeight = products[i]['effectiveWeight'] + products[j]['effectiveWeight'];
            if (combinedWeight <= targetWeight + 0.01) {
              validCombinations.add(combination);
            }
          }
        }
      }
      
      // Try combinations of 3 products
      for (int i = 0; i < products.length; i++) {
        for (int j = i + 1; j < products.length; j++) {
          for (int k = j + 1; k < products.length; k++) {
            var combination = [products[i], products[j], products[k]];
            if (canCombineProducts(combination)  && areAllProductsPLU(combination)) {
              
              double combinedWeight = products[i]['effectiveWeight'] + 
                                    products[j]['effectiveWeight'] + 
                                    products[k]['effectiveWeight'];
              if (combinedWeight <= targetWeight + 0.01) {
                validCombinations.add([products[i], products[j], products[k]]);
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
              if (canCombineProducts(combination)  && areAllProductsPLU(combination)) {
               
                double combinedWeight = products[i]['effectiveWeight'] + 
                                      products[j]['effectiveWeight'] + 
                                      products[k]['effectiveWeight'] +
                                      products[l]['effectiveWeight'];
                if (combinedWeight <= targetWeight + 0.01) {
                  validCombinations.add([products[i], products[j], products[k], products[l]]);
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
        log.log('Added combination: ${selectedItem['name']}', level: LogLevel.debug);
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
        log.log('Added single product: ${selectedItem['name'] ?? 'Unknown'}', level: LogLevel.debug);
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
      
      log.log('Finding products for weight difference: $targetWeight', level: LogLevel.debug);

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
          if((totalWeight - targetWeight).abs()>0.003) notpartial=true;
          if ((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight)==1) {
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

            if ((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight)==1) {
              _productsPendingRemoval.add({
                ...product,
                'effectiveWeight': totalWeight,
                'removeQuantity': i,
                'maxRemovable': quantity,
              });
              return [];
            }else if((totalWeight - targetWeight).abs() <= 0.003 + 0.000001 && _isWeightUnique(totalWeight)>1)
            {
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
        if (isPLU && (productWeight - targetWeight).abs() <= 0.003) {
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
          if ((totalWeight - targetWeight).abs() <= 0.01 + diffrenceWeightTolerance) {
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

        if (tempCombinations.length == 1 && _isWeightUnique(_totalWeight)>1) {
          Map<String, dynamic> singleCombination = tempCombinations.first;
          List<Map<String, dynamic>> combinationProducts = 
              singleCombination['combinationProducts'] as List<Map<String, dynamic>>;
          
          for (var product in combinationProducts) {
            _productsPendingRemoval.add(product);
          }
          log.log('Automatically added single combination: ${singleCombination['name']}', 
              level: LogLevel.debug);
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
    
    log.log('Found ${_candidates.length} candidates (including combinations)', level: LogLevel.debug);

    barcodeController.clear();

    // Function to refocus the dialog text field
    void refocusDialogTextField() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isDisposed && _isRemovalDialogShowing) {
          _dialogBarcodeFocusNode.requestFocus();
        }
      });
    }
    
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: ThemeManager.instance.getColor('dialog.removal.container.barrierColor').withOpacity(0.5),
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
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_dialogBarcodeFocusNode.canRequestFocus) {
            _dialogBarcodeFocusNode.requestFocus();
          }
        });
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: WillPopScope(
            onWillPop: () async => false,
            child: StatefulBuilder(
              builder: (dialogContext, setDialogState) {
                final dialogWidth = _showKeyboard ? 900.0 : 800.0;
                final double updatedWeightDifference = (_weightBeforeRemoval - (_currentWeight ?? 0.0)).abs();
                // Cancel previous stabilization operation if exists
                List<double> measurementHistory = [];
                final int stabilityHistorySize = 5; // Number of readings to determine stability
                final double stabilityThreshold = 0.002; // Maximum variation for "stable" weight
                bool isStable = false;
                double? lastStableWeight;
                stabilizationOperation?.cancel();
                stabilizationOperation = CancelableOperation.fromFuture(
                  Future.delayed(const Duration(seconds: 1), () async {
                    if (_isDisposed || !mounted || !_isRemovalDialogShowing) {
                      log.log('Widget disposed before weight stabilization check', level: LogLevel.info);
                      return;
                    }

                    try {
                      final newResponse = await http.get(Uri.parse('http://localhost:8001/weight'));
                      if (_isDisposed || !mounted || !_isRemovalDialogShowing) return;
                      if (newResponse.statusCode == 200) {
                        final newData = json.decode(newResponse.body);
                        if (_isDisposed || !mounted || !_isRemovalDialogShowing) return;
                        if (newData.containsKey('weight')) {
                          final stabilizedWeight = double.parse(newData['weight']?.toStringAsFixed(3) ?? '0.0');
                          // Add to measurement history
                          measurementHistory.add(stabilizedWeight);
                          if (measurementHistory.length > stabilityHistorySize) {
                            measurementHistory.removeAt(0);
                          }
                          // Calculate smoothed weight
                          double smoothedWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
                          smoothedWeight = double.parse(smoothedWeight.toStringAsFixed(3));
                          if (measurementHistory.length >= stabilityHistorySize) {
                            double maxDiff = 0.0;
                            for (int i = 1; i < measurementHistory.length; i++) {
                              double diff = (measurementHistory[i] - measurementHistory[i - 1]).abs();
                              maxDiff = max(maxDiff, diff);
                            }
                            
                            isStable = maxDiff < stabilityThreshold;
                          }
                          
                          if (_isDisposed || !mounted || !_isRemovalDialogShowing) {
                            log.log('Widget disposed after stabilization check', level: LogLevel.info);
                            return;
                          }

                          setState(() {
                            _currentWeight = smoothedWeight;
                          });

                          final double updatedWeightDifference = (_weightBeforeRemoval - smoothedWeight).abs();

                          if (updatedWeightDifference > 0.01) {
                            log.log('Weight stabilized, difference: $updatedWeightDifference', level: LogLevel.debug);
                            if (_isRemovalDialogShowing && isStable) {
                              List<Map<String, dynamic>> newCandidates = findProductCombinations(updatedWeightDifference);
                              setDialogState(() {
                                _candidates = newCandidates;
                                log.log('Updated candidates: ${_candidates.length}', level: LogLevel.debug);
                              });
                            }
                          } else {
                            if (_isDisposed || !mounted || !_isRemovalDialogShowing) return;
                            setState(() {
                              _isProductRemovalDialogShowing = false;
                              _isRemovalDialogShowing = false;
                            });
                            stabilizationOperation?.cancel();
                            if (Navigator.canPop(dialogContext)) {
                              log.log('Dismissed removal dialog due to weight return', level: LogLevel.info);
                            }
                          }
                        }
                      }
                    } catch (e) {
                      log.log('Error fetching stabilized weight: $e', level: LogLevel.error);
                    }
                  }),
                );

                return GestureDetector(
                  onTap: refocusDialogTextField,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: dialogWidth,
                      minWidth: 600,
                    ),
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
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: ThemeManager.instance.getColor('dialog.removal.container.boxShadow.color'),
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
                              Icons.remove_shopping_cart,
                              color: ThemeManager.instance.getColor('dialog.removal.mainTitle.icon.color'),
                              size: ThemeManager.instance.getNestedValue('dialog.removal.mainTitle.icon.size', defaultValue: 30.0),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context)?.translate('product_removed') ?? 'Product Removed',
                                style: TextStyle(
                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.mainTitle.fontSize'),
                                  fontWeight: FontWeight.bold,
                                  color: ThemeManager.instance.getColor('dialog.removal.mainTitle.color'),
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                 
                        const SizedBox(height: 20),
                      // MODIFIED: Horizontal Weight Panel with Refresh Button
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                            ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1),
                          ),
                          borderRadius: BorderRadius.circular(
                            ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0),
                          ),
                        ),
                        child: Column(
                          children: [
                            // Weight information row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Expected Weight
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('please_remove_the_whole') ?? 'Please remove the whole item one by one',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.removal_message.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.removal_message.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.sections.removal_message.color'),
                                      ),
                                    ),
                                  
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                                // Current Weight
                        const SizedBox(height: 20),
                        // Two-column layout
                        SizedBox(
                          height: 400,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Left: Pending Removal List
                              Expanded(
                                flex: 2,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                                      ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1)
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0)
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        AppLocalizations.of(context)?.translate('detected_removed_products') ?? 'Detected Removed Products',
                                        style: TextStyle(
                                          fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                          fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                          color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                          letterSpacing: ThemeManager.instance.getLetterSpacing('dialog.removal.sections.header.letterSpacing'),
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: _productsPendingRemoval.isEmpty
                                            ? Center(
                                                child: Text(
                                                  AppLocalizations.of(context)?.translate('no_products_selected') ?? 'No products selected for removal.',
                                                  style: TextStyle(
                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.noItemsText.fontSize'),
                                                    color: ThemeManager.instance.getColor('dialog.removal.sections.noItemsText.color'),
                                                    fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.noItemsText.fontWeight'),
                                                  ),
                                                ),
                                              )
                                            : ListView.builder(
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
                                                  final finalPricePlu = product['finalPricePlu'];
                                                  final isWeightBased = product['isPerEach'];
                                                  final quantityplu = product['quantityplu'];
                                                  final removeQuantity = product['removeQuantity']?.toInt() ?? 1;
                                                  
                                                  return Card(
                                                    margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
                                                    elevation: ThemeManager.instance.getNestedValue('dialog.removal.productCard.elevation', defaultValue: 2.0),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius: BorderRadius.circular(
                                                        ThemeManager.instance.getNestedValue('dialog.removal.productCard.borderRadius', defaultValue: 10.0)
                                                      ),
                                                    ),
                                                    child: Padding(
                                                      padding: const EdgeInsets.all(8.0),
                                                      child: Row(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          // Image
                                                          image != null && image.toString().isNotEmpty
                                                              ? Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    borderRadius: BorderRadius.circular(8),
                                                                    image: DecorationImage(
                                                                      image: FileImage(File(image.toString())),
                                                                      fit: BoxFit.cover,
                                                                    ),
                                                                  ),
                                                                )
                                                              : Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.background'),
                                                                    borderRadius: BorderRadius.circular(8),
                                                                  ),
                                                                  child: Center(
                                                                    child: Text(
                                                                      product['name']?.substring(0, 1) ?? '?',
                                                                      style: TextStyle(
                                                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.placeholder.fontSize'),
                                                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.color'),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                          const SizedBox(width: 12),
                                                          // Product details
                                                          Expanded(
                                                            child: Column(
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              children: [
                                                                Text(
                                                                  product['name'] ?? 'Unknown Product',
                                                                  style: TextStyle(
                                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.name.fontSize'),
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.name.color'),
                                                                    fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.name.fontWeight'),
                                                                  ),
                                                                  maxLines: 2,
                                                                  overflow: TextOverflow.ellipsis,
                                                                ),
                                                                const SizedBox(height: 4),
                                                                if (price != finalPrice)
                                                                  Text(
                                                                    '\$${price.toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      decoration: TextDecoration.lineThrough,
                                                                      fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.strikethrough.fontSize'),
                                                                      color: ThemeManager.instance.getColor('dialog.removal.productCard.price.strikethrough.color'),
                                                                    ),
                                                                  ),
                                                                Row(
                                                                  children: [
                                                                    Text(
                                                                      isPLU
                                                                        ? (!isWeightBased
                                                                            ? (mainglobals.weightUnitCode == 2 
                                                                                ? '\$${finalPricePlu.toStringAsFixed(2)} per lbs'
                                                                                : '\$${finalPricePlu.toStringAsFixed(2)} per kg')
                                                                            : '\$${finalPricePlu.toStringAsFixed(2)} each')
                                                                        : '\$${finalPrice.toStringAsFixed(2)}',
                                                                      style: TextStyle(
                                                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.regular.fontSize'),
                                                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.price.regular.color'),
                                                                      ),
                                                                    ),
                                                                    if (tax == 1)
                                                                      Padding(
                                                                        padding: const EdgeInsets.only(left: 4.0),
                                                                        child: Text(
                                                                          '(A)',
                                                                          style: TextStyle(
                                                                            fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.tax.fontSize'),
                                                                            color: ThemeManager.instance.getColor('dialog.removal.productCard.tax.color'),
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
                                                            children: [
                                                              Text(
                                                                isPLU
                                                                  ? (!isWeightBased
                                                                      ? ''
                                                                      : 'Qty: $quantityplu')
                                                                  : 'Qty: $removeQuantity',
                                                                style: TextStyle(
                                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantity.fontSize'),
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.quantity.color'),
                                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.quantity.fontWeight'),
                                                                ),
                                                              ),
                                                              const SizedBox(height: 4),
                                                              Text(
                                                                 isPLU
                                                                  ? (!isWeightBased
                                                                      ? '\$${(finalPrice).toStringAsFixed(2)}'
                                                                      : '\$${(finalPrice).toStringAsFixed(2)}')
                                                                  : '\$${(removeQuantity * finalPrice).toStringAsFixed(2)}',
                                                                
                                                                style: TextStyle(
                                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.total.fontSize'),
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.total.color'),
                                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.total.fontWeight'),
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
                              const SizedBox(width: 16),
                              // Right: Candidates and Barcode Input
                              Expanded(
                                flex: 3,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                                      ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1)
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0)
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        AppLocalizations.of(context)?.translate('select_products_or_scan') ?? 'Select Products or Scan Barcode',
                                        style: TextStyle(
                                          fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                          fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                          color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                          letterSpacing: ThemeManager.instance.getLetterSpacing('dialog.removal.sections.header.letterSpacing'),
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      // Barcode Input
                                      TextField(
                                        controller: barcodeController,
                                        focusNode: _dialogBarcodeFocusNode,
                                        decoration: InputDecoration(
                                          labelText: AppLocalizations.of(context)?.translate('barcode') ?? 'Scan or Enter Barcode',
                                          hintText: AppLocalizations.of(context)?.translate('enter_barcode') ?? 'Scan or enter barcode',
                                          labelStyle: TextStyle(
                                            color: ThemeManager.instance.getColor('dialog.removal.barcodeInput.label.color'),
                                            fontSize: ThemeManager.instance.getFontSize('dialog.removal.barcodeInput.label.fontSize'),
                                          ),
                                          hintStyle: TextStyle(
                                            color: ThemeManager.instance.getColor('dialog.removal.barcodeInput.hint.color'),
                                            fontSize: ThemeManager.instance.getFontSize('dialog.removal.barcodeInput.hint.fontSize'),
                                          ),
                                          filled: true,
                                          fillColor: ThemeManager.instance.getColor('dialog.removal.barcodeInput.background.color').withOpacity(
                                            ThemeManager.instance.getNestedValue('dialog.removal.barcodeInput.background.opacity', defaultValue: 0.1)
                                          ),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              ThemeManager.instance.getNestedValue('dialog.removal.barcodeInput.borderRadius', defaultValue: 12.0)
                                            ),
                                            borderSide: BorderSide.none,
                                          ),
                                          suffixIcon: IconButton(
                                            icon: Icon(
                                              _showKeyboard ? Icons.keyboard_hide : Icons.keyboard,
                                              color: ThemeManager.instance.getColor('dialog.removal.barcodeInput.icon.color'),
                                              size: ThemeManager.instance.getNestedValue('dialog.removal.barcodeInput.icon.size', defaultValue: 24.0),
                                            ),
                                            onPressed: () {
                                              setDialogState(() {
                                                _showKeyboard = !_showKeyboard;
                                              });
                                              _dialogBarcodeFocusNode.requestFocus();
                                            },
                                          ),
                                        ),
                                        style: TextStyle(
                                          color: ThemeManager.instance.getColor('dialog.removal.barcodeInput.text.color'),
                                          fontSize: ThemeManager.instance.getFontSize('dialog.removal.barcodeInput.text.fontSize'),
                                        ),
                                        keyboardType: TextInputType.text,
                                        onChanged: (value) {
                                          handleBarcodeInput(value, setDialogState);
                                        },
                                        onSubmitted: (barcode) {
                                          log.log('TextField submitted barcode: $barcode', level: LogLevel.debug);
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
                                      if (_showKeyboard) ...[
                                        const SizedBox(height: 8),
                                        CustomNumericKeyboard(
                                          controller: barcodeController,
                                          onKeyPress: (String value) {
                                            handleBarcodeInput(barcodeController.text + value, setDialogState);
                                          },
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      // Candidates List
                                      Expanded(
                                        child: _candidates.isEmpty
                                            ? Center(
                                                child: Text(
                                                  _candidates.isEmpty && _productsPendingRemoval.isEmpty && _productsPendingRemovalOriginally.isEmpty && notpartial
                                                      ? AppLocalizations.of(context)?.translate('please_return_item') ?? 'Please return the removed item to the cart'
                                                      : '',
                                                  style: TextStyle(
                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.noItemsTextRight.fontSize'),
                                                    color: ThemeManager.instance.getColor('dialog.removal.sections.noItemsTextRight.color'),
                                                    fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.noItemsTextRight.fontWeight'),
                                                  ),
                                                ),
                                              )
                                            : ListView.builder(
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
                                                    margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
                                                    color: isCombination 
                                                        ? ThemeManager.instance.getColor('dialog.removal.combinationCard.background')
                                                        : ThemeManager.instance.getColor('dialog.removal.productCard.background'),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius: BorderRadius.circular(
                                                        ThemeManager.instance.getNestedValue('dialog.removal.productCard.borderRadius', defaultValue: 10.0)
                                                      ),
                                                    ),
                                                    elevation: ThemeManager.instance.getNestedValue('dialog.removal.productCard.elevation', defaultValue: 2.0),
                                                    child: ListTile(
                                                      leading: isCombination
                                                          ? Container(
                                                              width: 50,
                                                              height: 50,
                                                              decoration: BoxDecoration(
                                                                color: ThemeManager.instance.getColor('dialog.removal.combinationCard.icon.background'),
                                                                borderRadius: BorderRadius.circular(8),
                                                              ),
                                                              child: Center(
                                                                child: Icon(
                                                                  Icons.group_work,
                                                                  color: ThemeManager.instance.getColor('dialog.removal.combinationCard.icon.color'),
                                                                  size: ThemeManager.instance.getNestedValue('dialog.removal.combinationCard.icon.size', defaultValue: 24.0),
                                                                ),
                                                              ),
                                                            )
                                                          : (image != null && image.toString().isNotEmpty
                                                              ? Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    borderRadius: BorderRadius.circular(8),
                                                                    image: DecorationImage(
                                                                      image: FileImage(File(image.toString())),
                                                                      fit: BoxFit.cover,
                                                                    ),
                                                                  ),
                                                                )
                                                              : Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.background'),
                                                                    borderRadius: BorderRadius.circular(8),
                                                                  ),
                                                                  child: Center(
                                                                    child: Text(
                                                                      candidate['name']?.substring(0, 1) ?? '?',
                                                                      style: TextStyle(
                                                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.placeholder.fontSize'),
                                                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.color'),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                )),
                                                      title: Text(
                                                        candidate['name'] ?? 'Unknown Product',
                                                        style: TextStyle(
                                                          fontWeight: isCombination 
                                                              ? ThemeManager.instance.getFontWeight('dialog.removal.combinationCard.name.fontWeight')
                                                              : ThemeManager.instance.getFontWeight('dialog.removal.productCard.name.fontWeight'),
                                                          color: isCombination
                                                              ? ThemeManager.instance.getColor('dialog.removal.combinationCard.name.color')
                                                              : ThemeManager.instance.getColor('dialog.removal.productCard.name.color'),
                                                          fontSize: ThemeManager.instance.getFontSize(isCombination 
                                                              ? 'dialog.removal.combinationCard.name.fontSize'
                                                              : 'dialog.removal.productCard.name.fontSize'),
                                                        ),
                                                      ),
                                                      subtitle: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          if (isCombination)
                                                            Text(
                                                              AppLocalizations.of(context)?.translate('product_combination') ?? 'Product Combination',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.combinationCard.indicator.fontSize'),
                                                                fontStyle: FontStyle.italic,
                                                                color: ThemeManager.instance.getColor('dialog.removal.combinationCard.indicator.color'),
                                                              ),
                                                            )
                                                          else
                                                            Text(
                                                              isPLU
                                                                  ? (!isWeightBased ? 'Weight-based PLU' : 'Quantity-based PLU')
                                                                  : 'Regular Product',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.pluIndicator.fontSize'),
                                                                color: ThemeManager.instance.getColor('dialog.removal.productCard.pluIndicator.color'),
                                                              ),
                                                            ),
                                                          if (!isCombination) ...[
                                                            if (price != finalPrice)
                                                              Text(
                                                                '\$${price.toStringAsFixed(2)}',
                                                                style: TextStyle(
                                                                  decoration: TextDecoration.lineThrough,
                                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.strikethrough.fontSize'),
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.price.strikethrough.color'),
                                                                ),
                                                              ),
                                                            Row(
                                                              children: [
                                                                Text(
                                                                  isPLU
                                                                    ? (!isWeightBased
                                                                        ? (mainglobals.weightUnitCode == 2 
                                                                            ? '\$${finalPricePlu.toStringAsFixed(2)} per lbs'
                                                                            : '\$${finalPricePlu.toStringAsFixed(2)} per kg')
                                                                        : '\$${finalPricePlu.toStringAsFixed(2)} each')
                                                                    : '\$${finalPrice.toStringAsFixed(2)}',
                                                                  style: TextStyle(
                                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.regular.fontSize'),
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.price.regular.color'),
                                                                  ),
                                                                ),
                                                                if (tax == 1)
                                                                  Padding(
                                                                    padding: const EdgeInsets.only(left: 4.0),
                                                                    child: Text(
                                                                      '(A)',
                                                                      style: TextStyle(
                                                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.tax.fontSize'),
                                                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.tax.color'),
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
                                                            Text(
                                                              isPLU
                                                                  ? (!isWeightBased ? '' : 'Qty: $quantityplu')
                                                                  : 'Qty: $removeQuantity',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantity.fontSize'),
                                                                fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.quantity.fontWeight'),
                                                                color: ThemeManager.instance.getColor('dialog.removal.productCard.quantity.color'),
                                                              ),
                                                            ),
                                                          const SizedBox(width: 10),
                                                          if (!isCombination || (isCombination && 
                                                              (candidate['combinationProducts'] as List<Map<String, dynamic>>)
                                                              .every((product) => product['isPlu'] == true)))
                                                            IconButton(
                                                              icon: Icon(
                                                                Icons.shopping_cart,
                                                                color: ThemeManager.instance.getColor('dialog.removal.buttons.add.color'),
                                                                size: ThemeManager.instance.getNestedValue('dialog.removal.buttons.add.size', defaultValue: 24.0),
                                                              ),
                                                              onPressed: () {
                                                                processCombinationSelection(candidate, setDialogState);
                                                              },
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
                        const SizedBox(height: 20),
                        // Actions
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _isProductRemovalDialogShowing = false;
                                  _productsPendingRemoval.clear();
                                  _isWeightPollingPaused = false;
                                  _candidates.clear(); // Clear candidates on cancel
                                });
                                stabilizationOperation?.cancel();
                                Navigator.pop(dialogContext);
                                _barcodeFocusNode.requestFocus();
                              },
                              child: Text(
                                AppLocalizations.of(context)?.translate('cancel') ?? 'Cancel',
                                style: TextStyle(
                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.buttons.cancel.fontSize'),
                                  color: ThemeManager.instance.getColor('dialog.removal.buttons.cancel.color'),
                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.buttons.cancel.fontWeight'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            ElevatedButton(
                              onPressed: _productsPendingRemoval.isNotEmpty
                                  ? () {
                                      setState(() {
                                        _isWeightPollingPaused = true;
                                      });
                                      stabilizationOperation?.cancel();
                                      _removeScannedProducts();
                                      _productsPendingRemovalLast = _productsPendingRemoval.map((map) => Map<String, dynamic>.from(map)).toList();

                                      setState(() {
                                        _isRemovalDialogShowing = false;
                                        _isProductRemovalDialogShowing = false;
                                        _candidates.clear(); // Clear candidates on remove
                                      });
                                      if (Navigator.canPop(dialogContext)) {
                                        Navigator.pop(dialogContext);
                                      }
                                      setState(() {
                                        _isWeightPollingPaused = false;
                                      });
                                      _focusBarcodeField();
                                    }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.background'),
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    ThemeManager.instance.getNestedValue('dialog.removal.buttons.remove.borderRadius', defaultValue: 8.0)
                                  ),
                                ),
                                elevation: 5,
                                shadowColor: ThemeManager.instance.getColor('dialog.removal.buttons.remove.shadowColor').withOpacity(0.3),
                              ),
                              child: Text(
                                AppLocalizations.of(context)?.translate('remove') ?? 'Remove',
                                style: TextStyle(
                                  color: ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.textColor'),
                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.buttons.remove.enabled.fontSize'),
                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.buttons.remove.enabled.fontWeight'),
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
    ).whenComplete(() {
      stabilizationOperation?.cancel();
      barcodeController.dispose();
      _dialogBarcodeFocusNode.dispose();
      setState(() {
        _isWeightPollingPaused = false;
        _isProductRemovalDialogShowing = false;
        _isRemovalDialogShowing = false;
        _productsPendingRemoval.clear();
        _candidates.clear();
        notpartial=false;
      });
      _focusBarcodeField();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isDisposed && _dialogBarcodeFocusNode.canRequestFocus) {
        _dialogBarcodeFocusNode.requestFocus();
      }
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
   
    log.log('Processing barcode: $barcode', level: LogLevel.debug);
    if (_isDisposed || !mounted || barcode.isEmpty) {
      log.log('Invalid state: disposed=$_isDisposed, mounted=$mounted, barcode=$barcode', level: LogLevel.warning);
      return;
    }

    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
    bool isManagerBarcode = cleanedBarcode.startsWith('999');
    if (isManagerBarcode) {
    log.log('Manager barcode detected: $cleanedBarcode', level: LogLevel.info);
    _showManagerOverrideDialog();
    return;
  }
    if (cleanedBarcode.isEmpty) {
      log.log('Empty cleaned barcode', level: LogLevel.warning);
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Invalid Barcode'),
          content: const Text('The scanned barcode contains no valid numeric data.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_isDisposed && dialogFocusNode != null) {
                    dialogFocusNode.requestFocus();
                  }
                });
              },
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    try {
      log.log('Querying database for barcode: $cleanedBarcode', level: LogLevel.debug);
      final product = await dbHelper.getProductByBarcode(cleanedBarcode);

      if (_isDisposed || !mounted) {
        log.log('Aborted: disposed or unmounted', level: LogLevel.warning);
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
            }
            _productsPendingRemoval = List.from(_productsPendingRemoval);
          });

          try {
            final response = await http.get(Uri.parse('http://localhost:8001/weight'));
            if (_isDisposed || !mounted) return;
            if (response.statusCode == 200) {
              final data = json.decode(response.body);
              final stabilizedWeight = double.parse(data['weight']?.toStringAsFixed(3) ?? '0.0');
              setState(() {
                _currentWeight = stabilizedWeight;
              });

              final newWeightDifference = (_weightBeforeRemoval - stabilizedWeight).abs();
              log.log('Updated weight difference: $newWeightDifference', level: LogLevel.debug);

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_isDisposed && dialogFocusNode != null) {
                  dialogFocusNode.requestFocus();
                }
              });
            }
          } catch (e) {
            log.log('Error fetching weight: $e', level: LogLevel.error);
          }
        } else {
          log.log('Barcode $cleanedBarcode not in cart', level: LogLevel.warning);
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Product Not Found'),
              content: Text('Barcode "$cleanedBarcode" not found in the cart.'),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_isDisposed && dialogFocusNode != null) {
                        dialogFocusNode.requestFocus();
                      }
                    });
                  },
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      } else {
        log.log('Barcode $cleanedBarcode not in database', level: LogLevel.warning);
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Product Not Found'),
            content: Text('Barcode "$cleanedBarcode" not in database.'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_isDisposed && dialogFocusNode != null) {
                      dialogFocusNode.requestFocus();
                    }
                  });
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!_isDisposed && mounted) {
        log.log('Error processing barcode $cleanedBarcode: $e', level: LogLevel.error);
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Error'),
            content: Text('Failed to process barcode: ${e.toString()}'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_isDisposed && dialogFocusNode != null) {
                      dialogFocusNode.requestFocus();
                    }
                  });
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }

  bool _isProcessingRemoval = false;

  // Remove the scanned products
  void _removeScannedProducts() async {
   
    if (_productsPendingRemoval.isEmpty || _isProcessingRemoval) {
      log.log('No products to remove or removal in progress', level: LogLevel.warning);
      return;
    }
    
    setState(() {
      _isProcessingRemoval = true;
      _isWeightPollingPaused = true;
    });
    
    try {
      // Log initial state
      log.log('Before removal: products count=${_products.length}, totalWeight=$_totalWeight', level: LogLevel.debug);
      
      // Track removal status for debugging
      bool anyProductRemoved = false;
      bool anyProductUpdated = false;
      List<Map<String, dynamic>> removedProducts = [];
      List<Map<String, dynamic>> updatedProducts = [];
      
      // Process each product for removal
      for (final productToRemove in List.from(_productsPendingRemoval)) {
        final barcode = productToRemove['barcode'];
        final id = productToRemove['id'];
        final removeQuantity = productToRemove['removeQuantity']?.toInt() ?? 1;
        if (barcode == null || id == null) {
          log.log('Invalid product data: barcode=$barcode, id=$id', level: LogLevel.error);
          continue;
        }
        log.log('Processing removal: barcode=$barcode, id=$id, removeQty=$removeQuantity', level: LogLevel.debug);
        
        // Find the product index - using manual loop to avoid exceptions
        int productIndex = -1;
        for (int i = 0; i < _products.length; i++) {
          if (_products[i]['barcode'] == barcode && _products[i]['id'] == id) {
            productIndex = i;
            break;
          }
        }
        
        if (productIndex != -1) {
          final currentQuantity = _products[productIndex]['quantity']?.toInt() ?? 1;
          final newQuantity = currentQuantity - removeQuantity;
          
          log.log('Found product at index $productIndex: currentQty=$currentQuantity, newQty=$newQuantity', level: LogLevel.debug);
          
          if (newQuantity <= 0) {
            // Store product info before removal for debugging
            final removedProduct = Map<String, dynamic>.from(_products[productIndex]);
            removedProducts.add(removedProduct);
            
            // Remove the product
            _products.removeAt(productIndex);

            await dbHelper.removeFromInvoice(_currentInvoiceCode, id);
            //double weightBefore = _totalWeight;
              _calculateTotalWeight();
              _calculateTotal();
            //double weightAfter = _totalWeight;
            anyProductRemoved = true;
            log.log('Product completely removed: $removedProduct', level: LogLevel.debug);
          } else {
            // Update quantity
            final originalProduct = Map<String, dynamic>.from(_products[productIndex]);
            
            _products[productIndex]['quantity'] = newQuantity;
            _products[productIndex]['total'] = newQuantity * (_products[productIndex]['finalPrice']?.toDouble() ?? 0.0);
            
            updatedProducts.add({
              'index': productIndex,
              'before': originalProduct,
              'after': Map<String, dynamic>.from(_products[productIndex])
            });
            
            await dbHelper.updateInvoiceItemQuantity(_currentInvoiceCode, id, newQuantity);
            _calculateTotalWeight();
              _calculateTotal();
            anyProductUpdated = true;
            log.log('Product quantity updated to $newQuantity', level: LogLevel.debug);
          }
        } else {
          log.log('Product not found for removal: barcode=$barcode, id=$id', level: LogLevel.warning);
        }
      }
      // Fetch latest weight to verify
      try {
        final response = await http.get(Uri.parse('http://localhost:8001/weight'));
        if (_isDisposed || !mounted) return;
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final stabilizedWeight = double.parse(data['weight']?.toStringAsFixed(3) ?? '0.0');
          setState(() {
            _currentWeight = stabilizedWeight;
          });

          final weightDifference = (_totalWeight - stabilizedWeight).abs();
          log.log('Final weight difference after removal: $weightDifference', level: LogLevel.debug);

          // Clear pending removal and close dialog if weight matches or no products were removed
          if (weightDifference <= 0.01 || (!anyProductRemoved && !anyProductUpdated)) {
            setState(() {
              _productsPendingRemoval.clear();
              _isProductRemovalDialogShowing = false;
              _isRemovalDialogShowing = false;
              _expectedWeight = _totalWeight;
              _weightBeforeRemoval = _totalWeight;
              _previousWeight = _totalWeight;
            });
          } else {
            log.log('Weight mismatch after removal, keeping dialog open', level: LogLevel.warning);
            // Keep dialog open, but allow user to retry
          }
        } else {
          log.log('Failed to fetch weight: status=${response.statusCode}', level: LogLevel.error);
        }
      } catch (e) {
        log.log('Error fetching final weight: $e', level: LogLevel.error);
        // Keep dialog open to allow retry
      }
      // Log the changes that were made
      log.log('Products removed: $removedProducts', level: LogLevel.debug);
      log.log('Any product removed: $anyProductRemoved, Any product updated: $anyProductUpdated', level: LogLevel.debug);
      log.log('Current products after removal: ${_products.map((p) => "${p['barcode']}-${p['id']}: qty=${p['quantity']}").toList()}', level: LogLevel.debug);
      log.log('About to call _calculateTotalWeight()', level: LogLevel.debug);
      log.log('After removal: products count=${_products.length}, totalWeight=$_totalWeight', level: LogLevel.debug);
    } catch (e) {
      log.log('Error in _removeScannedProducts: $e', level: LogLevel.error);
    } finally {
      setState(() {
        _isProcessingRemoval = false;
        _isWeightPollingPaused = false;
      });
    }
  }


  void _stopWeightValidation() {
    _weightValidationTimer?.cancel();
    _weightValidationTimer = null;
    setState(() {
      _isValidating = false;
      _isWeightPollingPaused = false;
    });
    _startWeightPolling();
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
    
    // Show toast or message to the user
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Please wait ${(remainingMs / 1000).toStringAsFixed(1)} seconds before scanning again'),
        duration: Duration(milliseconds: min(remainingMs, 2000)),
        
      ),
      
    );
    
    _barcodeFocusNode.requestFocus();
  }
  void _stopWeightPolling() {
    _weightPollingTimer?.cancel();
    _weightPollingTimer = null;
    //_startWeightPolling();
  }

  void _hideProductPopup() {
    if (_isDisposed || !mounted) return;

    _popupAnimationController.reverse().then((_) {
      if (mounted && !_isDisposed) {
        setState(() {
          _showProductPopup = false;
          _currentScannedProduct = null;
        });
        log.log("Popup hidden", level: LogLevel.info);
      }
    });
  }
  void _removeProduct(int productId) {
    if (_isDisposed || !mounted) return;

    // Pause weight polling during removal
    setState(() => _isWeightPollingPaused = true);

    try {
      setState(() {
        _products.removeWhere((p) => p['id'] == productId);
        final removedProduct = _products.firstWhere((p) => p['id'] == productId);
        _totalWeight -= removedProduct['weight'];
        _calculateTotal();
      });

      // Perform any additional removal logic here
    } finally {
      // Resume weight polling after removing the product
      setState(() => _isWeightPollingPaused = false);
    }
  }
  void _addProduct(Map<String, dynamic> product,[Map<String, dynamic>? productOrigin]) async {
    if (_isDisposed || !mounted) return;

    // Pause weight polling during validation
    setState(() => _isWeightPollingPaused = true);

    log.log('Starting _addProduct for product: ${product['name']}', level: LogLevel.debug);

    try {
      final id = product['id'];
      setState(() {
    
      final price = product['price'] ?? 0.0;
      final finalPrice = product['finalPrice'] ?? price;
      final tax = product['tax'] ?? 0;
      final isPlu = product['isPlu'] ?? false;
      final isPerEach = product['isPerEach']  ?? false;
      double weight = product['weight'] ;
      double totalPricePlu = 0.0;
      double totalPrice =product['total'] ?? 0.0;
      if(globals.customerInfo==null)
      {
        totalPricePlu= totalPrice;
      }else
      {
         totalPricePlu=totalPrice;
      }
     
      double quantityplu= product['quantityplu'] ?? 0.00;
      
      
        bool found = false;
        
        if(isPlu)
        {
          for (var i = 0; i < _products.length; i++) {
            if (_products[i]['id'] == id) {
              if(isPerEach)
              {
                _products[i]['quantityplu'] += product['quantityplu'];
                _products[i]['total'] += totalPricePlu;
                _products[i]['weight'] += weight;
                quantityplu = _products[i]['quantityplu'];
                weight =_products[i]['weight'];
                totalPricePlu = _products[i]['total'];
                found = true;
                break;
                
              }else
              {
                _products[i]['weight'] += weight;
                weight= _products[i]['weight'];
                _products[i]['total'] += totalPricePlu;
                totalPricePlu=_products[i]['total'];
                found = true;
                break;
              }
              
            }
          }
          }
          else {
            for (var i = 0; i < _products.length; i++) {
              if (_products[i]['id'] == id) {
                _products[i]['quantity'] += 1;
                _products[i]['total'] = _products[i]['quantity'] * (_products[i]['finalPrice'] ?? 0.0);
                found = true;
                break;
              }
          }
        }
      
        
        if (!found) {
          // Calculate the total based on conditions
          double total;
          if (isPlu) {
            // When isPlu=true (regardless of isPerEach)
            total = totalPricePlu;
          } else {
            // When isPlu=false and isPerEach=false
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
            'weight': weight,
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
          });
        }

        _calculateTotalWeight();
        _expectedWeight = _totalWeight; // Update expected weight when adding products
        if (!isPlu)
          diffrenceWeightTolerance =(_expectedWeight-_currentWeight!);
        _calculateTotal();
        _stopWeightPolling();
        _startWeightPolling();
      });

      try {
        await dbHelper.addToInvoice(_currentInvoiceCode, id);
        log.log('Added product $id to invoice $_currentInvoiceCode', level: LogLevel.info);
      } catch (e) {
        log.log('Error adding to invoice: $e', level: LogLevel.error);
      }
    } finally {
      // Resume weight polling after adding the product
      couponPriceOrigin=0.0;
      setState(() => _isWeightPollingPaused = false);
      log.log('Completed _addProduct for product: ${product['name']}', level: LogLevel.debug);
    }
  }

void _showManagerOverrideDialog() {
  if (_isDisposed || !mounted) {
    log.log('Manager override dialog not shown: widget disposed', level: LogLevel.info);
    return;
  }
  // Stop polling weight
  _stopWeightPolling();
  if (_isUnscannedProductDialogShowing) {
      _isUnscannedProductDialogShowing = false;
      if (_unscannedOverlay != null) {
        _unscannedOverlay?.remove();
        _unscannedOverlay = null;
        log.log('Cleared unscanned product dialog via manager override', level: LogLevel.info);
      }
    }
     if (_isIncorrectProductDialogShowing) {
      _isIncorrectProductDialogShowing = false;
      if (_incorrectOverlay != null) {
        _incorrectOverlay?.remove();
        _incorrectOverlay = null;
        log.log('Cleared unscanned product dialog via manager override', level: LogLevel.info);
      }
    }

  setState(() {
    _isRemovalDialogShowing = true; // Prevent multiple dialogs
  });

  log.log('Showing manager override dialog', level: LogLevel.info);
  
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: ThemeManager.instance.getColor('dialog.removal.container.barrierColor').withOpacity(0.5),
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
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: WillPopScope(
          onWillPop: () async => false,
          child: StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              final dialogWidth = _showKeyboard ? 900.0 : 800.0;
               // Calculate weights for the top panel
              final expectedWeight = _expectedWeight;
              final currentWeight = _currentWeight ?? 0.0 - diffrenceWeightTolerance;
              double weightDifference = currentWeight - expectedWeight - diffrenceWeightTolerance ;
              if (weightDifference.abs() <= 0.002) {
                  weightDifference = 0.0;
                }
               Color getWeightDifferenceColor() {
                  if (weightDifference == 0.00 || weightDifference == -0.00) { // Consider very small differences as zero (accounting for floating point precision)
                    return ThemeManager.instance.getColor('dialog.removal.productCard.weightDifferenceManager.success.color'); // Green for matching weights
                  } else {
                    return ThemeManager.instance.getColor('dialog.removal.productCard.weightDifferenceManager.error.color'); // Red for any difference
                  }
                }
              Future<void> refreshWeights() async {
                try {
                  log.log('Refreshing weights...', level: LogLevel.debug);
                  final response = await http.get(Uri.parse('http://localhost:8001/weight'));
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
                         
                          log.log(
                            'Weights refreshed - Expected: ${newExpectedWeight.toStringAsFixed(2)} kg, Current: ${newCurrentWeight.toStringAsFixed(2)} kg, Difference: ${(newCurrentWeight - newExpectedWeight).toStringAsFixed(2)} kg',
                            level: LogLevel.info
                          );
                        
                      }
                    }
                  } else {
                    log.log('Failed to fetch weight: ${response.statusCode}', level: LogLevel.error);
                  }
                } catch (e) {
                  log.log('Error refreshing weights: $e', level: LogLevel.error);
                }
              }
              return GestureDetector(
                onTap: () {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_isDisposed) {
                      _barcodeFocusNode.requestFocus();
                    }
                  });
                },
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: dialogWidth,
                    minWidth: 600,
                  ),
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
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: ThemeManager.instance.getColor('dialog.removal.container.boxShadow.color'),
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
                            Icons.admin_panel_settings,
                            color: ThemeManager.instance.getColor('dialog.removal.mainTitle.icon.color'),
                            size: ThemeManager.instance.getNestedValue('dialog.removal.mainTitle.icon.size', defaultValue: 30.0),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)?.translate('manager_override') ?? 'Manager Override',
                              style: TextStyle(
                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.mainTitle.fontSize'),
                                fontWeight: FontWeight.bold,
                                color: ThemeManager.instance.getColor('dialog.removal.mainTitle.color'),
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          
                        ],
                      ),
                      
                      const SizedBox(height: 20),
                      // MODIFIED: Horizontal Weight Panel with Refresh Button
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                            ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1),
                          ),
                          borderRadius: BorderRadius.circular(
                            ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0),
                          ),
                        ),
                        child: Column(
                          children: [
                            // Weight information row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Expected Weight
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('expected_weight') ?? 'Expected Weight',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                      ),
                                    ),
                                    Text(
                                      '${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse(expectedWeight.toStringAsFixed(3))) : expectedWeight.toStringAsFixed(3) + 'kg'}',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantityManager.fontSize'),
                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.quantityManager.color'),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                // Current Weight
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('current_weight') ?? 'Current Weight',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                      ),
                                    ),
                                    Text(
                                      '${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse(currentWeight.toStringAsFixed(3))) : currentWeight.toStringAsFixed(3) + 'kg'}',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantityManager.fontSize'),
                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.quantityManager.color'),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                // Weight Difference
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('weight_difference') ?? 'Weight Difference',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.weightDifferenceManagerTitle.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.weightDifferenceManagerTitle.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.productCard.weightDifferenceManagerTitle.color'),
                                      ),
                                    ),
                                    Text(
                                      '${mainglobals.weightUnitCode ==2 ? WeightConverter.formatWeight(double.parse(weightDifference.toStringAsFixed(3))) : weightDifference.toStringAsFixed(3) + 'kg'}',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.weightDifferenceManager.fontSize'),
                                        color: getWeightDifferenceColor(),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                           
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      // Two-column layout
                      SizedBox(
                        height: 400,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Left: Current Cart Products
                            Expanded(
                              flex: 3,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                                    ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1),
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${AppLocalizations.of(context)?.translate('cart_products') ?? 'Cart Items'} (${_products.length})',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                        letterSpacing: ThemeManager.instance.getLetterSpacing('dialog.removal.sections.header.letterSpacing'),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: _products.isEmpty
                                          ? Center(
                                              child: Text(
                                                AppLocalizations.of(context)?.translate('no_products_in_cart') ?? 'No products in cart.',
                                                style: TextStyle(
                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.noItemsText.fontSize'),
                                                  color: ThemeManager.instance.getColor('dialog.removal.sections.noItemsText.color'),
                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.noItemsText.fontWeight'),
                                                ),
                                              ),
                                            )
                                          : ListView.builder(
                                              shrinkWrap: true,
                                              itemCount: _products.length,
                                              itemBuilder: (context, index) {
                                                final product = _products[index];
                                                final price = product['price']?.toDouble() ?? 0.0;
                                                final finalPrice = product['finalPrice']?.toDouble() ?? price;
                                                final tax = product['tax'] ?? 0;
                                                final isPLU = product['isPlu'] ?? false;
                                                final image = product['image'];
                                                final isWeightBased = product['isPerEach'] ?? false;
                                                final quantityplu = product['quantityplu'] ?? 1;
                                                int quantity = (isPLU && isWeightBased)
                                                    ? (product['quantityplu']?.toInt() ?? 1)
                                                    : (product['quantity']?.toInt() ?? 1);
                                                final bool isPluWeightBased = isPLU && !isWeightBased;
                                                return Card(
                                                  margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
                                                  elevation: ThemeManager.instance.getNestedValue('dialog.removal.productCard.elevation', defaultValue: 2.0),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(
                                                      ThemeManager.instance.getNestedValue('dialog.removal.productCard.borderRadius', defaultValue: 10.0),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(8.0),
                                                    child: Row(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        // Image
                                                        image != null && image.toString().isNotEmpty
                                                            ? Container(
                                                                width: 50,
                                                                height: 50,
                                                                decoration: BoxDecoration(
                                                                  borderRadius: BorderRadius.circular(8),
                                                                  image: DecorationImage(
                                                                    image: FileImage(File(image.toString())),
                                                                    fit: BoxFit.cover,
                                                                  ),
                                                                ),
                                                              )
                                                            : Container(
                                                                width: 50,
                                                                height: 50,
                                                                decoration: BoxDecoration(
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.background'),
                                                                  borderRadius: BorderRadius.circular(8),
                                                                ),
                                                                child: Center(
                                                                  child: Text(
                                                                    product['name']?.substring(0, 1) ?? '?',
                                                                    style: TextStyle(
                                                                      fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.placeholder.fontSize'),
                                                                      color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.color'),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                        const SizedBox(width: 12),
                                                        // Product details
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              Text(
                                                                product['name'] ?? 'Unknown Product',
                                                                style: TextStyle(
                                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.name.fontSize'),
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.name.color'),
                                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.name.fontWeight'),
                                                                ),
                                                                maxLines: 2,
                                                                overflow: TextOverflow.ellipsis,
                                                              ),
                                                              const SizedBox(height: 4),
                                                              if (price != finalPrice)
                                                                Text(
                                                                  '\$${price.toStringAsFixed(2)}',
                                                                  style: TextStyle(
                                                                    decoration: TextDecoration.lineThrough,
                                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.strikethrough.fontSize'),
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.price.strikethrough.color'),
                                                                  ),
                                                                ),
                                                              Row(
                                                                children: [
                                                                  Text(
                                                                    isPLU
                                                                      ? (!isWeightBased
                                                                          ? (mainglobals.weightUnitCode == 2 
                                                                              ? '\$${finalPrice.toStringAsFixed(2)} per lbs'
                                                                              : '\$${finalPrice.toStringAsFixed(2)} per kg')
                                                                          : '\$${finalPrice.toStringAsFixed(2)} each')
                                                                      : '\$${finalPrice.toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.regular.fontSize'),
                                                                      color: ThemeManager.instance.getColor('dialog.removal.productCard.price.regular.color'),
                                                                    ),
                                                                  ),
                                                                  if (tax == 1)
                                                                    Padding(
                                                                      padding: const EdgeInsets.only(left: 4.0),
                                                                      child: Text(
                                                                        '(A)',
                                                                        style: TextStyle(
                                                                          fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.tax.fontSize'),
                                                                          color: ThemeManager.instance.getColor('dialog.removal.productCard.tax.color'),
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
                                                                    size: 14,
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.weight.icon.color'),
                                                                  ),
                                                                  const SizedBox(width: 4),
                                                                 Text(
                                                                   mainglobals.weightUnitCode == 2 
                                                                    ? '${ WeightConverter.formatWeight(double.parse(product['weight']?.toStringAsFixed(3)))}'
                                                                    : '${product['weight']?.toStringAsFixed(3) ?? '0.000'} kg',
                                                                  style: TextStyle(
                                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.weight.fontSize'),
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.weight.color'),
                                                                    fontWeight: FontWeight.w500,
                                                                  ),
                                                                ),
                                                            ]else ...
                                                            [
                                                            IconButton(
                                                              icon: const Icon(Icons.remove),
                                                              onPressed: quantity <= 1
                                                                  ? null
                                                                  : () {
                                                                     setState(() {
                                                                        setDialogState(() {
                                                                          if (isPLU && isWeightBased) {
                                                                            product['quantityplu'] = quantity - 1;
                                                                          } else {
                                                                            product['quantity'] = quantity - 1;
                                                                          }
                                                                          _calculateTotalWeight();
                                                                          _updateTotal();
                                                                          log.log('Decreased quantity for ${product['name']} to ${product['quantity']}', level: LogLevel.debug);
                                                                        });
                                                                      });
                                                                      
                                                                    },
                                                            ),
                                                            Text(
                                                              isPLU
                                                                  ? (!isWeightBased
                                                                      ? ''
                                                                      : '$quantity')
                                                                  : '$quantity',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantity.fontSize'),
                                                                color: ThemeManager.instance.getColor('dialog.removal.productCard.quantity.color'),
                                                              ),
                                                            ),
                                                            IconButton(
                                                              icon: const Icon(Icons.add),
                                                              onPressed: () {
                                                                setState(() {
                                                                  setDialogState(() {
                                                                    if (isPLU && isWeightBased) {
                                                                      product['quantityplu'] = quantity + 1;
                                                                    } else {
                                                                      product['quantity'] = quantity + 1;
                                                                    }
                                                                    _calculateTotalWeight();
                                                                    _updateTotal();
                                                                    log.log('Increased quantity for ${product['name']} to ${product['quantity']}', level: LogLevel.debug);
                                                                  });
                                                                });
                                                              },
                                                            ),
                                                            
                                                          ],
                                                          IconButton(
                                                              icon: const Icon(Icons.delete, color: Colors.red),
                                                              onPressed: () {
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
                                                                    log.log('Removed ${product['name']} from cart', level: LogLevel.debug);
                                                                  });
                                                                });
                                                              },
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
                            const SizedBox(width: 16),
                            // Right: Removed Products (Read-Only)
                            Expanded(
                              flex: 2,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: ThemeManager.instance.getColor('dialog.removal.sections.background.color').withOpacity(
                                    ThemeManager.instance.getNestedValue('dialog.removal.sections.background.opacity', defaultValue: 0.1),
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    ThemeManager.instance.getNestedValue('dialog.removal.sections.borderRadius', defaultValue: 12.0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)?.translate('product_removed') ?? 'Removed Products',
                                      style: TextStyle(
                                        fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.header.fontSize'),
                                        fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.header.fontWeight'),
                                        color: ThemeManager.instance.getColor('dialog.removal.sections.header.color'),
                                        letterSpacing: ThemeManager.instance.getLetterSpacing('dialog.removal.sections.header.letterSpacing'),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: _productsPendingRemovalLast.isEmpty
                                          ? Center(
                                              child: Text(
                                                AppLocalizations.of(context)?.translate('no_products_removed') ?? 'No products removed.',
                                                style: TextStyle(
                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.sections.noItemsText.fontSize'),
                                                  color: ThemeManager.instance.getColor('dialog.removal.sections.noItemsText.color'),
                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.sections.noItemsText.fontWeight'),
                                                ),
                                              ),
                                            )
                                          : ListView.builder(
                                              key: UniqueKey(), // Ensure list rebuilds correctly
                                              shrinkWrap: true,
                                              itemCount: _productsPendingRemovalLast.length,
                                              itemBuilder: (context, index) {
                                                final product = _productsPendingRemovalLast[index];
                                                final price = product['price']?.toDouble() ?? 0.0;
                                                final finalPrice = product['finalPrice']?.toDouble() ?? price;
                                                final tax = product['tax'] ?? 0;
                                                final isPLU = product['isPlu'] ?? false;
                                                final image = product['image'];
                                                final isWeightBased = product['isPerEach'] ?? false;
                                                final quantityplu = product['quantityplu'] ?? 1;
                                                final removeQuantity = product['removeQuantity']?.toInt() ?? 1;

                                                return Card(
                                                  margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
                                                  elevation: ThemeManager.instance.getNestedValue('dialog.removal.productCard.elevation', defaultValue: 2.0),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(
                                                      ThemeManager.instance.getNestedValue('dialog.removal.productCard.borderRadius', defaultValue: 10.0),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(8.0),
                                                    child: Row(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        // Image
                                                        image != null && image.toString().isNotEmpty
                                                            ? Container(
                                                                width: 50,
                                                                height: 50,
                                                                decoration: BoxDecoration(
                                                                  borderRadius: BorderRadius.circular(8),
                                                                  image: DecorationImage(
                                                                    image: FileImage(File(image.toString())),
                                                                    fit: BoxFit.cover,
                                                                  ),
                                                                ),
                                                              )
                                                            : Container(
                                                                width: 50,
                                                                height: 50,
                                                                decoration: BoxDecoration(
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.background'),
                                                                  borderRadius: BorderRadius.circular(8),
                                                                ),
                                                                child: Center(
                                                                  child: Text(
                                                                    product['name']?.substring(0, 1) ?? '?',
                                                                    style: TextStyle(
                                                                      fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.placeholder.fontSize'),
                                                                      color: ThemeManager.instance.getColor('dialog.removal.productCard.placeholder.color'),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                        const SizedBox(width: 12),
                                                        // Product details
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              Text(
                                                                product['name'] ?? 'Unknown Product',
                                                                style: TextStyle(
                                                                  fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.name.fontSize'),
                                                                  color: ThemeManager.instance.getColor('dialog.removal.productCard.name.color'),
                                                                  fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.name.fontWeight'),
                                                                ),
                                                                maxLines: 2,
                                                                overflow: TextOverflow.ellipsis,
                                                              ),
                                                              const SizedBox(height: 4),
                                                              if (price != finalPrice)
                                                                Text(
                                                                  '\$${price.toStringAsFixed(2)}',
                                                                  style: TextStyle(
                                                                    decoration: TextDecoration.lineThrough,
                                                                    fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.strikethrough.fontSize'),
                                                                    color: ThemeManager.instance.getColor('dialog.removal.productCard.price.strikethrough.color'),
                                                                  ),
                                                                ),
                                                              Row(
                                                                children: [
                                                                  Text(
                                                                    isPLU
                                                                      ? (!isWeightBased
                                                                          ? (mainglobals.weightUnitCode == 2 
                                                                              ? '\$${finalPrice.toStringAsFixed(2)} per lbs'
                                                                              : '\$${finalPrice.toStringAsFixed(2)} per kg')
                                                                          : '\$${finalPrice.toStringAsFixed(2)} each')
                                                                      : '\$${finalPrice.toStringAsFixed(2)}',
                                                                    style: TextStyle(
                                                                      fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.price.regular.fontSize'),
                                                                      color: ThemeManager.instance.getColor('dialog.removal.productCard.price.regular.color'),
                                                                    ),
                                                                  ),
                                                                  if (tax == 1)
                                                                    Padding(
                                                                      padding: const EdgeInsets.only(left: 4.0),
                                                                      child: Text(
                                                                        '(A)',
                                                                        style: TextStyle(
                                                                          fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.tax.fontSize'),
                                                                          color: ThemeManager.instance.getColor('dialog.removal.productCard.tax.color'),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                ],
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        // Quantity and total (read-only)
                                                        Column(
                                                          crossAxisAlignment: CrossAxisAlignment.end,
                                                          children: [
                                                            Text(
                                                              isPLU
                                                                  ? (!isWeightBased
                                                                      ? ''
                                                                      : 'Qty: $quantityplu')
                                                                  : 'Qty: $removeQuantity',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.quantity.fontSize'),
                                                                color: ThemeManager.instance.getColor('dialog.removal.productCard.quantity.color'),
                                                                fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.quantity.fontWeight'),
                                                              ),
                                                            ),
                                                            const SizedBox(height: 4),
                                                            Text(
                                                              '\$${(removeQuantity * finalPrice).toStringAsFixed(2)}',
                                                              style: TextStyle(
                                                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.productCard.total.fontSize'),
                                                                color: ThemeManager.instance.getColor('dialog.removal.productCard.total.color'),
                                                                fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.productCard.total.fontWeight'),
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
                      const SizedBox(height: 20),
                      // Actions
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          ElevatedButton.icon(
                            onPressed: refreshWeights,
                            icon: Icon(
                              Icons.refresh,
                              size: ThemeManager.instance.getNestedValue('dialog.removal.buttons.refresh.icon.size', defaultValue: 20.0),
                              color: ThemeManager.instance.getColor('dialog.removal.buttons.refresh.icon.color'),
                            ),
                            label: Text(
                              AppLocalizations.of(context)?.translate('refresh_weights') ?? 'Refresh Weights',
                              style: TextStyle(
                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.buttons.remove.enabled.fontSize'),
                                fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.buttons.remove.enabled.fontWeight'),
                                color: ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.textColor'),
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.background'),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  ThemeManager.instance.getNestedValue('dialog.removal.buttons.remove.borderRadius', defaultValue: 8.0)
                                ),
                              ),
                              elevation: 2,
                            ),
                          ),
                          const SizedBox(width: 16),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor:ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.background'),
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(ThemeManager.instance.getNestedValue('dialog.removal.buttons.remove.borderRadius', defaultValue: 8.0)),
                              ),
                            ),
                            onPressed: () {
                              if (_isDisposed || !mounted) return;
                              bool wasRemovalDialogShowing = _isProductRemovalDialogShowing;
                              setState(() {
                                _isRemovalDialogShowing = false;
                                _isProductRemovalDialogShowing = false;
                              });
                               _barcodeFocusNode.requestFocus();
                              _startWeightPolling();
                             Navigator.pop(dialogContext);
                              // Check if removal dialog is still in the navigation stack and pop it
                              if (wasRemovalDialogShowing && Navigator.canPop(context)) {
                                Navigator.pop(context);
                                log.log('Manager override dialog confirmed, removal dialog dismissed', level: LogLevel.info);
                              } else {
                                log.log('Manager override dialog confirmed, no removal dialog to dismiss', level: LogLevel.info);
                              }
                              log.log('Manager override dialog confirmed', level: LogLevel.info);
                            },
                            child: Text(
                              AppLocalizations.of(context)?.translate('confirm') ?? 'Confirm',
                             style: TextStyle(
                                color: ThemeManager.instance.getColor('dialog.removal.buttons.remove.enabled.textColor'),
                                fontSize: ThemeManager.instance.getFontSize('dialog.removal.buttons.remove.enabled.fontSize'),
                                fontWeight: ThemeManager.instance.getFontWeight('dialog.removal.buttons.remove.enabled.fontWeight'),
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
}
void _handleManagerOverride() {
  log.log('Manager override initiated', level: LogLevel.info);

  setState(() {
    // Resolve weight discrepancy by accepting current weight
    if (_currentWeight != null) {
      _totalWeight = _currentWeight!;
      _expectedWeight = _currentWeight!;
      _previousWeight = _currentWeight!;
      _weightBeforeRemoval = _currentWeight!;
    }

    // Clear incorrect product dialog
    if (_isIncorrectProductDialogShowing) {
      _isIncorrectProductDialogShowing = false;
      _showProductPopup = false;
      _currentScannedProduct = null;
      if (_incorrectOverlay != null) {
        _incorrectOverlay?.remove();
        _incorrectOverlay = null;
        log.log('Cleared incorrect product dialog via manager override', level: LogLevel.info);
      }
    }

    // Clear unscanned product dialog
    if (_isUnscannedProductDialogShowing) {
      _isUnscannedProductDialogShowing = false;
      if (_unscannedOverlay != null) {
        _unscannedOverlay?.remove();
        _unscannedOverlay = null;
        log.log('Cleared unscanned product dialog via manager override', level: LogLevel.info);
      }
    }

    // Process pending removals
    if (_productsPendingRemoval.isNotEmpty) {
      _removeScannedProducts();
      _productsPendingRemoval.clear();
      _isProductRemovalDialogShowing = false;
      _isRemovalDialogShowing = false;
      log.log('Processed pending removals via manager override', level: LogLevel.info);
    }

    // Reset validation states
    _isValidating = false;
    _isProductAddCooldown = false;
    _lastProductAddTime = null;

    // Resume weight polling
    _isWeightPollingPaused = false;
  });

  // Recalculate totals
  _calculateTotalWeight();
  _calculateTotal();

  log.log('Manager override completed', level: LogLevel.info);
}
Widget _buildIssueSection({required String title, required bool isActive, required Widget content}) {
  return Container(
    padding: EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: isActive ? Colors.red.shade50 : Colors.grey.shade100,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: isActive ? Colors.red : Colors.grey.shade300),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: isActive ? Colors.red.shade700 : Colors.grey.shade700,
          ),
        ),
        SizedBox(height: 8),
        isActive ? content : Text('No issues detected.', style: TextStyle(color: Colors.grey)),
      ],
    ),
  );
}
    
 void _onBarcodeSubmitted(String barcode) async {
  _barcodeController.clear();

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
        log.log('Customer info updated from barcode: $customer', level: LogLevel.debug);
      } else {
        _playAudio('customer_not_found_audio');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Invalid loyalty code',
            ),
          ),
        );
      }
    });
    return;
  }

  if (_isValidating || _isProductAddCooldown) {
    log.log(
      'Scan ignored: validating=$_isValidating, cooldown=$_isProductAddCooldown, barcode=$barcode',
      level: LogLevel.warning,
    );
    if (_isProductAddCooldown) {
      _showCooldownMessage();
    }
    _focusBarcodeField();
    return;
  }

  String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');
  bool isManagerBarcode = cleanedBarcode.startsWith('999');
  if (isManagerBarcode) {
    log.log('Manager barcode detected: $cleanedBarcode', level: LogLevel.info);
    _showManagerOverrideDialog();
    return;
  }
  if (cleanedBarcode.isEmpty) {
    setState(() => _isScanning = false);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Invalid Barcode'),
        content: const Text('The scanned barcode contains no valid numeric data.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _focusBarcodeField();
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  try {
    setState(() => _isScanning = true);

    log.log('Processing barcode: $cleanedBarcode', level: LogLevel.debug);

    final coupon = await dbHelper.getCouponByBarcode(cleanedBarcode);

    if (_isDisposed || !mounted) {
      log.log('Aborted: disposed or unmounted', level: LogLevel.warning);
      return;
    }

    if (coupon != null) {
      if (globals.customerInfo == null) {
        _applyCoupon(coupon);
        _updateTotal();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)?.translate('coupon_ignored_customer_exists') ??
                  'Coupon barcodes are ignored when customer is logged in.',
            ),
          ),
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
            coupon = 0.0; // Reset unless coupon barcode is scanned
            loyalty = 0.0;
          }
          product['couponPrice'] = coupon;
          product['loyaltyPrice'] = loyalty;
         
          product['finalPrice'] = _calculateFinalPrice(product['total'] ?? 0.0,
          product['price'] ?? 0.0,
          product['discountPrice'] ?? 0.0,
          coupon,
          loyalty,
          product['isPlu'] ?? false,
          product['isPerEach'] ?? false,
        );
        int quantity = product['quantity'] ?? 1;
        product['total'] = product['finalPrice'] * quantity;
        setState(() => _isWeightPollingPaused = true);
        _showProductInfoPopup(product);
        _startWeightValidation(product);
      } else {
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('Product Not Found'),
            content: Text('Barcode "$cleanedBarcode" not in database'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _focusBarcodeField();
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  } catch (e) {
    if (!mounted || _isDisposed) return;

    log.log('Error processing barcode $cleanedBarcode: $e', level: LogLevel.error);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text('Failed to check barcode: ${e.toString()}'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _focusBarcodeField();
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  } finally {
    if (mounted && !_isDisposed) {
      setState(() => _isScanning = false);
      _focusBarcodeField();
    }
  }
}
    
    void _focusBarcodeField() {
      if (_isDisposed || !mounted) return;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isDisposed || !mounted) return;
        try {
          if (!_barcodeFocusNode.hasFocus) {
            FocusScope.of(context).requestFocus(_barcodeFocusNode);
          }
        } catch (e) {
          log.log('Error focusing barcode field: $e', level: LogLevel.error);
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
            widget.resetInactivityTimer?.call();
            log.log('Inactivity timer reset due to barcode submission', level: LogLevel.debug);
            _onBarcodeSubmitted(barcode);
          },
          onTap: () {
            widget.resetInactivityTimer?.call();
            log.log('Inactivity timer reset due to barcode field tap', level: LogLevel.debug);
          },
        ),
      );
    }

    Widget _buildProductInfoPopup() {
      final product = _currentScannedProduct!;
      final image = product['image'];

      //log.log("Building product popup widget with animation value: ${_popupAnimationController.value}", level: LogLevel.debug);

      return Positioned(
        top: 0,
        left: 0,
        right: 0,
        bottom: 0,
        child: Stack(
          children: [
            GestureDetector(
              onTap: () {
                widget.resetInactivityTimer?.call();
                _popupAnimationController.reverse().then((_) {
                  if (mounted) {
                    setState(() {
                      _showProductPopup = false;
                      _currentScannedProduct = null;
                    });
                    log.log("Product popup dismissed", level: LogLevel.info);
                  }
                });
              },
              child: Container(color: Colors.black.withOpacity(0.6)),
            ),
            Center(
              child: SlideTransition(
                position: _slideAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: FadeTransition(
                    opacity: _opacityAnimation,
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 500,
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(context).size.height * 0.9,
                        ),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Center(
                                  child: Text(
                                    product['name'] ?? 'Product Details',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Container(
                                height: 200,
                                width: 200,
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
                                    ? const Icon(Icons.image, size: 50, color: Colors.grey)
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (product['price'] != product['finalPrice'])
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.red.shade50,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        '\$${(product['price'] ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 16,
                                          decoration: TextDecoration.lineThrough,
                                          color: Colors.red.shade700,
                                        ),
                                      ),
                                    ),
                                  if (product['price'] != product['finalPrice']) const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text(
                                      '\$${(product['finalPrice'] ?? 0.0).toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green.shade700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  product['description']?.isNotEmpty == true
                                      ? product['description']
                                      : 'No description available',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey.shade700,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(height: 16),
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
                                          'Nutrition Information',
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    _buildNutritionRowImproved(
                                      'Calories',
                                      product['calories']?.toString() ?? 'N/A',
                                      Icons.local_fire_department,
                                      Colors.orange,
                                    ),
                                    _buildNutritionRowImproved(
                                      'Protein',
                                      product['protein']?.toString() ?? 'N/A',
                                      Icons.fitness_center,
                                      Colors.blue,
                                    ),
                                    _buildNutritionRowImproved(
                                      'Carbohydrates',
                                      product['carbohydrates']?.toString() ?? 'N/A',
                                      Icons.bakery_dining,
                                      Colors.amber,
                                    ),
                                    _buildNutritionRowImproved(
                                      'Sugar',
                                      product['sugar']?.toString() ?? 'N/A',
                                      Icons.cake,
                                      Colors.red,
                                    ),
                                    _buildNutritionRowImproved(
                                      'Fat',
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
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    void _handleCheckout() async {
      showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('Checkout'),
            content: Text('Proceed to payment for \$${_total.toStringAsFixed(2)}?'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                },
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(context);
                  try {
                    await dbHelper.markInvoiceAsPaid(_currentInvoiceCode);
                    print('Invoice $_currentInvoiceCode marked as paid');

                    _invoiceInitialized = false;
                    _currentInvoiceCode = '';
                    setState(() {
                      _products.clear();
                      _total = 0.0;
                    });

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Checkout completed successfully'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Error during checkout: $e'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
                child: const Text('Confirm'),
              ),
            ],
          );
        },
      );
    }
    void _calculateTotal() {
      if (_isDisposed || !mounted) return;

      double subtotal = 0;
      _discountAmount = 0;
      _taxAmount = 0;

      for (var product in _products) {
        final price = product['price'] ?? 0.0;
        final finalPrice = product['finalPrice'];
        final quantity = product['quantity'] ?? 1;
        final taxDatabase = product['tax'] ?? 0;
        final isPlu = product['isPlu'] ?? false;
        final isPerEach = product['isPerEach'] ?? false;
        final total = product['total'] ?? 0;
        double productTotal=0.0;
        if(isPlu)
        {
          productTotal=total;
        }else
        {
          productTotal = quantity * finalPrice;
        }
        subtotal += productTotal;

        _discountAmount += quantity * (price - finalPrice);

        if (taxDatabase == 1) {
          _taxAmount += productTotal * (tax / 100);
        }
      }

      setState(() {
        _total = subtotal + _taxAmount;
      });
    }
  //////////////////////////////////////////////////////////////WEIGHT//////////////////////////////

Future<void> _cleanupExistingCameraProcesses() async {
    try {
      final result = await Process.run('killall', ['libcamera-vid']);
      if (result.exitCode == 0) {
        log.log('Killed existing libcamera-vid processes on page entry', level: LogLevel.info);
        await Future.delayed(const Duration(seconds: 2));
      } else {
        log.log('No existing libcamera-vid processes found', level: LogLevel.info);
      }
    } catch (e) {
      log.log('Error when cleaning up existing processes: $e', level: LogLevel.error);
    }
  }

  Future<void> _startUdpStream() async {
  try {
    // Bind socket for Camera 1 (port 8080)
    _udpSocket1 = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8080);
    log.log('UDP socket for Camera 1 bound to 0.0.0.0:7070', level: LogLevel.info);

    // Bind socket for Camera 2 (port 8081)
    _udpSocket2 = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8081);
    log.log('UDP socket for Camera 2 bound to 0.0.0.0:7071', level: LogLevel.info);

    // Start both cameras
    await Future.wait([
      _startCamera(0, isCamera1: true), // Camera 1
      _startCamera(1, isCamera1: false), // Camera 2
    ]);

    // Camera 1 socket listener
    _udpSocket1!.listen((event) {
      if (event == RawSocketEvent.read) {
        Datagram? dg = _udpSocket1!.receive();
        if (dg != null) {
          //log.log('Received UDP packet for Camera 1: ${dg.data.length} bytes', level: LogLevel.debug);
          List<int> buffer = dg.data;
          int start = -1;
          int end = -1;
          for (int i = 0; i < buffer.length - 1; i++) {
            if (buffer[i] == 0xFF && buffer[i + 1] == 0xD8) start = i;
            if (buffer[i] == 0xFF && buffer[i + 1] == 0xD9) {
              end = i + 2;
              break;
            }
          }
          if (start != -1 && end != -1 && end > start) {
            final Uint8List frame = Uint8List.fromList(buffer.sublist(start, end));
            //log.log('Detected JPEG frame for Camera 1: ${frame.length} bytes', level: LogLevel.debug);
            setState(() {
              _currentFrame1 = frame;
              //log.log('Frame set for Camera 1: ${frame.length} bytes', level: LogLevel.debug);
            });
          } else {
            //log.log('No complete JPEG frame found for Camera 1 (size: ${buffer.length}, start: $start, end: $end)', level: LogLevel.warning);
          }
        } else {
          //log.log('Received null datagram for Camera 1', level: LogLevel.warning);
        }
      }
    });

    // Camera 2 socket listener
    _udpSocket2!.listen((event) {
      if (event == RawSocketEvent.read) {
        Datagram? dg = _udpSocket2!.receive();
        if (dg != null) {
          log.log('Received UDP packet for Camera 2: ${dg.data.length} bytes', level: LogLevel.debug);
          List<int> buffer = dg.data;
          int start = -1;
          int end = -1;
          for (int i = 0; i < buffer.length - 1; i++) {
            if (buffer[i] == 0xFF && buffer[i + 1] == 0xD8) start = i;
            if (buffer[i] == 0xFF && buffer[i + 1] == 0xD9) {
              end = i + 2; // Fixed: Changed 'aufz2' to '2'
              break;
            }
          }
          if (start != -1 && end != -1 && end > start) {
            final Uint8List frame = Uint8List.fromList(buffer.sublist(start, end));
            log.log('Detected JPEG frame for Camera 2: ${frame.length} bytes', level: LogLevel.debug);
            setState(() {
              _currentFrame2 = frame;
              log.log('Frame set for Camera 2: ${frame.length} bytes', level: LogLevel.debug);
            });
          } else {
            log.log('No complete JPEG frame found for Camera 2 (size: ${buffer.length}, start: $start, end: $end)', level: LogLevel.warning);
          }
        } else {
          log.log('Received null datagram for Camera 2', level: LogLevel.warning);
        }
      }
    });

    setState(() => _isStreaming = true);
  } catch (e) {
    log.log('UDP streaming error: $e', level: LogLevel.error);
    setState(() => _isStreaming = false);
  }
}

  Future<void> _startCamera(int cameraIndex, {required bool isCamera1}) async {
  try {
    // Stop the existing process for the respective camera
    if (isCamera1 && _libcameraProcess1 != null) {
      _libcameraProcess1!.kill(ProcessSignal.sigkill);
      log.log('Previous libcamera-vid for Camera 1 stopped', level: LogLevel.info);
      await Future.delayed(const Duration(seconds: 2));
      _libcameraProcess1 = null;
    } else if (!isCamera1 && _libcameraProcess2 != null) {
      _libcameraProcess2!.kill(ProcessSignal.sigkill);
      log.log('Previous libcamera-vid for Camera 2 stopped', level: LogLevel.info);
      await Future.delayed(const Duration(seconds: 2));
      _libcameraProcess2 = null;
    }

    // Check for lingering processes
    final psResult = await Process.run('ps', ['aux', '|', 'grep', 'libcamera-vid']);
    if (psResult.stdout.toString().contains('libcamera-vid')) {
      log.log('Found lingering libcamera-vid process, killing it', level: LogLevel.info);
      await Process.run('killall', ['libcamera-vid']);
      await Future.delayed(const Duration(seconds: 1));
    }

    // Start libcamera-vid for the specified camera
    final process = await Process.start(
      'libcamera-vid',
      [
        '-t', '0',
        '--width', '1280',
        '--height', '720',
        '--framerate', '15',
        '--codec', 'mjpeg',
        '--camera', cameraIndex.toString(),
        '--nopreview',
        '-o', isCamera1 ? 'udp://127.0.0.1:8080' : 'udp://127.0.0.1:8081',
      ],
    );

    // Assign the process to the correct camera
    if (isCamera1) {
      _libcameraProcess1 = process;
    } else {
      _libcameraProcess2 = process;
    }

    // Log process output
    process.stdout.transform(utf8.decoder).listen((data) {
      log.log('libcamera-vid output (Camera $cameraIndex): $data', level: LogLevel.debug);
    });

    process.stderr.transform(utf8.decoder).listen((data) {
      log.log('libcamera-vid error (Camera $cameraIndex): $data', level: LogLevel.error);
    });

    log.log('Started libcamera-vid for Camera $cameraIndex', level: LogLevel.info);
  } catch (e) {
    log.log('Error starting libcamera-vid for Camera $cameraIndex: $e', level: LogLevel.error);
  }
}
void stopStream() {
  _libcameraProcess1?.kill(ProcessSignal.sigkill);
  _libcameraProcess2?.kill(ProcessSignal.sigkill);
  _udpSocket1?.close();
  _udpSocket2?.close();
  setState(() => _isStreaming = false);
}
 /* void _updateSwitchTimer() {
    _switchTimer?.cancel();
    log.log('Setting up timer with cameraSwitchTime: $cameraSwitchTime seconds', level: LogLevel.info);
    _switchTimer = Timer.periodic(Duration(seconds: cameraSwitchTime), (timer) {
      log.log('Timer triggered: Switching camera', level: LogLevel.debug);
      _switchCamera();
    });
  }
*/
 /* void _switchCamera() {
    setState(() {
      _currentCameraIndex = (_currentCameraIndex == 0) ? 1 : 0;
      log.log('Switched to camera $_currentCameraIndex', level: LogLevel.info);
    });
    _startCamera(_currentCameraIndex);
  }*/
  /////////////////////////////////////////////////end camera/////////////////////////////

 Future<void> _loadSliderMedia() async {
    try {
      final appDir = Directory.current.path;
      final directory = Directory('$appDir/drovver/images/specialOffers');

      if (!await directory.exists()) {
        log.log('Directory does not exist: ${directory.path}', level: LogLevel.warning);
        setState(() {
          _sliderMedia = List.generate(7, (_) => {'path': '', 'isVideo': false});
        });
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

      log.log('Found ${media.length} media files: ${media.map((m) => m['path']).toList()}', level: LogLevel.info);

      if (media.isEmpty) {
        media = List.generate(7, (_) => {'path': '', 'isVideo': false});
      } else if (media.length < 7) {
        final needed = 7 - media.length;
        for (int i = 0; i < needed; i++) {
          media.add(media[i % media.length]);
        }
      } else if (media.length > 7) {
        media = media.sublist(0, 7);
      }

      for (var player in _videoPlayers) {
        try {
          await player?.dispose();
        } catch (e) {
          log.log('Error disposing player: $e', level: LogLevel.error);
        }
      }

      _videoPlayers = List.generate(7, (_) => null);
      _videoControllers = List.generate(7, (_) => null);

      for (int i = 0; i < media.length; i++) {
        if (media[i]['isVideo']) {
          try {
            final player = Player();
            final controller = VideoController(player);
            final file = File(media[i]['path']);
            if (!await file.exists()) {
              log.log('Video file does not exist: ${media[i]['path']}', level: LogLevel.warning);
              media[i] = {'path': '', 'isVideo': false};
              continue;
            }
            await player.open(Media(media[i]['path']));
            log.log('Successfully initialized video: ${media[i]['path']}', level: LogLevel.info);
            player.stream.error.listen((error) {
              log.log('Error playing video ${media[i]['path']}: $error', level: LogLevel.error);
              if (mounted) {
                setState(() {
                  media[i] = {'path': '', 'isVideo': false};
                  _videoPlayers[i] = null;
                  _videoControllers[i] = null;
                });
              }
            });
            player.stream.playing.listen((playing) {
              if (playing) {
                log.log('Video is playing: ${media[i]['path']}', level: LogLevel.debug);
              }
            });
            player.stream.completed.listen((_) {
              log.log('Video completed: ${media[i]['path']}', level: LogLevel.debug);
            });
            _videoPlayers[i] = player;
            _videoControllers[i] = controller;
          } catch (e, stackTrace) {
            log.log('Error initializing video ${media[i]['path']}: $e\nStack trace: $stackTrace', level: LogLevel.error);
            media[i] = {'path': '', 'isVideo': false};
          }
        }
      }

      if (mounted) {
        setState(() {
          _sliderMedia = media;
        });
      }

      _pageController ??= PageController(initialPage: 0);
      _currentPage = 0;
      _startSliderTimer();
    } catch (e, stackTrace) {
      log.log('Error loading slider media: $e\nStack trace: $stackTrace', level: LogLevel.error);
      if (mounted) {
        setState(() {
          _sliderMedia = List.generate(7, (_) => {'path': '', 'isVideo': false});
          _videoPlayers = List.generate(7, (_) => null);
          _videoControllers = List.generate(7, (_) => null);
        });
      }
    }
  }

  void _startSliderTimer() {
    if (!mounted) return;

    _sliderTimer?.cancel();

    for (int i = 0; i < _videoPlayers.length; i++) {
      final player = _videoPlayers[i];
      if (player != null) {
        try {
          if (i == _currentPage && _sliderMedia[i]['isVideo']) {
            player.play();
          } else {
            player.pause();
          }
        } catch (e, stackTrace) {
          log.log('Error controlling player for video ${_sliderMedia[i]['path']}: $e\nStack trace: $stackTrace', level: LogLevel.error);
        }
      }
    }

    _sliderTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      _advanceSlider();
    });
  }

  void _advanceSlider() {
    if (_isDisposed || !mounted || _pageController == null) return;
    try {
      setState(() {
        _currentPage = (_currentPage + 1) % 7;
        log.log('Advancing to page $_currentPage', level: LogLevel.debug);
      });
      _pageController!.animateToPage(
        _currentPage,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      ).then((_) {
        _startSliderTimer();
      });
    } catch (e, stackTrace) {
      log.log('Error advancing slider: $e\nStack trace: $stackTrace', level: LogLevel.error);
    }
  }

  Future<void> _initializeInvoice() async {
    if (!_invoiceInitialized) {
      await dbHelper.createInvoiceTable();
      await dbHelper.clearUnpaidItems();
      _currentInvoiceCode = await dbHelper.generateInvoiceCode();
      _invoiceInitialized = true;
      log.log('Initialized new invoice with code: $_currentInvoiceCode', level: LogLevel.info);
    }
  }

  

  

Future<void> _loadObstaclesGrid() async {
    try {
      final grid = await loadObstaclesGrid();
      if (mounted && !_isDisposed) {
        setState(() {
          _obstaclesGrid = grid;
        });
      }
    } catch (e) {
      log.log('Error loading obstacles grid: $e', level: LogLevel.error);
    }
  }
  
   // Helper function to run A* in an isolate
  static List<PathNode> _findPathIsolate(Map<String, dynamic> params) {
    final startX = params['startX'] as int;
    final startY = params['startY'] as int;
    final endX = params['endX'] as int;
    final endY = params['endY'] as int;
    final grid = params['grid'] as List<List<int>>;
    
    final aStar = AStar(grid);
    return aStar.findPath(startX, startY, endX, endY);
  }

void _checkAdvertisementProximity() {
  if (_isDisposed || !mounted || _showOfferPopup || _showMapPopup || _showProductPopup) {
    log.log('Skipping proximity check: disposed, not mounted, or another popup active', level: LogLevel.debug);
    return;
  }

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
      log.log(
        'Skipping product ${offer['name']}: adv=$adv, productX=$productX, productY=$productY, barcode=$barcode, dismissed=${_dismissedOfferIds.contains(id)}',
        level: LogLevel.debug,
      );
      continue;
    }

    final distance = sqrt(pow(cartX - productX, 2) + pow(cartY - productY, 2));
    log.log(
      'Product ${offer['name']}: distance=$distance, productX=$productX, productY=$productY',
      level: LogLevel.debug,
    );
    if (distance < proximityThreshold && distance < minDistance) {
      minDistance = distance;
      closestOffer = offer;
    }
  }

  if (closestOffer != null) {
    log.log(
      'Found closest offer: ${closestOffer['name']}, distance=$minDistance',
      level: LogLevel.info,
    );
    _showAdvertisementPopup(closestOffer);
  } else {
    /*log.log(
      'No qualifying offer products within $proximityThreshold meters',
      level: LogLevel.debug,
    );*/
  }
}
void _showAdvertisementPopup(Map<String, dynamic> offer) {
  log.log('Showing advertisement popup for: ${offer['name']}', level: LogLevel.info);

  if (_isDisposed || !mounted) {
    log.log('Cannot show popup: disposed or not mounted', level: LogLevel.error);
    return;
  }

  // Stop any ongoing animation
  _popupAnimationController.stop();
  _popupAnimationController.reset();

  setState(() {
    _showOfferPopup = true;
    _currentOfferProduct = offer;
    log.log('Set _showOfferPopup=true, _currentOfferProduct=${offer['name']}', level: LogLevel.debug);
  });

  // Start the animation
  _popupAnimationController.forward().then((_) {
    log.log('Advertisement popup animation completed', level: LogLevel.debug);
  });

  // Add to dismissed offers with 3-minute timeout
  final id = offer['id'] as int;
  _dismissedOfferIds.add(id);
  Timer(const Duration(minutes: 3), () {
    if (mounted && !_isDisposed) {
      setState(() {
        _dismissedOfferIds.remove(id);
        log.log('Removed offer $id from dismissed list', level: LogLevel.debug);
      });
    }
  });
}



Widget _buildAdvertisementPopup() {
  // SAFETY CHECKS: Validate state before proceeding
  if (_currentOfferProduct == null) {
    log.log('Error: _currentOfferProduct is null', level: LogLevel.error);
    return const SizedBox.shrink();
  }

  final offer = _currentOfferProduct!;
  final barcode = offer['barcode'] as String?;

  // SAFETY: Check barcode validity
  if (barcode == null || barcode.isEmpty) {
    log.log('Error: barcode is null or empty for product ${offer['name']}', level: LogLevel.error);
    _dismissPopupSafely();
    return const SizedBox.shrink();
  }

  final sanitizedBarcode = barcode.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');

  // SAFETY: Check if sanitized barcode is valid
  if (sanitizedBarcode.isEmpty) {
    log.log('Error: sanitized barcode is empty', level: LogLevel.error);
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
          onTap: _dismissPopupSafely,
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
      log.log('PNG load failed, trying JPG: $error', level: LogLevel.info);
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
          log.log('Both PNG and JPG failed: $error', level: LogLevel.error);
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20.0),
              child: Text(
                'Image not available',
                style: TextStyle(fontSize: 16),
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
      log.log('Advertisement popup dismissed', level: LogLevel.info);
    }
  }).catchError((e) {
    log.log('Animation error during dismissal: $e', level: LogLevel.error);
  });
}

  // Add this utility method to apply the moving average filter
void _applyPositionSmoothing(double x, double y) {
  bool shouldUpdate = true;

  if (_recentXValues.isNotEmpty && _recentYValues.isNotEmpty) {
    double lastX = _recentXValues.last;
    double lastY = _recentYValues.last;
    double distance = sqrt(pow(x - lastX, 2) + pow(y - lastY, 2));
    shouldUpdate = distance > _minimumMovementThreshold;
  }

  if (shouldUpdate) {
    _recentXValues.add(x);
    _recentYValues.add(y);

    if (_recentXValues.length > _filterWindow) {
      _recentXValues.removeAt(0);
    }
    if (_recentYValues.length > _filterWindow) {
      _recentYValues.removeAt(0);
    }

    double smoothedX = _recentXValues.reduce((a, b) => a + b) / _recentXValues.length;
    double smoothedY = _recentYValues.reduce((a, b) => a + b) / _recentYValues.length;

    setState(() {
      cartX = smoothedX;
      cartY = smoothedY;
      log.log('Updated cart position: cartX=$cartX, cartY=$cartY', level: LogLevel.info);
    });
  }
}
   // Fetch beacon data from API
  Future<void> _fetchBeaconData() async {
    // Set flag to prevent concurrent requests
    if (isRequesting) return;
    
    setState(() {
      isRequesting = true;
    });
    
    try {
      final response = await http.get(Uri.parse(apiUrl));
        
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // Check if there's an error message in the response
        if (data.containsKey('error') && data['error'] != null && data['error'].toString().isNotEmpty) {
          print("API returned error: ${data['error']}");
          // We still process beacons if they exist
          if (data.containsKey('beacons') && data['beacons'].isNotEmpty) {
            setState(() {
              beacons = data['beacons'];
              _calculateCartPosition();
              errorMessage = ''; // Clear error since we got data
            });
          } else {
            throw Exception(data['error']);
          }
        } else {
          setState(() {
            beacons = data['beacons'];
            _calculateCartPosition();
            errorMessage = '';
          });
        }
      } else {
        setState(() {
          errorMessage = 'Server error: ${response.statusCode}';
        });
      }
    } catch (e) {
      print("Error fetching beacon data: $e");
      setState(() {
        // Only show error if we don't have any previous data
        if (beacons.isEmpty) {
          errorMessage = 'Connection error: $e';
        } else {
          // Use previous position data but show a warning
          errorMessage = 'Update failed: $e - Using last known position';
        }
      });
    } finally {
      // Reset request flag
      setState(() {
        isRequesting = false;
      });
    }
  }
  // Calculate cart position using trilateration
  void _calculateCartPosition() {
    if (beacons.isEmpty) {
      setState(() {
        errorMessage = 'No beacons detected';
      });
      return;
    }
    
    if (beacons.length < 2) {
      // With only one beacon, use that as reference point
      final beacon = beacons[0];
      final x = beacon['position']['x'].toDouble();
      final y = beacon['position']['y'].toDouble();
      final r = beacon['distance'].toDouble();
      
      // Rough estimation - place cart at distance r from beacon
      // This is not accurate but better than nothing
      setState(() {
        cartX = x + r * 0.707; // Arbitrary direction (45 degrees)
        cartY = y + r * 0.707;
        errorMessage = 'Limited accuracy: Only one beacon detected';
      });
      return;
    }
    
    try {
      // Get the first two beacons
      final beacon1 = beacons[0];
      final beacon2 = beacons[1];
      
      // Get beacon positions and distances
      final x1 = beacon1['position']['x'].toDouble();
      final y1 = beacon1['position']['y'].toDouble();
      final r1 = beacon1['distance'].toDouble();
      
      final x2 = beacon2['position']['x'].toDouble();
      final y2 = beacon2['position']['y'].toDouble();
      final r2 = beacon2['distance'].toDouble();
      
      // If we have more beacons, use a more precise algorithm
      if (beacons.length >= 3) {
        // Use proper trilateration with 3 beacons
        final beacon3 = beacons[2];
        final x3 = beacon3['position']['x'].toDouble();
        final y3 = beacon3['position']['y'].toDouble();
        final r3 = beacon3['distance'].toDouble();
        
        try {
          // Calculate position using trilateration
          final A = 2 * (x2 - x1);
          final B = 2 * (y2 - y1);
          final C = r1 * r1 - r2 * r2 - x1 * x1 + x2 * x2 - y1 * y1 + y2 * y2;
          final D = 2 * (x3 - x2);
          final E = 2 * (y3 - y2);
          final F = r2 * r2 - r3 * r3 - x2 * x2 + x3 * x3 - y2 * y2 + y3 * y3;
          
          // Check for division by zero
          final denominator = E * A - B * D;
          if (denominator.abs() < 0.001) throw Exception('Beacon positions too aligned');
          
          // Solve the system of equations
          final x = (C * E - F * B) / denominator;
          final y = (C * D - A * F) / (B * D - A * E);
          
          // Check if result is reasonable (within bounds)
          if (x.isFinite && y.isFinite && 
              x >= 0 && x <= 25 &&  // Assuming map is 25x15 meters
              y >= 0 && y <= 15) {
                _applyPositionSmoothing(x, y);
            setState(() {
              cartX = x;
              cartY = y;
              errorMessage = '';
            });
          } else {
            throw Exception('Calculated position out of bounds');
          }
        } catch (e) {
          print("Trilateration failed: $e, falling back to weighted average");
          // Fall back to weighted average
          _calculateWeightedAverage();
        }
      } else {
        _calculateWeightedAverage();
      }
    } catch (e) {
      setState(() {
        errorMessage = 'Position calculation error: $e';
      });
    }
  } 
  void _calculateWeightedAverage() {
    // Simple weighted average approach
    double sumX = 0;
    double sumY = 0;
    double sumWeights = 0;
    
    for (var beacon in beacons) {
      final x = beacon['position']['x'].toDouble();
      final y = beacon['position']['y'].toDouble();
      final r = beacon['distance'].toDouble();
      
      // Weight is inverse proportional to distance (closer beacons have more influence)
      final weight = 1.0 / max(r, 0.1); // Avoid division by zero
      
      sumX += x * weight;
      sumY += y * weight;
      sumWeights += weight;
    }
    
    if (sumWeights > 0) {
      _applyPositionSmoothing(sumX / sumWeights, sumY / sumWeights);
      setState(() {
        cartX = sumX / sumWeights;
        cartY = sumY / sumWeights;
        errorMessage = beacons.length < 3 ? 'Limited accuracy: Using weighted average method' : '';
      });
    }
  } 
void _showMapPopupDialog(Map<String, dynamic> product) {
    log.log("Showing map popup for product: ${product['name']}", level: LogLevel.info);

    // Ensure we have valid product coordinates
    final productX = product['productX']?.toDouble() ?? 0.0;
    final productY = product['productY']?.toDouble() ?? 0.0;
    
    if (productX <= 0 || productY <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Product location data not available')),
      );
      return;
    }

    setState(() {
      _currentMapProduct = product;
      _showMapPopup = true;
      _floorPlanFuture = _loadFloorPlanImage();
      _navigationPath = [];  // Reset path when opening new map
    });

    // Calculate navigation path if cart position is available
    if (cartX > 0 && cartY > 0) {
      _calculateNavigationPath(productX, productY);
    }

    _popupAnimationController.forward();
  }
  Future<void> _calculateNavigationPath(double productX, double productY) async {
  if (cartX <= 0 || cartY <= 0) {
    log.log('Cannot calculate path: invalid cart position', level: LogLevel.warning);
    return;
  }
  
  setState(() {
    _isLoadingPath = true;
    // Clear any existing path while calculating
    _navigationPath = [];
  });
  
  try {
    // Load the obstacles grid
    final grid = await loadObstaclesGrid();
    
    log.log('Loaded obstacles grid: ${grid.length}x${grid[0].length}', level: LogLevel.info);
    
    // Verify the grid has expected dimensions
    if (grid.isEmpty || grid[0].isEmpty) {
      throw Exception('Invalid obstacles grid: empty grid');
    }
    
    final gridWidth = grid[0].length;
    final gridHeight = grid.length;
    
    log.log('Grid dimensions: $gridWidth x $gridHeight', level: LogLevel.info);
    
    // Constants for store dimensions
    const storeWidthMeters = 200.0;
    const storeHeightMeters = 100.0;
    
    // Get the canvas dimensions for the map
    const canvasWidth = 1000.0;
    const canvasHeight = 750.0;
    
    // Calculate the image aspect ratio and offsets
    final imageRatio = _floorPlanImage?.width.toDouble() ?? 1.0 / (_floorPlanImage?.height.toDouble() ?? 1.0);
    double destWidth, destHeight, offsetX, offsetY;
    
    if (canvasWidth / canvasHeight > imageRatio) {
      // Canvas wider than image
      destHeight = canvasHeight;
      destWidth = destHeight * imageRatio;
      offsetX = (canvasWidth - destWidth) / 2;
      offsetY = 0;
    } else {
      // Canvas taller than image
      destWidth = canvasWidth;
      destHeight = destWidth / imageRatio;
      offsetX = 0;
      offsetY = (canvasHeight - destHeight) / 2;
    }
    
    // Convert real-world coordinates to grid coordinates
    // Apply the calibration offset used in _convertX and _convertY
    final startGridX = (((cartX - 15.0).clamp(0.0, storeWidthMeters) / storeWidthMeters) * gridWidth).round().clamp(0, gridWidth - 1);
    final startGridY = (((cartY - 30.0).clamp(0.0, storeHeightMeters) / storeHeightMeters) * gridHeight).round().clamp(0, gridHeight - 1);
    final endGridX = (((productX - 15.0).clamp(0.0, storeWidthMeters) / storeWidthMeters) * gridWidth).round().clamp(0, gridWidth - 1);
    final endGridY = (((productY - 30.0).clamp(0.0, storeHeightMeters) / storeHeightMeters) * gridHeight).round().clamp(0, gridHeight - 1);
    
    log.log('Start grid position: ($startGridX, $startGridY)', level: LogLevel.info);
    log.log('End grid position: ($endGridX, $endGridY)', level: LogLevel.info);
    
    // Check if start or end points are on obstacles
    if (grid[startGridY][startGridX] == 1) {
      log.log('Start position is on an obstacle, finding nearest walkable cell', level: LogLevel.warning);
      // Find nearest walkable cell for start
      _findNearestWalkableCell(grid, startGridX, startGridY);
    }
    
    if (grid[endGridY][endGridX] == 1) {
      log.log('End position is on an obstacle, finding nearest walkable cell', level: LogLevel.warning);
      // Find nearest walkable cell for end
      _findNearestWalkableCell(grid, endGridX, endGridY);
    }
    
    // Find path using A* algorithm
    final pathfinder = AStar(grid);
    final path = pathfinder.findPath(startGridX, startGridY, endGridX, endGridY);
    
    log.log('Path found with ${path.length} points', level: LogLevel.info);
    
    // Convert grid path to screen coordinates
    final List<Offset> screenPath = [];
    
    if (path.isNotEmpty) {
      // Create function to convert grid coordinates to screen coordinates
      for (final node in path) {
        // Convert grid coordinates back to store coordinates
        final xMeters = (node.x / gridWidth) * storeWidthMeters;
        final yMeters = (node.y / gridHeight) * storeHeightMeters;
        
        // Apply the same calibration offset as in _convertX and _convertY
        final calibratedX = xMeters + 15.0;
        final calibratedY = yMeters + 30.0;
        
        // Convert to pixel coordinates using the same formula as _convertX and _convertY
        final pixelX = ((calibratedX - 15.0).clamp(0.0, storeWidthMeters) / storeWidthMeters) * destWidth + offsetX;
        final pixelY = ((calibratedY - 30.0).clamp(0.0, storeHeightMeters) / storeHeightMeters) * destHeight + offsetY;
        
        screenPath.add(Offset(
          pixelX.clamp(20.0, canvasWidth - 20.0),
          pixelY.clamp(20.0, canvasHeight - 20.0)
        ));
      }
    }
    
    // Calculate total distance of the path
    double totalDistance = 0.0;
    if (screenPath.isNotEmpty) {
      // First calculate distance from cart to first path point
      double dx = productX - cartX;
      double dy = productY - cartY;
      
      // Start from cart position
      Offset prevPoint = Offset(
        ((cartX - 15.0).clamp(0.0, storeWidthMeters) / storeWidthMeters) * destWidth + offsetX,
        ((cartY - 30.0).clamp(0.0, storeHeightMeters) / storeHeightMeters) * destHeight + offsetY
      );
      
      for (var point in screenPath) {
        // Convert pixel coordinates back to meter coordinates
        final prevMeterX = ((prevPoint.dx - offsetX) / destWidth) * storeWidthMeters + 15.0;
        final prevMeterY = ((prevPoint.dy - offsetY) / destHeight) * storeHeightMeters + 30.0;
        final currentMeterX = ((point.dx - offsetX) / destWidth) * storeWidthMeters + 15.0;
        final currentMeterY = ((point.dy - offsetY) / destHeight) * storeHeightMeters + 30.0;
        
        // Calculate segment distance in meters
        final segmentDistance = sqrt(
          pow(currentMeterX - prevMeterX, 2) +
          pow(currentMeterY - prevMeterY, 2)
        );
        
        totalDistance += segmentDistance;
        prevPoint = point;
      }
      
      log.log('Route calculated with ${screenPath.length} points, total distance: ${totalDistance.toStringAsFixed(1)}m', level: LogLevel.info);
    } else {
      // If no path found, calculate direct distance
      final dx = productX - cartX;
      final dy = productY - cartY;
      totalDistance = sqrt(dx * dx + dy * dy);
      log.log('No path found, direct distance: ${totalDistance.toStringAsFixed(1)}m', level: LogLevel.warning);
    }
    
    // Update the UI with the new path
    if (mounted) {
      setState(() {
        _navigationPath = screenPath;
        _routeDistance = totalDistance;
        _isLoadingPath = false;
      });
    }
  } catch (e, stackTrace) {
    log.log('Error calculating navigation path: $e', level: LogLevel.error);
    log.log('Stack trace: $stackTrace', level: LogLevel.debug);
    
    if (mounted) {
      setState(() {
        _isLoadingPath = false;
        // Fallback to empty path, which will draw a dashed line
        _navigationPath = [];
        
        // Calculate direct distance as fallback
        final dx = productX - cartX;
        final dy = productY - cartY;
        _routeDistance = sqrt(dx * dx + dy * dy);
        
        // Show a snackbar with error
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Could not calculate optimal route. Showing direct path instead.'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _calculateNavigationPath(productX, productY),
            ),
          ),
        );
      });
    }
  }
}
Point<int> _findNearestWalkableCell(List<List<int>> grid, int startX, int startY) {
  final rows = grid.length;
  final cols = grid[0].length;
  
  // Starting from the center and spiraling outward
  int radius = 1;
  while (radius < max(rows, cols)) {
    // Check horizontal edges of the ring
    for (int x = startX - radius; x <= startX + radius; x++) {
      // Check top edge
      if (_isValidCell(x, startY - radius, rows, cols) && grid[startY - radius][x] == 0) {
        return Point(x, startY - radius);
      }
      // Check bottom edge
      if (_isValidCell(x, startY + radius, rows, cols) && grid[startY + radius][x] == 0) {
        return Point(x, startY + radius);
      }
    }
    
    // Check vertical edges of the ring
    for (int y = startY - radius + 1; y <= startY + radius - 1; y++) {
      // Check left edge
      if (_isValidCell(startX - radius, y, rows, cols) && grid[y][startX - radius] == 0) {
        return Point(startX - radius, y);
      }
      // Check right edge
      if (_isValidCell(startX + radius, y, rows, cols) && grid[y][startX + radius] == 0) {
        return Point(startX + radius, y);
      }
    }
    
    radius++;
  }
  
  // Fallback if no walkable cell found
  return Point(startX, startY);
}
double _calculateScreenToRealDistance(
  Offset point1, 
  Offset point2, 
  double destWidth, 
  double destHeight, 
  double offsetX, 
  double offsetY, 
  double storeWidthMeters, 
  double storeHeightMeters
) {
  // Convert screen coordinates back to meter coordinates
  final point1MeterX = ((point1.dx - offsetX) / destWidth) * storeWidthMeters + 15.0;
  final point1MeterY = ((point1.dy - offsetY) / destHeight) * storeHeightMeters + 30.0;
  final point2MeterX = ((point2.dx - offsetX) / destWidth) * storeWidthMeters + 15.0;
  final point2MeterY = ((point2.dy - offsetY) / destHeight) * storeHeightMeters + 30.0;
  
  // Calculate distance in meters
  return sqrt(
    pow(point2MeterX - point1MeterX, 2) +
    pow(point2MeterY - point1MeterY, 2)
  );
}
// Helper to check if cell is within grid bounds
bool _isValidCell(int x, int y, int rows, int cols) {
  return x >= 0 && x < cols && y >= 0 && y < rows;
}


  Widget _buildMapPopup() {
  final product = _currentMapProduct!;
  final productX = product['productX']?.toDouble() ?? 0.0;
  final productY = product['productY']?.toDouble() ?? 0.0;
  final aisle = product['aisle']?.toString() ?? 'Unknown';
  final shelf = product['shelve']?.toString() ?? 'Unknown';
  
  // Get latest cart position
  /*final cartPosition = widget.bluetoothService.cartPositions[cartSerialNumber];
  if (cartPosition != null && cartPosition.x > 0 && cartPosition.y > 0) {
    _lastKnownCartPosition = cartPosition;
  }*/

  return Positioned(
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    child: Stack(
      children: [
        // Dimmed background
        GestureDetector(
          onTap: () {
            _popupAnimationController.reverse().then((_) {
              if (mounted) {
                setState(() {
                  _showMapPopup = false;
                  _currentMapProduct = null;
                  _positionUpdateTimer?.cancel();
                });
              }
            });
          },
          child: Container(color: Colors.black.withOpacity(0.6)),
        ),
        
        // Map popup content
        Center(
          child: SlideTransition(
            position: _slideAnimation,
            child: ScaleTransition(
              scale: _scaleAnimation,
              child: FadeTransition(
                opacity: _opacityAnimation,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 1000,
                    height: 750,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header with product info
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16), 
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.blue.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${product['name']} Location',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Aisle: $aisle | Shelf: $shelf',
                                style: const TextStyle(
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        
                        // Map container
                        Expanded(
                          child: FutureBuilder<ui.Image?>(
                            future: _floorPlanFuture,
                            builder: (context, snapshot) {
                              if (snapshot.connectionState == ConnectionState.waiting) {
                                return Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(),
                                      const SizedBox(height: 16),
                                      const Text('Loading floor plan...'),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Product: (${productX.toStringAsFixed(1)}m, ${productY.toStringAsFixed(1)}m)',
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      if (cartX!=0 && cartY!=0)
                                        Text(
                                          'Cart: (${cartX.toStringAsFixed(1)}m, ${cartY.toStringAsFixed(1)}m)',
                                          style: const TextStyle(fontSize: 14),
                                        ),
                                    ],
                                  ),
                                );
                              }

                              if (snapshot.hasError || snapshot.data == null) {
                                return _buildFallbackMap(productX, productY, aisle, shelf);
                              }

                              return _buildFloorPlanMap(
                                      snapshot.data!,
                                      productX,
                                      productY,
                                      aisle,
                                      shelf,
                                      product['name'], // Pass the product name
                                    );
                            },
                          ),
                        ),
                        
                        // Legend and close button
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                          margin: const EdgeInsets.only(top: 8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _buildLegendItem(Colors.red, 'Product'),
                                  const SizedBox(width: 24),
                                  _buildLegendItem(Colors.blue, 'Your Cart'),
                                  const SizedBox(width: 24),
                                  _buildLegendItem(Colors.green, 'Navigation Route'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ElevatedButton(
                                    onPressed: () {
                                      _popupAnimationController.reverse().then((_) {
                                        if (mounted) {
                                          setState(() {
                                            _showMapPopup = false;
                                            _currentMapProduct = null;
                                            _positionUpdateTimer?.cancel();
                                          });
                                        }
                                      });
                                    },
                                    child: const Text('Close Map'),
                                  ),
                                  if (cartX > 0 && cartY > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 16),
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _calculateNavigationPath(productX, productY);
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.route, color: Colors.white),
                                            const SizedBox(width: 8),
                                            const Text(
                                              'Find Route',
                                              style: TextStyle(color: Colors.white),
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildFloorPlanMap(
    ui.Image floorPlanImage,
    double productX,
    double productY,
    String aisle,
    String shelf,
    String productName,
  ) {
    // Constants for store and image dimensions
    const double storeWidthMeters = 200.0;
    const double storeHeightMeters = 100.0;
    const double imageWidthPixels = 2000.0 * 0.683; // 1366 pixels
    const double imageHeightPixels = 1000.0 * 0.768; // 768 pixels

    // Calculate aspect ratio adjustments (matching FloorPlanPainter)
    const canvasWidth = 1000.0; // Approximate container width from _buildMapPopup
    const canvasHeight = 750.0; // Approximate container height
    final imageRatio = floorPlanImage.width / floorPlanImage.height;
    final canvasRatio = canvasWidth / canvasHeight;

    double destWidth, destHeight, offsetX, offsetY;
    if (canvasRatio > imageRatio) {
      // Canvas wider than image
      destHeight = canvasHeight;
      destWidth = destHeight * imageRatio;
      offsetX = (canvasWidth - destWidth) / 2;
      offsetY = 0;
    } else {
      // Canvas taller than image
      destWidth = canvasWidth;
      destHeight = destWidth / imageRatio;
      offsetX = 0;
      offsetY = (canvasHeight - destHeight) / 2;
    }

    // Convert meters to pixels, accounting for image scaling and offset
    double _convertX(double xMeters) {
      // Apply a calibration offset to account for the 5m discrepancy
      double calibratedX = xMeters - 15.0;
      
      // Clamp to ensure we stay within bounds even after adjustment
      double clampedX = calibratedX.clamp(0.0, storeWidthMeters);
      
      // Convert to pixels using the existing formula
      double pixelX = (clampedX / storeWidthMeters) * destWidth + offsetX;
      
      // Ensure it stays within the visible area
      return pixelX.clamp(20.0, canvasWidth - 20.0);
    }
    
    double _convertY(double yMeters) {
      // Apply a calibration offset to account for the 5m discrepancy
      double calibratedY = yMeters - 30.0;
      
      // Clamp to ensure we stay within bounds even after adjustment
      double clampedY = calibratedY.clamp(0.0, storeHeightMeters);
      
      // Convert to pixels using the existing formula
      double pixelY = (clampedY / storeHeightMeters) * destHeight + offsetY;
      
      // Ensure it stays within the visible area
      return pixelY.clamp(20.0, canvasHeight - 20.0);
    }

    // Validate product coordinates
    if (productX < 0 || productX > storeWidthMeters || productY < 0 || productY > storeHeightMeters) {
      log.log('Invalid product coordinates: ($productX, $productY)', level: LogLevel.error);
      return const Center(child: Text('Invalid product location'));
    }

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Stack(
        clipBehavior: Clip.none, // Prevent clipping of markers near edges
        children: [
          // Floor plan background
          Positioned.fill(
            child: CustomPaint(
              painter: FloorPlanPainter(floorPlanImage),
            ),
          ),

          // If loading path, show progress indicator
          if (_isLoadingPath)
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 16),
                    const Text(
                      'Calculating best route...',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),

          // Navigation path
          if (cartX > 0 && cartY > 0)
            CustomPaint(
              size: Size(canvasWidth, canvasHeight),
              painter: NavigationPathPainter(
                productPos: Offset(_convertX(productX), _convertY(productY)),
                cartPos: Offset(_convertX(cartX), _convertY(cartY)),
                pathPoints: _navigationPath,
                storeWidthMeters: storeWidthMeters,
                storeHeightMeters: storeHeightMeters,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                offsetX: offsetX,
                offsetY: offsetY,
              ),
            ),

          // Product marker
          Positioned(
            left: _convertX(productX) - 20,
            top: _convertY(productY) - 20,
            child: _buildMapMarker(
              icon: Icons.local_offer,
              color: Colors.red,
              label: '$productName\nShelf: $shelf',
            ),
          ),

          // Cart marker (if position is valid)
          if (cartX > 0 && cartY > 0)
            Positioned(
              left: _convertX(cartX) - 20,
              top: _convertY(cartY) - 20,
              child: _buildMapMarker(
                icon: Icons.shopping_cart,
                color: Colors.blue,
                label: 'Your Cart',
              ),
            ),
            
          // Display route distance if available
          if (_navigationPath.isNotEmpty && cartX > 0 && cartY > 0)
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.8),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.route, color: Colors.white, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      '${_routeDistance.toStringAsFixed(1)}m',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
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

  // Add this method to calculate the path distance
double _calculatePathDistance() {
  if (_navigationPath.isEmpty || cartX <= 0 || cartY <= 0) {
    return 0.0;
  }
  
  // Constants for store dimensions
  const double storeWidthMeters = 200.0;
  const double storeHeightMeters = 100.0;
  
  // Calculate canvas dimensions
  const canvasWidth = 1000.0;
  const canvasHeight = 750.0;
  
  // Calculate image ratio and canvas ratio for the destWidth and destHeight
  // This is an approximation since we don't have access to the actual floorPlanImage here
  const double aspectRatio = 16.0 / 9.0; // Assuming a typical aspect ratio
  final canvasRatio = canvasWidth / canvasHeight;
  
  double destWidth, destHeight, offsetX, offsetY;
  if (canvasRatio > aspectRatio) {
    // Canvas wider than image
    destHeight = canvasHeight;
    destWidth = destHeight * aspectRatio;
    offsetX = (canvasWidth - destWidth) / 2;
    offsetY = 0;
  } else {
    // Canvas taller than image
    destWidth = canvasWidth;
    destHeight = destWidth / aspectRatio;
    offsetX = 0;
    offsetY = (canvasHeight - destHeight) / 2;
  }
  
  // Convert canvas points back to meter coordinates
  List<Offset> meterPoints = [
    Offset(_convertCanvasToMeterX(cartX, destWidth, offsetX, storeWidthMeters), 
           _convertCanvasToMeterY(cartY, destHeight, offsetY, storeHeightMeters)),
  ];
  
  // Add all path points
  for (var point in _navigationPath) {
    meterPoints.add(
      Offset(_convertCanvasToMeterX(point.dx, destWidth, offsetX, storeWidthMeters),
             _convertCanvasToMeterY(point.dy, destHeight, offsetY, storeHeightMeters))
    );
  }
  
  // Calculate total distance
  double totalDistance = 0.0;
  for (int i = 0; i < meterPoints.length - 1; i++) {
    final dx = meterPoints[i+1].dx - meterPoints[i].dx;
    final dy = meterPoints[i+1].dy - meterPoints[i].dy;
    totalDistance += sqrt(dx * dx + dy * dy);
  }
  
  return totalDistance;
}

// Helper methods to convert canvas coordinates back to meter coordinates
double _convertCanvasToMeterX(double canvasX, double destWidth, double offsetX, double storeWidthMeters) {
  final normalizedX = (canvasX - offsetX) / destWidth;
  return normalizedX * storeWidthMeters;
}

double _convertCanvasToMeterY(double canvasY, double destHeight, double offsetY, double storeHeightMeters) {
  final normalizedY = (canvasY - offsetY) / destHeight;
  return normalizedY * storeHeightMeters;
}

Widget _buildFallbackMap(double productX, double productY, String aisle, String shelf) {
  return Container(
    width: double.infinity,
    height: double.infinity,
    decoration: BoxDecoration(
      color: Colors.grey[200],
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.grey.shade300),
    ),
    child: Stack(
      children: [
        // Grid background
        Positioned.fill(
          child: CustomPaint(
            painter: GridPainter(),
          ),
        ),

        // Product marker
        Positioned(
          left: (productX / 20) * 800 - 20,
          top: (productY / 10) * 600 - 20,
          child: _buildMapMarker(
            icon: Icons.local_offer,
            color: Colors.red,
            label: 'Aisle: $aisle\nShelf: $shelf',
          ),
        ),

        // Cart marker (if position is valid)
        if ( cartX>0 && cartY>0)
          Positioned(
            left: (cartX / 20) * 800 - 20,
            top: (cartY / 10) * 600 - 20,
            child: _buildMapMarker(
              icon: Icons.shopping_cart,
              color: Colors.blue,
              label: 'Your Cart',
            ),
          ),

        // Center message
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 48, color: Colors.grey.shade600),
              const SizedBox(height: 16),
              const Text(
                'Floor Plan Not Available',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Using coordinate grid (meters)',
                style: TextStyle(color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildMapMarker({
  required IconData icon,
  required Color color,
  String label = '',
}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withOpacity(0.8),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 5,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: Icon(
            icon,
            color: Colors.white,
            size: 24,
          ),
        ),
      ),
      if (label.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
        ),
    ],
  );
}

Widget _buildLegendItem(Color color, String label) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        label,
        style: const TextStyle(fontSize: 14),
      ),
    ],
  );
}


  Future<ui.Image?> _loadFloorPlanImage() async {
    try {
      final appDir = Directory.current.path;
      final String floorPlanPath = '$appDir/drovver/images/floor_plan.png';
      final file = File(floorPlanPath);

      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frameInfo = await codec.getNextFrame();
        log.log('Floor plan loaded successfully from $floorPlanPath', level: LogLevel.info);
        return frameInfo.image;
      } else {
        log.log('Floor plan not found at $floorPlanPath', level: LogLevel.error);
        return null;
      }
    } catch (e) {
      log.log('Error loading floor plan: $e', level: LogLevel.error);
      return null;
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
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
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
                fontSize: 18,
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
    return Container(
      width: 400,
      height: 220,
      margin: const EdgeInsets.all(16),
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
      child: _sliderMedia.isEmpty
          ? const Center(child: Text('No media available'))
          : PageView.builder(
              controller: _pageController,
              itemCount: _sliderMedia.length,
              onPageChanged: (index) {
                if (!mounted) return;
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
                            'Video error',
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                        ],
                      ),
                    );
                  }

                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Video(
                      controller: controller,
                      controls: NoVideoControls,
                      aspectRatio: 1366 / 720,
                      fit: BoxFit.cover,
                    ),
                  );
                } else {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(media['path']),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return Center(child: Icon(Icons.broken_image, size: 40));
                      },
                    ),
                  );
                }
              },
            ),
    );
  }

  void _handlePointerEvent(PointerEvent event) {
    if (_isDisposed || !mounted) return;
   
    _focusBarcodeField();
  }

  @override
  void dispose() {
  _searchController.removeListener(_onSearchChanged);
  _searchController.dispose();
  _weightPollingTimer?.cancel();
  //_unscannedDialogDebounce?.cancel();
 // _weightStabilizationTimer?.cancel();
  _stopWeightPolling();
  _weightValidationTimer?.cancel();
  _popupTimer?.cancel();
  _popupAnimationController.dispose();
  _barcodeController.dispose();
  _barcodeFocusNode.dispose();
  _dialogBarcodeFocusNode?.dispose();
  _isDisposed = true;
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
        log.log('Error disposing player: $e', level: LogLevel.error);
      }
    }
    _videoPlayers.clear();
    _videoControllers.clear();

    _isDisposed = true;
   

    if (_libcameraProcess != null) {
      _libcameraProcess!.kill(ProcessSignal.sigkill);
      _libcameraProcess = null;
    }
     // Clean up camera processes
    _libcameraProcess1?.kill(ProcessSignal.sigkill);
    _libcameraProcess2?.kill(ProcessSignal.sigkill);

    try {
      Process.runSync('killall', ['libcamera-vid']);
    } catch (e) {
      log.log('Error during killall: $e', level: LogLevel.error);
    }

    // Close sockets
    _udpSocket?.close();
    _udpSocket1?.close();
    _udpSocket2?.close();
    _switchTimer?.cancel();
    _timer?.cancel();
    super.dispose();
  }
//////////////////////////////////////////task bar //////////////////////////////////////
Timer? _debounce;
void _onSearchChanged() async {
  if (_isDisposed || !mounted) return;
  final query = _searchController.text.trim().toLowerCase();
  if (query.isEmpty) {
    setState(() {
      _searchResults = [];
    });
    return;
  }

  try {
    final allProducts = await dbHelper.getAllProducts();
    final filtered = allProducts.where((product) {
      final name = product['name']?.toString().toLowerCase() ?? '';
      final barcode = product['barcode']?.toString().toLowerCase() ?? '';
      return name.startsWith(query) || barcode.startsWith(query) ; // Changed from contains to startsWith
    }).toList();

    if (mounted) {
      setState(() {
        _searchResults = filtered;
      });
    }
  } catch (e) {
    log.log('Error searching products: $e', level: LogLevel.error);
  }
}

void _showSearchDialog() {
  if (_isSearchDialogOpen) return;
  setState(() {
    _isSearchDialogOpen = true;
    _showKeyboard = true; // Set keyboard to show initially
    _searchController.clear();
    _searchResults = [];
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
                    Navigator.pop(context); // Close bottom sheet
                    _showKeyboard = false; // Update flag directly
                    focusNode.requestFocus();
                  },
                  locale: Localizations.localeOf(context),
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
              log.log('Text changed: "${_searchController.text}"', level: LogLevel.debug);
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 300), () {
                _onSearchChanged();
                setDialogState(() {});
              });
            } catch (e, stackTrace) {
              log.log('Error in textChangeListener: $e\n$stackTrace', level: LogLevel.error);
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
                height: MediaQuery.of(context).size.height * 0.8,
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      focusNode: focusNode,
                      decoration: InputDecoration(
                        labelText: 'Search Products',
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: Colors.grey.shade50,
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onTap: () {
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
                                locale: Localizations.localeOf(context),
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
                          log.log('TextField onChanged: "$value"', level: LogLevel.debug);
                          _searchController.text = value;
                          _searchController.selection = TextSelection.fromPosition(
                            TextPosition(offset: value.length),
                          );
                        } catch (e, stackTrace) {
                          log.log('Error in onChanged: $e\n$stackTrace', level: LogLevel.error);
                        }
                      },
                      onSubmitted: (value) {
                        focusNode.requestFocus();

                      },
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          log.log('Product list tapped', level: LogLevel.debug);
                          focusNode.requestFocus();
                        },
                        child: _searchResults.isEmpty
                            ? const Center(child: Text('No products found', style: TextStyle(fontSize: 16)))
                            : GridView.builder(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: _calculateCrossAxisCount(context),
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  childAspectRatio: 0.77, // Adjusted for more content
                                ),
                                itemCount: _searchResults.length,
                                itemBuilder: (context, index) {
                                  try {
                                    final product = _searchResults[index];
                                    
                                    return GestureDetector(
                                      onTap: () {
                                        log.log('Product tapped: ${product['name']}', level: LogLevel.debug);
                                        if (product['plu'] == 1) {
                                         
                                          
                                          _showPluProductPopup(context, product);
                                        } else {
                                         
                                           
                                          _showNonPluProductInfoPopup(context, product);
                                        }
                                      },
                                      child: Card(
                                        elevation: 4,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                        child: Padding(
                                          padding: const EdgeInsets.all(8.0),
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.center,
                                            children: [
                                              // Product Image
                                              _buildProductImage(product['barcode'], product['image']),
                                              const SizedBox(height: 8),
                                              // Product Name
                                             Text(
                                                  (product['name'] ?? 'Unnamed').length > 20 
                                                    ? '${(product['name'] ?? 'Unnamed').substring(0, 20)}...' 
                                                    : (product['name'] ?? 'Unnamed'),
                                                  style: const TextStyle(
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              const SizedBox(height: 4),
                                               Row(
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                
                                              // Price
                                              Text(
                                                'Price: \$${product['price']?.toStringAsFixed(2) ?? 'N/A'}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  decoration: TextDecoration.lineThrough,
                                                  color: Colors.red,
                                                ),
                                              ),
                                              
                                              const SizedBox(width: 15),                                              // Final Price
                                              Text(
                                                _getPriceText(product),
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: product['final_price'] != null &&
                                                          product['final_price'] < product['price']
                                                      ? Colors.green
                                                      : Colors.black87,
                                                  ),
                                                
                                                 ),
                                                ]
                                               ),
                                              const SizedBox(height: 4),
                                              Row(
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                
                                                // Aisle and Shelve
                                                Text(
                                                  'Aisle: ${product['aisle'] ?? ''}',
                                                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                                                ),
                                                const SizedBox(width: 15),
                                                Text(
                                                  'Shelf: ${product['shelve'] ?? ''}',
                                                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                                                ),
                                                const SizedBox(width: 15),
                                                Text(
                                                  product['plu'] == 1
                                                    ? 'Plu No: ${product['barcode'].substring(0, 4) ?? ''}' 
                                                    : '',
                                                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                                                ),
                                        
                                              ]
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  } catch (e, stackTrace) {
                                    log.log('Error building GridView item: $e\n$stackTrace', level: LogLevel.error);
                                    return const SizedBox.shrink();
                                  }
                                },
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    setState(() {
                      _isSearchDialogOpen = false;
                      _showKeyboard = false;
                    });
                  },
                  child: const Text('Close'),
                ),
              ],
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
   
    //_stopWeightValidation();
    //_startWeightPolling();
    if (mounted) {
      setState(() {
        _isSearchDialogOpen = false;
        _showKeyboard = false;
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
    return "Price: \$${finalPrice.toStringAsFixed(2)+ ' each' ?? 'N/A'}";
  }else if(product['plu']==1 && product['perEachPLU']==0 ){
    String unit = mainglobals.weightUnitCode == 2 ? ' per lbs' : ' per kg';
    return 'Price: \$${finalPrice.toStringAsFixed(2)+ unit ?? 'N/A'}';
  }else if(product['plu']==0 && product['perEachPLU']==0 ){
    return 'Price: \$${finalPrice.toStringAsFixed(2) ?? 'N/A'}';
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
        log.log('Failed to load image at $imagePath: $error', level: LogLevel.error);
        return _buildPlaceholderImage(productName);
      },
    );
  } else {
    log.log('Image file not found at $imagePath', level: LogLevel.warning);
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
  // Cancel any existing popup timer
  _popupTimer?.cancel();
  _popupTimer = null;

  _cleanupWeightPolling();
  
  bool isStable = false;
  double quantityOrWeight = _currentWeight != null ? (_currentWeight! - _totalWeight) : 0.0;
  final productWeight = double.tryParse(product['mean_weight']?.toString() ?? '0.0') ?? 0.0;
  final List<double> measurementHistory = [];
  double finalPrice = (product['price'] ?? 0.0).toDouble();

  if(globals.customerInfo==null) {
    finalPrice = product['price']-product['discountPrice'];
  } else {
    finalPrice = product['price']-(product['discountPrice']+product['couponPrice']+product['loyaltyPrice']);
  }

  const int stabilityHistorySize = 5;
  const double stabilityThreshold = 0.01;
  Timer? weightPollingTimer;
  StateSetter? dialogSetState;
  bool isDialogMounted = true;

  setState(() {
    _isWeightPollingPaused = true;
    _currentScannedProduct = product;
  });

  final animationController = AnimationController(
    duration: const Duration(milliseconds: 300),
    vsync: Navigator.of(context),
  );

  final slideAnimation = Tween<Offset>(
    begin: const Offset(0, 0.3),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOutCubic,
  ));

  final scaleAnimation = Tween<double>(
    begin: 0.8,
    end: 1.0,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOutCubic,
  ));

  final opacityAnimation = Tween<double>(
    begin: 0.0,
    end: 1.0,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOut,
  ));

  final appDir = Directory.current.path;
  final image = "$appDir/drovver/images/products/${product['barcode']}.png";
  
  animationController.forward();

  weightPollingTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
    if (!isDialogMounted) return;
    try {
      final response = await http.get(Uri.parse('http://localhost:8001/weight'));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data.containsKey('weight')) {
          final rawMeasuredWeight = double.tryParse(data['weight']?.toString() ?? '0.0') ?? 0.0;
          
          measurementHistory.add(rawMeasuredWeight);
          if (measurementHistory.length > stabilityHistorySize) {
            measurementHistory.removeAt(0);
          }
          if (measurementHistory.length >= stabilityHistorySize) {
            double maxDiff = 0.0;
            for (int i = 1; i < measurementHistory.length; i++) {
              double diff = (measurementHistory[i] - measurementHistory[i - 1]).abs();
              maxDiff = max(maxDiff, diff);
            }
            
            double measuredWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
            measuredWeight = double.parse(measuredWeight.toStringAsFixed(3));
            quantityOrWeight = measuredWeight - _totalWeight;
            if(quantityOrWeight < 0) quantityOrWeight = 0;
            isStable = maxDiff < stabilityThreshold && quantityOrWeight>0.01;
            quantityOrWeight = double.parse(quantityOrWeight.toStringAsFixed(3));
            dialogSetState?.call(() {});
          }
        }
      }
    } catch (e) {
      log.log('Error fetching weight: $e', level: LogLevel.error);
    }
  });

  showDialog(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => WillPopScope(
      onWillPop: () async {
        isDialogMounted = false;
        weightPollingTimer?.cancel();
        _restoreWeightPolling();
        return true;
      },
      child: StatefulBuilder(
        builder: (dialogContext, setState) {
          dialogSetState = setState;
          bool isWeightValid = isStable && (quantityOrWeight - productWeight).abs() <= 0.005+0.000001;

          return Center(
            child: SlideTransition(
              position: slideAnimation,
              child: ScaleTransition(
                scale: scaleAnimation,
                child: FadeTransition(
                  opacity: opacityAnimation,
                  child: Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 500,
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(context).size.height * 0.9,
                      ),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.blue.withOpacity(0.7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Text(
                                product['name'] ?? 'Product Details',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            height: 200,
                            width: 200,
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
                              image:image != null && image.isNotEmpty
                                  ? DecorationImage(
                                      image: FileImage(File(image)),
                                      fit: BoxFit.cover,
                                    )
                                  : null,
                            ),
                            child: image == null || image.isEmpty
                                ? const Icon(Icons.image, size: 50, color: Colors.grey)
                                : null,
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              product['description']?.isNotEmpty == true
                                  ? product['description']
                                  : 'No description available',
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.grey.shade700,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 16),
                         Text(
                            'Weight: ${mainglobals.weightUnitCode == 2 ? WeightConverter.formatWeight(double.parse(quantityOrWeight.toStringAsFixed(3))) : quantityOrWeight.toStringAsFixed(3) + ' kg'} ${isStable ? '' : ' (Unstable)'}',
                            style: const TextStyle(fontSize: 16),
                          ),
                           const SizedBox(height: 16),
                                // Price display section
                                Column(
                                  children: [
                                    if (product['price'] != null && product['price'] != product['final_price'])
                                     Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: Colors.red.shade50,
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        child: Text(
                                          'Original: \$${product['price'].toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 16,
                                            decoration: TextDecoration.lineThrough,
                                            color: Colors.red.shade700,
                                          ),
                                        ),
                                      ),
                                        const SizedBox(height: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.green.shade50,
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                          child: Text(
                                            
                                                'Final  Price: \$${finalPrice.toStringAsFixed(2)}',
                                               
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.green.shade700,
                                            ),
                                          ),
                                        ),
                                      ]
                                    ),
                                  ],
                                ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor: Colors.blue.shade800, // Always active
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: () {
                                  isDialogMounted = false;
                                  animationController.reverse().then((_) {
                                    Navigator.pop(dialogContext);
                                    _startWeightPolling();
                                  });
                                },
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                 style: ElevatedButton.styleFrom(
                                      backgroundColor: isWeightValid ? Colors.blue.shade800 : Colors.grey,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                 ),
                                onPressed: isWeightValid
                                    ? () {
                                        final productToAdd = Map<String, dynamic>.from(product);
                                        productToAdd['quantity'] = 1.0;
                                        productToAdd['weight'] = quantityOrWeight;
                                        productToAdd['finalPrice'] = product['final_price'];
                                        productToAdd['total'] = product['final_price'];
                                        productToAdd['image'] = image;
                                        productToAdd['isPlu'] = false;
                                        if(globals.customerInfo==null)
                                        {
                                          productToAdd['couponPrice'] = 0.0;
                                          productToAdd['loyaltyPrice'] = 0.0;
                                        } else
                                        {
                                          productToAdd['couponPrice'] = product['couponPrice'];
                                          productToAdd['loyaltyPrice'] = product['loyaltyPrice'];
                                        } 
                                        _addProduct(productToAdd,product);
                                        isDialogMounted = false;
                                        animationController.reverse().then((_) {
                                          Navigator.pop(dialogContext);
                                          Navigator.pop(dialogContext);
                                          _barcodeFocusNode.requestFocus();
                                        });
                                      }
                                    : null,
                                child: const Text('Add to List'),
                              ),
                               
                            ],
                          ),
                          const SizedBox(height: 16),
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
                                            'Nutrition Information',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      _buildNutritionRowImproved(
                                        'Calories',
                                        product['calories']?.toString() ?? 'N/A',
                                        Icons.local_fire_department,
                                        Colors.orange,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Protein',
                                        product['protein']?.toString() ?? 'N/A',
                                        Icons.fitness_center,
                                        Colors.blue,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Carbohydrates',
                                        product['carbohydrates']?.toString() ?? 'N/A',
                                        Icons.bakery_dining,
                                        Colors.amber,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Sugar',
                                        product['sugar']?.toString() ?? 'N/A',
                                        Icons.cake,
                                        Colors.red,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Fat',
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
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  ).whenComplete(() {
    isDialogMounted = false;
    weightPollingTimer?.cancel();
    animationController.dispose();
    _restoreWeightPolling();
  });
}
// Create a single method to handle weight polling cleanup
void _cleanupWeightPolling() {
  // Cancel existing timer
  _stopWeightValidation();
  _weightPollingTimer?.cancel();
  _weightPollingTimer = null;
  _popupTimer?.cancel();
  _popupTimer = null;
  // Update state
  setState(() {
    _isWeightPollingPaused = true;
  });
  
  // Log the cleanup
  log.log('Weight polling cleaned up', level: LogLevel.debug);
}

void _restoreWeightPolling() {
  // Ensure any existing timers are cancelled
  _weightPollingTimer?.cancel();
  _weightPollingTimer = null;
  _popupTimer?.cancel();
  _popupTimer = null;
  // Start new polling
  _startWeightPolling();
  
  // Update state
  setState(() {
    _isWeightPollingPaused = false;
    _currentScannedProduct = null;
  });
  
  // Log the restoration
  log.log('Weight polling restored', level: LogLevel.debug);
}

void _showPluProductPopup(BuildContext context, Map<String, dynamic> product) {
  // Cancel any existing popup timer
  _popupTimer?.cancel();
  _popupTimer = null;

  _cleanupWeightPolling();
  bool isStable = false;
  final isPerEach = product['perEachPLU'] == 1;
  double quantityplu=1.0;
  double quantityOrWeight = isPerEach ? 1.0 : (_currentWeight != null ? (_currentWeight! - _totalWeight) : 0.0);
  double finalPrice = (product['final_price'] ?? 0.0).toDouble();
  if(globals.customerInfo==null)
  {
    finalPrice = product['price']-product['discountPrice'];
  }else
  {
    finalPrice = product['price']-(product['discountPrice']+product['couponPrice']+product['loyaltyPrice']);
  }
 // double finalPrice = (product['price'] ?? 0.0).toDouble()-;
  bool useLoadCell = !isPerEach; // Default to load cell for per kg
  final List<double> measurementHistory = [];
  const int stabilityHistorySize = 5; // Adjust as needed
  const double stabilityThreshold = 0.01; // Adjust as needed
  
  Timer? weightPollingTimer;
  StateSetter? dialogSetState; // Store StateSetter for Timer access
  bool isDialogMounted = true; // Track dialog mounted state

  //bool isProductInCart = _products.any((item) => item['barcode'] == product['barcode']);
  // Pause weight polling
  setState(() {
    _isWeightPollingPaused = true;
    _currentScannedProduct = product; // Set product for rendering
  });

  // Initialize animation controller
  final animationController = AnimationController(
    duration: const Duration(milliseconds: 300),
    vsync: Navigator.of(context),
  );

  final slideAnimation = Tween<Offset>(
    begin: const Offset(0, 0.3),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOutCubic,
  ));

  final scaleAnimation = Tween<double>(
    begin: 0.8,
    end: 1.0,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOutCubic,
  ));

  final opacityAnimation = Tween<double>(
    begin: 0.0,
    end: 1.0,
  ).animate(CurvedAnimation(
    parent: animationController,
    curve: Curves.easeOut,
  ));

  // Start animation
  animationController.forward();
  final appDir = Directory.current.path;
  final image = "$appDir/drovver/images/products/${product['barcode']}.png";
  // Start polling weight for perEachPLU=0
  //if (!isPerEach && useLoadCell) {
  // Show dialog if product is already in cart
  /*if (isProductInCart) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Product Already in Cart'),
          content: const Text(
            'This product is already in the cart. Please remove it from the cart before adding it again.',
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext); // Close the dialog
                Navigator.pop(context); // Close the product popup
                _startWeightPolling();
              },
              child: const Text('OK'),
            ),
          ],
        ),
      );
    });
  }*/
   // if (!isProductInCart) {
    weightPollingTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      if (!isDialogMounted /*|| !useLoadCell*/) return; // Stop if dialog is closed or manual entry is enabled
      try {
        final response = await http.get(Uri.parse('http://localhost:8001/weight'));
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data.containsKey('weight')) {
            final rawMeasuredWeight = double.tryParse(data['weight']?.toString() ?? '0.0') ?? 0.0;
            measurementHistory.add(rawMeasuredWeight);
            if (measurementHistory.length > stabilityHistorySize) {
              measurementHistory.removeAt(0);
            }
            if (measurementHistory.length >= stabilityHistorySize) {
              double maxDiff = 0.0;
              for (int i = 1; i < measurementHistory.length; i++) {
                double diff = (measurementHistory[i] - measurementHistory[i - 1]).abs();
                maxDiff = max(maxDiff, diff);
              }
              
              double measuredWeight = measurementHistory.reduce((a, b) => a + b) / measurementHistory.length;
              measuredWeight = double.parse(measuredWeight.toStringAsFixed(3));
              quantityOrWeight = measuredWeight - _totalWeight;
               if(quantityOrWeight<0) quantityOrWeight=0;
              isStable = maxDiff < stabilityThreshold && quantityOrWeight>0.01;
              // Update dialog state safely
              dialogSetState?.call(() {}); // Use null-aware call
            }
          }
        }
      } catch (e) {
        log.log('Error fetching weight: $e', level: LogLevel.error);
      }
    });
  // }
  //if (isProductInCart) return;
  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withOpacity(0.6),
    builder: (dialogContext) => StatefulBuilder(
    builder: (dialogContext, setState) {
        // Store StateSetter for Timer
        dialogSetState = setState;
        // Calculate total price dynamically
        double totalPrice;
        if(!isPerEach)
           totalPrice = quantityOrWeight * finalPrice;
        else
           totalPrice = quantityplu * finalPrice;  

        
        return Center(
                child: SlideTransition(
                  position: slideAnimation,
                  child: ScaleTransition(
                    scale: scaleAnimation,
                    child: FadeTransition(
                      opacity: opacityAnimation,
                      child: Material(
                        elevation: 8,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 500,
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.of(context).size.height * 0.9,
                          ),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(0.7),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      product['name'] ?? 'Product Details',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  height: 200,
                                  width: 200,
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
                                      ? const Icon(Icons.image, size: 50, color: Colors.grey)
                                      : null,
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    product['description']?.isNotEmpty == true
                                        ? product['description']
                                        : 'No description available',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: Colors.grey.shade700,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                if (isPerEach) ...[
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.remove),
                                        onPressed: () {
                                          setState(() {
                                            if (quantityplu > 1) {
                                              quantityplu -= 1;
                                            }
                                          });
                                        },
                                      ),
                                      NumberPicker(
                                        value: quantityplu.toInt(),
                                        minValue: 1,
                                        maxValue: 100,
                                        onChanged: (value) {
                                          setState(() {
                                            quantityplu = value.toDouble();
                                          });
                                        },
                                        textStyle: const TextStyle(fontSize: 13),
                                        selectedTextStyle: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue,
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.add),
                                        onPressed: () {
                                          setState(() {
                                            if (quantityplu < 100) {
                                              quantityplu += 1;
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ] else ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Weight: ${mainglobals.weightUnitCode == 2 ? WeightConverter.formatWeight(double.parse(quantityOrWeight.toStringAsFixed(3))) : quantityOrWeight.toStringAsFixed(3) + ' kg'} ${isStable ? '' : ' (Unstable)'}',
                                          style: const TextStyle(fontSize: 16),
                                        ),
                                      ),
                                      IconButton(
                                        icon: Icon(useLoadCell ? Icons.sensors : Icons.edit),
                                        onPressed: () {
                                          /*setState(() {
                                            useLoadCell = !useLoadCell;
                                            if (useLoadCell) {
                                              quantityOrWeight = _currentWeight != null ? (_currentWeight! - _totalWeight) : 0.0;
                                            }
                                          });*/
                                        },
                                        //tooltip: useLoadCell ? 'Enter manually' : 'Use load cell',
                                      ),
                                    ],
                                  ),
                                  if (!useLoadCell)
                                    TextField(
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: mainglobals.weightUnitCode == 2 ? 'Weight (lbs)' : 'Weight (kg)',
                                        border: const OutlineInputBorder(),
                                        filled: true,
                                        fillColor: Colors.grey.shade50,
                                      ),
                                      onChanged: (value) {
                                        try {
                                          setState(() {
                                            quantityOrWeight = double.tryParse(value) ?? 0.0;
                                          });
                                        } catch (e) {
                                          log.log('Error parsing weight: $e', level: LogLevel.error);
                                        }
                                      },
                                    ),
                                ],
                                const SizedBox(height: 16),
                                // Price display section
                                Column(
                                  children: [
                                    if (product['price'] != null && product['price'] != product['final_price'])
                                     Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: Colors.red.shade50,
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        child: Text(
                                          'Original: \$${product['price'].toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 16,
                                            decoration: TextDecoration.lineThrough,
                                            color: Colors.red.shade700,
                                          ),
                                        ),
                                      ),
                                        const SizedBox(height: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.green.shade50,
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                          child: Text(
                                            isPerEach
                                              ? 'Price: \$${finalPrice.toStringAsFixed(2)} each'
                                              : 'Price: \$${finalPrice.toStringAsFixed(2)} ${mainglobals.weightUnitCode == 2 ? 'per lbs' : 'per kg'}',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.green.shade700,
                                            ),
                                          ),
                                        ),
                                      ]
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.blue.shade50,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        'Total: \$${totalPrice.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue.shade700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                
                                const SizedBox(height: 16),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    TextButton(
                                        style: TextButton.styleFrom(
                                        backgroundColor: Colors.blue.shade800, // Always active
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        ),
                                      ),
                                      onPressed: () {
                                        isDialogMounted = false; // Mark dialog as unmounted
                                        animationController.reverse().then((_) {
                                          Navigator.pop(dialogContext);
                                          _startWeightPolling();
                                        });
                                      },
                                      child: const Text('Cancel'),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                      backgroundColor: quantityplu > 0 && isStable && quantityOrWeight>0 ? Colors.blue.shade800 : Colors.grey,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                      onPressed:  quantityplu > 0 && isStable && quantityOrWeight>0
                                          ? () {
                                              final productToAdd = Map<String, dynamic>.from(product);
                                              productToAdd['quantity'] = 1.0;
                                              productToAdd['weight'] =  quantityOrWeight;
                                              productToAdd['finalPrice'] = finalPrice;
                                              productToAdd['total'] = totalPrice;
                                              couponPriceOrigin = product['couponPrice'];
                                              if(globals.customerInfo==null)
                                              {
                                                productToAdd['couponPrice'] = 0.0;
                                                productToAdd['loyaltyPrice'] = 0.0;
                                              } else
                                              {
                                                productToAdd['couponPrice'] = product['couponPrice'];
                                                productToAdd['loyaltyPrice'] = product['loyaltyPrice'];
                                              } 
                                              
                                              productToAdd['image'] = image;
                                              productToAdd['isPlu'] = true;

                                              productToAdd['isPerEach'] = isPerEach;
                                              productToAdd['quantityplu'] = quantityplu;
                                              _addProduct(productToAdd,product);
                                              isDialogMounted = false; // Mark dialog as unmounted
                                              animationController.reverse().then((_) {
                                                Navigator.pop(dialogContext);
                                                Navigator.pop(dialogContext);
                                                _barcodeFocusNode.requestFocus();
                                              });
                                            }
                                          : null,
                                      child: const Text('Add to List'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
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
                                            'Nutrition Information',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      _buildNutritionRowImproved(
                                        'Calories',
                                        product['calories']?.toString() ?? 'N/A',
                                        Icons.local_fire_department,
                                        Colors.orange,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Protein',
                                        product['protein']?.toString() ?? 'N/A',
                                        Icons.fitness_center,
                                        Colors.blue,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Carbohydrates',
                                        product['carbohydrates']?.toString() ?? 'N/A',
                                        Icons.bakery_dining,
                                        Colors.amber,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Sugar',
                                        product['sugar']?.toString() ?? 'N/A',
                                        Icons.cake,
                                        Colors.red,
                                      ),
                                      _buildNutritionRowImproved(
                                        'Fat',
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
                      ),
                    ),
                  ),
                ),
              );
            
      },
    ),
  ).whenComplete(() {
    isDialogMounted = false; // Ensure no updates after dialog closes
    weightPollingTimer?.cancel();
    animationController.dispose();
   _restoreWeightPolling();
  });
}
////////////////////////////////////////////////////loyalty section//////////////////////////////

void showCustomCustomerInfoDialog(BuildContext context, Function()? resetInactivityTimer) {
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54, // Dark overlay for emphasis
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
        backgroundColor: Colors.transparent, // Transparent to use custom container
        elevation: 0,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.35, // 85% of screen width // Fixed max width for compact dialog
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
                  const Icon(
                    Icons.person_outline,
                    color: Colors.white,
                    size: 30,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)?.translate('customer_information') ?? 'Customer Information',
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
              // Customer details
              _buildInfoRow(
                'Name',
                globals.customerInfo?['name'] ?? 'N/A',
              ),
              const SizedBox(height: 12),
              _buildInfoRow(
                'Last Name',
                globals.customerInfo?['lastName'] ?? 'N/A',
              ),
              const SizedBox(height: 12),
              _buildInfoRow(
                'Phone Number',
                globals.customerInfo?['cellNo'] ?? 'N/A',
              ),
              const SizedBox(height: 20),
              // Close button
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    resetInactivityTimer?.call();
                    debugPrint('Inactivity timer reset due to dialog close'); // Replaced log.log with debugPrint
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white, // White button for contrast
                    foregroundColor: Colors.blue.shade900, // Text/icon color
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                    shadowColor: Colors.black.withOpacity(0.3),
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
        ),
      );
    },
  );
}

// Helper method to build info rows
Widget _buildInfoRow(String label, String value) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.white70,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 16,
          color: Colors.white,
          fontWeight: FontWeight.w400,
        ),
      ),
    ],
  );
}
void _showCustomerInfoDialog() {
  if (globals.customerInfo == null) return;
  showCustomCustomerInfoDialog(context,widget.resetInactivityTimer);
  
}


Future<Map<String, dynamic>?> _promptForCustomerInfo(BuildContext context, bool checkfix) async {
  final cellNoController = TextEditingController();
  final cellNoFocusNode = FocusNode();
  bool keyboardVisible = true; // Show keyboard by default

  // Trigger barcode scanning
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      setState(() {
        _isLoyaltyScanMode = true; // Set flag for loyalty scan
      });
      _focusBarcodeField(); // Trigger barcode scanning
      log.log('Barcode scanner activated for loyalty code', level: LogLevel.debug);
    }
  });

  return showGeneralDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: checkfix,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54, // Dark overlay for emphasis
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
        backgroundColor: Colors.transparent, // Transparent to use custom container
        elevation: 0,
        child: StatefulBuilder(
          builder: (dialogContext, setState) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                cellNoFocusNode.requestFocus();
                log.log('Focus requested on cell number text field', level: LogLevel.debug);
              }
            });

            return Container(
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
                      const Icon(
                        Icons.phone_outlined,
                        color: Colors.white,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context)?.translate('customer_information') ?? 'Customer Information',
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
                  // Cell number input
                  TextField(
                    controller: cellNoController,
                    focusNode: cellNoFocusNode,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)?.translate('cell_information') ?? 'Cell Number',
                      hintText: AppLocalizations.of(context)?.translate('enter_your_cell_number') ?? 'Enter your cell number',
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
                    readOnly: true,
                    onTap: () {
                      setState(() {
                        keyboardVisible = true;
                      });
                      widget.resetInactivityTimer?.call();
                      log.log('Inactivity timer reset due to cell number field tap', level: LogLevel.debug);
                    },
                  ),
                  const SizedBox(height: 16),
                  // Custom numeric keyboard
                  if (keyboardVisible) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: CustomNumericKeyboard(
                        controller: cellNoController,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  // Actions
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          setState(() {
                            _isLoyaltyScanMode = false;
                          });
                          widget.resetInactivityTimer?.call();
                          log.log('Inactivity timer reset due to dialog cancel', level: LogLevel.debug);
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
                      const SizedBox(width: 16),
                      ElevatedButton(
                        onPressed: () async {
                          final cellNo = cellNoController.text.trim();
                          if (cellNo.isEmpty) {
                            _playAudio('please_enter_cell_number_audio');
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  AppLocalizations.of(context)?.translate('please_enter_cell_number') ?? 'Please enter cell number',
                                ),
                              ),
                            );
                            return;
                          }
                          final customer = await widget.apiService.fetchCustomer(cellNo: cellNo);
                          if (customer != null) {
                            setState(() {
                              _isLoyaltyScanMode = false;
                            });
                            globals.customerInfo = customer; // Update global customerInfo
                            Navigator.pop(dialogContext, customer);
                          } else {
                            _playAudio('customer_not_found_audio');
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  AppLocalizations.of(context)?.translate('customer_not_found') ?? 'Customer not found',
                                ),
                              ),
                            );
                          }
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
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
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
      log.log('Error fetching offer products: $e', level: LogLevel.error);
    }
  }

 
/////////////////
@override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_isDisposed && mounted) {
            setState(() => _isLayoutComplete = true);
          }
        });
       return GestureDetector(
        onTap: () {
          if (!_isDisposed && mounted) {
            // Reset inactivity timer
            widget.resetInactivityTimer?.call();
            log.log('Inactivity timer reset due to screen tap', level: LogLevel.debug);

            // Existing focus logic
            if (_isRemovalDialogShowing && _dialogBarcodeFocusNode != null) {
             
               if (!_dialogBarcodeFocusNode.hasFocus) {  
                  _dialogBarcodeFocusNode.requestFocus(); // Focus dialog text field
               }
            } else {
              _focusBarcodeField(); // Focus main barcode field
            }
          }
        },
        // Optionally capture other touch events like drags
        onPanDown: (_) {
          if (!_isDisposed && mounted) {
            widget.resetInactivityTimer?.call();
            log.log('Inactivity timer reset due to screen pan', level: LogLevel.debug);

            if (_isRemovalDialogShowing && _dialogBarcodeFocusNode != null) {
             
               if (!_dialogBarcodeFocusNode.hasFocus) {  
                  _dialogBarcodeFocusNode.requestFocus(); // Focus dialog text field
               }
            } else {
              _focusBarcodeField(); // Focus main barcode field
            }
          }
          
        },
        behavior: HitTestBehavior.opaque, // Detect touches in empty areas
          child: Scaffold(
            key: _scaffoldKey,
            body: SafeArea(
              child: Column(
                children: [
                  // Taskbar with Icons
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    color: Colors.blue.shade700,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ElevatedButton(
                          onPressed: () {
                            print('Home button pressed');
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.blue.shade700,
                            padding: const EdgeInsets.all(12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Icon(Icons.home, size: 24),
                        ),
                        ElevatedButton(
                          onPressed: _showSearchDialog,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.blue.shade700,
                            padding: const EdgeInsets.all(12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Icon(Icons.search, size: 24),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            widget.resetInactivityTimer?.call();
                            log.log('Profile button pressed', level: LogLevel.debug);
                            if (globals.customerInfo != null) {
                              _showCustomerInfoDialog();
                            } else {
                              _promptForCustomerInfo(context, false).then((customer) {
                                if (customer != null && mounted) {
                                  setState(() {
                                    globals.customerInfo = customer;
                                    _recalculateProductPrices();
                                    _updateTotal();
                                  });
                                  _showCustomerInfoDialog();
                                }
                              });
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.blue.shade700,
                            padding: const EdgeInsets.all(12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Icon(Icons.person, size: 24),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            print('Settings button pressed');
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.blue.shade700,
                            padding: const EdgeInsets.all(12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Icon(Icons.settings, size: 24),
                        ),
                      ],
                    ),
                  ),
                  // Rest of the UI (unchanged)
                  Expanded(
                    child: Stack(
                      children: [
                        Container(
                          decoration: const BoxDecoration(
                            image: DecorationImage(
                              image: AssetImage('images/SplashBackground.png'),
                              fit: BoxFit.cover,
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 400,
                                child: Column(
                                  children: [
                                  Expanded(
                                      child: Container(
                                        margin: const EdgeInsets.all(16),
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
                                                color: const Color(0xFF2196F3).withOpacity(0.7),
                                                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                              ),
                                              child: const Center(
                                                child: Text(
                                                  'Daily Offers',
                                                  style: TextStyle(
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: _offerProducts.isEmpty
                                                  ? const Center(child: Text('No offers available'))
                                                  : ListView.builder(
                                                      itemCount: _offerProducts.length,
                                                      itemBuilder: (context, index) {
                                                        final product = _offerProducts[index];
                                                        final image = product['image'];
                                                        return Card(
                                                          margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
                                                          elevation: 2,
                                                          child: ListTile(
                                                            leading: image != null && image.isNotEmpty
                                                                ? Container(
                                                                    width: 50,
                                                                    height: 50,
                                                                    decoration: BoxDecoration(
                                                                      borderRadius: BorderRadius.circular(8),
                                                                      image: DecorationImage(
                                                                        image: FileImage(File(image)),
                                                                        fit: BoxFit.cover,
                                                                      ),
                                                                    ),
                                                                  )
                                                                : Container(
                                                                    width: 50,
                                                                    height: 50,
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
                                                            title: Text(product['name'] ?? 'Unnamed Product'),
                                                            subtitle: Text(
                                                              '\$${product['final_price']?.toStringAsFixed(2) ?? '0.00'}',
                                                            ),
                                                            trailing: Row(
                                                              mainAxisSize: MainAxisSize.min,
                                                              children: [
                                                                IconButton(
                                                                  icon: const Icon(Icons.map_rounded),
                                                                  onPressed: () => _showMapPopupDialog(product),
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
                                    
                                    _buildSpecialOffersSlider(),
                                    Container( 
                                      width: 400,
                                      height: 220,
                                      margin: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.7),
                                        borderRadius: BorderRadius.circular(12),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.5),
                                            blurRadius: 10,
                                            offset: const Offset(4, 4),
                                          ),
                                        ],
                                      ),
                                      child: Stack(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(12.0),
                                            child: _currentFrame1 != null
                                                ? Image.memory(
                                                    _currentFrame1!,
                                                    gaplessPlayback: true,
                                                    width: 400,
                                                    height: 220,
                                                    fit: BoxFit.cover,
                                                  )
                                                : _isStreaming
                                                    ? const Center(child: CircularProgressIndicator())
                                                    : const Center(
                                                        child: Text(
                                                          'No stream available (Camera 1)',
                                                          style: TextStyle(color: Colors.white),
                                                        ),
                                                      ),
                                          ),
                                          Positioned(
                                            top: 10,
                                            right: 10,
                                            child: Container(
                                              width: 100,
                                              height: 80,
                                              decoration: BoxDecoration(
                                                border: Border.all(color: Colors.white, width: 2),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(6.0),
                                                child: _currentFrame2 != null
                                                    ? Image.memory(
                                                        _currentFrame2!,
                                                        gaplessPlayback: true,
                                                        width: 60,
                                                        height: 40,
                                                        fit: BoxFit.cover,
                                                      )
                                                    : _isStreaming
                                                        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                                                        : const Center(
                                                            child: Text(
                                                              'No stream (Cam 2)',
                                                              style: TextStyle(color: Colors.white, fontSize: 10),
                                                            ),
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
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.all(16),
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
                                            const Expanded(
                                              flex: 2,
                                              child: Text(
                                                'Discount',
                                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                            const Expanded(
                                              flex: 2,
                                              child: Text(
                                                'Coupon',
                                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                            const Expanded(
                                              flex: 2,
                                              child: Text(
                                                'Loyalty',
                                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                            const Expanded(
                                              flex: 2,
                                              child: Text(
                                                'QTY',
                                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Text(
                                                'Total: \$${_total.toStringAsFixed(2)}',
                                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                                textAlign: TextAlign.right,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: _products.isEmpty
                                            ? const Center(
                                                child: Text(
                                                  'Your cart is empty',
                                                  style: TextStyle(fontSize: 18),
                                                ),
                                              )
                                            : ListView.builder(
                                                itemCount: _products.length,
                                                itemBuilder: (context, index) {
                                                  final product = _products[_products.length - 1 - index];
                                                  final price = product['price'] ?? 0.0;
                                                  bool isPlu = product['isPlu'] ?? false;
                                                  bool isPerEach = product['isPerEach'] ?? false;
                                                  final tax = product['tax'] ?? 0;
                                                  final image = product['image'];
                                                  double discount = product['discountPrice'] ?? 0.0;
                                                  double coupon = product['couponPrice'] ?? 0.0;
                                                  double loyalty = product['loyaltyPrice'] ?? 0.0;
                                                  double totalplu = product['total'] ?? 0.0;
                                                  final finalPricePlu= product['finalPricePlu'] ?? 0.0;
                                                  if (globals.customerInfo == null) {
                                                    coupon = product['couponPrice'] ?? 0.0; // Preserve barcode coupons
                                                    loyalty = 0.0;
                                                  }
                                                  double finalPrice = _calculateFinalPrice(totalplu,price, discount, coupon, loyalty, isPlu, isPerEach);
                                                  product['finalPrice'] = finalPrice;
                                                  product['couponPrice'] = coupon;
                                                  product['loyaltyPrice'] = loyalty;
                                                  int quantity = product['quantity'] ?? 1;
                                                  final total = finalPrice * quantity;

                                                  return Card(
                                                    margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
                                                    elevation: 2,
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                                      child: Row(
                                                        crossAxisAlignment: CrossAxisAlignment.center,
                                                        children: [
                                                          // Image
                                                          image != null && image.isNotEmpty
                                                              ? Container(
                                                                  width: 50,
                                                                  height: 50,
                                                                  decoration: BoxDecoration(
                                                                    borderRadius: BorderRadius.circular(8),
                                                                    image: DecorationImage(
                                                                      image: FileImage(File(image)),
                                                                      fit: BoxFit.cover,
                                                                    ),
                                                                  ),
                                                                )
                                                              : Container(
                                                                  width: 50,
                                                                  height: 50,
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
                                                            flex: 3,
                                                            child: Column(
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              mainAxisAlignment: MainAxisAlignment.center,
                                                              children: [
                                                                Text(
                                                                  product['name'] ?? 'Unnamed Product',
                                                                  style: const TextStyle(fontSize: 16),
                                                                ),
                                                                Text(
                                                                  '\$${price.toStringAsFixed(2)}',
                                                                  style: const TextStyle(
                                                                    decoration: TextDecoration.lineThrough,
                                                                    color: Colors.red,
                                                                    fontSize: 14,
                                                                  ),
                                                                ),
                                                                Row(
                                                                  children: [
                                                                    Text(
                                                                       _getFinalPrice(finalPrice,finalPricePlu, isPlu, isPerEach),
                                                                       style: const TextStyle(fontSize: 14),
                                                                    ),
                                                                    if (tax == 1)
                                                                      const Padding(
                                                                        padding: EdgeInsets.only(left: 4.0),
                                                                        child: Text('(A)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                                                      ),
                                                                  ],
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                          // Discount
                                                          Expanded(
                                                            flex: 2,
                                                            child: Text(
                                                              '\$${discount.toStringAsFixed(2)}',
                                                              style: const TextStyle(fontSize: 16),
                                                              textAlign: TextAlign.center,
                                                            ),
                                                          ),
                                                          // Coupon
                                                         // Inside the ListView.builder for _products
                                                          Expanded(
                                                              flex: 2,
                                                              child: GestureDetector(
                                                                onTap: () {
                                                                  if (!_isDisposed && mounted) {
                                                                    widget.resetInactivityTimer?.call();
                                                                    log.log('Coupon icon tapped for ${product['name']}', level: LogLevel.debug);
                                                                    _promptForCouponBarcode(context, product).then((couponPrice) {
                                                                      if (couponPrice != null && mounted) {
                                                                        setState(() {
                                                                          product['couponPrice'] = couponPrice;
                                                                          // Recalculate final price and total
                                                                          final price = product['price'] ?? 0.0;
                                                                          final discount = product['discountPrice'] ?? 0.0;
                                                                          final loyalty = product['loyaltyPrice'] ?? 0.0;
                                                                          final isPlu = product['isPlu'] ?? false;
                                                                          final isPerEach = product['isPerEach'] ?? false;
                                                                          final totalplu = product['total'] ?? 0.0;
                                                                          product['finalPrice'] = _calculateFinalPrice(totalplu, price, discount, couponPrice, loyalty, isPlu, isPerEach);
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
                                                                          fontSize:  (product['couponPrice'] ?? 0.0) == 0.0 ? 14 : 16,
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
                                                              ' \$${loyalty.toStringAsFixed(2)}',
                                                              style: const TextStyle(fontSize: 16),
                                                              textAlign: TextAlign.center,
                                                            ),
                                                          ),
                                                          // Quantity
                                                          Expanded(
                                                            flex: 2,
                                                            child: Text(
                                                              _getDisplayText(product, isPlu, isPerEach),
                                                              style: const TextStyle(fontSize: 16),
                                                              textAlign: TextAlign.center,
                                                            ),
                                                          ),
                                                          // Total
                                                          Expanded(
                                                            flex: 2,
                                                            child: Text(
                                                              '\$${total.toStringAsFixed(2)}',
                                                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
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
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(16),
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: _totalWeight >= 40.0 ? Colors.red : Colors.blue,
                                            padding: const EdgeInsets.symmetric(vertical: 15),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                          ),
                                          onPressed: _totalWeight >= 40.0 ? null : _handleCheckout,
                                          child: const Text(
                                            'Checkout',
                                            style: TextStyle(fontSize: 18, color: Colors.white),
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
        );
      },
    );
  }
Future<double?> _promptForCouponBarcode(BuildContext context, Map<String, dynamic> product) async {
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

              return Container(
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
                        const Icon(
                          Icons.qr_code_scanner,
                          color: Colors.white,
                          size: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)?.translate('enter_coupon_barcode') ??
                                'Enter Coupon Barcode for ${product['name'] ?? 'Product'}',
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
                    TextField(
                      controller: barcodeController,
                      focusNode: barcodeFocusNode,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)?.translate('barcode') ?? 'Barcode',
                        hintText: AppLocalizations.of(context)?.translate('enter_barcode') ?? 'Scan or enter barcode',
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
                        setState(() {
                          keyboardVisible = true;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    // Custom numeric keyboard
                    if (keyboardVisible) ...[
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: CustomNumericKeyboard(
                          controller: barcodeController,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    // Actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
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
                        const SizedBox(width: 16),
                        ElevatedButton(
                          onPressed: () {
                            Navigator.pop(dialogContext, barcodeController.text.trim());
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
                      ],
                    ),
                  ],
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

  if (barcode != null && barcode.isNotEmpty) {
    if (product['barcodeCoupon'] == barcode) {
      return product['couponPriceOrigin']; // Return the original coupon price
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
        log.log('Error fetching product ${product['id']}: $e', level: LogLevel.error);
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
        coupon,
        loyalty,
        product['isPlu'] ?? false,
        product['isPerEach'] ?? false,
      );
      int quantity = product['quantity'] ?? 1;
      if(!product['isPlu'])
      {
        product['total'] = product['finalPrice'] * quantity;
      }

      log.log(
        'Recalculated product ${product['name']}: finalPrice=${product['finalPrice']}, '
        'couponPrice=$coupon, loyaltyPrice=$loyalty, quantity=$quantity, total=${product['total']}',
        level: LogLevel.debug,
      );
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
          product['couponPrice'] ?? 0.0,
          product['loyaltyPrice'] ?? 0.0,
          product['isPlu'] ?? false,
          product['isPerEach'] ?? false,
        );
        int quantity = product['quantity'] ?? 1;
        if(!product['isPlu'])
        {
         product['total'] = product['finalPrice'] * quantity;
        }
        applied = true;
        log.log('Coupon applied: $coupon for product $productId', level: LogLevel.debug);
        break;
      }
    }
    if (!applied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)?.translate('coupon_product_not_in_cart') ??
                'Coupon product not in cart.',
          ),
        ),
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
  final ui.Image floorPlanImage;
  
  FloorPlanPainter(this.floorPlanImage);
  
  @override
  void paint(Canvas canvas, Size size) {
    final imageRatio = floorPlanImage.width / floorPlanImage.height;
    final canvasRatio = size.width / size.height;
    
    double destWidth, destHeight, offsetX, offsetY;
    
    if (canvasRatio > imageRatio) {
      // Canvas wider than image
      destHeight = size.height;
      destWidth = destHeight * imageRatio;
      offsetX = (size.width - destWidth) / 2;
      offsetY = 0;
    } else {
      // Canvas taller than image
      destWidth = size.width;
      destHeight = destWidth / imageRatio;
      offsetX = 0;
      offsetY = (size.height - destHeight) / 2;
    }
    
    // Draw floor plan image
    final rect = Rect.fromLTWH(offsetX, offsetY, destWidth, destHeight);
    canvas.drawImageRect(
      floorPlanImage,
      Rect.fromLTWH(0, 0, floorPlanImage.width.toDouble(), floorPlanImage.height.toDouble()),
      rect,
      Paint(),
    );
    
    // Draw store boundary outline for reference
    final outlinePaint = Paint()
      ..color = Colors.blue.withOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    
    // Add a small margin within the image bounds
    const margin = 10.0;
    final outlineRect = Rect.fromLTWH(
      offsetX + margin, 
      offsetY + margin, 
      destWidth - (margin * 2), 
      destHeight - (margin * 2)
    );
    
    canvas.drawRect(outlineRect, outlinePaint);
    
    // Debug info - add coordinate grid indicators
    _drawCoordinateMarkers(canvas, size, offsetX, offsetY, destWidth, destHeight);
  }
  
  void _drawCoordinateMarkers(Canvas canvas, Size size, double offsetX, double offsetY, double destWidth, double destHeight) {
    const storeWidthMeters = 200.0;
    const storeHeightMeters = 100.0;
    
    // Draw coordinate markers every 50 meters
    final markerPaint = Paint()
      ..color = Colors.black.withOpacity(0.3)
      ..strokeWidth = 1;
    
    final textStyle = TextStyle(
      color: Colors.black.withOpacity(0.5),
      fontSize: 12,
    );
    
    // X-axis markers (horizontal)
    for (int x = 0; x <= storeWidthMeters; x += 50) {
      // Convert meter position to canvas position
      final xPos = ((x / storeWidthMeters) * destWidth) + offsetX;
      
      // Draw vertical marker line
      canvas.drawLine(
        Offset(xPos, offsetY),
        Offset(xPos, offsetY + destHeight),
        markerPaint,
      );
      
      // Draw coordinate text
      final textPainter = TextPainter(
        text: TextSpan(text: '${x}m', style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      
      textPainter.paint(
        canvas,
        Offset(xPos - (textPainter.width / 2), offsetY + 5),
      );
    }
    
    // Y-axis markers (vertical)
    for (int y = 0; y <= storeHeightMeters; y += 50) {
      // Convert meter position to canvas position
      final yPos = ((y / storeHeightMeters) * destHeight) + offsetY;
      
      // Draw horizontal marker line
      canvas.drawLine(
        Offset(offsetX, yPos),
        Offset(offsetX + destWidth, yPos),
        markerPaint,
      );
      
      // Draw coordinate text
      final textPainter = TextPainter(
        text: TextSpan(text: '${y}m', style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      
      textPainter.paint(
        canvas,
        Offset(offsetX + 5, yPos - (textPainter.height / 2)),
      );
    }
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..strokeWidth = 1;

    const storeWidthMeters = 20.0;
    const storeHeightMeters = 10.0;
    const imageWidthPixels = 2000.0 * 0.65;
    const imageHeightPixels = 1000.0 * 0.65;

    final pixelsPerMeterX = imageWidthPixels / storeWidthMeters;
    final pixelsPerMeterY = imageHeightPixels / storeHeightMeters;

    for (int x = 0; x <= storeWidthMeters; x++) {
      final xPos = x * pixelsPerMeterX;
      canvas.drawLine(
        Offset(xPos, 0),
        Offset(xPos, size.height),
        paint,
      );

      if (x % 5 == 0) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${x}m',
            style: TextStyle(color: Colors.black87, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, Offset(xPos + 2, 2));
      }
    }

    for (int y = 0; y <= storeHeightMeters; y++) {
      final yPos = y * pixelsPerMeterY;
      canvas.drawLine(
        Offset(0, yPos),
        Offset(size.width, yPos),
        paint,
      );

      if (y % 5 == 0) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${y}m',
            style: TextStyle(color: Colors.black87, fontSize: 10),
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
    
    // Draw distance text
    final textPainter = TextPainter(
      text: TextSpan(
        text: '${distanceMeters}m',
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
  
  MapPainter({
    required this.mapImage,
    required this.cartX,
    required this.cartY,
    required this.beacons,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    // Define scale factors to map coordinates to screen
    // Assuming the map coordinates are in meters and we need to scale to screen pixels
    
    // Calculate scaling factors
    final double scaleX = size.width / 25.0;  // Assuming map width is 25 meters
    final double scaleY = size.height / 15.0; // Assuming map height is 15 meters
    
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
      
      // Draw beacon label
      final textPainter = TextPainter(
        text: TextSpan(
          text: beacon['position']['name'],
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
    
    // Draw cart label
    final textPainter = TextPainter(
      text: const TextSpan(
        text: "YOU",
        style: TextStyle(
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

  AStar(this.grid)
      : rows = grid.length,
        cols = grid[0].length;

  List<PathNode> findPath(int startX, int startY, int endX, int endY) {
    // Ensure start and end are within bounds
    if (!_isValid(startX, startY) || !_isValid(endX, endY)) {
      log.log('Invalid start or end position', level: LogLevel.error);
      return [];
    }

    // Ensure start and end are not obstacles
    if (grid[startY][startX] == 1 || grid[endY][endX] == 1) {
      log.log('Start or end position is an obstacle', level: LogLevel.error);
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
    log.log('No path found from cart to product', level: LogLevel.warning);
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

// Custom painter that draws the navigation path on the map
class NavigationPathPainter extends CustomPainter {
  final Offset productPos;
  final Offset cartPos;
  final List<Offset> pathPoints;
  final double storeWidthMeters;
  final double storeHeightMeters;
  final double canvasWidth;
  final double canvasHeight;
  final double offsetX;
  final double offsetY;
  
  NavigationPathPainter({
    required this.productPos, 
    required this.cartPos,
    required this.pathPoints,
    required this.storeWidthMeters,
    required this.storeHeightMeters,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.offsetX,
    required this.offsetY,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    if (pathPoints.isEmpty) {
      // No path found, draw a dashed line as fallback
      _drawDashedLine(canvas, cartPos, productPos);
      return;
    }
    
    // Draw the path
    final pathPaint = Paint()
      ..color = Colors.green.withOpacity(0.7)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    
    // Create path
    final path = Path();
    path.moveTo(cartPos.dx, cartPos.dy);
    
    // Add all points in the path
    for (var point in pathPoints) {
      path.lineTo(point.dx, point.dy);
    }
    
    // Draw the path
    canvas.drawPath(path, pathPaint);
    
    // Add direction arrows
    _drawDirectionArrows(canvas, pathPoints);
    
    // Calculate distance
    final destWidth = canvasWidth - (offsetX * 2);
    final destHeight = canvasHeight - (offsetY * 2);
    
    double totalDistance = 0.0;
    Offset prevPoint = cartPos;
    
    for (var point in pathPoints) {
      // Convert screen coordinates to meter coordinates
      final prevMeterX = ((prevPoint.dx - offsetX) / destWidth) * storeWidthMeters;
      final prevMeterY = ((prevPoint.dy - offsetY) / destHeight) * storeHeightMeters;
      final currentMeterX = ((point.dx - offsetX) / destWidth) * storeWidthMeters;
      final currentMeterY = ((point.dy - offsetY) / destHeight) * storeHeightMeters;
      
      // Calculate segment distance in meters
      final segmentDistance = sqrt(
        pow(currentMeterX - prevMeterX, 2) +
        pow(currentMeterY - prevMeterY, 2)
      );
      
      totalDistance += segmentDistance;
      prevPoint = point;
    }
    
    // Draw distance text
    final textPainter = TextPainter(
      text: TextSpan(
        text: '${totalDistance.toStringAsFixed(1)}m',
        style: const TextStyle(
          color: Colors.green,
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
    
    // Position text midway through the path
    final midpointIndex = pathPoints.length ~/ 2;
    final midpoint = midpointIndex < pathPoints.length ? 
                     pathPoints[midpointIndex] : 
                     Offset((cartPos.dx + productPos.dx) / 2, (cartPos.dy + productPos.dy) / 2);
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
  
  void _drawDirectionArrows(Canvas canvas, List<Offset> points) {
    if (points.length < 2) return;
    
    final arrowPaint = Paint()
      ..color = Colors.green
      ..strokeWidth = 2
      ..style = PaintingStyle.fill;
    
    // Draw an arrow every N points
    const arrowSpacing = 3;
    for (int i = 0; i < points.length - 1; i += arrowSpacing) {
      if (i + 1 >= points.length) continue;
      
      final start = points[i];
      final end = points[i + 1];
      
      // Calculate arrow direction
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final angle = atan2(dy, dx);
      
      // Arrow position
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
  
  void _drawDashedLine(Canvas canvas, Offset start, Offset end) {
    final Paint dashedPaint = Paint()
      ..color = Colors.orangeAccent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    
    const dashWidth = 5.0;
    const dashSpace = 5.0;
    
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final count = sqrt(dx * dx + dy * dy) / (dashWidth + dashSpace);
    final steps = count.floor();
    
    for (int i = 0; i < steps; i++) {
      final startFraction = i / steps;
      final endFraction = (i + 0.5) / steps;
      
      final startX = start.dx + dx * startFraction;
      final startY = start.dy + dy * startFraction;
      final endX = start.dx + dx * endFraction;
      final endY = start.dy + dy * endFraction;
      
      canvas.drawLine(
        Offset(startX, startY),
        Offset(endX, endY),
        dashedPaint,
      );
    }
    
    // Draw a warning icon at the midpoint
    final midpoint = Offset(
      (start.dx + end.dx) / 2,
      (start.dy + end.dy) / 2,
    );
    
    final warningPaint = Paint()
      ..color = Colors.orangeAccent
      ..style = PaintingStyle.fill;
    
    canvas.drawCircle(midpoint, 10, warningPaint);
    
    final textPainter = TextPainter(
      text: const TextSpan(
        text: '!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    textPainter.paint(
      canvas,
      midpoint - Offset(textPainter.width / 2, textPainter.height / 2),
    );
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
          log.log('Obstacles grid loaded successfully: ${grid.length}x${grid[0].length}', level: LogLevel.info);
          return grid;
        }
      }
      
      log.log('Invalid obstacles grid format, using default grid', level: LogLevel.error);
    } else {
      log.log('Obstacles file not found at $obstaclesPath, using default grid', level: LogLevel.warning);
    }
    
    return defaultGrid;
  } catch (e) {
    log.log('Error loading obstacles grid: $e', level: LogLevel.error);
    
    // Return a default grid with no obstacles
    const int defaultGridWidth = 100;
    const int defaultGridHeight = 50;
    return List.generate(
      defaultGridHeight, 
      (_) => List.generate(defaultGridWidth, (_) => 0)
    );
  }
}
class _UnscannedProductPanel extends StatefulWidget {
  final Uint8List? imageData;
  final VoidCallback onClose;

  const _UnscannedProductPanel({this.imageData, required this.onClose});

  @override
  _UnscannedProductPanelState createState() => _UnscannedProductPanelState();
}

class _UnscannedProductPanelState extends State<_UnscannedProductPanel> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 5000),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1.0, 0.0), // Start off-screen (right)
      end: const Offset(0.0, 0.0), // End on-screen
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
    final panelWidth = screenWidth < 400 ? screenWidth * 0.5 : 400.0; // Narrow width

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
                height: double.infinity, // Full height
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                  ),
                  boxShadow: [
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
                          Row(
                            
                            children: const [
                              Icon(Icons.warning, color: Colors.red, size: 24),
                              SizedBox(height: 100),
                              
                              Text(
                                'Unscanned Product',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          
                        ],
                      ),
                    ),
                    // Content
                    Expanded(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'You cannot place an item in the basket without scanning it. '
                                'Please remove all unscanned items.',
                                style: TextStyle(fontSize: 16),
                              ),
                              const SizedBox(height: 40),
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.grey[700]!, // Border color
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
                                  borderRadius: BorderRadius.circular(10), // Slightly less than container to fit border
                                  child: widget.imageData != null
                                      ? Image.memory(
                                          widget.imageData!,
                                          width: panelWidth - 32, // Fit within padding
                                          height: 200, // Larger height
                                          fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) => Container(
                                            width: panelWidth - 32,
                                            height: 200,
                                            color: Colors.grey[200],
                                            child: const Center(
                                              child: Text(
                                                'Failed to load image',
                                                style: TextStyle(color: Colors.red),
                                              ),
                                            ),
                                          ),
                                        )
                                      : Container(
                                          width: panelWidth - 32,
                                          height: 200,
                                          color: Colors.grey[200],
                                          child: const Center(
                                            child: Text(
                                              'No image available from Camera 1',
                                              style: TextStyle(color: Colors.grey),
                                            ),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
class _IncorrectProductPanel extends StatefulWidget {
  final Uint8List? imageData;
  final VoidCallback onClose;
  final Map<String,dynamic> product;

  const _IncorrectProductPanel({required this.product, this.imageData, required this.onClose});

  @override
  _IncorrectProductPanelState createState() => _IncorrectProductPanelState();
}

class _IncorrectProductPanelState extends State<_IncorrectProductPanel> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 5000),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1.0, 0.0), // Start off-screen (right)
      end: const Offset(0.0, 0.0), // End on-screen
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
    final panelWidth = screenWidth < 400 ? screenWidth * 0.5 : 400.0;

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
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                  ),
                  boxShadow: [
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
                          Row(
                            children: const [
                              Icon(Icons.warning, color: Colors.red, size: 24),
                              SizedBox(width: 8),
                              Text(
                                'Incorrect Product',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Content
                    Expanded(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center, // Center all content
                            children: [
                              const Text(
                                'The scanned product does not match the expected weight. '
                                'Please remove the incorrect item.',
                                style: TextStyle(fontSize: 16),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              
                              // Scanned product image (from camera)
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
                                  child: widget.imageData != null
                                      ? Image.memory(
                                          widget.imageData!,
                                          width: panelWidth - 32,
                                          height: 200,
                                          fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) => Container(
                                            width: panelWidth - 32,
                                            height: 200,
                                            color: Colors.grey[200],
                                            child: const Center(
                                              child: Text(
                                                'Failed to load image',
                                                style: TextStyle(color: Colors.red),
                                              ),
                                            ),
                                          ),
                                        )
                                      : Container(
                                          width: panelWidth - 32,
                                          height: 200,
                                          color: Colors.grey[200],
                                          child: const Center(
                                            child: Text(
                                              'No image available from Camera',
                                              style: TextStyle(color: Colors.grey),
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              
                              const SizedBox(height: 20),
                              // Incorrect product indicator
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.arrow_upward, color: Colors.red, size: 24),
                                  SizedBox(width: 8),
                                  Text(
                                    'This is the incorrect product',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: Colors.red,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              
                              // Expected product section
                              const Text(
                                'Expected Product:',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 10),
                              
                              // Product name
                              Text(
                                widget.product['name'] ?? 'Product Name',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              
                              // Product image
                              Container(
                                width: 150,
                                height: 150,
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
                                    ? const Icon(Icons.image, size: 50, color: Colors.grey)
                                    : null,
                              ),
                              
                              const SizedBox(height: 16),
                              
                              // Price information
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (widget.product['price'] != widget.product['finalPrice'])
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.red.shade50,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        '\$${(widget.product['price']  ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 16,
                                          decoration: TextDecoration.lineThrough,
                                          color: Colors.red.shade700,
                                        ),
                                      ),
                                    ),
                                  if (widget.product['price'] != widget.product['finalPrice']) const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
}