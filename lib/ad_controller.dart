import 'package:flutter/material.dart';

OverlayEntry? currentAdOverlay;
bool adIsShowing = false;

void showAdOverlay(OverlayEntry overlay) {
  currentAdOverlay = overlay;
  adIsShowing = true;
}

void closeAdOverlay() {
  currentAdOverlay?.remove();
  currentAdOverlay = null;
  adIsShowing = false;
  print("Ad overlay fully closed via global controller");
}