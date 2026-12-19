#!/usr/bin/env bash
# Test de la preuve de reproductibilité : prouve que le contrôle accepte une
# compilation déterministe et qu'il REFUSE un binaire qui dépend du chemin du
# dépôt, d'un tirage au hasard, de l'heure, qui porte un chemin du poste ou
# qui n'est pas produit. Les « compilations » sont des scripts d'une ligne
# dans un dépôt d'essai : le test ne compile pas Nova. Lancé par le job
# « Garde-fous » de la CI.
set -Eeuo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$(cd "$root/.." && pwd)/check-reproducible-build.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fail() {
  echo "ÉCHEC : $1" >&2
  exit 1
}

repo="$work/depot"
mkdir -p "$repo" "$work/dossier-de-cargo"
git -C "$repo" init -q
echo "source" >"$repo/source.txt"
# Dossier de cargo d'essai : le même pour les deux compilations, comme sur un
# vrai poste.
export CARGO_HOME="$work/dossier-de-cargo"

# Installe $1 comme corps du script de compilation du dépôt d'essai et dit si
# le contrôle accepte le résultat.
accepted() {
  {
    echo '#!/usr/bin/env bash'
    echo 'set -Eeuo pipefail'
    echo 'mkdir -p "$CARGO_TARGET_DIR/release"'
    echo 'out="$CARGO_TARGET_DIR/release/nova"'
    echo "$1"
  } >"$repo/build.sh"
  chmod +x "$repo/build.sh"
  git -C "$repo" add build.sh source.txt
  REPO_ROOT="$repo" BUILD_SCRIPT=build.sh WORK_DIR="$work/essai" "$script" >/dev/null 2>&1
}

accepted 'cat source.txt >"$out"' || fail "une compilation déterministe doit être acceptée"

accepted 'pwd >"$out"' && fail "un binaire qui porte le chemin du dépôt doit être refusé"
accepted 'echo "$CARGO_TARGET_DIR" >"$out"' && fail "un binaire qui porte son dossier de sortie doit être refusé"
accepted 'head -c 16 /dev/urandom >"$out"' && fail "un binaire tiré au hasard doit être refusé"
accepted 'cat source.txt >"$out"; date +%s%N >>"$out"' && fail "un binaire horodaté doit être refusé"
accepted ': >"$out"' && fail "un binaire vide doit être refusé"
accepted 'true' && fail "une compilation sans binaire doit être refusée"
accepted 'exit 3' && fail "une compilation en échec doit être refusée"

# Identique d'une compilation à l'autre, mais pas d'un compte à l'autre.
accepted 'echo "$CARGO_HOME/registry/src/crate/lib.rs" >"$out"' &&
  fail "un binaire qui porte le dossier de cargo doit être refusé"

# Un fichier non suivi ne passe pas dans la copie : un build qui en dépend
# n'est pas reconstructible depuis le dépôt.
echo "local" >"$repo/non-suivi.txt"
accepted 'cat non-suivi.txt >"$out"' && fail "un build qui lit un fichier non suivi doit être refusé"
rm "$repo/non-suivi.txt"

rm "$repo/build.sh"
REPO_ROOT="$repo" BUILD_SCRIPT=build.sh "$script" >/dev/null 2>&1 &&
  fail "un script de compilation absent doit être refusé"

echo "OK : le contrôle de reproductibilité accepte un build déterministe et refuse le reste."
