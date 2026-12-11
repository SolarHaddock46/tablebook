#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
database="tablebook_migration_test_$(date +%Y%m%d%H%M%S)_$$"
createdb --host=localhost "$database"
trap 'dropdb --host=localhost --if-exists "$database"' EXIT

export DATABASE_URL="postgresql://localhost/$database"
export TEST_DATABASE_URL="$DATABASE_URL"
export AUTH_SECRET="$(openssl rand -hex 32)"

pnpm db:migrate
pnpm --filter @tablebook/shared test
pnpm --filter @tablebook/api exec vitest run --maxWorkers=1 --testTimeout=90000 --hookTimeout=90000
pnpm --filter @tablebook/api exec tsc --noEmit --incremental false
swift test --package-path apps/ios/Modules
