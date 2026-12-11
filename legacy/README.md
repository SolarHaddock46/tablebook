# Архив Expo

- `mobile/` — приложение Expo для iOS, Android и Web.
- `api-client/` — TypeScript-клиент переходного API v1.
- `demo_script.md` — сценарий демонстрации старого интерфейса.

Архив имеет собственный workspace и lockfile. Для отдельной установки выполните
`pnpm --dir legacy install --frozen-lockfile` из корня репозитория. Архив использует
общие типы из `packages/shared` и переходный API v1 сервера. Для браузерного доступа
укажите точный адрес Expo Web в `ALLOWED_ORIGINS` API.
