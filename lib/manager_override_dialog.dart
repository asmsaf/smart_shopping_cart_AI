import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'localization.dart';
import 'inactivity_service.dart';
import 'dart:io';

Future<void> showManagerOverrideDialogInPlace({
  required BuildContext context,
  required List<Map<String, dynamic>> products,
  required double currentWeight,
  required double expectedWeight,
  required double diffrenceWeightTolerance,
  VoidCallback? onConfirm,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (dialogContext) => ManagerOverrideDialog(
      products: products,
      currentWeight: currentWeight,
      expectedWeight: expectedWeight,
      diffrenceWeightTolerance: diffrenceWeightTolerance,
      onConfirm: onConfirm,
    ),
  );
}
class ManagerOverrideDialog extends StatefulWidget {
  final List<Map<String, dynamic>> products;
  final double currentWeight;
  final double expectedWeight;
  final double diffrenceWeightTolerance;
  final VoidCallback? onConfirm;
  final VoidCallback? onDismiss;

  const ManagerOverrideDialog({
    super.key,
    required this.products,
    required this.currentWeight,
    required this.expectedWeight,
    required this.diffrenceWeightTolerance,
    this.onConfirm,
    this.onDismiss,
  });

  @override
  State<ManagerOverrideDialog> createState() => _ManagerOverrideDialogState();
}

class _ManagerOverrideDialogState extends State<ManagerOverrideDialog> {
  late double _currentWeight;

  @override
  void initState() {
    super.initState();
    _currentWeight = widget.currentWeight;
  }

  Future<void> _refreshWeight() async {
    try {
      InactivityService().reset();
      final response = await http
          .get(Uri.parse('http://localhost:8001/weight'))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data.containsKey('weight')) {
          final newWeight = double.parse(
            data['weight']?.toStringAsFixed(3) ?? '0.0',
          );
          if (mounted) {
            setState(() {
              _currentWeight = newWeight;
            });
          }
        }
      }
    } catch (e) {
      print('❌ Error refreshing weight: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final weightDifference = _currentWeight - widget.expectedWeight;

    Color getWeightDifferenceColor() {
      if (weightDifference.abs() <= 0.002) return Colors.green.shade700;
      return Colors.orange.shade700;
    }

    return WillPopScope(
      onWillPop: () async => false,
      child: Stack(
        children: [
          // Background overlay
          Container(color: Colors.black.withOpacity(0.6)),

          // Main dialog
          Center(
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: MediaQuery.of(context).size.width * 0.85,
                height: MediaQuery.of(context).size.height * 0.85,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    // Header
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade700,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(16),
                          topRight: Radius.circular(16),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.admin_panel_settings,
                            color: Colors.white,
                            size: 40,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)
                                      ?.translate('manager_override') ??
                                  'Manager Override',
                              style: const TextStyle(
                                fontSize: 50,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(width: 52),
                        ],
                      ),
                    ),

                    // Separator
                    Container(
                      height: 1,
                      width: double.infinity,
                      color: Colors.grey.shade300,
                    ),

                    // Weight Information Panel
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      margin: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: Colors.blue.shade200, width: 2),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          // Expected Weight
                          Column(
                            children: [
                              Text(
                                AppLocalizations.of(context)
                                        ?.translate('expected_weight') ??
                                    'Expected Weight',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${widget.expectedWeight.toStringAsFixed(3)} kg',
                                style: const TextStyle(
                                  fontSize: 28,
                                  color: Colors.black87,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),

                          Container(
                              height: 60, width: 2, color: Colors.blue.shade200),

                          // Current Weight
                          Column(
                            children: [
                              Text(
                                AppLocalizations.of(context)
                                        ?.translate('current_weight') ??
                                    'Current Weight',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${_currentWeight.toStringAsFixed(3)} kg',
                                style: const TextStyle(
                                  fontSize: 28,
                                  color: Colors.black87,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),

                          Container(
                              height: 60, width: 2, color: Colors.blue.shade200),

                          // Weight Difference
                          Column(
                            children: [
                              Text(
                                AppLocalizations.of(context)
                                        ?.translate('weight_difference') ??
                                    'Weight Difference',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${weightDifference.toStringAsFixed(3)} kg',
                                style: TextStyle(
                                  fontSize: 28,
                                  color: getWeightDifferenceColor(),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),

                          Container(
                              height: 60, width: 2, color: Colors.blue.shade200),

                          // Weight Error
                          Column(
                            children: [
                              Text(
                                AppLocalizations.of(context)
                                        ?.translate('error_weighting') ??
                                    'Weight Error',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${widget.diffrenceWeightTolerance.toStringAsFixed(3)} kg',
                                style: TextStyle(
                                  fontSize: 28,
                                  color: getWeightDifferenceColor(),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),

                          // Refresh Button
                          ElevatedButton.icon(
                            onPressed: _refreshWeight,
                            icon: const Icon(Icons.refresh,
                                color: Colors.white, size: 28),
                            label: Text(
                              AppLocalizations.of(context)
                                      ?.translate('refresh') ??
                                  'Refresh',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade600,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 24, vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 3,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Products List
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: Colors.grey.shade300, width: 2),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${AppLocalizations.of(context)?.translate('cart_products') ?? 'Cart Items'} (${widget.products.length})',
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 15),
                              Expanded(
                                child: widget.products.isEmpty
                                    ? Center(
                                        child: Text(
                                          AppLocalizations.of(context)
                                                  ?.translate(
                                                      'no_products_in_cart') ??
                                              'No products in cart.',
                                          style: TextStyle(
                                            fontSize: 25,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        itemCount: widget.products.length,
                                        itemBuilder: (context, index) {
                                          final product =
                                              widget.products[index];
                                          final price =
                                              product['price']?.toDouble() ??
                                                  0.0;
                                          final quantity =
                                              product['quantity']?.toInt() ??
                                                  1;
                                          final image = product['image'];

                                          return Card(
                                            margin: const EdgeInsets.symmetric(
                                                vertical: 8, horizontal: 4),
                                            elevation: 3.0,
                                            color: Colors.white,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12.0),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.all(15.0),
                                              child: Row(
                                                children: [
                                                  // Image
                                                  image != null &&
                                                          image
                                                              .toString()
                                                              .isNotEmpty
                                                      ? Container(
                                                          width: 70,
                                                          height: 70,
                                                          decoration:
                                                              BoxDecoration(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        10),
                                                            image:
                                                                DecorationImage(
                                                              image: FileImage(
                                                                  File(image
                                                                      .toString())),
                                                              fit: BoxFit.cover,
                                                            ),
                                                          ),
                                                        )
                                                      : Container(
                                                          width: 70,
                                                          height: 70,
                                                          decoration:
                                                              BoxDecoration(
                                                            color: Colors
                                                                .grey.shade200,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        10),
                                                          ),
                                                          child: Center(
                                                            child: Text(
                                                              product['name']
                                                                      ?.substring(
                                                                          0, 1) ??
                                                                  '?',
                                                              style:
                                                                  const TextStyle(
                                                                fontSize: 28,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                  const SizedBox(width: 15),
                                                  // Details
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          product['name'] ??
                                                              'Unknown',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 22,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                        Text(
                                                          '\$${price.toStringAsFixed(2)} × $quantity',
                                                          style: TextStyle(
                                                            fontSize: 18,
                                                            color: Colors
                                                                .grey.shade600,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  // Total
                                                  Text(
                                                    '\$${(price * quantity).toStringAsFixed(2)}',
                                                    style: TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Colors
                                                          .green.shade700,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Confirm Button
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          SizedBox(
                            height: 70,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade600,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 50, vertical: 15),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                elevation: 5,
                              ),
                              onPressed: () {
                                InactivityService().reset();
                                Navigator.of(context).pop();
                                widget.onConfirm?.call();
                              },
                              child: Text(
                                AppLocalizations.of(context)
                                        ?.translate('confirm') ??
                                    'Confirm',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}