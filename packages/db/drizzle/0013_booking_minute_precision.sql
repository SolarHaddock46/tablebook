CREATE OR REPLACE FUNCTION set_booking_start() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.time := date_trunc('minute', NEW.date + NEW.time)::time;
  SELECT (NEW.date + NEW.time) AT TIME ZONE r.time_zone
  INTO NEW.starts_at FROM restaurants AS r WHERE r.id = NEW.restaurant_id;
  RETURN NEW;
END $$;
