import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

class FullScreenMedia extends StatefulWidget {
  final String? imageUrl;

  const FullScreenMedia({
    super.key,
    required this.imageUrl,
  });

  @override
  _FullScreenMediaState createState() => _FullScreenMediaState();
}

class _FullScreenMediaState extends State<FullScreenMedia> {
  void _handleUserInteraction() {
    print('User gesture detected → removing ALL ad layers');
    
    // Pop everything that is a full-screen ad
    Navigator.popUntil(context, (route) {
      return route.settings.name != 'full_screen_ad';
    });
  }

  @override
  void dispose() {
    print('FullScreenMedia: Disposing');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        print('Hardware back pressed on ad → treating as user interaction');
        _handleUserInteraction();
        return false; // We already handled the pop
      },
    child:  Scaffold(
      backgroundColor: Colors.black.withOpacity(1.0),
      body: GestureDetector(
        onTap: _handleUserInteraction,
        onPanDown: (_) => _handleUserInteraction(),
        onDoubleTap: _handleUserInteraction,
        child: SizedBox.expand(
          child: Center(
            child: widget.imageUrl == null
                ? const CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  )
                : CachedNetworkImage(
                    imageUrl: widget.imageUrl!,
                    fit: BoxFit.cover,
                    placeholder: (context, url) => const CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                    errorWidget: (context, url, error) => const Icon(
                      Icons.error,
                      color: Colors.white,
                      size: 48,
                    ),
                  ),
          ),
        ),
      ),
     ),
    );
  }
}