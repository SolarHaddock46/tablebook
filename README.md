# ЗаСтолом

Нативное приложение бронирования ресторанов для iPhone. Интерфейс написан на SwiftUI, сервер использует Next.js, PostgreSQL и Drizzle.

- [Приложение iOS](apps/ios/README.md)
- [Локальный сервер, почта и данные](deploy/mac/README.md)
- [Контракт мобильного API](apps/ios/Modules/Sources/Network/openapi.json)

## Демозапуск на Mac

Нужны запущенный Docker Desktop с Docker Compose и Xcode 26.2 с установленным iOS Simulator. Для первого запуска нужен интернет, чтобы загрузить Docker-образы и зависимости Swift Package Manager.

Из корня репозитория выполните:

```bash
./deploy/mac/tablebook demo up
open apps/ios/TableBook.xcodeproj
```

В Xcode выберите схему `TableBook-Simulator` и симулятор iPhone. Нажмите Run (⌘R). Приложение подключится к API на `http://localhost:3000`. Интерфейс Mailpit доступен на [localhost:8025](http://localhost:8025).

Команда поднимает отдельный проект Compose `tablebook-demo`, применяет миграции, заполняет базу при первом запуске и разрешает включать демонстрационный Premium в приложении. Бронирования рассчитываются от даты заполнения в часовом поясе Москвы. Скрипт печатает дату занятого вечера при первом запуске. Повторный запуск сохраняет изменения в базе. Команда `./deploy/mac/tablebook demo down` останавливает стек с сохранением данных.

Чтобы повторить сценарии с новыми датами после предыдущего прогона, остановите демостек и запустите `TABLEBOOK_DEMO_SUFFIX=retry ./deploy/mac/tablebook demo up`. Суффикс создаёт отдельные тома. Передавайте тот же суффикс для последующих команд этого экземпляра.

### Демоаккаунты

У всех трёх аккаунтов подтверждён email. Пароль общий — `Test1234!`.

| Роль | Email |
| --- | --- |
| Гость, Анна Волкова | `demo.user@tablebook.local` |
| Второй гость, Иван Орлов | `mock.user2@tablebook.local` |
| Владелец «ЗаСтолом Бистро» | `demo.owner@tablebook.local` |

