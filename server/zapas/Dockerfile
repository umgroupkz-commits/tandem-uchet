# Образ прокси для запасного сервера: node и его модули, без кода (код монтируется из последней копии). Сборка из корня репозитория:
#   docker build -t tandem-zapas-node:1 -f server/zapas/Dockerfile .
# Пересобрать и перевезти, если изменился server/package-lock.json.
FROM node:22.23.5-alpine
WORKDIR /app/server
COPY server/package.json server/package-lock.json ./
RUN npm ci --omit=dev
USER node
CMD ["node", "proxy.mjs"]
