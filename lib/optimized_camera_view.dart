import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'  ;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart'; // For compute()



// ========================================
// OPTIMIZED CAMERA VIEW WIDGET
// ========================================
class OptimizedCameraView extends StatefulWidget {
  final Stream<Uint8List?> frameStream;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final BoxFit fit;
  final String noStreamMessage;

  const OptimizedCameraView({
    Key? key,
    required this.frameStream,
    this.width = 480,
    this.height = 348,
    this.borderRadius,
    this.fit = BoxFit.cover,
    this.noStreamMessage = 'No stream available',
  }) : super(key: key);

  @override
  State<OptimizedCameraView> createState() => _OptimizedCameraViewState();
}

class _OptimizedCameraViewState extends State<OptimizedCameraView> {
  ui.Image? _decodedImage;
  bool _isDecoding = false;
  StreamSubscription<Uint8List?>? _streamSubscription;

  @override
  void initState() {
    super.initState();
    _streamSubscription = widget.frameStream.listen(_onFrame);
  }

  void _onFrame(Uint8List? frame) async {
    if (frame == null || _isDecoding || !mounted) return;
    
    _isDecoding = true;
    
    try {
      // ✅ Decode in background with downsampling
      final codec = await ui.instantiateImageCodec(
        frame,
        targetWidth: widget.width.toInt(),
        targetHeight: widget.height.toInt(),
      );
      
      final frameInfo = await codec.getNextFrame();
      
      if (mounted) {
        setState(() {
          _decodedImage?.dispose(); // ✅ Dispose old image
          _decodedImage = frameInfo.image;
        });
      } else {
        frameInfo.image.dispose();
      }
      
      codec.dispose();
    } catch (e) {
      print('Frame decode error: $e');
    }
    
    _isDecoding = false;
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    _decodedImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_decodedImage == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: Colors.black,
        child: Center(
          child: widget.noStreamMessage.isEmpty
              ? const Icon(Icons.videocam_off, color: Colors.white54, size: 40)
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.videocam_off, color: Colors.white54, size: 40),
                    const SizedBox(height: 8),
                    Text(
                      widget.noStreamMessage,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: widget.borderRadius ?? BorderRadius.zero,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.width, widget.height),
          painter: _ImagePainter(_decodedImage!, widget.fit),
        ),
      ),
    );
  }
}

class _ImagePainter extends CustomPainter {
  final ui.Image image;
  final BoxFit fit;

  _ImagePainter(this.image, this.fit);

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      fit: fit,
      filterQuality: FilterQuality.low, // ✅ Use low quality for live feed
    );
  }

  @override
  bool shouldRepaint(_ImagePainter old) => old.image != image;
}