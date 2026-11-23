import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mysql_client/mysql_client.dart';
import '../models/user_model.dart';
import '../models/menu_item_model.dart';
import '../models/order_model.dart';
import '../models/cart_item_model.dart';
import '../models/delivery_location_model.dart';
import '../models/withdrawal_model.dart';
import '../models/conversation_model.dart';
import '../models/chat_message_model.dart';
import '../models/store_model.dart';
import '../models/product_rating_model.dart';
import '../models/reporting_model.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal() {
    _initMockConversationsAndMessages();
  }

  MySQLConnection? _conn;
  MySQLConnection? get connection => _conn;
  bool _isConnected = false;
  bool get isConnected => _isConnected;
  String? _lastConnectionError;
  String? get lastConnectionError => _lastConnectionError;

  Future<void> resetTestState() async {
    _initMockConversationsAndMessages();
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return;
    }
    try {
      await _conn!.execute(
        "UPDATE users SET role = 'pembeli' WHERE email = 'hafidz@student.upnjatim.ac.id'",
      );
      await _conn!.execute(
        "UPDATE stores SET store_status = 'buka' WHERE store_id = 1",
      );
      await _conn!.execute("DELETE FROM store_withdrawals WHERE seller_id = 2");
      await _conn!.execute(
        "UPDATE products SET price = 15000, product_name = 'Ayam Geprek Sambal Bawang UPNVJT', stock_quantity = 25, availability = 'tersedia' WHERE product_id = 1",
      );
      await _conn!.execute(
        "DELETE FROM products WHERE product_name = 'Roti Panggang Khas FEB' OR slug LIKE '%roti-panggang%'",
      );
      await _conn!.execute(
        "DELETE FROM stores WHERE store_name LIKE '%Tester%' OR store_name LIKE '%Rizky Baru%'",
      );
      await _conn!.execute(
        "DELETE FROM messages WHERE conversation_id > 1 OR order_id LIKE 'ORD-TEST-%'",
      );
      await _conn!.execute(
        "DELETE FROM conversations WHERE conversation_id > 1 OR order_id LIKE 'ORD-TEST-%'",
      );
      await _conn!.execute(
        "DELETE FROM messages WHERE conversation_id = 1 AND message_id > 2",
      );
      await _conn!.execute(
        "UPDATE conversations SET last_message = 'Halo kak! Mau tanya apakah ayam geprek sambal bawang masih ready?', last_message_at = CURRENT_TIMESTAMP, order_id = 'ORD-20261017-001' WHERE conversation_id = 1",
      );
    } catch (_) {}
  }

  String hashPassword(String password) {
    final bytes = utf8.encode(password);
    return sha256.convert(bytes).toString();
  }

  Future<bool> connect() async {
    if (kIsWeb) {
      _isConnected = false;
      _lastConnectionError =
          'Target Web (Chrome/Edge) tidak mendukung koneksi TCP MySQL langsung. Jalankan aplikasi di target Windows Desktop (flutter run -d windows).';
      return false;
    }

    if (_conn != null && _conn!.connected) {
      _isConnected = true;
      _lastConnectionError = null;
      return true;
    }

    final attempts = <({String user, String password})>[
      (user: 'luwe', password: 'luwe123'),
      (user: 'root', password: ''),
      (user: 'root', password: 'root'),
    ];

    Object? lastErr;
    for (final cred in attempts) {
      try {
        _conn = await MySQLConnection.createConnection(
          host: '127.0.0.1',
          port: 3306,
          userName: cred.user,
          password: cred.password,
          databaseName: 'luwe_app_db',
          secure: false,
        );
        await _conn!.connect();
        _isConnected = true;
        _lastConnectionError = null;
        await _migrateTables();
        await seedInitialDataIfEmpty();
        return true;
      } catch (e) {
        lastErr = e;
        debugPrint(
          '[DatabaseService] Gagal koneksi (${cred.user}@luwe_app_db): $e',
        );
      }
    }

    _isConnected = false;
    _lastConnectionError = lastErr?.toString();
    return false;
  }

  Future<void> _migrateTables() async {
    if (_conn == null || !_conn!.connected) return;
    try {
      // 1. Create table store_withdrawals if not exists
      await _conn!.execute('''
        CREATE TABLE IF NOT EXISTS store_withdrawals (
          withdrawal_id INT AUTO_INCREMENT PRIMARY KEY,
          store_id INT NOT NULL,
          seller_id INT NOT NULL,
          amount DECIMAL(12,2) NOT NULL,
          payment_method VARCHAR(100) NOT NULL,
          account_name VARCHAR(150) NOT NULL,
          account_number VARCHAR(100) NOT NULL,
          notes TEXT,
          withdrawal_status VARCHAR(50) DEFAULT 'menunggu_verifikasi',
          requested_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
          processed_at TIMESTAMP NULL DEFAULT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
      ''');

      // 2. Query existing columns in store_withdrawals
      final colRes = await _conn!.execute(
        "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'store_withdrawals'",
      );
      final existingCols = colRes.rows
          .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
          .toSet();

      if (!existingCols.contains('gross_amount')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN gross_amount DECIMAL(12,2) DEFAULT NULL AFTER amount',
        );
      }
      if (!existingCols.contains('tax_fee')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN tax_fee DECIMAL(12,2) DEFAULT 0 AFTER gross_amount',
        );
      }
      if (!existingCols.contains('admin_fee')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN admin_fee DECIMAL(12,2) DEFAULT 0 AFTER tax_fee',
        );
      }
      if (!existingCols.contains('net_amount')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN net_amount DECIMAL(12,2) DEFAULT NULL AFTER admin_fee',
        );
      }
      if (!existingCols.contains('tax_status')) {
        await _conn!.execute(
          "ALTER TABLE store_withdrawals ADD COLUMN tax_status VARCHAR(150) DEFAULT 'Belum dikonfigurasi (Bebas Pajak)'",
        );
      }
      if (!existingCols.contains('admin_status')) {
        await _conn!.execute(
          "ALTER TABLE store_withdrawals ADD COLUMN admin_status VARCHAR(150) DEFAULT 'Belum dikonfigurasi (Bebas Biaya)'",
        );
      }
      if (!existingCols.contains('audit_trail')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN audit_trail TEXT',
        );
      }
      if (!existingCols.contains('rejection_reason')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN rejection_reason TEXT',
        );
      }
      if (!existingCols.contains('processed_at')) {
        await _conn!.execute(
          'ALTER TABLE store_withdrawals ADD COLUMN processed_at TIMESTAMP NULL DEFAULT NULL',
        );
      }

      try {
        await _conn!.execute(
          "ALTER TABLE store_withdrawals MODIFY COLUMN withdrawal_status VARCHAR(50) NOT NULL DEFAULT 'menunggu_verifikasi'",
        );
      } catch (_) {}
      try {
        await _conn!.execute(
          "DELETE FROM store_withdrawals WHERE withdrawal_status = '' OR withdrawal_status IS NULL",
        );
      } catch (_) {}

      // 3. Create table product_ratings if not exists
      await _conn!.execute('''
        CREATE TABLE IF NOT EXISTS product_ratings (
          rating_id INT AUTO_INCREMENT PRIMARY KEY,
          user_id INT NOT NULL,
          product_id INT NOT NULL,
          store_id INT NOT NULL,
          order_code VARCHAR(100) NOT NULL,
          stars INT NOT NULL,
          review_text TEXT,
          created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
          updated_at TIMESTAMP NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
          UNIQUE KEY uq_user_prod_order (user_id, product_id, order_code)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
      ''');

      // 3b. Ensure users.faculty exists and users.npm allows NULL (for non-student accounts)
      try {
        final userColRes = await _conn!.execute(
          "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users'",
        );
        final existingUserCols = userColRes.rows
            .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
            .toSet();
        if (!existingUserCols.contains('faculty')) {
          await _conn!.execute(
            "ALTER TABLE users ADD COLUMN faculty VARCHAR(150) DEFAULT 'UPN \"Veteran\" Jawa Timur' AFTER user_type",
          );
        }
        await _conn!.execute(
          'ALTER TABLE users MODIFY COLUMN npm VARCHAR(40) NULL',
        );
      } catch (_) {}

      // 4. Migrate stores columns (faculty, banner_photo)
      try {
        final storeColRes = await _conn!.execute(
          "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'stores'",
        );
        final existingStoreCols = storeColRes.rows
            .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
            .toSet();
        if (!existingStoreCols.contains('faculty')) {
          await _conn!.execute(
            "ALTER TABLE stores ADD COLUMN faculty VARCHAR(150) DEFAULT 'Fakultas Ilmu Komputer (FIK)' AFTER description",
          );
        }
        if (!existingStoreCols.contains('banner_photo')) {
          await _conn!.execute(
            "ALTER TABLE stores ADD COLUMN banner_photo TEXT DEFAULT NULL AFTER store_photo",
          );
        }
      } catch (_) {}

      // 5. Migrate orders columns (is_stock_deducted)
      try {
        final orderColRes = await _conn!.execute(
          "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders'",
        );
        final existingOrderCols = orderColRes.rows
            .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
            .toSet();
        if (!existingOrderCols.contains('is_stock_deducted')) {
          await _conn!.execute(
            "ALTER TABLE orders ADD COLUMN is_stock_deducted TINYINT(1) DEFAULT 0 AFTER order_status",
          );
        }
      } catch (_) {}

      // 6. Migrate Direct Message (conversations & messages) tables
      try {
        await _conn!.execute('''
          CREATE TABLE IF NOT EXISTS conversations (
            conversation_id INT AUTO_INCREMENT PRIMARY KEY,
            buyer_id INT NOT NULL,
            seller_id INT NOT NULL,
            store_id VARCHAR(100) DEFAULT NULL,
            store_name VARCHAR(150) DEFAULT NULL,
            buyer_name VARCHAR(150) DEFAULT NULL,
            order_id VARCHAR(100) DEFAULT NULL,
            last_message TEXT DEFAULT NULL,
            last_message_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
        ''');

        await _conn!.execute('''
          CREATE TABLE IF NOT EXISTS messages (
            message_id INT AUTO_INCREMENT PRIMARY KEY,
            conversation_id INT NOT NULL,
            sender_id INT NOT NULL,
            sender_name VARCHAR(150) DEFAULT NULL,
            message_text TEXT NOT NULL,
            order_id VARCHAR(100) DEFAULT NULL,
            is_read TINYINT(1) DEFAULT 0,
            sent_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
        ''');

        // Check columns in conversations
        final convoColRes = await _conn!.execute(
          "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'conversations'",
        );
        final existingConvoCols = convoColRes.rows
            .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
            .toSet();
        if (!existingConvoCols.contains('store_id')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN store_id VARCHAR(100) DEFAULT NULL AFTER seller_id",
          );
        }
        if (!existingConvoCols.contains('store_name')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN store_name VARCHAR(150) DEFAULT NULL AFTER store_id",
          );
        }
        if (!existingConvoCols.contains('buyer_name')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN buyer_name VARCHAR(150) DEFAULT NULL AFTER store_name",
          );
        }
        if (!existingConvoCols.contains('order_id')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN order_id VARCHAR(100) DEFAULT NULL AFTER buyer_name",
          );
        }
        if (!existingConvoCols.contains('last_message')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN last_message TEXT DEFAULT NULL AFTER order_id",
          );
        }
        if (!existingConvoCols.contains('last_message_at')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN last_message_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP AFTER last_message",
          );
        }
        if (!existingConvoCols.contains('created_at')) {
          await _conn!.execute(
            "ALTER TABLE conversations ADD COLUMN created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP AFTER last_message_at",
          );
        }

        // Check columns in messages
        final msgColRes = await _conn!.execute(
          "SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'messages'",
        );
        final existingMsgCols = msgColRes.rows
            .map((r) => r.assoc()['COLUMN_NAME']?.toLowerCase() ?? '')
            .toSet();
        if (!existingMsgCols.contains('order_id')) {
          await _conn!.execute(
            "ALTER TABLE messages ADD COLUMN order_id VARCHAR(100) DEFAULT NULL AFTER message_text",
          );
        }
        if (!existingMsgCols.contains('is_read')) {
          await _conn!.execute(
            "ALTER TABLE messages ADD COLUMN is_read TINYINT(1) DEFAULT 0 AFTER order_id",
          );
        }
        if (!existingMsgCols.contains('sender_name')) {
          await _conn!.execute(
            "ALTER TABLE messages ADD COLUMN sender_name VARCHAR(150) DEFAULT NULL AFTER sender_id",
          );
        }
      } catch (_) {}
    } catch (e) {
      debugPrint('[DatabaseService Migration Error] $e');
    }
  }

  Future<void> seedInitialDataIfEmpty() async {
    if (_conn == null || !_conn!.connected) return;

    try {
      await _conn!.execute('''
        CREATE TABLE IF NOT EXISTS product_ratings (
          rating_id INT AUTO_INCREMENT PRIMARY KEY,
          user_id INT NOT NULL,
          product_id INT NOT NULL,
          store_id INT NOT NULL,
          order_code VARCHAR(100) NOT NULL,
          stars INT NOT NULL,
          review_text TEXT,
          created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
          updated_at TIMESTAMP NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
          UNIQUE KEY uq_user_prod_order (user_id, product_id, order_code)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
      ''');

      final userCheck = await _conn!.execute(
        'SELECT COUNT(*) AS total FROM users',
      );
      int userCount = 0;
      for (final row in userCheck.rows) {
        userCount = int.tryParse(row.assoc()['total'] ?? '0') ?? 0;
      }

      if (userCount == 0) {
        final hash1 = hashPassword('password123');

        // Seed Pembeli (Hafidz)
        await _conn!.execute(
          'INSERT INTO users (full_name, npm, email, password_hash, user_type, role, phone, profile_photo, account_status) '
          'VALUES (:name, :npm, :email, :pass, :utype, :role, :phone, :photo, :status)',
          {
            'name': 'Hafidz Ahmad',
            'npm': '22081010045',
            'email': 'hafidz@student.upnjatim.ac.id',
            'pass': hash1,
            'utype': 'mahasiswa',
            'role': 'pembeli',
            'phone': '081234567890',
            'photo':
                'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=400&q=80',
            'status': 'aktif',
          },
        );

        // Seed Penjual (Adistya) - Verified
        final resSeller = await _conn!.execute(
          'INSERT INTO users (full_name, npm, email, password_hash, user_type, role, phone, profile_photo, account_status) '
          'VALUES (:name, :npm, :email, :pass, :utype, :role, :phone, :photo, :status)',
          {
            'name': 'Adistya Putri',
            'npm': '22081010088',
            'email': 'adistya@student.upnjatim.ac.id',
            'pass': hash1,
            'utype': 'mahasiswa',
            'role': 'penjual',
            'phone': '081987654321',
            'photo':
                'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80',
            'status': 'aktif',
          },
        );
        final sellerId = resSeller.lastInsertID.toInt();

        // Seed Store for Adistya
        final resStore = await _conn!.execute(
          'INSERT INTO stores (seller_id, store_name, slug, description, store_location, store_status, verification_status) '
          'VALUES (:seller_id, :name, :slug, :desc, :loc, :status, "disetujui")',
          {
            'seller_id': sellerId,
            'name': 'Warung Sambal Kampus UPN',
            'slug': 'warung-sambal-kampus-upn',
            'desc':
                'Kuliner pedas nikmat karya mahasiswa wirausaha UPN "Veteran" Jawa Timur.',
            'loc': 'Selasar Gedung Bersama FIK Lt. 1',
            'status': 'buka',
          },
        );
        final storeId = resStore.lastInsertID.toInt();

        // Seed Products
        final products = [
          {
            'store_id': storeId,
            'category_id': 1,
            'name': 'Ayam Geprek Sambal Bawang UPNVJT',
            'slug': 'ayam-geprek-sambal-bawang-upnvjt',
            'desc':
                'Ayam krispi gurih dengan ulekan cabai rawit pedas segar khas sambal bawang Surabaya, disajikan hangat bersama nasi pulen dan lalapan segar.',
            'price': 15000,
            'stock': 25,
            'img':
                'https://images.unsplash.com/photo-1626082927389-6cd097cdc6ec?auto=format&fit=crop&w=800&q=80',
          },
          {
            'store_id': storeId,
            'category_id': 1,
            'name': 'Nasi Bakar Cakalang Suwir Kemangi',
            'slug': 'nasi-bakar-cakalang-suwir-kemangi',
            'desc':
                'Nasi gurih dibungkus daun pisang aroma rempah wangi dengan isian melimpah cakalang asap suwir dan kemangi segar.',
            'price': 14000,
            'stock': 15,
            'img':
                'https://images.unsplash.com/photo-1604908176997-125f25cc6f3d?auto=format&fit=crop&w=800&q=80',
          },
          {
            'store_id': storeId,
            'category_id': 3,
            'name': 'Es Teh Melati Jumbo Kampus',
            'slug': 'es-teh-melati-jumbo-kampus',
            'desc':
                'Es teh melati seduh tradisional poci tanah liat dengan aroma melati wangi semerbak, pelepas dahaga nomor satu saat terik perkuliahan.',
            'price': 5000,
            'stock': 50,
            'img':
                'https://images.unsplash.com/photo-1556679343-c7306c1976bc?auto=format&fit=crop&w=800&q=80',
          },
          {
            'store_id': storeId,
            'category_id': 2,
            'name': 'Dimsum Ayam Mentai Melted (4 pcs)',
            'slug': 'dimsum-ayam-mentai-melted',
            'desc':
                'Dimsum olahan daging ayam asli dengan topping saus mentai gurih creamy yang ditorch hingga wangi.',
            'price': 16000,
            'stock': 20,
            'img':
                'https://images.unsplash.com/photo-1496116218417-1a781b1c416c?auto=format&fit=crop&w=800&q=80',
          },
          {
            'store_id': storeId,
            'category_id': 1,
            'name': 'Ayam Krispi Saus Lava + Es Teh Jumbo',
            'slug': 'ayam-krispi-saus-lava-es-teh',
            'desc':
                'Menu kenyang andalan mahasiswa tanggal tua: Nasi putih pulen, ayam krispi saus lava pedas manis, plus free Es Teh Jumbo.',
            'price': 18000,
            'stock': 30,
            'img':
                'https://images.unsplash.com/photo-1562967914-608f82629710?auto=format&fit=crop&w=800&q=80',
          },
          {
            'store_id': storeId,
            'category_id': 3,
            'name': 'Es Kopi Susu Gula Aren UPN',
            'slug': 'es-kopi-susu-gula-aren-upn',
            'desc':
                'Espresso blend Arabika-Robusta lokal dengan susu creamy dan sirup gula aren murni. Teman nugas skripsi & deadline kuliah.',
            'price': 12000,
            'stock': 25,
            'img':
                'https://images.unsplash.com/photo-1517701604599-bb29b565090c?auto=format&fit=crop&w=800&q=80',
          },
        ];

        for (final p in products) {
          final resProd = await _conn!.execute(
            'INSERT INTO products (store_id, category_id, product_name, slug, description, price, stock_quantity, availability, is_active) '
            'VALUES (:store_id, :cat_id, :name, :slug, :desc, :price, :stock, "tersedia", 1)',
            {
              'store_id': p['store_id'],
              'cat_id': p['category_id'],
              'name': p['name'],
              'slug': p['slug'],
              'desc': p['desc'],
              'price': p['price'],
              'stock': p['stock'],
            },
          );
          final pId = resProd.lastInsertID.toInt();

          await _conn!.execute(
            'INSERT INTO product_media (product_id, media_type, media_url, is_primary, display_order) '
            'VALUES (:pId, "foto", :url, 1, 1)',
            {'pId': pId, 'url': p['img']},
          );
        }
      }

      await _seedReportingSampleOrdersIfNeeded();
    } catch (_) {}
  }

  /// Seeds idempotent multi-date, multi-category, multi-item, multi-status, and
  /// multi-store sample transactions once so the Data Reporting dashboard
  /// immediately displays multi-bar, multi-point line, and multi-slice donut charts.
  Future<void> _seedReportingSampleOrdersIfNeeded() async {
    if (_conn == null || !_conn!.connected) return;
    try {
      final existsRes = await _conn!.execute(
        "SELECT COUNT(*) AS cnt FROM orders WHERE order_code LIKE 'LW-RPT-%'",
      );
      final existingCount =
          int.tryParse(existsRes.rows.first.assoc()['cnt'] ?? '0') ?? 0;
      if (existingCount > 0) return;

      // Ensure baseline buyer (Hafidz) and primary store (store_id = 1) exist
      final buyerRes = await _conn!.execute(
        "SELECT user_id FROM users WHERE email = 'hafidz@student.upnjatim.ac.id' LIMIT 1",
      );
      if (buyerRes.rows.isEmpty) return;
      final buyerId =
          int.tryParse(buyerRes.rows.first.assoc()['user_id'] ?? '1') ?? 1;

      final store1Res = await _conn!.execute(
        'SELECT store_id FROM stores ORDER BY store_id ASC LIMIT 1',
      );
      if (store1Res.rows.isEmpty) return;
      final store1Id =
          int.tryParse(store1Res.rows.first.assoc()['store_id'] ?? '1') ?? 1;

      final prodRes = await _conn!.execute(
        'SELECT product_id, product_name, price FROM products WHERE store_id = :sid ORDER BY product_id ASC',
        {'sid': store1Id},
      );
      if (prodRes.rows.isEmpty) return;
      final store1Prods = prodRes.rows.map((r) => r.assoc()).toList();

      // Ensure a second approved campus store exists for Tenant/Store comparisons
      int? store2Id;
      List<Map<String, String?>> store2Prods = [];
      final existingStore2 = await _conn!.execute(
        "SELECT store_id FROM stores WHERE slug = 'danus-sifo-upn' LIMIT 1",
      );
      if (existingStore2.rows.isNotEmpty) {
        store2Id = int.tryParse(
          existingStore2.rows.first.assoc()['store_id'] ?? '',
        );
      } else {
        final seller2Res = await _conn!.execute(
          "SELECT user_id FROM users WHERE email = 'danussifo@student.upnjatim.ac.id' LIMIT 1",
        );
        int seller2Id;
        if (seller2Res.rows.isNotEmpty) {
          seller2Id =
              int.tryParse(seller2Res.rows.first.assoc()['user_id'] ?? '0') ??
              0;
        } else {
          final insSeller2 = await _conn!.execute(
            'INSERT INTO users (full_name, npm, email, password_hash, user_type, faculty, role, phone, profile_photo, account_status) '
            'VALUES ("Danus SIFO UPN", "22082010200", "danussifo@student.upnjatim.ac.id", :pass, "mahasiswa", "Fakultas Ilmu Komputer (FIK)", "penjual", "081333444555", :photo, "aktif")',
            {
              'pass': hashPassword('password123'),
              'photo':
                  'https://images.unsplash.com/photo-1504674900247-0877df9cc836?auto=format&fit=crop&w=400&q=80',
            },
          );
          seller2Id = insSeller2.lastInsertID.toInt();
        }
        final insStore2 = await _conn!.execute(
          'INSERT INTO stores (seller_id, store_name, slug, description, faculty, store_location, store_status, verification_status) '
          'VALUES (:sellerId, "Danus SIFO Kampus", "danus-sifo-upn", "Danusan mahasiswa Sistem Informasi UPNVJT.", "Fakultas Ilmu Komputer (FIK)", "Selasar Lab FIK Lt. 2", "buka", "disetujui")',
          {'sellerId': seller2Id},
        );
        store2Id = insStore2.lastInsertID.toInt();

        final s2Products = [
          {
            'cat': 4,
            'name': 'Paket Hemat Ayam Katsu + Es Teh',
            'slug': 'paket-hemat-ayam-katsu-sifo',
            'price': 20000,
            'img':
                'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?auto=format&fit=crop&w=800&q=80',
          },
          {
            'cat': 2,
            'name': 'Risol Mayo Beef Melted SIFO',
            'slug': 'risol-mayo-beef-melted-sifo',
            'price': 12000,
            'img':
                'https://images.unsplash.com/photo-1541544741938-0af808871cc0?auto=format&fit=crop&w=800&q=80',
          },
          {
            'cat': 3,
            'name': 'Es Matcha Latte Kampus',
            'slug': 'es-matcha-latte-kampus',
            'price': 14000,
            'img':
                'https://images.unsplash.com/photo-1515823064-d6e0c04616a7?auto=format&fit=crop&w=800&q=80',
          },
        ];
        for (final p in s2Products) {
          final rP = await _conn!.execute(
            'INSERT INTO products (store_id, category_id, product_name, slug, description, price, stock_quantity, availability, is_active) '
            'VALUES (:sid, :cid, :name, :slug, "Menu unggulan danusan mahasiswa UPNVJT.", :price, 30, "tersedia", 1)',
            {
              'sid': store2Id,
              'cid': p['cat'],
              'name': p['name'],
              'slug': p['slug'],
              'price': p['price'],
            },
          );
          final pId = rP.lastInsertID.toInt();
          await _conn!.execute(
            'INSERT INTO product_media (product_id, media_type, media_url, is_primary, display_order) '
            'VALUES (:pId, "foto", :url, 1, 1)',
            {'pId': pId, 'url': p['img']},
          );
        }
      }

      if (store2Id != null) {
        final s2ProdRes = await _conn!.execute(
          'SELECT product_id, product_name, price FROM products WHERE store_id = :sid ORDER BY product_id ASC',
          {'sid': store2Id},
        );
        store2Prods = s2ProdRes.rows.map((r) => r.assoc()).toList();
      }

      // Ensure Category 4 (Paket Hemat) also has a menu item in store 1
      final hasPaket = store1Prods.any(
        (p) => (p['product_name'] ?? '').contains('Paket Hemat'),
      );
      if (!hasPaket) {
        final rPaket = await _conn!.execute(
          'INSERT IGNORE INTO products (store_id, category_id, product_name, slug, description, price, stock_quantity, availability, is_active) '
          'VALUES (:sid, 4, "Paket Hemat Geprek + Es Kopi", "paket-hemat-geprek-es-kopi", "Paket kombo makan siang + kopi gula aren spesial mahasiswa.", 24000, 25, "tersedia", 1)',
          {'sid': store1Id},
        );
        final paketId = rPaket.lastInsertID.toInt();
        if (paketId > 0) {
          await _conn!.execute(
            'INSERT INTO product_media (product_id, media_type, media_url, is_primary, display_order) '
            'VALUES (:pId, "foto", "https://images.unsplash.com/photo-1562967914-608f82629710?auto=format&fit=crop&w=800&q=80", 1, 1)',
            {'pId': paketId},
          );
          final refreshed = await _conn!.execute(
            'SELECT product_id, product_name, price FROM products WHERE store_id = :sid ORDER BY product_id ASC',
            {'sid': store1Id},
          );
          store1Prods
            ..clear()
            ..addAll(refreshed.rows.map((r) => r.assoc()));
        }
      }

      // Helper to insert a sample reporting order N days ago with multiple items
      Future<void> insertOrder({
        required String code,
        required int storeId,
        required int daysAgo,
        required String status,
        required List<({Map<String, String?> prod, int qty})> items,
      }) async {
        double subtotal = 0;
        for (final it in items) {
          final price = double.tryParse(it.prod['price'] ?? '0') ?? 0;
          subtotal += price * it.qty;
        }
        const deliveryFee = 2000.0;
        final total = subtotal + deliveryFee;
        final resOrder = await _conn!.execute(
          'INSERT IGNORE INTO orders (order_code, buyer_id, store_id, fulfillment_method, fulfillment_address, buyer_note, subtotal, delivery_fee, total_amount, order_status, is_stock_deducted, ordered_at) '
          'VALUES (:code, :buyerId, :storeId, "diantar", "Gedung FIK UPNVJT", "Sample data reporting", :sub, :del, :tot, :status, 1, DATE_SUB(NOW(), INTERVAL :days DAY))',
          {
            'code': code,
            'buyerId': buyerId,
            'storeId': storeId,
            'sub': subtotal,
            'del': deliveryFee,
            'tot': total,
            'status': status,
            'days': daysAgo,
          },
        );
        final orderId = resOrder.lastInsertID.toInt();
        if (orderId <= 0) return;

        for (final it in items) {
          final pId = int.tryParse(it.prod['product_id'] ?? '0') ?? 0;
          final price = double.tryParse(it.prod['price'] ?? '0') ?? 0;
          await _conn!.execute(
            'INSERT INTO order_items (order_id, product_id, product_name, unit_price, quantity, line_total) '
            'VALUES (:oId, :pId, :pName, :price, :qty, :line)',
            {
              'oId': orderId,
              'pId': pId,
              'pName': it.prod['product_name'] ?? 'Menu Kampus',
              'price': price,
              'qty': it.qty,
              'line': price * it.qty,
            },
          );
        }

        await _conn!.execute(
          'INSERT INTO payments (order_id, payment_method, payment_amount, payment_status, paid_at) '
          'VALUES (:oId, "qris", :amt, :pStatus, DATE_SUB(NOW(), INTERVAL :days DAY))',
          {
            'oId': orderId,
            'amt': total,
            'pStatus': status == 'selesai' ? 'berhasil' : 'menunggu_pembayaran',
            'days': daysAgo,
          },
        );
      }

      Map<String, String?> pAt(List<Map<String, String?>> list, int i) =>
          list[i % list.length];

      // Multi-date, multi-category, multi-item, multi-status orders for Store 1
      final store1Schedule = <({
        String code,
        int daysAgo,
        String status,
        List<(int prodIdx, int qty)> picks,
      })>[
        (code: 'LW-RPT-001', daysAgo: 42, status: 'selesai', picks: [(0, 3), (2, 4)]),
        (code: 'LW-RPT-002', daysAgo: 35, status: 'selesai', picks: [(1, 2), (3, 3)]),
        (code: 'LW-RPT-003', daysAgo: 28, status: 'selesai', picks: [(4, 3), (5, 2)]),
        (code: 'LW-RPT-004', daysAgo: 21, status: 'selesai', picks: [(0, 4), (3, 2), (2, 3)]),
        (code: 'LW-RPT-005', daysAgo: 16, status: 'selesai', picks: [(6, 2), (5, 3)]),
        (code: 'LW-RPT-006', daysAgo: 12, status: 'selesai', picks: [(1, 4), (2, 5)]),
        (code: 'LW-RPT-007', daysAgo: 9, status: 'selesai', picks: [(3, 4), (5, 4)]),
        (code: 'LW-RPT-008', daysAgo: 7, status: 'selesai', picks: [(0, 5), (6, 2)]),
        (code: 'LW-RPT-009', daysAgo: 5, status: 'selesai', picks: [(4, 3), (3, 2), (2, 4)]),
        (code: 'LW-RPT-010', daysAgo: 4, status: 'diproses', picks: [(1, 2), (5, 2)]),
        (code: 'LW-RPT-011', daysAgo: 3, status: 'selesai', picks: [(0, 3), (6, 3), (5, 2)]),
        (code: 'LW-RPT-012', daysAgo: 2, status: 'siap_diambil', picks: [(3, 3), (2, 3)]),
        (code: 'LW-RPT-013', daysAgo: 1, status: 'selesai', picks: [(4, 4), (1, 2), (5, 3)]),
        (code: 'LW-RPT-014', daysAgo: 1, status: 'dibatalkan', picks: [(0, 2)]),
        (code: 'LW-RPT-015', daysAgo: 0, status: 'menunggu_konfirmasi', picks: [(6, 2), (3, 2)]),
      ];

      for (final entry in store1Schedule) {
        await insertOrder(
          code: entry.code,
          storeId: store1Id,
          daysAgo: entry.daysAgo,
          status: entry.status,
          items: entry.picks
              .map((pick) => (prod: pAt(store1Prods, pick.$1), qty: pick.$2))
              .toList(),
        );
      }

      // Multi-date orders for Store 2 (so Tenant / Store comparisons show multiple stores)
      if (store2Id != null && store2Prods.isNotEmpty) {
        final store2Schedule = <({
          String code,
          int daysAgo,
          String status,
          List<(int prodIdx, int qty)> picks,
        })>[
          (code: 'LW-RPT-S2-001', daysAgo: 24, status: 'selesai', picks: [(0, 3), (2, 2)]),
          (code: 'LW-RPT-S2-002', daysAgo: 14, status: 'selesai', picks: [(1, 4), (2, 3)]),
          (code: 'LW-RPT-S2-003', daysAgo: 6, status: 'selesai', picks: [(0, 4), (1, 2)]),
          (code: 'LW-RPT-S2-004', daysAgo: 2, status: 'selesai', picks: [(0, 2), (2, 4)]),
        ];
        for (final entry in store2Schedule) {
          await insertOrder(
            code: entry.code,
            storeId: store2Id,
            daysAgo: entry.daysAgo,
            status: entry.status,
            items: entry.picks
                .map((pick) => (prod: pAt(store2Prods, pick.$1), qty: pick.$2))
                .toList(),
          );
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService Seed Reporting Error] $e');
    }
  }

  // Authentication: Login
  Future<UserModel?> login(String emailOrNpm, String password) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      final hashed = hashPassword(password);
      final res = await _conn!.execute(
        'SELECT u.*, s.store_id, s.store_name, s.store_location, s.description AS store_desc, '
        's.contact_phone, s.store_photo, s.store_status, s.verification_status, s.rejection_reason '
        'FROM users u '
        'LEFT JOIN stores s ON u.user_id = s.seller_id '
        'WHERE (u.email = :query OR u.npm = :query) AND u.password_hash = :hash AND u.account_status = "aktif"',
        {'query': emailOrNpm.trim(), 'hash': hashed},
      );

      if (res.rows.isEmpty) return null;

      final row = res.rows.first.assoc();
      return _mapRowToUserModel(row);
    } catch (_) {
      return null;
    }
  }

  // Authentication: Register
  // Rule: Semua pendaftar baru dimulai sebagai PEMBELI (role = 'pembeli') tanpa toko.
  Future<UserModel?> register({
    required String fullName,
    required String npm,
    required String email,
    required String password,
    required String phone,
    required String userType,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      final hash = hashPassword(password);

      final res = await _conn!.execute(
        'INSERT INTO users (full_name, npm, email, password_hash, user_type, role, phone, profile_photo, account_status) '
        'VALUES (:name, :npm, :email, :pass, :utype, "pembeli", :phone, :photo, "aktif")',
        {
          'name': fullName.trim(),
          'npm': npm.trim().isEmpty ? null : npm.trim(),
          'email': email.trim(),
          'pass': hash,
          'utype': userType,
          'phone': phone.trim(),
          'photo':
              'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=400&q=80',
        },
      );

      final newUserId = res.lastInsertID.toInt();

      return UserModel(
        id: 'user_$newUserId',
        dbUserId: newUserId,
        dbStoreId: null,
        name: fullName.trim(),
        email: email.trim(),
        npm: npm.trim(),
        faculty: 'UPN "Veteran" Jawa Timur',
        studyProgram: userType.toUpperCase(),
        phoneNumber: phone.trim(),
        role: UserRole.buyer,
        avatarUrl:
            'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=400&q=80',
        storeName: '',
        storeLocation: '',
        isStoreOpen: false,
        verificationStatus: StoreVerificationStatus.none,
        userType: userType,
      );
    } catch (_) {
      return null;
    }
  }

  // Store Application Submission (Alur Verifikasi Toko)
  Future<UserModel?> submitStoreApplication({
    required int userId,
    required String storeName,
    required String storeLocation,
    required String storeDescription,
    required String contactPhone,
    String? storePhoto,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      final slug =
          '${storeName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-')}-${DateTime.now().millisecondsSinceEpoch}';

      // Check if store entry already exists
      final check = await _conn!.execute(
        'SELECT store_id FROM stores WHERE seller_id = :userId',
        {'userId': userId},
      );

      int storeId;
      if (check.rows.isNotEmpty) {
        storeId = int.parse(check.rows.first.assoc()['store_id']!);
        await _conn!.execute(
          'UPDATE stores SET store_name = :name, slug = :slug, description = :desc, '
          'store_location = :loc, contact_phone = :phone, store_photo = :photo, '
          'verification_status = "menunggu_verifikasi", rejection_reason = NULL '
          'WHERE store_id = :storeId',
          {
            'name': storeName.trim(),
            'slug': slug,
            'desc': storeDescription.trim(),
            'loc': storeLocation.trim(),
            'phone': contactPhone.trim(),
            'photo': storePhoto,
            'storeId': storeId,
          },
        );
      } else {
        final res = await _conn!.execute(
          'INSERT INTO stores (seller_id, store_name, slug, description, store_location, contact_phone, store_photo, store_status, verification_status) '
          'VALUES (:userId, :name, :slug, :desc, :loc, :phone, :photo, "buka", "menunggu_verifikasi")',
          {
            'userId': userId,
            'name': storeName.trim(),
            'slug': slug,
            'desc': storeDescription.trim(),
            'loc': storeLocation.trim(),
            'phone': contactPhone.trim(),
            'photo': storePhoto,
          },
        );
        storeId = res.lastInsertID.toInt();
      }

      // Re-fetch user to return updated model
      final userRes = await _conn!.execute(
        'SELECT u.*, s.store_id, s.store_name, s.store_location, s.description AS store_desc, '
        's.contact_phone, s.store_photo, s.store_status, s.verification_status, s.rejection_reason '
        'FROM users u '
        'LEFT JOIN stores s ON u.user_id = s.seller_id '
        'WHERE u.user_id = :userId',
        {'userId': userId},
      );

      if (userRes.rows.isNotEmpty) {
        return _mapRowToUserModel(userRes.rows.first.assoc());
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // Admin / Simulation Review of Store Application
  Future<UserModel?> reviewStoreApplication({
    required int storeId,
    required bool approve,
    String? rejectionReason,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      final statusStr = approve ? 'disetujui' : 'ditolak';

      await _conn!.execute(
        'UPDATE stores SET verification_status = :status, rejection_reason = :reason, verified_at = CURRENT_TIMESTAMP WHERE store_id = :storeId',
        {
          'status': statusStr,
          'reason': approve
              ? null
              : (rejectionReason ??
                    'Dokumen pendukung atau lokasi stan belum terdaftar di pengelola kantin kampus.'),
          'storeId': storeId,
        },
      );

      // If approved, update users.role = 'penjual'. If rejected, keep role = 'pembeli'.
      await _conn!.execute(
        'UPDATE users u '
        'JOIN stores s ON u.user_id = s.seller_id '
        'SET u.role = :role '
        'WHERE s.store_id = :storeId',
        {'role': approve ? 'penjual' : 'pembeli', 'storeId': storeId},
      );

      final res = await _conn!.execute(
        'SELECT u.*, s.store_id, s.store_name, s.store_location, s.description AS store_desc, '
        's.contact_phone, s.store_photo, s.store_status, s.verification_status, s.rejection_reason '
        'FROM stores s '
        'JOIN users u ON s.seller_id = u.user_id '
        'WHERE s.store_id = :storeId',
        {'storeId': storeId},
      );

      if (res.rows.isNotEmpty) {
        return _mapRowToUserModel(res.rows.first.assoc());
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // Fetch all products from MySQL
  Future<List<MenuItemModel>> fetchProducts() async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }

    try {
      final res = await _conn!.execute(
        'SELECT p.*, s.store_name, s.store_location, c.category_name, '
        '(SELECT media_url FROM product_media WHERE product_id = p.product_id AND media_type = "foto" ORDER BY is_primary DESC LIMIT 1) AS image_url '
        'FROM products p '
        'JOIN stores s ON p.store_id = s.store_id '
        'JOIN categories c ON p.category_id = c.category_id '
        'WHERE p.is_active = 1 '
        'ORDER BY p.product_id DESC',
      );

      final List<MenuItemModel> items = [];
      for (final row in res.rows) {
        final a = row.assoc();
        final pId = a['product_id'] ?? '0';
        final price = double.tryParse(a['price'] ?? '0')?.toInt() ?? 0;
        final stock = int.tryParse(a['stock_quantity'] ?? '0') ?? 0;
        final isAvail = a['availability'] == 'tersedia' && stock > 0;
        final img =
            a['image_url'] ??
            'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?auto=format&fit=crop&w=800&q=80';

        items.add(
          MenuItemModel(
            id: 'menu_$pId',
            dbProductId: int.tryParse(pId),
            merchantId: 'store_${a['store_id']}',
            merchantName: a['store_name'] ?? 'Kantin UPN',
            merchantLocation: a['store_location'] ?? 'Kantin Kampus',
            name: a['product_name'] ?? 'Menu Kampus',
            description: a['description'] ?? '',
            price: price,
            imageUrl: img,
            category: a['category_name'] ?? 'Makanan Utama',
            isReadyStock: isAvail,
            stockCount: stock,
            rating: 4.9,
            reviewCount: 45,
            soldCount: 120,
            tags: const ['Halal', 'UPNVJT Terverifikasi'],
          ),
        );
      }
      return items;
    } catch (_) {
      return [];
    }
  }

  // Fetch products strictly belonging to a specific store from MySQL
  Future<List<MenuItemModel>> fetchProductsByStore(int storeId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }

    try {
      final res = await _conn!.execute(
        'SELECT p.*, s.store_name, s.store_location, c.category_name, '
        '(SELECT media_url FROM product_media WHERE product_id = p.product_id AND media_type = "foto" ORDER BY is_primary DESC LIMIT 1) AS image_url '
        'FROM products p '
        'JOIN stores s ON p.store_id = s.store_id '
        'JOIN categories c ON p.category_id = c.category_id '
        'WHERE p.store_id = :storeId AND p.is_active = 1 '
        'ORDER BY p.product_id DESC',
        {'storeId': storeId},
      );

      final List<MenuItemModel> items = [];
      for (final row in res.rows) {
        final a = row.assoc();
        final pId = a['product_id'] ?? '0';
        final price = double.tryParse(a['price'] ?? '0')?.toInt() ?? 0;
        final stock = int.tryParse(a['stock_quantity'] ?? '0') ?? 0;
        final isAvail = a['availability'] == 'tersedia' && stock > 0;
        final img =
            a['image_url'] ??
            'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?auto=format&fit=crop&w=800&q=80';

        items.add(
          MenuItemModel(
            id: 'menu_$pId',
            dbProductId: int.tryParse(pId),
            merchantId: 'store_${a['store_id']}',
            merchantName: a['store_name'] ?? 'Kantin UPN',
            merchantLocation: a['store_location'] ?? 'Kantin Kampus',
            name: a['product_name'] ?? 'Menu Kampus',
            description: a['description'] ?? '',
            price: price,
            imageUrl: img,
            category: a['category_name'] ?? 'Makanan Utama',
            isReadyStock: isAvail,
            stockCount: stock,
            rating: 4.9,
            reviewCount: 45,
            soldCount: 120,
            tags: const ['Halal', 'UPNVJT Terverifikasi'],
          ),
        );
      }
      return items;
    } catch (_) {
      return [];
    }
  }

  // Fetch approved stores from MySQL
  Future<List<StoreModel>> fetchStores() async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }

    try {
      final res = await _conn!.execute(
        'SELECT s.*, u.full_name AS seller_name '
        'FROM stores s '
        'JOIN users u ON s.seller_id = u.user_id '
        'WHERE s.verification_status = "disetujui" '
        'ORDER BY s.store_id ASC',
      );

      final List<StoreModel> list = [];
      for (final row in res.rows) {
        final a = row.assoc();
        final sId = a['store_id'] ?? '0';
        final name = a['store_name'] ?? 'Toko Kampus';
        final loc = a['store_location'] ?? 'Kantin Giri Reksa';
        final photo =
            a['store_photo'] ??
            'https://images.unsplash.com/photo-1555396273-367ea4eb4db5?auto=format&fit=crop&w=800&q=80';
        final isOpen = (a['store_status'] ?? 'buka') == 'buka';
        final desc =
            a['description'] ??
            'Kuliner danusan mahasiswa UPN "Veteran" Jawa Timur.';

        String faculty = 'UPN "Veteran" Jawa Timur';
        String facultyShort = 'UPNVJT';
        if (loc.contains('FIK') || name.contains('FIK')) {
          faculty = 'Fakultas Ilmu Komputer (FIK)';
          facultyShort = 'FIK';
        } else if (loc.contains('FEB') || name.contains('FEB')) {
          faculty = 'Fakultas Ekonomi dan Bisnis (FEB)';
          facultyShort = 'FEB';
        } else if (loc.contains('FT') ||
            name.contains('FT') ||
            loc.contains('Teknik')) {
          faculty = 'Fakultas Teknik (FT)';
          facultyShort = 'FT';
        } else if (loc.contains('FISIP') || name.contains('FISIP')) {
          faculty = 'Fakultas Ilmu Sosial dan Ilmu Politik (FISIP)';
          facultyShort = 'FISIP';
        } else if (loc.contains('Giri Reksa')) {
          faculty = 'Kantin Giri Reksa';
          facultyShort = 'Giri Reksa';
        }

        final isDanusan =
            name.toLowerCase().contains('danusan') ||
            desc.toLowerCase().contains('danusan');

        list.add(
          StoreModel(
            id: 'store_$sId',
            dbStoreId: int.tryParse(sId),
            sellerId: int.tryParse(a['seller_id'] ?? '0'),
            name: name,
            slug: a['slug'] ?? 'store-$sId',
            description: desc,
            faculty: faculty,
            facultyShort: facultyShort,
            organization: isDanusan
                ? 'Danusan Mahasiswa $facultyShort'
                : 'Usaha Mahasiswa UPNVJT',
            categories: const [
              'Makanan Utama',
              'Minuman Segar',
              'Cemilan & Snack',
            ],
            location: loc,
            bannerUrl: photo,
            logoUrl: photo,
            rating: 4.9,
            reviewCount: 65,
            isOpen: isOpen,
            deliveryTimeEstimate: '10 - 20 mnt',
            deliveryLocation: 'Antar ke Selasar/Kelas $facultyShort',
            isDanusan: isDanusan,
            isVerified: true,
          ),
        );
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  // Submit or update product rating with backend validation
  Future<String?> submitProductRating({
    required int userId,
    required int productId,
    required int storeId,
    required String orderCode,
    required int stars,
    required String reviewText,
  }) async {
    if (_conn == null || !_conn!.connected) return null;

    try {
      // 1. Data-layer validation: Verify that the user has a completed order for this product
      final checkOrder = await _conn!.execute(
        'SELECT o.order_id FROM orders o '
        'JOIN order_items oi ON o.order_id = oi.order_id '
        'WHERE o.order_code = :code AND o.buyer_id = :userId AND o.order_status = "selesai" AND oi.product_id = :pId',
        {'code': orderCode, 'userId': userId, 'pId': productId},
      );

      if (checkOrder.rows.isEmpty) {
        return 'Hanya pembeli yang memiliki pesanan selesai untuk produk ini yang berhak memberikan penilaian.';
      }

      // 2. Ensure table exists
      await _conn!.execute(
        'CREATE TABLE IF NOT EXISTS product_ratings ('
        'rating_id INT AUTO_INCREMENT PRIMARY KEY, '
        'user_id INT NOT NULL, '
        'product_id INT NOT NULL, '
        'store_id INT NOT NULL, '
        'order_code VARCHAR(64) NOT NULL, '
        'stars INT NOT NULL, '
        'review_text TEXT, '
        'created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, '
        'updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP, '
        'UNIQUE KEY unique_user_order_product (user_id, order_code, product_id)'
        ')',
      );

      // 3. Insert or update
      await _conn!.execute(
        'INSERT INTO product_ratings (user_id, product_id, store_id, order_code, stars, review_text) '
        'VALUES (:userId, :pId, :storeId, :code, :stars, :review) '
        'ON DUPLICATE KEY UPDATE stars = :stars, review_text = :review, updated_at = CURRENT_TIMESTAMP',
        {
          'userId': userId,
          'pId': productId,
          'storeId': storeId,
          'code': orderCode,
          'stars': stars,
          'review': reviewText.trim(),
        },
      );

      return null;
    } catch (e) {
      return 'Gagal menyimpan penilaian ke database: $e';
    }
  }

  // Fetch all ratings from MySQL
  Future<List<ProductRatingModel>> fetchProductRatings() async {
    if (_conn == null || !_conn!.connected) return [];

    try {
      final res = await _conn!.execute(
        'SELECT r.*, u.full_name AS user_name, u.profile_photo AS user_avatar, u.faculty AS user_faculty, '
        'p.product_name '
        'FROM product_ratings r '
        'JOIN users u ON r.user_id = u.user_id '
        'JOIN products p ON r.product_id = p.product_id '
        'ORDER BY r.rating_id DESC',
      );

      final List<ProductRatingModel> list = [];
      for (final row in res.rows) {
        final a = row.assoc();
        final rId = a['rating_id'] ?? '0';
        final pId = a['product_id'] ?? '0';
        final sId = a['store_id'] ?? '0';
        final uId = a['user_id'] ?? '0';

        list.add(
          ProductRatingModel(
            id: 'rating_$rId',
            userId: 'user_$uId',
            dbUserId: int.tryParse(uId),
            userName: a['user_name'] ?? 'Mahasiswa UPN',
            userAvatar: a['user_avatar'],
            userFaculty: a['user_faculty'] ?? 'UPNVJT',
            productId: 'menu_$pId',
            dbProductId: int.tryParse(pId),
            productName: a['product_name'] ?? 'Menu Kampus',
            storeId: 'store_$sId',
            dbStoreId: int.tryParse(sId),
            orderCode: a['order_code'] ?? '',
            stars: int.tryParse(a['stars'] ?? '5') ?? 5,
            reviewText: a['review_text'] ?? '',
            createdAt:
                DateTime.tryParse(a['created_at'] ?? '') ?? DateTime.now(),
            updatedAt: a['updated_at'] != null
                ? DateTime.tryParse(a['updated_at']!)
                : null,
          ),
        );
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  // Insert product to MySQL (Merchant only with store ownership check)
  Future<MenuItemModel?> addProduct({
    required int storeId,
    int? sellerId,
    required String name,
    required String categoryName,
    required int price,
    required String description,
    required String imageUrl,
    int stock = 20,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      // Validate ownership if sellerId is provided
      if (sellerId != null) {
        final verifyStore = await _conn!.execute(
          'SELECT store_id FROM stores WHERE store_id = :storeId AND seller_id = :sellerId',
          {'storeId': storeId, 'sellerId': sellerId},
        );
        if (verifyStore.rows.isEmpty) return null;
      }

      int catId = 1;
      if (categoryName.contains('Minuman')) {
        catId = 3;
      } else if (categoryName.contains('Snack') ||
          categoryName.contains('Cemilan')) {
        catId = 2;
      } else if (categoryName.contains('Dessert')) {
        catId = 4;
      }

      final slug =
          '${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-')}-${DateTime.now().millisecondsSinceEpoch}';

      final res = await _conn!.execute(
        'INSERT INTO products (store_id, category_id, product_name, slug, description, price, stock_quantity, availability, is_active) '
        'VALUES (:store_id, :cat_id, :name, :slug, :desc, :price, :stock, "tersedia", 1)',
        {
          'store_id': storeId,
          'cat_id': catId,
          'name': name.trim(),
          'slug': slug,
          'desc': description.trim(),
          'price': price,
          'stock': stock,
        },
      );

      final pId = res.lastInsertID.toInt();

      await _conn!.execute(
        'INSERT INTO product_media (product_id, media_type, media_url, is_primary, display_order) '
        'VALUES (:pId, "foto", :url, 1, 1)',
        {'pId': pId, 'url': imageUrl.trim()},
      );

      return MenuItemModel(
        id: 'menu_$pId',
        dbProductId: pId,
        merchantId: 'store_$storeId',
        merchantName: 'Toko Saya',
        merchantLocation: 'Kantin UPN',
        name: name,
        description: description,
        price: price,
        imageUrl: imageUrl,
        category: categoryName,
        isReadyStock: true,
        stockCount: stock,
      );
    } catch (_) {
      return null;
    }
  }

  // Update existing product in MySQL with strict store & seller ownership check
  Future<bool> updateProduct({
    required int productId,
    required int storeId,
    int? sellerId,
    required String name,
    required String categoryName,
    required int price,
    required String description,
    required String imageUrl,
    required int stock,
    required bool isReadyStock,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return false;
    }

    try {
      // Validate ownership: product must belong to storeId, and storeId must belong to sellerId if given
      if (sellerId != null) {
        final verify = await _conn!.execute(
          'SELECT p.product_id FROM products p '
          'JOIN stores s ON p.store_id = s.store_id '
          'WHERE p.product_id = :pId AND p.store_id = :storeId AND s.seller_id = :sellerId',
          {'pId': productId, 'storeId': storeId, 'sellerId': sellerId},
        );
        if (verify.rows.isEmpty) return false;
      } else {
        final verify = await _conn!.execute(
          'SELECT product_id FROM products WHERE product_id = :pId AND store_id = :storeId',
          {'pId': productId, 'storeId': storeId},
        );
        if (verify.rows.isEmpty) return false;
      }

      int catId = 1;
      if (categoryName.contains('Minuman')) {
        catId = 3;
      } else if (categoryName.contains('Snack') ||
          categoryName.contains('Cemilan')) {
        catId = 2;
      } else if (categoryName.contains('Dessert')) {
        catId = 4;
      }

      await _conn!.execute(
        'UPDATE products SET '
        'category_id = :catId, '
        'product_name = :name, '
        'description = :desc, '
        'price = :price, '
        'stock_quantity = :stock, '
        'availability = :avail '
        'WHERE product_id = :pId AND store_id = :storeId',
        {
          'pId': productId,
          'storeId': storeId,
          'catId': catId,
          'name': name.trim(),
          'desc': description.trim(),
          'price': price,
          'stock': stock,
          'avail': isReadyStock && stock > 0 ? 'tersedia' : 'tidak_tersedia',
        },
      );

      if (imageUrl.trim().isNotEmpty) {
        await _conn!.execute(
          'UPDATE product_media SET media_url = :url WHERE product_id = :pId AND is_primary = 1',
          {'pId': productId, 'url': imageUrl.trim()},
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // Update product stock count with store & seller ownership check
  Future<bool> updateProductStock(
    int productId, {
    required int stockCount,
    required int storeId,
    int? sellerId,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return false;
    }

    try {
      if (sellerId != null) {
        final verify = await _conn!.execute(
          'SELECT p.product_id FROM products p '
          'JOIN stores s ON p.store_id = s.store_id '
          'WHERE p.product_id = :pId AND p.store_id = :storeId AND s.seller_id = :sellerId',
          {'pId': productId, 'storeId': storeId, 'sellerId': sellerId},
        );
        if (verify.rows.isEmpty) return false;
      }

      await _conn!.execute(
        'UPDATE products SET stock_quantity = :stock, availability = :avail WHERE product_id = :pId AND store_id = :storeId',
        {
          'stock': stockCount,
          'avail': stockCount > 0 ? 'tersedia' : 'tidak_tersedia',
          'pId': productId,
          'storeId': storeId,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // Toggle stock availability with optional store/seller ownership check
  Future<bool> toggleProductStock(
    int productId,
    bool isReady, {
    int? storeId,
    int? sellerId,
    int? stockCount,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      if (storeId != null && sellerId != null) {
        final verify = await _conn!.execute(
          'SELECT p.product_id FROM products p '
          'JOIN stores s ON p.store_id = s.store_id '
          'WHERE p.product_id = :pId AND p.store_id = :storeId AND s.seller_id = :sellerId',
          {'pId': productId, 'storeId': storeId, 'sellerId': sellerId},
        );
        if (verify.rows.isEmpty) return false;
      }

      final newStock = stockCount ?? (isReady ? 15 : 0);
      await _conn!.execute(
        'UPDATE products SET availability = :avail, stock_quantity = :stock WHERE product_id = :pId',
        {
          'avail': isReady ? 'tersedia' : 'tidak_tersedia',
          'stock': newStock,
          'pId': productId,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // Delete product with store/seller ownership check
  Future<bool> deleteProduct(
    int productId, {
    int? storeId,
    int? sellerId,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      if (storeId != null && sellerId != null) {
        final verify = await _conn!.execute(
          'SELECT p.product_id FROM products p '
          'JOIN stores s ON p.store_id = s.store_id '
          'WHERE p.product_id = :pId AND p.store_id = :storeId AND s.seller_id = :sellerId',
          {'pId': productId, 'storeId': storeId, 'sellerId': sellerId},
        );
        if (verify.rows.isEmpty) return false;
      }

      await _conn!.execute(
        'UPDATE products SET is_active = 0 WHERE product_id = :pId',
        {'pId': productId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // Create Order in MySQL
  Future<OrderModel?> createOrder({
    required int buyerId,
    required int storeId,
    required OrderModel order,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return null;
    }

    try {
      final fulfillment = order.deliveryMethod == DeliveryMethod.pickup
          ? 'ambil_sendiri'
          : 'diantar';
      final res = await _conn!.execute(
        'INSERT INTO orders (order_code, buyer_id, store_id, fulfillment_method, fulfillment_address, buyer_note, subtotal, delivery_fee, total_amount, order_status) '
        'VALUES (:code, :buyerId, :storeId, :method, :addr, :note, :sub, :del, :tot, "menunggu_konfirmasi")',
        {
          'code': order.id,
          'buyerId': buyerId,
          'storeId': storeId,
          'method': fulfillment,
          'addr': order.destinationLocation,
          'note': order.notes ?? '',
          'sub': order.subtotal,
          'del': order.campusServiceFee,
          'tot': order.totalAmount,
        },
      );

      final orderId = res.lastInsertID.toInt();

      // Insert order items
      for (final it in order.items) {
        final prodId =
            it.item.dbProductId ??
            int.tryParse(it.item.id.replaceAll(RegExp(r'[^0-9]'), '')) ??
            1;
        await _conn!.execute(
          'INSERT INTO order_items (order_id, product_id, product_name, unit_price, quantity, line_total) '
          'VALUES (:orderId, :pId, :name, :price, :qty, :tot)',
          {
            'orderId': orderId,
            'pId': prodId,
            'name': it.item.name,
            'price': it.item.price,
            'qty': it.quantity,
            'tot': it.subtotal,
          },
        );
      }

      // Insert payment record
      final payMethod = order.paymentMethod == PaymentMethod.qris
          ? 'qris'
          : 'tunai';
      await _conn!.execute(
        'INSERT INTO payments (order_id, payment_method, payment_amount, payment_status) '
        'VALUES (:orderId, :method, :amount, "menunggu_pembayaran")',
        {'orderId': orderId, 'method': payMethod, 'amount': order.totalAmount},
      );

      return order;
    } catch (_) {
      return null;
    }
  }

  // Update order status in MySQL
  Future<bool> updateOrderStatus(String orderCode, OrderStatus status) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      String statusStr = 'menunggu_konfirmasi';
      switch (status) {
        case OrderStatus.waitingConfirmation:
          statusStr = 'menunggu_konfirmasi';
          break;
        case OrderStatus.processing:
          statusStr = 'diproses';
          break;
        case OrderStatus.readyForPickupOrDelivery:
          statusStr = 'siap_diambil';
          break;
        case OrderStatus.completed:
          statusStr = 'selesai';
          break;
        case OrderStatus.cancelled:
          statusStr = 'dibatalkan';
          break;
      }

      await _conn!.execute(
        'UPDATE orders SET order_status = :st WHERE order_code = :code',
        {'st': statusStr, 'code': orderCode},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // Update store open/close status
  Future<bool> updateStoreStatus(int storeId, bool isOpen) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _conn!.execute(
        'UPDATE stores SET store_status = :st WHERE store_id = :id',
        {'st': isOpen ? 'buka' : 'tutup', 'id': storeId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // ==========================================
  // 1 & 2. SELLER TOTAL OMSET & TARIK SALDO
  // ==========================================

  // ==========================================
  // 1 & 2. SELLER TOTAL OMSET & TARIK SALDO
  // ==========================================

  Future<Map<String, int>> fetchSellerFinancialSummary(int storeId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) {
        return {
          'totalOmset': 0,
          'availableBalance': 0,
          'pendingWithdrawal': 0,
          'completedWithdrawal': 0,
        };
      }
    }

    try {
      // 1. Total Omset: akumulasi transaksi penjual dengan status valid/selesai saja
      // Menggunakan subtotal dari order selesai
      int totalOmset = 0;
      try {
        final omsetRes = await _conn!.execute(
          'SELECT COALESCE(SUM(subtotal), 0) AS total_omset FROM orders WHERE store_id = :storeId AND order_status = "selesai"',
          {'storeId': storeId},
        );
        for (final r in omsetRes.rows) {
          totalOmset =
              double.tryParse(r.assoc()['total_omset'] ?? '0')?.toInt() ?? 0;
        }
      } catch (_) {
        final omsetRes = await _conn!.execute(
          'SELECT COALESCE(SUM(total_amount), 0) AS total_omset FROM orders WHERE store_id = :storeId AND order_status = "selesai"',
          {'storeId': storeId},
        );
        for (final r in omsetRes.rows) {
          totalOmset =
              double.tryParse(r.assoc()['total_omset'] ?? '0')?.toInt() ?? 0;
        }
      }

      // 2. Pending / In Process Withdrawals: berstatus 'menunggu_verifikasi', 'diproses', atau 'menunggu_proses'
      final pendingRes = await _conn!.execute(
        'SELECT COALESCE(SUM(amount), 0) AS pending_total FROM store_withdrawals WHERE store_id = :storeId AND withdrawal_status IN ("menunggu_verifikasi", "diproses", "menunggu_proses")',
        {'storeId': storeId},
      );
      int pendingTotal = 0;
      for (final r in pendingRes.rows) {
        final val = r.colAt(0) ?? r.assoc()['pending_total'] ?? '0';
        pendingTotal = double.tryParse(val.toString())?.toInt() ?? 0;
      }

      // 3. Completed Withdrawals: berstatus 'selesai' atau 'disetujui'
      final completedRes = await _conn!.execute(
        'SELECT COALESCE(SUM(amount), 0) AS completed_total FROM store_withdrawals WHERE store_id = :storeId AND withdrawal_status IN ("selesai", "disetujui")',
        {'storeId': storeId},
      );
      int completedTotal = 0;
      for (final r in completedRes.rows) {
        final val = r.colAt(0) ?? r.assoc()['completed_total'] ?? '0';
        completedTotal = double.tryParse(val.toString())?.toInt() ?? 0;
      }

      // Saldo tersedia = Total Omset - (Pending + Completed)
      final availableBalance = (totalOmset - (pendingTotal + completedTotal))
          .clamp(0, 999999999);

      return {
        'totalOmset': totalOmset,
        'availableBalance': availableBalance,
        'pendingWithdrawal': pendingTotal,
        'completedWithdrawal': completedTotal,
      };
    } catch (_) {
      return {
        'totalOmset': 0,
        'availableBalance': 0,
        'pendingWithdrawal': 0,
        'completedWithdrawal': 0,
      };
    }
  }

  Future<List<WithdrawalModel>> fetchWithdrawals(int storeId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }

    try {
      final res = await _conn!.execute(
        'SELECT * FROM store_withdrawals WHERE store_id = :storeId ORDER BY withdrawal_id DESC',
        {'storeId': storeId},
      );

      final List<WithdrawalModel> list = [];
      for (final r in res.rows) {
        final a = r.assoc();
        final wId = int.tryParse(a['withdrawal_id'] ?? '0') ?? 0;
        final sId = int.tryParse(a['store_id'] ?? '0') ?? 0;
        final sellerId = int.tryParse(a['seller_id'] ?? '0') ?? 0;
        final amount = double.tryParse(a['amount'] ?? '0')?.toInt() ?? 0;
        final gross =
            double.tryParse(a['gross_amount'] ?? '')?.toInt() ?? amount;
        final tax = double.tryParse(a['tax_fee'] ?? '0')?.toInt() ?? 0;
        final admin = double.tryParse(a['admin_fee'] ?? '0')?.toInt() ?? 0;
        final net =
            double.tryParse(a['net_amount'] ?? '')?.toInt() ??
            (gross - tax - admin);
        final stStr = a['withdrawal_status'] ?? 'menunggu_verifikasi';

        WithdrawalStatus st;
        if (stStr == 'diproses') {
          st = WithdrawalStatus.processing;
        } else if (stStr == 'ditolak') {
          st = WithdrawalStatus.rejected;
        } else if (stStr == 'selesai' || stStr == 'disetujui') {
          st = WithdrawalStatus.completed;
        } else {
          st = WithdrawalStatus.waitingVerification;
        }

        DateTime reqDate = DateTime.now();
        if (a['requested_at'] != null) {
          reqDate = DateTime.tryParse(a['requested_at']!) ?? DateTime.now();
        }
        DateTime? procDate;
        if (a['processed_at'] != null) {
          procDate = DateTime.tryParse(a['processed_at']!);
        }

        list.add(
          WithdrawalModel(
            id: wId,
            storeId: sId,
            sellerId: sellerId,
            grossAmount: gross,
            taxFee: tax,
            adminFee: admin,
            netAmount: net,
            paymentMethod: a['payment_method'] ?? 'Bank BCA',
            accountName: a['account_name'] ?? '',
            accountNumber: a['account_number'] ?? '',
            notes: a['notes'],
            status: st,
            taxStatus: a['tax_status'] ?? 'Belum dikonfigurasi (Bebas Pajak)',
            adminStatus:
                a['admin_status'] ?? 'Belum dikonfigurasi (Bebas Biaya)',
            auditTrail: a['audit_trail'] != null ? [a['audit_trail']!] : [],
            rejectionReason: a['rejection_reason'],
            requestedAt: reqDate,
            processedAt: procDate,
          ),
        );
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<String?> requestWithdrawal({
    required int storeId,
    required int sellerId,
    required int grossAmount,
    required int taxFee,
    required int adminFee,
    required int netAmount,
    required String paymentMethod,
    required String accountName,
    required String accountNumber,
    String taxStatus = 'Belum dikonfigurasi (Bebas Pajak)',
    String adminStatus = 'Belum dikonfigurasi (Bebas Biaya)',
    String? notes,
  }) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) {
        return 'Koneksi database belum terhubung. Silakan coba beberapa saat lagi.';
      }
    }

    if (grossAmount < 10000) {
      return 'Nominal penarikan minimal Rp10.000.';
    }

    try {
      final summary = await fetchSellerFinancialSummary(storeId);
      final available = summary['availableBalance'] ?? 0;
      if (grossAmount > available) {
        return 'Saldo tersedia tidak mencukupi (Saldo: Rp$available, Diajukan: Rp$grossAmount).';
      }

      final initialAudit =
          '[${DateTime.now().toIso8601String()}] Pengajuan dibuat oleh penjual (Rp$grossAmount -> Bersih Rp$netAmount). Status: Menunggu Verifikasi';

      try {
        await _conn!.execute(
          'INSERT INTO store_withdrawals (store_id, seller_id, amount, gross_amount, tax_fee, admin_fee, net_amount, payment_method, account_name, account_number, notes, withdrawal_status, tax_status, admin_status, audit_trail, requested_at) '
          'VALUES (:storeId, :sellerId, :amount, :gross, :tax, :admin, :net, :method, :name, :accNo, :notes, "menunggu_verifikasi", :taxSt, :adminSt, :audit, CURRENT_TIMESTAMP)',
          {
            'storeId': storeId,
            'sellerId': sellerId,
            'amount': grossAmount,
            'gross': grossAmount,
            'tax': taxFee,
            'admin': adminFee,
            'net': netAmount,
            'method': paymentMethod,
            'name': accountName.trim(),
            'accNo': accountNumber.trim(),
            'notes': notes?.trim() ?? '',
            'taxSt': taxStatus,
            'adminSt': adminStatus,
            'audit': initialAudit,
          },
        );
        return null;
      } catch (insertErr) {
        debugPrint(
          '[DatabaseService] Extended insert failed, running schema migration: $insertErr',
        );
        await _migrateTables();
        try {
          await _conn!.execute(
            'INSERT INTO store_withdrawals (store_id, seller_id, amount, gross_amount, tax_fee, admin_fee, net_amount, payment_method, account_name, account_number, notes, withdrawal_status, tax_status, admin_status, audit_trail, requested_at) '
            'VALUES (:storeId, :sellerId, :amount, :gross, :tax, :admin, :net, :method, :name, :accNo, :notes, "menunggu_verifikasi", :taxSt, :adminSt, :audit, CURRENT_TIMESTAMP)',
            {
              'storeId': storeId,
              'sellerId': sellerId,
              'amount': grossAmount,
              'gross': grossAmount,
              'tax': taxFee,
              'admin': adminFee,
              'net': netAmount,
              'method': paymentMethod,
              'name': accountName.trim(),
              'accNo': accountNumber.trim(),
              'notes': notes?.trim() ?? '',
              'taxSt': taxStatus,
              'adminSt': adminStatus,
              'audit': initialAudit,
            },
          );
          return null;
        } catch (retryErr) {
          debugPrint(
            '[DatabaseService] Fallback to legacy base columns: $retryErr',
          );
          await _conn!.execute(
            'INSERT INTO store_withdrawals (store_id, seller_id, amount, payment_method, account_name, account_number, notes, withdrawal_status, requested_at) '
            'VALUES (:storeId, :sellerId, :amount, :method, :name, :accNo, :notes, "menunggu_verifikasi", CURRENT_TIMESTAMP)',
            {
              'storeId': storeId,
              'sellerId': sellerId,
              'amount': grossAmount,
              'method': paymentMethod,
              'name': accountName.trim(),
              'accNo': accountNumber.trim(),
              'notes': notes?.trim() ?? '',
            },
          );
          return null;
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService Exception] $e');
      return 'Gagal mengajukan penarikan: Terjadi kendala teknis pada sistem database. Silakan coba kembali.';
    }
  }

  Future<bool> simulateReviewWithdrawal({
    required int withdrawalId,
    required WithdrawalStatus targetStatus,
    String? rejectionReason,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      String statusStr;
      switch (targetStatus) {
        case WithdrawalStatus.processing:
        case WithdrawalStatus.approved:
          statusStr = 'diproses';
          break;
        case WithdrawalStatus.completed:
          statusStr = 'selesai';
          break;
        case WithdrawalStatus.rejected:
          statusStr = 'ditolak';
          break;
        case WithdrawalStatus.waitingVerification:
        case WithdrawalStatus.pending:
          statusStr = 'menunggu_verifikasi';
          break;
      }

      final reasonText = rejectionReason != null ? ': $rejectionReason' : '';
      final auditEntry =
          '\n[${DateTime.now().toIso8601String()}] Status diubah menjadi ${targetStatus.label}$reasonText';

      await _conn!.execute(
        'UPDATE store_withdrawals SET withdrawal_status = :st, rejection_reason = :reason, audit_trail = CONCAT(COALESCE(audit_trail, ""), :audit), processed_at = CURRENT_TIMESTAMP WHERE withdrawal_id = :id',
        {
          'st': statusStr,
          'reason': targetStatus == WithdrawalStatus.rejected
              ? (rejectionReason ??
                    'Informasi rekening atau nama pemilik tidak valid.')
              : null,
          'audit': auditEntry,
          'id': withdrawalId,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // ==========================================
  // 3. PESANAN SAYA (BUYER & SELLER)
  // ==========================================

  OrderStatus _mapDbStatusToOrderStatus(String? dbStatus) {
    switch (dbStatus?.toLowerCase().trim()) {
      case 'menunggu_konfirmasi':
        return OrderStatus.waitingConfirmation;
      case 'diterima':
      case 'diproses':
      case 'siap_diambil':
      case 'siap_diantar':
      case 'dalam_pengantaran':
        return OrderStatus.readyForPickupOrDelivery;
      case 'selesai':
        return OrderStatus.completed;
      case 'dibatalkan':
      case 'ditolak':
        return OrderStatus.cancelled;
      default:
        return OrderStatus.waitingConfirmation;
    }
  }

  Future<List<OrderModel>> _buildOrderModelList(IResultSet res) async {
    final List<OrderModel> list = [];
    for (final r in res.rows) {
      final a = r.assoc();
      final oId = int.tryParse(a['order_id'] ?? '0') ?? 0;
      final buyerId = int.tryParse(a['buyer_id'] ?? '0');
      final storeId = int.tryParse(a['store_id'] ?? '0');
      final orderCode = a['order_code'] ?? 'LW-$oId';
      final subtotal = double.tryParse(a['subtotal'] ?? '0')?.toInt() ?? 0;
      final deliveryFee =
          double.tryParse(a['delivery_fee'] ?? '0')?.toInt() ?? 0;
      final totalAmount =
          double.tryParse(a['total_amount'] ?? '0')?.toInt() ??
          (subtotal + deliveryFee + 1000);
      final fulfillment = a['fulfillment_method'] == 'ambil_sendiri'
          ? DeliveryMethod.pickup
          : DeliveryMethod.delivery;
      final payMethod = (a['payment_method'] ?? 'qris') == 'qris'
          ? PaymentMethod.qris
          : PaymentMethod.cash;
      final payStatus = a['payment_status'] == 'berhasil'
          ? 'Lunas'
          : 'Menunggu Pembayaran';
      final orderStatus = _mapDbStatusToOrderStatus(a['order_status']);

      final itemRes = await _conn!.execute(
        'SELECT oi.*, p.description, p.category_id, c.category_name, '
        '(SELECT media_url FROM product_media WHERE product_id = oi.product_id AND media_type = "foto" ORDER BY is_primary DESC LIMIT 1) AS image_url '
        'FROM order_items oi '
        'LEFT JOIN products p ON oi.product_id = p.product_id '
        'LEFT JOIN categories c ON p.category_id = c.category_id '
        'WHERE oi.order_id = :orderId',
        {'orderId': oId},
      );

      final List<CartItemModel> items = [];
      for (final ir in itemRes.rows) {
        final ia = ir.assoc();
        final unitPrice =
            double.tryParse(ia['unit_price'] ?? '0')?.toInt() ?? 0;
        final qty = int.tryParse(ia['quantity'] ?? '1') ?? 1;
        final pId = int.tryParse(ia['product_id'] ?? '0') ?? 0;

        items.add(
          CartItemModel(
            item: MenuItemModel(
              id: 'menu_$pId',
              dbProductId: pId,
              merchantId: 'store_$storeId',
              merchantName: a['store_name'] ?? 'Stan Kuliner UPN',
              merchantLocation: a['store_location'] ?? 'Kantin UPN',
              name: ia['product_name'] ?? 'Menu Makanan',
              description: ia['description'] ?? '',
              price: unitPrice,
              imageUrl:
                  ia['image_url'] ??
                  'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?auto=format&fit=crop&w=400&q=80',
              category: ia['category_name'] ?? 'Makanan',
            ),
            quantity: qty,
            selectedSpiceLevel: 'Normal',
          ),
        );
      }

      list.add(
        OrderModel(
          id: orderCode,
          dbOrderId: oId,
          buyerId: buyerId,
          storeId: storeId,
          buyerName: a['buyer_name'] ?? 'Mahasiswa UPN',
          buyerNpm: a['buyer_npm'] ?? '',
          buyerPhone: a['buyer_phone'] ?? '',
          merchantName: a['store_name'] ?? 'Stan Kuliner UPN',
          items: items,
          subtotal: subtotal,
          campusServiceFee: 1000,
          deliveryFee: deliveryFee,
          totalAmount: totalAmount,
          deliveryMethod: fulfillment,
          destinationLocation: a['fulfillment_address'] ?? 'Kantin UPN',
          paymentMethod: payMethod,
          paymentStatus: payStatus,
          status: orderStatus,
          createdAt: DateTime.tryParse(a['ordered_at'] ?? '') ?? DateTime.now(),
          notes: a['buyer_note'],
          cancellationReason: a['cancellation_reason'],
          isStockDeducted:
              (int.tryParse(a['is_stock_deducted'] ?? '0') ?? 0) == 1,
        ),
      );
    }
    return list;
  }

  Future<List<OrderModel>> fetchOrdersForBuyer(int buyerId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }
    try {
      final res = await _conn!.execute(
        'SELECT o.*, s.store_name, s.store_location, p.payment_method, p.payment_status, '
        'u.full_name AS buyer_name, u.npm AS buyer_npm, u.phone AS buyer_phone '
        'FROM orders o '
        'JOIN stores s ON o.store_id = s.store_id '
        'JOIN users u ON o.buyer_id = u.user_id '
        'LEFT JOIN payments p ON o.order_id = p.order_id '
        'WHERE o.buyer_id = :buyerId '
        'ORDER BY o.order_id DESC',
        {'buyerId': buyerId},
      );
      return await _buildOrderModelList(res);
    } catch (_) {
      return [];
    }
  }

  Future<List<OrderModel>> fetchOrdersForSeller(int storeId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }
    try {
      final res = await _conn!.execute(
        'SELECT o.*, s.store_name, s.store_location, p.payment_method, p.payment_status, '
        'u.full_name AS buyer_name, u.npm AS buyer_npm, u.phone AS buyer_phone '
        'FROM orders o '
        'JOIN stores s ON o.store_id = s.store_id '
        'JOIN users u ON o.buyer_id = u.user_id '
        'LEFT JOIN payments p ON o.order_id = p.order_id '
        'WHERE o.store_id = :storeId '
        'ORDER BY o.order_id DESC',
        {'storeId': storeId},
      );
      return await _buildOrderModelList(res);
    } catch (_) {
      return [];
    }
  }

  Future<bool> cancelOrder({
    required String orderCode,
    required String reason,
    required int buyerId,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _conn!.execute(
        'UPDATE orders SET order_status = "dibatalkan", cancellation_reason = :reason '
        'WHERE order_code = :code AND buyer_id = :buyerId AND order_status = "menunggu_konfirmasi"',
        {'code': orderCode, 'reason': reason, 'buyerId': buyerId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> confirmOrderReceived({
    required String orderCode,
    required int buyerId,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _conn!.execute(
        'UPDATE orders SET order_status = "selesai" '
        'WHERE order_code = :code AND buyer_id = :buyerId AND order_status IN ("siap_diambil", "dalam_pengantaran", "diproses")',
        {'code': orderCode, 'buyerId': buyerId},
      );
      await _conn!.execute(
        'UPDATE payments p JOIN orders o ON p.order_id = o.order_id '
        'SET p.payment_status = "berhasil" WHERE o.order_code = :code',
        {'code': orderCode},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sellerUpdateOrderStatus({
    required String orderCode,
    required OrderStatus status,
    required int storeId,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      if (status == OrderStatus.readyForPickupOrDelivery) {
        // Confirmation: Validate stock and deduct once
        final orderRes = await _conn!.execute(
          'SELECT order_id, order_status, COALESCE(is_stock_deducted, 0) AS is_deducted FROM orders WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        if (orderRes.rows.isEmpty) return false;
        final oRow = orderRes.rows.first.assoc();
        final oId = int.tryParse(oRow['order_id'] ?? '0') ?? 0;
        final isDeducted = (int.tryParse(oRow['is_deducted'] ?? '0') ?? 0) == 1;

        if (!isDeducted) {
          // 1. Validate stock availability before deducting
          final itemsRes = await _conn!.execute(
            'SELECT oi.product_id, oi.quantity, p.stock_quantity FROM order_items oi JOIN products p ON oi.product_id = p.product_id WHERE oi.order_id = :oId',
            {'oId': oId},
          );
          for (final r in itemsRes.rows) {
            final assoc = r.assoc();
            final curStock = int.tryParse(assoc['stock_quantity'] ?? '0') ?? 0;
            final reqQty = int.tryParse(assoc['quantity'] ?? '0') ?? 0;
            if (curStock < reqQty) {
              return false; // Insufficient stock to confirm
            }
          }
          // 2. Deduct stock atomically
          await _conn!.execute(
            'UPDATE products p JOIN order_items oi ON p.product_id = oi.product_id '
            'SET p.stock_quantity = GREATEST(0, p.stock_quantity - oi.quantity), '
            'p.availability = IF(p.stock_quantity - oi.quantity > 0, "tersedia", "habis") '
            'WHERE oi.order_id = :oId',
            {'oId': oId},
          );
        }

        await _conn!.execute(
          'UPDATE orders SET order_status = "siap_diambil", is_stock_deducted = 1 WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        return true;
      } else if (status == OrderStatus.cancelled) {
        // Rejection / Cancellation: Restore stock if previously deducted
        final orderRes = await _conn!.execute(
          'SELECT order_id, order_status, COALESCE(is_stock_deducted, 0) AS is_deducted FROM orders WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        if (orderRes.rows.isNotEmpty) {
          final oRow = orderRes.rows.first.assoc();
          final oId = int.tryParse(oRow['order_id'] ?? '0') ?? 0;
          final isDeducted =
              (int.tryParse(oRow['is_deducted'] ?? '0') ?? 0) == 1;
          if (isDeducted) {
            await _conn!.execute(
              'UPDATE products p JOIN order_items oi ON p.product_id = oi.product_id '
              'SET p.stock_quantity = p.stock_quantity + oi.quantity, '
              'p.availability = "tersedia" '
              'WHERE oi.order_id = :oId',
              {'oId': oId},
            );
          }
        }

        await _conn!.execute(
          'UPDATE orders SET order_status = "ditolak", is_stock_deducted = 0 WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        return true;
      } else if (status == OrderStatus.completed) {
        // Completion: Do NOT deduct stock again, mark payment lunas
        await _conn!.execute(
          'UPDATE orders SET order_status = "selesai" WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        await _conn!.execute(
          'UPDATE payments p JOIN orders o ON p.order_id = o.order_id '
          'SET p.payment_status = "berhasil" WHERE o.order_code = :code',
          {'code': orderCode},
        );
        return true;
      } else {
        await _conn!.execute(
          'UPDATE orders SET order_status = "menunggu_konfirmasi" WHERE order_code = :code AND store_id = :storeId',
          {'code': orderCode, 'storeId': storeId},
        );
        return true;
      }
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateSellerStoreProfile({
    int? storeId,
    required int userId,
    required String storeName,
    required String storeLocation,
    required String storeDescription,
    required String storeFaculty,
    String? storePhoto,
    String? bannerPhoto,
    String? storeLogoUrl,
    String? storeBannerUrl,
    required String sellerName,
    required String phoneNumber,
    String? avatarUrl,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _migrateTables();
      final photo = (storeLogoUrl != null && storeLogoUrl.trim().isNotEmpty)
          ? storeLogoUrl.trim()
          : ((storePhoto != null && storePhoto.trim().isNotEmpty)
                ? storePhoto.trim()
                : null);
      final banner =
          (storeBannerUrl != null && storeBannerUrl.trim().isNotEmpty)
          ? storeBannerUrl.trim()
          : ((bannerPhoto != null && bannerPhoto.trim().isNotEmpty)
                ? bannerPhoto.trim()
                : null);

      if (storeId != null) {
        await _conn!.execute(
          'UPDATE stores SET store_name = :name, store_location = :loc, description = :desc, '
          'faculty = :fac, store_photo = COALESCE(:photo, store_photo), banner_photo = COALESCE(:banner, banner_photo) WHERE store_id = :storeId',
          {
            'name': storeName.trim(),
            'loc': storeLocation.trim(),
            'desc': storeDescription.trim(),
            'fac': storeFaculty.trim(),
            'photo': photo,
            'banner': banner,
            'storeId': storeId,
          },
        );
      } else {
        await _conn!.execute(
          'UPDATE stores SET store_name = :name, store_location = :loc, description = :desc, '
          'faculty = :fac, store_photo = COALESCE(:photo, store_photo), banner_photo = COALESCE(:banner, banner_photo) WHERE seller_id = :userId',
          {
            'name': storeName.trim(),
            'loc': storeLocation.trim(),
            'desc': storeDescription.trim(),
            'fac': storeFaculty.trim(),
            'photo': photo,
            'banner': banner,
            'userId': userId,
          },
        );
      }

      await _conn!.execute(
        'UPDATE users SET full_name = :name, phone = :phone, profile_photo = COALESCE(:photo, profile_photo) WHERE user_id = :userId',
        {
          'name': sellerName.trim(),
          'phone': phoneNumber.trim(),
          'photo': (avatarUrl != null && avatarUrl.trim().isNotEmpty)
              ? avatarUrl.trim()
              : null,
          'userId': userId,
        },
      );

      return true;
    } catch (_) {
      return false;
    }
  }

  // ==========================================
  // 4. DIRECT MESSAGE (DM) RESMI LUWE!
  // ==========================================

  List<ConversationModel> _mockConversations = [];
  List<ChatMessageModel> _mockMessages = [];

  void _initMockConversationsAndMessages() {
    _mockConversations = [
      ConversationModel(
        id: 1,
        buyerId: 1,
        sellerId: 2,
        storeId: 'store_1',
        storeName: 'Danus SIFO Mandiri',
        buyerName: 'Hafidz Ahmad',
        otherPartyName: 'Danus SIFO Mandiri',
        otherPartySubtitle: 'Fakultas Ilmu Komputer (FIK) • Stan Mandiri',
        otherPartyAvatar:
            'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80',
        lastMessage:
            'Halo kak! Mau tanya apakah ayam geprek sambal bawang masih ready?',
        lastMessageAt: DateTime.now().subtract(const Duration(minutes: 10)),
        orderId: 'ORD-20261017-001',
        unreadCount: 0,
      ),
    ];

    _mockMessages = [
      ChatMessageModel(
        id: 'msg_init_1',
        dbMessageId: 1,
        conversationId: 1,
        senderId: 'user_1',
        senderName: 'Hafidz Ahmad',
        message:
            'Halo kak! Mau tanya apakah ayam geprek sambal bawang masih ready?',
        timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
        isMe: false,
        orderId: 'ORD-20261017-001',
        isRead: true,
      ),
      ChatMessageModel(
        id: 'msg_init_2',
        dbMessageId: 2,
        conversationId: 1,
        senderId: 'user_2',
        senderName: 'Danus SIFO Mandiri',
        message:
            'Halo Hafidz! Masih ready fresh kak, silakan diorder langsung yaa!',
        timestamp: DateTime.now().subtract(const Duration(minutes: 8)),
        isMe: false,
        orderId: 'ORD-20261017-001',
        isRead: true,
      ),
    ];
  }

  Future<List<ConversationModel>> fetchUserConversations(int userId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) {
        return _mockConversations
            .where((c) => c.buyerId == userId || c.sellerId == userId)
            .toList();
      }
    }
    try {
      final res = await _conn!.execute(
        'SELECT c.*, '
        'b.full_name AS buyer_name, b.profile_photo AS buyer_photo, '
        's.full_name AS seller_name, s.profile_photo AS seller_photo, '
        'st.store_id AS st_store_id, st.store_name, st.store_location, '
        '(SELECT message_text FROM messages WHERE conversation_id = c.conversation_id ORDER BY message_id DESC LIMIT 1) AS last_msg, '
        '(SELECT sent_at FROM messages WHERE conversation_id = c.conversation_id ORDER BY message_id DESC LIMIT 1) AS last_msg_time, '
        '(SELECT COUNT(*) FROM messages WHERE conversation_id = c.conversation_id AND sender_id != :userId AND is_read = 0) AS unread_cnt '
        'FROM conversations c '
        'JOIN users b ON c.buyer_id = b.user_id '
        'JOIN users s ON c.seller_id = s.user_id '
        'LEFT JOIN stores st ON s.user_id = st.seller_id '
        'WHERE c.buyer_id = :userId OR c.seller_id = :userId '
        'ORDER BY COALESCE(c.last_message_at, c.created_at) DESC',
        {'userId': userId},
      );

      final List<ConversationModel> list = [];
      for (final r in res.rows) {
        final a = r.assoc();
        final cId = int.tryParse(a['conversation_id'] ?? '0') ?? 0;
        final buyerId = int.tryParse(a['buyer_id'] ?? '0') ?? 0;
        final sellerId = int.tryParse(a['seller_id'] ?? '0') ?? 0;
        final isMeBuyer = userId == buyerId;

        final rawStoreId = a['store_id']?.toString().trim() ?? '';
        final stStoreId = a['st_store_id']?.toString().trim() ?? '';
        final storeId = rawStoreId.isNotEmpty
            ? rawStoreId
            : (stStoreId.isNotEmpty
                  ? (stStoreId.startsWith('store_')
                        ? stStoreId
                        : 'store_$stStoreId')
                  : 'store_1');
        final storeName = a['store_name']?.isNotEmpty == true
            ? a['store_name']!
            : (a['c_store_name'] ?? 'Toko Danusan LuWe');
        final buyerName = a['buyer_name'] ?? 'Mahasiswa UPN';

        final otherName = isMeBuyer ? storeName : buyerName;
        final otherSub = isMeBuyer
            ? (a['store_location']?.isNotEmpty == true
                  ? a['store_location']!
                  : 'Stan Usaha Mandiri UPNVJT')
            : 'Pembeli Mahasiswa UPN';
        final otherAvatar = isMeBuyer
            ? (a['seller_photo'] ??
                  'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80')
            : (a['buyer_photo'] ??
                  'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=400&q=80');

        final unread = int.tryParse(a['unread_cnt'] ?? '0') ?? 0;

        list.add(
          ConversationModel(
            id: cId,
            buyerId: buyerId,
            sellerId: sellerId,
            storeId: storeId,
            storeName: storeName,
            buyerName: buyerName,
            otherPartyName: otherName,
            otherPartySubtitle: otherSub,
            otherPartyAvatar: otherAvatar,
            lastMessage: a['last_msg'] ?? 'Percakapan baru dimulai',
            lastMessageAt:
                DateTime.tryParse(a['last_msg_time'] ?? '') ?? DateTime.now(),
            orderId: a['order_id'],
            unreadCount: unread,
          ),
        );
      }
      return list;
    } catch (_) {
      return _mockConversations
          .where((c) => c.buyerId == userId || c.sellerId == userId)
          .toList();
    }
  }

  Future<List<ConversationModel>> fetchBuyerConversations(int buyerId) async {
    if (_conn != null && _conn!.connected) {
      final list = await fetchUserConversations(buyerId);
      return list.where((c) => c.buyerId == buyerId).toList();
    }
    return _mockConversations.where((c) => c.buyerId == buyerId).map((c) {
      final unread = _mockMessages
          .where(
            (m) =>
                m.conversationId == c.id &&
                m.senderId != 'user_$buyerId' &&
                !m.isRead,
          )
          .length;
      return c.copyWith(
        otherPartyName: c.storeName.isNotEmpty ? c.storeName : c.otherPartyName,
        unreadCount: unread,
      );
    }).toList();
  }

  Future<List<ConversationModel>> fetchStoreConversations(
    String storeId,
    int sellerId,
  ) async {
    if (_conn != null && _conn!.connected) {
      final list = await fetchUserConversations(sellerId);
      return list
          .where(
            (c) =>
                (storeId.isNotEmpty ? c.storeId == storeId : true) &&
                c.sellerId == sellerId,
          )
          .toList();
    }
    return _mockConversations
        .where(
          (c) =>
              (storeId.isNotEmpty ? c.storeId == storeId : true) &&
              c.sellerId == sellerId,
        )
        .map((c) {
          final unread = _mockMessages
              .where(
                (m) =>
                    m.conversationId == c.id &&
                    m.senderId != 'user_$sellerId' &&
                    !m.isRead,
              )
              .length;
          return c.copyWith(
            otherPartyName: c.buyerName.isNotEmpty
                ? c.buyerName
                : 'Pembeli Mahasiswa',
            otherPartySubtitle: c.orderId != null && c.orderId!.isNotEmpty
                ? 'Pesanan #${c.orderId}'
                : 'Mahasiswa UPN "Veteran" Jatim',
            unreadCount: unread,
          );
        })
        .toList();
  }

  Future<ConversationModel> getOrCreateConversation({
    required int buyerId,
    required int sellerId,
    required String storeId,
    required String storeName,
    required String buyerName,
    String? orderId,
    String? buyerAvatar,
    String? storeLogo,
    String? storeLocation,
  }) async {
    // 1. MySQL path if connected
    if (_conn != null && _conn!.connected) {
      try {
        final existing = await _conn!.execute(
          'SELECT conversation_id, order_id, store_id FROM conversations '
          'WHERE buyer_id = :bId AND (store_id = :sId OR (store_id IS NULL AND seller_id = :sellerId)) '
          'LIMIT 1',
          {'bId': buyerId, 'sId': storeId, 'sellerId': sellerId},
        );
        if (existing.rows.isNotEmpty) {
          final row = existing.rows.first.assoc();
          final cId = int.parse(row['conversation_id']!);
          if (orderId != null &&
              orderId.isNotEmpty &&
              row['order_id'] != orderId) {
            await _conn!.execute(
              'UPDATE conversations SET order_id = :ord, last_message_at = CURRENT_TIMESTAMP WHERE conversation_id = :cId',
              {'ord': orderId, 'cId': cId},
            );
          }
          final convos = await fetchUserConversations(buyerId);
          final match = convos.where((c) => c.id == cId).firstOrNull;
          if (match != null) return match;
        } else {
          final insertRes = await _conn!.execute(
            'INSERT INTO conversations (buyer_id, seller_id, store_id, store_name, buyer_name, order_id, last_message, last_message_at) '
            'VALUES (:bId, :sellerId, :sId, :sName, :bName, :ord, :lastMsg, CURRENT_TIMESTAMP)',
            {
              'bId': buyerId,
              'sellerId': sellerId,
              'sId': storeId,
              'sName': storeName,
              'bName': buyerName,
              'ord': orderId ?? '',
              'lastMsg': orderId != null
                  ? 'Percakapan terkait pesanan #$orderId'
                  : 'Percakapan baru dimulai',
            },
          );
          final newId = insertRes.lastInsertID.toInt();
          final created = ConversationModel(
            id: newId,
            buyerId: buyerId,
            sellerId: sellerId,
            storeId: storeId,
            storeName: storeName,
            buyerName: buyerName,
            otherPartyName: storeName,
            otherPartySubtitle: storeLocation ?? 'Stan Usaha Mandiri Kampus',
            otherPartyAvatar:
                storeLogo ??
                'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80',
            lastMessage: orderId != null
                ? 'Percakapan terkait pesanan #$orderId'
                : 'Percakapan baru dimulai',
            lastMessageAt: DateTime.now(),
            orderId: orderId,
            unreadCount: 0,
          );
          _mockConversations.removeWhere((c) => c.id == newId);
          _mockConversations.insert(0, created);
          return created;
        }
      } catch (_) {}
    }

    // 2. Mock / In-memory fallback
    final existingIdx = _mockConversations.indexWhere(
      (c) =>
          c.buyerId == buyerId &&
          (storeId.isNotEmpty ? c.storeId == storeId : c.sellerId == sellerId),
    );
    if (existingIdx != -1) {
      final existing = _mockConversations[existingIdx];
      final targetStoreId = existing.storeId.isNotEmpty
          ? existing.storeId
          : storeId;
      if ((orderId != null &&
              orderId.isNotEmpty &&
              existing.orderId != orderId) ||
          (existing.storeId.isEmpty && storeId.isNotEmpty)) {
        final updated = existing.copyWith(
          storeId: targetStoreId,
          orderId: (orderId != null && orderId.isNotEmpty)
              ? orderId
              : existing.orderId,
          lastMessageAt: DateTime.now(),
        );
        _mockConversations[existingIdx] = updated;
        return updated;
      }
      return existing;
    }

    final newId = _mockConversations.isEmpty
        ? 1
        : (_mockConversations.map((c) => c.id).reduce((a, b) => a > b ? a : b) +
              1);

    final newConvo = ConversationModel(
      id: newId,
      buyerId: buyerId,
      sellerId: sellerId,
      storeId: storeId,
      storeName: storeName,
      buyerName: buyerName,
      otherPartyName: storeName,
      otherPartySubtitle: storeLocation ?? 'Stan Usaha Mandiri Kampus',
      otherPartyAvatar:
          storeLogo ??
          'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80',
      lastMessage: orderId != null
          ? 'Percakapan terkait pesanan #$orderId'
          : 'Percakapan baru dimulai',
      lastMessageAt: DateTime.now(),
      orderId: orderId,
      unreadCount: 0,
    );
    _mockConversations.insert(0, newConvo);
    return newConvo;
  }

  Future<List<ChatMessageModel>> fetchMessages(
    int conversationId,
    int currentUserId,
  ) async {
    // Security Guard: currentUserId must be buyer or seller in this conversation
    final convo = _mockConversations
        .where((c) => c.id == conversationId)
        .firstOrNull;
    if (convo != null &&
        convo.buyerId != currentUserId &&
        convo.sellerId != currentUserId) {
      return [];
    }

    if (_conn != null && _conn!.connected) {
      try {
        final res = await _conn!.execute(
          'SELECT m.*, u.full_name, u.role '
          'FROM messages m '
          'JOIN users u ON m.sender_id = u.user_id '
          'JOIN conversations c ON m.conversation_id = c.conversation_id '
          'WHERE m.conversation_id = :cId AND (c.buyer_id = :uId OR c.seller_id = :uId) '
          'ORDER BY m.message_id ASC',
          {'cId': conversationId, 'uId': currentUserId},
        );

        final List<ChatMessageModel> list = [];
        for (final r in res.rows) {
          final a = r.assoc();
          final mId = int.tryParse(a['message_id'] ?? '0') ?? 0;
          final senderId = int.tryParse(a['sender_id'] ?? '0') ?? 0;
          final isMe = senderId == currentUserId;

          list.add(
            ChatMessageModel(
              id: 'msg_$mId',
              dbMessageId: mId,
              conversationId: conversationId,
              senderId: 'user_$senderId',
              senderName: a['full_name'] ?? 'Pengguna',
              message: a['message_text'] ?? '',
              timestamp:
                  DateTime.tryParse(a['sent_at'] ?? '') ?? DateTime.now(),
              isMe: isMe,
              orderId: a['order_id'],
              isRead: (a['is_read'] ?? '0') == '1',
            ),
          );
        }
        return list;
      } catch (_) {}
    }

    return _mockMessages.where((m) => m.conversationId == conversationId).map((
      m,
    ) {
      return m.copyWith(isMe: m.senderId == 'user_$currentUserId');
    }).toList();
  }

  Future<ChatMessageModel?> sendMessage({
    required int conversationId,
    required int senderId,
    required String senderName,
    required String text,
    String? orderId,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return null;

    if (_conn != null && _conn!.connected) {
      try {
        final res = await _conn!.execute(
          'INSERT INTO messages (conversation_id, sender_id, sender_name, message_text, order_id, is_read, sent_at) '
          'VALUES (:cId, :sId, :sName, :text, :ord, 0, CURRENT_TIMESTAMP)',
          {
            'cId': conversationId,
            'sId': senderId,
            'sName': senderName,
            'text': cleanText,
            'ord': orderId ?? '',
          },
        );

        await _conn!.execute(
          'UPDATE conversations SET last_message = :text, last_message_at = CURRENT_TIMESTAMP WHERE conversation_id = :cId',
          {'text': cleanText, 'cId': conversationId},
        );

        final newMsgId = res.lastInsertID.toInt();
        final dbMsg = ChatMessageModel(
          id: 'msg_$newMsgId',
          dbMessageId: newMsgId,
          conversationId: conversationId,
          senderId: 'user_$senderId',
          senderName: senderName,
          message: cleanText,
          timestamp: DateTime.now(),
          isMe: true,
          orderId: orderId,
          isRead: false,
        );
        _mockMessages.add(dbMsg);
        final idx = _mockConversations.indexWhere(
          (c) => c.id == conversationId,
        );
        if (idx != -1) {
          final existing = _mockConversations[idx];
          _mockConversations[idx] = existing.copyWith(
            lastMessage: cleanText,
            lastMessageAt: DateTime.now(),
            orderId: orderId ?? existing.orderId,
          );
        }
        return dbMsg;
      } catch (_) {}
    }

    final newMsgId = _mockMessages.isEmpty
        ? 1
        : (_mockMessages
                  .map((m) => m.dbMessageId ?? 0)
                  .reduce((a, b) => a > b ? a : b) +
              1);

    final newMsg = ChatMessageModel(
      id: 'msg_$newMsgId',
      dbMessageId: newMsgId,
      conversationId: conversationId,
      senderId: 'user_$senderId',
      senderName: senderName,
      message: cleanText,
      timestamp: DateTime.now(),
      isMe: true,
      orderId: orderId,
      isRead: false,
    );
    _mockMessages.add(newMsg);

    final idx = _mockConversations.indexWhere((c) => c.id == conversationId);
    if (idx != -1) {
      final existing = _mockConversations[idx];
      _mockConversations[idx] = existing.copyWith(
        lastMessage: cleanText,
        lastMessageAt: DateTime.now(),
        orderId: orderId ?? existing.orderId,
      );
    }

    return newMsg;
  }

  Future<void> markConversationAsRead(
    int conversationId,
    int readerUserId,
  ) async {
    if (_conn != null && _conn!.connected) {
      try {
        await _conn!.execute(
          'UPDATE messages SET is_read = 1 WHERE conversation_id = :cId AND sender_id != :uId',
          {'cId': conversationId, 'uId': readerUserId},
        );
      } catch (_) {}
    }

    for (int i = 0; i < _mockMessages.length; i++) {
      if (_mockMessages[i].conversationId == conversationId &&
          _mockMessages[i].senderId != 'user_$readerUserId') {
        _mockMessages[i] = _mockMessages[i].copyWith(isRead: true);
      }
    }

    final idx = _mockConversations.indexWhere((c) => c.id == conversationId);
    if (idx != -1) {
      _mockConversations[idx] = _mockConversations[idx].copyWith(
        unreadCount: 0,
      );
    }
  }

  int getUnreadCountForBuyer(int buyerId) {
    int total = 0;
    final convos = _mockConversations.where((c) => c.buyerId == buyerId);
    for (final c in convos) {
      total += _mockMessages
          .where(
            (m) =>
                m.conversationId == c.id &&
                m.senderId != 'user_$buyerId' &&
                !m.isRead,
          )
          .length;
    }
    return total;
  }

  int getUnreadCountForStore(String storeId, int sellerId) {
    int total = 0;
    final convos = _mockConversations.where(
      (c) => c.storeId == storeId || c.sellerId == sellerId,
    );
    for (final c in convos) {
      total += _mockMessages
          .where(
            (m) =>
                m.conversationId == c.id &&
                m.senderId != 'user_$sellerId' &&
                !m.isRead,
          )
          .length;
    }
    return total;
  }

  // ==========================================
  // 5. TITIK PENGANTARAN FAVORIT
  // ==========================================

  Future<List<DeliveryLocationModel>> fetchDeliveryLocations(int userId) async {
    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return [];
    }
    try {
      final res = await _conn!.execute(
        'SELECT * FROM delivery_locations WHERE user_id = :userId ORDER BY is_primary DESC, location_id DESC',
        {'userId': userId},
      );
      final List<DeliveryLocationModel> list = [];
      for (final r in res.rows) {
        final a = r.assoc();
        list.add(
          DeliveryLocationModel(
            id: int.tryParse(a['location_id'] ?? '0'),
            userId: userId,
            title: a['title'] ?? '',
            areaName: a['area_name'] ?? '',
            detailAddress: a['detail_address'] ?? '',
            deliveryNote: a['delivery_note'],
            isPrimary: (a['is_primary'] ?? '0') == '1',
            createdAt: DateTime.tryParse(a['created_at'] ?? ''),
          ),
        );
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<bool> addDeliveryLocation({
    required int userId,
    required String title,
    required String areaName,
    required String detailAddress,
    String? deliveryNote,
    bool isPrimary = false,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      if (isPrimary) {
        await _conn!.execute(
          'UPDATE delivery_locations SET is_primary = 0 WHERE user_id = :userId',
          {'userId': userId},
        );
      }
      await _conn!.execute(
        'INSERT INTO delivery_locations (user_id, title, area_name, detail_address, delivery_note, is_primary) '
        'VALUES (:userId, :title, :area, :detail, :note, :isPrimary)',
        {
          'userId': userId,
          'title': title.trim(),
          'area': areaName.trim(),
          'detail': detailAddress.trim(),
          'note': deliveryNote?.trim() ?? '',
          'isPrimary': isPrimary ? 1 : 0,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateDeliveryLocation({
    required int locationId,
    required int userId,
    required String title,
    required String areaName,
    required String detailAddress,
    String? deliveryNote,
    bool isPrimary = false,
  }) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      if (isPrimary) {
        await _conn!.execute(
          'UPDATE delivery_locations SET is_primary = 0 WHERE user_id = :userId',
          {'userId': userId},
        );
      }
      await _conn!.execute(
        'UPDATE delivery_locations SET title = :title, area_name = :area, detail_address = :detail, delivery_note = :note, is_primary = :isPrimary '
        'WHERE location_id = :id AND user_id = :userId',
        {
          'id': locationId,
          'userId': userId,
          'title': title.trim(),
          'area': areaName.trim(),
          'detail': detailAddress.trim(),
          'note': deliveryNote?.trim() ?? '',
          'isPrimary': isPrimary ? 1 : 0,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteDeliveryLocation(int locationId, int userId) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _conn!.execute(
        'DELETE FROM delivery_locations WHERE location_id = :id AND user_id = :userId',
        {'id': locationId, 'userId': userId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setPrimaryDeliveryLocation(int locationId, int userId) async {
    if (_conn == null || !_conn!.connected) return false;
    try {
      await _conn!.execute(
        'UPDATE delivery_locations SET is_primary = 0 WHERE user_id = :userId',
        {'userId': userId},
      );
      await _conn!.execute(
        'UPDATE delivery_locations SET is_primary = 1 WHERE location_id = :id AND user_id = :userId',
        {'id': locationId, 'userId': userId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  UserModel _mapRowToUserModel(Map<String, String?> row) {
    final userId = int.tryParse(row['user_id'] ?? '0') ?? 0;
    final storeId = int.tryParse(row['store_id'] ?? '0');
    final roleStr = row['role'] ?? 'pembeli';
    final role = roleStr == 'penjual' ? UserRole.seller : UserRole.buyer;

    final vStatusStr = row['verification_status'];
    StoreVerificationStatus vStatus;
    if (vStatusStr == 'disetujui') {
      vStatus = StoreVerificationStatus.approved;
    } else if (vStatusStr == 'menunggu_verifikasi') {
      vStatus = StoreVerificationStatus.pending;
    } else if (vStatusStr == 'ditolak') {
      vStatus = StoreVerificationStatus.rejected;
    } else {
      vStatus = storeId != null
          ? StoreVerificationStatus.pending
          : StoreVerificationStatus.none;
    }

    return UserModel(
      id: 'user_$userId',
      dbUserId: userId,
      dbStoreId: storeId,
      name: row['full_name'] ?? 'Mahasiswa UPN',
      email: row['email'] ?? '',
      npm: row['npm'] ?? '',
      faculty: 'UPN "Veteran" Jawa Timur',
      studyProgram: (row['user_type'] ?? 'Mahasiswa').toUpperCase(),
      phoneNumber: row['phone'] ?? '',
      role: role,
      avatarUrl:
          row['profile_photo'] ??
          (role == UserRole.seller
              ? 'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=400&q=80'
              : 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=400&q=80'),
      storeName: row['store_name'] ?? '',
      storeLocation: row['store_location'] ?? '',
      storeDescription: row['store_desc'],
      storeContactPhone: row['contact_phone'],
      storeFaculty: row['faculty'] ?? row['store_faculty'],
      storeBannerPhoto: row['banner_photo'],
      isStoreOpen: (row['store_status'] ?? 'buka') == 'buka',
      verificationStatus: vStatus,
      rejectionReason: row['rejection_reason'],
      userType: row['user_type'] ?? 'mahasiswa',
    );
  }

  /// Reporting queries strictly scoped to the current seller's store and
  /// completed valid orders (`order_status = 'selesai'`), with distinct SQL
  /// GROUP BY aggregations for Summary Table, Bar Chart, Line Chart, and Donut Chart.
  Future<ReportingResult> fetchReporting(ReportFilters filters) async {
    if (filters.storeId == null) return ReportingResult.empty;

    if (_conn == null || !_conn!.connected) {
      final ok = await connect();
      if (!ok) return ReportingResult.empty;
    }

    final tableGroupingSql = <ReportGrouping, String>{
      ReportGrouping.day: "DATE_FORMAT(o.ordered_at, '%Y-%m-%d')",
      ReportGrouping.week: "DATE_FORMAT(o.ordered_at, '%x-W%v')",
      ReportGrouping.month: "DATE_FORMAT(o.ordered_at, '%Y-%m')",
      ReportGrouping.product: "COALESCE(p.product_name, oi.product_name)",
      ReportGrouping.category: "COALESCE(c.category_name, 'Uncategorized')",
    };

    final barGroupingSql = <BarChartDimension, String>{
      BarChartDimension.product: "COALESCE(p.product_name, oi.product_name)",
      BarChartDimension.category: "COALESCE(c.category_name, 'Uncategorized')",
    };

    final trendGroupingSql = <TrendPeriod, String>{
      TrendPeriod.day: "DATE_FORMAT(o.ordered_at, '%Y-%m-%d')",
      TrendPeriod.week: "DATE_FORMAT(o.ordered_at, '%x-W%v')",
      TrendPeriod.month: "DATE_FORMAT(o.ordered_at, '%Y-%m')",
    };

    final pieGroupingSql = <PieChartDimension, String>{
      PieChartDimension.category: "COALESCE(c.category_name, 'Uncategorized')",
      PieChartDimension.product: "COALESCE(p.product_name, oi.product_name)",
    };

    String sqlDate(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} 00:00:00';
    final endExclusive = filters.endDate.add(const Duration(days: 1));

    final where = <String>[
      'o.store_id = :storeId',
      "o.order_status = 'selesai'",
      'o.ordered_at >= :startDate',
      'o.ordered_at < :endDate',
    ];
    final params = <String, dynamic>{
      'storeId': filters.storeId,
      'startDate': sqlDate(filters.startDate),
      'endDate': sqlDate(endExclusive),
    };
    if (filters.category != null && filters.category!.isNotEmpty) {
      where.add('c.category_name = :category');
      params['category'] = filters.category;
    }
    final whereClause = where.join(' AND ');

    List<ReportRow> mapRows(IResultSet rs) {
      return rs.rows.map((row) {
        final data = row.assoc();
        return ReportRow(
          label: data['group_label'] ?? 'Unknown',
          orderCount: int.tryParse(data['order_count'] ?? '0') ?? 0,
          itemCount: int.tryParse(data['item_count'] ?? '0') ?? 0,
          revenue: double.tryParse(data['revenue'] ?? '0') ?? 0,
          averageItemPrice:
              double.tryParse(data['average_item_price'] ?? '0') ?? 0,
        );
      }).toList();
    }

    Future<List<ReportRow>> runGroupedQuery({
      required String groupExpression,
      required String orderBy,
      int? limit,
    }) async {
      final limitClause = limit != null ? 'LIMIT $limit' : '';
      final rs = await _conn!.execute('''
        SELECT $groupExpression AS group_label,
               COUNT(DISTINCT o.order_id) AS order_count,
               COALESCE(SUM(oi.quantity), 0) AS item_count,
               COALESCE(SUM(oi.line_total), 0) AS revenue,
               COALESCE(AVG(oi.unit_price), 0) AS average_item_price
        FROM orders o
        JOIN order_items oi ON oi.order_id = o.order_id
        LEFT JOIN products p ON p.product_id = oi.product_id
        LEFT JOIN categories c ON c.category_id = p.category_id
        WHERE $whereClause
        GROUP BY $groupExpression
        ORDER BY $orderBy
        $limitClause
      ''', params);
      return mapRows(rs);
    }

    try {
      final isTimeTable =
          filters.grouping == ReportGrouping.day ||
          filters.grouping == ReportGrouping.week ||
          filters.grouping == ReportGrouping.month;

      // 1. Summary Table aggregation (strictly this store)
      final tableRows = await runGroupedQuery(
        groupExpression: tableGroupingSql[filters.grouping]!,
        orderBy: isTimeTable
            ? 'MIN(o.ordered_at) ASC, group_label ASC'
            : 'revenue DESC, group_label ASC',
      );

      // 2. Bar Chart aggregation (Menu Item / Category, strictly this store)
      final barRows = await runGroupedQuery(
        groupExpression: barGroupingSql[filters.barDimension]!,
        orderBy: 'revenue DESC, group_label ASC',
        limit: 8,
      );

      // 3. Line Chart time-series aggregation (Day / Week / Month, strictly this store)
      final trendRows = await runGroupedQuery(
        groupExpression: trendGroupingSql[filters.trendPeriod]!,
        orderBy: 'MIN(o.ordered_at) ASC, group_label ASC',
      );

      // 4. Pie/Donut Chart proportion aggregation (Category / Menu Item, strictly this store)
      final pieRows = await runGroupedQuery(
        groupExpression: pieGroupingSql[filters.pieDimension]!,
        orderBy: 'revenue DESC, group_label ASC',
        limit: 8,
      );

      // 5. KPI Summary totals (strictly this store)
      final summary = await _conn!.execute('''
        SELECT COUNT(DISTINCT o.order_id) AS total_orders,
               COALESCE(SUM(oi.quantity), 0) AS total_items,
               COALESCE(SUM(oi.line_total), 0) AS total_revenue,
               CASE
                 WHEN COUNT(DISTINCT o.order_id) > 0
                 THEN COALESCE(SUM(oi.line_total), 0) / COUNT(DISTINCT o.order_id)
                 ELSE 0
               END AS average_order_value
        FROM orders o
        JOIN order_items oi ON oi.order_id = o.order_id
        LEFT JOIN products p ON p.product_id = oi.product_id
        LEFT JOIN categories c ON c.category_id = p.category_id
        WHERE $whereClause
      ''', params);
      final totals = summary.rows.isEmpty
          ? <String, String>{}
          : summary.rows.first.assoc();

      return ReportingResult(
        rows: tableRows,
        barRows: barRows,
        trendRows: trendRows,
        pieRows: pieRows,
        totalOrders: int.tryParse(totals['total_orders'] ?? '0') ?? 0,
        totalItems: int.tryParse(totals['total_items'] ?? '0') ?? 0,
        totalRevenue: double.tryParse(totals['total_revenue'] ?? '0') ?? 0,
        averageOrderValue:
            double.tryParse(totals['average_order_value'] ?? '0') ?? 0,
      );
    } catch (e) {
      debugPrint('[Reporting query error] $e');
      return ReportingResult.empty;
    }
  }
}
