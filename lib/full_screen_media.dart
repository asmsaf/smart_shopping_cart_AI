import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'localization.dart';
import 'dart:async';
import 'dart:convert';           // ← ADD THIS
import 'package:http/http.dart' as http;  // ← ADD THIS

class FullScreenMedia extends StatefulWidget {
  final String? imageUrl;
  final VoidCallback? onAdShown;
  final VoidCallback? onAdClosed;
  final Duration refreshInterval; // How often to check for new ad
  const FullScreenMedia({
    super.key,
    required this.imageUrl,
    this.onAdShown,
    this.onAdClosed,
    this.refreshInterval = const Duration(minutes: 2), // Default: every 2 minutes
  });

  @override
  State<FullScreenMedia> createState() => _FullScreenMediaState();
}

class _FullScreenMediaState extends State<FullScreenMedia> {
  String? _currentImageUrl;
  Timer? _refreshTimer;
  void _handleUserInteraction() {
    print('User gesture detected → closing full-screen ad (Overlay mode)');
     _refreshTimer?.cancel();
    // This is the ONLY way to close when using OverlayEntry:
    // Call the callback that was passed from the parent
    widget.onAdClosed?.call();
  }

  @override
  void initState() {
    super.initState();
    widget.onAdShown?.call();
    _startAdRefresh();
  }

  @override
  void dispose() {
    print('FullScreenMedia: Disposing');
    _refreshTimer?.cancel();
    // Do NOT call onAdShown here — it's wrong (you had it by mistake earlier)
    widget.onAdClosed?.call(); // better place if you want to signal closed
    super.dispose();
  }
  void _startAdRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(widget.refreshInterval, (_) {
      _fetchNewAd();
    });
  }
  
  Future<void> _fetchNewAd() async {
    try {
      // Call the same endpoint used in MainAppScreen
      final response = await http.get(Uri.parse('http://localhost:5000/ads'));
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final newImageUrl = data['image_url'] as String?;

        if (newImageUrl != null && newImageUrl != _currentImageUrl && mounted) {
          setState(() {
            _currentImageUrl = newImageUrl;
          });
          print('🔄 FullScreenMedia: Updated ad to new image');
        }
      }
    } catch (e) {
      print('⚠️ Failed to refresh ad: $e');
    }
  }
  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        _handleUserInteraction();
        return false;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: _handleUserInteraction,
          onPanDown: (_) => _handleUserInteraction(),
          behavior: HitTestBehavior.opaque,
          child: SizedBox.expand(
            child: Center(
              child: _currentImageUrl == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : CachedNetworkImage(
                      imageUrl: _currentImageUrl!,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => const CircularProgressIndicator(color: Colors.white),
                      errorWidget: (context, url, error) => _buildErrorWidget(),
                    ),
            ),
          ),
        ),
      ),
    );
  }
  Widget _buildErrorWidget() {
    return GestureDetector(
      onTap: _handleUserInteraction,
      child: Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('images/logo.png', height: 300),
              const SizedBox(height: 32),
              Text(
                AppLocalizations.of(context)?.translate('failed_to_load_image_ad') ?? 'Failed to load ad',
                style: const TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 25),
              const Text(
                'Tap anywhere to go back',
                style: TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}