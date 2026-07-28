#!/usr/bin/env bash
# Extract EAP 8.1.0 and offline-update to 8.1.7 under /opt/MW/jboss/jboss-eap-8.1
set -euo pipefail
MW_DIR="${EAP_MW_HOME:-/opt/MW/jboss/jboss-eap-8.1}"
BASE_ZIP="${EAP_BASE_ZIP:-${MW_DIR}/jboss-eap-8.1.0.zip}"
REPO_ZIP="${EAP_REPO_ZIP:-${MW_DIR}/jboss-eap-8.1.7-maven-repository.zip}"

if [[ ! -f "${BASE_ZIP}" ]]; then
  echo "ERROR: base zip missing: ${BASE_ZIP}" >&2
  exit 1
fi
if [[ ! -f "${REPO_ZIP}" ]]; then
  echo "ERROR: maven-repository zip missing: ${REPO_ZIP}" >&2
  exit 1
fi

mkdir -p "${MW_DIR}"
if [[ ! -x "${MW_DIR}/bin/jboss-eap-installation-manager.sh" ]]; then
  echo "Extracting ${BASE_ZIP} ..."
  TMP="$(mktemp -d)"
  unzip -q "${BASE_ZIP}" -d "${TMP}"
  shopt -s dotglob
  mv "${TMP}/jboss-eap-8.1/"* "${MW_DIR}/"
  rmdir "${TMP}/jboss-eap-8.1" "${TMP}"
fi

REPO_DIR="${MW_DIR}/jboss-eap-8.1.7.GA-maven-repository/maven-repository"
if [[ ! -d "${REPO_DIR}" ]]; then
  echo "Extracting ${REPO_ZIP} ..."
  unzip -q "${REPO_ZIP}" -d "${MW_DIR}"
fi

echo "Current: $(cat "${MW_DIR}/version.txt")"
echo "Updating offline to 8.1.7 ..."
"${MW_DIR}/bin/jboss-eap-installation-manager.sh" update perform \
  --dir "${MW_DIR}" \
  --repositories "mrrc::file:${REPO_DIR}" \
  --offline \
  --yes

echo "Updated: $(cat "${MW_DIR}/version.txt")"
