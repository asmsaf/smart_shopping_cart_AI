import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'custom_just_numeric_keyboard.dart';

class CheckoutPage extends StatefulWidget {
    final List<Map<String, dynamic>> products;
  final double total;
  final double taxAmount;
  final double discountAmount;
  final Map<String, dynamic>? customerInfo; // Pass customer info directly
  final VoidCallback? resetInactivityTimer;

  const CheckoutPage({
    super.key,
    required this.products,
    required this.total,
    required this.taxAmount,
    required this.discountAmount,
    this.resetInactivityTimer,
    this.customerInfo,
   
  });

  @override
  _CheckoutPageState createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final TextEditingController _couponController = TextEditingController();
  final FocusNode _couponFocusNode = FocusNode();
  double _finalTotal = 0.0;
  double _totalDiscount = 0.0;
  double _totalCouponDiscount = 0.0;
  double _totalLoyaltyDiscount = 0.0;
  double _finalCouponDiscount = 0.0;
  bool _isProcessingCoupon = false;
  bool _showKeyboard = false;

  @override
  void initState() {
    super.initState();
    _calculateDiscounts();
    _finalTotal = widget.total;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _couponFocusNode.requestFocus();
    });
  }

  void _calculateDiscounts() {
    double discount = 0.0;
    double couponDiscount = 0.0;
    double loyaltyDiscount = 0.0;

    for (var product in widget.products) {
      final price = product['price'] ?? 0.0;
      final quantity = product['quantity'] ?? 1;
      final isPlu = product['isPlu'] ?? false;
      final isPerEach = product['isPerEach'] ?? false;
      
      if (isPlu && !isPerEach) {
        // For PLU items (by weight)
        discount += (product['discountPrice'] ?? 0.0) * (product['weight'] ?? 0.0);
        couponDiscount += (product['couponPrice'] ?? 0.0) * (product['weight'] ?? 0.0);
        loyaltyDiscount += (product['loyaltyPrice'] ?? 0.0) * (product['weight'] ?? 0.0);
      } else if (isPlu && isPerEach) {
        // For PLU items (by each)
        discount += (product['discountPrice'] ?? 0.0) * (product['quantityplu'] ?? 0.0);
        couponDiscount += (product['couponPrice'] ?? 0.0) * (product['quantityplu'] ?? 0.0);
        loyaltyDiscount += (product['loyaltyPrice'] ?? 0.0) * (product['quantityplu'] ?? 0.0);
      } else {
        // For regular items
        discount += (product['discountPrice'] ?? 0.0) * quantity;
        couponDiscount += (product['couponPrice'] ?? 0.0) * quantity;
        loyaltyDiscount += (product['loyaltyPrice'] ?? 0.0) * quantity;
      }
    }

    setState(() {
      _totalDiscount = discount;
      _totalCouponDiscount = couponDiscount;
      _totalLoyaltyDiscount = loyaltyDiscount;
    });
  }

  void _applyFinalCoupon() async {
    if (_isProcessingCoupon) return;
    
    final couponCode = _couponController.text.trim();
    if (couponCode.isEmpty) {
      _showErrorDialog('Please enter a coupon code');
      return;
    }

    setState(() => _isProcessingCoupon = true);

    // Simulate coupon validation (replace with actual API/database call)
    await Future.delayed(const Duration(seconds: 1));

    // Check if coupon is valid (in a real app, you'd validate against your database)
    if (couponCode.startsWith('DISCOUNT10')) {
      final discount = widget.total * 0.10; // 10% discount
      setState(() {
        _finalCouponDiscount = discount;
        _finalTotal = widget.total - discount;
      });
      _showSuccessDialog('Coupon applied successfully! 10% discount added.');
    } else {
      _showErrorDialog('Invalid coupon code');
    }

    setState(() => _isProcessingCoupon = false);
  }

  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Success'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _processPayment() {
    // In a real app, this would process the payment
    // For now, just show a success message
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Payment Successful'),
        content: const Text('Thank you for your purchase!'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context); // Close dialog
          
              Navigator.pop(context); // Close checkout page
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(symbol: '\$');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Checkout'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: GestureDetector(
        onTap: () {
          widget.resetInactivityTimer!();
          FocusScope.of(context).unfocus();
        },
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Order Summary Section
              Card(
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Order Summary',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildSummaryRow('Subtotal', currencyFormat.format(widget.total)),
                      _buildSummaryRow('Product Discounts', '-${currencyFormat.format(_totalDiscount)}'),
                      if (_totalCouponDiscount > 0)
                        _buildSummaryRow('Product Coupons', '-${currencyFormat.format(_totalCouponDiscount)}'),
                      if (_totalLoyaltyDiscount > 0)
                        _buildSummaryRow('Loyalty Discounts', '-${currencyFormat.format(_totalLoyaltyDiscount)}'),
                      if (_finalCouponDiscount > 0)
                        _buildSummaryRow('Final Coupon', '-${currencyFormat.format(_finalCouponDiscount)}'),
                      const Divider(height: 24),
                      _buildSummaryRow(
                        'Total',
                        currencyFormat.format(_finalTotal),
                        isTotal: true,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Final Coupon Section
              Card(
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Apply Final Coupon',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _couponController,
                        focusNode: _couponFocusNode,
                        decoration: InputDecoration(
                          labelText: 'Coupon Code',
                          hintText: 'Enter or scan coupon code',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.qr_code_scanner),
                            onPressed: () {
                              widget.resetInactivityTimer!();
                              // Implement barcode scanning here
                            },
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        onTap: () {
                          widget.resetInactivityTimer!();
                          setState(() => _showKeyboard = true);
                        },
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _isProcessingCoupon ? null : _applyFinalCoupon,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 50),
                        ),
                        child: _isProcessingCoupon
                            ? const CircularProgressIndicator()
                            : const Text('Apply Coupon'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Customer Info (if available)
              if (widget.customerInfo != null) ...[
                Card(
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Customer Information',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildCustomerInfoRow('Name', widget.customerInfo!['name'] ?? 'N/A'),
                        _buildCustomerInfoRow('Phone', widget.customerInfo!['cellNo'] ?? 'N/A'),
                        _buildCustomerInfoRow('Loyalty Points', widget.customerInfo!['points']?.toString() ?? '0'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],

              // Payment Button
              ElevatedButton(
                onPressed: _processPayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  minimumSize: const Size(double.infinity, 60),
                ),
                child: const Text(
                  'PROCEED TO PAYMENT',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
      // Custom numeric keyboard that appears when needed
      bottomSheet: _showKeyboard
          ? Container(
              padding: const EdgeInsets.all(8.0),
              color: Colors.grey[200],
              child: CustomNumericKeyboard(
                controller: _couponController,
  
              ),
            )
          : null,
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isTotal = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isTotal ? Colors.green : Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _couponController.dispose();
    _couponFocusNode.dispose();
    super.dispose();
  }
}

