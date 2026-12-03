import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sehatak/core/constants/app_colors.dart';
import 'package:sehatak/core/models/payment/wallet_models.dart';
import 'package:sehatak/core/localization/app_strings.dart';
import 'package:sehatak/presentation/widgets/common/custom_app_bar.dart';

class PaymentSuccessScreen extends StatelessWidget {
  final TransactionModel transaction;

  const PaymentSuccessScreen({
    super.key,
    required this.transaction,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final t = strings.translate;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: CustomAppBar(
        title: t('إيصال الدفع'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.green,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check,
                color: Colors.white,
                size: 60,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              t('تمت العملية بنجاح'),
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.translateTransactionTitle(
                title: transaction.title,
                type: transaction.type.name,
                serviceType: transaction.serviceType,
                metadata: transaction.metadata,
              ),
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.white70 : Colors.grey[600],
              ),
            ),
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? AppColors.cardDark : AppColors.cardLight,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? Colors.white12 : Colors.black12,
                ),
              ),
              child: Column(
                children: [
                  _buildReceiptRow(
                    t('رقم المعاملة'),
                    transaction.id.substring(0, 8),
                    isDark,
                  ),
                  const Divider(height: 24),
                  _buildReceiptRow(
                    t('المبلغ المدفوع'),
                    '${NumberFormat('#,##0.00', strings.locale.languageCode).format(transaction.amount)} ${strings.locale.languageCode == 'ar' ? 'ر.ي' : 'YER'}',
                    isDark,
                    isBold: true,
                  ),
                  const Divider(height: 24),
                  _buildReceiptRow(
                    t('نوع العملية'),
                    t(transaction.typeText),
                    isDark,
                  ),
                  const Divider(height: 24),
                  _buildReceiptRow(
                    t('تاريخ العملية'),
                    DateFormat.yMMMd(strings.locale.languageCode).add_jm().format(
                      transaction.createdAt.toLocal(),
                    ),
                    isDark,
                  ),
                  if (transaction.referenceNumber != null) ...[
                    const Divider(height: 24),
                    _buildReceiptRow(
                      t('رقم الإشعار'),
                      transaction.referenceNumber!,
                      isDark,
                    ),
                  ],
                  if (transaction.walletName != null) ...[
                    const Divider(height: 24),
                    _buildReceiptRow(
                      t('المحفظة المستخدمة'),
                      t(transaction.walletName!),
                      isDark,
                    ),
                  ],
                ],
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  t('العودة للرئيسية'),
                  style: TextStyle(fontSize: 16, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptRow(
    String label,
    String value,
    bool isDark, {
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: isDark ? Colors.white54 : Colors.grey[600],
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 16 : 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: isBold ? AppColors.primary : (isDark ? Colors.white : Colors.black87),
          ),
        ),
      ],
    );
  }
}
