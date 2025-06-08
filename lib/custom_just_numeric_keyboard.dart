import 'package:flutter/material.dart';
import 'localization.dart';


class CustomNumericKeyboard extends StatelessWidget {
  final TextEditingController controller;
  final Function(String)? onKeyPress;

  const CustomNumericKeyboard({super.key, required this.controller,this.onKeyPress,});
  void _onKeyTap(String value) {
    controller.text = controller.text + value;
    controller.selection = TextSelection.fromPosition(
      TextPosition(offset: controller.text.length),
    );
    if (onKeyPress != null) {
      onKeyPress!(value);
    }
  }
  void _onKeyPress(String value) {
    if (value == '⌫') {
      if (controller.text.isNotEmpty) {
        controller.text = controller.text.substring(0, controller.text.length - 1);
      }
    } else {
      controller.text += value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260, // Slightly wider to fit keys comfortably
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [_buildKey('1'), _buildKey('2'), _buildKey('3')],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [_buildKey('4'), _buildKey('5'), _buildKey('6')],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [_buildKey('7'), _buildKey('8'), _buildKey('9')],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [_buildKey('0'), _buildKey('.'), _buildKey('⌫')],
          ),
        ],
      ),
    );
  }

  Widget _buildKey(String value) {
    return GestureDetector(
      onTap: () => _onKeyTap(value),
      child: Container(
        width: 70,
        height: 50,
        decoration: BoxDecoration(
          color: Colors.blue.shade800.withOpacity(0.2),
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}