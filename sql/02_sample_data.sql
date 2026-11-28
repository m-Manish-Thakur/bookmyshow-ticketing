USE bookmyshow;

INSERT INTO city (city_id, name, state) VALUES (1, 'Mumbai', 'Maharashtra'), (2, 'Delhi', 'Delhi');

INSERT INTO theatre (theatre_id, city_id, name, address) VALUES
 (1, 1, 'PVR Phoenix Palladium', 'Lower Parel, Mumbai'),
 (2, 2, 'INOX Nehru Place',      'Nehru Place, Delhi');

INSERT INTO screen (screen_id, theatre_id, name) VALUES
 (1, 1, 'Audi 1'), (2, 1, 'Audi 2'), (3, 2, 'Audi 1');

INSERT INTO seat_category (category_id, name) VALUES (1, 'Premium'), (2, 'Executive');

INSERT INTO seat (seat_id, screen_id, category_id, row_label, seat_number) VALUES
 (1,1,1,'A',1),(2,1,1,'A',2),(3,1,1,'A',3),(4,1,1,'A',4),
 (5,1,2,'B',1),(6,1,2,'B',2),(7,1,2,'B',3),(8,1,2,'B',4),
 (9,2,2,'A',1),(10,2,2,'A',2);

INSERT INTO language (language_id, name) VALUES (1,'Hindi'),(2,'English'),(3,'Tamil');
INSERT INTO show_format (format_id, name) VALUES (1,'2D'),(2,'3D'),(3,'IMAX 2D');

INSERT INTO movie (movie_id, title, duration_minutes, certificate, release_date) VALUES
 (1, 'Dune: Part Three',  165, 'UA', '2026-11-20'),
 (2, 'Jawan 2',           170, 'UA', '2026-11-14'),
 (3, 'Inside Out 3',      105, 'U',  '2026-11-21');

INSERT INTO movie_show (show_id, movie_id, screen_id, language_id, format_id, start_time, end_time) VALUES
 (1, 1, 1, 2, 3, '2026-11-29 10:15:00', '2026-11-29 13:00:00'),
 (2, 1, 1, 2, 3, '2026-11-29 14:00:00', '2026-11-29 16:45:00'),
 (3, 2, 2, 1, 1, '2026-11-29 11:00:00', '2026-11-29 13:50:00'),
 (4, 2, 2, 1, 1, '2026-11-29 19:30:00', '2026-11-29 22:20:00'),
 (5, 3, 1, 1, 1, '2026-11-29 18:00:00', '2026-11-29 19:45:00'),
 (6, 1, 1, 2, 3, '2026-11-30 10:15:00', '2026-11-30 13:00:00'),
 (7, 1, 3, 2, 3, '2026-11-29 12:00:00', '2026-11-29 14:45:00');   -- other theatre

INSERT INTO show_price (show_id, category_id, price)
SELECT s.show_id, c.category_id, IF(c.category_id = 1, 450.00, 300.00)
FROM movie_show s CROSS JOIN seat_category c;

INSERT INTO app_user (user_id, email, name, phone) VALUES
 (1, 'asha@example.com', 'Asha Verma', '9000000001'),
 (2, 'ravi@example.com', 'Ravi Kumar', '9000000002');

-- Generate seat inventory for every show from its screen's seats.
INSERT INTO show_seat (show_id, seat_id)
SELECT s.show_id, st.seat_id
FROM movie_show s JOIN seat st ON st.screen_id = s.screen_id;

-- Example: Asha holds A1, A2 for show 1; Ravi has booked B1 for show 1.
INSERT INTO booking (booking_id, user_id, show_id, status, total_amount, hold_expires_at, idempotency_key)
VALUES
 (1, 1, 1, 'PENDING_PAYMENT', 900.00, NOW(3) + INTERVAL 8 MINUTE, 'idem-asha-001'),
 (2, 2, 1, 'CONFIRMED',       300.00, NOW(3) - INTERVAL 1 HOUR,    'idem-ravi-001');

UPDATE show_seat SET status='HELD', booking_id=1, hold_expires_at=NOW(3)+INTERVAL 8 MINUTE,
       price_charged=450.00, version=version+1
 WHERE show_id=1 AND seat_id IN (1,2);

UPDATE show_seat SET status='BOOKED', booking_id=2, price_charged=300.00, version=version+1
 WHERE show_id=1 AND seat_id=5;

INSERT INTO payment (booking_id, provider, provider_order_id, amount, status) VALUES
 (1, 'RAZORPAY', 'order_AAA111', 900.00, 'INITIATED'),
 (2, 'RAZORPAY', 'order_BBB222', 300.00, 'SUCCESS');

INSERT INTO payment_webhook_event (provider, provider_event_id, event_type, payload, status, processed_at)
VALUES ('RAZORPAY', 'evt_001', 'payment.captured',
        JSON_OBJECT('order_id','order_BBB222','amount',30000), 'PROCESSED', NOW(3));