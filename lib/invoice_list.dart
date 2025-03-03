import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async'; // Import for Timer
import 'database_helper.dart';
String cartSerialNumber="";
int code_store=0;
double tax=0.0;
int code_unit_weight=0;
final DatabaseHelper dbHelper = DatabaseHelper();
class InvoiceList extends StatefulWidget {
  const InvoiceList({super.key});

  @override
  _InvoiceListState createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> {
  static const platform = MethodChannel('com.example.gstreamer');
  bool _cameraRunning = false;
  bool _showCamera1 = true;
  Timer? _cameraSwitchTimer;

  @override
  void initState() {
    super.initState();
    _startCamera();
    _startCameraSwitchTimer();
    _getinfoneeded();

  }
  void _getinfoneeded() async {
    cartSerialNumber = await dbHelper.getRaspberryPiSerial();
    Map<String, dynamic>? storeDetails = await dbHelper.getStoreDetailsByCodeCart(cartSerialNumber);

    if (storeDetails != null) {
      code_store=storeDetails['code_store'];
      tax=storeDetails['tax'];
      code_unit_weight=storeDetails['code_unit_weight'];
    }
  }
  void _startCamera() async {
    try {
      await platform.invokeMethod('startCamera');
      setState(() {
        _cameraRunning = true;
      });
    } on PlatformException catch (e) {
      print("Failed to start camera: ${e.message}");
    }
  }

  void _stopCamera() async {
    try {
      await platform.invokeMethod('stopCamera');
      setState(() {
        _cameraRunning = false;
      });
    } on PlatformException catch (e) {
      print("Failed to stop camera: ${e.message}");
    }
  }

  void _startCameraSwitchTimer() {
    _cameraSwitchTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (mounted) {
        setState(() {
          _showCamera1 = !_showCamera1;
        });
      }
    });
  }

  @override
  void dispose() {
    _stopCamera();
    _cameraSwitchTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      /*appBar: AppBar(

        backgroundColor: Colors.transparent, // Transparent app bar
        elevation: 10, // Remove app bar shadow
      ),*/
      body: Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage('images/SplashBackground.png'), // Replace with your background image
            fit: BoxFit.cover, // Cover the entire screen
          ),
        ),
        child: Row(
          children: [
            // Left side: Camera view, offer ads, and daily product offers
            SizedBox(
              width: 350, // Fixed width for the left side
              child: Column(
                children: [
                  // Camera view (350x300)
                  Container(
                    width: 350,
                    height: 200,
                    margin: const EdgeInsets.all(16), // Add margin for spacing
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7), // Semi-transparent black
                      borderRadius: BorderRadius.circular(12), // Rounded corners
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5), // Shadow color
                          blurRadius: 10, // Shadow blur
                          offset: Offset(4, 4), // Shadow position
                        ),
                      ],
                    ),
                    child: _cameraRunning
                        ? Center(
                      child: Text(
                        _showCamera1 ? 'Camera 1 Feed' : 'Camera 2 Feed',
                        style: TextStyle(color: Colors.white),
                      ),
                    )
                        : Center(
                      child: Text(
                        'Camera Off',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                  // Offer ads (350x300)
                  Container(
                    width: 350,
                    height: 200,
                    margin: const EdgeInsets.all(16), // Add margin for spacing
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.8), // Semi-transparent white
                      borderRadius: BorderRadius.circular(12), // Rounded corners
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5), // Shadow color
                          blurRadius: 10, // Shadow blur
                          offset: Offset(4, 4), // Shadow position
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'Offer Ads',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  // Daily product offers (below offer ads)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.all(16), // Add margin for spacing
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.8), // Semi-transparent white
                        borderRadius: BorderRadius.circular(12), // Rounded corners
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.5), // Shadow color
                            blurRadius: 10, // Shadow blur
                            offset: Offset(4, 4), // Shadow position
                          ),
                        ],
                      ),
                      child: ListView.builder(
                        itemCount: 10, // Replace with actual daily offers count
                        itemBuilder: (context, index) {
                          return ListTile(
                            title: Text('Daily Offer ${index + 1}'),
                            subtitle: Text('\$${(index + 1) * 5}.00'),
                            trailing: const Icon(Icons.arrow_forward),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Right side: List of products selected by scanner and AI camera
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(16), // Add margin for spacing
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.8), // Semi-transparent white
                  borderRadius: BorderRadius.circular(12), // Rounded corners
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.5), // Shadow color
                      blurRadius: 10, // Shadow blur
                      offset: Offset(4, 4), // Shadow position
                    ),
                  ],
                ),
                child: ListView.builder(
                  itemCount: 10, // Replace with actual product count
                  itemBuilder: (context, index) {
                    return ListTile(
                      title: Text('Product ${index + 1}'),
                      subtitle: Text('\$${(index + 1) * 10}.00'),
                      trailing: const Icon(Icons.arrow_forward),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}