import 'package:flutter/services.dart' show rootBundle;
import 'dart:convert' show json;
import 'dart:io';
import 'package:flutter/material.dart';

class ThemeManager {
  static ThemeManager? _instance;
  late Map<String, dynamic> _config;

  ThemeManager._();

  static ThemeManager get instance {
    _instance ??= ThemeManager._();
    return _instance!;
  }

  Future<void> loadConfig() async {
    try {
      final String jsonString = await rootBundle.loadString('theme/theme_config.json');
      _config = json.decode(jsonString);
    } catch (e) {
      _config = {
        "dialog": {
          "title": {
            "fontSize": 22.0,
            "color": "#FFFFFF",
            "fontWeight": "bold",
            "letterSpacing": 1.2
          }
        }
      };
    }
  }

  dynamic _getNestedValue(String path) {
    final keys = path.split('.');
    dynamic current = _config;
    
    for (final key in keys) {
      if (current is! Map) return null;
      current = current[key];
    }
    
    return current;
  }

  Color getColor(String path, {String defaultColor = "#000000"}) {
    try {
      final String colorHex = _getNestedValue(path)?.toString() ?? defaultColor;
      return Color(int.parse(colorHex.replaceAll("#", "0xFF")));
    } catch (e) {
      return Color(int.parse(defaultColor.replaceAll("#", "0xFF")));
    }
  }

  double getFontSize(String path, {double defaultSize = 14.0}) {
    return _getNestedValue(path)?.toDouble() ?? defaultSize;
  }

  FontWeight getFontWeight(String path, {FontWeight defaultWeight = FontWeight.normal}) {
    try {
      final String? weightString = _getNestedValue(path)?.toString();
      if (weightString == null) return defaultWeight;
      
      switch (weightString.toLowerCase()) {
        case 'bold':
          return FontWeight.bold;
        case 'normal':
          return FontWeight.normal;
        case 'w100':
          return FontWeight.w100;
        case 'w200':
          return FontWeight.w200;
        case 'w300':
          return FontWeight.w300;
        case 'w400':
          return FontWeight.w400;
        case 'w500':
          return FontWeight.w500;
        case 'w600':
          return FontWeight.w600;
        case 'w700':
          return FontWeight.w700;
        case 'w800':
          return FontWeight.w800;
        case 'w900':
          return FontWeight.w900;
        default:
          return defaultWeight;
      }
    } catch (e) {
      return defaultWeight;
    }
  }

  double getLetterSpacing(String path, {double defaultSpacing = 0.0}) {
    return _getNestedValue(path)?.toDouble() ?? defaultSpacing;
  }

  double getBorderRadius(String path, {double defaultRadius = 8.0}) {
    return _getNestedValue(path)?.toDouble() ?? defaultRadius;
  }

  double getElevation(String path, {double defaultElevation = 0.0}) {
    return _getNestedValue(path)?.toDouble() ?? defaultElevation;
  }

  double getOpacity(String path, {double defaultOpacity = 1.0}) {
    final value = _getNestedValue(path)?.toDouble() ?? defaultOpacity;
    // Ensure opacity is between 0.0 and 1.0
    return value.clamp(0.0, 1.0);
  }

  double getIconSize(String path, {double defaultSize = 24.0}) {
    return _getNestedValue(path)?.toDouble() ?? defaultSize;
  }

  double getNestedValue(String path, {double defaultValue = 0.0}) {
    final value = _getNestedValue(path);
    if (value == null) return defaultValue;
    return double.tryParse(value.toString()) ?? defaultValue;
  }
}