import 'package:flutter/services.dart';

class EmbeddedCamera {
  static const MethodChannel _channel = MethodChannel('com.example.camera');
  
  static Future<Map<String, int>> startCameras() async {
    final textures = await _channel.invokeMethod<Map<dynamic, dynamic>>('startCameras');
    return {
      'textureId1': textures?['textureId1'] as int,
      'textureId2': textures?['textureId2'] as int,
    };
  }
}