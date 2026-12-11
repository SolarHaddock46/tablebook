FROM node:22-bookworm-slim

RUN npm install --global pnpm@9.15.0
WORKDIR /srv/tablebook

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY apps/api/package.json apps/api/
COPY packages/db/package.json packages/db/
COPY packages/shared/package.json packages/shared/
RUN pnpm --filter @tablebook/api... install --frozen-lockfile

COPY apps/api/ apps/api/
COPY packages/db/ packages/db/
COPY packages/shared/ packages/shared/
RUN mkdir -p apps/api/public/uploads

ENV NEXT_TELEMETRY_DISABLED=1
CMD ["pnpm", "--filter", "@tablebook/api", "dev"]
