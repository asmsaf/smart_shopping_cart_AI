import 'dart:async';
import 'package:flutter/services.dart';

typedef ManagerScanCallback = Future<void> Function(String barcode);

class ManagerBarcodeService {
  ManagerBarcodeService._();
  static final ManagerBarcodeService instance = ManagerBarcodeService._();

  bool _installed = false;
  Object? _activeOwner;
  ManagerScanCallback? _activeCallback;

  String _buffer = '';
  Timer? _bufferTimer;

  String? _lastHandledBarcode;
  DateTime? _lastHandledAt;

  void activate({
    required Object owner,
    required ManagerScanCallback onManagerScan,
  }) {
    _activeOwner = owner;
    _activeCallback = onManagerScan;

    if (!_installed) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
      _installed = true;
    }

    _buffer = '';
    _bufferTimer?.cancel();
    print('🔑 ManagerBarcodeService activated for $owner');
  }

  void deactivate(Object owner) {
    if (_activeOwner != owner) return;

    _activeOwner = null;
    _activeCallback = null;
    _buffer = '';
    _bufferTimer?.cancel();

    print('🔑 ManagerBarcodeService deactivated for $owner');
  }

  void disposeService() {
    if (_installed) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
      _installed = false;
    }

    _activeOwner = null;
    _activeCallback = null;
    _buffer = '';
    _bufferTimer?.cancel();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (_activeCallback == null) return false;
    if (event is! KeyDownEvent) return false;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final raw = _buffer;
      _buffer = '';
      _bufferTimer?.cancel();

      if (raw.isNotEmpty) {
        _processBuffer(raw);
      }
      return false;
    }

    final ch = event.character;
    if (ch != null && ch.isNotEmpty) {
      _buffer += ch;

      _bufferTimer?.cancel();
      _bufferTimer = Timer(const Duration(milliseconds: 120), () {
        final raw = _buffer;
        _buffer = '';
        if (raw.isNotEmpty) {
          _processBuffer(raw);
        }
      });
    }

    return false;
  }

  void _processBuffer(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.isEmpty) return;

    // Only manager barcodes
    if (!cleaned.startsWith('999')) return;

    final now = DateTime.now();

    // dedupe same scan
    if (_lastHandledBarcode == cleaned &&
        _lastHandledAt != null &&
        now.difference(_lastHandledAt!) < const Duration(milliseconds: 1500)) {
      print('⚠️ Duplicate manager scan ignored: $cleaned');
      return;
    }

    _lastHandledBarcode = cleaned;
    _lastHandledAt = now;

    final cb = _activeCallback;
    if (cb != null) {
      cb(cleaned);
    }
  }
}