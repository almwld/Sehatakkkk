import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';

import '../../firebase_options.dart';
import 'chat_service.dart';
import 'nextcloud_service.dart';

const String chatMediaTransferTask = 'sehatak.chat.media.transfer';

@pragma('vm:entry-point')
void chatMediaTransferCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      final service = ChatMediaTransferService.instance;
      await service.initialize(startBackgroundWorker: false);
      await service.processPending();
      return true;
    } catch (e) {
      debugPrint('media worker failed: $e');
      return false;
    }
  });
}

class MediaUploadCancelled implements Exception {}

class ChatMediaTransferService {
  ChatMediaTransferService._();
  static final ChatMediaTransferService instance = ChatMediaTransferService._();

  Database? _db;
  StreamSubscription<dynamic>? _connectivitySub;
  bool _processing = false;
  bool _workerInitialized = false;
  static const int _maxAttempts = 8;
  static const int _maxBytes = 250 * 1024 * 1024;
  final Set<String> _cancelledIds = {};
  final Map<String, CancelToken> _cancelTokens = {};


  bool _isCancelled(String id) => _cancelledIds.contains(id);

  Future<Database> get _database async {
    if (_db != null) return _db!;
    final root = await getDatabasesPath();
    _db = await openDatabase(
      p.join(root, 'sehatak_chat_outbox.db'),
      version: 4,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE media_outbox (
            id TEXT PRIMARY KEY,
            uid TEXT NOT NULL,
            chat_id TEXT NOT NULL,
            local_path TEXT NOT NULL,
            type TEXT NOT NULL,
            folder TEXT NOT NULL,
            preview TEXT NOT NULL,
            file_name TEXT,
            file_size TEXT,
            file_size_bytes INTEGER NOT NULL,
            mime_type TEXT,
            audio_duration TEXT,
            status TEXT NOT NULL,
            progress REAL NOT NULL DEFAULT 0,
            remote_path TEXT,
            remote_url TEXT,
            error TEXT,
            attempts INTEGER NOT NULL DEFAULT 0,
            next_retry_at INTEGER,
            client_timestamp INTEGER,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_media_outbox_chat ON media_outbox(chat_id, created_at)');
        await db.execute('CREATE INDEX idx_media_outbox_status ON media_outbox(status, created_at)');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          final columns = await db.rawQuery('PRAGMA table_info(media_outbox)');
          final hasClientTimestamp = columns.any((column) => column['name'] == 'client_timestamp');
          if (!hasClientTimestamp) {
            await db.execute('ALTER TABLE media_outbox ADD COLUMN client_timestamp INTEGER');
            debugPrint('media_outbox migration: added client_timestamp');
          }
        }
        if (oldVersion < 3) {
          final columns = await db.rawQuery('PRAGMA table_info(media_outbox)');
          final names = columns.map((column) => column['name']).toSet();
          if (!names.contains('uid')) await db.execute('ALTER TABLE media_outbox ADD COLUMN uid TEXT');
          if (!names.contains('next_retry_at')) await db.execute('ALTER TABLE media_outbox ADD COLUMN next_retry_at INTEGER');
          // Legacy queued records did not persist their owner. Do not guess an owner
          // after an account switch; require those files to be enqueued again.
          await db.update('media_outbox', {
            'status': 'failed',
            'error': 'تعذر تحديد صاحب طلب الرفع القديم؛ أعد اختيار الملف لإرساله بأمان',
          }, where: 'uid IS NULL AND status != ?', whereArgs: ['sent']);
        }
        if (oldVersion < 4) {
          final columns = await db.rawQuery('PRAGMA table_info(media_outbox)');
          final names = columns.map((column) => column['name']).toSet();
          if (!names.contains('file_size_bytes')) {
            await db.execute('ALTER TABLE media_outbox ADD COLUMN file_size_bytes INTEGER');
          }
          final rows = await db.query('media_outbox', where: 'file_size_bytes IS NULL');
          for (final row in rows) {
            final localPath = row['local_path']?.toString() ?? '';
            final localFile = File(localPath);
            final bytes = localPath.isNotEmpty && await localFile.exists() ? await localFile.length() : 0;
            await db.update('media_outbox', {'file_size_bytes': bytes}, where: 'id = ?', whereArgs: [row['id']]);
          }
        }
      },
    );
    return _db!;
  }

  Future<void> initialize({bool startBackgroundWorker = true}) async {
    await _database;
    await _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((_) {
      unawaited(processPending());
      unawaited(_scheduleOneOffWorker());
    });
    if (startBackgroundWorker) await _initializeBackgroundWorker();
    unawaited(processPending());
  }

  Future<void> _initializeBackgroundWorker() async {
    if (_workerInitialized) return;
    try {
      await Workmanager().initialize(chatMediaTransferCallbackDispatcher, isInDebugMode: false);
      _workerInitialized = true;
      await Workmanager().registerPeriodicTask(
        'sehatak-chat-media-periodic',
        chatMediaTransferTask,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
      );
      await _scheduleOneOffWorker();
    } catch (e) {
      debugPrint('media workmanager init: $e');
    }
  }

  Future<void> _scheduleOneOffWorker() async {
    if (!_workerInitialized) return;
    try {
      await Workmanager().registerOneOffTask(
        'sehatak-chat-media-${DateTime.now().microsecondsSinceEpoch}',
        chatMediaTransferTask,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('media workmanager schedule: $e');
    }
  }

  Future<String> enqueue({
    required String chatId,
    required File sourceFile,
    required String type,
    required String folder,
    required String preview,
    String? fileName,
    String? fileSize,
    String? mimeType,
    String? audioDuration,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('يجب تسجيل الدخول قبل رفع الوسائط');
    if (!await sourceFile.exists()) throw StateError('الملف المحلي غير موجود');
    final fileBytes = await sourceFile.length();
    if (fileBytes <= 0) throw StateError('الملف فارغ ولا يمكن رفعه');
    if (fileBytes > _maxBytes) throw StateError('حجم الملف يتجاوز الحد الأقصى 250 MB');
    final id = '${user.uid}_${chatId}_${DateTime.now().microsecondsSinceEpoch}_${sourceFile.uri.pathSegments.last.hashCode.abs()}';
    final dir = await getApplicationDocumentsDirectory();
    final mediaDir = Directory(p.join(dir.path, 'sehatak_chat_media', user.uid, chatId));
    await mediaDir.create(recursive: true);
    final rawName = fileName?.trim().isNotEmpty == true ? fileName!.trim() : p.basename(sourceFile.path);
    final safeName = rawName.replaceAll(RegExp(r'[/\\]'), '_');
    final local = File(p.join(mediaDir.path, '${id}_$safeName'));
    await sourceFile.copy(local.path);
    final now = DateTime.now().millisecondsSinceEpoch;
    final db = await _database;
    await db.insert('media_outbox', {
      'id': id,
      'uid': user.uid,
      'chat_id': chatId,
      'local_path': local.path,
      'type': type,
      'folder': folder,
      'preview': preview,
      'file_name': safeName,
      'file_size': fileSize ?? fileBytes.toString(),
      'file_size_bytes': fileBytes,
      'mime_type': mimeType,
      'audio_duration': audioDuration,
      'status': 'queued',
      'progress': 0.0,
      'attempts': 0,
      'next_retry_at': null,
      'client_timestamp': now,
      'created_at': now,
      'updated_at': now,
    });
    unawaited(processPending());
    unawaited(_scheduleOneOffWorker());
    return id;
  }

  Future<Map<String, dynamic>?> getById(String id) async {
    final db = await _database;
    final rows = await db.query('media_outbox', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> pendingForChat(String chatId) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return [];
    final db = await _database;
    return db.query(
      'media_outbox',
      where: 'chat_id = ? AND uid = ? AND status != ?',
      whereArgs: [chatId, uid, 'sent'],
      orderBy: 'created_at ASC',
    );
  }

  Future<void> processPending() async {
    if (_processing) return;
    _processing = true;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (_isOffline(connectivity)) return;
      final db = await _database;
      final now = DateTime.now().millisecondsSinceEpoch;
      final jobs = await db.query(
        'media_outbox',
        where: "status NOT IN ('sent', 'failed') AND (next_retry_at IS NULL OR next_retry_at <= ?)",
        whereArgs: [now],
        orderBy: 'created_at ASC',
        limit: 4,
      );
      final activeUid = FirebaseAuth.instance.currentUser?.uid;
      for (final job in jobs) {
        // A background worker must never upload another signed-in account's file.
        if (activeUid == null || job['uid']?.toString() != activeUid) continue;
        try {
          await _process(job);
        } catch (e, st) {
          if (e is MediaUploadCancelled) continue;
          debugPrint('❌ media job ${job['id']} failed: $e');
          debugPrint('$st');
          final attempts = (job['attempts'] as int? ?? 0) + 1;
          final exhausted = attempts >= _maxAttempts;
          final delaySeconds = (2 << (attempts - 1)).clamp(2, 900).toInt();
          final retryAt = DateTime.now().add(Duration(seconds: delaySeconds)).millisecondsSinceEpoch;
          await db.update('media_outbox', {
            'status': exhausted ? 'failed' : 'retry',
            'error': e.toString(),
            'attempts': attempts,
            'next_retry_at': exhausted ? null : retryAt,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          }, where: 'id = ?', whereArgs: [job['id']]);
          debugPrint('media ${job['id']} failed attempt=$attempts retryIn=${delaySeconds}s exhausted=$exhausted');
        }
      }
    } finally {
      _processing = false;
    }
  }

  bool _isOffline(dynamic result) {
    if (result is List<ConnectivityResult>) {
      return result.isEmpty || (result.length == 1 && result.first == ConnectivityResult.none);
    }
    return result == ConnectivityResult.none;
  }

  Future<void> _process(Map<String, dynamic> job) async {
    final db = await _database;
    final id = job['id'].toString();
    final ownerUid = job['uid']?.toString() ?? '';
    final activeUid = FirebaseAuth.instance.currentUser?.uid;
    if (ownerUid.isEmpty || activeUid != ownerUid) {
      throw StateError('حساب المستخدم لا يطابق صاحب ملف الوسائط');
    }
    final localPath = job['local_path']?.toString() ?? '';
    final file = File(localPath);
    if (!await file.exists()) throw StateError('النسخة المحلية للملف لم تعد موجودة');

    var remotePath = job['remote_path']?.toString();
    var url = job['remote_url']?.toString();
    final type = job['type']?.toString() ?? 'file';
    if (_isCancelled(id)) throw MediaUploadCancelled();

    // Never reuse historical Firebase Storage media references. Re-upload
    // from the durable local outbox copy into the single approved media store.
    if (remotePath?.startsWith('firebase://') == true ||
        (url?.contains('firebasestorage.googleapis.com') == true)) {
      remotePath = null;
      url = null;
    }

    if (url == null || url.isEmpty) {
      final nextcloud = NextcloudService();
      // A previous attempt may have stored the object successfully but failed
      // while creating/verifying its public share. Reuse that object first;
      // never upload the same bytes again merely because share creation failed.
      if (remotePath != null && remotePath.isNotEmpty) {
        url = await _retryShare(nextcloud, remotePath);
        if (url != null && url.isNotEmpty &&
            !await nextcloud.verifyPublicUrl(url)) {
          url = null;
        }
      }

      if ((url == null || url.isEmpty) && remotePath != null && remotePath.isNotEmpty) {
        // The bytes are already stored remotely. Keep retrying share creation
        // rather than creating duplicate remote objects on every outbox run.
        throw StateError('تعذر إنشاء رابط مشاركة للملف المرفوع مسبقاً؛ ستتم إعادة المحاولة دون إعادة رفعه');
      }

      if (url == null || url.isEmpty) {
      NextcloudUploadResult upload;
      try {
        upload = await nextcloud.uploadFile(
          file: file,
          path: 'users/$ownerUid/chats/${job['chat_id']}/${job['folder']}',
          fileName: job['file_name']?.toString(),
          onProgress: (sent, total) {
            if (total > 0) {
              unawaited(db.update('media_outbox', {
                'status': 'uploading',
                'progress': (sent / total).clamp(0.0, 1.0),
                'updated_at': DateTime.now().millisecondsSinceEpoch,
              }, where: 'id = ?', whereArgs: [id]));
            }
          },
          createShare: true,
          cancelToken: _cancelTokens.putIfAbsent(id, CancelToken.new),
        );
      } catch (e) {
        if (_isCancelled(id)) throw MediaUploadCancelled();
        upload = NextcloudUploadResult(success: false, error: e.toString());
      }
      if (_isCancelled(id)) throw MediaUploadCancelled();

      _cancelTokens.remove(id);
      if (upload.success && upload.path != null) {
        remotePath = upload.path;
        // Persist the remote object before share verification. If OCS share
        // creation fails, the next worker run can retry sharing this object
        // without uploading duplicate bytes.
        await db.update('media_outbox', {
          'status': 'share_pending',
          'remote_path': remotePath,
          'remote_url': null,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        }, where: 'id = ?', whereArgs: [id]);
        url = upload.url;
        if (url == null || url.isEmpty) {
          url = await _retryShare(nextcloud, remotePath!);
        }
        if (url != null && url.isNotEmpty) {
          final reachable = await nextcloud.verifyPublicUrl(url);
          if (!reachable) url = null;
        }
      }

      if (url == null || url.isEmpty) {
        throw StateError(upload.error ?? 'تعذر رفع الوسائط إلى Nextcloud أو إنشاء رابط صالح لها');
      }
      }
    }

    if (_isCancelled(id)) throw MediaUploadCancelled();
    if (url == null || url.isEmpty) throw StateError('تعذر إنشاء رابط قابل للوصول للوسائط');
    await db.update('media_outbox', {
      'status': 'link_ready',
      'remote_path': remotePath,
      'remote_url': url,
      'progress': 1.0,
      'error': null,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, where: 'id = ?', whereArgs: [id]);

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('المستخدم غير مسجل الدخول');
    await ChatService().sendMessage(
      chatId: job['chat_id'].toString(),
      messageId: id,
      text: job['preview'].toString(),
      imageUrl: type == 'image' ? url : null,
      videoUrl: type == 'video' ? url : null,
      audioUrl: type == 'audio' ? url : null,
      fileUrl: type == 'file' ? url : null,
      fileName: job['file_name']?.toString(),
      fileSize: job['file_size']?.toString(),
      fileMimeType: job['mime_type']?.toString(),
      audioDuration: job['audio_duration']?.toString(),
      idempotencyKey: 'media_$id',
    );
    await db.update('media_outbox', {
      'status': 'sent',
      'remote_path': remotePath,
      'remote_url': url,
      'progress': 1.0,
      'error': null,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, where: 'id = ?', whereArgs: [id]);
    try { await file.delete(); } catch (_) {}
  }

  Future<String?> _retryShare(NextcloudService service, String remotePath) async {
    for (var i = 0; i < 3; i++) {
      final url = await service.createPublicShare(remotePath);
      if (url != null && url.isNotEmpty) return url;
      await Future<void>.delayed(Duration(seconds: 2 * (i + 1)));
    }
    return null;
  }

  Future<void> cancel(String id) async {
    _cancelledIds.add(id);
    _cancelTokens.remove(id)?.cancel('Cancelled by user');
    final db = await _database;
    final job = await getById(id);
    if (job != null && job['uid']?.toString() == FirebaseAuth.instance.currentUser?.uid) {
      final localPath = job['local_path']?.toString();
      await db.delete('media_outbox', where: 'id = ?', whereArgs: [id]);
      if (localPath != null && localPath.isNotEmpty) {
        try { await File(localPath).delete(); } catch (_) {}
      }
    }
  }

  Future<void> retry(String id) async {
    _cancelledIds.remove(id);
    _cancelTokens.remove(id);
    final db = await _database;
    final job = await getById(id);
    if (job == null || job['uid']?.toString() != FirebaseAuth.instance.currentUser?.uid) return;
    await db.update('media_outbox', {
      'status': 'queued',
      'error': null,
      // Preserve a successful remote PUT so retry resumes at share creation.
      'attempts': 0,
      'next_retry_at': null,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, where: 'id = ?', whereArgs: [id]);
    await processPending();
    unawaited(_scheduleOneOffWorker());
  }

  Future<void> dispose() async {
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    await _db?.close();
    _db = null;
  }
}