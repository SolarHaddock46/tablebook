CREATE TABLE review_reminder_jobs (
  booking_id uuid PRIMARY KEY REFERENCES bookings(id) ON DELETE CASCADE,
  attempts integer NOT NULL DEFAULT 0,
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  lease_until timestamptz,
  sent_at timestamptz,
  result text
);
--> statement-breakpoint
CREATE INDEX review_reminder_jobs_ready ON review_reminder_jobs (next_attempt_at)
WHERE result IS NULL;
