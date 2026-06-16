import 'dart:async';

// Required for VoidCallback
import 'package:flutter/foundation.dart';

class InactivityService {
  static final InactivityService _instance = InactivityService._internal();

  factory InactivityService() => _instance;

  InactivityService._internal();

  Timer? _timer;
  VoidCallback? _onTimeout;
  Duration? _currentDuration; // ← we store it ourselves

  bool get isActive => _timer?.isActive ?? false;

  void start(Duration duration, VoidCallback onTimeout) {
    stop(); // clean any previous timer

    _currentDuration = duration;
    _onTimeout = onTimeout;

    _timer = Timer(duration, () {
      //print("Global inactivity timeout fired");
      _onTimeout?.call();
    });

    //print("Inactivity timer started: ${duration.inMinutes} min");
  }

  void reset() {
    if (_timer?.isActive ?? false) {
      //print("Inactivity timer reset (global service)");

      _timer!.cancel();

      // Restart with same duration & callback if we have them
      if (_currentDuration != null && _onTimeout != null) {
        start(_currentDuration!, _onTimeout!);
      }
    } else {
      //print("No active inactivity timer to reset");
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _currentDuration = null;
    //print("Inactivity timer stopped (global service)");
  }
}