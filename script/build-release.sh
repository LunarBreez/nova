#!/usr/bin/env bash
# Compilation release de Nova, reproductible : les mêmes sources donnent le
# même binaire, octet pour octet, quels que soient le dossier où le dépôt est
# cloné et le compte qui compile. C'est la commande que rejoue
# script/ci/check-reproducible-build.sh.
#
# rustc inscrit dans le binaire les chemins absolus des sources (messages de
# panic), dont ceux des dépendances sous ~/.cargo : ils sont ramenés à des
# préfixes fixes. Le reste tient au dépôt : toolchain figée
# (rust-toolchain.toml), Cargo.lock, graine de const-random
# (.cargo/config.toml).
#
# Ce que le script ne fixe pas : le système qui compile. L'éditeur de liens
# et, pour l'interface, les bibliothèques système liées viennent de la
# machine ; la reproductibilité vaut pour une même image de build.
#
# Usage : build-release.sh [arguments de cargo build]
#   Sans argument : la commande, <CARGO_TARGET_DIR ou target>/release/nova.
#   -p nova-gui   : l'interface, .../release/nova-gui.
set -Eeuo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"

cargo_home="$(cd "${CARGO_HOME:-$HOME/.cargo}" && pwd -P)"
sysroot="$(rustc --print sysroot)"

flags=(
  "--remap-path-prefix=$root=/nova"
  "--remap-path-prefix=$cargo_home=/cargo"
  "--remap-path-prefix=$sysroot=/rustc"
)
# RUSTFLAGS sépare ses arguments par des espaces : un chemin qui en contient
# donnerait des options tronquées, et un binaire non reproductible en silence.
for flag in "${flags[@]}"; do
  [[ "$flag" != *[[:space:]]* ]] ||
    { echo "ÉCHEC : chemin avec espace, incompatible avec RUSTFLAGS : $flag" >&2; exit 1; }
done
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }${flags[*]}"

cargo build --release --locked "$@"
