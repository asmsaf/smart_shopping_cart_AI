import 'package:flutter/material.dart';
import 'localization.dart';

class CustomKeyboard extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onDone;
  final Locale locale;

  const CustomKeyboard({
    super.key,
    required this.controller,
    required this.onDone,
    required this.locale,
  });

  @override
  _CustomKeyboardState createState() => _CustomKeyboardState();
}

class _CustomKeyboardState extends State<CustomKeyboard> {
  bool _isShiftEnabled = false; // Toggle for uppercase/lowercase

  void _onKeyPress(String value) {
    if (value == '⌫') {
      if (widget.controller.text.isNotEmpty) {
        widget.controller.text = widget.controller.text.substring(0, widget.controller.text.length - 1);
      }
    } else if (value == 'Shift') {
      setState(() {
        _isShiftEnabled = !_isShiftEnabled;
      });
    } else {
      String output = _isShiftEnabled && _isLetter(value) ? value.toUpperCase() : value;
      widget.controller.text += output;
    }
  }

  bool _isLetter(String value) {
    return RegExp(r'[a-záéíóúñäöüßçğşιηαβγδεζθκλμνξοπρστυφχψωèéòàìù]').hasMatch(value.toLowerCase());
  }

  // Define language-specific key layouts
  List<List<String>> _getKeyboardLayout(Locale locale) {
    switch (locale.languageCode) {
      case 'fr': // French
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['a', 'z', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['q', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'm'],
          ['Shift', 'w', 'x', 'c', 'v', 'b', 'n', 'ç', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', 'é', 'è', 'ê', 'à', 'ù', '.'],
        ];
      case 'gr': // Greek
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['α', 'β', 'γ', 'δ', 'ε', 'ζ', 'η', 'θ', 'ι', 'κ'],
          ['λ', 'μ', 'ν', 'ξ', 'ο', 'π', 'ρ', 'σ', 'τ', 'υ'],
          ['Shift', 'φ', 'χ', 'ψ', 'ω', 'ς', 'q', 'w', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '΄', '¨', '.', '`', '~'],
        ];
      case 'es': // Spanish
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'ñ'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '¿', '¡', 'á', 'é', 'í', 'ó'],
          ['ú', '.', '`', '~'],
        ];
      case 'de': // German
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'z', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'ö'],
          ['Shift', 'y', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', 'ä', 'ü', 'ß', '>', '<', '.'],
          ['`', '~'],
        ];
      case 'tr': // Turkish
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'ı', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'ş'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', 'ğ', 'ü', 'ç', 'ö', 'İ', '.'],
          ['`', '~'],
        ];
      case 'zh': // Chinese (simplified Pinyin + some common characters)
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', ''],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '你', '我', '他', '是', '在', '.'],
          ['的', '了', '`', '~'],
        ];
      case 'ar': // Arabic (basic RTL layout)
        return [
          ['١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩', '٠'], // Arabic numerals
          ['ض', 'ص', 'ث', 'ق', 'ف', 'غ', 'ع', 'ه', 'خ', 'ح'],
          ['ج', 'د', 'ذ', 'ر', 'ز', 'و', 'ة', 'ت', 'ن', 'م'],
          ['Shift', 'ل', 'ب', 'ي', 'س', 'ش', 'ظ', 'ط', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '؟', 'ك', 'أ', 'إ', 'آ', '.'],
          ['`', '~'],
        ];
      case 'it': // Italian
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'ò'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', 'à', 'è', 'é', 'ì', 'ù', '.'],
          ['`', '~'],
        ];
      default: // English (fallback)
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '@'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '?', '>', '<', '`', '~', '.'],
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardLayout = _getKeyboardLayout(widget.locale);
    final isRtl = widget.locale.languageCode == 'ar'; // Right-to-left for Arabic

    return GestureDetector(
      onTap: () {
        // Absorb taps within the keyboard area
      },
      child: Container(
        width: 700,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr, // RTL for Arabic
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...keyboardLayout.map((row) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: row.map((key) {
                      return _buildKey(key, width: key == 'Shift' ? 110 : 50);
                    }).toList(),
                  ),
                );
              }),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: widget.onDone,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue.shade700,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                    ),
                    child: Text(
                      AppLocalizations.of(context)?.translate('done') ?? 'Done',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKey(String value, {double width = 50}) {
    String displayValue = (_isShiftEnabled && _isLetter(value)) ? value.toUpperCase() : value;

    return GestureDetector(
      onTap: () => _onKeyPress(value),
      child: Container(
        width: width,
        height: 50,
        decoration: BoxDecoration(
          color: value == 'Shift' && _isShiftEnabled ? Colors.blue.shade200 : Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withOpacity(0.3),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: Text(
            displayValue,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}