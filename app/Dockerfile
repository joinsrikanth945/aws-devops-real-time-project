# syntax=docker/dockerfile:1
# Multi-stage build: Maven + JDK to build, a small JRE image to run. No local Java needed.

# ---- build ----
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN --mount=type=cache,target=/root/.m2 mvn -B -q dependency:go-offline
COPY src ./src
RUN --mount=type=cache,target=/root/.m2 mvn -B verify \
 && java -Djarmode=tools -jar target/taskflow.jar extract --layers --launcher --destination /extracted

# ---- run ----
FROM eclipse-temurin:21-jre-alpine
# Run as a normal user, never root (the image scan in chapter 9 checks this).
RUN addgroup -S app && adduser -S -G app -u 10001 app
WORKDIR /app
# Layers that change least go first, so rebuilds reuse the cached ones.
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
USER 10001
EXPOSE 8080
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"
HEALTHCHECK --interval=15s --timeout=3s --start-period=40s --retries=3 \
  CMD wget -qO- http://localhost:8080/actuator/health/readiness || exit 1
ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
