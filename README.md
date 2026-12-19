# Nova

Relevé **CBOM** (Cyber Bill of Materials) d'une machine, hors ligne.

Un SBOM décrit un logiciel. Un système industriel est aussi fait de matériel,
de firmware, d'un système d'exploitation et d'une configuration, souvent sur
des postes isolés. Nova relève tout cela en une commande, sans connexion et
sans rien installer sur la cible, et l'écrit dans un format structuré.

Un relevé décrit **une** machine :

| Rubrique | Contenu |
| --- | --- |
| Matériel | constructeur, modèle, numéro de série, processeurs, mémoire, disques |
| Firmware | BIOS ou UEFI, microcode, mode de démarrage, Secure Boot |
| Système | distribution, version, noyau, architecture |
| Logiciels | paquets installés (dpkg, rpm, apk, pacman) |
| Réseau | interfaces avec MAC et adresses IP, ports à l'écoute et leur processus |
| Services | services systemd, mode de démarrage, état |
| Comptes | comptes locaux |
| Fichiers | SHA-256 de tous les fichiers du système |

## État

Version 0.1, premier jalon.

- Le collecteur relève **Linux** (x86 et ARM). Windows et macOS ne sont pas
  encore pris en charge : `nova collect` y répond par une erreur claire, les
  autres commandes y fonctionnent.
- Nova **ne recherche pas de vulnérabilités** : il fournit les identifiants
  (PURL, CPE) qu'un outil doté d'une base de vulnérabilités saura rapprocher.

## Construire

```bash
cargo build --release          # la commande : target/release/nova
cargo build --release -p nova-gui   # l'interface gpui, sur demande
```

Pour un binaire à livrer : `script/build-release.sh`, la même compilation avec
les chemins du poste ramenés à des préfixes fixes (voir « Build
reproductible »).

La commande n'a aucune dépendance système. L'interface s'appuie sur
[gpui](https://www.gpui.rs/) et demande ses bibliothèques (Vulkan, X11 ou
Wayland, xkbcommon).

## Utiliser

```bash
sudo nova collect --output releves --asset-id PC-000042 --site "Usine Nord"
```

écrit deux fichiers :

- `20261122_PC-000042.cbom.json` : le relevé ;
- `20261122_PC-000042.files.jsonl` : les empreintes, une ligne JSON par fichier.

Sans `sudo`, le relevé fonctionne mais signale ce qu'il n'a pas pu lire :
numéro de série, processus des autres comptes, fichiers protégés.

| Commande | Effet |
| --- | --- |
| `nova collect` | relève la machine |
| `nova collect --no-files` | relève sans les empreintes de fichiers |
| `nova collect --files-root /opt --exclude /opt/cache` | limite les empreintes à une arborescence |
| `nova collect -x` | n'entre pas dans les autres systèmes de fichiers : partages réseau, disques externes |
| `nova collect --hash-sparse` | lit aussi les fichiers creux géants |
| `nova verify RELEVE.cbom.json` | vérifie que la liste d'empreintes est celle que le relevé scelle |
| `nova export cyclonedx RELEVE.cbom.json` | exporte les composants en CycloneDX 1.6 |
| `nova schema` | affiche le schéma JSON du format |

### Durée et mémoire des empreintes

Lire tous les fichiers prend le temps que le disque met à les donner. Nova
annonce le volume à lire avant de commencer, puis la durée restante.

| Mesure sur un poste de développement | Valeur |
| --- | --- |
| Fichiers relevés | 1,8 million, 270 Go, sur un SSD SATA |
| Durée | 12 minutes |
| Mémoire maximale | 100 Mo |

La liste est écrite au fil de l'eau : la mémoire ne dépend pas du nombre de
fichiers. Trois cas à connaître :

- **Fichiers creux.** Un fichier qui annonce plus de 1 Gio de vide, comme
  `/var/log/lastlog` sur certaines machines, est listé sans empreinte au lieu
  de bloquer le relevé. `--hash-sparse` le lit quand même.
- **Partages réseau et disques externes.** Ils sont parcourus par défaut.
  `-x` les écarte, mais écarte aussi toute partition montée à part (`/boot/efi`,
  `/home` sur un autre disque, paquets snap) : le relevé nomme chaque point de
  montage laissé de côté.
- **Dossier de sortie.** La liste en cours d'écriture n'est pas relevée
  elle-même, même si le dossier de sortie est sous la racine parcourue.

L'interface fait la même chose dans une fenêtre :

```bash
nova-gui [--no-files] [--start] [DOSSIER]
```

## Garanties

- **Lecture seule** : Nova ne modifie rien sur la machine relevée, hormis les
  fichiers du relevé dans le dossier de sortie.
- **Aucune émission réseau** : rien n'est envoyé, rien n'est téléchargé.
- **Rien n'est tu** : ce que le relevé n'a pas pu lire figure dans ses
  avertissements ; un fichier illisible reste listé, sans empreinte, avec la
  raison.
- **Outils système de confiance** : les rares outils appelés (`systemctl`,
  `rpm`) sont cherchés dans les répertoires système, jamais dans `PATH`.

## Build reproductible

Les mêmes sources donnent le même exécutable, octet pour octet, quels que
soient le dossier où le dépôt est cloné et le compte qui compile.

```bash
script/build-release.sh                 # la commande, reproductible
script/build-release.sh -p nova-gui     # l'interface, reproductible
script/ci/check-reproducible-build.sh   # deux compilations, empreintes comparées
```

Ce qui le permet :

- la toolchain figée (`rust-toolchain.toml`) et le `Cargo.lock`, qui porte
  l'empreinte de chaque dépendance ;
- les chemins absolus que rustc inscrit dans le binaire, ramenés à `/nova`,
  `/cargo` et `/rustc` par `script/build-release.sh` : sans cela, le binaire
  porte le chemin de `~/.cargo` de qui l'a compilé ;
- la graine de `const-random` fixée dans `.cargo/config.toml` : sans elle,
  `ahash` (tiré par gpui) tire ses clés au hasard à chaque compilation de
  l'interface.

`script/ci/check-reproducible-build.sh` compile deux fois de zéro, sur place
puis depuis une copie des fichiers suivis dans un autre dossier, refuse deux
binaires différents et refuse un binaire qui porte un chemin du poste. La CI
le lance à chaque push pour `nova` (job « Build reproductible »), et son test
(`script/ci/tests/test-check-reproducible-build.sh`) l'éprouve sur des builds
qui dépendent du chemin, du hasard, de l'heure ou du poste.

Limites :

- le système qui compile n'est pas fixé par le dépôt : l'éditeur de liens
  vient de la machine (image `ubuntu-24.04` en CI), et une autre image peut
  donner un autre binaire ;
- `nova-gui` se vérifie à la main
  (`ARTIFACT=release/nova-gui script/ci/check-reproducible-build.sh -p nova-gui`),
  pas en CI, qui ne construit pas l'interface ;
- seul Linux est prouvé : ni Windows ni macOS ;
- les dépendances viennent de crates.io, vérifiées contre le `Cargo.lock` :
  elles ne sont pas vendorisées dans le dépôt.

## Format

Le format du relevé est décrit dans [docs/FORMAT.md](docs/FORMAT.md) et par le
schéma [schema/nova-cbom-1.schema.json](schema/nova-cbom-1.schema.json).

Le relevé Nova est la référence. L'export CycloneDX en est déduit et ne
reprend que ce que ce standard sait décrire : machine, processeurs, disques,
firmwares, système et logiciels, avec leurs PURL et CPE. La configuration
(interfaces, ports, services, comptes) et les empreintes de fichiers n'y
figurent pas.

### PURL et CPE

- Un **PURL** se calcule depuis le gestionnaire de paquets : il est exact hors
  ligne.
- Un **CPE** ne se calcule pas : ses noms sont attribués par le NVD. Nova
  reprend celui que le système déclare quand il existe ; sinon il écrit un
  CPE **candidat**, marqué comme tel, que l'outil détenteur de la base de
  vulnérabilités doit confirmer.

Dans tous les cas, l'éditeur, le produit et la version sont écrits tels que
la machine les donne : un identifiant deviné à tort ne fait perdre aucune
information.

## Avec Lunar

[Lunar](https://github.com/LunarBreez/Lunar) relève ce qui est **observé sur le
réseau** et l'exporte en matrice de flux LFMS. Nova relève ce que la machine
**déclare d'elle-même**. Le couple (MAC, IP) de chaque interface, écrit sous la
même forme canonique des deux côtés, permet de rattacher un relevé aux
conversations d'une matrice.

## Développer

```bash
cargo fmt --all --check
cargo clippy --all-targets -- -D warnings
cargo test
script/ci/tests/test-check-reproducible-build.sh
script/ci/check-reproducible-build.sh   # deux compilations release, un seul binaire
```

Le schéma versionné est vérifié par les tests ; après un changement du
format : `cargo run -- schema > schema/nova-cbom-1.schema.json`.

## Licence

AGPL-3.0-only. Voir [LICENSE](LICENSE).
