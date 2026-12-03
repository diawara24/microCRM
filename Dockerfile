FROM node:25-bookworm-slim AS frontend-build

WORKDIR /src

COPY front/package*.json ./
RUN npm ci

COPY front/ ./
ARG API_BASE_URL=http://localhost:8080
RUN sed -i "s|http://localhost:8080|${API_BASE_URL}|" src/app/config.ts \
    && npm run build

FROM eclipse-temurin:17-jdk-alpine-3.24 AS backend-build

WORKDIR /workspace

COPY back/ ./
RUN sed -i 's/\r$//' gradlew \
    && chmod +x gradlew \
    && ./gradlew --no-daemon clean bootJar

FROM caddy:2.11.9-alpine AS front

RUN addgroup -S -g 10002 caddyapp \
    && adduser -S -u 10002 -G caddyapp caddyapp \
    && mkdir -p /data /config /srv \
    && chown -R 10002:10002 /data /config /srv

COPY --from=frontend-build --chown=10002:10002 /src/dist/microcrm/browser /srv
COPY --chown=10002:10002 misc/docker/Caddyfile /etc/caddy/Caddyfile

USER 10002:10002

EXPOSE 8080

FROM eclipse-temurin:17-jre-alpine-3.24 AS back

RUN apk add --no-cache curl \
    && addgroup -S -g 10001 spring \
    && adduser -S -u 10001 -G spring spring

WORKDIR /app

COPY --from=backend-build --chown=10001:10001 /workspace/build/libs/microcrm-0.0.1-SNAPSHOT.jar /app/app.jar

USER 10001:10001

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=30s --retries=5 \
    CMD curl --fail --silent http://127.0.0.1:8080/persons || exit 1

ENTRYPOINT ["java", "-jar", "/app/app.jar"]
