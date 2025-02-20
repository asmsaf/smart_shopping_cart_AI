import 'dart:async';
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
    // Navigate back to the previous screen when the user interacts
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _handleUserInteraction, // Detect tap interaction
        onPanDown: (_) => _handleUserInteraction(), // Detect touch/mouse movement
        child: Center(
          child: widget.imageUrl == null
              ? const CircularProgressIndicator() // Show loading indicator
              : CachedNetworkImage(
            imageUrl: widget.imageUrl!,
            fit: BoxFit.cover,
            placeholder: (context, url) => const CircularProgressIndicator(),
            errorWidget: (context, url, error) => const Icon(Icons.error),
          ),
        ),
      ),
    );
  }
}