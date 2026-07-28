# JBoss EAP 8.1 Update 7 — domain mode (primary or secondary)
# Build: podman build -t localhost/eap8-domain:latest .
FROM registry.access.redhat.com/ubi9/openjdk-17-runtime:1.21

ARG EAP_ZIP=jboss-eap-8.1.7.zip
ARG EAP_ADMIN_USER=admin
ARG EAP_ADMIN_PASSWORD=Admin#2024
ARG EAP_APP_USER=guest
ARG EAP_APP_PASSWORD=Guest#2024

ENV JBOSS_HOME=/opt/eap \
    EAP_HOME=/opt/eap \
    LAUNCH_JBOSS_IN_BACKGROUND=true \
    EAP_ROLE=primary
# Do not set JAVA_OPTS here — domain.sh supplies Host Controller defaults.
# Managed server heap comes from domain.xml server-group JVM settings.

USER root

RUN microdnf install -y unzip hostname procps-ng && microdnf clean all

COPY ${EAP_ZIP} /tmp/eap.zip
RUN mkdir -p /opt \
    && unzip -q /tmp/eap.zip -d /opt \
    && mv /opt/jboss-eap-8.1 /opt/eap \
    && rm -f /tmp/eap.zip \
    && mkdir -p /opt/eap/domain/data /opt/eap/domain/log /opt/eap/domain/tmp \
    && chown -R 185:0 /opt/eap \
    && chmod -R g+rwX /opt/eap

COPY config/domain.xml /opt/eap/domain/configuration/domain.xml
COPY config/host-primary.xml /opt/eap/domain/configuration/host-primary.xml
COPY config/host-secondary.xml /opt/eap/domain/configuration/host-secondary.xml
COPY scripts/entrypoint.sh /opt/eap/bin/container-entrypoint.sh

RUN chmod +x /opt/eap/bin/container-entrypoint.sh \
    && /opt/eap/bin/add-user.sh \
         -u "${EAP_ADMIN_USER}" \
         -p "${EAP_ADMIN_PASSWORD}" \
         -g SuperUser \
         -dc /opt/eap/domain/configuration \
         --silent \
    && /opt/eap/bin/add-user.sh \
         -a \
         -u "${EAP_APP_USER}" \
         -p "${EAP_APP_PASSWORD}" \
         -g guest \
         -dc /opt/eap/domain/configuration \
         --silent \
    && chown -R 185:0 /opt/eap \
    && chmod -R g+rwX /opt/eap

USER 185
WORKDIR /opt/eap
EXPOSE 8080 8443 9990 7600 8009 4712 4713 57600

ENTRYPOINT ["/opt/eap/bin/container-entrypoint.sh"]
