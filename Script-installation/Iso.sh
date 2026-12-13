#!/usr/bin/env bash
# =============================================================================
# isodl.sh : télécharge et vérifie l'intégrité d'ISO Linux
#
# Distributions gérées :
#
#  LINUX STABLE : versions MAJEURES uniquement (les versions de maintenance sont
#  ignorées). La majeure précédente est supprimée une fois la nouvelle
#  téléchargée ET vérifiée (somme de contrôle, puis relecture de la somme
#  enregistrée) :
#   - Debian        : 13 -> 14 (les 13.1, 13.2... sont ignorées)
#   - Fedora KDE    : 43 -> 44
#   - antiX         : 26 -> 27 (les 26.1, 26.2... sont ignorées), édition full
#   - Q4OS Trinity  : 6 -> 7 (les 6.11, 6.12... sont ignorées). ATTENTION : Q4OS
#                     ne publie que du MD5 (voir plus bas)
#   - Mageia        : 10 -> 11, Live Plasma par défaut (MAGEIA_EDITION)
#
#  LINUX ROLLING RELEASE : dernière version, l'ancienne étant supprimée après
#  vérification de la nouvelle :
#   - Arch Linux    : dernière ISO mensuelle
#   - CachyOS       : dernière ISO publiée (desktop par défaut, handheld possible)
#   - NixOS KDE     : dernière ISO Plasma du canal choisi (NIXOS_EDITION)
#   - Solus         : dernière ISO publiée, édition Plasma par défaut (SOLUS_EDITION)
#   - Tails         : dernière version stable (une Tails périmée n'est plus sûre)
#   - Void Linux    : dernière ISO live
#   - Gentoo        : dernière install-amd64-minimal
#
#  SERVEUR : versions majeures uniquement, comme pour le Linux stable :
#   - Alpine Linux  : branche 3.23 -> 3.24 (les 3.23.x suivantes sont ignorées)
#   - OpenMediaVault: 8 -> 9 (les 8.0.7, 8.1... sont ignorées)
#   - Proxmox VE    : 9 -> 10 (les 9.1, 9.2... sont ignorées)
#   - Rocky Linux   : 10 -> 11 (les 10.3, 10.4... sont ignorées), minimal par défaut
#   - TrueNAS CE    : branche 25.10 -> 27.0 (les 25.10.x suivantes sont ignorées).
#                     Branche suivie : TRUENAS_BRANCH (défaut 25.10 = « General »,
#                     recommandée ; mettre 27.0 ou auto pour la plus récente)
#
#  BSD :
#   - FreeBSD       : 15 -> 16 (les 15.1, 15.2... sont ignorées), image disc1
#   - GhostBSD      : dernière version publiée (MATE par défaut), l'ancienne est
#                     supprimée après vérification de la nouvelle
#
# Vérification : somme SHA256/SHA512 publiée par le projet (toujours) et
# signature GPG (optionnelle, VERIFY_GPG=1, nécessite les clés dans le trousseau).
#
# Planification mensuelle (cron, le 2 de chaque mois à 03h00) :
#   0 3 2 * * /chemin/vers/isodl.sh >> "$HOME/isodl.log" 2>&1
#
# Variables d'environnement (toutes optionnelles) :
#   ISO_DEST_DIR     dossier de destination            (défaut : <dossier du script>/isos)
#   DEBIAN_FLAVOR    netinst | DVD-1                   (défaut : netinst)
#   NIXOS_CHANNEL    canal NixOS, ex. nixos-26.11      (défaut : auto = dernière stable)
#   NIXOS_EDITION    plasma6 (KDE) | graphical (GNOME) | minimal (défaut : plasma6)
#   VOID_VARIANT     base | xfce                       (défaut : base)
#   CACHYOS_EDITION  desktop | handheld               (défaut : desktop)
#   ROCKY_EDITION    minimal | boot | dvd1            (défaut : minimal)
#   FREEBSD_EDITION  disc1 | bootonly | dvd1          (défaut : disc1)
#   MAGEIA_EDITION   Live-Plasma | Live-GNOME | Live-Xfce | classic (défaut : Live-Plasma)
#   GHOSTBSD_EDITION mate | xfce                      (défaut : mate)
#   TRUENAS_BRANCH   25.10 | 27.0 | auto              (défaut : 25.10)
#   TRUENAS_ISO_URL  URL directe d'une ISO TrueNAS (contourne la lecture de la page)
#   ANTIX_EDITION    full | core | base | net         (défaut : full)
#   Q4OS_EDITION     live | instcd                    (défaut : live, Trinity)
#   ALPINE_EDITION   standard | extended | virt | xen (défaut : standard)
#   SOLUS_EDITION    Plasma (=KDE) | Budgie | GNOME | Xfce (défaut : Plasma)
#   VERIFY_GPG       1 pour exiger la signature GPG    (défaut : 0)
#   DEBIAN_BASE, FEDORA_BASE, PROXMOX_BASE, SOLUS_BASE, CACHYOS_BASE,
#   TAILS_JSON, TAILS_MIRROR, TAILS_KEY_URL, TAILS_KEY_FPR,
#   ANTIX_LIST, ANTIX_DL, Q4OS_LIST, Q4OS_DL, ALPINE_BASE, OMV_LIST, OMV_DL, OMV_PAGE,
#   ROCKY_BASE, FREEBSD_BASE, MAGEIA_BASE, GHOSTBSD_BASE, TRUENAS_PAGE,
#   GENTOO_BASE, ARCH_BASE, NIXOS_BASE, VOID_BASE
#                    pour utiliser un autre miroir
# =============================================================================

set -euo pipefail

readonly PROG=${0##*/}

# Dossier du script (liens symboliques résolus) : les ISO sont rangées dans
# <dossier du script>/isos, quel que soit le répertoire courant ou cron.
_src=${BASH_SOURCE[0]}
if command -v readlink >/dev/null 2>&1; then
  _src=$(readlink -f -- "$_src" 2>/dev/null || printf '%s' "$_src")
fi
SCRIPT_DIR=$(cd -- "$(dirname -- "$_src")" && pwd -P)
unset _src

DEST_DIR=${ISO_DEST_DIR:-$SCRIPT_DIR/isos}
DEBIAN_FLAVOR=${DEBIAN_FLAVOR:-netinst}
NIXOS_CHANNEL=${NIXOS_CHANNEL:-auto}
NIXOS_EDITION=${NIXOS_EDITION:-plasma6}
VOID_VARIANT=${VOID_VARIANT:-base}
CACHYOS_EDITION=${CACHYOS_EDITION:-desktop}
ROCKY_EDITION=${ROCKY_EDITION:-minimal}
FREEBSD_EDITION=${FREEBSD_EDITION:-disc1}
MAGEIA_EDITION=${MAGEIA_EDITION:-Live-Plasma}
GHOSTBSD_EDITION=${GHOSTBSD_EDITION:-mate}
TRUENAS_BRANCH=${TRUENAS_BRANCH:-25.10}
TRUENAS_ISO_URL=${TRUENAS_ISO_URL:-}
ANTIX_EDITION=${ANTIX_EDITION:-full}
Q4OS_EDITION=${Q4OS_EDITION:-live}
ALPINE_EDITION=${ALPINE_EDITION:-standard}
SOLUS_EDITION=${SOLUS_EDITION:-Plasma}
VERIFY_GPG=${VERIFY_GPG:-0}

DEBIAN_BASE=${DEBIAN_BASE:-https://cdimage.debian.org/debian-cd/current/amd64}
FEDORA_BASE=${FEDORA_BASE:-https://dl.fedoraproject.org/pub/fedora/linux/releases}
CACHYOS_BASE=${CACHYOS_BASE:-https://mirror.cachyos.org/ISO}
ROCKY_BASE=${ROCKY_BASE:-https://dl.rockylinux.org/pub/rocky}
FREEBSD_BASE=${FREEBSD_BASE:-https://download.freebsd.org/releases/ISO-IMAGES}
MAGEIA_BASE=${MAGEIA_BASE:-https://ftp.nl.freebsd.org/os/Linux/distr/mageia/iso}
GHOSTBSD_BASE=${GHOSTBSD_BASE:-https://download.ghostbsd.org/releases/amd64}
TRUENAS_PAGE=${TRUENAS_PAGE:-https://www.truenas.com/download}
ANTIX_LIST=${ANTIX_LIST:-https://sourceforge.net/projects/antix-linux/files/Final}
ANTIX_DL=${ANTIX_DL:-https://downloads.sourceforge.net/project/antix-linux/Final}
Q4OS_LIST=${Q4OS_LIST:-https://sourceforge.net/projects/q4os/files/stable}
Q4OS_DL=${Q4OS_DL:-https://downloads.sourceforge.net/project/q4os/stable}
ALPINE_BASE=${ALPINE_BASE:-https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64}
OMV_LIST=${OMV_LIST:-https://sourceforge.net/projects/openmediavault/files/iso}
OMV_DL=${OMV_DL:-https://downloads.sourceforge.net/project/openmediavault/iso}
OMV_PAGE=${OMV_PAGE:-https://www.openmediavault.org/?page_id=77}
SOLUS_BASE=${SOLUS_BASE:-https://downloads.getsol.us/isos}
TAILS_JSON=${TAILS_JSON:-https://tails.net/install/v2/Tails/amd64/stable/latest.json}
TAILS_MIRROR=${TAILS_MIRROR:-https://download.tails.net/tails/stable}
TAILS_KEY_URL=${TAILS_KEY_URL:-https://tails.net/tails-signing.key}
TAILS_KEY_FPR=${TAILS_KEY_FPR:-A490D0F4D311A4153E2BB7CADBB802B258ACD84F}
PROXMOX_BASE=${PROXMOX_BASE:-https://enterprise.proxmox.com/iso}
GENTOO_BASE=${GENTOO_BASE:-https://distfiles.gentoo.org/releases/amd64/autobuilds}
ARCH_BASE=${ARCH_BASE:-https://geo.mirror.pkgbuild.com/iso/latest}
NIXOS_BASE=${NIXOS_BASE:-https://channels.nixos.org}
VOID_BASE=${VOID_BASE:-https://repo-default.voidlinux.org/live/current}

# Linux stable | Rolling release | Serveur | BSD
readonly ALL_DISTROS=(
  debian fedora antix q4os mageia
  arch cachyos nixos solus tails void gentoo
  alpine omv proxmox rocky truenas
  freebsd ghostbsd
)
SELECTED=("${ALL_DISTROS[@]}")
DRY_RUN=0
FORCE=0
CHECK_ONLY=0
TMP_DIR=""

# --------------------------------------------------------------------------
# Journalisation
# --------------------------------------------------------------------------
log()  { printf '%s [%-5s] %s\n' "$(date '+%F %T')" "$1" "${*:2}" >&2; }
info() { log INFO "$@"; }
warn() { log WARN "$@"; }
die()  { log ERROR "$@"; exit 1; }

usage() {
  cat <<'EOF'
Usage : isodl.sh [options]

  -d DIR     dossier de destination
             (défaut : le dossier "isos" à côté du script, ou $ISO_DEST_DIR)
  -o LISTE   distributions à traiter, séparées par des virgules
             parmi :
               stable   : debian,fedora,antix,q4os,mageia
               rolling  : arch,cachyos,nixos,solus,tails,void,gentoo
               serveur  : alpine,omv,proxmox,rocky,truenas
               bsd      : freebsd,ghostbsd
             (défaut : toutes)
  -f         force le re-téléchargement même si le fichier existe
  -n         simulation : indique ce qui serait téléchargé, sans rien faire
  -c         re-vérifie seulement les ISO déjà présentes (sommes enregistrées)
  -h         affiche cette aide

Exemples :
  isodl.sh                       # tout, dans ./isos (à côté du script)
  isodl.sh -d /data/iso -o arch,void
  VERIFY_GPG=1 isodl.sh -o debian
EOF
}

# --------------------------------------------------------------------------
# Utilitaires
# --------------------------------------------------------------------------
cleanup() { [[ -n $TMP_DIR && -d $TMP_DIR ]] && rm -rf -- "$TMP_DIR"; return 0; }

check_deps() {
  local cmd missing=()
  for cmd in curl sha256sum sha512sum md5sum awk sed grep sort tail mktemp; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if [[ $VERIFY_GPG == 1 ]]; then
    command -v gpg >/dev/null 2>&1 || missing+=(gpg)
  fi
  ((${#missing[@]} == 0)) || die "Commandes manquantes : ${missing[*]}"
}

acquire_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>"$DEST_DIR/.isodl.lock"
  flock -n 9 || die "Une autre instance de $PROG est déjà en cours."
}

# fetch URL [FICHIER] : sans FICHIER, écrit sur la sortie standard
fetch() {
  local url=$1 out=${2:-}
  if [[ -n $out ]]; then
    curl -fsSL --retry 3 --retry-delay 3 --connect-timeout 20 -o "$out" "$url"
  else
    curl -fsSL --retry 3 --retry-delay 3 --connect-timeout 20 "$url"
  fi
}

# download URL FICHIER : gros fichier, avec reprise
download() {
  local url=$1 out=$2
  local opts=(-fL --retry 5 --retry-delay 10 --connect-timeout 20 -C - -o "$out")
  if [[ -t 2 ]]; then opts+=(--progress-bar); else opts+=(-sS); fi
  curl "${opts[@]}" "$url"
}

# extract_hash FICHIER_DE_SOMMES NOM_ISO
# Comprend les formats "HASH  nom", "HASH *nom" et "SHA256 (nom) = HASH"
# (y compris au milieu d'un fichier signé en clair PGP).
extract_hash() {
  local file=$1 iso=$2 esc h
  esc=$(printf '%s' "$iso" | sed 's|[][\.*^$/+?(){}|]|\\&|g')
  h=$(sed -nE "s/^(SHA256|SHA512) \(${esc}\) = ([0-9a-fA-F]{32,128})\r?\$/\2/p" "$file" | sed -n '1p')
  if [[ -z $h ]]; then
    h=$(sed -nE "s/^([0-9a-fA-F]{32}|[0-9a-fA-F]{64}|[0-9a-fA-F]{128}) [ *]${esc}\r?\$/\1/p" "$file" | sed -n '1p')
  fi
  printf '%s' "${h,,}"
}

# verify_file FICHIER HASH : 32 caractères = MD5, 64 = SHA256, 128 = SHA512
verify_file() {
  local file=$1 expected=$2 tool actual
  case ${#expected} in
    32)  tool=md5sum ;;
    64)  tool=sha256sum ;;
    128) tool=sha512sum ;;
    *)   return 1 ;;
  esac
  actual=$("$tool" "$file" | awk '{print $1}')
  [[ $actual == "$expected" ]]
}

gpg_verify() { gpg --batch --no-tty --verify "$@" >/dev/null 2>&1; }

# process_iso DOSSIER NOM URL HASH [URL_SIGNATURE_DETACHEE] [NOM_FINAL]
# NOM_FINAL : nom sous lequel l'ISO est enregistrée (renommage), sinon NOM.
# HASH vide = pas de somme publiée : la signature GPG devient alors obligatoire.
process_iso() {
  local dir=$1 iso=$2 url=$3 hash=$4 sig_url=${5:-} as=${6:-$2}
  local final=$dir/$as part=$dir/$as.part gpg_only=0 algo=""
  case ${#hash} in 32) algo=MD5 ;; 64) algo=SHA256 ;; 128) algo=SHA512 ;; esac

  mkdir -p "$dir"

  if [[ -z $hash ]]; then
    gpg_only=1
    [[ -n $sig_url ]] || die "$iso : ni somme ni signature disponibles, vérification impossible"
    command -v gpg >/dev/null 2>&1 || die "$iso : pas de somme publiée, gpg est requis pour vérifier la signature"
  fi

  if [[ -f $final ]] && ((! FORCE)); then
    if ((gpg_only)); then
      if fetch "$sig_url" "$TMP_DIR/$iso.sig" 2>/dev/null && gpg_verify "$TMP_DIR/$iso.sig" "$final"; then
        info "$iso : déjà présente et signature valide"
        return 0
      fi
    elif verify_file "$final" "$hash"; then
      info "$iso : déjà présente et valide"
      return 0
    fi
    if [[ $as == "$iso" ]]; then
      warn "$iso : présente mais invalide, elle sera re-téléchargée"
      rm -f -- "$final"
    fi
    # ISO renommée : le fichier en place est l'ancienne version, conservée jusqu'à
    # ce que la nouvelle soit vérifiée (le mv final la remplace d'un coup).
  fi

  if ((DRY_RUN)); then
    info "[simulation] télécharger $url"
    return 0
  fi

  info "Téléchargement de $iso"
  download "$url" "$part"

  if ((gpg_only)); then
    info "Aucune somme publiée : vérification de la signature GPG (obligatoire)"
    fetch "$sig_url" "$TMP_DIR/$iso.sig" || { rm -f -- "$part"; die "Signature introuvable : $sig_url"; }
    gpg_verify "$TMP_DIR/$iso.sig" "$part" || { rm -f -- "$part"; die "$iso : signature GPG invalide (clé de signature importée ?)"; }
    hash=$(sha256sum "$part" | awk '{print $1}')
    algo=SHA256
  else
    [[ -n $algo ]] || { rm -f -- "$part"; die "$iso : somme de contrôle de longueur inattendue (${#hash})"; }
    info "Vérification de la somme de contrôle ($algo)"
    if ! verify_file "$part" "$hash"; then
      rm -f -- "$part"
      die "$iso : somme de contrôle INVALIDE, fichier supprimé"
    fi
  fi

  if ((! gpg_only)) && [[ -n $sig_url ]] && ((VERIFY_GPG)); then
    info "Vérification de la signature GPG"
    fetch "$sig_url" "$TMP_DIR/$iso.sig" || die "Signature introuvable : $sig_url"
    gpg_verify "$TMP_DIR/$iso.sig" "$part" || { rm -f -- "$part"; die "$iso : signature GPG invalide (clé importée ?)"; }
  fi

  mv -f -- "$part" "$final"
  printf '%s  %s\n' "$hash" "$as" > "$final.${algo,,}"
  if [[ $algo == MD5 ]]; then
    # MD5 = contrôle de corruption seulement : on enregistre aussi un SHA256 local
    # pour que les re-vérifications futures (-c) soient plus solides.
    warn "$iso : le projet ne publie que du MD5 (détecte la corruption, pas une falsification)"
    printf '%s  %s\n' "$(sha256sum "$final" | awk '{print $1}')" "$as" > "$final.sha256"
  fi
  info "$iso : OK -> $final"
}

# prune_old DOSSIER NOM_A_GARDER : supprime les autres ISO (+ sommes) du dossier
prune_old() {
  local dir=$1 keep=$2 f name
  if ((DRY_RUN)); then return 0; fi
  shopt -s nullglob
  for f in "$dir"/*.iso "$dir"/*.iso.sha256 "$dir"/*.iso.sha512 "$dir"/*.iso.md5 "$dir"/*.iso.part; do
    name=${f##*/}
    [[ $name == "$keep"* ]] && continue
    info "Suppression de l'ancienne version : $name"
    rm -f -- "$f"
  done
}

# verify_sidecar ISO : relit la somme enregistrée à côté de l'ISO (.sha256/.sha512)
verify_sidecar() {
  local f=$1 ext sc
  for ext in sha256 sha512 md5; do
    sc=$f.$ext
    if [[ -f $sc ]]; then
      (cd "${f%/*}" && "${ext}sum" --quiet -c "${sc##*/}" >/dev/null 2>&1)
      return
    fi
  done
  return 1
}

# prune_to_current DOSSIER MOTIF : garde l'ISO la plus récente correspondant au
# motif et supprime toutes les autres (versions majeures précédentes). Ne supprime
# rien tant que l'ISO conservée n'est pas revérifiée avec sa somme enregistrée.
prune_to_current() {
  local dir=$1 pattern=$2 cur f name
  local -a found
  shopt -s nullglob extglob
  # shellcheck disable=SC2206
  found=("$dir"/$pattern)
  ((${#found[@]})) || return 0
  cur=$(printf '%s\n' "${found[@]##*/}" | sort -V | tail -n1)
  if ! verify_sidecar "$dir/$cur"; then
    warn "$cur : somme enregistrée absente ou invalide, anciennes versions conservées"
    return 0
  fi
  ((DRY_RUN)) && return 0
  # Seules les ISO correspondant au motif (et leurs sommes) sont concernées :
  # les autres fichiers du dossier ne sont jamais touchés.
  for f in "${found[@]}"; do
    name=${f##*/}
    [[ $name == "$cur" ]] && continue
    info "Suppression de l'ancienne version : $name"
    rm -f -- "$f" "$f.sha256" "$f.sha512" "$f.md5"
  done
}

# --------------------------------------------------------------------------
# Distributions : versions majeures uniquement (anciennes supprimées après coup)
# --------------------------------------------------------------------------
debian_flavor() {
  local flavor=$1 dir=$2 sub=iso-cd url sums iso hash major
  [[ $flavor == DVD-1 ]] && sub=iso-dvd
  url=$DEBIAN_BASE/$sub
  sums=$TMP_DIR/debian.SHA256SUMS

  fetch "$url/SHA256SUMS" "$sums"
  if ((VERIFY_GPG)); then
    fetch "$url/SHA256SUMS.sign" "$sums.sign"
    gpg_verify "$sums.sign" "$sums" || die "Debian : signature de SHA256SUMS invalide"
  fi

  iso=$(awk '{print $2}' "$sums" \
        | grep -E "^debian-[0-9]+(\.[0-9]+)*-amd64-${flavor}\.iso\$" \
        | sed -n '1p' || true)
  [[ -n $iso ]] || die "Debian : aucune ISO '${flavor}' trouvée dans SHA256SUMS"

  major=${iso#debian-}
  major=${major%%.*}

  if ((! FORCE)) && compgen -G "$dir/debian-${major}.*-amd64-${flavor}.iso" >/dev/null; then
    info "Debian $major (${flavor}) : déjà téléchargée (les versions de maintenance sont ignorées)"
    prune_to_current "$dir" "debian-*-amd64-${flavor}.iso"
    return 0
  fi
  info "Nouvelle version majeure de Debian (${flavor}) : $major ($iso)"

  hash=$(extract_hash "$sums" "$iso")
  [[ -n $hash ]] || die "Debian : somme introuvable pour $iso"
  process_iso "$dir" "$iso" "$url/$iso" "$hash"
  prune_to_current "$dir" "debian-*-amd64-${flavor}.iso"
}

# Debian en ligne (netinst, par défaut) : dossier debian/
sync_debian() {
  debian_flavor "$DEBIAN_FLAVOR" "$DEST_DIR/debian"
}

sync_fedora() {
  local dir=$DEST_DIR/fedora-kde major sub iso_url="" iso="" hash="" cs csfile=""
  fetch "$FEDORA_BASE/" "$TMP_DIR/fedora.releases"
  major=$(grep -oE 'href="(\./)?[0-9]+/"' "$TMP_DIR/fedora.releases" \
          | grep -oE '[0-9]+' | sort -n | tail -n1 || true)
  [[ -n $major ]] || die "Fedora : impossible de déterminer la dernière version"

  if ((! FORCE)) && compgen -G "$dir/Fedora-KDE*-${major}-*.iso" >/dev/null; then
    info "Fedora KDE $major : déjà téléchargée"
    prune_to_current "$dir" "Fedora-KDE*.iso"
    return 0
  fi
  info "Nouvelle version majeure de Fedora : $major"

  # Emplacement actuel : <release>/KDE/x86_64/iso ; ancien : Spins/x86_64/iso
  for sub in KDE/x86_64/iso Spins/x86_64/iso; do
    iso_url=$FEDORA_BASE/$major/$sub
    iso=""
    if fetch "$iso_url/" "$TMP_DIR/fedora.list" 2>/dev/null; then
      iso=$(grep -oE 'Fedora-KDE-(Desktop-)?Live[A-Za-z0-9._-]*\.iso' "$TMP_DIR/fedora.list" \
            | sort -u | sed -n '1p' || true)
      [[ -n $iso ]] && break
    fi
  done
  [[ -n $iso ]] || die "Fedora : ISO KDE introuvable pour la version $major"

  while IFS= read -r cs; do
    [[ -n $cs ]] || continue
    csfile=$TMP_DIR/$cs
    fetch "$iso_url/$cs" "$csfile" 2>/dev/null || continue
    hash=$(extract_hash "$csfile" "$iso")
    [[ -n $hash ]] && break
  done < <(grep -oE 'Fedora-[A-Za-z0-9._-]*CHECKSUM' "$TMP_DIR/fedora.list" | sort -u || true)
  [[ -n $hash ]] || die "Fedora : somme introuvable pour $iso"

  if ((VERIFY_GPG)); then
    gpg_verify "$csfile" || die "Fedora : signature du fichier CHECKSUM invalide"
  fi
  process_iso "$dir" "$iso" "$iso_url/$iso" "$hash"
  prune_to_current "$dir" "Fedora-KDE*.iso"
}

sync_proxmox() {
  local dir=$DEST_DIR/proxmox-ve sums=$TMP_DIR/proxmox.SHA256SUMS iso hash major
  fetch "$PROXMOX_BASE/SHA256SUMS" "$sums"

  # proxmox-ve_9.2-1.iso : on exclut les variantes (arm64...) et on prend la plus récente
  iso=$(awk '{print $2}' "$sums" | tr -d '\r*' \
        | grep -E '^proxmox-ve_[0-9]+\.[0-9]+-[0-9]+\.iso$' \
        | sort -V | tail -n1 || true)
  [[ -n $iso ]] || die "Proxmox : aucune ISO proxmox-ve_X.Y-Z.iso trouvée dans SHA256SUMS"

  major=${iso#proxmox-ve_}
  major=${major%%.*}

  if ((! FORCE)) && compgen -G "$dir/proxmox-ve_${major}.*.iso" >/dev/null; then
    info "Proxmox VE $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "proxmox-ve_*.iso"
    return 0
  fi
  info "Nouvelle version majeure de Proxmox VE : $major ($iso)"

  hash=$(extract_hash "$sums" "$iso")
  [[ -n $hash ]] || die "Proxmox : somme introuvable pour $iso"
  process_iso "$dir" "$iso" "$PROXMOX_BASE/$iso" "$hash"
  prune_to_current "$dir" "proxmox-ve_*.iso"
}

# --------------------------------------------------------------------------
# Distributions : rolling / mensuelles (ancienne version supprimée)
# --------------------------------------------------------------------------
# --------------------------------------------------------------------------
# antiX, Q4OS Trinity, Alpine, OpenMediaVault : versions majeures
# --------------------------------------------------------------------------
sync_antix() {
  local dir=$DEST_DIR/antix list=$TMP_DIR/antix.list ver major iso base sumfile=$TMP_DIR/antix.sha256 hash ed=$ANTIX_EDITION

  case $ed in full|core|base|net) ;; *) die "antiX : édition inconnue '$ed' (full, core, base ou net)" ;; esac

  fetch "$ANTIX_LIST/" "$list" || die "antiX : liste des versions inaccessible ($ANTIX_LIST/)"
  # Dossiers antiX-26/, antiX-26.1/ ... (antiX-sid et autres sont ignorés)
  ver=$(grep -oE 'antiX-[0-9]+(\.[0-9]+)*/' "$list" | tr -d '/' | sed 's/^antiX-//' | sort -uV | tail -n1 || true)
  [[ -n $ver ]] || die "antiX : aucune version trouvée sur $ANTIX_LIST"
  major=${ver%%.*}
  iso=antiX-${ver}_x64-${ed}.iso

  if ((! FORCE)) && { compgen -G "$dir/antiX-${major}_x64-${ed}.iso" >/dev/null \
                      || compgen -G "$dir/antiX-${major}.*_x64-${ed}.iso" >/dev/null; }; then
    info "antiX $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "antiX-*_x64-${ed}.iso"
    return 0
  fi
  info "Nouvelle version majeure de antiX : $major ($iso)"

  base=$ANTIX_DL/antiX-$ver
  fetch "$base/$iso.sha256" "$sumfile" || die "antiX : somme introuvable ($base/$iso.sha256)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "antiX : somme illisible pour $iso"

  process_iso "$dir" "$iso" "$base/$iso" "$hash" "$base/$iso.sig"
  prune_to_current "$dir" "antiX-*_x64-${ed}.iso"
}

sync_q4os() {
  local dir=$DEST_DIR/q4os-trinity list=$TMP_DIR/q4os.list iso major suffix sums=$TMP_DIR/q4os.md5sum hash

  case $Q4OS_EDITION in
    live)   suffix=tde ;;      # Trinity, image live
    instcd) suffix=instcd ;;   # Trinity, CD d'installation
    *) die "Q4OS : édition inconnue '$Q4OS_EDITION' (live ou instcd)" ;;
  esac

  fetch "$Q4OS_LIST/" "$list" || die "Q4OS : liste des fichiers inaccessible ($Q4OS_LIST/)"
  # q4os-6.11-x64-tde.r1.iso (64 bits uniquement, la variante Plasma n'a pas de suffixe -tde)
  iso=$(grep -oE "q4os-[0-9]+(\.[0-9]+)*-x64-${suffix}\.r[0-9]+\.iso" "$list" | sort -uV | tail -n1 || true)
  [[ -n $iso ]] || die "Q4OS : aucune ISO Trinity '$Q4OS_EDITION' (x64) trouvée sur $Q4OS_LIST"
  major=${iso#q4os-}
  major=${major%%.*}

  if ((! FORCE)) && compgen -G "$dir/q4os-${major}.*-x64-${suffix}.r*.iso" >/dev/null; then
    info "Q4OS $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "q4os-*-x64-${suffix}.r*.iso"
    return 0
  fi
  info "Nouvelle version majeure de Q4OS : $major ($iso)"

  # Q4OS ne publie que du MD5 (md5sum.txt) : ni SHA256 ni signature.
  fetch "$Q4OS_DL/md5sum.txt" "$sums" || die "Q4OS : md5sum.txt introuvable ($Q4OS_DL/md5sum.txt)"
  hash=$(extract_hash "$sums" "$iso")
  [[ -n $hash ]] || hash=$(grep -F -- "$iso" "$sums" | grep -oE '\b[0-9a-fA-F]{32}\b' | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "Q4OS : somme MD5 introuvable pour $iso"

  process_iso "$dir" "$iso" "$Q4OS_DL/$iso" "$hash"
  prune_to_current "$dir" "q4os-*-x64-${suffix}.r*.iso"
}

sync_alpine() {
  local dir=$DEST_DIR/alpine ed=$ALPINE_EDITION list=$TMP_DIR/alpine.list iso ver branch sumfile=$TMP_DIR/alpine.sha256 hash

  case $ed in standard|extended|virt|xen) ;; *) die "Alpine : édition inconnue '$ed' (standard, extended, virt ou xen)" ;; esac

  fetch "$ALPINE_BASE/" "$list" || die "Alpine : liste des fichiers inaccessible ($ALPINE_BASE/)"
  # alpine-standard-3.23.0-x86_64.iso : les _rc / _alpha sont exclues
  iso=$(grep -oE "alpine-${ed}-[0-9]+\.[0-9]+\.[0-9]+-x86_64\.iso" "$list" | sort -uV | tail -n1 || true)
  [[ -n $iso ]] || die "Alpine : aucune ISO '$ed' trouvée sur $ALPINE_BASE"
  ver=${iso#alpine-"$ed"-}
  ver=${ver%-x86_64.iso}
  branch=${ver%.*}        # 3.23 : une nouvelle branche = nouvelle version majeure

  if ((! FORCE)) && compgen -G "$dir/alpine-${ed}-${branch}.*-x86_64.iso" >/dev/null; then
    info "Alpine $branch : déjà téléchargée (les versions $branch.x suivantes sont ignorées)"
    prune_to_current "$dir" "alpine-${ed}-*-x86_64.iso"
    return 0
  fi
  info "Nouvelle version majeure de Alpine : $branch ($iso)"

  fetch "$ALPINE_BASE/$iso.sha256" "$sumfile" || die "Alpine : somme introuvable ($iso.sha256)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "Alpine : somme illisible pour $iso"

  # Signature : $iso.asc (clé Alpine à importer avec VERIFY_GPG=1)
  process_iso "$dir" "$iso" "$ALPINE_BASE/$iso" "$hash" "$ALPINE_BASE/$iso.asc"
  prune_to_current "$dir" "alpine-${ed}-*-x86_64.iso"
}

sync_omv() {
  local dir=$DEST_DIR/openmediavault list=$TMP_DIR/omv.list ver major iso sumfile=$TMP_DIR/omv.sha256 page flat hash=""

  fetch "$OMV_LIST/" "$list" || die "OpenMediaVault : liste des versions inaccessible ($OMV_LIST/)"
  ver=$(grep -oE 'iso/[0-9]+\.[0-9]+\.[0-9]+/' "$list" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -uV | tail -n1 || true)
  [[ -n $ver ]] || die "OpenMediaVault : aucune version trouvée sur $OMV_LIST"
  major=${ver%%.*}
  iso=openmediavault_${ver}-amd64.iso

  if ((! FORCE)) && compgen -G "$dir/openmediavault_${major}.*-amd64.iso" >/dev/null; then
    info "OpenMediaVault $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "openmediavault_*-amd64.iso"
    return 0
  fi
  info "Nouvelle version majeure de OpenMediaVault : $major ($iso)"

  # 1) fichier .sha256 à côté de l'ISO, s'il existe
  if fetch "$OMV_DL/$ver/$iso.sha256" "$sumfile" 2>/dev/null; then
    hash=$(extract_hash "$sumfile" "$iso")
    [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  fi
  # 2) sinon : somme "Stable" affichée sur la page de téléchargement du projet
  if [[ -z $hash ]]; then
    warn "OpenMediaVault : pas de fichier .sha256, lecture de la somme sur $OMV_PAGE"
    page=$TMP_DIR/omv.page
    fetch "$OMV_PAGE" "$page" || die "OpenMediaVault : page de téléchargement inaccessible"
    flat=$(sed 's/<[^>]*>/ /g' "$page" | tr '\n\r' '  ')
    hash=$(grep -oE 'Stable.{0,300}' <<< "$flat" | grep -oE '\b[0-9a-fA-F]{64}\b' | sed -n '1p' | tr 'A-F' 'a-f' || true)
  fi
  [[ -n $hash ]] || die "OpenMediaVault : somme SHA256 introuvable pour $iso"

  # Si la somme du site ne correspond pas à cette ISO, process_iso la rejette et supprime le fichier.
  process_iso "$dir" "$iso" "$OMV_DL/$ver/$iso" "$hash"
  prune_to_current "$dir" "openmediavault_*-amd64.iso"
}

# --------------------------------------------------------------------------
# Rocky Linux, Mageia, TrueNAS, FreeBSD, GhostBSD
# --------------------------------------------------------------------------
sync_rocky() {
  local dir=$DEST_DIR/rocky-linux ed=$ROCKY_EDITION list=$TMP_DIR/rocky.list major="" iso="" base="" m
  local sumfile=$TMP_DIR/rocky.CHECKSUM hash

  case $ed in boot|minimal|dvd1) ;; *) die "Rocky : édition inconnue '$ed' (minimal, boot ou dvd1)" ;; esac

  fetch "$ROCKY_BASE/" "$list" || die "Rocky : liste des versions inaccessible ($ROCKY_BASE/)"
  # Majeures par ordre décroissant ; on prend la première qui contient une ISO publiée
  while IFS= read -r m; do
    base=$ROCKY_BASE/$m/isos/x86_64
    fetch "$base/" "$TMP_DIR/rocky.iso.list" 2>/dev/null || continue
    iso=$(grep -oE "Rocky-${m}\.[0-9]+-x86_64-${ed}\.iso" "$TMP_DIR/rocky.iso.list" | sort -uV | tail -n1 || true)
    if [[ -n $iso ]]; then major=$m; break; fi
  done < <(grep -oE 'href="(\./)?[0-9]+/"' "$list" | grep -oE '[0-9]+' | sort -rn | uniq || true)
  [[ -n $iso ]] || die "Rocky : aucune ISO '$ed' trouvée sur $ROCKY_BASE"

  if ((! FORCE)) && compgen -G "$dir/Rocky-${major}.*-x86_64-${ed}.iso" >/dev/null; then
    info "Rocky $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "Rocky-*-x86_64-${ed}.iso"
    return 0
  fi
  info "Nouvelle version majeure de Rocky Linux : $major ($iso)"

  fetch "$base/$iso.CHECKSUM" "$sumfile" || die "Rocky : fichier CHECKSUM introuvable ($iso.CHECKSUM)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "Rocky : somme introuvable pour $iso"

  # Avec VERIFY_GPG=1 : signature du fichier CHECKSUM (clé Rocky à importer au préalable)
  if ((VERIFY_GPG)); then
    fetch "$base/$iso.CHECKSUM.asc" "$sumfile.asc" || die "Rocky : signature introuvable ($iso.CHECKSUM.asc)"
    gpg_verify "$sumfile.asc" "$sumfile" || die "Rocky : signature du fichier CHECKSUM invalide (clé importée ?)"
  fi
  process_iso "$dir" "$iso" "$base/$iso" "$hash"
  prune_to_current "$dir" "Rocky-*-x86_64-${ed}.iso"
}

sync_mageia() {
  local dir=$DEST_DIR/mageia ed=$MAGEIA_EDITION list=$TMP_DIR/mageia.list ver="" sub="" iso="" url="" v
  local want sumfile=$TMP_DIR/mageia.sum hash="" ext pat

  case $ed in Live-Plasma|Live-GNOME|Live-Xfce|classic) ;; *) die "Mageia : édition inconnue '$ed' (Live-Plasma, Live-GNOME, Live-Xfce ou classic)" ;; esac

  fetch "$MAGEIA_BASE/" "$list" || die "Mageia : liste des versions inaccessible ($MAGEIA_BASE/)"
  # Versions numériques décroissantes (cauldron ignoré) ; les dossiers de pré-versions
  # (alpha/beta/rc) ne portent pas le nom final et sont donc écartés.
  while IFS= read -r v; do
    if [[ $ed == classic ]]; then want=Mageia-$v-x86_64; else want=Mageia-$v-$ed-x86_64; fi
    fetch "$MAGEIA_BASE/$v/" "$TMP_DIR/mageia.ver.list" 2>/dev/null || continue
    if grep -qF "href=\"$want/\"" "$TMP_DIR/mageia.ver.list" || grep -qF "href=\"./$want/\"" "$TMP_DIR/mageia.ver.list"; then
      ver=$v; sub=$want; break
    fi
  done < <(grep -oE 'href="(\./)?[0-9]+/"' "$list" | grep -oE '[0-9]+' | sort -rn | uniq || true)
  [[ -n $ver ]] || die "Mageia : aucune version finale '$ed' trouvée sur $MAGEIA_BASE"

  if [[ $ed == classic ]]; then pat="Mageia-${ver}-x86_64.iso"; else pat="Mageia-${ver}-${ed}-x86_64.iso"; fi
  if ((! FORCE)) && compgen -G "$dir/$pat" >/dev/null; then
    info "Mageia $ver ($ed) : déjà téléchargée"
    if [[ $ed == classic ]]; then prune_to_current "$dir" "Mageia-+([0-9])-x86_64.iso"
    else prune_to_current "$dir" "Mageia-*-${ed}-x86_64.iso"; fi
    return 0
  fi
  info "Nouvelle version de Mageia : $ver ($ed)"

  url=$MAGEIA_BASE/$ver/$sub
  fetch "$url/" "$TMP_DIR/mageia.iso.list" || die "Mageia : dossier inaccessible ($url/)"
  iso=$pat
  grep -qF "$iso" "$TMP_DIR/mageia.iso.list" \
    || iso=$(grep -oE 'Mageia-[A-Za-z0-9._-]+\.iso' "$TMP_DIR/mageia.iso.list" | sort -u | sed -n '1p' || true)
  [[ -n $iso ]] || die "Mageia : aucune ISO dans $url/"

  for ext in sha512 md5; do
    if fetch "$url/$iso.$ext" "$sumfile" 2>/dev/null; then
      hash=$(extract_hash "$sumfile" "$iso")
      if [[ -z $hash ]]; then
        case $ext in
          sha512) hash=$(grep -oE '\b[0-9a-fA-F]{128}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true) ;;
          md5)    hash=$(grep -oE '\b[0-9a-fA-F]{32}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true) ;;
        esac
      fi
      [[ -n $hash ]] && break
    fi
  done
  [[ -n $hash ]] || die "Mageia : somme (.sha512 / .md5) introuvable pour $iso"

  process_iso "$dir" "$iso" "$url/$iso" "$hash"
  if [[ $ed == classic ]]; then prune_to_current "$dir" "Mageia-+([0-9])-x86_64.iso"
  else prune_to_current "$dir" "Mageia-*-${ed}-x86_64.iso"; fi
}

sync_truenas() {
  local dir=$DEST_DIR/truenas page=$TMP_DIR/truenas.page url="" iso ver branch best="" bestv="" u v b
  local sumfile=$TMP_DIR/truenas.sha256 hash

  if [[ -n $TRUENAS_ISO_URL ]]; then
    url=$TRUENAS_ISO_URL
  else
    fetch "$TRUENAS_PAGE" "$page" || die "TrueNAS : page de téléchargement inaccessible ($TRUENAS_PAGE)"
    # Toutes les ISO annoncées sur la page (hôtes *.truenas.net), puis choix de la branche voulue
    while IFS= read -r u; do
      v=$(printf '%s' "${u##*/}" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)*' | sed -n '1p')
      [[ -n $v ]] || continue
      b=${v%.*}; [[ $v == *.*.* ]] || b=$v
      if [[ $TRUENAS_BRANCH != auto && $b != "$TRUENAS_BRANCH" ]]; then continue; fi
      if [[ -z $bestv || $(printf '%s\n%s\n' "$bestv" "$v" | sort -V | tail -n1) == "$v" ]]; then best=$u; bestv=$v; fi
    done < <(grep -oE 'https://[A-Za-z0-9.-]+\.truenas\.net/[A-Za-z0-9._/+-]+\.iso' "$page" | sort -u || true)
    url=$best
    [[ -n $url ]] || die "TrueNAS : aucune ISO de la branche '$TRUENAS_BRANCH' sur $TRUENAS_PAGE (TRUENAS_BRANCH=auto, ou TRUENAS_ISO_URL=...)"
  fi
  iso=${url##*/}
  ver=$(printf '%s' "$iso" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)*' | sed -n '1p')
  branch=${ver%.*}; [[ $ver == *.*.* ]] || branch=$ver

  if ((! FORCE)) && { compgen -G "$dir/TrueNAS-${branch}.*.iso" >/dev/null || compgen -G "$dir/TrueNAS-*-${branch}.*.iso" >/dev/null; }; then
    info "TrueNAS $branch : déjà téléchargée (les versions $branch.x suivantes sont ignorées)"
    return 0
  fi
  info "Nouvelle branche de TrueNAS : $branch ($iso)"

  fetch "$url.sha256" "$sumfile" || die "TrueNAS : fichier .sha256 introuvable ($url.sha256)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "TrueNAS : somme illisible pour $iso"

  # Signature PGP détachée : $iso.gpg (empreinte C8D6 2DEF 767C 1DB0 DFF4 E6EC 358E AA91 12CF 7946)
  process_iso "$dir" "$iso" "$url" "$hash" "$url.gpg"
  prune_old "$dir" "$iso"
}

sync_freebsd() {
  local dir=$DEST_DIR/freebsd ed=$FREEBSD_EDITION list=$TMP_DIR/freebsd.list ver="" major iso="" v sumfile=$TMP_DIR/freebsd.sum hash

  case $ed in disc1|bootonly|dvd1) ;; *) die "FreeBSD : édition inconnue '$ed' (disc1, bootonly ou dvd1)" ;; esac

  fetch "$FREEBSD_BASE/" "$list" || die "FreeBSD : liste des versions inaccessible ($FREEBSD_BASE/)"
  # Versions X.Y décroissantes : on prend la première qui a une image -RELEASE- (pas de BETA/RC)
  while IFS= read -r v; do
    fetch "$FREEBSD_BASE/$v/" "$TMP_DIR/freebsd.ver.list" 2>/dev/null || continue
    if grep -qF "FreeBSD-${v}-RELEASE-amd64-${ed}.iso" "$TMP_DIR/freebsd.ver.list"; then
      ver=$v; iso=FreeBSD-${v}-RELEASE-amd64-${ed}.iso; break
    fi
  done < <(grep -oE 'href="(\./)?[0-9]+\.[0-9]+/"' "$list" | grep -oE '[0-9]+\.[0-9]+' | sort -rV | uniq || true)
  [[ -n $iso ]] || die "FreeBSD : aucune image ${ed} -RELEASE- trouvée sur $FREEBSD_BASE"
  major=${ver%%.*}

  if ((! FORCE)) && compgen -G "$dir/FreeBSD-${major}.*-RELEASE-amd64-${ed}.iso" >/dev/null; then
    info "FreeBSD $major : déjà téléchargée (les versions $major.x suivantes sont ignorées)"
    prune_to_current "$dir" "FreeBSD-*-RELEASE-amd64-${ed}.iso"
    return 0
  fi
  info "Nouvelle version majeure de FreeBSD : $major ($iso)"

  fetch "$FREEBSD_BASE/$ver/CHECKSUM.SHA256-FreeBSD-${ver}-RELEASE-amd64" "$sumfile" \
    || die "FreeBSD : fichier CHECKSUM.SHA256 introuvable pour $ver"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || die "FreeBSD : somme introuvable pour $iso"

  # Les sommes sont signées via la page https://www.freebsd.org/releases/ (pas de signature détachée ici)
  process_iso "$dir" "$iso" "$FREEBSD_BASE/$ver/$iso" "$hash"
  prune_to_current "$dir" "FreeBSD-*-RELEASE-amd64-${ed}.iso"
}

sync_ghostbsd() {
  local dir=$DEST_DIR/ghostbsd ed=$GHOSTBSD_EDITION list=$TMP_DIR/ghostbsd.list ver iso url sumfile=$TMP_DIR/ghostbsd.sha256 hash

  case $ed in mate|xfce) ;; *) die "GhostBSD : édition inconnue '$ed' (mate ou xfce)" ;; esac

  fetch "$GHOSTBSD_BASE/" "$list" || die "GhostBSD : liste des versions inaccessible ($GHOSTBSD_BASE/)"
  # Dossiers du type 26.3.R15.1p6/ (le format du nom a varié : 26.1-R15.0p2...)
  ver=$(grep -oE 'href="(\./)?[0-9][A-Za-z0-9._-]*/"' "$list" | sed -E 's/^href="(\.\/)?//; s/\/"$//' | sort -uV | tail -n1 || true)
  [[ -n $ver ]] || die "GhostBSD : aucune version trouvée sur $GHOSTBSD_BASE"
  if [[ $ed == xfce ]]; then iso=GhostBSD-${ver}-XFCE.iso; else iso=GhostBSD-${ver}.iso; fi
  url=$GHOSTBSD_BASE/$ver

  fetch "$url/$iso.sha256" "$sumfile" || die "GhostBSD : fichier .sha256 introuvable ($url/$iso.sha256)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "GhostBSD : somme illisible pour $iso"

  process_iso "$dir" "$iso" "$url/$iso" "$hash"
  prune_old "$dir" "$iso"
}

# Clé de signature Tails : importée dans un trousseau TEMPORAIRE et acceptée
# seulement si son empreinte correspond à TAILS_KEY_FPR (vérifiez-la sur
# https://tails.net/doc/about/openpgp_keys/ ). Positionne GNUPGHOME pour la suite.
tails_keyring() {
  local home=$TMP_DIR/gnupg-tails got
  command -v gpg >/dev/null 2>&1 || die "Tails : gpg est requis pour vérifier la signature"
  mkdir -p "$home" && chmod 700 "$home"
  fetch "$TAILS_KEY_URL" "$TMP_DIR/tails-signing.key" || die "Tails : clé de signature introuvable ($TAILS_KEY_URL)"
  GNUPGHOME=$home gpg --batch --quiet --import "$TMP_DIR/tails-signing.key" 2>/dev/null \
    || die "Tails : import de la clé de signature impossible"
  got=$(GNUPGHOME=$home gpg --batch --with-colons --fingerprint 2>/dev/null \
        | awk -F: '$1 == "fpr" {print toupper($10)}')
  if ! grep -qx "${TAILS_KEY_FPR^^}" <<< "$got"; then
    die "Tails : empreinte de la clé inattendue (attendue : ${TAILS_KEY_FPR^^}). Ne pas continuer."
  fi
  export GNUPGHOME=$home
}

sync_tails() {
  local dir=$DEST_DIR/tails json=$TMP_DIR/tails.latest.json line url="" iso hash="" ver="" list base

  # Méthode 1 : latest.json (URL + SHA256), comme le fait l'installateur Tails.
  # Le fichier est mis sur une seule ligne puis découpé par objet {...}, ce qui
  # marche qu'il soit indenté ou non, et sans dépendre de jq.
  if fetch "$TAILS_JSON" "$json" 2>/dev/null; then
    line=$(tr -d '\r\n' < "$json" | tr '{}' '\n\n' \
           | grep -E '"url"[[:space:]]*:[[:space:]]*"[^"]+\.iso"' \
           | grep -E '"sha256"' | sed -n '1p' || true)
    if [[ -n $line ]]; then
      url=$(printf '%s' "$line" | sed -nE 's/.*"url"[[:space:]]*:[[:space:]]*"([^"]+\.iso)".*/\1/p')
      hash=$(printf '%s' "$line" | sed -nE 's/.*"sha256"[[:space:]]*:[[:space:]]*"([0-9a-fA-F]{64})".*/\1/p' | tr 'A-F' 'a-f')
    fi
  else
    warn "Tails : latest.json inaccessible ($TAILS_JSON)"
  fi

  # Méthode 2 (secours) : liste des versions sur le miroir (tails-amd64-X.Y/).
  # Le miroir ne publie QUE l'ISO, l'IMG et leurs .sig, sans somme : la
  # signature OpenPGP est donc obligatoire, avec la clé officielle épinglée.
  if [[ -z $url || -z $hash ]]; then
    warn "Tails : latest.json inutilisable, bascule sur le miroir (signature GPG obligatoire)"
    list=$TMP_DIR/tails.list; url=""; hash=""
    for base in "$TAILS_MIRROR" "https://mirrors.edge.kernel.org/tails/stable"; do
      base=${base%/}
      if fetch "$base/" "$list" 2>/dev/null; then
        ver=$(grep -oE 'tails-amd64-[0-9]+(\.[0-9]+)*/' "$list" | tr -d '/' | sort -uV | tail -n1 || true)
        if [[ -n $ver ]]; then url=$base/$ver/$ver.iso; break; fi
      fi
    done
    [[ -n $url ]] || die "Tails : aucune version trouvée sur le miroir ($TAILS_MIRROR)"
    tails_keyring
  elif ((VERIFY_GPG)); then
    tails_keyring
  fi
  iso=${url##*/}

  # Avec latest.json : la somme vient de tails.net (HTTPS) ; avec VERIFY_GPG=1
  # la signature .sig est vérifiée en plus.
  process_iso "$dir" "$iso" "$url" "$hash" "$url.sig"
  prune_old "$dir" "$iso"
}

sync_solus() {
  local dir=$DEST_DIR/solus list=$TMP_DIR/solus.list date iso base sumfile=$TMP_DIR/solus.sha256sum hash

  case ${SOLUS_EDITION,,} in
    plasma|kde) SOLUS_EDITION=Plasma ;;
    budgie)     SOLUS_EDITION=Budgie ;;
    gnome)      SOLUS_EDITION=GNOME ;;
    xfce)       SOLUS_EDITION=Xfce ;;
    *) die "Solus : édition inconnue '$SOLUS_EDITION' (Plasma/KDE, Budgie, GNOME ou Xfce)" ;;
  esac

  fetch "$SOLUS_BASE/" "$list"
  # Dossiers datés AAAA-MM-JJ/ ; on prend le plus récent qui contient l'édition voulue
  while IFS= read -r date; do
    iso=Solus-${SOLUS_EDITION}-Release-${date}.iso
    base=$SOLUS_BASE/$date
    if fetch "$base/$iso.sha256sum" "$sumfile" 2>/dev/null; then break; fi
    iso=""
  done < <(grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}/' "$list" | tr -d '/' | sort -ru || true)
  [[ -n $iso ]] || die "Solus : aucune ISO ${SOLUS_EDITION} trouvée sur $SOLUS_BASE"

  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "Solus : somme introuvable pour $iso"

  # Solus signe le fichier .sha256sum (et non l'ISO) : clé publique sur
  # https://downloads.getsol.us/gpg/solus-releng-pub.gpg
  if ((VERIFY_GPG)); then
    fetch "$base/$iso.sha256sum.sign" "$sumfile.sign" || die "Solus : signature introuvable"
    gpg_verify "$sumfile.sign" "$sumfile" || die "Solus : signature du fichier .sha256sum invalide (clé importée ?)"
  fi

  process_iso "$dir" "$iso" "$base/$iso" "$hash"
  prune_old "$dir" "$iso"
}

sync_cachyos() {
  local dir=$DEST_DIR/cachyos list=$TMP_DIR/cachyos.list ver iso="" base="" sumfile=$TMP_DIR/cachyos.sha256 hash

  case $CACHYOS_EDITION in
    desktop|handheld) ;;
    *) die "CachyOS : édition inconnue '$CACHYOS_EDITION' (desktop ou handheld)" ;;
  esac

  fetch "$CACHYOS_BASE/$CACHYOS_EDITION/" "$list" || die "CachyOS : liste des versions inaccessible ($CACHYOS_BASE/$CACHYOS_EDITION/)"
  # Dossiers AAMMJJ/ (ex. 260809) : on prend le plus récent qui contient l'ISO
  while IFS= read -r ver; do
    iso=cachyos-${CACHYOS_EDITION}-linux-${ver}.iso
    base=$CACHYOS_BASE/$CACHYOS_EDITION/$ver
    if fetch "$base/$iso.sha256" "$sumfile" 2>/dev/null; then break; fi
    iso=""
  done < <(grep -oE '[0-9]{6}/' "$list" | tr -d '/' | sort -ru || true)
  [[ -n $iso ]] || die "CachyOS : aucune ISO '${CACHYOS_EDITION}' trouvée sur $CACHYOS_BASE"

  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '\b[0-9a-fA-F]{64}\b' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "CachyOS : somme introuvable pour $iso"

  # Signature GPG de l'ISO (VERIFY_GPG=1). Clé : gpg --keyserver hkps://keys.openpgp.org --recv-key F3B607488DB35A47
  process_iso "$dir" "$iso" "$base/$iso" "$hash" "$base/$iso.sig"
  prune_old "$dir" "$iso"
}

sync_gentoo() {
  local dir=$DEST_DIR/gentoo list=$TMP_DIR/gentoo.latest path iso hash=""
  fetch "$GENTOO_BASE/latest-install-amd64-minimal.txt" "$list"
  path=$(grep -E '^[0-9]{8}T[0-9]{6}Z/[^ ]+\.iso ' "$list" | awk '{print $1}' | sed -n '1p' || true)
  [[ -n $path ]] || die "Gentoo : chemin de l'ISO introuvable dans latest-install-amd64-minimal.txt"
  iso=${path##*/}

  if fetch "$GENTOO_BASE/$path.sha256" "$TMP_DIR/gentoo.sha256" 2>/dev/null; then
    hash=$(extract_hash "$TMP_DIR/gentoo.sha256" "$iso")
  fi
  if [[ -z $hash ]] && fetch "$GENTOO_BASE/$path.DIGESTS" "$TMP_DIR/gentoo.DIGESTS" 2>/dev/null; then
    hash=$(extract_hash "$TMP_DIR/gentoo.DIGESTS" "$iso")
  fi
  [[ -n $hash ]] || die "Gentoo : somme introuvable pour $iso"

  process_iso "$dir" "$iso" "$GENTOO_BASE/$path" "$hash" "$GENTOO_BASE/$path.asc"
  prune_old "$dir" "$iso"
}

sync_arch() {
  local dir=$DEST_DIR/archlinux sums=$TMP_DIR/arch.sha256sums iso hash
  fetch "$ARCH_BASE/sha256sums.txt" "$sums"
  iso=$(awk '{print $2}' "$sums" \
        | grep -E '^archlinux-[0-9]{4}\.[0-9]{2}\.[0-9]{2}-x86_64\.iso$' \
        | sed -n '1p' || true)
  [[ -n $iso ]] || die "Arch : ISO datée introuvable dans sha256sums.txt"
  hash=$(extract_hash "$sums" "$iso")
  [[ -n $hash ]] || die "Arch : somme introuvable pour $iso"

  process_iso "$dir" "$iso" "$ARCH_BASE/$iso" "$hash" "$ARCH_BASE/$iso.sig"
  prune_old "$dir" "$iso"
}

# nixos_probe URL : affiche l'URL finale (fichier .iso versionné) si elle existe
nixos_probe() {
  local u=$1 f
  f=$(curl -fsSIL --retry 2 --connect-timeout 20 -o /dev/null -w '%{url_effective}' "$u" 2>/dev/null) \
    && [[ $f == *.iso* ]] && { printf '%s' "$f"; return 0; }
  # certains CDN refusent HEAD : on retente en demandant 1 octet
  f=$(curl -fsSL -r 0-0 --connect-timeout 20 -o /dev/null -w '%{url_effective}' "$u" 2>/dev/null) \
    && [[ $f == *.iso* ]] && { printf '%s' "$f"; return 0; }
  return 1
}

sync_nixos() {
  local dir=$DEST_DIR/nixos url final="" iso hash sumfile=$TMP_DIR/nixos.sha256
  local ch ed list=$TMP_DIR/nixos.channels
  local -a channels editions tried=()

  # Canal : NIXOS_CHANNEL=auto (défaut) = la stable la plus récente (nixos-26.11, ...),
  # avec repli sur les précédentes si elle n'a pas (encore) d'ISO pour l'édition voulue.
  if [[ $NIXOS_CHANNEL == auto ]]; then
    if fetch "$NIXOS_BASE/" "$list" 2>/dev/null; then
      mapfile -t channels < <(grep -oE 'nixos-[0-9]{2}\.[0-9]{2}' "$list" | sort -uV | tac | head -n 4)
    fi
    ((${#channels[@]})) || channels=(nixos-26.11 nixos-26.05 nixos-25.11 nixos-25.05)
  else
    channels=("$NIXOS_CHANNEL")
  fi
  # Édition KDE : le nom a varié selon les versions (plasma6, plasma). On ne
  # bascule JAMAIS sur une autre édition (graphical = GNOME, minimal) sans que tu le demandes.
  editions=("$NIXOS_EDITION")
  [[ $NIXOS_EDITION == plasma6 ]] && editions+=(plasma)

  for ch in "${channels[@]}"; do
    for ed in "${editions[@]}"; do
      url=$NIXOS_BASE/$ch/latest-nixos-${ed}-x86_64-linux.iso
      tried+=("$url")
      if final=$(nixos_probe "$url"); then
        info "NixOS : canal $ch, édition $ed"
        break 2
      fi
      final=""
    done
  done
  if [[ -z $final ]]; then
    warn "NixOS : adresses essayées :"
    printf '        %s\n' "${tried[@]}" >&2
    die "NixOS : aucune ISO '${NIXOS_EDITION}' trouvée (réseau, canal ou nom d'édition ?)"
  fi
  iso=${final##*/}
  iso=${iso%%\?*}

  fetch "$final.sha256" "$sumfile" || fetch "$url.sha256" "$sumfile" \
    || die "NixOS : fichier .sha256 introuvable ($final.sha256)"
  hash=$(extract_hash "$sumfile" "$iso")
  [[ -n $hash ]] || hash=$(grep -oE '^[0-9a-fA-F]{64}' "$sumfile" | sed -n '1p' | tr 'A-F' 'a-f' || true)
  [[ -n $hash ]] || die "NixOS : somme illisible pour $iso"

  process_iso "$dir" "$iso" "$final" "$hash"
  prune_old "$dir" "$iso"
}

sync_void() {
  local dir=$DEST_DIR/void sums=$TMP_DIR/void.sha256sum iso hash
  fetch "$VOID_BASE/sha256sum.txt" "$sums"
  iso=$(grep -oE "void-live-x86_64-[0-9]{8}-${VOID_VARIANT}\.iso" "$sums" \
        | sort -u | tail -n1 || true)
  [[ -n $iso ]] || die "Void : ISO '${VOID_VARIANT}' introuvable dans sha256sum.txt"
  hash=$(extract_hash "$sums" "$iso")
  [[ -n $hash ]] || die "Void : somme introuvable pour $iso"

  # Void signe sha256sum.txt avec signify/minisign (non vérifié ici).
  process_iso "$dir" "$iso" "$VOID_BASE/$iso" "$hash"
  prune_old "$dir" "$iso"
}

# --------------------------------------------------------------------------
# Re-vérification des ISO déjà présentes
# --------------------------------------------------------------------------
verify_existing() {
  local f sc ext bad=0 total=0
  shopt -s nullglob
  for f in "$DEST_DIR"/*/*.iso; do
    sc=""
    for ext in md5 sha512 sha256; do [[ -f $f.$ext ]] && sc=$f.$ext; done
    if [[ -z $sc ]]; then warn "${f##*/} : aucune somme enregistrée"; continue; fi
    total=$((total + 1))
    if (cd "${f%/*}" && "${sc##*.}sum" --quiet -c "${sc##*/}" >/dev/null 2>&1); then
      info "${f##*/} : OK"
    else
      warn "${f##*/} : CORROMPUE ou modifiée"; bad=$((bad + 1))
    fi
  done
  info "$total fichier(s) vérifié(s), $bad en erreur"
  ((bad == 0))
}

# --------------------------------------------------------------------------
# Programme principal
# --------------------------------------------------------------------------
is_known() { local d; for d in "${ALL_DISTROS[@]}"; do [[ $d == "$1" ]] && return 0; done; return 1; }

parse_args() {
  local opt d list=()
  while getopts ':d:o:fnch' opt; do
    case $opt in
      d) DEST_DIR=$OPTARG ;;
      o) IFS=, read -ra list <<< "$OPTARG"
         SELECTED=()
         for d in "${list[@]}"; do
           case $d in
             fedora-kde) d=fedora ;;
             proxmox-ve|pve) d=proxmox ;;
             soluce|soluceos|solusos|solus-os) d=solus ;;
             cachy|cachy-os) d=cachyos ;;
             rocky-linux|rockylinux) d=rocky ;;
             truenas-community|truenas-ce|true-nas|truenas-scale) d=truenas ;;
             ghost-bsd) d=ghostbsd ;;
             free-bsd) d=freebsd ;;
             antix-linux) d=antix ;;
             q4os-trinity|trinity) d=q4os ;;
             alpine-linux) d=alpine ;;
             openmediavault|omv) d=omv ;;
           esac
           is_known "$d" || die "Distribution inconnue : '$d' (voir -h)"
           SELECTED+=("$d")
         done ;;
      f) FORCE=1 ;;
      n) DRY_RUN=1 ;;
      c) CHECK_ONLY=1 ;;
      h) usage; exit 0 ;;
      :) die "L'option -$OPTARG attend une valeur" ;;
      *) usage >&2; exit 2 ;;
    esac
  done
}

main() {
  local d rc failed=() ok=()
  parse_args "$@"
  check_deps
  mkdir -p "$DEST_DIR"

  if ((CHECK_ONLY)); then verify_existing; exit $?; fi

  acquire_lock
  TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/isodl.XXXXXX")
  trap cleanup EXIT
  info "Destination : $DEST_DIR"

  for d in "${SELECTED[@]}"; do
    info "===== $d ====="
    # Sous-shell isolé : l'échec d'une distribution n'arrête pas les autres.
    set +e
    ( set -e; "sync_${d//-/_}" )
    rc=$?
    set -e
    if ((rc == 0)); then ok+=("$d"); else failed+=("$d"); warn "$d : échec (code $rc)"; fi
  done

  info "Terminé. Réussi : ${ok[*]:-aucun} | Échec : ${failed[*]:-aucun}"
  ((${#failed[@]} == 0))
}

# Permet de "sourcer" le fichier pour tester les fonctions sans rien lancer.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
