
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

class _InvoiceListState extends State<InvoiceList> with TickerProviderStateMixin {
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
  // Enhanced position smoothing variables
  List<Map<String, double>> _positionHistory = [];
  static const int _maxHistorySize = 8;
  static const double _maxJumpDistance = 3.5; // meters
  static const double _outlierThreshold = 5.0; // meters
  DateTime _lastPositionUpdate = DateTime.now();
  
  // Velocity-based smoothing
  List<Map<String, double>> _velocityHistory = [];
  static const int _maxVelocityHistory = 3;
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

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
    duration: const Duration(seconds: 2),
    vsync: this,
  )..repeat();
     _initializeInvoice();
    _tareLoadCell();
    _expectedWeight = 0.0;
    _startWeightPolling();
    //_loadObstaclesGrid();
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
    _fetchBeaconData();
    
   // Set up periodic updates with a more resilient approach
    _timer = Timer.periodic(Duration(seconds: updateInterval), (timer) {
      // Only request if not already requesting
      if (!mounted || _isDisposed) {
        timer.cancel();
        return;
      }
      if (!isRequesting) {
        _updateCartPosition();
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
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('🎯 Destination reached!'),
                backgroundColor: Colors.green,
              ),
            );
          } else if (data['type'] == 'navigation_error') {
            _navigationError = data['error'];
            _isNavigating = false;
          }
        });
      }
    });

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
  Timer? _debounce;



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
                                                                onPressed: () {
                                                                  if (_isDisposed || !mounted) return;
                                                                  print('Map icon clicked for product: ${product['name']}');
                                                                  _showMapPopupDialog(product);
                                                                },
                                                                tooltip: 'Show on Map',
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
}

i have some requests,
1. when user click on checkout button,  we need to open checkout.dart page that has (accordicg to UI in invoice_list.dart)
  1.1 total price from invoice list that has already in invoive_list.dart
  1.2 total discounts of each product in invoice list
  1.3 total discounts of coupon of products in invoice list if coupon applied on products 
  1.4 total discounts of loyalty for each customer if he applied his loyalty code in invoice_list.dart
  1.5 a section to get final coupon code or scan on total price if user has coupon for his shopping ( this coupon is different of coupon for each product that maybe applied in invoice_list, actually this coupon is just for finall price if store has and that just a barcode that store gives to customer and for now is 10% discount on total price)
  1.6 a button (payment button) that in next part we need to have payment with credit cart and or debit card with NFC reader or cheap reader, for now we do not need implement this part. 
