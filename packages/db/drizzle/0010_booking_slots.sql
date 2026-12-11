ALTER TABLE restaurants ADD COLUMN time_zone text NOT NULL DEFAULT 'Europe/Moscow';
--> statement-breakpoint
ALTER TABLE bookings ADD COLUMN starts_at timestamptz;
--> statement-breakpoint
UPDATE bookings AS b
SET starts_at = (b.date + b.time) AT TIME ZONE r.time_zone
FROM restaurants AS r WHERE r.id = b.restaurant_id;
--> statement-breakpoint
CREATE FUNCTION set_booking_start() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  SELECT (NEW.date + NEW.time) AT TIME ZONE r.time_zone
  INTO NEW.starts_at FROM restaurants AS r WHERE r.id = NEW.restaurant_id;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER booking_start BEFORE INSERT OR UPDATE OF date, time, restaurant_id ON bookings
FOR EACH ROW EXECUTE FUNCTION set_booking_start();
--> statement-breakpoint
ALTER TABLE bookings ALTER COLUMN starts_at SET NOT NULL;
--> statement-breakpoint
CREATE UNIQUE INDEX bookings_confirmed_instant
ON bookings (restaurant_id, table_id, starts_at) WHERE status = 'confirmed';
--> statement-breakpoint
CREATE INDEX bookings_guest_start ON bookings (user_id, starts_at);
--> statement-breakpoint
CREATE TABLE restaurant_tables (
  restaurant_id uuid NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
  id text NOT NULL,
  zone_ru text NOT NULL,
  zone_en text NOT NULL,
  capacity integer NOT NULL CHECK (capacity > 0),
  active boolean NOT NULL DEFAULT true,
  PRIMARY KEY (restaurant_id, id)
);
--> statement-breakpoint
CREATE FUNCTION sync_legacy_restaurant_tables() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  UPDATE restaurant_tables SET active = false WHERE restaurant_id = NEW.id;
  INSERT INTO restaurant_tables (restaurant_id, id, zone_ru, zone_en, capacity)
  SELECT DISTINCT ON (item->>'id')
    NEW.id, item->>'id', coalesce(item->>'zone_ru', ''), coalesce(item->>'zone_en', ''),
    (item->>'capacity')::int
  FROM jsonb_array_elements(NEW.tables) WITH ORDINALITY AS entry(item, position)
  WHERE nullif(item->>'id', '') IS NOT NULL AND (item->>'capacity')::int > 0
  ORDER BY item->>'id', position
  ON CONFLICT (restaurant_id, id) DO UPDATE SET
    zone_ru = excluded.zone_ru, zone_en = excluded.zone_en, capacity = excluded.capacity, active = true;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER legacy_restaurant_tables AFTER INSERT OR UPDATE OF tables ON restaurants
FOR EACH ROW EXECUTE FUNCTION sync_legacy_restaurant_tables();
--> statement-breakpoint
UPDATE restaurants SET tables = tables;
--> statement-breakpoint
INSERT INTO restaurant_tables (restaurant_id, id, zone_ru, zone_en, capacity, active)
SELECT restaurant_id, table_id, '', '', greatest(1, max(guests)), false
FROM bookings GROUP BY restaurant_id, table_id ON CONFLICT DO NOTHING;
--> statement-breakpoint
CREATE TABLE booking_commands (
  actor_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  key text NOT NULL,
  fingerprint text NOT NULL,
  result jsonb,
  PRIMARY KEY (actor_id, key)
);
