# 멀티스테이지 빌드: 이미지 크기 최소화 + 보안(비루트 실행)
FROM node:24-alpine AS deps
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev

FROM node:24-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
# base 이미지 OS 패키지 최신 보안 패치 적용 (CRITICAL 완화)
RUN apk upgrade --no-cache
# 비루트 유저로 실행 (DevSecOps: 컨테이너 권한 최소화)
RUN addgroup -S app && adduser -S app -G app
COPY --from=deps /app/node_modules ./node_modules
COPY server.js ./
USER app
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s \
  CMD wget -qO- http://localhost:3000/healthz || exit 1
CMD ["node", "server.js"]
