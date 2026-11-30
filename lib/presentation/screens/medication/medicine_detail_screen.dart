import 'package:sehatak/core/services/toast_service.dart';
import 'package:sehatak/core/localization/app_strings.dart';
import 'package:sehatak/presentation/widgets/common/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:sehatak/core/constants/app_colors.dart';
import 'package:sehatak/core/services/image_service.dart';
import 'package:sehatak/core/data/medicines_data.dart';

class MedicineDetailScreen extends StatelessWidget {
  final String medicineId;

  const MedicineDetailScreen({super.key, required this.medicineId});

  Map<String, dynamic>? get _medicine {
    try {
      final all = MedicinesData.getAll();
      return all.firstWhere((med) => med['id'] == medicineId);
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final medicine = _medicine;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (medicine == null) {
      return Scaffold(
        appBar: CustomAppBar(
          title: _localizedUiText(context, 'الدواء'),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: Text(_localizedUiText(context, 'الدواء غير موجود')),
        ),
      );
    }

    final inStock = medicine['inStock'] as bool? ?? true;
    final requiresPrescription = medicine['requiresPrescription'] as bool? ?? false;
    final price = medicine['price'] as int? ?? 0;
    final rating = medicine['rating'] as double? ?? 0.0;
    final category = medicine['category'] as String? ?? '';
    final subcategory = medicine['subcategory'] as String? ?? '';
    final description = medicine['description'] as String? ?? '';
    final image = medicine['image'] as String? ?? ImageService.medicine1;
    final medicineName = _localizedUiText(context, medicine['name']?.toString() ?? '');
    final localizedCategory = _localizedUiText(context, category);
    final localizedSubcategory = _localizedUiText(context, subcategory);
    final localizedDescription = _localizedUiText(context, description);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B1121) : const Color(0xFFF8FAFC),
      appBar: CustomAppBar(
        title: Text(medicineName.isEmpty ? _localizedUiText(context, 'الدواء') : medicineName),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.favorite_border),
            onPressed: () {
              ToastService.showSuccess(context, _localizedUiText(context, 'تمت إضافة الدواء إلى المفضلة'));
            },
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () {
              ToastService.showSuccess(context, _localizedUiText(context, 'جاري مشاركة الدواء...'));
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ✅ صورة الدواء
            Container(
              width: double.infinity,
              height: 250,
              color: isDark ? const Color(0xFF1A2540) : Colors.grey[100],
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: image,
                  width: 200,
                  height: 200,
                  fit: BoxFit.contain,
                  placeholder: (context, url) => const CircularProgressIndicator(),
                  errorWidget: (context, url, error) => const Icon(
                    Icons.medication,
                    size: 80,
                    color: Colors.grey,
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ✅ الاسم والتصنيف
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          medicineName,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: inStock ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _localizedUiText(context, inStock ? 'متوفر' : 'غير متوفر'),
                          style: TextStyle(
                            color: inStock ? Colors.green : Colors.red,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // ✅ التصنيفات
                  Wrap(
                    spacing: 8,
                    children: [
                      if (category.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            localizedCategory,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      if (subcategory.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.grey.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            localizedSubcategory,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ),
                      if (requiresPrescription)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.orange.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.assignment, size: 12, color: Colors.orange),
                              const SizedBox(width: 4),
                              Text(_localizedUiText(context, 'يتطلب وصفة طبية'),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.orange,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ✅ السعر والتقييم
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          AppStrings.of(context).formatCurrency(price),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          const Icon(Icons.star, color: Colors.amber, size: 20),
                          const SizedBox(width: 4),
                          Text(
                            rating.toString(),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // ✅ الوصف
                  Text(_localizedUiText(context, 'الوصف'),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    localizedDescription,
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? Colors.grey[300] : Colors.grey[700],
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ✅ معلومات إضافية
                  Text(_localizedUiText(context, 'معلومات إضافية'),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildInfoRow(context, 'التصنيف', category, isDark),
                  _buildInfoRow(context, 'التصنيف الفرعي', subcategory, isDark),
                  _buildInfoRow(context, 'السعر', AppStrings.of(context).formatCurrency(price), isDark),
                  _buildInfoRow(context, 'التقييم', '$rating / 5', isDark),
                  _buildInfoRow(context, 'الوصفة الطبية', requiresPrescription ? 'مطلوبة' : 'غير مطلوبة', isDark),
                  _buildInfoRow(context, 'التوفر', inStock ? 'متوفر' : 'غير متوفر', isDark),
                  const SizedBox(height: 32),

                  // ✅ أزرار الإجراءات
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: inStock
                              ? () {
                                  ToastService.showSuccess(context, _localizedUiText(context, '✅ تمت إضافة الدواء إلى السلة'));
                                }
                              : null,
                          icon: const Icon(Icons.shopping_cart),
                          label: Text(_localizedUiText(context, 'إضافة إلى السلة')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            ToastService.showSuccess(context, _localizedUiText(context, '📋 تم نسخ معلومات الدواء'));
                          },
                          icon: const Icon(Icons.copy),
                          label: Text(_localizedUiText(context, 'نسخ المعلومات')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _localizedUiText(context, label),
            style: TextStyle(
              color: isDark ? Colors.grey[400] : Colors.grey[600],
              fontSize: 14,
            ),
          ),
          Text(
            value.isNotEmpty ? _localizedUiText(context, value) : _localizedUiText(context, 'غير محدد'),
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}


String _localizedUiText(BuildContext context, String value) =>
    AppStrings.of(context).translate(value);
