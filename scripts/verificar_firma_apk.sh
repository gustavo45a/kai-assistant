#!/usr/bin/env bash
# Lee con qué clave está firmado cada APK. Imprime una línea por APK:  archivo|firmante|huella SHA-256
#
# Uso:  bash scripts/verificar_firma_apk.sh app1.apk [app2.apk ...]
# Salida: 0 todo bien · 1 firma inválida o ilegible · 2 no se encontró apksigner
#
# Falla en lugar de imprimir datos vacíos: una verificación que no puede fallar da una falsa
# tranquilidad. Funciona con el formato de las versiones nuevas de apksigner
# ("V3.0 Signer: certificate DN: ...") y con el de las antiguas ("Signer #1 certificate DN: ...").
set -euo pipefail

APKSIGNER="${APKSIGNER:-$(ls -d "${ANDROID_HOME:-/nonexistent}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n1 || true)}"
if [ -z "$APKSIGNER" ] || [ ! -x "$APKSIGNER" ]; then
  echo "No se encontró apksigner (ANDROID_HOME=${ANDROID_HOME:-sin definir})." >&2
  exit 2
fi

for f in "$@"; do
  out="$("$APKSIGNER" verify --print-certs "$f" 2>&1)" || { echo "La firma de $f no es válida:" >&2; echo "$out" >&2; exit 1; }
  dn="$(printf '%s\n' "$out" | grep -m1 'certificate DN:' | sed 's/.*certificate DN: *//' || true)"
  sha="$(printf '%s\n' "$out" | grep -m1 'certificate SHA-256 digest:' | sed 's/.*digest: *//' || true)"
  if [ -z "$dn" ] || [ -z "$sha" ]; then
    echo "No pude leer la firma de $f. Esto imprimió apksigner:" >&2
    echo "$out" >&2
    exit 1
  fi
  # Mismo formato que la huella de scripts/crear_clave_firma.sh: pares de dígitos con ":" y mayúsculas.
  sha="$(printf '%s' "$sha" | sed 's/../&:/g; s/:$//' | tr 'a-f' 'A-F')"
  echo "$f|$dn|$sha"
done
