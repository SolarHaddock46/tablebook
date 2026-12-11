import bcrypt from "bcryptjs";
import { eq, sql } from "drizzle-orm";
import { closeDb, getDb } from "./client";
import { recalculateRestaurantRating } from "./reviews";
import {
  bookings, restaurantBlacklist, restaurantPhotos, restaurants, restaurantSubscriptions, reviews, subscriptionPlans, users
} from "./schema/index";

type TestRestaurant = Omit<typeof restaurants.$inferInsert, "tables"> & {
  id: string;
  photos: string[];
  tables: Array<{ id: string; zone_en: string; zone_ru: string; capacity: number }>;
};

const TestRestaurants: TestRestaurant[] = [
  {
    id: "11111111-1111-1111-1111-111111111101",
    photos: ["demo-bistro", "business-plate", "center-lunch"],
    nameEn: "TableBook Demo Bistro",
    nameRu: "ЗаСтолом Бистро",
    cuisineEn: "European",
    cuisineRu: "Европейская",
    districtEn: "Center",
    districtRu: "Центр",
    priceLevel: 2,
    rating: "4.6",
    distanceKm: "0.8",
    lat: "55.755800",
    lng: "37.617600",
    tables: [
      { id: "demo-t1", zone_en: "Main Hall", zone_ru: "Основной зал", capacity: 2 },
      { id: "demo-t2", zone_en: "Window", zone_ru: "У окна", capacity: 4 },
      { id: "demo-t3", zone_en: "Terrace", zone_ru: "Терраса", capacity: 6 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111102",
    photos: ["arbat-garden"],
    nameEn: "Arbat Garden",
    nameRu: "Сад на Арбате",
    cuisineEn: "Italian",
    cuisineRu: "Итальянская",
    districtEn: "Arbat",
    districtRu: "Арбат",
    priceLevel: 3,
    rating: "4.8",
    distanceKm: "1.2",
    lat: "55.752200",
    lng: "37.591400",
    tables: [
      { id: "arb-t1", zone_en: "Main Hall", zone_ru: "Основной зал", capacity: 2 },
      { id: "arb-t2", zone_en: "Bar", zone_ru: "Барная зона", capacity: 4 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111103",
    photos: ["taganka-house"],
    nameEn: "Taganka House",
    nameRu: "Дом на Таганке",
    cuisineEn: "Georgian",
    cuisineRu: "Грузинская",
    districtEn: "Taganka",
    districtRu: "Таганка",
    priceLevel: 2,
    rating: "4.5",
    distanceKm: "2.1",
    lat: "55.741000",
    lng: "37.653000",
    tables: [
      { id: "tag-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 4 },
      { id: "tag-t2", zone_en: "Private Room", zone_ru: "Приватная комната", capacity: 6 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111104",
    photos: ["tverskaya-sushi"],
    nameEn: "Tverskaya Sushi",
    nameRu: "Суши на Тверской",
    cuisineEn: "Japanese",
    cuisineRu: "Японская",
    districtEn: "Tverskaya",
    districtRu: "Тверская",
    priceLevel: 4,
    rating: "4.7",
    distanceKm: "0.5",
    lat: "55.760100",
    lng: "37.609300",
    tables: [
      { id: "tvr-t1", zone_en: "Counter", zone_ru: "Барная стойка", capacity: 2 },
      { id: "tvr-t2", zone_en: "Main Hall", zone_ru: "Зал", capacity: 4 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111105",
    photos: ["center-lunch"],
    nameEn: "Center Lunch",
    nameRu: "Обед в центре",
    cuisineEn: "European",
    cuisineRu: "Европейская",
    districtEn: "Center",
    districtRu: "Центр",
    priceLevel: 1,
    rating: "4.2",
    distanceKm: "1.0",
    lat: "55.757000",
    lng: "37.620000",
    tables: [
      { id: "ctr-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 2 },
      { id: "ctr-t2", zone_en: "Window", zone_ru: "У окна", capacity: 4 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111106",
    photos: ["pasta-arbat"],
    nameEn: "Pasta Arbat",
    nameRu: "Паста на Арбате",
    cuisineEn: "Italian",
    cuisineRu: "Итальянская",
    districtEn: "Arbat",
    districtRu: "Арбат",
    priceLevel: 2,
    rating: "4.4",
    distanceKm: "1.5",
    lat: "55.751000",
    lng: "37.595000",
    tables: [
      { id: "pas-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 2 },
      { id: "pas-t2", zone_en: "Terrace", zone_ru: "Терраса", capacity: 4 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111107",
    photos: ["khinkali-point"],
    nameEn: "Khinkali Point",
    nameRu: "Хинкали поинт",
    cuisineEn: "Georgian",
    cuisineRu: "Грузинская",
    districtEn: "Taganka",
    districtRu: "Таганка",
    priceLevel: 1,
    rating: "4.3",
    distanceKm: "2.4",
    lat: "55.742500",
    lng: "37.655500",
    tables: [
      { id: "khi-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 4 },
      { id: "khi-t2", zone_en: "Bar", zone_ru: "Бар", capacity: 2 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111108",
    photos: ["ramen-tverskaya"],
    nameEn: "Ramen Tverskaya",
    nameRu: "Рамен Тверская",
    cuisineEn: "Japanese",
    cuisineRu: "Японская",
    districtEn: "Tverskaya",
    districtRu: "Тверская",
    priceLevel: 2,
    rating: "4.6",
    distanceKm: "0.7",
    lat: "55.761000",
    lng: "37.611000",
    tables: [
      { id: "ram-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 2 },
      { id: "ram-t2", zone_en: "Counter", zone_ru: "Стойка", capacity: 4 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111109",
    photos: ["business-plate"],
    nameEn: "Business Plate",
    nameRu: "Бизнес обед",
    cuisineEn: "European",
    cuisineRu: "Европейская",
    districtEn: "Center",
    districtRu: "Центр",
    priceLevel: 3,
    rating: "4.1",
    distanceKm: "0.9",
    lat: "55.756500",
    lng: "37.615500",
    tables: [
      { id: "biz-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 2 },
      { id: "biz-t2", zone_en: "Private Room", zone_ru: "Кабинет", capacity: 6 }
    ]
  },
  {
    id: "11111111-1111-1111-1111-111111111110",
    photos: ["arbat-garden", "pasta-arbat"],
    nameEn: "Trattoria Night",
    nameRu: "Траттория Ночь",
    cuisineEn: "Italian",
    cuisineRu: "Итальянская",
    districtEn: "Arbat",
    districtRu: "Арбат",
    priceLevel: 4,
    rating: "4.9",
    distanceKm: "1.3",
    lat: "55.750500",
    lng: "37.592500",
    tables: [
      { id: "tra-t1", zone_en: "Main Hall", zone_ru: "Зал", capacity: 2 },
      { id: "tra-t2", zone_en: "Wine Room", zone_ru: "Винный зал", capacity: 4 },
      { id: "tra-t3", zone_en: "Terrace", zone_ru: "Терраса", capacity: 6 }
    ]
  }
];

const demoBistro = TestRestaurants[0]!;
const password = "Test1234!";

async function seed() {
  const db = getDb();
  const result = await db.transaction(async (tx) => {
    await tx.execute(sql`SELECT pg_advisory_xact_lock(724761935)`);
    const [existing] = await tx.select({ id: restaurants.id }).from(restaurants)
      .where(eq(restaurants.id, demoBistro.id));
    if (existing) return null;

    const passwordHash = await bcrypt.hash(password, 10);
    const [owner, guest, secondGuest] = await tx.insert(users).values([
      { email: "demo.owner@tablebook.local", displayName: "Владелец бистро", role: "restaurant_owner", passwordHash, emailVerified: true },
      { email: "demo.user@tablebook.local", displayName: "Анна Волкова", fullName: "Анна Волкова", phone: "+79990000101", passwordHash, emailVerified: true },
      { email: "mock.user2@tablebook.local", displayName: "Иван Орлов", fullName: "Иван Орлов", phone: "+79990000102", passwordHash, emailVerified: true }
    ]).returning({ id: users.id });

    await tx.insert(restaurants).values(TestRestaurants.map(({ photos, ...restaurant }) => ({
      ...restaurant,
      ownerId: restaurant.id === demoBistro.id ? owner.id : null,
      hasAvailability: true
    })));
    await tx.insert(restaurantPhotos).values(TestRestaurants.flatMap(({ id, photos }) => photos.map((photo, index) => ({
      restaurantId: id, url: `/demo/restaurants/${photo}.jpg`, sortOrder: index, isAvatar: index === 0
    }))));

    const [trialPlan] = await tx.select({ id: subscriptionPlans.id }).from(subscriptionPlans)
      .where(eq(subscriptionPlans.name, "trial"));
    if (!trialPlan) throw new Error("Missing trial plan. Run pnpm db:migrate first.");
    const now = new Date();
    const moscowDate = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Moscow" }).format(now);
    const dateAt = (offset: number) => new Date(Date.parse(moscowDate) + offset * 86400_000).toISOString().slice(0, 10);
    const demoDate = dateAt(2);
    await tx.insert(restaurantSubscriptions).values(TestRestaurants.map(({ id }) => ({
      restaurantId: id, planId: trialPlan.id, status: "trial" as const, expiresAt: new Date(dateAt(30))
    })));

    const bistroBooking = {
      restaurantId: demoBistro.id, tableId: "demo-t1", userId: guest.id, guests: 2, source: "direct"
    };
    await tx.insert(bookings).values([
      ...demoBistro.tables.flatMap(({ id, capacity }) => ["18:00", "19:00", "20:00", "21:00"].map((time) => ({
        ...bistroBooking, tableId: id, userId: secondGuest.id, guests: capacity, date: demoDate, time, status: "confirmed" as const
      }))),
      { ...bistroBooking, date: demoDate, time: "19:30", status: "pending" },
      { ...bistroBooking, userId: secondGuest.id, date: demoDate, time: "19:30", status: "pending" },
      { ...bistroBooking, date: dateAt(3), time: "19:45", status: "confirmed" },
      { ...bistroBooking, date: dateAt(4), time: "20:00", status: "rejected", rejectionReason: "Зал закрыт на мероприятие" },
      { ...bistroBooking, date: dateAt(-1), time: "18:30", status: "completed", revenueReported: true, revenueCents: 320000 },
      { ...bistroBooking, tableId: "demo-t2", userId: secondGuest.id, date: dateAt(-4), time: "20:00",
        status: "completed", revenueReported: true, revenueCents: 510000, reviewReminderSent: true },
      { ...bistroBooking, userId: null, date: dateAt(-4), time: "20:00", status: "completed",
        isManual: true, guestName: "Телефонная бронь", guestPhone: "79990000103", manualNote: "Столик в основном зале" },
      { ...bistroBooking, date: dateAt(-3), time: "18:00", status: "cancelled", cancelledAt: now }
    ]);
    await tx.insert(reviews).values({
      restaurantId: demoBistro.id, userId: secondGuest.id, rating: 5, body: "Уютный зал и отличный сервис."
    });
    await recalculateRestaurantRating(demoBistro.id, tx);
    await tx.insert(restaurantBlacklist).values({
      restaurantId: demoBistro.id, guestName: "Демо-запись", guestPhone: "79990000199", reason: "Неявка"
    });
    return demoDate;
  });

  if (result === null) {
    console.log("Demo bistro already exists. The database was left unchanged.");
    return;
  }
  console.log(`Seeded ${TestRestaurants.length} restaurants. Bistro full at 18:00, 19:00, 20:00, 21:00 on ${result} (Europe/Moscow).`);
}

seed().catch((error: unknown) => {
  console.error(error);
  process.exitCode = 1;
}).finally(closeDb);
