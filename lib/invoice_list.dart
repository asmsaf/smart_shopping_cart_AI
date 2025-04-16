import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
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

  /*final String _baseDir = '/home/asmsaf/drovver/images/camera';
  Map<int, List<Uint8List>> _capturedFrames = {0: [], 1: []};
  static const int _maxFramesPerCamera = 10;
  static const int _videoDurationSeconds = 60;
  bool _videosRecorded = false;*/

  @override
  void initState() {
    super.initState();
    if (widget.customerInfo != null) {
      print('Customer: ${widget.customerInfo}');
    }
    widget.resetInactivityTimer?.call();
    _getInfoNeeded();
    //_ensureDirectoryExists();
    _startUdpStream();
    _loadProducts();
    //_recordVideos();
  }

  /*Future<void> _ensureDirectoryExists() async {
    final directory = Directory(_baseDir);
    try {
      if (!await directory.exists()) {
        await directory.create(recursive: true);
        print('Created directory: $_baseDir');
      }
      final testFile = File(path.join(_baseDir, 'test.txt'));
      await testFile.writeAsString('test');
      await testFile.delete();
      print('Write permission confirmed for $_baseDir');
    } catch (e) {
      print('Error accessing directory $_baseDir: $e');
    }
  }

  Future<void> _saveFrame(Uint8List frame, int cameraIndex, int frameNumber) async {
    try {
      final fileName = path.join(_baseDir, 'camera${cameraIndex}_frame_$frameNumber.jpg');
      final file = File(fileName);
      await file.writeAsBytes(frame);
      print('Saved frame: $fileName (${frame.length} bytes)');
    } catch (e) {
      print('Error saving frame for camera $cameraIndex, frame $frameNumber: $e');
    }
  }

  Future<void> _recordVideo(int cameraIndex) async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = path.join(_baseDir, 'camera${cameraIndex}_video_$timestamp.mp4');
      print('Starting video recording for camera $cameraIndex: $fileName');

      // Stop UDP stream to free camera resources
      if (_libcameraProcess != null) {
        _libcameraProcess!.kill();
        _libcameraProcess = null;
        print('Stopped UDP stream for video recording');
        await Future.delayed(Duration(seconds: 2));
      }

      final process = await Process.start(
        'libcamera-vid',
        [
          '-t', (_videoDurationSeconds * 1000).toString(), // 60 seconds in milliseconds
          '--width', '1280',
          '--height', '720',
          '--framerate', '15',
          '--codec', 'h264', // Switch back to H.264 for MP4
          '--camera', cameraIndex.toString(),
          '-o', fileName,
        ],
      );

      StringBuffer errorOutput = StringBuffer();
      process.stdout.transform(utf8.decoder).listen((data) {
        print('libcamera-vid output (camera $cameraIndex): $data');
      });
      process.stderr.transform(utf8.decoder).listen((data) {
        errorOutput.write(data);
        print('libcamera-vid error (camera $cameraIndex): $data');
      });

      final exitCode = await process.exitCode;
      if (exitCode != 0) {
        print('Video recording failed for camera $cameraIndex with exit code $exitCode: $errorOutput');
        return;
      }

      final file = File(fileName);
      final fileSize = await file.length();
      if (await file.exists() && fileSize > 100000) { // Expect ~100 KB+ for a 1-min video
        print('Finished recording video for camera $cameraIndex: $fileName ($fileSize bytes)');
      } else {
        print('Video file is too small or missing for camera $cameraIndex: $fileName ($fileSize bytes)');
      }

      // Restart UDP stream
      if (_isStreaming) {
        print('Restarting UDP stream after video recording');
        await _startCamera(_currentCameraIndex);
      }
    } catch (e) {
      print('Error recording video for camera $cameraIndex: $e');
    }
  }

  Future<void> _recordVideos() async {
    if (_videosRecorded) return;
    _videosRecorded = true;

    print('Starting video recording process for both cameras');
    await _recordVideo(0); // Record camera 0
    await _recordVideo(1); // Record camera 1
    print('Completed video recording process for both cameras');
  }*/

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

  Future<void> _startCamera(int cameraIndex) async {
    try {
      if (_libcameraProcess != null) {
        _libcameraProcess!.kill();
        print('Previous libcamera-vid stopped');
        await Future.delayed(Duration(seconds: 2));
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

  void _stopUdpStream() {
    _switchTimer?.cancel();
    _udpSocket?.close();
    if (_libcameraProcess != null) {
      _libcameraProcess!.kill();
      print('libcamera-vid stopped');
      _libcameraProcess = null;
    }
    setState(() => _isStreaming = false);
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

  void _calculateTotal() {
    double subtotal =
        _products.fold(0, (sum, product) => sum + (product['total'] as double));
    setState(() {
      _total = subtotal + (subtotal * tax / 100);
    });
  }

  void _addProduct(Map<String, dynamic> product) {
    setState(() {
      bool found = false;
      for (var i = 0; i < _products.length; i++) {
        if (_products[i]['id'] == product['id']) {
          _products[i]['quantity'] = (_products[i]['quantity'] as int) + 1;
          _products[i]['total'] =
              (_products[i]['quantity'] as int) * (_products[i]['price'] as double);
          found = true;
          break;
        }
      }
      if (!found) {
        _products.add({
          ...product,
          'quantity': 1,
          'total': product['price'],
        });
      }
      _calculateTotal();
    });
  }

  void _removeProduct(int productId) {
    setState(() {
      _products.removeWhere((product) => product['id'] == productId);
      _calculateTotal();
    });
  }

  void _updateQuantity(int productId, int quantity) {
    if (quantity <= 0) {
      _removeProduct(productId);
      return;
    }
    setState(() {
      for (var i = 0; i < _products.length; i++) {
        if (_products[i]['id'] == productId) {
          _products[i]['quantity'] = quantity;
          _products[i]['total'] = quantity * (_products[i]['price'] as double);
          break;
        }
      }
      _calculateTotal();
    });
  }

  @override
  void dispose() {
    _stopUdpStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        print('Pointer down detected in InvoiceList');
        widget.resetInactivityTimer?.call();
      },
      onPointerMove: (_) {
        print('Pointer move detected in InvoiceList');
        widget.resetInactivityTimer?.call();
      },
      child: Scaffold(
        body: Container(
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
                                        print('Add to cart pressed for Daily Offer ${index + 1}');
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
                                  return Card(
                                    margin: const EdgeInsets.symmetric(
                                        vertical: 5, horizontal: 10),
                                    elevation: 2,
                                    child: ListTile(
                                      leading: Container(
                                        width: 50,
                                        height: 50,
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade200,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Center(
                                          child: Text(
                                            product['name'].substring(0, 1),
                                            style: const TextStyle(fontSize: 24),
                                          ),
                                        ),
                                      ),
                                      title: Text(product['name']),
                                      subtitle: Text(
                                          '\$${product['price'].toStringAsFixed(2)} each'),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(Icons.remove),
                                            onPressed: () {
                                              print('Remove pressed for ${product['name']}');
                                              _updateQuantity(
                                                product['id'],
                                                (product['quantity'] as int) - 1,
                                              );
                                            },
                                          ),
                                          Text(
                                            '${product['quantity']}',
                                            style: const TextStyle(fontSize: 16),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.add),
                                            onPressed: () {
                                              print('Add pressed for ${product['name']}');
                                              _updateQuantity(
                                                product['id'],
                                                (product['quantity'] as int) + 1,
                                              );
                                            },
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            '\$${product['total'].toStringAsFixed(2)}',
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
                          onPressed: _products.isEmpty
                              ? null
                              : () {
                                  print('Checkout button pressed');
                                  showDialog(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: const Text('Checkout'),
                                      content: Text(
                                          'Proceed to payment for \$${_total.toStringAsFixed(2)}?'),
                                      actions: [
                                        TextButton(
                                          onPressed: () {
                                            print('Checkout canceled');
                                            Navigator.pop(context);
                                          },
                                          child: const Text('Cancel'),
                                        ),
                                        TextButton(
                                          onPressed: () {
                                            print('Checkout confirmed');
                                            Navigator.pop(context);
                                          },
                                          child: const Text('Confirm'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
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
      ),
    );
  }
}