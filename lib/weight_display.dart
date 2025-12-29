import 'dart:async';
import 'package:flutter/material.dart';

class WeightDisplay extends StatefulWidget {
  final Stream<double> weightStream;
  final TextStyle? style;
  final int decimalPlaces;
  final bool showUnit;

  const WeightDisplay({
    Key? key,
    required this.weightStream,
    this.style,
    this.decimalPlaces = 3,
    this.showUnit = true,
  }) : super(key: key);

  @override
  State<WeightDisplay> createState() => _WeightDisplayState();
}

class _WeightDisplayState extends State<WeightDisplay> {
  double _weight = 0.0;
  StreamSubscription<double>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.weightStream.listen((weight) {
      if (mounted) {
        setState(() => _weight = weight); // ← Only rebuilds THIS widget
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
    return Text(
      '${_weight.toStringAsFixed(widget.decimalPlaces)}${widget.showUnit ? ' kg' : 'lbs'}',
      style: widget.style,
    );
  }
}