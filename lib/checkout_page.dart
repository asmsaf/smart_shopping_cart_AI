import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'custom_just_numeric_keyboard.dart';
import 'logging_service.dart';
import 'localization.dart';
import 'them_manager.dart';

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
  bool _showKeyboard = true;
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

  void handleBarcodeInput(String barcode) async {
    if (_isProcessingCoupon || _isDisposed || !mounted) return;

    setState(() => _isProcessingCoupon = true);
    
    // Show loading dialog
    _showLoadingDialog(
      AppLocalizations.of(context)?.translate('processing_coupon') ?? 'Processing coupon...'
    );

    try {
      log.log('Processing final coupon barcode: $barcode', level: LogLevel.debug);

      // Simulate processing delay
      await Future.delayed(const Duration(milliseconds: 500));

      if (barcode == '1234567890123456789') {
        setState(() {
          _finalCouponDiscount = widget.total * 0.10;
          _finalTotal = widget.total - _finalCouponDiscount;
        });
        
        // Close loading dialog
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        
        _showSuccessDialog(
          AppLocalizations.of(context)?.translate('coupon_applied') ?? 'Coupon applied: 10% off total'
        );
        log.log('Final coupon applied: 10% discount, amount: $_finalCouponDiscount', level: LogLevel.info);
        setState(() {
          _couponController.clear();
        });
      } else if (barcode.length >= 19) {
        // Close loading dialog
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        
        _showErrorDialog(
          AppLocalizations.of(context)?.translate('invalid_coupon') ?? 'Invalid coupon code'
        );
        log.log('Invalid coupon barcode: $barcode', level: LogLevel.warning);
        setState(() => _couponController.clear());
      } else {
        // Close loading dialog if still processing
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      log.log('Error applying final coupon: $e', level: LogLevel.error);
      
      // Close loading dialog
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      
      _showErrorDialog(
        AppLocalizations.of(context)?.translate('error_applying_coupon') ?? 'Error applying coupon'
      );
      setState(() => _couponController.clear());
    } finally {
      if (mounted && !_isDisposed) {
        setState(() => _isProcessingCoupon = false);
        _focusCouponField();
      }
    }
  }

  void _showLoadingDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (BuildContext context) {
        return Dialog(
          backgroundColor: ThemeManager.instance.getColor('dialog.removal.container.background.gradient.startColor'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            width: 400,
            padding: const EdgeInsets.all(30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Loading indicator
                const SizedBox(
                  width: 60,
                  height: 60,
                  child: CircularProgressIndicator(
                    strokeWidth: 5,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                
                const SizedBox(height: 30),
                
                // Loading message
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 25,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                
                const SizedBox(height: 15),
                
                // Additional wait message
                Text(
                  AppLocalizations.of(context)?.translate('please_wait') ?? 'Please wait...',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.white.withOpacity(0.8),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green.shade600,
                Colors.green.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Success icon
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.check_circle,
                  color: Colors.green.shade600,
                  size: 50,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('success') ?? 'Success',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              
              const SizedBox(height: 15),
              
              // Message
              Text(
                message,
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // OK Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    _focusCouponField();
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.red.shade600,
                Colors.red.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.red.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Error icon
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.error,
                  color: Colors.red.shade600,
                  size: 50,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('error') ?? 'Error',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              
              const SizedBox(height: 15),
              
              // Message
              Text(
                message,
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // OK Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.red.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    _focusCouponField();
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _processPayment() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PaymentPanel(
        totalAmount: _finalTotal,
        cartItems: widget.products,
        onClose: () {
                    Navigator.pop(context);
          widget.resetInactivityTimer?.call();
          log.log('Payment cancelled by user', level: LogLevel.info);
        },
        onPaymentComplete: () {
          Navigator.pop(context);
          _showPaymentSuccessDialog();
        },
      ),
    );
  }

  void _showPaymentSuccessDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          width: 450,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green.shade600,
                Colors.green.shade800,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Success icon with larger size
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.check_circle,
                  color: Colors.green.shade600,
                  size: 60,
                ),
              ),
              
              const SizedBox(height: 25),
              
              // Title
              Text(
                AppLocalizations.of(context)?.translate('payment_successful') ?? 'Payment Successful',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 15),
              
              // Message
              Text(
                AppLocalizations.of(context)?.translate('thank_you') ?? 'Thank you for your purchase!',
                style: TextStyle(
                  fontSize: 22,
                  color: Colors.white.withOpacity(0.95),
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
              
              const SizedBox(height: 30),
              
              // OK Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 5,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.pop(context);
                  },
                  child: Text(
                    AppLocalizations.of(context)?.translate('ok') ?? 'OK',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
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
          handleBarcodeInput(barcode);
        },
        onTap: () {
          widget.resetInactivityTimer?.call();
          log.log('Inactivity timer reset due to coupon field tap', level: LogLevel.debug);
        },
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isTotal = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 30 : 26,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isTotal ? 35 : 26,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w600,
              color: valueColor ?? (isTotal ? Colors.green : Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 26,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 26,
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
        body: SafeArea(
          child: Column(
            children: [
              // Taskbar matching main page style
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.blue.shade600,
                      Colors.blue.shade800,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Back button with same style
                    _buildTaskbarStaticButton(
                      icon: Icons.arrow_back,
                      label: AppLocalizations.of(context)?.translate('back') ?? 'Back',
                      onPressed: () {
                        widget.resetInactivityTimer?.call();
                        Navigator.pop(context);
                      },
                    ),
                    
                    // Title
                   /* Text(
                      AppLocalizations.of(context)?.translate('checkout') ?? 'Checkout',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    
                    // Spacer for alignment (same width as back button)
                    const SizedBox(width: 158),*/
                  ],
                ),
              ),
              
              // Main content area with keyboard on the left
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left side - Custom Keyboard
                    Container(
                      width: 550,
                      padding: const EdgeInsets.all(16.0),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.1),
                            blurRadius: 8,
                            offset: const Offset(2, 0),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          const SizedBox(height: 16),
                          // Coupon Display Field
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey.shade300, width: 2),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.qr_code_scanner, color: Colors.blue, size: 24),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _couponController.text.isEmpty 
                                      ? (AppLocalizations.of(context)?.translate('scan_coupon') ?? 'Scan Coupon')
                                      : _couponController.text,
                                    style: TextStyle(
                                      fontSize: 35,
                                      color: _couponController.text.isEmpty ? Colors.grey : Colors.black,
                                      fontWeight: _couponController.text.isEmpty ? FontWeight.normal : FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Custom Keyboard
                          Expanded(
                            child: CustomNumericKeyboard_checkuot(
                              controller: _couponController,
                              onSubmit: () {
                                if (_couponController.text.isNotEmpty) {
                                  handleBarcodeInput(_couponController.text);
                                }
                              },
                              onFocusRequest: _focusCouponField,
                            ),
                          ),
                        ],
                      ),
                    ),
                    
                    // Right side - Checkout content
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
                                          fontSize: 30,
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
                                            valueColor: Colors.red,
                                          ),
                                        if (_totalCouponDiscount > 0)
                                          _buildSummaryRow(
                                            AppLocalizations.of(context)?.translate('product_coupons') ?? 'Product Coupons',
                                            '-${currencyFormat.format(_totalCouponDiscount)}',
                                            valueColor: Colors.red,
                                          ),
                                        if (_totalLoyaltyDiscount > 0)
                                          _buildSummaryRow(
                                            AppLocalizations.of(context)?.translate('loyalty_discounts') ?? 'Loyalty Discounts',
                                            '-${currencyFormat.format(_totalLoyaltyDiscount)}',
                                            valueColor: Colors.red,
                                          ),
                                        if (_finalCouponDiscount > 0)
                                          _buildSummaryRow(
                                            AppLocalizations.of(context)?.translate('final_coupon') ?? 'Final Coupon',
                                            '-${currencyFormat.format(_finalCouponDiscount)}',
                                            valueColor: Colors.red,
                                          ),
                                        const Divider(height: 24, thickness: 2, color: Colors.grey),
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
                            const SizedBox(height: 16),
                            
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
                                            fontSize: 30,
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
                                            widget.customerInfo!['name'] ?? AppLocalizations.of(context)?.translate('not_available') ?? 'N/A',
                                          ),
                                          _buildCustomerInfoRow(
                                            AppLocalizations.of(context)?.translate('phone') ?? 'Phone',
                                            widget.customerInfo!['cellNo'] ?? AppLocalizations.of(context)?.translate('not_available') ?? 'N/A',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            
                            // Coupon Instructions
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.blue.shade200),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.info_outline, color: Colors.blue.shade700, size: 28),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      AppLocalizations.of(context)?.translate('coupon_instructions') ?? 
                                      'Use the keypad on the left to enter coupon codes or scan barcodes directly',
                                      style: TextStyle(
                                        fontSize: 22,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            
                            // Payment Button
                            ElevatedButton(
                              onPressed: _processPayment,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade600,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(double.infinity, 120),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                elevation: 5,
                                shadowColor: Colors.green.withOpacity(0.3),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.payment, size: 60),
                                  const SizedBox(width: 10),
                                  Text(
                                    AppLocalizations.of(context)?.translate('proceed_to_payment') ?? 'PROCEED TO PAYMENT',
                                    style: const TextStyle(
                                      fontSize: 25,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _buildCouponField(),
            ],
          ),
        ),
      ),
    );
  }
  Widget _buildTaskbarStaticButton({
  required dynamic icon, // Changed from IconData to dynamic to handle both IconData and Widget
  required String label,
  required VoidCallback onPressed,
}) {
  return Semantics(
    button: true,
    label: '${AppLocalizations.of(context)?.translate('button') ?? 'Button'}: $label',
    onTap: onPressed,
    child: GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 158, // Fixed width for all buttons
        height: 80, // Fixed height for all buttons
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withOpacity(0.3)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle both IconData and Widget
            icon is IconData 
              ? Icon(
                  icon, 
                  color: Colors.white, 
                  size: 35,
                  semanticLabel: AppLocalizations.of(context)?.translate('button_icon') ?? 'Button Icon',
                )
              : icon as Widget,
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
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

// Enhanced Custom Numeric Keyboard Widget with Phone Number Formatting
class CustomNumericKeyboard_checkuot extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onSubmit;
  final VoidCallback? onFocusRequest;
  final String Function(String)? formatPhoneNumber;

  const CustomNumericKeyboard_checkuot({
    super.key,
    required this.controller,
    this.onSubmit,
    this.onFocusRequest,
    this.formatPhoneNumber,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.36,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        // Numbers 1-9
        for (int i = 1; i <= 9; i++)
          _buildKeyButton(
            context,
            i.toString(),
            () {
              _onNumberPressed(i.toString());
              onFocusRequest?.call();
            },
          ),
        
        // Backspace button
        _buildKeyButton(
          context,
          '⌫',
          () {
            _onBackspacePressed();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.grey.shade300,
          textColor: Colors.black87,
        ),
        
        // Zero
        _buildKeyButton(
          context,
          '0',
          () {
            _onNumberPressed('0');
            onFocusRequest?.call();
          },
        ),
        
        // Submit/Enter button
        _buildKeyButton(
          context,
          '↵',
          () {
            onSubmit?.call();
            onFocusRequest?.call();
          },
          backgroundColor: Colors.blue.shade600,
          textColor: Colors.white,
          fontSize: 60,
        ),
      ],
    );
  }

  void _onNumberPressed(String number) {
    final currentText = controller.text;
    final newText = currentText + number;
    
    // Apply phone number formatting if function is provided
    if (formatPhoneNumber != null) {
      final formatted = formatPhoneNumber!(newText);
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    } else {
      controller.text = newText;
    }
  }

  void _onBackspacePressed() {
    if (controller.text.isNotEmpty) {
      final currentText = controller.text;
      final newText = currentText.substring(0, currentText.length - 1);
      
      // Apply phone number formatting if function is provided
      if (formatPhoneNumber != null) {
        final formatted = formatPhoneNumber!(newText);
        controller.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      } else {
        controller.text = newText;
      }
    }
  }

  Widget _buildKeyButton(
    BuildContext context,
    String text,
    VoidCallback onPressed, {
    Color? backgroundColor,
    Color? textColor,
    double? fontSize,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.blue.withOpacity(0.2),
        highlightColor: Colors.blue.withOpacity(0.05),
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor ?? Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.2),
                                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontSize: fontSize ?? 42,
                fontWeight: FontWeight.w600,
                color: textColor ?? Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}   //

class PaymentPanel extends StatefulWidget {
  final double totalAmount;
  final List<Map<String, dynamic>> cartItems;
  final VoidCallback onClose;
  final VoidCallback? onPaymentComplete;

  const PaymentPanel({
    super.key,
    required this.totalAmount,
    required this.cartItems,
    required this.onClose,
    this.onPaymentComplete,
  });

  @override
  _PaymentPanelState createState() => _PaymentPanelState();
}

class _PaymentPanelState extends State<PaymentPanel> 
    with TickerProviderStateMixin {
  late AnimationController _slideController;
  late AnimationController _pulseController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _pulseAnimation;
  
  // Card reading state
  bool _isReadingCard = false;
  bool _isProcessingPayment = false;
  bool _paymentSuccessful = false;
  bool _showPinInput = false;
  String _pinInput = '';
  String _statusMessage = '';
  Map<String, dynamic>? _cardData;
  Timer? _redirectTimer;
  Timer? _cardReadingTimer;

  // API base URL - adjust according to your setup
  final String _apiBaseUrl = 'http://localhost:8001';
  final LoggingService log = LoggingService();

  @override
  void initState() {
    super.initState();
    
    // DON'T call AppLocalizations here - move to didChangeDependencies
    _statusMessage = ''; // Initialize empty
    
    // Slide animation for panel entrance
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: const Offset(0.0, 0.0),
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeInOut,
    ));

    // Pulse animation for NFC/card icons
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _pulseAnimation = Tween<double>(
      begin: 0.8,
      end: 1.2,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _slideController.forward();
    _pulseController.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    
    // Initialize status message here where we have access to BuildContext
    if (_statusMessage.isEmpty) {
      _statusMessage = AppLocalizations.of(context)?.translate('place_card_message') ?? 
                       'Please place your card on the reader or insert it...';
      
      // Start card reading process only once
      _connectToCardReader();
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    _pulseController.dispose();
    _redirectTimer?.cancel();
    _cardReadingTimer?.cancel();
    _disconnectCardReader();
    super.dispose();
  }

  Future<void> _connectToCardReader() async {
    try {
      setState(() {
        _statusMessage = AppLocalizations.of(context)?.translate('connecting_card_reader') ?? 
                        'Connecting to card reader...';
      });

      final response = await http.post(
        Uri.parse('$_apiBaseUrl/card/connect'),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {
        final result = json.decode(response.body);
        if (result['success']) {
          if (mounted) {
            setState(() {
              _statusMessage = AppLocalizations.of(context)?.translate('card_reader_connected') ?? 
                              'Card reader connected. Please place your card.';
            });
            _startCardReading();
          }
        } else {
          if (mounted) {
            setState(() {
              _statusMessage = AppLocalizations.of(context)?.translate('card_reader_connection_failed') ?? 
                              'Failed to connect card reader: ${result['message']}';
            });
          }
        }
      } else {
        if (mounted) {
          setState(() {
            _statusMessage = AppLocalizations.of(context)?.translate('card_reader_service_error') ?? 
                            'Error connecting to card reader service';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = AppLocalizations.of(context)?.translate('card_reader_connection_error') ?? 
                          'Error connecting to card reader: $e';
        });
      }
    }
  }

  Future<void> _disconnectCardReader() async {
    try {
      await http.post(
        Uri.parse('$_apiBaseUrl/card/disconnect'),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      log.log('Error disconnecting card reader: $e', level: LogLevel.error);
    }
  }

  Future<void> _startCardReading() async {
    if (!mounted) return;
    
    setState(() {
      _isReadingCard = true;
      _statusMessage = AppLocalizations.of(context)?.translate('place_card_message') ?? ' ';
    });

    _cardReadingTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted || !_isReadingCard || _paymentSuccessful) {
        timer.cancel();
        return;
      }

      try {
        final response = await http.post(
          Uri.parse('$_apiBaseUrl/card/read'),
          headers: {'Content-Type': 'application/json'},
        );

        if (response.statusCode == 200) {
          final result = json.decode(response.body);
          
          if (result['success']) {
            timer.cancel();
            if (mounted) {
              setState(() {
                _cardData = result;
                _isReadingCard = false;
              });
              _processCardData(result);
            }
          } else {
            if (timer.tick % 5 == 0 && mounted) {
              setState(() {
                _statusMessage = AppLocalizations.of(context)?.translate('no_card_detected') ?? 
                                'No card detected. Please place your card on the reader or insert it properly.';
              });
            }
          }
        }
      } catch (e) {
        log.log('Error reading card: $e', level: LogLevel.error);
      }
    });

    Timer(const Duration(seconds: 60), () {
      if (_cardReadingTimer?.isActive == true && mounted) {
        _cardReadingTimer?.cancel();
        setState(() {
          _isReadingCard = false;
          _statusMessage = AppLocalizations.of(context)?.translate('card_reading_timeout') ?? 
                          'Card reading timeout. Please try again.';
        });
      }
    });
  }

  void _processCardData(Map<String, dynamic> cardData) {
    if (!mounted) return;
    
    final isCredit = cardData['is_credit_card'] ?? true;
    final cardType = cardData['card_type'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';
    final applicationLabel = cardData['application_label'] ?? '';
    final cardholderName = cardData['cardholder_name'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';
    
    String cardDescription;
    if (cardType.toLowerCase().contains('debit') || applicationLabel.toLowerCase().contains('debit')) {
      cardDescription = AppLocalizations.of(context)?.translate('debit') ?? 'Debit';
    } else if (isCredit) {
      cardDescription = AppLocalizations.of(context)?.translate('credit') ?? 'Credit';
    } else {
      cardDescription = AppLocalizations.of(context)?.translate('debit') ?? 'Debit';
    }
    
    setState(() {
      _statusMessage = '${AppLocalizations.of(context)?.translate('card_detected') ?? 'Card detected'}: $cardholderName\n${AppLocalizations.of(context)?.translate('card') ?? 'Card'}: $cardType';
    });

    if (isCredit) {
      _processCreditCardPayment(cardData);
    } else {
      setState(() {
        _showPinInput = true;
        _statusMessage = AppLocalizations.of(context)?.translate('enter_pin_message') ?? 
                        'Debit card detected. Please enter your 4-digit PIN:';
      });
    }
  }

  void _processCreditCardPayment(Map<String, dynamic> cardData) {
    if (!mounted) return;
    
    setState(() {
      _isProcessingPayment = true;
      _statusMessage = AppLocalizations.of(context)?.translate('processing_credit_payment') ?? 
                      'Processing credit card payment...';
    });

    Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      
      setState(() {
        _isProcessingPayment = false;
        _paymentSuccessful = true;
        _statusMessage = AppLocalizations.of(context)?.translate('payment_successful') ?? 
                        'Payment Successful!';
      });

      _redirectTimer = Timer(const Duration(seconds: 10), () {
        if (mounted) {
          _navigateToEmailPage(cardData, isCredit: true);
        }
      });
    });
  }

  void _processDebitCardPayment(Map<String, dynamic> cardData, String pin) {
    if (!mounted) return;
    
    setState(() {
      _isProcessingPayment = true;
      _showPinInput = false;
      _statusMessage = AppLocalizations.of(context)?.translate('verifying_pin_processing') ?? 
                      'Verifying PIN and processing payment...';
    });

    Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      
      if (pin.length == 4) {
        setState(() {
          _isProcessingPayment = false;
          _paymentSuccessful = true;
          _statusMessage = AppLocalizations.of(context)?.translate('payment_successful') ?? 
                          'Payment Successful!';
        });

        _redirectTimer = Timer(const Duration(seconds: 10), () {
          if (mounted) {
            _navigateToEmailPage(cardData, isCredit: false);
          }
        });
      } else {
        setState(() {
          _isProcessingPayment = false;
          _statusMessage = AppLocalizations.of(context)?.translate('invalid_pin_try_again') ?? 
                          'Invalid PIN. Please try again.';
          _showPinInput = true;
          _pinInput = '';
        });
      }
    });
  }

  void _navigateToEmailPage(Map<String, dynamic> cardData, {required bool isCredit}) {
    if (!mounted) return;
    
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => EmailReceiptPage(
          totalAmount: widget.totalAmount,
          cartItems: widget.cartItems,
          cardData: cardData,
          isCredit: isCredit,
        ),
      ),
    );
  }

  void _onPinDigitPressed(String digit) {
    if (_pinInput.length < 4) {
      setState(() {
        _pinInput += digit;
      });

      if (_pinInput.length == 4) {
        _processDebitCardPayment(_cardData!, _pinInput);
      }
    }
  }

  void _onPinBackspace() {
    if (_pinInput.isNotEmpty) {
      setState(() {
        _pinInput = _pinInput.substring(0, _pinInput.length - 1);
      });
    }
  }

  Widget _buildPinPad() {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(
            AppLocalizations.of(context)?.translate('enter_pin') ?? 'Enter PIN',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(4, (index) {
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: index < _pinInput.length ? Colors.blue.shade600 : Colors.grey[300],
                  boxShadow: index < _pinInput.length ? [
                    BoxShadow(
                      color: Colors.blue.withOpacity(0.3),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ] : [],
                ),
              );
            }),
          ),
          const SizedBox(height: 30),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 1.3,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: 12,
            itemBuilder: (context, index) {
              if (index == 9) {
                return const SizedBox();
              } else if (index == 10) {
                return _buildPinButton('0');
              } else if (index == 11) {
                return _buildPinButton('⌫', isBackspace: true);
              } else {
                return _buildPinButton('${index + 1}');
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPinButton(String text, {bool isBackspace = false}) {
    return ElevatedButton(
      onPressed: () {
        if (isBackspace) {
          _onPinBackspace();
        } else {
          _onPinDigitPressed(text);
        }
      },
      style: ElevatedButton.styleFrom(
        backgroundColor: isBackspace ? Colors.red.shade400 : Colors.white,
        foregroundColor: isBackspace ? Colors.white : Colors.black87,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 2,
        shadowColor: Colors.black26,
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildCardInfo() {
    if (_cardData == null) return const SizedBox();

    final isCredit = _cardData!['is_credit_card'] ?? true;
    final cardType = _cardData!['card_type'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown';
    final applicationLabel = _cardData!['application_label'] ?? '';
    
    String paymentMethod;
    if (cardType.toLowerCase().contains('debit') || applicationLabel.toLowerCase().contains('debit')) {
      paymentMethod = AppLocalizations.of(context)?.translate('debit_card') ?? 'Debit Card';
    } else if (isCredit) {
      paymentMethod = AppLocalizations.of(context)?.translate('credit_card') ?? 'Credit Card';
    } else {
      paymentMethod = AppLocalizations.of(context)?.translate('debit_card') ?? 'Debit Card';
    }

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.shade200, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppLocalizations.of(context)?.translate('card_information') ?? 'Card Information',
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
                          ),
          ),
          const SizedBox(height: 16),
          _buildCardInfoRow(
            AppLocalizations.of(context)?.translate('card_brand_type') ?? 'Card Brand/Type', 
            cardType
          ),
          if (applicationLabel.isNotEmpty)
            _buildCardInfoRow(
              AppLocalizations.of(context)?.translate('application') ?? 'Application', 
              applicationLabel
            ),
          _buildCardInfoRow(
            AppLocalizations.of(context)?.translate('payment_method') ?? 'Payment Method', 
            paymentMethod
          ),
          _buildCardInfoRow(
            AppLocalizations.of(context)?.translate('cardholder') ?? 'Cardholder', 
            _cardData!['cardholder_name'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
          ),
          _buildCardInfoRow(
            AppLocalizations.of(context)?.translate('card_number') ?? 'Card Number', 
            _cardData!['pan'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
          ),
          _buildCardInfoRow(
            AppLocalizations.of(context)?.translate('expiry') ?? 'Expiry', 
            _cardData!['expiry_date'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
          ),
          if (_cardData!['service_code'] != null && _cardData!['service_code'].isNotEmpty)
            _buildCardInfoRow(
              AppLocalizations.of(context)?.translate('service_code') ?? 'Service Code', 
              _cardData!['service_code']
            ),
        ],
      ),
    );
  }

  Widget _buildCardInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 18,
              color: Colors.black87,
            ),
          ),
          Flexible(
            child: Text(
              value,
              style: TextStyle(
                color: Colors.grey[700],
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNFCAnimation() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: _pulseAnimation.value,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.blue.shade600,
                width: 4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              Icons.nfc,
              size: 70,
              color: Colors.blue.shade600,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCardAnimation() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: _pulseAnimation.value,
          child: Container(
            width: 140,
            height: 100,
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.green.shade600,
                width: 4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.green.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              Icons.credit_card,
              size: 50,
              color: Colors.green.shade600,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final panelWidth = screenWidth < 600 ? screenWidth * 0.9 : 700.0;

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Semi-transparent background
          GestureDetector(
            onTap: () {},
            child: Container(
              color: Colors.black.withOpacity(0.5),
            ),
          ),
          // Full-height sliding panel
          SlideTransition(
            position: _slideAnimation,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: panelWidth,
                height: double.infinity,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(20),
                    bottomLeft: Radius.circular(20),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 20,
                      offset: Offset(-4, 0),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header with gradient background
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _paymentSuccessful 
                            ? [Colors.green.shade600, Colors.green.shade800]
                            : [Colors.blue.shade600, Colors.blue.shade800],
                        ),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(20),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.2),
                            blurRadius: 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _paymentSuccessful ? Icons.check_circle : Icons.payment,
                            color: Colors.white,
                            size: 32,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              _paymentSuccessful 
                                ? AppLocalizations.of(context)?.translate('payment_complete') ?? 'Payment Complete'
                                : AppLocalizations.of(context)?.translate('payment_required') ?? 'Payment Required',
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (!_paymentSuccessful)
                            IconButton(
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.close, size: 28),
                              color: Colors.white,
                            ),
                        ],
                      ),
                    ),
                    
                    // Content
                    Expanded(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // Payment Status
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: _paymentSuccessful 
                                    ? Colors.green.shade50 
                                    : Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: _paymentSuccessful 
                                      ? Colors.green.shade600 
                                      : Colors.blue.shade600,
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.05),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: [
                                    if (_isReadingCard || _isProcessingPayment)
                                      SizedBox(
                                        width: 60,
                                        height: 60,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 5,
                                          valueColor: AlwaysStoppedAnimation<Color>(
                                            Colors.blue.shade600
                                          ),
                                        ),
                                      ),
                                    const SizedBox(height: 16),
                                    Text(
                                      _statusMessage,
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w600,
                                        color: _paymentSuccessful 
                                          ? Colors.green[800] 
                                          : Colors.blue[800],
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    if (_paymentSuccessful) ...[
                                      const SizedBox(height: 16),
                                      Icon(
                                        Icons.check_circle,
                                        color: Colors.green.shade600,
                                        size: 64,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        AppLocalizations.of(context)?.translate('redirecting_email_page') ?? 'Redirecting to email page in 10 seconds...',
                                        style: TextStyle(
                                          fontSize: 18,
                                          color: Colors.grey[700],
                                          fontWeight: FontWeight.w500,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ],
                                ),
                              ),

                              const SizedBox(height: 24),

                              // Card Information (if available)
                              if (_cardData != null) _buildCardInfo(),

                              // PIN Input (if needed)
                              if (_showPinInput) _buildPinPad(),

                              // Payment instructions (if not successful)
                              if (!_paymentSuccessful && !_showPinInput) ...[
                                Text(
                                  AppLocalizations.of(context)?.translate('complete_payment_instruction') ?? 'Please complete your payment using one of the following methods:',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    color: Colors.black87,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 32),
                                
                                // NFC Payment Section
                                Container(
                                  padding: const EdgeInsets.all(24),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.blue.shade300,
                                      width: 2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.blue.withOpacity(0.1),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    children: [
                                      _buildNFCAnimation(),
                                      const SizedBox(height: 20),
                                      Text(
                                        AppLocalizations.of(context)?.translate('tap_your_phone') ?? 'Tap Your Phone',
                                        style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue.shade800,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        AppLocalizations.of(context)?.translate('nfc_instruction') ?? 'Hold your phone close to the NFC reader',
                                        style: TextStyle(
                                          fontSize: 18,
                                          color: Colors.grey[700],
                                          fontWeight: FontWeight.w500,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                                
                                const SizedBox(height: 24),
                                
                                // OR Divider
                                Row(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        height: 2,
                                        color: Colors.grey.shade300,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 20),
                                      child: Text(
                                        AppLocalizations.of(context)?.translate('or') ?? 'OR',
                                        style: const TextStyle(
                                          color: Colors.black54,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 18,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 2,
                                        color: Colors.grey.shade300,
                                      ),
                                    ),
                                  ],
                                ),
                                
                                const SizedBox(height: 24),
                                
                                // Card Payment Section
                                Container(
                                  padding: const EdgeInsets.all(24),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.green.shade300,
                                      width: 2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.green.withOpacity(0.1),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    children: [
                                      _buildCardAnimation(),
                                      const SizedBox(height: 20),
                                      Text(
                                        AppLocalizations.of(context)?.translate('insert_tap_card') ?? 'Insert/Tap Card',
                                        style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green.shade800,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        AppLocalizations.of(context)?.translate('card_payment_instruction') ?? 'Insert your card into the reader or tap for contactless payment',
                                        style: TextStyle(
                                          fontSize: 18,
                                          color: Colors.grey[700],
                                          fontWeight: FontWeight.w500,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                               ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    
                    // Bottom buttons
                    if (!_paymentSuccessful)
                      Container(
                        padding: const EdgeInsets.all(24.0),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          border: Border(
                            top: BorderSide(
                              color: Colors.grey.shade300,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Column(
                          children: [
                            // Manual retry button
                            if (!_isReadingCard && !_isProcessingPayment)
                              SizedBox(
                                width: double.infinity,
                                height: 60,
                                child: ElevatedButton(
                                  onPressed: _startCardReading,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blue.shade600,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 3,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.refresh, size: 28),
                                      const SizedBox(width: 12),
                                      Text(
                                        AppLocalizations.of(context)?.translate('retry_card_reading') ?? 'Retry Card Reading',
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            
                            const SizedBox(height: 16),
                            
                            // Cancel button
                            SizedBox(
                              width: double.infinity,
                              height: 60,
                              child: ElevatedButton(
                                onPressed: widget.onClose,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.grey.shade300,
                                  foregroundColor: Colors.grey.shade800,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 2,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.close, size: 28),
                                    const SizedBox(width: 12),
                                    Text(
                                      AppLocalizations.of(context)?.translate('cancel_payment') ?? 'Cancel Payment',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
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

// Email Receipt Page
class EmailReceiptPage extends StatefulWidget {
  final double totalAmount;
  final List<Map<String, dynamic>> cartItems;
  final Map<String, dynamic> cardData;
  final bool isCredit;

  const EmailReceiptPage({
    Key? key,
    required this.totalAmount,
    required this.cartItems,
    required this.cardData,
    required this.isCredit,
  }) : super(key: key);

  @override
  _EmailReceiptPageState createState() => _EmailReceiptPageState();
}

class _EmailReceiptPageState extends State<EmailReceiptPage> {
  final TextEditingController _emailController = TextEditingController();
  bool _isSendingEmail = false;
  bool _emailSent = false;
  String _statusMessage = '';

  final String _apiBaseUrl = 'http://localhost:8001';
  final LoggingService log = LoggingService();

  Future<void> _sendEmail() async {
    if (_emailController.text.trim().isEmpty) {
      setState(() {
        _statusMessage = AppLocalizations.of(context)?.translate('enter_email_address') ?? 'Please enter your email address';
      });
      return;
    }

    setState(() {
      _isSendingEmail = true;
      _statusMessage = AppLocalizations.of(context)?.translate('sending_receipt') ?? 'Sending receipt...';
    });

    try {
      final response = await http.post(
        Uri.parse('$_apiBaseUrl/payment/send-email'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'email': _emailController.text.trim(),
          'total_amount': widget.totalAmount.toString(),
          'card_type': widget.cardData['card_type'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown',
          'cardholder_name': widget.cardData['cardholder_name'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown',
          'is_credit': widget.isCredit.toString(),
        },
      );

      if (response.statusCode == 200) {
        final result = json.decode(response.body);
        if (result['success']) {
          setState(() {
            _isSendingEmail = false;
            _emailSent = true;
            _statusMessage = '${AppLocalizations.of(context)?.translate('receipt_sent_successfully') ?? 'Receipt sent successfully to'} ${_emailController.text}';
          });
        } else {
          setState(() {
            _isSendingEmail = false;
            _statusMessage = '${AppLocalizations.of(context)?.translate('failed_to_send_email') ?? 'Failed to send email'}: ${result['message']}';
          });
        }
      } else {
        setState(() {
          _isSendingEmail = false;
          _statusMessage = AppLocalizations.of(context)?.translate('email_send_error') ?? 'Error sending email. Please try again.';
        });
      }
    } catch (e) {
      setState(() {
        _isSendingEmail = false;
        _statusMessage = '${AppLocalizations.of(context)?.translate('error') ?? 'Error'}: $e';
      });
      log.log('Error sending email: $e', level: LogLevel.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(symbol: '\$');

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Header matching checkout style
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.green.shade600,
                    Colors.green.shade800,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle,
                    color: Colors.white,
                    size: 32,
                  ),
                  const SizedBox(width: 16),
                  Text(
                    AppLocalizations.of(context)?.translate('payment_complete') ?? 'Payment Complete',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),

            // Content
            Expanded(
              child: Container(
               
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Success Header
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.green.shade600, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.check_circle,
                                color: Colors.green.shade600,
                                size: 80,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                AppLocalizations.of(context)?.translate('payment_successful') ?? 'Payment Successful!',
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green[800],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                AppLocalizations.of(context)?.translate('payment_processed_successfully') ?? 'Your payment has been processed successfully',
                                style: TextStyle(
                                  fontSize: 20,
                                  color: Colors.green[700],
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Payment Details
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.blue.shade200, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('payment_details') ?? 'Payment Details',
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('amount_paid') ?? 'Amount Paid', 
                                currencyFormat.format(widget.totalAmount)
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('payment_method') ?? 'Payment Method', 
                                widget.isCredit 
                                  ? AppLocalizations.of(context)?.translate('credit_card') ?? 'Credit Card'
                                  : AppLocalizations.of(context)?.translate('debit_card') ?? 'Debit Card'
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('card_type') ?? 'Card Type', 
                                widget.cardData['card_type'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('cardholder') ?? 'Cardholder', 
                                widget.cardData['cardholder_name'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('card_number') ?? 'Card Number', 
                                widget.cardData['pan'] ?? AppLocalizations.of(context)?.translate('unknown') ?? 'Unknown'
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('transaction_date') ?? 'Transaction Date', 
                                DateTime.now().toString().split('.')[0]
                              ),
                              _buildDetailRow(
                                AppLocalizations.of(context)?.translate('transaction_id') ?? 'Transaction ID', 
                                'TXN${DateTime.now().millisecondsSinceEpoch}'
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Order Summary
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.blue.shade200, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context)?.translate('items_purchased') ?? 'Items Purchased',
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 20),
                              ...widget.cartItems.map((item) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item['name'] ?? AppLocalizations.of(context)?.translate('unknown_item') ?? 'Unknown Item',
                                            style: const TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${AppLocalizations.of(context)?.translate('qty') ?? 'Qty'}: ${item['quantity'] ?? 1} × ${currencyFormat.format(item['price'] ?? 0.0)}',
                                            style: TextStyle(
                                              fontSize: 18,
                                              color: Colors.grey[600],
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      currencyFormat.format((item['price'] ?? 0.0) * (item['quantity'] ?? 1)),
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ],
                                ),
                              )).toList(),
                              const Divider(thickness: 2, height: 32),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${AppLocalizations.of(context)?.translate('total') ?? 'Total'}:',
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.black87,
                                    ),
                                  ),
                                  Text(
                                    currencyFormat.format(widget.totalAmount),
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.green.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Email Receipt Section
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.blue.shade600, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.email,
                                    color: Colors.blue.shade700,
                                    size: 28,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    AppLocalizations.of(context)?.translate('email_receipt') ?? 'Email Receipt',
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.blue.shade900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                AppLocalizations.of(context)?.translate('enter_email_for_receipt') ?? 'Enter your email address to receive a detailed receipt:',
                                style: TextStyle(
                                  fontSize: 18,
                                  color: Colors.blue.shade800,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                style: const TextStyle(fontSize: 20),
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.of(context)?.translate('email_address') ?? 'Email Address',
                                  labelStyle: const TextStyle(fontSize: 18),
                                  hintText: AppLocalizations.of(context)?.translate('email_example') ?? 'example@email.com',
                                  hintStyle: const TextStyle(fontSize: 18),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: Colors.blue.shade300, width: 2),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: Colors.blue.shade300, width: 2),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: Colors.blue.shade600, width: 2),
                                  ),
                                  prefixIcon: Icon(Icons.email_outlined, size: 26, color: Colors.blue.shade600),
                                  enabled: !_emailSent,
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                                ),
                              ),
                              const SizedBox(height: 16),
                              if (_statusMessage.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: _emailSent ? Colors.green.shade100 : Colors.orange.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _emailSent ? Colors.green.shade600 : Colors.orange.shade600,
                                      width: 2,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _emailSent ? Icons.check_circle : Icons.info,
                                        color: _emailSent ? Colors.green.shade700 : Colors.orange.shade700,
                                        size: 28,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          _statusMessage,
                                          style: TextStyle(
                                            color: _emailSent ? Colors.green[900] : Colors.orange[900],
                                            fontSize: 18,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                height: 60,
                                child: ElevatedButton(
                                  onPressed: _emailSent ? null : (_isSendingEmail ? null : _sendEmail),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _emailSent ? Colors.green.shade600 : Colors.blue.shade600,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor: Colors.grey.shade400,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 3,
                                  ),
                                  child: _isSendingEmail
                                      ? Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            const SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 3,
                                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                              ),
                                            ),
                                            const SizedBox(width: 16),
                                            Text(
                                              AppLocalizations.of(context)?.translate('sending') ?? 'Sending...',
                                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        )
                                      : Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              _emailSent ? Icons.check : Icons.send,
                                              size: 24,
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              _emailSent 
                                                ? '${AppLocalizations.of(context)?.translate('email_sent') ?? 'Email Sent'} ✓' 
                                                : AppLocalizations.of(context)?.translate('send_receipt') ?? 'Send Receipt',
                                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 32),

                        // Action Buttons
                        SizedBox(
                          width: double.infinity,
                          height: 70,
                          child: ElevatedButton(
                            onPressed: () {
                              // Navigate back to shopping
                              Navigator.of(context).popUntil((route) => route.isFirst);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade600,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 3,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.shopping_cart, size: 28),
                                const SizedBox(width: 12),
                                Text(
                                  AppLocalizations.of(context)?.translate('continue_shopping') ?? 'Continue Shopping',
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                        
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.grey[800],
            ),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}