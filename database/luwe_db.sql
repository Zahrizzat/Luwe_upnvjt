-- LuWe! application database schema (`luwe_db`)
-- Run this file once in MySQL to initialize or align the `luwe_db` database
-- with all tables, indexes, and privileges required by the Flutter app.

CREATE DATABASE IF NOT EXISTS luwe_db
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE luwe_db;

CREATE TABLE IF NOT EXISTS users (
  user_id INT AUTO_INCREMENT PRIMARY KEY,
  full_name VARCHAR(150) NOT NULL,
  npm VARCHAR(40) NULL UNIQUE,
  email VARCHAR(180) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  user_type VARCHAR(40) NOT NULL DEFAULT 'mahasiswa',
  faculty VARCHAR(150) DEFAULT 'UPN "Veteran" Jawa Timur',
  role VARCHAR(40) NOT NULL DEFAULT 'pembeli',
  phone VARCHAR(40),
  profile_photo TEXT,
  account_status VARCHAR(40) NOT NULL DEFAULT 'aktif',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS stores (
  store_id INT AUTO_INCREMENT PRIMARY KEY,
  seller_id INT NOT NULL,
  store_name VARCHAR(150) NOT NULL,
  slug VARCHAR(180) NOT NULL UNIQUE,
  description TEXT,
  store_location VARCHAR(255),
  contact_phone VARCHAR(40),
  store_photo TEXT,
  banner_photo TEXT,
  faculty VARCHAR(150),
  store_status VARCHAR(40) NOT NULL DEFAULT 'buka',
  verification_status VARCHAR(40) NOT NULL DEFAULT 'menunggu',
  rejection_reason TEXT,
  verified_at TIMESTAMP NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_stores_seller FOREIGN KEY (seller_id) REFERENCES users(user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS categories (
  category_id INT AUTO_INCREMENT PRIMARY KEY,
  category_name VARCHAR(100) NOT NULL UNIQUE,
  description TEXT,
  is_active TINYINT(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO categories (category_id, category_name) VALUES
  (1, 'Makanan Utama'),
  (2, 'Cemilan & Snack'),
  (3, 'Minuman Segar'),
  (4, 'Paket Hemat');

CREATE TABLE IF NOT EXISTS products (
  product_id INT AUTO_INCREMENT PRIMARY KEY,
  store_id INT NOT NULL,
  category_id INT NOT NULL,
  product_name VARCHAR(180) NOT NULL,
  slug VARCHAR(220) NOT NULL UNIQUE,
  description TEXT,
  price DECIMAL(12,2) NOT NULL DEFAULT 0,
  stock_quantity INT NOT NULL DEFAULT 0,
  availability VARCHAR(40) NOT NULL DEFAULT 'tersedia',
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_products_store FOREIGN KEY (store_id) REFERENCES stores(store_id),
  CONSTRAINT fk_products_category FOREIGN KEY (category_id) REFERENCES categories(category_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS product_media (
  media_id INT AUTO_INCREMENT PRIMARY KEY,
  product_id INT NOT NULL,
  media_type VARCHAR(40) NOT NULL DEFAULT 'foto',
  media_url TEXT NOT NULL,
  is_primary TINYINT(1) NOT NULL DEFAULT 0,
  display_order INT NOT NULL DEFAULT 0,
  CONSTRAINT fk_media_product FOREIGN KEY (product_id) REFERENCES products(product_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS orders (
  order_id INT AUTO_INCREMENT PRIMARY KEY,
  order_code VARCHAR(100) NOT NULL UNIQUE,
  buyer_id INT NOT NULL,
  store_id INT NOT NULL,
  fulfillment_method VARCHAR(40) NOT NULL DEFAULT 'ambil_sendiri',
  fulfillment_address VARCHAR(255),
  buyer_note TEXT,
  subtotal DECIMAL(12,2) NOT NULL DEFAULT 0,
  delivery_fee DECIMAL(12,2) NOT NULL DEFAULT 0,
  total_amount DECIMAL(12,2) NOT NULL DEFAULT 0,
  order_status VARCHAR(50) NOT NULL DEFAULT 'menunggu_konfirmasi',
  cancellation_reason TEXT,
  is_stock_deducted TINYINT(1) NOT NULL DEFAULT 0,
  ordered_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_orders_buyer FOREIGN KEY (buyer_id) REFERENCES users(user_id),
  CONSTRAINT fk_orders_store FOREIGN KEY (store_id) REFERENCES stores(store_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS order_items (
  order_item_id INT AUTO_INCREMENT PRIMARY KEY,
  order_id INT NOT NULL,
  product_id INT NOT NULL,
  product_name VARCHAR(180) NOT NULL,
  unit_price DECIMAL(12,2) NOT NULL DEFAULT 0,
  quantity INT NOT NULL DEFAULT 1,
  line_total DECIMAL(12,2) NOT NULL DEFAULT 0,
  CONSTRAINT fk_items_order FOREIGN KEY (order_id) REFERENCES orders(order_id) ON DELETE CASCADE,
  CONSTRAINT fk_items_product FOREIGN KEY (product_id) REFERENCES products(product_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS payments (
  payment_id INT AUTO_INCREMENT PRIMARY KEY,
  order_id INT NOT NULL,
  payment_method VARCHAR(40) NOT NULL,
  payment_amount DECIMAL(12,2) NOT NULL DEFAULT 0,
  payment_status VARCHAR(40) NOT NULL DEFAULT 'menunggu_pembayaran',
  paid_at TIMESTAMP NULL,
  CONSTRAINT fk_payments_order FOREIGN KEY (order_id) REFERENCES orders(order_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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
  UNIQUE KEY uq_user_prod_order (user_id, product_id, order_code),
  CONSTRAINT fk_ratings_user FOREIGN KEY (user_id) REFERENCES users(user_id),
  CONSTRAINT fk_ratings_product FOREIGN KEY (product_id) REFERENCES products(product_id),
  CONSTRAINT fk_ratings_store FOREIGN KEY (store_id) REFERENCES stores(store_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS store_withdrawals (
  withdrawal_id INT AUTO_INCREMENT PRIMARY KEY,
  store_id INT NOT NULL,
  seller_id INT NOT NULL,
  amount DECIMAL(12,2) NOT NULL,
  gross_amount DECIMAL(12,2),
  tax_fee DECIMAL(12,2) DEFAULT 0,
  admin_fee DECIMAL(12,2) DEFAULT 0,
  net_amount DECIMAL(12,2),
  payment_method VARCHAR(100) NOT NULL,
  account_name VARCHAR(150) NOT NULL,
  account_number VARCHAR(100) NOT NULL,
  notes TEXT,
  withdrawal_status VARCHAR(50) NOT NULL DEFAULT 'menunggu_verifikasi',
  tax_status VARCHAR(150) DEFAULT 'Belum dikonfigurasi (Bebas Pajak)',
  admin_status VARCHAR(150) DEFAULT 'Belum dikonfigurasi (Bebas Biaya)',
  audit_trail TEXT,
  rejection_reason TEXT,
  requested_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  processed_at TIMESTAMP NULL,
  CONSTRAINT fk_withdrawals_store FOREIGN KEY (store_id) REFERENCES stores(store_id),
  CONSTRAINT fk_withdrawals_seller FOREIGN KEY (seller_id) REFERENCES users(user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS delivery_locations (
  location_id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NOT NULL,
  title VARCHAR(100) NOT NULL,
  area_name VARCHAR(150) NOT NULL,
  detail_address VARCHAR(255) NOT NULL,
  delivery_note TEXT,
  is_primary TINYINT(1) DEFAULT 0,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_locations_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS conversations (
  conversation_id INT AUTO_INCREMENT PRIMARY KEY,
  buyer_id INT NOT NULL,
  seller_id INT NOT NULL,
  store_id VARCHAR(100),
  store_name VARCHAR(150),
  buyer_name VARCHAR(150),
  order_id VARCHAR(100),
  last_message TEXT,
  last_message_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_conversations_buyer FOREIGN KEY (buyer_id) REFERENCES users(user_id),
  CONSTRAINT fk_conversations_seller FOREIGN KEY (seller_id) REFERENCES users(user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS messages (
  message_id INT AUTO_INCREMENT PRIMARY KEY,
  conversation_id INT NOT NULL,
  sender_id INT NOT NULL,
  sender_name VARCHAR(150),
  message_text TEXT NOT NULL,
  order_id VARCHAR(100),
  is_read TINYINT(1) DEFAULT 0,
  sent_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_messages_conversation FOREIGN KEY (conversation_id) REFERENCES conversations(conversation_id) ON DELETE CASCADE,
  CONSTRAINT fk_messages_sender FOREIGN KEY (sender_id) REFERENCES users(user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Useful indexes for the dashboard reporting queries.
CREATE INDEX IF NOT EXISTS idx_orders_reporting ON orders (store_id, ordered_at, order_status);
CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items (order_id);
CREATE INDEX IF NOT EXISTS idx_products_category ON products (category_id);

-- Canonical reporting & summary views aligned to the plural tables.
CREATE OR REPLACE VIEW v_order_item_detail AS
SELECT
  oi.order_item_id,
  o.order_id,
  o.order_code AS kode_pesanan,
  o.order_status AS status_pesanan,
  o.buyer_id,
  s.store_id,
  s.store_name AS nama_toko,
  oi.product_id,
  oi.product_name AS nama_produk,
  oi.unit_price AS harga_satuan,
  oi.quantity AS jumlah,
  oi.line_total AS total_baris,
  o.ordered_at AS waktu_pesan
FROM order_items oi
JOIN orders o ON o.order_id = oi.order_id
JOIN stores s ON s.store_id = o.store_id;

CREATE OR REPLACE VIEW v_store_summary AS
SELECT
  s.store_id,
  s.store_name AS nama_toko,
  s.faculty AS fakultas,
  s.store_location AS lokasi,
  s.store_status AS status_toko,
  s.verification_status AS status_verifikasi,
  s.contact_phone AS kontak_toko,
  u.full_name AS nama_penjual,
  COUNT(DISTINCT p.product_id) AS jumlah_produk_aktif,
  COUNT(DISTINCT r.rating_id) AS jumlah_ulasan,
  ROUND(AVG(r.stars), 2) AS rata_rata_rating
FROM stores s
JOIN users u ON u.user_id = s.seller_id
LEFT JOIN products p ON p.store_id = s.store_id AND p.is_active = 1
LEFT JOIN product_ratings r ON r.product_id = p.product_id
GROUP BY
  s.store_id, s.store_name, s.faculty, s.store_location,
  s.store_status, s.verification_status, s.contact_phone, u.full_name;

CREATE OR REPLACE VIEW v_user_profile AS
SELECT
  u.user_id,
  u.full_name AS nama_lengkap,
  u.email,
  u.phone AS no_telepon,
  u.user_type AS tipe_pengguna,
  u.role,
  u.account_status AS status_akun,
  CASE WHEN u.user_type = 'mahasiswa' THEN 'NPM' ELSE 'NIP' END AS jenis_nomor_induk,
  u.npm AS nomor_induk,
  u.created_at AS tanggal_daftar
FROM users u;

-- Grant access to the application MySQL user (`luwe`) for `luwe_db`.
CREATE USER IF NOT EXISTS 'luwe'@'localhost' IDENTIFIED BY 'luwe123';
CREATE USER IF NOT EXISTS 'luwe'@'127.0.0.1' IDENTIFIED BY 'luwe123';
GRANT ALL PRIVILEGES ON luwe_db.* TO 'luwe'@'localhost';
GRANT ALL PRIVILEGES ON luwe_db.* TO 'luwe'@'127.0.0.1';
FLUSH PRIVILEGES;
