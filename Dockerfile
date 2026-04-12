# Stage 1: Download Cloud SQL JDBC dependencies using Maven
FROM maven:3.9-eclipse-temurin-21-alpine AS maven-deps
WORKDIR /deps
COPY providers/pom.xml .
RUN mvn dependency:copy-dependencies -DoutputDirectory=/deps/jars -DincludeScope=runtime

# Stage 2: Build Keycloak
FROM quay.io/keycloak/keycloak:26.4.1 AS builder
COPY themes/ /opt/keycloak/themes/
COPY --from=maven-deps /deps/jars/*.jar /opt/keycloak/providers/
WORKDIR /opt/keycloak
ENV KC_TRANSACTION_XA_ENABLED=false
RUN /opt/keycloak/bin/kc.sh build \
    --db=postgres \
    --cache=local \
    --health-enabled=true \
    --metrics-enabled=true \
    --transaction-xa-enabled=false \
    --features-disabled=admin,admin-api,impersonation,device-flow,ciba

# Stage 3: Production
FROM quay.io/keycloak/keycloak:26.4.1
COPY --from=builder /opt/keycloak/ /opt/keycloak/
WORKDIR /opt/keycloak
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
