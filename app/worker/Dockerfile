FROM node:24-alpine AS deps
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev

FROM node:24-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
# base 이미지 OS 패키지 최신 보안 패치 적용 (CRITICAL 완화)
RUN apk upgrade --no-cache
RUN addgroup -S app && adduser -S app -G app
COPY --from=deps /app/node_modules ./node_modules
COPY worker.js ./
USER app
EXPOSE 3001
CMD ["node", "worker.js"]
