FROM nginx:1.27-alpine
# base 이미지 OS 패키지 최신 보안 패치 적용 (openssl 등 CRITICAL 완화)
RUN apk upgrade --no-cache
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY index.html /usr/share/nginx/html/index.html
EXPOSE 8080
