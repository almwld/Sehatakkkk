import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:sehatak/core/localization/app_strings.dart';
import 'package:sehatak/core/localization/dynamic_localization.dart';
import 'package:intl/intl.dart';
import 'package:sehatak/core/constants/app_colors.dart';
import 'package:sehatak/presentation/screens/verification/verification_screen.dart';
import 'package:sehatak/presentation/screens/medication/medication_reminder_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _t(String value) => AppStrings.of(context).translate(value);
  String _notificationText(Map<String, dynamic> data, String field, {String fallback = ''}) {
    final strings = AppStrings.of(context);
    final value = localizedField(data, field, strings.locale, fallback: fallback);
    final type = data['type']?.toString() ?? '';
    if (type == 'new_message' || type == 'chat_message' || type == 'message') {
      if (field != 'body') return value;
      final nested = data['data'];
      final payload = nested is Map
          ? Map<String, dynamic>.from(nested)
          : <String, dynamic>{};
      final messageType = (data['messageType'] ?? payload['messageType'])
              ?.toString()
              .trim()
              .toLowerCase() ??
          '';
      final bodyText = value.trim();
      final preview = _chatPreviewFallback(messageType);
      final isGenericPreview =
          bodyText.isEmpty || _isKnownChatPreview(messageType, bodyText);
      if (messageType == 'file' && isGenericPreview) {
        final fileName = (data['fileName'] ?? payload['fileName'])
                ?.toString()
                .trim() ??
            '';
        if (fileName.isNotEmpty) return '📎 $fileName';
      }
      if (messageType == 'text' &&
          (bodyText.isEmpty || bodyText == 'أرسل رسالة جديدة')) {
        return strings.translate('أرسل رسالة جديدة');
      }
      if (preview.isNotEmpty && isGenericPreview) {
        return strings.translate(preview);
      }
      // Preserve captions, message text, and sender-provided content verbatim.
      return value;
    }
    return value.isEmpty ? value : strings.translate(value);
  }

  String _chatPreviewFallback(String messageType) {
    switch (messageType) {
      case 'image':
      case 'photo':
        return '📷 أرسل صورة';
      case 'video':
        return '🎬 أرسل فيديو';
      case 'audio':
        return '🎵 أرسل رسالة صوتية';
      case 'file':
        return '📎 أرسل ملف';
      case 'location':
        return '📍 شارك موقعاً';
      default:
        return '';
    }
  }

  bool _isKnownChatPreview(String messageType, String body) {
    switch (messageType) {
      case 'image':
      case 'photo':
        return body == '📷 أرسل صورة' ||
            body == '📷 Sent a photo' ||
            body == '📷 Photo envoyée';
      case 'video':
        return body == '🎬 أرسل فيديو' ||
            body == '🎬 Sent a video' ||
            body == '🎬 Vidéo envoyée';
      case 'audio':
        return body == '🎵 أرسل رسالة صوتية' ||
            body == '🎵 Sent a voice message' ||
            body == '🎵 Message vocal envoyé';
      case 'file':
        return body == '📎 أرسل ملف' ||
            body == '📎 أرسل ملفاً' ||
            body == '📎 Sent a file' ||
            body == '📎 Fichier envoyé';
      case 'location':
        return body == '📍 شارك موقعاً' ||
            body == '📍 Shared a location' ||
            body == '📍 Position partagée';
      default:
        return false;
    }
  }
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<QuerySnapshot<Map<String, dynamic>>> _watchNotifications(String uid) {
    // Do not require a composite index: filter by user only and sort the
    // small notification feed locally.
    // Firestore is the single source of truth for the account notification
    // center. Do not cap this stream at 200: older notifications must remain
    // available and searchable by the user through the same screen.
    return _firestore
        .collection('notifications')
        .where('userId', isEqualTo: uid)
        .snapshots();
  }

  Future<void> _markRead(String id) async {
    try {
      final ref = _firestore.collection('notifications').doc(id);
      final snap = await ref.get();
      if (snap.data()?['isRead'] == true) return;
      await ref.update({'isRead': true, 'readAt': FieldValue.serverTimestamp()});
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        await _firestore.collection('users').doc(uid).update({'unreadNotificationsCount': FieldValue.increment(-1)});
      }
    } catch (e) {
      debugPrint('❌ Mark notification read failed: $e');
    }
  }

  Future<void> _markAllRead(String uid, List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) async {
    final unread = docs.where((doc) => doc.data()['isRead'] != true).toList();
    if (unread.isEmpty) return;
    try {
      final batch = _firestore.batch();
      for (final doc in unread) {
        batch.update(doc.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      await _firestore.collection('users').doc(uid).set({'unreadNotificationsCount': 0}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('❌ Mark all notifications read failed: $e');
    }
  }

  DateTime? _timestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  String _formatTime(dynamic value) {
    final date = _timestamp(value);
    final strings = AppStrings.of(context);
    final languageCode = strings.locale.languageCode;
    if (date == null) return strings.translate('الآن');

    final difference = DateTime.now().difference(date);
    if (difference.inSeconds < 60) return strings.translate('الآن');

    if (difference.inMinutes < 60) {
      final count = difference.inMinutes;
      if (languageCode == 'en') return '$count ${count == 1 ? 'minute' : 'minutes'} ago';
      if (languageCode == 'fr') return 'Il y a $count ${count == 1 ? 'minute' : 'minutes'}';
      return _formatArabicRelativeTime(count, 'minute');
    }
    if (difference.inHours < 24) {
      final count = difference.inHours;
      if (languageCode == 'en') return '$count ${count == 1 ? 'hour' : 'hours'} ago';
      if (languageCode == 'fr') return 'Il y a $count ${count == 1 ? 'heure' : 'heures'}';
      return _formatArabicRelativeTime(count, 'hour');
    }
    if (difference.inDays < 7) {
      final count = difference.inDays;
      if (languageCode == 'en') return '$count ${count == 1 ? 'day' : 'days'} ago';
      if (languageCode == 'fr') return 'Il y a $count ${count == 1 ? 'jour' : 'jours'}';
      return _formatArabicRelativeTime(count, 'day');
    }
    return DateFormat.yMMMd(languageCode).add_jm().format(date.toLocal());
  }

  String _formatArabicRelativeTime(int count, String unit) {
    final phrase = switch (unit) {
      'minute' => count == 1
          ? 'دقيقة'
          : count == 2
              ? 'دقيقتين'
              : count <= 10
                  ? '$count دقائق'
                  : '$count دقيقة',
      'hour' => count == 1
          ? 'ساعة'
          : count == 2
              ? 'ساعتين'
              : count <= 10
                  ? '$count ساعات'
                  : '$count ساعة',
      _ => count == 1
          ? 'يوم'
          : count == 2
              ? 'يومين'
              : count <= 10
                  ? '$count أيام'
                  : '$count يوماً',
    };
    return 'منذ $phrase';
  }

  IconData _iconFor(String type) {
    if (type == 'new_message' || type == 'chat_message' || type == 'message') return Icons.chat_bubble_outline;
    if (type.startsWith('appointment')) return Icons.calendar_today_outlined;
    if (type.startsWith('medication')) return Icons.medication_outlined;
    if (type.startsWith('lab_')) return Icons.science_outlined;
    if (type.startsWith('payment') || type == 'balance_added') return Icons.account_balance_wallet_outlined;
    if (type.startsWith('order')) return Icons.local_pharmacy_outlined;
    if (type.startsWith('health')) return Icons.favorite_outline;
    if (type.startsWith('social')) return Icons.people_outline;
    if (type.startsWith('invoice')) return Icons.receipt_long_outlined;
    if (type == 'promotional') return Icons.local_offer_outlined;
    if (type == 'incoming_call') return Icons.call_outlined;
    return Icons.notifications_none_outlined;
  }

  Color _colorFor(String type) {
    if (type == 'new_message' || type == 'chat_message' || type == 'message') return AppColors.primary;
    if (type.startsWith('appointment')) return Colors.blue;
    if (type.startsWith('medication')) return Colors.orange;
    if (type.startsWith('lab_')) return Colors.green;
    if (type.startsWith('payment')) return Colors.teal;
    if (type.startsWith('order')) return Colors.indigo;
    if (type.startsWith('invoice')) return Colors.deepPurple;
    if (type.startsWith('health')) return Colors.red;
    if (type.startsWith('social')) return Colors.purple;
    if (type == 'promotional') return Colors.deepPurple;
    return AppColors.primary;
  }

  Future<void> _openNotification(Map<String, dynamic> data) async {
    final type = data['type']?.toString() ?? '';
    final payload = data['data'];
    final nested = payload is Map ? Map<String, dynamic>.from(payload) : <String, dynamic>{};
    final chatId = (data['chatId'] ?? nested['chatId'])?.toString();
    final directRoute = (data['route'] ?? nested['route'])?.toString().trim() ?? '';
    if (directRoute.isNotEmpty && mounted) {
      try { await Navigator.of(context).pushNamed(directRoute, arguments: data); } catch (_) {}
      return;
    }
    if (type == 'verification' ||
        type == 'verification_required' ||
        type == 'verification_result' ||
        type == 'verification_approved' ||
        type == 'verification_rejected' ||
        type == 'verified' ||
        type == 'account_verified' ||
        data['action']?.toString() == 'verification') {
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const VerificationScreen()),
        );
      }
      return;
    }
    if (type == 'medication_prescription' || type == 'medication_refill' || type == 'medication_purchased') { if (mounted) { Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MedicationReminderScreen())); } return; }
    if ((type == 'new_message' || type == 'chat_message' || type == 'message') && chatId != null && chatId.isNotEmpty && mounted) { Navigator.of(context).pop(chatId); return; }
    String? route;
    switch (type) {
      case 'appointment':
      case 'appointment_confirmed':
      case 'appointment_reminder_24h':
      case 'appointment_reminder_1h':
      case 'appointment_rescheduled':
      case 'appointment_cancelled':
        route = '/appointments';
        break;
      case 'lab':
      case 'lab_request':
      case 'lab_test_request':
      case 'lab_booking_created':
      case 'lab_booking_confirmed':
      case 'lab_result':
      case 'lab_result_ready':
      case 'lab_reminder':
        route = '/labs';
        break;
      case 'payment':
      case 'wallet':
      case 'payment_success':
      case 'payment_failed':
      case 'payment_refunded':
      case 'balance_added':
        route = '/wallet';
        break;
      case 'order':
      case 'order_confirmed':
      case 'order_preparing':
      case 'order_ready':
      case 'order_on_way':
      case 'order_delivered':
      case 'order_cancelled':
        route = '/cart';
        break;
      case 'invoice':
      case 'invoice_created':
      case 'invoice_paid':
      case 'invoice_due':
      case 'invoice_cancelled':
        route = '/notifications';
        break;
      default:
        return;
    }
    if (mounted && route != null) {
      try { await Navigator.of(context).pushNamed(route); } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_t('الإشعارات'), style: const TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.transparent,
          foregroundColor: isDark ? Colors.white : Colors.black87,
          elevation: 0,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.notifications_off_outlined, size: 80, color: Colors.grey),
              SizedBox(height: 16),
              Text(_t('لا توجد إشعارات'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(_t('ستظهر الإشعارات هنا عند استلامها')),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B1121) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(_t('الإشعارات'), style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isDark ? const Color(0xFF0B1121) : Colors.white,
        foregroundColor: isDark ? Colors.white : Colors.black87,
        elevation: 0,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _watchNotifications(uid),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            debugPrint('Notification feed stream failed: ${snapshot.error}');
            return Center(child: Text(_t('تعذر تحميل الإشعارات')));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = [...(snapshot.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])];
          docs.sort((a, b) {
            final aDate = _timestamp(a.data()['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bDate = _timestamp(b.data()['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bDate.compareTo(aDate);
          });
          final unreadCount = docs.where((doc) => doc.data()['isRead'] != true).length;

          if (docs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.notifications_off_outlined, size: 80, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(_t('لا توجد إشعارات'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  Text(_t('ستظهر الإشعارات هنا عند استلامها')),
                ],
              ),
            );
          }

          return Column(
            children: [
              if (unreadCount > 0)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => _markAllRead(uid, docs),
                    icon: const Icon(Icons.done_all),
                    label: Text('${_t('تحديد الكل كمقروء')} ($unreadCount)'),
                  ),
                ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();
                    final isRead = data['isRead'] == true;
                    final type = data['type']?.toString() ?? 'system';
                    final color = _colorFor(type);
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        if (!isRead) await _markRead(doc.id);
                        await _openNotification(data);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withOpacity(0.07) : Colors.white.withOpacity(0.58),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: isRead ? (isDark ? Colors.white.withOpacity(0.10) : Colors.white.withOpacity(0.72)) : color.withOpacity(0.42), width: isRead ? 1 : 1.5),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                              child: Icon(_iconFor(type), color: color, size: 24),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_notificationText(data, 'title', fallback: _t('صحتك')), style: TextStyle(fontWeight: isRead ? FontWeight.w500 : FontWeight.bold, fontSize: 14, color: isDark ? Colors.white : Colors.black87)),
                                  const SizedBox(height: 3),
                                  Text(_notificationText(data, 'body'), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                                  const SizedBox(height: 4),
                                  Text(_formatTime(data['createdAt']), style: TextStyle(fontSize: 10, color: isDark ? Colors.grey[500] : Colors.grey[500])),
                                ],
                              ),
                            ),
                            if (!isRead)
                              Container(width: 9, height: 9, decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
