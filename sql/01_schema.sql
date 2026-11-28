-- =====================================================
-- BookMyShow Ticketing Schema (MySQL 8.0.16+)
-- =====================================================
CREATE DATABASE IF NOT EXISTS bookmyshow
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE bookmyshow;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS payment_webhook_event, payment, show_seat, booking, app_user,
  show_price, movie_show, movie, show_format, language, seat, seat_category,
  screen, theatre, city;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------- Reference / master data ----------
CREATE TABLE city (
  city_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
  name     VARCHAR(100) NOT NULL,
  state    VARCHAR(100) NOT NULL,
  PRIMARY KEY (city_id),
  UNIQUE KEY uq_city_name_state (name, state)
) ENGINE=InnoDB;

CREATE TABLE theatre (
  theatre_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  city_id    INT UNSIGNED NOT NULL,
  name       VARCHAR(150) NOT NULL,
  address    VARCHAR(255) NOT NULL,
  PRIMARY KEY (theatre_id),
  UNIQUE KEY uq_theatre_city_name (city_id, name),
  CONSTRAINT fk_theatre_city FOREIGN KEY (city_id) REFERENCES city (city_id)
) ENGINE=InnoDB;

CREATE TABLE screen (
  screen_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
  theatre_id INT UNSIGNED NOT NULL,
  name       VARCHAR(50)  NOT NULL,
  PRIMARY KEY (screen_id),
  UNIQUE KEY uq_screen_theatre_name (theatre_id, name),
  CONSTRAINT fk_screen_theatre FOREIGN KEY (theatre_id) REFERENCES theatre (theatre_id)
) ENGINE=InnoDB;

CREATE TABLE seat_category (
  category_id TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name        VARCHAR(50) NOT NULL,
  PRIMARY KEY (category_id),
  UNIQUE KEY uq_seat_category_name (name)
) ENGINE=InnoDB;

CREATE TABLE seat (
  seat_id     INT UNSIGNED NOT NULL AUTO_INCREMENT,
  screen_id   INT UNSIGNED NOT NULL,
  category_id TINYINT UNSIGNED NOT NULL,
  row_label   VARCHAR(3)  NOT NULL,
  seat_number SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (seat_id),
  UNIQUE KEY uq_seat_position (screen_id, row_label, seat_number),
  CONSTRAINT fk_seat_screen   FOREIGN KEY (screen_id)   REFERENCES screen (screen_id),
  CONSTRAINT fk_seat_category FOREIGN KEY (category_id) REFERENCES seat_category (category_id)
) ENGINE=InnoDB;

CREATE TABLE language (
  language_id SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name        VARCHAR(50) NOT NULL,
  PRIMARY KEY (language_id),
  UNIQUE KEY uq_language_name (name)
) ENGINE=InnoDB;

CREATE TABLE show_format (
  format_id SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name      VARCHAR(30) NOT NULL,
  PRIMARY KEY (format_id),
  UNIQUE KEY uq_show_format_name (name)
) ENGINE=InnoDB;

CREATE TABLE movie (
  movie_id         INT UNSIGNED NOT NULL AUTO_INCREMENT,
  title            VARCHAR(200) NOT NULL,
  duration_minutes SMALLINT UNSIGNED NOT NULL,
  certificate      VARCHAR(5)   NOT NULL,          -- U, UA, A ...
  release_date     DATE         NOT NULL,
  PRIMARY KEY (movie_id),
  KEY idx_movie_title (title)
) ENGINE=InnoDB;

-- ---------- Shows & pricing ----------
-- start_time / end_time are theatre-local wall-clock times.
CREATE TABLE movie_show (
  show_id     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  movie_id    INT UNSIGNED NOT NULL,
  screen_id   INT UNSIGNED NOT NULL,
  language_id SMALLINT UNSIGNED NOT NULL,
  format_id   SMALLINT UNSIGNED NOT NULL,
  start_time  DATETIME NOT NULL,
  end_time    DATETIME NOT NULL,
  status      ENUM('SCHEDULED','CANCELLED','COMPLETED') NOT NULL DEFAULT 'SCHEDULED',
  PRIMARY KEY (show_id),
  -- A screen cannot start two shows at the same time; also serves P2's range scan.
  UNIQUE KEY uq_show_screen_start (screen_id, start_time),
  KEY idx_show_movie (movie_id),
  CONSTRAINT chk_show_time CHECK (end_time > start_time),
  CONSTRAINT fk_show_movie    FOREIGN KEY (movie_id)    REFERENCES movie (movie_id),
  CONSTRAINT fk_show_screen   FOREIGN KEY (screen_id)   REFERENCES screen (screen_id),
  CONSTRAINT fk_show_language FOREIGN KEY (language_id) REFERENCES language (language_id),
  CONSTRAINT fk_show_format   FOREIGN KEY (format_id)   REFERENCES show_format (format_id)
) ENGINE=InnoDB;

CREATE TABLE show_price (
  show_id     BIGINT UNSIGNED  NOT NULL,
  category_id TINYINT UNSIGNED NOT NULL,
  price       DECIMAL(10,2)    NOT NULL,
  PRIMARY KEY (show_id, category_id),
  CONSTRAINT chk_price_positive CHECK (price >= 0),
  CONSTRAINT fk_price_show     FOREIGN KEY (show_id)     REFERENCES movie_show (show_id),
  CONSTRAINT fk_price_category FOREIGN KEY (category_id) REFERENCES seat_category (category_id)
) ENGINE=InnoDB;

-- ---------- Users & bookings ----------
CREATE TABLE app_user (
  user_id    BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  email      VARCHAR(255) NOT NULL,
  name       VARCHAR(150) NOT NULL,
  phone      VARCHAR(20)  NULL,
  created_at DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id),
  UNIQUE KEY uq_user_email (email)
) ENGINE=InnoDB;

-- A booking in PENDING_PAYMENT *is* the hold; hold_expires_at is its deadline.
CREATE TABLE booking (
  booking_id      BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id         BIGINT UNSIGNED NOT NULL,
  show_id         BIGINT UNSIGNED NOT NULL,
  status          ENUM('PENDING_PAYMENT','CONFIRMED','EXPIRED','CANCELLED')
                  NOT NULL DEFAULT 'PENDING_PAYMENT',
  total_amount    DECIMAL(10,2) NOT NULL,
  hold_expires_at DATETIME(3)   NOT NULL,
  idempotency_key VARCHAR(64)   NOT NULL,   -- client-supplied; makes "book" retries safe
  created_at      DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at      DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3)
                  ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (booking_id),
  UNIQUE KEY uq_booking_user_idem (user_id, idempotency_key),
  KEY idx_booking_expiry (status, hold_expires_at),     -- sweeper
  KEY idx_booking_user (user_id, created_at),           -- "my bookings"
  KEY idx_booking_show (show_id),
  CONSTRAINT fk_booking_user FOREIGN KEY (user_id) REFERENCES app_user (user_id),
  CONSTRAINT fk_booking_show FOREIGN KEY (show_id) REFERENCES movie_show (show_id)
) ENGINE=InnoDB;

-- ---------- Seat inventory: the concurrency-critical table ----------
CREATE TABLE show_seat (
  show_id         BIGINT UNSIGNED NOT NULL,
  seat_id         INT UNSIGNED    NOT NULL,
  status          ENUM('AVAILABLE','HELD','BOOKED') NOT NULL DEFAULT 'AVAILABLE',
  booking_id      BIGINT UNSIGNED NULL,
  hold_expires_at DATETIME(3)     NULL,
  price_charged   DECIMAL(10,2)   NULL,
  version         INT UNSIGNED    NOT NULL DEFAULT 0,
  updated_at      DATETIME(3)     NOT NULL DEFAULT CURRENT_TIMESTAMP(3)
                  ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (show_id, seat_id),                 -- one row per seat per show
  KEY idx_show_seat_booking (booking_id),
  KEY idx_show_seat_expiry (status, hold_expires_at),   -- sweeper
  -- State machine invariant enforced by the database itself:
  CONSTRAINT chk_show_seat_state CHECK (
       (status = 'AVAILABLE' AND booking_id IS NULL     AND hold_expires_at IS NULL)
    OR (status = 'HELD'      AND booking_id IS NOT NULL AND hold_expires_at IS NOT NULL)
    OR (status = 'BOOKED'    AND booking_id IS NOT NULL)
  ),
  CONSTRAINT fk_show_seat_show    FOREIGN KEY (show_id)    REFERENCES movie_show (show_id),
  CONSTRAINT fk_show_seat_seat    FOREIGN KEY (seat_id)    REFERENCES seat (seat_id),
  CONSTRAINT fk_show_seat_booking FOREIGN KEY (booking_id) REFERENCES booking (booking_id)
) ENGINE=InnoDB;

-- ---------- Payments ----------
CREATE TABLE payment (
  payment_id        BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  booking_id        BIGINT UNSIGNED NOT NULL,
  provider          VARCHAR(30)  NOT NULL,          -- RAZORPAY, STRIPE ...
  provider_order_id VARCHAR(100) NOT NULL,
  amount            DECIMAL(10,2) NOT NULL,
  currency          CHAR(3)      NOT NULL DEFAULT 'INR',
  status            ENUM('INITIATED','SUCCESS','FAILED','REFUNDED') NOT NULL DEFAULT 'INITIATED',
  created_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3)
                    ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (payment_id),
  UNIQUE KEY uq_payment_provider_order (provider, provider_order_id),
  KEY idx_payment_booking (booking_id),
  CONSTRAINT fk_payment_booking FOREIGN KEY (booking_id) REFERENCES booking (booking_id)
) ENGINE=InnoDB;

-- Idempotency ledger: one row per provider event, ever.
CREATE TABLE payment_webhook_event (
  event_id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  provider          VARCHAR(30)  NOT NULL,
  provider_event_id VARCHAR(100) NOT NULL,
  event_type        VARCHAR(60)  NOT NULL,
  payload           JSON         NOT NULL,
  status            ENUM('RECEIVED','PROCESSED','IGNORED','FAILED') NOT NULL DEFAULT 'RECEIVED',
  received_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  processed_at      DATETIME(3)  NULL,
  PRIMARY KEY (event_id),
  UNIQUE KEY uq_webhook_provider_event (provider, provider_event_id)
) ENGINE=InnoDB;