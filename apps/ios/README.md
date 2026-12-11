# ЗаСтолом для iPhone

Требования: Xcode 26.2 с компонентами iOS, iPhone с iOS 17 или новее, Docker Desktop для локального сервера. Для устройства нужен Apple Account в Xcode.

## Локальный API и почта

Из корня репозитория запустите `./deploy/mac/tablebook demo up` для проверки с [демоданными](../../README.md#демоаккаунты) или `./deploy/mac/tablebook up` для обычного окружения. Отдельный проект Docker Compose поднимет API, PostgreSQL и Mailpit и применит миграции. Для параметров iPhone выполните `./deploy/mac/tablebook demo ios-config` или `./deploy/mac/tablebook ios-config` для выбранного стека. [Руководство по запуску и управлению сервером](../../deploy/mac/README.md).

## Сборка

- **Симулятор:** откройте `TableBook.xcodeproj`, выберите схему `TableBook-Simulator`, конкретный симулятор iPhone в списке устройств и запустите приложение. При сборке через `xcodebuild` оставьте включённой подпись приложения для симулятора: она нужна для доступа к Keychain.
- **iPhone:** при необходимости задайте `API_HOST = имя-mac.local` в игнорируемом Git файле `Config/Local.xcconfig`. Схема симулятора использует `localhost` независимо от настроек устройства. Проверьте доступность API по LAN, выберите `TableBook-Device`, включите automatic signing, выберите Team и iPhone. Разрешите Developer Mode и доступ к локальной сети. Если идентификатор занят, задайте свой Bundle Identifier в Xcode. Профиль бесплатной Personal Team требует периодической переустановки приложения.

Проверка этапа: зарегистрировать гостя и владельца, подтвердить email из Mailpit, открыть интерфейсы обеих ролей, перезапустить приложение и проверить восстановление сессии. Остановить API, запустить приложение, снова поднять API и нажать «Повторить». Затем проверить сброс пароля и вход с новым паролем.

## Проверки

- `swift test --package-path apps/ios/Modules` из корня репозитория.
- XCUITest в схеме `TableBook-Simulator` проверяют переключение роли, локализацию и переход к восстановлению пароля. Эти сценарии используют отдельный Keychain и не отправляют запросы в API.
- `pnpm --filter @tablebook/api test src/lib/__tests__/mailpit.test.ts` проверяет настройки Mailpit и ссылки, используя имитацию SMTP.
- `AUTH_SECRET=<тестовый-секрет> TEST_DATABASE_URL=<отдельная-база> pnpm --filter @tablebook/api test`. Перед тестом примените миграции к тестовой базе.
- Контракт аккаунтов: `Modules/Sources/Network/openapi.json`. Swift OpenAPI Generator генерирует транспортные типы и клиент при сборке.
