# Keycloak Docker Image with Configurable Admin Console
# Extends official Keycloak image with Cloud SQL support
# Build args:
#   ENABLE_ADMIN=true  - Build with admin console enabled (default)
#   ENABLE_ADMIN=false - Build with admin console disabled for production

ARG ENABLE_ADMIN=true

# Stage 1: Download Cloud SQL JDBC dependencies using Maven
FROM maven:3.9-eclipse-temurin-21-alpine AS maven-deps
WORKDIR /deps
COPY providers/pom.xml .
RUN mvn dependency:copy-dependencies -DoutputDirectory=/deps/jars -DincludeScope=runtime

# Stage 2: Build Keycloak
FROM quay.io/keycloak/keycloak:26.4.1 AS builder

# Re-declare build arg for this stage
ARG ENABLE_ADMIN=true

# Copy custom themes
COPY themes/ /opt/keycloak/themes/

# Copy Cloud SQL JDBC dependencies (socket factory + junixsocket native libs)
COPY --from=maven-deps /deps/jars/*.jar /opt/keycloak/providers/

# Set working directory
WORKDIR /opt/keycloak

# Build Keycloak for production
# KC_TRANSACTION_XA_ENABLED=false is CRITICAL for Cloud SQL socket factory to work
ENV KC_TRANSACTION_XA_ENABLED=false

RUN if [ "$ENABLE_ADMIN" = "false" ]; then \
      /opt/keycloak/bin/kc.sh build \
        --db=postgres \
        --health-enabled=true \
        --metrics-enabled=true \
        --transaction-xa-enabled=false \
        --features-disabled=admin,admin-api; \
    else \
      /opt/keycloak/bin/kc.sh build \
        --db=postgres \
        --health-enabled=true \
        --metrics-enabled=true \
        --transaction-xa-enabled=false; \
    fi

# Production stage
FROM quay.io/keycloak/keycloak:26.4.1

# Copy the built application from builder
COPY --from=builder /opt/keycloak/ /opt/keycloak/

# Set working directory
WORKDIR /opt/keycloak

# Environment variables for production
ENV KC_HEALTH_ENABLED=true
ENV KC_METRICS_ENABLED=true
ENV KC_HTTP_ENABLED=true
ENV KC_HOSTNAME_STRICT=false
ENV KC_PROXY_HEADERS=xforwarded
ENV KC_TRANSACTION_XA_ENABLED=false

# The entrypoint will be the Keycloak start command
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
