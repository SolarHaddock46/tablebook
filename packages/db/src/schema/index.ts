import { sql } from "drizzle-orm";
import {
  boolean,
  date,
  index,
  integer,
  jsonb,
  numeric,
  pgEnum,
  pgTable,
  primaryKey,
  text,
  time,
  timestamp,
  uniqueIndex,
  uuid
} from "drizzle-orm/pg-core";

export const userRoleEnum = pgEnum("user_role", ["user", "restaurant_owner", "admin"]);

export const bookingStatusEnum = pgEnum("booking_status", [
  "pending",
  "confirmed",
  "rejected",
  "cancelled",
  "completed"
]);

export const restaurantStatusEnum = pgEnum("restaurant_status", [
  "draft",
  "pending",
  "active",
  "suspended"
]);

export const subscriptionPlanTypeEnum = pgEnum("subscription_plan_type", ["trial", "premium"]);

export const subscriptionStatusEnum = pgEnum("subscription_status", [
  "trial",
  "active",
  "expired",
  "cancelled"
]);

export const users = pgTable("users", {
  id: uuid("id").primaryKey().defaultRandom(),
  email: text("email").notNull().unique(),
  passwordHash: text("password_hash").notNull(),
  role: userRoleEnum("role").notNull().default("user"),
  displayName: text("display_name"),
  fullName: text("full_name"),
  phone: text("phone"),
  locale: text("locale").notNull().default("ru"),
  emailVerified: boolean("email_verified").notNull().default(false),
  emailVerificationToken: text("email_verification_token"),
  emailVerificationExpires: timestamp("email_verification_expires", { withTimezone: true }),
  passwordResetToken: text("password_reset_token"),
  passwordResetExpires: timestamp("password_reset_expires", { withTimezone: true }),
  preferredCuisines: text("preferred_cuisines").array(),
  preferredDistricts: text("preferred_districts").array(),
  preferredPriceLevel: integer("preferred_price_level"),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const restaurants = pgTable("restaurants", {
  id: uuid("id").primaryKey().defaultRandom(),
  nameEn: text("name_en").notNull(),
  nameRu: text("name_ru").notNull(),
  cuisineEn: text("cuisine_en").notNull(),
  cuisineRu: text("cuisine_ru").notNull(),
  districtEn: text("district_en").notNull(),
  districtRu: text("district_ru").notNull(),
  priceLevel: integer("price_level").notNull(),
  rating: numeric("rating", { precision: 2, scale: 1 }).notNull().default("4.0"),
  reviewCount: integer("review_count").notNull().default(0),
  distanceKm: numeric("distance_km", { precision: 4, scale: 2 }).notNull(),
  hasAvailability: boolean("has_availability").notNull().default(false),
  premiumDemo: boolean("premium_demo").notNull().default(false),
  timeZone: text("time_zone").notNull().default("Europe/Moscow"),
  tables: jsonb("tables").notNull().default([]),
  lat: numeric("lat", { precision: 8, scale: 6 }).notNull(),
  lng: numeric("lng", { precision: 8, scale: 6 }).notNull(),
  ownerId: uuid("owner_id").references(() => users.id),
  status: restaurantStatusEnum("status").notNull().default("active"),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const bookings = pgTable(
  "bookings",
  {
    id: uuid("id").primaryKey().defaultRandom(),
    restaurantId: uuid("restaurant_id")
      .notNull()
      .references(() => restaurants.id, { onDelete: "cascade" }),
    userId: uuid("user_id").references(() => users.id),
    tableId: text("table_id").notNull(),
    date: date("date").notNull(),
    time: time("time").notNull(),
    startsAt: timestamp("starts_at", { withTimezone: true }).notNull().$defaultFn(() => new Date()),
    guests: integer("guests").notNull(),
    source: text("source").notNull(),
    status: bookingStatusEnum("status").notNull().default("pending"),
    guestName: text("guest_name"),
    guestPhone: text("guest_phone"),
    isManual: boolean("is_manual").notNull().default(false),
    manualNote: text("manual_note"),
    rejectionReason: text("rejection_reason"),
    revenueReported: boolean("revenue_reported").notNull().default(false),
    revenueCents: integer("revenue_cents").notNull().default(0),
    cancelledAt: timestamp("cancelled_at", { withTimezone: true }),
    reviewReminderSent: boolean("review_reminder_sent").notNull().default(false),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow()
  },
  (table) => [
    uniqueIndex("idx_bookings_slot")
      .on(table.restaurantId, table.tableId, table.date, table.time)
      .where(sql`${table.status} = 'confirmed'`),
    uniqueIndex("bookings_confirmed_instant").on(table.restaurantId, table.tableId, table.startsAt)
      .where(sql`${table.status} = 'confirmed'`),
    index("bookings_guest_start").on(table.userId, table.startsAt),
    index("idx_bookings_restaurant_status").on(table.restaurantId, table.status)
  ]
);


export const restaurantTables = pgTable("restaurant_tables", {
  restaurantId: uuid("restaurant_id").notNull().references(() => restaurants.id, { onDelete: "cascade" }),
  id: text("id").notNull(),
  zoneRu: text("zone_ru").notNull(),
  zoneEn: text("zone_en").notNull(),
  capacity: integer("capacity").notNull(),
  active: boolean("active").notNull().default(true)
}, (table) => [primaryKey({ columns: [table.restaurantId, table.id] })]);

export const bookingCommands = pgTable("booking_commands", {
  actorId: uuid("actor_id").notNull().references(() => users.id, { onDelete: "cascade" }),
  key: text("key").notNull(),
  fingerprint: text("fingerprint").notNull(),
  result: jsonb("result")
}, (table) => [primaryKey({ columns: [table.actorId, table.key] })]);

export const restaurantPhotos = pgTable(
  "restaurant_photos",
  {
    id: uuid("id").primaryKey().defaultRandom(),
    restaurantId: uuid("restaurant_id")
      .notNull()
      .references(() => restaurants.id, { onDelete: "cascade" }),
    url: text("url").notNull(),
    storageKey: text("storage_key"),
    isAvatar: boolean("is_avatar").notNull().default(false),
    sortOrder: integer("sort_order").notNull().default(0),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
  },
  (table) => [
    uniqueIndex("restaurant_photos_avatar_unique")
      .on(table.restaurantId)
      .where(sql`${table.isAvatar} = true`)
  ]
);

export const reviews = pgTable(
  "reviews",
  {
    id: uuid("id").primaryKey().defaultRandom(),
    restaurantId: uuid("restaurant_id")
      .notNull()
      .references(() => restaurants.id, { onDelete: "cascade" }),
    userId: uuid("user_id")
      .notNull()
      .references(() => users.id, { onDelete: "cascade" }),
    rating: integer("rating").notNull(),
    body: text("body"),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
  },
  (table) => [uniqueIndex("reviews_restaurant_user").on(table.restaurantId, table.userId)]
);

export const events = pgTable("events", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventName: text("event_name").notNull(),
  payload: jsonb("payload").notNull().default({}),
  userId: uuid("user_id").references(() => users.id),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const subscriptionsRevenue = pgTable("subscriptions_revenue", {
  month: text("month").notNull(),
  totalRevenueCents: integer("total_revenue_cents").notNull().default(0),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const subscriptionPlans = pgTable("subscription_plans", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: subscriptionPlanTypeEnum("name").notNull().unique(),
  priceCents: integer("price_cents").notNull(),
  maxBookingsMonthly: integer("max_bookings_monthly").notNull(),
  features: jsonb("features").notNull().default([]),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const restaurantSubscriptions = pgTable(
  "restaurant_subscriptions",
  {
    id: uuid("id").primaryKey().defaultRandom(),
    restaurantId: uuid("restaurant_id")
      .notNull()
      .references(() => restaurants.id, { onDelete: "cascade" }),
    planId: uuid("plan_id")
      .notNull()
      .references(() => subscriptionPlans.id),
    status: subscriptionStatusEnum("status").notNull(),
    startedAt: timestamp("started_at", { withTimezone: true }).notNull().defaultNow(),
    expiresAt: timestamp("expires_at", { withTimezone: true }),
    bookingsThisMonth: integer("bookings_this_month").notNull().default(0),
    lastResetAt: timestamp("last_reset_at", { withTimezone: true }).notNull().defaultNow(),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
  },
  (table) => [index("idx_restaurant_subscriptions_restaurant").on(table.restaurantId)]
);

export const subscriptionPayments = pgTable("subscription_payments", {
  id: uuid("id").primaryKey().defaultRandom(),
  subscriptionId: uuid("subscription_id")
    .notNull()
    .references(() => restaurantSubscriptions.id, { onDelete: "cascade" }),
  amountCents: integer("amount_cents").notNull(),
  status: text("status").notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const reviewReminderJobs = pgTable("review_reminder_jobs", {
  bookingId: uuid("booking_id").primaryKey().references(() => bookings.id, { onDelete: "cascade" }),
  attempts: integer("attempts").notNull().default(0),
  nextAttemptAt: timestamp("next_attempt_at", { withTimezone: true }).notNull().defaultNow(),
  leaseUntil: timestamp("lease_until", { withTimezone: true }),
  sentAt: timestamp("sent_at", { withTimezone: true }),
  result: text("result")
}, (table) => [
  index("review_reminder_jobs_ready").on(table.nextAttemptAt).where(sql`${table.result} IS NULL`)
]);

export const restaurantBlacklist = pgTable("restaurant_blacklist", {
  id: uuid("id").primaryKey().defaultRandom(),
  restaurantId: uuid("restaurant_id")
    .notNull()
    .references(() => restaurants.id, { onDelete: "cascade" }),
  guestPhone: text("guest_phone").notNull(),
  guestName: text("guest_name"),
  reason: text("reason"),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
});

export const subscriptionAnalytics = pgTable(
  "subscription_analytics",
  {
    id: uuid("id").primaryKey().defaultRandom(),
    restaurantId: uuid("restaurant_id")
      .notNull()
      .references(() => restaurants.id, { onDelete: "cascade" }),
    date: date("date").notNull(),
    totalBookings: integer("total_bookings").notNull().default(0),
    confirmedBookings: integer("confirmed_bookings").notNull().default(0),
    cancelledBookings: integer("cancelled_bookings").notNull().default(0),
    revenueCents: integer("revenue_cents").notNull().default(0),
    occupancyRate: numeric("occupancy_rate", { precision: 5, scale: 2 }).notNull().default("0"),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow()
  },
  (table) => [
    uniqueIndex("subscription_analytics_restaurant_date").on(table.restaurantId, table.date)
  ]
);

export type UserRow = typeof users.$inferSelect;
export type RestaurantRow = typeof restaurants.$inferSelect;
export type RestaurantPhotoRow = typeof restaurantPhotos.$inferSelect;
export type BookingRow = typeof bookings.$inferSelect;
export type ReviewRow = typeof reviews.$inferSelect;
export type SubscriptionPlanRow = typeof subscriptionPlans.$inferSelect;
export type RestaurantSubscriptionRow = typeof restaurantSubscriptions.$inferSelect;
export type SubscriptionPaymentRow = typeof subscriptionPayments.$inferSelect;
export type RestaurantBlacklistRow = typeof restaurantBlacklist.$inferSelect;
export type SubscriptionAnalyticsRow = typeof subscriptionAnalytics.$inferSelect;

export const mobileSessions = pgTable("mobile_sessions", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
  refreshHash: text("refresh_hash").notNull().unique(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull()
}, (table) => [index("mobile_sessions_user_idx").on(table.userId)]);

export const authRateLimits = pgTable("auth_rate_limits", {
  key: text("key").primaryKey(),
  attempts: integer("attempts").notNull(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull()
});
