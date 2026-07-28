#!/usr/bin/env bash
# Build the EAP 8.1 domain image (expects a patched 8.1.7 zip in the build context)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

ZIP_NAME="${EAP_ZIP_NAME:-jboss-eap-8.1.7.zip}"
ZIP_DST="${ROOT}/${ZIP_NAME}"
# Prefer a pre-built patched zip; otherwise fall back to packaging /opt/MW/jboss/jboss-eap-8.1
ZIP_SRC="${EAP_ZIP_SRC:-}"
MW_HOME="${EAP_MW_HOME:-/opt/MW/jboss/jboss-eap-8.1}"

package_from_mw_home() {
  local src="$1"
  echo "Packaging patched EAP from ${src} -> ${ZIP_DST} ..."
  if [[ ! -f "${src}/version.txt" ]]; then
    echo "ERROR: ${src}/version.txt not found (extract + patch EAP first)" >&2
    exit 1
  fi
  local parent base
  parent="$(dirname "${src}")"
  base="$(basename "${src}")"
  (
    cd "${parent}"
    zip -qr "${ZIP_DST}.tmp" "${base}" \
      -x "${base}/jboss-eap-8.1.0.zip" \
      -x "${base}/jboss-eap-8.1.7-maven-repository.zip" \
      -x "${base}/jboss-eap-8.1.7.GA-maven-repository/*" \
      -x "${base}/domain/data/*" \
      -x "${base}/domain/log/*" \
      -x "${base}/domain/tmp/*" \
      -x "${base}/standalone/data/*" \
      -x "${base}/standalone/log/*" \
      -x "${base}/standalone/tmp/*" \
      -x "${base}/.installation/.cache/*"
  )
  mv -f "${ZIP_DST}.tmp" "${ZIP_DST}"
}

if [[ ! -f "${ZIP_DST}" ]]; then
  if [[ -n "${ZIP_SRC}" && -f "${ZIP_SRC}" ]]; then
    echo "Copying EAP zip into build context..."
    cp -f "${ZIP_SRC}" "${ZIP_DST}"
  elif [[ -d "${MW_HOME}" && -f "${MW_HOME}/version.txt" ]]; then
    package_from_mw_home "${MW_HOME}"
  else
    echo "ERROR: EAP zip not found at ${ZIP_DST}" >&2
    echo "Provide ${ZIP_NAME}, set EAP_ZIP_SRC, or patch ${MW_HOME} first." >&2
    exit 1
  fi
elif [[ -L "${ZIP_DST}" ]]; then
  echo "Materializing EAP zip (replacing symlink)..."
  cp -fL "${ZIP_DST}" "${ZIP_DST}.real"
  rm -f "${ZIP_DST}"
  mv "${ZIP_DST}.real" "${ZIP_DST}"
fi

IMAGE="${IMAGE:-localhost/eap8-domain:latest}"
echo "Building ${IMAGE} (from ${ZIP_NAME}) ..."
podman build -t "${IMAGE}" -f Containerfile --build-arg "EAP_ZIP=${ZIP_NAME}" .
echo "Done: ${IMAGE}"
