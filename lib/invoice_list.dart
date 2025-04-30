import 'dart:async';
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
import 'dart:math';
import 'package:cached_network_image/cached_network_image.dart';

String cartSerialNumber = "";
int storeCode = 0;
double tax = 0.0;
int weightUnitCode = 0;
final DatabaseHelper dbHelper = DatabaseHelper();

class InvoiceList extends StatefulWidget {
  final Map<String, dynamic>? customerInfo;
  final VoidCallback? resetInactivityTimer;
  final BluetoothService bluetoothService; // Added required parameter

  const InvoiceList({
    super.key,
    this.customerInfo,
    this.resetInactivityTimer,
    required this.bluetoothService, // Make BluetoothService required
  });

  @override
  _InvoiceListState createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> with SingleTickerProviderStateMixin {
  Process? _libcameraProcess;
  Uint8List? _currentFrame;
  bool _isStreaming = false;
  RawDatagramSocket? _udpSocket;
  final List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _offerProducts = [];
  double _total = 0.0;
  int cameraSwitchTime = 8;
  int _currentCameraIndex = 0;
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
  CartPosition? _lastKnownCartPosition;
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

  @override
  void initState() {
    super.initState();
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
    if (widget.customerInfo != null) {
      log.log('Customer: ${widget.customerInfo}', level: LogLevel.info);
    }
    _getInfoNeeded();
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
      if (!isRequesting) {
        _fetchBeaconData();
      } else {
        print("Skipping request - previous request still in progress");
      }
    });
    // Start proximity check timer
  _proximityCheckTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
    if (!_isDisposed && mounted) {
      log.log('Checking advertisement proximity', level: LogLevel.debug);
      _checkAdvertisementProximity();
    }
  });
  }
void _checkAdvertisementProximity() {
  if (_isDisposed || !mounted || _showOfferPopup || _showMapPopup || _showProductPopup) {
    log.log('Skipping proximity check: disposed, not mounted, or another popup active', level: LogLevel.debug);
    return;
  }

  const double proximityThreshold = 2;
  Map<String, dynamic>? closestOffer;
  double minDistance = double.infinity;

  log.log('Current cart position: cartX=$cartX, cartY=$cartY', level: LogLevel.debug);
  log.log('Offer products count: ${_offerProducts.length}', level: LogLevel.debug);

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
    log.log(
      'No qualifying offer products within $proximityThreshold meters',
      level: LogLevel.debug,
    );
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
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8080);
      log.log('UDP socket bound to 0.0.0.0:8080', level: LogLevel.info);

      await _startCamera(_currentCameraIndex);

      _udpSocket!.listen((event) {
        if (event == RawSocketEvent.read) {
          Datagram? dg = _udpSocket!.receive();
          if (dg != null) {
            log.log('Received UDP packet: ${dg.data.length} bytes from camera $_currentCameraIndex', level: LogLevel.debug);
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
              log.log('Detected JPEG frame: ${frame.length} bytes from camera $_currentCameraIndex', level: LogLevel.debug);
              setState(() {
                _currentFrame = frame;
                log.log('Frame set for display: ${frame.length} bytes', level: LogLevel.debug);
              });
            } else {
              log.log('No complete JPEG frame found in buffer (size: ${buffer.length}, start: $start, end: $end)', level: LogLevel.warning);
            }
          } else {
            log.log('Received null datagram from UDP socket', level: LogLevel.warning);
          }
        }
      });

      _updateSwitchTimer();
      setState(() => _isStreaming = true);
    } catch (e) {
      log.log('UDP streaming error: $e', level: LogLevel.error);
      setState(() => _isStreaming = false);
    }
  }

  Future<void> _startCamera(int cameraIndex) async {
    try {
      if (_libcameraProcess != null) {
        _libcameraProcess!.kill(ProcessSignal.sigkill);
        log.log('Previous libcamera-vid stopped', level: LogLevel.info);
        await Future.delayed(const Duration(seconds: 2));
        _libcameraProcess = null;
      }

      final psResult = await Process.run('ps', ['aux', '|', 'grep', 'libcamera-vid']);
      if (psResult.stdout.toString().contains('libcamera-vid')) {
        log.log('Found lingering libcamera-vid process, killing it', level: LogLevel.info);
        await Process.run('killall', ['libcamera-vid']);
        await Future.delayed(const Duration(seconds: 1));
      }

      _libcameraProcess = await Process.start(
        'libcamera-vid',
        [
          '-t', '0',
          '--width', '1280',
          '--height', '720',
          '--framerate', '15',
          '--codec', 'mjpeg',
          '--camera', cameraIndex.toString(),
          '--nopreview',
          '-o', 'udp://127.0.0.1:8080',
        ],
      );

      _libcameraProcess!.stdout.transform(utf8.decoder).listen((data) {
        log.log('libcamera-vid output (camera $cameraIndex): $data', level: LogLevel.debug);
      });

      _libcameraProcess!.stderr.transform(utf8.decoder).listen((data) {
        log.log('libcamera-vid error (camera $cameraIndex): $data', level: LogLevel.error);
      });

      log.log('Started libcamera-vid with camera $cameraIndex', level: LogLevel.info);
    } catch (e) {
      log.log('Error starting libcamera-vid for camera $cameraIndex: $e', level: LogLevel.error);
    }
  }

  void _updateSwitchTimer() {
    _switchTimer?.cancel();
    log.log('Setting up timer with cameraSwitchTime: $cameraSwitchTime seconds', level: LogLevel.info);
    _switchTimer = Timer.periodic(Duration(seconds: cameraSwitchTime), (timer) {
      log.log('Timer triggered: Switching camera', level: LogLevel.debug);
      _switchCamera();
    });
  }

  void _switchCamera() {
    setState(() {
      _currentCameraIndex = (_currentCameraIndex == 0) ? 1 : 0;
      log.log('Switched to camera $_currentCameraIndex', level: LogLevel.info);
    });
    _startCamera(_currentCameraIndex);
  }

  void _getInfoNeeded() async {
    try {
      cartSerialNumber = await dbHelper.getRaspberryPiSerial();
      Map<String, dynamic>? storeDetails =
          await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber);
      if (storeDetails != null) {
        setState(() {
          storeCode = storeDetails['storeCode'];
          tax = storeDetails['tax'];
          weightUnitCode = storeDetails['weightUnitCode'];
          cameraSwitchTime = storeDetails['cameraSwitchTime'];
          log.log('Updated cameraSwitchTime from DB: $cameraSwitchTime', level: LogLevel.info);
          _updateSwitchTimer();
        });
      } else {
        log.log("Store details not found.", level: LogLevel.warning);
      }
    } catch (e) {
      log.log("Error fetching store details: $e", level: LogLevel.error);
    }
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

      double productTotal = quantity * finalPrice;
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

  void _showProductInfoPopup(Map<String, dynamic> product) {
    log.log("Showing product popup for: ${product['name']}", level: LogLevel.info);

    if (_isDisposed || !mounted) return;

    setState(() {
      _showProductPopup = true;
      _currentScannedProduct = product;
    });

    _popupAnimationController.reset();
    log.log("Starting popup animation with duration: ${_popupAnimationController.duration!.inMilliseconds}ms", level: LogLevel.debug);
    _popupAnimationController.forward().then((_) {
      log.log("Popup animation completed", level: LogLevel.debug);
    });

    _popupTimer?.cancel();
    _popupTimer = Timer(const Duration(seconds: 10), () {
      log.log("Timer complete - hiding popup", level: LogLevel.debug);
      if (mounted && !_isDisposed) {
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
    });
  }

  
void _showMapPopupDialog(Map<String, dynamic> product) {
  log.log("Showing map popup for product: ${product['name']}", level: LogLevel.info);

  // Ensure we have valid` product coordinates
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
  });

  // Start Bluetooth tracking if not already active
  //widget.bluetoothService.startCartTracking();

  // Start position updates
  //_positionUpdateTimer?.cancel();
  //_positionUpdateTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
  //  if (_showMapPopup && mounted) {
  //    setState(() {}); // Force rebuild to update cart position
  //  }
  //});

  _popupAnimationController.forward();
}
  void _addProduct(Map<String, dynamic> product) async {
    if (_isDisposed || !mounted) return;

    await _initializeInvoice();

    final id = product['id'];
    final isProductUnpaid = await dbHelper.isProductInUnpaidInvoice(id);

    if (isProductUnpaid) {
      await dbHelper.removeFromInvoice(_currentInvoiceCode, id);
      log.log('Removed existing unpaid entry for product $id', level: LogLevel.info);
    }

    final price = product['price'] ?? 0.0;
    final finalPrice = product['finalPrice'] ?? price;
    final tax = product['tax'] ?? 0;

    setState(() {
      bool found = false;
      for (var i = 0; i < _products.length; i++) {
        if (_products[i]['id'] == id) {
          _products[i]['quantity'] += 1;
          _products[i]['total'] = _products[i]['quantity'] * (_products[i]['finalPrice'] ?? 0.0);
          found = true;
          break;
        }
      }

      if (!found) {
        _products.add({
          'id': id,
          'name': product['name'],
          'price': price,
          'finalPrice': finalPrice,
          'tax': tax,
          'quantity': 1,
          'total': finalPrice,
          'image': product['image'] ?? 'assets/default_product.png',
          'description': product['description'] ?? '',
        });
      }

      _calculateTotal();
    });

    try {
      await dbHelper.addToInvoice(_currentInvoiceCode, id);
      log.log('Added product $id to invoice $_currentInvoiceCode', level: LogLevel.info);
    } catch (e) {
      log.log('Error adding to invoice: $e', level: LogLevel.error);
    }
  }

  void _removeProduct(int productId) async {
    if (_isDisposed || !mounted) return;

    setState(() {
      _products.removeWhere((product) => product['id'] == productId);
      _calculateTotal();
    });

    try {
      await dbHelper.removeFromInvoice(_currentInvoiceCode, productId);
      log.log('Removed product $productId from invoice $_currentInvoiceCode', level: LogLevel.info);
    } catch (e) {
      log.log('Error removing from invoice: $e', level: LogLevel.error);
    }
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
                  log.log('Invoice $_currentInvoiceCode marked as paid', level: LogLevel.info);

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

  void _updateQuantity(int productId, int quantity) {
    if (_isDisposed || !mounted) return;
    if (quantity <= 0) {
      _removeProduct(productId);
      return;
    }
    setState(() {
      for (var i = 0; i < _products.length; i++) {
        if (_products[i]['id'] == productId) {
          _products[i]['quantity'] = quantity;
          _products[i]['total'] = quantity * (_products[i]['finalPrice'] ?? 0.0);
          break;
        }
      }
      _calculateTotal();
    });
  }

  void _onBarcodeSubmitted(String barcode) async {
    if (_isDisposed || !mounted || barcode.isEmpty) return;

    String cleanedBarcode = barcode.replaceAll(RegExp(r'[^0-9]'), '');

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

    _barcodeController.clear();

    try {
      setState(() => _isScanning = true);
      final product = await dbHelper.getProductByBarcode(cleanedBarcode);

      if (_isDisposed || !mounted) return;

      if (product != null) {
        _showProductInfoPopup(product);
        _addProduct(product);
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
    } catch (e) {
      if (!mounted || _isDisposed) return;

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
        onSubmitted: _onBarcodeSubmitted,
      ),
    );
  }

  Widget _buildProductInfoPopup() {
    final product = _currentScannedProduct!;
    final image = product['image'];

    log.log("Building product popup widget with animation value: ${_popupAnimationController.value}", level: LogLevel.debug);

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      bottom: 0,
      child: Stack(
        children: [
          GestureDetector(
            onTap: () {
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
                                  //const SizedBox(width: 24),
                                  //_buildLegendItem(Colors.green, 'Aisle $aisle'),
                                ],
                              ),
                              const SizedBox(height: 8),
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
  //double _convertX(double xMeters) => (xMeters / storeWidthMeters) * destWidth + offsetX;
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
  //double _convertY(double yMeters) => (yMeters / storeHeightMeters) * destHeight + offsetY;
 /* double _convertY(double yMeters) {
    // First, get the basic conversion
   double standardY = (yMeters / storeHeightMeters) * destHeight + offsetY;
  
    // Then apply a correction factor - adjust this value as needed
   double correctionFactor = 0.7; // Try values between 0.5-0.9 
  
    // Apply correction to pull the Y position upward
   return standardY * correctionFactor;
  }*/
  // Validate product coordinates
  if (productX < 0 || productX > storeWidthMeters || productY < 0 || productY > storeHeightMeters) {
    log.log('Invalid product coordinates: ($productX, $productY)', level: LogLevel.error);
    return const Center(child: Text('Invalid product location'));
  }

  // Current cart position (if available)
  //final cartX = _lastKnownCartPosition?.x ?? -1;
  //final cartY = _lastKnownCartPosition?.y ?? -1;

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

        // Aisle highlight
        /*Positioned(
          left: offsetX,
          //top: _convertY(0),
          child: Container(
            //width: destWidth/2,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.green.withOpacity(0.3),
              border: Border.all(color: Colors.green, width: 2),
            ),
            child: Center(
              child: Text(
                'Aisle $aisle',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  shadows: [
                    Shadow(
                      blurRadius: 5,
                      color: Colors.black,
                      offset: Offset(2, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),*/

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

        // Distance indicator if both positions are valid
        if (cartX > 0 && cartY > 0)
         CustomPaint(
                size: Size(canvasWidth, canvasHeight),
                painter: DistanceLinePainter(
                  productPos: Offset(_convertX(productX), _convertY(productY)),
                  cartPos: Offset(_convertX(cartX), _convertY(cartY)),
                  storeWidthMeters: storeWidthMeters,
                  storeHeightMeters: storeHeightMeters,
                  canvasWidth: canvasWidth,
                  canvasHeight: canvasHeight,
                  offsetX: offsetX,
                  offsetY: offsetY,
                ),
              ),
      ],
    ),
  );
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

Widget _buildLegendItem(Color color, String text) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 8),
      Text(text, style: const TextStyle(fontSize: 14)),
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
      width: 350,
      height: 200,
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
    widget.resetInactivityTimer?.call();
    _focusBarcodeField();
  }

  @override
  void dispose() {
    _proximityCheckTimer?.cancel();
    _positionUpdateTimer?.cancel();
    _positionSubscription?.cancel();
    widget.bluetoothService.stopCartTracking();
    _popupAnimationController.dispose();
    _popupTimer?.cancel();
    _sliderTimer?.cancel();
    _pageController?.dispose();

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
    _barcodeFocusNode.dispose();
    _barcodeController.dispose();

    if (_libcameraProcess != null) {
      _libcameraProcess!.kill(ProcessSignal.sigkill);
      _libcameraProcess = null;
    }

    try {
      Process.runSync('killall', ['libcamera-vid']);
    } catch (e) {
      log.log('Error during killall: $e', level: LogLevel.error);
    }

    _udpSocket?.close();
    _switchTimer?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_isDisposed && mounted) {
            setState(() => _isLayoutComplete = true);
          }
        });

        return Listener(
          onPointerDown: _isLayoutComplete ? _handlePointerEvent : null,
          onPointerMove: _isLayoutComplete ? _handlePointerEvent : null,
          child: Scaffold(
            key: _scaffoldKey,
            body: Stack(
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
                        width: 350,
                        child: Column(
                          children: [
                            Container(
                              width: 350,
                              height: 200,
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
                              child: _currentFrame != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(12.0),
                                      child: Image.memory(
                                        _currentFrame!,
                                        gaplessPlayback: true,
                                        width: 350,
                                        height: 200,
                                        fit: BoxFit.cover,
                                      ),
                                    )
                                  : _isStreaming
                                      ? const Center(child: CircularProgressIndicator())
                                      : const Center(
                                          child: Text(
                                            'No stream available',
                                            style: TextStyle(color: Colors.white),
                                          ),
                                        ),
                            ),
                            _buildSpecialOffersSlider(),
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
                                        borderRadius: const BorderRadius.vertical(
                                            top: Radius.circular(12)),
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
                                                  margin: const EdgeInsets.symmetric(
                                                      vertical: 5, horizontal: 10),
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
                                                                product['name']?.substring(0, 1) ??
                                                                    '?',
                                                                style: const TextStyle(fontSize: 24),
                                                              ),
                                                            ),
                                                          ),
                                                    title: Text(product['name'] ?? 'Unnamed Product'),
                                                    subtitle: Text(
                                                      '\$${product['finalPrice']?.toStringAsFixed(2) ?? '0.00'}',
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
                                  borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(12)),
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Shopping Cart',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 15, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        'Total: \$${_total.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue,
                                        ),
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
                                          final product = _products[index];
                                          final price = product['price'] ?? 0.0;
                                          final finalPrice = product['finalPrice'] ?? price;
                                          final tax = product['tax'] ?? 0;
                                          final image = product['image'];
                                          return Card(
                                            margin: const EdgeInsets.symmetric(
                                                vertical: 5, horizontal: 10),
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
                                              title: Text(product['name']),
                                              subtitle: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '\$${price.toStringAsFixed(2)}',
                                                    style: const TextStyle(
                                                      decoration: TextDecoration.lineThrough,
                                                      color: Colors.red,
                                                    ),
                                                  ),
                                                  Row(
                                                    children: [
                                                      Text('\$${finalPrice.toStringAsFixed(2)}'),
                                                      if (tax == 1)
                                                        const Padding(
                                                          padding: EdgeInsets.only(left: 4.0),
                                                          child: Text('(A)',
                                                              style: TextStyle(
                                                                  fontSize: 12, color: Colors.grey)),
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                              trailing: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    '${product['quantity']}',
                                                    style: const TextStyle(fontSize: 16),
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Text(
                                                    '\$${(product['quantity'] * finalPrice).toStringAsFixed(2)}',
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.bold,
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
                                    backgroundColor: Colors.blue,
                                    padding: const EdgeInsets.symmetric(vertical: 15),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: _products.isEmpty ? null : _handleCheckout,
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
                if (_showProductPopup && _currentScannedProduct != null)
                  _buildProductInfoPopup(),
                if (_showMapPopup && _currentMapProduct != null) _buildMapPopup(),
                if (_showOfferPopup && _currentOfferProduct != null) _buildAdvertisementPopup(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class FloorPlanPainter extends CustomPainter {
  final ui.Image image;

  FloorPlanPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    // Calculate aspect ratio preserving dimensions
    final imageRatio = image.width / image.height;
    final canvasRatio = size.width / size.height;

    Rect destRect;
    if (canvasRatio > imageRatio) {
      // Canvas is wider than image
      final height = size.height;
      final width = height * imageRatio;
      destRect = Rect.fromLTWH(
        (size.width - width) / 2,
        0,
        width,
        height,
      );
    } else {
      // Canvas is taller than image
      final width = size.width;
      final height = width / imageRatio;
      destRect = Rect.fromLTWH(
        0,
        (size.height - height) / 2,
        width,
        height,
      );
    }

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      destRect,
      Paint(),
    );
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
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