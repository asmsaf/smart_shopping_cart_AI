import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'database_helper.dart';

String cartSerialNumber = "";
int storeCode = 0;
double tax = 0.0;
int weightUnitCode = 0;
final DatabaseHelper dbHelper = DatabaseHelper();

class InvoiceList extends StatefulWidget {
  final Map<String, dynamic>? customerInfo;
  final VoidCallback? resetInactivityTimer;
  const InvoiceList({super.key, this.customerInfo, this.resetInactivityTimer});

  @override
  _InvoiceListState createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> {
  Process? _libcameraProcess;
  Uint8List? _currentFrame;
  bool _isStreaming = false;
  RawDatagramSocket? _udpSocket;
  List<Map<String, dynamic>> _products = [];
  double _total = 0.0;
  int cameraSwitchTime = 8;
  int _currentCameraIndex = 0;
  Timer? _switchTimer;
  bool _isDisposed = false;
  bool _isLayoutComplete = false;
  final GlobalKey _scaffoldKey = GlobalKey();
  double _taxAmount = 0.0;
  bool _isScanning=false;
  final FocusNode _barcodeFocusNode = FocusNode();
  final TextEditingController _barcodeController = TextEditingController();
  String _currentInvoiceCode = '';
  bool _invoiceInitialized = false;
// For camera 1

  /*final String _baseDir = '/home/asmsaf/drovver/images/camera';
  Map<int, List<Uint8List>> _capturedFrames = {0: [], 1: []};
  static const int _maxFramesPerCamera = 10;
  static const int _videoDurationSeconds = 60;
  bool _videosRecorded = false;*/

  @override
  void initState() {
    super.initState();
    // Kill any existing libcamera-vid processes before starting anything
   _cleanupExistingCameraProcesses();
    if (widget.customerInfo != null) {
      print('Customer: ${widget.customerInfo}');
    }
    _getInfoNeeded();
    _startUdpStream();
    //_loadProducts();
    WidgetsBinding.instance.addPostFrameCallback((_) async{
      if (mounted && !_isDisposed) {
        widget.resetInactivityTimer?.call();
        await dbHelper.clearUnpaidItems();
        _focusBarcodeField();
      }
    });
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
// Add this new method to clean up existing processes
Future<void> _cleanupExistingCameraProcesses() async {
  try {
    // Use killall to terminate any existing libcamera-vid processes
    final result = await Process.run('killall', ['libcamera-vid']);
    if (result.exitCode == 0) {
      print('Killed existing libcamera-vid processes on page entry');
      // Wait for processes to fully terminate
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

              /*if (_capturedFrames[_currentCameraIndex]!.length < _maxFramesPerCamera) {
                _capturedFrames[_currentCameraIndex]!.add(frame);
                final frameNumber = _capturedFrames[_currentCameraIndex]!.length;
                print('Capturing frame $frameNumber for camera $_currentCameraIndex');
                _saveFrame(frame, _currentCameraIndex, frameNumber);
              } else {
                print('Max frames ($_maxFramesPerCamera) reached for camera $_currentCameraIndex');
              }*/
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

 // Modify your _startCamera method
Future<void> _startCamera(int cameraIndex) async {
  try {
    // Kill any existing process
    if (_libcameraProcess != null) {
      _libcameraProcess!.kill(ProcessSignal.sigkill); // Force kill with SIGKILL
      print('Previous libcamera-vid stopped');
      
      // Wait for process to fully terminate
      await Future.delayed(const Duration(seconds: 2));
      _libcameraProcess = null;
    }

    // Run ps command to check if any libcamera-vid is still running
    final psResult = await Process.run('ps', ['aux', '|', 'grep', 'libcamera-vid']);
    if (psResult.stdout.toString().contains('libcamera-vid')) {
      print('Found lingering libcamera-vid process, killing it');
      await Process.run('killall', ['libcamera-vid']);
      await Future.delayed(const Duration(seconds: 1));
    }

    // Start new process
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

  void _loadProducts() {
    if (_isDisposed || !mounted) return;
    setState(() {
      _products = List.generate(5, (index) {
        double price = (index + 1) * 5.99;
        return {
          'id': index + 1,
          'name': 'Product ${index + 1}',
          'price': price,
          'quantity': 1,
          'total': price,
          'image': 'images/product_${index + 1}.png',
        };
      });
      _calculateTotal();
    });
  }

  // Update the _calculateTotal method:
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

double _discountAmount = 0.0;
  void _addProduct(Map<String, dynamic> product) async{
 if (_isDisposed || !mounted) return;
  
  await _initializeInvoice();
  
  final id = product['id'];
  final isProductUnpaid = await dbHelper.isProductInUnpaidInvoice(id);
  
  if (isProductUnpaid) {
    // Remove the existing unpaid entry before adding new one
    await dbHelper.removeFromInvoice(_currentInvoiceCode, id);
    print('Removed existing unpaid entry for product $id');
  }
  // Ensure all required fields have default values
  final price = product['price'] ?? 0.0;
  final finalPrice = product['finalPrice'] ?? price; // Default to price if finalPrice not provided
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
        'id': id    ,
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
   // Add to invoice database
  try {
    await dbHelper.addToInvoice(_currentInvoiceCode, id);
    print('Added product $id to invoice $_currentInvoiceCode');
  } catch (e) {
    print('Error adding to invoice: $e');
  }
    // Show product added confirmation
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Added: ${product['name']}'),
          if (product['description'] != null && product['description'].isNotEmpty) 
            Text(product['description'], style: const TextStyle(fontSize: 12)),
          Text('\$${product['price'].toStringAsFixed(2)}', 
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
      duration: const Duration(seconds: 2),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
 // Modify _removeProduct to remove from invoice
void _removeProduct(int productId) async {
  if (_isDisposed || !mounted) return;
  
  setState(() {
    _products.removeWhere((product) => product['id'] == productId);
    _calculateTotal();
  });

  // Remove from invoice database
  try {
    await dbHelper.removeFromInvoice(_currentInvoiceCode, productId);
    print('Removed product $productId from invoice $_currentInvoiceCode');
  } catch (e) {
    print('Error removing from invoice: $e');
  }
}
// Add this method to handle checkout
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
                // Mark invoice as paid
                await dbHelper.markInvoiceAsPaid(_currentInvoiceCode);
                print('Invoice $_currentInvoiceCode marked as paid');
                
                // Reset for next customer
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

  // Simplified barcode scanning logic
  void _onBarcodeSubmitted(String barcode) async {
    if (_isDisposed || !mounted || barcode.isEmpty) return;
    
    // Clear the text field
    _barcodeController.clear();
    
    // Process the barcode
    try {
      // Show loading indicator
      setState(() => _isScanning = true);
      
      // Check database for product
      final product = await dbHelper.getProductByBarcode(barcode);
      
      if (_isDisposed || !mounted) return;
      
      if (product != null) {
        // Product found - add to cart
        _addProduct(product);
      } else {
        // Product not found - show dialog
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('Product Not Found'),
            content: Text('Barcode "$barcode" not in database'),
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
      
      // Show error dialog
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
        // When the barcode scanner finishes scanning, it usually sends an Enter key
        // This will trigger the onSubmitted callback
        onSubmitted: _onBarcodeSubmitted,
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
  _isDisposed = true;
  _isLayoutComplete = false;
  _barcodeFocusNode.dispose();
  _barcodeController.dispose();
  
  // Kill camera process
  if (_libcameraProcess != null) {
    _libcameraProcess!.kill(ProcessSignal.sigkill);
    _libcameraProcess = null;
  }
  
  // Make absolutely sure no processes remain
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
                            Container(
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
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text(
                                    'Special Offers',
                                    style: TextStyle(
                                        fontSize: 20, fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    margin: const EdgeInsets.symmetric(horizontal: 20),
                                    decoration: BoxDecoration(
                                      color: Colors.red.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      '20% OFF on all fresh fruits today!',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.red),
                                      textAlign: TextAlign.center,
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
                                      child: ListView.builder(
                                        itemCount: 5,
                                        itemBuilder: (context, index) {
                                          return ListTile(
                                            leading: CircleAvatar(
                                              backgroundColor: Colors.amber,
                                              child: Text('${index + 1}'),
                                            ),
                                            title: Text('Daily Offer ${index + 1}'),
                                            subtitle: Text('\$${(index + 1) * 5.99}'),
                                            trailing: IconButton(
                                              icon: const Icon(Icons.add_shopping_cart),
                                              onPressed: () {
                                                _addProduct({
                                                  'id': 100 + index,
                                                  'name': 'Daily Offer ${index + 1}',
                                                  'price': (index + 1) * 5.99,
                                                });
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
                                  color: Colors.green.withOpacity(0.7),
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
                                          color: Colors.green,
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
                                            final image =product['image'];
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
                                                        image: FileImage(File(image)),fit: BoxFit.cover,
                                                        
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
                                                        child: Text('(A)', style: TextStyle(fontSize: 12, color: Colors.grey)),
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
                                    backgroundColor: Colors.green,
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
              ],
            ),
          ),
        );
      },
    );
  }
}