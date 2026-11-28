START TRANSACTION;

INSERT INTO booking (user_id, show_id, status, total_amount, hold_expires_at, idempotency_key)
VALUES (1, 1, 'PENDING_PAYMENT', 0, NOW(3) + INTERVAL 8 MINUTE, 'idem-asha-002');
SET @b = LAST_INSERT_ID();

-- Claim seats only if AVAILABLE, or if a previous hold has expired.
UPDATE show_seat ss
JOIN seat s        ON s.seat_id = ss.seat_id
JOIN show_price sp ON sp.show_id = ss.show_id AND sp.category_id = s.category_id
SET ss.status = 'HELD',
    ss.booking_id = @b,
    ss.hold_expires_at = NOW(3) + INTERVAL 8 MINUTE,
    ss.price_charged = sp.price,
    ss.version = ss.version + 1
WHERE ss.show_id = 1
  AND ss.seat_id IN (3, 4)
  AND (ss.status = 'AVAILABLE'
       OR (ss.status = 'HELD' AND ss.hold_expires_at <= NOW(3)));

-- Application check: if ROW_COUNT() <> number of requested seats -> ROLLBACK
-- ("some seats are no longer available"). Otherwise:
UPDATE booking SET total_amount = (SELECT SUM(price_charged) FROM show_seat WHERE booking_id = @b)
WHERE booking_id = @b;

COMMIT;


 -- Payment webhook (idempotent)

START TRANSACTION;

-- 1. Dedupe: duplicate delivery inserts 0 rows.
INSERT IGNORE INTO payment_webhook_event
  (provider, provider_event_id, event_type, payload)
VALUES ('RAZORPAY', 'evt_002', 'payment.captured', JSON_OBJECT('order_id','order_AAA111'));
-- If ROW_COUNT() = 0 -> already seen: COMMIT and return HTTP 200.

-- 2. Serialize on this one booking only (short critical section).
SELECT booking_id, status FROM booking WHERE booking_id = 1 FOR UPDATE;

-- 3. Confirm only if still pending; seats must still belong to this booking.
UPDATE booking SET status = 'CONFIRMED'
WHERE booking_id = 1 AND status = 'PENDING_PAYMENT';

UPDATE show_seat
SET status = 'BOOKED', hold_expires_at = NULL, version = version + 1
WHERE booking_id = 1 AND status = 'HELD';
-- If affected rows < expected: the hold was lost -> mark payment for REFUND.

UPDATE payment SET status = 'SUCCESS'
WHERE provider = 'RAZORPAY' AND provider_order_id = 'order_AAA111' AND status = 'INITIATED';

UPDATE payment_webhook_event SET status = 'PROCESSED', processed_at = NOW(3)
WHERE provider = 'RAZORPAY' AND provider_event_id = 'evt_002';

COMMIT;


-- Hold expiry sweeper (every ~10 to 30 s)

UPDATE show_seat
SET status = 'AVAILABLE', booking_id = NULL, hold_expires_at = NULL,
    price_charged = NULL, version = version + 1
WHERE status = 'HELD' AND hold_expires_at <= NOW(3)
LIMIT 1000;   -- batch to keep locks short; loop until 0 rows

UPDATE booking SET status = 'EXPIRED'
WHERE status = 'PENDING_PAYMENT' AND hold_expires_at <= NOW(3)
LIMIT 1000;