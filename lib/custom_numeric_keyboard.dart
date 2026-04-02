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

class _CustomKeyboardState extends State<CustomKeyboard>
    with SingleTickerProviderStateMixin {
  bool _isShiftEnabled = false;
  bool _isSymbolMode = false;
  late AnimationController _animationController;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 5000),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, 0.0),
      end: const Offset(-1.0, 0.0),
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleKeyboardMode() {
    setState(() {
      _isSymbolMode = !_isSymbolMode;
      if (_isSymbolMode) {
        _animationController.forward();
      } else {
        _animationController.reverse();
      }
    });
  }

  void _onKeyPress(String value) {
    
    if (value == '⌫') {
      if (widget.controller.text.isNotEmpty) {
        widget.controller.text = widget.controller.text
            .substring(0, widget.controller.text.length - 1);
      }
    } else if (value == 'Shift') {
      setState(() {
        _isShiftEnabled = !_isShiftEnabled;
      });
    } else if (value == 'More') {
      _toggleKeyboardMode();
    } else if (value == 'ABC') {
      _toggleKeyboardMode();
    }else if(value == 'Done'){
      widget.onDone();
    } else {
      String output =
          _isShiftEnabled && _isLetter(value) ? value.toUpperCase() : value;
      widget.controller.text += output;
    }
  }

  bool _isLetter(String value) {
    return RegExp(r'[a-záéíóúñäöüßçğşιηαβγδεζθκλμνξοπρστυφχψωèéòàìù]')
        .hasMatch(value.toLowerCase());
  }

  List<List<String>> _getAlphanumericLayout(Locale locale) {
    switch (locale.languageCode) {
      case 'fr':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['a', 'z', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['q', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'w', 'x', 'c', 'v', 'b', 'n', 'm', 'More'],
        ];
      case 'gr':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['α', 'β', 'γ', 'δ', 'ε', 'ζ', 'η', 'θ', 'ι', 'κ'],
          ['λ', 'μ', 'ν', 'ξ', 'ο', 'π', 'ρ', 'σ', 'τ', '⌫'],
          ['Shift', 'φ', 'χ', 'ψ', 'ω', 'ς', 'q', 'υ', 'More'],
        ];
      case 'es':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'ñ', 'More'],
        ];
      case 'de':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'z', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'y', 'x', 'c', 'v', 'b', 'n', 'm', 'ö', 'More'],
        ];
      case 'tr':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'ı', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'ş', 'More'],
        ];
      case 'zh':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'More'],
        ];
      case 'ar':
        return [
          ['١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩', '٠'],
          ['ض', 'ص', 'ث', 'ق', 'ف', 'غ', 'ع', 'ه', 'خ', 'ح'],
          ['ج', 'د', 'ذ', 'ر', 'ز', 'و', 'ة', 'ت', 'ن', '⌫'],
          ['Shift', 'ل', 'ب', 'ي', 'س', 'ش', 'ظ', 'م', 'More'],
        ];
      case 'it':
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'ò', 'More'],
        ];
      default:
        return [
          ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
          ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
          ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
          ['Shift', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'More'],
        ];
    }
  }

  List<List<String>> _getSymbolLayout(Locale locale) {
    switch (locale.languageCode) {
      case 'fr':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', 'é', 'è', 'ê', 'à', 'ù', '~', '`', '⌫'],
        ];
      case 'gr':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', '΄', '¨', '~', '`', 'ς', 'ω', 'ψ', '⌫'],
        ];
      case 'es':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', '¿', '¡', 'á', 'é', 'í', 'ó', 'ú', '⌫'],
        ];
      case 'de':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', 'ä', 'ü', 'ß', '~', '`', 'ö', 'Ö', '⌫'],
        ];
      case 'tr':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', 'ğ', 'ü', 'ç', 'ö', 'İ', '~', '`', '⌫'],
        ];
      case 'zh':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', '你', '我', '他', '是', '在', '的', '了', '⌫'],
        ];
      case 'ar':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', '؟', 'ك', 'أ', 'إ', 'آ', '~', '`', '⌫'],
        ];
      case 'it':
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', 'à', 'è', 'é', 'ì', 'ù', '~', '`', '⌫'],
        ];
      default:
        return [
          ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
          ['-', '_', '+', '=', '[', ']', '{', '}', '|', '\\'],
          [':', ';', '"', "'", '<', '>', ',', '.', '?', '/'],
          ['ABC', '~', '`', '{', '}', '[', ']', '|', '⌫'],
        ];
    }
  }

  Widget _buildAlphanumericKeyboard() {
    final keyboardLayout = _getAlphanumericLayout(widget.locale);
    final isRtl = widget.locale.languageCode == 'ar';
    final screenWidth = MediaQuery.of(context).size.width;
    final baseKeyWidth = screenWidth / 13;
    final shiftKeyWidth = baseKeyWidth * 1.5;
    final moreKeyWidth = baseKeyWidth * 1.5;  // Changed from 1.2 to 1.5
    const keyHeight = 75.0;

    return Container(
      key: const ValueKey('alphanumeric_keyboard'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Keyboard rows
          ...keyboardLayout.map((row) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: row.map((key) {
                  double keyWidth = baseKeyWidth;
                  if (key == 'Shift') {
                    keyWidth = shiftKeyWidth;
                  } else if (key == 'More') {
                    keyWidth = moreKeyWidth;
                  }
                  
                  return _buildKey(
                    key,
                    width: keyWidth,
                    height: keyHeight,
                  );
                }).toList(),
              ),
            );
          }),
          Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  
                  SizedBox(width: 8), // Gap between Done and Space
                  // Space Bar
                  _buildKey(
                    ' ',
                    width: baseKeyWidth * 6,
                    height: keyHeight,
                    label: '',
                  ),
                  // Done Button
                  _buildKey(
                    AppLocalizations.of(context)?.translate('Done') ?? '',
                    width: baseKeyWidth * 2, // Adjust width as needed
                    height: keyHeight,
                  ),
                ],
              ),
           ),
        ],
      ),
    );
  }

  Widget _buildSymbolKeyboard() {
    final keyboardLayout = _getSymbolLayout(widget.locale);
    final isRtl = widget.locale.languageCode == 'ar';
    final screenWidth = MediaQuery.of(context).size.width;
    final baseKeyWidth = screenWidth / 12;
    final abcKeyWidth = baseKeyWidth * 1.5;  // Changed from 1.2 to 1.5
        const keyHeight = 75.0;

    return Container(
      key: const ValueKey('symbol_keyboard'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Keyboard rows
          ...keyboardLayout.map((row) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: row.map((key) {
                  double keyWidth = baseKeyWidth;
                  if (key == 'ABC') {
                    keyWidth = abcKeyWidth;
                  }
                  
                  return _buildKey(
                    key,
                    width: keyWidth,
                    height: keyHeight,
                  );
                }).toList(),
              ),
            );
          }),
          
           Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Done Button
                  _buildKey(
                    'Done',
                    width: baseKeyWidth * 2, // Adjust width as needed
                    height: keyHeight,
                  ),
                  SizedBox(width: 8), // Gap between Done and Space
                  // Space Bar
                  _buildKey(
                    ' ',
                    width: baseKeyWidth * 6,
                    height: keyHeight,
                    label: '',
                  ),
                ],
              ),
           ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = widget.locale.languageCode == 'ar';

    return GestureDetector(
      onTap: () {},
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxHeight: 520,
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(5),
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Sliding keyboard container
                  SizedBox(
                    height: 520, // Fixed height for keyboard area
                    child: Stack(
                      children: [
                        // Alphanumeric keyboard
                        SlideTransition(
                          position: _slideAnimation,
                          child: _buildAlphanumericKeyboard(),
                        ),
                        // Symbol keyboard
                        SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(1.0, 0.0),
                            end: const Offset(0.0, 0.0),
                          ).animate(CurvedAnimation(
                            parent: _animationController,
                            curve: Curves.easeInOut,
                          )),
                          child: _buildSymbolKeyboard(),
                        ),
                      ],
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

  // Determine key color
  Color keyColor = Colors.white;
  if (value == 'Shift' && _isShiftEnabled) {
    keyColor = Colors.blue.shade600;
  } else if (value == 'More' || value == 'ABC' || value == '⌫') {
    keyColor = Colors.grey.shade300;
  } else if (value == 'Done') {
     keyColor = Colors.grey.shade300;  // Change color for Done button
  }

  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: GestureDetector(
      onTap: () => _onKeyPress(value),
      child: Container(
        width: width,
        height: height + 20,
        decoration: BoxDecoration(
          color: keyColor,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withOpacity(0.8),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Center(
          child: Text(
            displayValue,
            style: TextStyle(
              fontSize: _getKeyFontSize(value, width),
              fontWeight: FontWeight.normal,
              color: Colors.black87,
            ),
          ),
        ),
      ),
    ),
  );
}

 double _getKeyFontSize(String value, double width) {
  if (value == 'Shift' || value == '⌫') {
    return width * 0.3;
  } else if (value == 'More' || value == 'ABC') {
    return width * 0.25;
  } else if (value == 'Done') {
    return width * 0.2; // smaller font for Done
  } else {
    return width * 0.35;
  }
}
}