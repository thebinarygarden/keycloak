FROM quay.io/keycloak/keycloak:26.4.1 AS builder
COPY themes/ /opt/keycloak/themes/
WORKDIR /opt/keycloak
RUN /opt/keycloak/bin/kc.sh build --db=postgres --health-enabled=true --metrics-enabled=true --transaction-xa-enabled=false --features-disabled=admin,admin-api

FROM quay.io/keycloak/keycloak:26.4.1
COPY --from=builder /opt/keycloak/ /opt/keycloak/
WORKDIR /opt/keycloak
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
