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
    print('FullScreenMedia: User interacted, popping back');
    Navigator.pop(context);
  }

  @override
  void dispose() {
    print('FullScreenMedia: Disposing');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    print('FullScreenMedia: Building with imageUrl: ${widget.imageUrl}');
    return Scaffold(
      backgroundColor: Colors.black.withOpacity(1.0),
      body: GestureDetector(
        onTap: _handleUserInteraction,
        onPanDown: (_) => _handleUserInteraction(),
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
    );
  }
}