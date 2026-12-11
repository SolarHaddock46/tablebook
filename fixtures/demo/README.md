# Снимок демонстрационной базы

`tablebook.pgdump` — снимок в формате PostgreSQL custom, созданный PostgreSQL 16 из пустой базы после применения миграций и заполнения демоданными. В нём есть схема и журнал миграций. Для актуальных дат используйте `./deploy/mac/tablebook demo up` из корня проекта.

Восстановление снимка в новый экземпляр базы на локальном PostgreSQL 16:

```bash
createdb -h localhost tablebook_demo_snapshot &&
pg_restore -h localhost --exit-on-error --single-transaction --no-owner --no-acl \
  -d tablebook_demo_snapshot fixtures/demo/tablebook.pgdump
```

Для использования снимка с API задайте `DATABASE_URL` этой базы. JPEG обслуживаются из `apps/api/public/demo/restaurants/`. Даты броней в снимке относятся к декабрю 2026 года. Переносимость снимка и воспроизводимость демо проверяются отдельно через восстановление и сидер.
