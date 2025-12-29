import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';


class CameraView extends StatefulWidget {
  final Stream<Uint8List?> frameStream;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final String noStreamMessage;

  const CameraView({
    Key? key,
    required this.frameStream,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.noStreamMessage = 'No stream available',
  }) : super(key: key);

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView> {
  Uint8List? _currentFrame;
  StreamSubscription<Uint8List?>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.frameStream.listen((frame) {
      if (mounted && frame != null) {
        setState(() => _currentFrame = frame); // ← ONLY rebuilds THIS widget!
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_currentFrame != null) {
      return ClipRRect(
        borderRadius: widget.borderRadius ?? BorderRadius.zero,
        child: Image.memory(
          _currentFrame!,
          gaplessPlayback: true,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
        ),
      );
    }

    return Center(
      child: Text(
        widget.noStreamMessage,
        style: const TextStyle(color: Colors.white),
      ),
    );
  }
}