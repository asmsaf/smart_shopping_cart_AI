import 'package:flutter/material.dart';
import 'bluetooth_service.dart';
import 'logging_service.dart';

class MapScreen extends StatefulWidget {
  final BluetoothService bluetoothService;

  const MapScreen({required this.bluetoothService, Key? key}) : super(key: key);

  @override
  _MapScreenState createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late LoggingService log;

  @override
  void initState() {
    super.initState();
    log = LoggingService();
    widget.bluetoothService.startCartTracking(); // Start tracking when screen loads
    // Periodically refresh UI
    Future.doWhile(() async {
      if (!mounted) return false;
      setState(() {});
      await Future.delayed(Duration(seconds: 2));
      return true;
    });
  }

  @override
  void dispose() {
    widget.bluetoothService.stopCartTracking();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Map<String, CartPosition> carts = widget.bluetoothService.getCartPositions();

    return Scaffold(
      appBar: AppBar(
        title: Text('Store Cart Map'),
      ),
      body: Stack(
        children: [
          // Background map (replace with your store floor plan)
          Container(
            width: 400,
            height: 400,
            color: Colors.grey[300], // Placeholder
            child: Image.asset(
              'assets/store_map.png', // Add your map image to assets
              fit: BoxFit.cover,
            ),
          ),
          // Cart markers
          ...carts.values.map((cart) {
            return Positioned(
              left: cart.x,
              top: cart.y,
              child: Tooltip(
                message: cart.cartId,
                child: Icon(
                  Icons.shopping_cart,
                  color: Colors.blue,
                  size: 30,
                ),
              ),
            );
          }).toList(),
        ],
      ),
    );
  }
}