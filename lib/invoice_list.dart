import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'database_helper.dart';
import 'bluetooth_service.dart';

String cartSerialNumber = "";
int storeCode = 0;
double tax = 0.0;
int weightUnitCode = 0;
final DatabaseHelper dbHelper = DatabaseHelper();

class InvoiceList extends StatefulWidget {
  final Map<String, dynamic>? customerInfo;
  final VoidCallback? resetInactivityTimer;
  final BluetoothService bluetoothService;

  const InvoiceList({super.key, this.customerInfo, this.resetInactivityTimer,required this.bluetoothService});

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
  bool _showMapPopup = false; // Boolean for map popup state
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

  @override
  void initState() {
    super.initState();
    try {
      MediaKit.ensureInitialized();
    } catch (e, stackTrace) {
      print('Error initializing media_kit: $e');
      print('Stack trace: $stackTrace');
    }

    _popupAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 7000),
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
      print('Customer: ${widget.customerInfo}');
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
    widget.bluetoothService.startCartTracking();
  }

  Future<void> _fetchOfferProducts() async {
    try {
      final products = await dbHelper.getOfferProducts();
      if (mounted && !_isDisposed) {
        setState(() {
          _offerProducts = products;
        });
      }
    } catch (e) {
      print('Error fetching offer products: $e');
    }
  }

  Future<void> _loadSliderMedia() async {
    try {
      final appDir = Directory.current.path;
      final directory = Directory('$appDir/drovver/images/specialOffers');

      if (!await directory.exists()) {
        print('Directory does not exist: ${directory.path}');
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

      print('Found ${media.length} media files: ${media.map((m) => m['path']).toList()}');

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
          print('Error disposing player: $e');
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
              print('Video file does not exist: ${media[i]['path']}');
              media[i] = {'path': '', 'isVideo': false};
              continue;
            }
            await player.open(Media(media[i]['path']));
            print('Successfully initialized video: ${media[i]['path']}');
            player.stream.error.listen((error) {
              print('Error playing video ${media[i]['path']}: $error');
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
                print('Video is playing: ${media[i]['path']}');
              }
            });
            player.stream.completed.listen((_) {
              print('Video completed: ${media[i]['path']}');
            });
            _videoPlayers[i] = player;
            _videoControllers[i] = controller;
          } catch (e, stackTrace) {
            print('Error initializing video ${media[i]['path']}: $e');
            print('Stack trace: $stackTrace');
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
      print('Error loading slider media: $e');
      print('Stack trace: $stackTrace');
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
          print('Error controlling player for video ${_sliderMedia[i]['path']}: $e');
          print('Stack trace: $stackTrace');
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
        print('Advancing to page $_currentPage');
      });
      _pageController!.animateToPage(
        _currentPage,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      ).then((_) {
        _startSliderTimer();
      });
    } catch (e, stackTrace) {
      print('Error advancing slider: $e');
      print('Stack trace: $stackTrace');
    }
  }

  Future<void> _initializeInvoice() async {
    if (!_invoiceInitialized) {
      await dbHelper.createInvoiceTable();
      await dbHelper.clearUnpaidItems();
      _currentInvoiceCode = await dbHelper.generateInvoiceCode();
      _invoiceInitialized = true;
      print('Initialized new invoice with code: $_currentInvoiceCode');
    }
  }

  Future<void> _cleanupExistingCameraProcesses() async {
    try {
      final result = await Process.run('killall', ['libcamera-vid']);
      if (result.exitCode == 0) {
        print('Killed existing libcamera-vid processes on page entry');
        await Future.delayed(const Duration(seconds: 2));
      } else {
        print('No existing libcamera-vid processes found');
      }
    } catch (e) {
      print('Error when cleaning up existing processes: $e');
    }
  }

  Future<void> _startUdpStream() async {
    try {
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8080);
      print('UDP socket bound to 0.0.0.0:8080');

      await _startCamera(_currentCameraIndex);

      _udpSocket!.listen((event) {
        if (event == RawSocketEvent.read) {
          Datagram? dg = _udpSocket!.receive();
          if (dg != null) {
            print('Received UDP packet: ${dg.data.length} bytes from camera $_currentCameraIndex');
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
              print('Detected JPEG frame: ${frame.length} bytes from camera $_currentCameraIndex');
              setState(() {
                _currentFrame = frame;
                print('Frame set for display: ${frame.length} bytes');
              });
            } else {
              print('No complete JPEG frame found in buffer (size: ${buffer.length}, start: $start, end: $end)');
            }
          } else {
            print('Received null datagram from UDP socket');
          }
        }
      });

      _updateSwitchTimer();
      setState(() => _isStreaming = true);
    } catch (e) {
      print('UDP streaming error: $e');
      setState(() => _isStreaming = false);
    }
  }

  Future<void> _startCamera(int cameraIndex) async {
    try {
      if (_libcameraProcess != null) {
        _libcameraProcess!.kill(ProcessSignal.sigkill);
        print('Previous libcamera-vid stopped');
        await Future.delayed(const Duration(seconds: 2));
        _libcameraProcess = null;
      }

      final psResult = await Process.run('ps', ['aux', '|', 'grep', 'libcamera-vid']);
      if (psResult.stdout.toString().contains('libcamera-vid')) {
        print('Found lingering libcamera-vid process, killing it');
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
        print('libcamera-vid output (camera $cameraIndex): $data');
      });

      _libcameraProcess!.stderr.transform(utf8.decoder).listen((data) {
        print('libcamera-vid error (camera $cameraIndex): $data');
      });

      print('Started libcamera-vid with camera $cameraIndex');
    } catch (e) {
      print('Error starting libcamera-vid for camera $cameraIndex: $e');
    }
  }

  void _updateSwitchTimer() {
    _switchTimer?.cancel();
    print('Setting up timer with cameraSwitchTime: $cameraSwitchTime seconds');
    _switchTimer = Timer.periodic(Duration(seconds: cameraSwitchTime), (timer) {
      print('Timer triggered: Switching camera');
      _switchCamera();
    });
  }

  void _switchCamera() {
    setState(() {
      _currentCameraIndex = (_currentCameraIndex == 0) ? 1 : 0;
      print('Switched to camera $_currentCameraIndex');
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
          print('Updated cameraSwitchTime from DB: $cameraSwitchTime');
          _updateSwitchTimer();
        });
      } else {
        print("Store details not found.");
      }
    } catch (e) {
      print("Error fetching store details: $e");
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
    print("Showing product popup for: ${product['name']}");

    if (_isDisposed || !mounted) return;

    setState(() {
      _showProductPopup = true;
      _currentScannedProduct = product;
    });

    _popupAnimationController.reset();
    print("Starting popup animation with duration: ${_popupAnimationController.duration!.inMilliseconds}ms");
    _popupAnimationController.forward().then((_) {
      print("Popup animation completed");
    });

    _popupTimer?.cancel();
    _popupTimer = Timer(const Duration(seconds: 10), () {
      print("Timer complete - hiding popup");
      if (mounted && !_isDisposed) {
        _popupAnimationController.reverse().then((_) {
          if (mounted && !_isDisposed) {
            setState(() {
              _showProductPopup = false;
              _currentScannedProduct = null;
            });
            print("Popup hidden");
          }
        });
      }
    });
  }

  void _showMapPopupDialog(Map<String, dynamic> product) {
    if (_isDisposed || !mounted) return;

    if (product['productX'] == null || product['productY'] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Location data not available for ${product['name']}')),
      );
      return;
    }

    setState(() {
      _showMapPopup = true;
      _currentMapProduct = product;
    });

    _popupAnimationController.reset();
    _popupAnimationController.forward();

    _popupTimer?.cancel();
    _popupTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && !_isDisposed) {
        _popupAnimationController.reverse().then((_) {
          if (mounted && !_isDisposed) {
            setState(() {
              _showMapPopup = false;
              _currentMapProduct = null;
            });
          }
        });
      }
    });
  }


  void _addProduct(Map<String, dynamic> product) async {
    if (_isDisposed || !mounted) return;

    await _initializeInvoice();

    final id = product['id'];
    final isProductUnpaid = await dbHelper.isProductInUnpaidInvoice(id);

    if (isProductUnpaid) {
      await dbHelper.removeFromInvoice(_currentInvoiceCode, id);
      print('Removed existing unpaid entry for product $id');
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
      print('Added product $id to invoice $_currentInvoiceCode');
    } catch (e) {
      print('Error adding to invoice: $e');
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
      print('Removed product $productId from invoice $_currentInvoiceCode');
    } catch (e) {
      print('Error removing from invoice: $e');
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
        print('Error focusing barcode field: $e');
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

    print("Building product popup widget with animation value: ${_popupAnimationController.value}");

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
    final cartPosition = widget.bluetoothService.cartPositions[cartSerialNumber];
    final cartX = cartPosition?.x ?? 0.0;
    final cartY = cartPosition?.y ?? 0.0;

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
                    _showMapPopup = false;
                    _currentMapProduct = null;
                  });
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
                      height: 400,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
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
                                '${product['name']} Location',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Expanded(
                            child: CustomPaint(
                              painter: MapPainter(
                                product['productX'],
                                product['productY'],
                                cartX,
                                cartY,
                              ),
                              child: Image.file(
                                File('images/floor_plan.png'),
                                fit: BoxFit.contain,
                                errorBuilder: (context, error, stackTrace) {
                                  return const Center(
                                    child: Text(
                                      'Failed to load floor plan',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  );
                                },
                              ),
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
    widget.bluetoothService.stopCartTracking(); // Stop tracking when disposing
    _popupAnimationController.dispose();
    _popupTimer?.cancel();
    _sliderTimer?.cancel();
    _pageController?.dispose();

    for (var player in _videoPlayers) {
      try {
        player?.dispose();
      } catch (e) {
        print('Error disposing player: $e');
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
      print('Error during killall: $e');
    }

    _udpSocket?.close();
    _switchTimer?.cancel();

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
                                                           icon: const Icon(Icons.add_shopping_cart),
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
              ],
            ),
          ),
        );
      },
    );
  }
}


class MapPainter extends CustomPainter {
  final int productX;
  final int productY;
  final double cartX;
  final double cartY;

  MapPainter(this.productX, this.productY, this.cartX, this.cartY);

  @override
  void paint(Canvas canvas, Size size) {
    // Assume floor_plan.png is 1000x500 pixels for 20x10 meters
    // 1 meter = 50 pixels (1000/20 for x, 500/10 for y)
    const double scaleX = 50.0; // Pixels per meter (x)
    const double scaleY = 50.0; // Pixels per meter (y)

    // Draw product marker (red circle)
    final productPaint = Paint()
      ..color = Colors.red
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(productX * scaleX, productY * scaleY),
      10,
      productPaint,
    );

    // Draw product label
    final productTextPainter = TextPainter(
      text: TextSpan(
        text: 'Product',
        style: TextStyle(color: Colors.black, fontSize: 12),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    productTextPainter.paint(
      canvas,
      Offset(productX * scaleX + 15, productY * scaleY - 5),
    );

    // Draw cart marker (blue circle) if position is valid
    if (cartX >= 0 && cartY >= 0) {
      final cartPaint = Paint()
        ..color = Colors.blue
        ..style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(cartX * scaleX, cartY * scaleY),
        10,
        cartPaint,
      );

      // Draw cart label
      final cartTextPainter = TextPainter(
        text: TextSpan(
          text: 'Cart',
          style: TextStyle(color: Colors.black, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      cartTextPainter.paint(
        canvas,
        Offset(cartX * scaleX + 15, cartY * scaleY - 5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}