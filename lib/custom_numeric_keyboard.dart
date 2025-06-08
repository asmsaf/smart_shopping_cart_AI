import 'package:flutter/material.dart';
import 'localization.dart';

class CustomKeyboard extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onDone;
  final Locale locale;
  final String? doneText;

  const CustomKeyboard({
    super.key,
    required this.controller,
    required this.onDone,
    required this.locale,
    this.doneText,
  });

  @override
  _CustomKeyboardState createState() => _CustomKeyboardState();
}

class _CustomKeyboardState extends State<CustomKeyboard> {
  bool _isShiftEnabled = false;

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

  List<List<String>> _getKeyboardLayout(Locale locale) {
    switch (locale.languageCode) {
      case 'fr':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['a', 'z', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['q', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'm'],
          ['Shift', 'w', 'x', 'c', 'v', 'b', 'n', 'ç', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', 'é', 'è', 'ê', 'à', 'ù', '.'],
        ];
      case 'gr':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['α', 'β', 'γ', 'δ', 'ε', 'ζ', 'η', 'θ', 'ι', 'κ'],
          ['λ', 'μ', 'ν', 'ξ', 'ο', 'π', 'ρ', 'σ', 'τ', 'υ'],
          ['Shift', 'φ', 'χ', 'ψ', 'ω', 'ς', 'q', 'w', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '΄', '¨', '.', '`', '~'],
        ];
      case 'es':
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
      case 'de':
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
      case 'tr':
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
      case 'zh':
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
      case 'ar':
        return [
          ['١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩', '٠'],
          ['ض', 'ص', 'ث', 'ق', 'ف', 'غ', 'ع', 'ه', 'خ', 'ح'],
          ['ج', 'د', 'ذ', 'ر', 'ز', 'و', 'ة', 'ت', 'ن', 'م'],
          ['Shift', 'ل', 'ب', 'ي', 'س', 'ش', 'ظ', 'ط', '⌫'],
          ['!', '#', '\$', '%', '&', '*', '(', ')', '-', '_'],
          ['+', '=', ',', '/', '\\', '|', '{', '}', '[', ']'],
          ['"', "'", ':', ';', '؟', 'ك', 'أ', 'إ', 'آ', '.'],
          ['`', '~'],
        ];
      case 'it':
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
      default:
        return [
          ['~', '!', '#', '\$', '%', '&','1', '2', '3', '4', '5', '6', '7', '8', '9', '0','(', ')','*'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '|', '{', '}', '[', ']', '-', '_','+', '='],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '"', "'", '.', '|', '{', '}', '[', ']', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', ':', ';', '?', '>', '<', '`',',', '/', '\\'],
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardLayout = _getKeyboardLayout(widget.locale);
    final isRtl = widget.locale.languageCode == 'ar';
    final screenWidth = MediaQuery.of(context).size.width;

    // Calculate key width based on screen width
    final baseKeyWidth = screenWidth / 25; // Increased divisor for smaller keys
    final shiftKeyWidth = baseKeyWidth * 1.5; // Shift key slightly wider
    final spaceKeyWidth = baseKeyWidth * 6; // Space bar width
    const keyHeight = 55.0; // Fixed height for keys

    return GestureDetector(
      onTap: () {}, // Absorb taps
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxHeight: 360, // Total height limit
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8), // Reduced padding
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: SingleChildScrollView(
              // Allow scrolling if content slightly exceeds
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Keyboard rows
                  ...keyboardLayout.map((row) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6), // Reduced spacing
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: row.map((key) {
                          return _buildKey(
                            key,
                            width: key == 'Shift' ? shiftKeyWidth : baseKeyWidth,
                            height: keyHeight,
                          );
                        }).toList(),
                      ),
                    );
                  }),
                  // Space bar
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildKey(
                          ' ',
                          width: spaceKeyWidth,
                          height: keyHeight,
                          label: '',
                        ),
                      ],
                    ),
                  ),
                  // Done/Search button
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: ElevatedButton(
                      onPressed: widget.onDone,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 4,
                      ),
                      child: Text(
                        widget.doneText ??
                            (AppLocalizations.of(context)?.translate('done') ?? 'Done'),
                        style: const TextStyle(
                          fontSize: 15, // Smaller font
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKey(
    String value, {
    required double width,
    required double height,
    String? label,
  }) {
    String displayValue = (_isShiftEnabled && _isLetter(value)) ? value.toUpperCase() : value;
    if (label != null) {
      displayValue = label;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: GestureDetector(
        onTap: () => _onKeyPress(value),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: value == 'Shift' && _isShiftEnabled ? Colors.blue.shade300 : Colors.white,
            borderRadius: BorderRadius.circular(8), // Slightly smaller radius
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.4),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: Text(
              displayValue,
              style: TextStyle(
                fontSize: value == 'Shift' || value == '⌫' ? width * 0.3 : width * 0.40, // Smaller font
                fontWeight: FontWeight.normal,
                color: Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}