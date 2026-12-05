import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:sehatak/core/constants/app_colors.dart';
import 'package:sehatak/core/localization/app_strings.dart';
import 'package:sehatak/presentation/screens/orders/order_tracking_screen.dart';

class OrderDetailsScreen extends StatefulWidget {
  final String orderId;
  final Map<String, dynamic>? orderData;

  const OrderDetailsScreen({
    super.key,
    required this.orderId,
    this.orderData,
  });

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  String _t(String value) => AppStrings.of(context).translate(value);
  String get _languageCode => AppStrings.of(context).locale.languageCode;
  String get _statusCode =>
      (_orderData['status'] ?? 'pending').toString().trim().toLowerCase();

  DateTime? _parseDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    if (value is! String || value.trim().isEmpty) return null;
    final raw = value.trim();
    final isoDate = DateTime.tryParse(raw);
    if (isoDate != null) return isoDate;
    for (final pattern in ['dd/MM/yyyy', 'yyyy/MM/dd', 'dd-MM-yyyy']) {
      try {
        return DateFormat(pattern, 'en').parseStrict(raw);
      } catch (_) {}
    }
    return null;
  }

  DateTime? get _orderDate =>
      _parseDateTime(_orderData['orderDate']) ??
      _parseDateTime(_orderData['createdAt']) ??
      _parseDateTime(_orderData['date']);

  String get _dateLabel {
    final date = _orderDate;
    if (date != null) {
      return DateFormat.yMMMd(_languageCode).format(date.toLocal());
    }
    final raw = _orderData['date']?.toString().trim();
    return raw?.isNotEmpty == true ? raw! : _t('غير محدد');
  }

  String get _timeLabel {
    final raw = (_orderData['time'] ?? _orderData['orderTime'])?.toString().trim();
    if (raw?.isNotEmpty == true) {
      DateTime? parsed;
      for (final format in [
        DateFormat('HH:mm', _languageCode),
        DateFormat('h:mm a', _languageCode),
        DateFormat('h:mm a', 'en'),
      ]) {
        try {
          parsed = format.parseStrict(raw!);
          break;
        } catch (_) {}
      }
      return parsed == null
          ? raw!
          : DateFormat.jm(_languageCode).format(parsed);
    }
    final date = _orderDate;
    return date == null
        ? _t('غير محدد')
        : DateFormat.jm(_languageCode).format(date.toLocal());
  }

  num _number(dynamic value) {
    if (value is num) return value;
    return num.tryParse(value?.toString().trim() ?? '') ?? 0;
  }

  String _paymentMethodLabel() {
    final method = (_orderData['paymentMethod'] ??
            _orderData['payment_method'])
        ?.toString()
        .trim()
        .toLowerCase();
    switch (method) {
      case 'wallet':
        return _t('المحفظة الرقمية');
      case 'cash':
      case 'cod':
      case 'cash_on_delivery':
      case 'cash-on-delivery':
        return _t('الدفع عند الاستلام');
      case null:
      case '':
        return _t('غير محدد');
      default:
        return _t('أخرى');
    }
  }

  String _deliveryMethodLabel() {
    final raw = _orderData['delivery_method'] ??
        _orderData['deliveryMethod'] ??
        _orderData['deliveryType'];
    final method = raw?.toString().trim().toLowerCase();
    if (method == null || method.isEmpty) {
      final delivery = _orderData['delivery'];
      if (delivery is Map && delivery['required'] == true) {
        return _t('توصيل');
      }
      if (delivery is Map && delivery['required'] == false) {
        return _t('لا يتطلب توصيلاً');
      }
      return _t('غير محدد');
    }
    switch (method) {
      case 'sehatak':
        return _t('توصيل صحتك');
      case 'standard':
        return _t('عادي');
      case 'express':
        return _t('سريع');
      case 'scheduled':
        return _t('مجدول');
      default:
        return _t('أخرى');
    }
  }

  String get _deliveryAddress {
    final delivery = _orderData['delivery'];
    final nestedAddress = delivery is Map ? delivery['address'] : null;
    final value = _orderData['address'] ??
        _orderData['deliveryAddress'] ??
        nestedAddress;
    final address = value?.toString().trim() ?? '';
    return address.isEmpty ? _t('لا يوجد عنوان') : address;
  }

  String get _deliveryNotes =>
      (_orderData['notes'] ?? _orderData['deliveryInstructions'])
              ?.toString()
              .trim() ??
          '';

  String _itemDisplayName(Map<String, dynamic> item) {
    final localized = _languageCode == 'en'
        ? item['nameEn']?.toString().trim()
        : _languageCode == 'fr'
            ? item['nameFr']?.toString().trim()
            : null;
    if (localized?.isNotEmpty == true) return localized!;
    return (item['name'] ?? item['productName'] ?? '').toString();
  }

  Map<String, dynamic> _orderData = {};
  bool _isLoading = true;


  @override
  void initState() {
    super.initState();
    _loadOrderData();
  }

  Future<void> _loadOrderData() async {
    setState(() => _isLoading = true);
    try {
      final snap = await FirebaseFirestore.instance.collection('orders').doc(widget.orderId).get();
      if (!mounted) return;
      setState(() {
        _orderData = snap.exists ? (snap.data() ?? {}) : {};
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading order: $e');
      if (!mounted) return;
      setState(() {
        _orderData = {};
        _isLoading = false;
      });
    }
  }

  String _getStatusText(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return _t('قيد المعالجة');
      case 'confirmed':
        return _t('مؤكد');
      case 'preparing':
        return _t('جاري التحضير');
      case 'ready':
        return _t('جاهز');
      case 'shipping':
      case 'delivering':
        return _t('جاري التوصيل');
      case 'delivered':
        return _t('تم التوصيل');
      case 'cancelled':
        return _t('ملغي');
      default:
        return _t('غير معروف');
    }
  }

  Color _getStatusColor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return Colors.orange;
      case 'confirmed':
        return Colors.blue;
      case 'preparing':
        return Colors.purple;
      case 'ready':
        return Colors.teal;
      case 'shipping':
      case 'delivering':
        return Colors.cyan;
      case 'delivered':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return Icons.pending;
      case 'confirmed':
        return Icons.check_circle;
      case 'preparing':
        return Icons.hourglass_empty;
      case 'ready':
        return Icons.inventory_2_outlined;
      case 'shipping':
      case 'delivering':
        return Icons.local_shipping;
      case 'delivered':
        return Icons.done_all;
      case 'cancelled':
        return Icons.cancel;
      default:
        return Icons.help;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B1121) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('${_t('تفاصيل الطلب')} #${widget.orderId.substring(0, 8)}'),
        backgroundColor: isDark ? const Color(0xFF0B1121) : Colors.white,
        foregroundColor: isDark ? Colors.white : Colors.black87,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.share, color: isDark ? Colors.white : Colors.black87),
            onPressed: () {
              // مشاركة الطلب
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ✅ بطاقة حالة الطلب
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2540) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: _getStatusColor(_statusCode).withOpacity(0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            _getStatusIcon(_statusCode),
                            color: _getStatusColor(_statusCode),
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _getStatusText(_statusCode),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: _getStatusColor(_statusCode),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_t('تم الطلب:')} $_dateLabel $_timeLabel',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => OrderTrackingScreen(
                                  orderId: widget.orderId,
                                  deliveryMethod: _deliveryMethodLabel(),
                                ),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(_t('تتبع')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ✅ معلومات الطلب
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2540) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('معلومات الطلب'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildInfoRow(_t('رقم الطلب'), (_orderData['id'] ?? _orderData['orderId'] ?? widget.orderId).toString(), isDark),
                        _buildInfoRow(_t('التاريخ'), _dateLabel, isDark),
                        _buildInfoRow(_t('الوقت'), _timeLabel, isDark),
                        _buildInfoRow(_t('طريقة الدفع'), _paymentMethodLabel(), isDark),
                        _buildInfoRow(_t('طريقة التوصيل'), _deliveryMethodLabel(), isDark),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ✅ عنوان التوصيل
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2540) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('عنوان التوصيل'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.location_on, color: AppColors.primary, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _deliveryAddress,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_deliveryNotes.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Icon(Icons.note, color: AppColors.primary, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _deliveryNotes,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ✅ قائمة المنتجات
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2540) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('المنتجات'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...(_orderData['items'] as List<dynamic>? ?? []).map((item) {
                          final itemData = item is Map
                              ? Map<String, dynamic>.from(item)
                              : <String, dynamic>{};
                          final quantity = _number(itemData['quantity']);
                          final unitPrice = _number(
                            itemData['unitPrice'] ?? itemData['price'],
                          );
                          final itemTotal = _number(
                            itemData['total'] ??
                                itemData['lineTotal'] ??
                                itemData['totalPrice'] ??
                                unitPrice * quantity,
                          );
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0B1121) : Colors.grey[50],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.medication,
                                    color: AppColors.primary,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _itemDisplayName(itemData),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: isDark ? Colors.white : Colors.black87,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${_t('الكمية:')} ${quantity.toString()} × ${AppStrings.of(context).formatCurrency(unitPrice)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  AppStrings.of(context).formatCurrency(itemTotal),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ✅ ملخص المبلغ
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2540) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('ملخص المبلغ'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildPriceRow(_t('المجموع الفرعي'), _number(_orderData['subtotal']).toDouble(), isDark),
                        _buildPriceRow(_t('رسوم التوصيل'), _number(_orderData['deliveryFee'] ?? _orderData['delivery_fee']).toDouble(), isDark),
                        _buildPriceRow(_t('الضريبة'), _number(_orderData['tax']).toDouble(), isDark),
                        const Divider(),
                        _buildPriceRow(
                          _t('الإجمالي'),
                          _number(_orderData['total']).toDouble(),
                          isDark,
                          isBold: true,
                          isTotal: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ✅ أزرار الإجراءات
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                          },
                          icon: const Icon(Icons.arrow_back),
                          label: Text(_t('العودة')),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: AppColors.primary),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => OrderTrackingScreen(
                                  orderId: widget.orderId,
                                  deliveryMethod: _deliveryMethodLabel(),
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.track_changes, color: Colors.white),
                          label: Text(_t('تتبع الطلب')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
    );
  }

  Widget _buildInfoRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceRow(String label, num value, bool isDark, {bool isBold = false, bool isTotal = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 15 : 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: isTotal ? AppColors.primary : (isDark ? Colors.grey[400] : Colors.grey[600]),
            ),
          ),
          Text(
            AppStrings.of(context).formatCurrency(value),
            style: TextStyle(
              fontSize: isTotal ? 16 : 13,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isTotal ? AppColors.primary : (isDark ? Colors.white : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}
