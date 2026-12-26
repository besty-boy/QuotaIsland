#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/besty-boy/QuotaIsland.git"
APP_NAME="QuotaIsland"
INSTALL_DIR="/Applications"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ QuotaIsland est une application macOS uniquement."
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "❌ Swift n'est pas installé. Installez Xcode ou les Command Line Tools :"
  echo "   xcode-select --install"
  exit 1
fi

if ! command -v git >/dev/null 2>&1; then
  echo "❌ Git est requis. Installez les Command Line Tools : xcode-select --install"
  exit 1
fi

WORK_DIR=""
CLEANUP=false

# Si lancé depuis le repo déjà cloné, on l'utilise directement ; sinon on clone dans /tmp
if [[ -f "./Package.swift" && -f "./scripts/build-app.sh" ]]; then
  WORK_DIR="$(pwd)"
else
  WORK_DIR="$(mktemp -d /tmp/quotaisland-install.XXXXXX)"
  CLEANUP=true
  echo "⬇️  Téléchargement de ${APP_NAME}..."
  git clone --depth 1 "$REPO_URL" "$WORK_DIR"
fi

cleanup() {
  if [[ "$CLEANUP" == "true" && -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

cd "$WORK_DIR"
chmod +x scripts/build-app.sh
./scripts/build-app.sh

# Ferme une éventuelle ancienne instance avant remplacement
pkill -x "$APP_NAME" >/dev/null 2>&1 || true

echo "📂 Installation dans ${INSTALL_DIR}/${APP_NAME}.app..."
rm -rf "${INSTALL_DIR}/${APP_NAME}.app"
cp -R "dist/${APP_NAME}.app" "${INSTALL_DIR}/${APP_NAME}.app"
xattr -dr com.apple.quarantine "${INSTALL_DIR}/${APP_NAME}.app" >/dev/null 2>&1 || true

echo "🚀 Lancement de ${APP_NAME}..."
open "${INSTALL_DIR}/${APP_NAME}.app"

echo "✅ ${APP_NAME} est installé dans ${INSTALL_DIR}/${APP_NAME}.app et actif dans votre barre de menus !"
