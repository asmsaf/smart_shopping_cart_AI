import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'custom_just_numeric_keyboard.dart';
import 'logging_service.dart'; // Assuming LoggingService is available
import 'localization.dart';

class CheckoutPage extends StatefulWidget {
  final List<Map<String, dynamic>> products;
  final double total;
  final double taxAmount;
  final double discountAmount;
  final Map<String, dynamic>? customerInfo;
  final VoidCallback? resetInactivityTimer;

  const CheckoutPage({
    super.key,
    required this.products,
    required this.total,
    required this.taxAmount,
    required this.discountAmount,
    this.customerInfo,
    this.resetInactivityTimer,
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
  bool _isDisposed = false;
  final LoggingService log = LoggingService();

  @override
  void initState() {
    super.initState();
    _calculateDiscounts();
    _finalTotal = widget.total;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isDisposed) {
        _focusCouponField();
      }
    });
  }

  void _calculateDiscounts() {
    double discount = 0.0;
    double couponDiscount = 0.0;
    double loyaltyDiscount = 0.0;

    for (var product in widget.products) {
      final price = product['price']?.toDouble() ?? 0.0;
      final quantity = product['quantity']?.toDouble() ?? 1.0;
      final isPlu = product['isPlu'] ?? false;
      final isPerEach = product['isPerEach'] ?? false;

      if (isPlu && !isPerEach) {
        discount += (product['discountPrice']?.toDouble() ?? 0.0) * (product['weight']?.toDouble() ?? 0.0);
        couponDiscount += (product['couponPrice']?.toDouble() ?? 0.0) * (product['weight']?.toDouble() ?? 0.0);
        loyaltyDiscount += (product['loyaltyPrice']?.toDouble() ?? 0.0) * (product['weight']?.toDouble() ?? 0.0);
      } else if (isPlu && isPerEach) {
        discount += (product['discountPrice']?.toDouble() ?? 0.0) * (product['quantityplu']?.toDouble() ?? 0.0);
        couponDiscount += (product['couponPrice']?.toDouble() ?? 0.0) * (product['quantityplu']?.toDouble() ?? 0.0);
        loyaltyDiscount += (product['loyaltyPrice']?.toDouble() ?? 0.0) * (product['quantityplu']?.toDouble() ?? 0.0);
      } else {
        discount += (product['discountPrice']?.toDouble() ?? 0.0) * quantity;
        couponDiscount += (product['couponPrice']?.toDouble() ?? 0.0) * quantity;
        loyaltyDiscount += (product['loyaltyPrice']?.toDouble() ?? 0.0) * quantity;
      }
    }

    setState(() {
      _totalDiscount = double.parse(discount.toStringAsFixed(2));
      _totalCouponDiscount = double.parse(couponDiscount.toStringAsFixed(2));
      _totalLoyaltyDiscount = double.parse(loyaltyDiscount.toStringAsFixed(2));
    });
  }

  void _focusCouponField() {
    if (_isDisposed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed || !mounted) return;
      try {
        if (!_couponFocusNode.hasFocus) {
          FocusScope.of(context).requestFocus(_couponFocusNode);
        }
      } catch (e) {
        log.log('Error focusing coupon field: $e', level: LogLevel.error);
      }
    });
  }

  void handleBarcodeInput(String barcode, StateSetter setDialogState) async {
    if (_isProcessingCoupon || _isDisposed || !mounted) return;

    setState(() => _isProcessingCoupon = true);
    setDialogState(() => _couponController.text = barcode);

    try {
      log.log('Processing final coupon barcode: $barcode', level: LogLevel.debug);

      // Validate specific barcode
      if (barcode == '1234567890123456789') {
        setState(() {
          _finalCouponDiscount = widget.total * 0.10; // 10% discount
          _finalTotal = widget.total - _finalCouponDiscount;
        });
        _showSuccessDialog(AppLocalizations.of(context)?.translate('coupon_applied') ?? 'Coupon applied: 10% off total');
        log.log('Final coupon applied: 10% discount, amount: $_finalCouponDiscount', level: LogLevel.info);
        setDialogState(() {
          _showKeyboard = false;
          _couponController.clear();
        });
      } else if (barcode.length >= 19) { // Check if barcode is complete
        _showErrorDialog(AppLocalizations.of(context)?.translate('invalid_coupon') ?? 'Invalid coupon code');
        log.log('Invalid coupon barcode: $barcode', level: LogLevel.warning);
        setDialogState(() => _couponController.clear());
      }
    } catch (e) {
      log.log('Error applying final coupon: $e', level: LogLevel.error);
      _showErrorDialog(AppLocalizations.of(context)?.translate('error_applying_coupon') ?? 'Error applying coupon');
      setDialogState(() => _couponController.clear());
    } finally {
      if (mounted && !_isDisposed) {
        setState(() => _isProcessingCoupon = false);
        _focusCouponField();
      }
    }
  }

  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.translate('success') ?? 'Success'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _focusCouponField();
            },
            child: Text(AppLocalizations.of(context)?.translate('ok') ?? 'OK'),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.translate('error') ?? 'Error'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _focusCouponField();
            },
            child: Text(AppLocalizations.of(context)?.translate('ok') ?? 'OK'),
          ),
        ],
      ),
    );
  }

  void _processPayment() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.translate('payment_successful') ?? 'Payment Successful'),
        content: Text(AppLocalizations.of(context)?.translate('thank_you') ?? 'Thank you for your purchase!'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context); // Close dialog
              //Navigator.pop(context); // Close checkout page
            },
            child: Text(AppLocalizations.of(context)?.translate('ok') ?? 'OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildCouponField() {
    return SizedBox(
      width: 0,
      height: 0,
      child: TextField(
        controller: _couponController,
        focusNode: _couponFocusNode,
        autofocus: true,
        keyboardType: TextInputType.text,
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        style: const TextStyle(fontSize: 1, color: Colors.transparent),
        showCursor: false,
        onSubmitted: (barcode) {
          widget.resetInactivityTimer?.call();
          log.log('Inactivity timer reset due to coupon barcode submission', level: LogLevel.debug);
          handleBarcodeInput(barcode, (fn) {});
        },
        onTap: () {
          widget.resetInactivityTimer?.call();
          log.log('Inactivity timer reset due to coupon field tap', level: LogLevel.debug);
          setState(() => _showKeyboard = true);
        },
      ),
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
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(symbol: '\$');

    return GestureDetector(
      onTap: () {
        if (!_isDisposed && mounted) {
          widget.resetInactivityTimer?.call();
          log.log('Inactivity timer reset due to screen tap', level: LogLevel.debug);
          _focusCouponField();
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)?.translate('checkout') ?? 'Checkout'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              widget.resetInactivityTimer?.call();
              log.log('Inactivity timer reset due to back button', level: LogLevel.debug);
              Navigator.pop(context);
            },
            color: Colors.white,
          ),
          backgroundColor: Colors.blue.shade700,
          foregroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Container(
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('images/SplashBackground.png'),
                fit: BoxFit.cover,
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Order Summary Section
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.5),
                                blurRadius: 10,
                                offset: const Offset(4, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.7),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                ),
                                child: Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('order_summary') ?? 'Order Summary',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildSummaryRow(
                                      AppLocalizations.of(context)?.translate('subtotal') ?? 'Subtotal',
                                      currencyFormat.format(widget.total - widget.taxAmount),
                                    ),
                                    _buildSummaryRow(
                                      AppLocalizations.of(context)?.translate('tax') ?? 'Tax',
                                      currencyFormat.format(widget.taxAmount),
                                    ),
                                    if (_totalDiscount > 0)
                                      _buildSummaryRow(
                                        AppLocalizations.of(context)?.translate('product_discounts') ?? 'Product Discounts',
                                        '-${currencyFormat.format(_totalDiscount)}',
                                      ),
                                    if (_totalCouponDiscount > 0)
                                      _buildSummaryRow(
                                        AppLocalizations.of(context)?.translate('product_coupons') ?? 'Product Coupons',
                                        '-${currencyFormat.format(_totalCouponDiscount)}',
                                      ),
                                    if (_totalLoyaltyDiscount > 0)
                                      _buildSummaryRow(
                                        AppLocalizations.of(context)?.translate('loyalty_discounts') ?? 'Loyalty Discounts',
                                        '-${currencyFormat.format(_totalLoyaltyDiscount)}',
                                      ),
                                    if (_finalCouponDiscount > 0)
                                      _buildSummaryRow(
                                        AppLocalizations.of(context)?.translate('final_coupon') ?? 'Final Coupon',
                                        '-${currencyFormat.format(_finalCouponDiscount)}',
                                      ),
                                    const Divider(height: 24, color: Colors.grey),
                                    _buildSummaryRow(
                                      AppLocalizations.of(context)?.translate('total') ?? 'Total',
                                      currencyFormat.format(_finalTotal),
                                      isTotal: true,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        // Final Coupon Section
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.5),
                                blurRadius: 10,
                                offset: const Offset(4, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.7),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                ),
                                child: Center(
                                  child: Text(
                                    AppLocalizations.of(context)?.translate('apply_final_coupon') ?? 'Apply Final Coupon',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Column(
                                  children: [
                                    TextField(
                                      controller: _couponController,
                                      decoration: InputDecoration(
                                        labelText: AppLocalizations.of(context)?.translate('coupon_code') ?? 'Coupon Code',
                                        hintText: AppLocalizations.of(context)?.translate('enter_or_scan_coupon') ?? 'Enter or scan coupon code',
                                        suffixIcon: IconButton(
                                          icon: const Icon(Icons.qr_code_scanner),
                                          onPressed: () {
                                            widget.resetInactivityTimer?.call();
                                            log.log('Coupon scan button pressed', level: LogLevel.debug);
                                            _focusCouponField();
                                          },
                                        ),
                                        border: const OutlineInputBorder(),
                                        filled: true,
                                        fillColor: Colors.white,
                                      ),
                                      readOnly: true,
                                      onTap: () {
                                        widget.resetInactivityTimer?.call();
                                        log.log('Coupon field tapped, showing keyboard', level: LogLevel.debug);
                                        setState(() => _showKeyboard = true);
                                        _focusCouponField();
                                      },
                                    ),
                                    if (_showKeyboard) ...[
                                      const SizedBox(height: 8),
                                      CustomNumericKeyboard(
                                        controller: _couponController,
                                        onKeyPress: (String value) {
                                          handleBarcodeInput(_couponController.text, setState);
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        // Customer Info (if available)
                        if (widget.customerInfo != null) ...[
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.8),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.5),
                                  blurRadius: 10,
                                  offset: const Offset(4, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(0.7),
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                  ),
                                  child: Center(
                                    child: Text(
                                      AppLocalizations.of(context)?.translate('customer_information') ?? 'Customer Information',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _buildCustomerInfoRow(
                                        AppLocalizations.of(context)?.translate('name') ?? 'Name',
                                        widget.customerInfo!['name'] ?? 'N/A',
                                      ),
                                      _buildCustomerInfoRow(
                                        AppLocalizations.of(context)?.translate('phone') ?? 'Phone',
                                        widget.customerInfo!['cellNo'] ?? 'N/A',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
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
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            AppLocalizations.of(context)?.translate('proceed_to_payment') ?? 'Proceed to Payment',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _buildCouponField(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    _couponController.dispose();
    _couponFocusNode.dispose();
    super.dispose();
  }
}