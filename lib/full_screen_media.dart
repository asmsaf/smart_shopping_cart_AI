import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'localization.dart';

class FullScreenMedia extends StatefulWidget {
  final String? imageUrl;
  final VoidCallback? onAdShown;
  final VoidCallback? onAdClosed;

  const FullScreenMedia({
    super.key,
    required this.imageUrl,
    this.onAdShown,
    this.onAdClosed,
  });

  @override
  State<FullScreenMedia> createState() => _FullScreenMediaState();
}

class _FullScreenMediaState extends State<FullScreenMedia> {
  void _handleUserInteraction() {
    print('User gesture detected → closing full-screen ad (Overlay mode)');

    // This is the ONLY way to close when using OverlayEntry:
    // Call the callback that was passed from the parent
    widget.onAdClosed?.call();
  }

  @override
  void initState() {
    super.initState();
    widget.onAdShown?.call();
  }

  @override
  void dispose() {
    print('FullScreenMedia: Disposing');
    // Do NOT call onAdShown here — it's wrong (you had it by mistake earlier)
    widget.onAdClosed?.call(); // better place if you want to signal closed
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        print('Hardware back pressed on ad → treating as user interaction');
        _handleUserInteraction();
        return false;
      },
      child: Scaffold(
        backgroundColor: Colors.black.withOpacity(1.0),
        body: GestureDetector(
          onTap: _handleUserInteraction,
          onPanDown: (_) => _handleUserInteraction(),
          onDoubleTap: _handleUserInteraction,
          behavior: HitTestBehavior.opaque, // important for full-screen coverage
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
                      errorWidget: (context, url, error) => GestureDetector(
                        onTap: _handleUserInteraction,
                        child: Container(
                          color: Colors.black,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Image.asset(
                                  'images/logo.png',
                                  height: 300,
                                ),
                                const SizedBox(height: 32),
                                Text(
                                  AppLocalizations.of(context)?.translate('failed_to_load_image_ad') ??
                                      'Failed to load image',
                                  style: const TextStyle(color: Colors.white70, fontSize: 18),
                                ),
                                const SizedBox(height: 25),
                                Text(
                                  AppLocalizations.of(context)?.translate('tap_anywhere_to_go_back') ??
                                      'Tap anywhere to go back',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 40,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                const Icon(Icons.swipe, color: Colors.white54, size: 70),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}