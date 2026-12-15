#!/usr/bin/env bash
# Si le script est lancé avec sh/dash, on le relance avec bash
if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi
# Installe le site de téléchargement d'ISO avec Apache.
# Fonctionne sur Debian/Ubuntu (apt), Fedora/RHEL/Rocky/Alma (dnf/yum) et Arch (pacman).
# Peut être lancé depuis n'importe quel dossier.
#
# Usage :
#   sudo ./install.sh                      ISO dans ~/isos, port 80
#   sudo ./install.sh /chemin/vers/isos    ISO dans un autre dossier
#   sudo PORT=8080 ./install.sh            autre port (si le 80 est déjà pris)
#   sudo WEB_DIR=/srv/http ./install.sh    autre dossier pour le site (défaut : /var/www/html)
#
# Le script peut être relancé sans risque (mise à jour de la page ou des logos).
set -euo pipefail

SITE_NAME="iso-site"
PORT="${PORT:-80}"
WEB_DIR="${WEB_DIR:-/var/www/html}"
SELF="$(readlink -f "$0")"
SRC_DIR="$(dirname "$SELF")"

die() { echo "Erreur : $*" >&2; exit 1; }
step() { echo "==> $*"; }

[ "$(id -u)" -eq 0 ] || die "lance ce script avec sudo :  sudo $0"
case "$PORT" in ''|*[!0-9]*) die "PORT doit être un nombre (reçu : $PORT)";; esac

# --- Dossier des ISO : argument, sinon ~/isos de l'utilisateur qui a lancé sudo
if [ -n "${1:-}" ]; then
    ISO_DIR="$(realpath -m "$1")"
elif [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
    ISO_DIR="$(getent passwd "$SUDO_USER" | cut -d: -f6)/isos"
else
    die "indique le dossier des ISO :  sudo $0 /chemin/vers/isos"
fi

# --- Famille de distribution
if command -v apt-get >/dev/null 2>&1; then
    FAMILY=debian
    SERVICE=apache2
    CONF="/etc/apache2/sites-available/$SITE_NAME.conf"
    LOGS='${APACHE_LOG_DIR}'
elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    FAMILY=rhel
    SERVICE=httpd
    CONF="/etc/httpd/conf.d/$SITE_NAME.conf"
    LOGS="logs"
elif command -v pacman >/dev/null 2>&1; then
    FAMILY=arch
    SERVICE=httpd
    CONF="/etc/httpd/conf/extra/$SITE_NAME.conf"
    LOGS="/var/log/httpd"      # sur Arch, /etc/httpd/logs n'existe pas
else
    die "distribution non reconnue (apt, dnf/yum ou pacman requis). Installe Apache à la main."
fi

find_ctl() { command -v apache2ctl || command -v apachectl || command -v httpd || true; }

step "Distribution : $FAMILY | dossier des ISO : $ISO_DIR | port : $PORT"

# --- Le port est-il déjà pris par un autre serveur (nginx, conteneur Docker…) ?
ALT_PORT=8080; [ "$PORT" = "8080" ] && ALT_PORT=8081
owner="$(ss -ltnpH "sport = :$PORT" 2>/dev/null | head -n1 || true)"
if [ -n "$owner" ] && ! printf '%s' "$owner" | grep -Eq '"(apache2|httpd)"'; then
    name="$(printf '%s' "$owner" | grep -oE '"[^"]+"' | head -n1 | tr -d '"' || true)"
    die "le port $PORT est déjà utilisé par « ${name:-un autre programme} ». Libère-le (ex. sudo systemctl disable --now nginx ; ou : docker compose down) ou choisis un autre port :  sudo PORT=$ALT_PORT $0"
fi

# Installation pacman robuste : un miroir défaillant (ex. « Maximum file size exceeded »
# sur un .sig) fait échouer la transaction. On nettoie, on change de miroir et on réessaie.
arch_rotate_mirrors() {
    if command -v cachyos-rate-mirrors >/dev/null 2>&1; then
        cachyos-rate-mirrors >/dev/null 2>&1 && return 0
    fi
    if command -v reflector >/dev/null 2>&1 && [ -z "${MIRRORS_ROTATED:-}" ]; then
        cp -n /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak-iso-site 2>/dev/null || true
        reflector --latest 10 --protocol https --sort rate --save /etc/pacman.d/mirrorlist >/dev/null 2>&1 && return 0
    fi
    # Repli : le premier « Server » de chaque liste passe en dernier (le miroir fautif est écarté)
    local f first
    for f in /etc/pacman.d/mirrorlist /etc/pacman.d/cachyos-mirrorlist /etc/pacman.d/cachyos-v3-mirrorlist /etc/pacman.d/cachyos-v4-mirrorlist; do
        [ -f "$f" ] || continue
        first="$(grep -m1 -E '^Server' "$f" || true)"
        [ -n "$first" ] || continue
        cp -n "$f" "$f.bak-iso-site" 2>/dev/null || true
        sed -i '0,/^Server/{/^Server/d}' "$f"
        printf '%s\n' "$first" >> "$f"
    done
}
arch_install() {
    local pkg="$1" try
    for try in 1 2 3; do
        if [ -n "${ARCH_UPGRADE:-}" ]; then
            pacman -Syu --noconfirm --needed "$pkg" && return 0
        else
            pacman -S --noconfirm --needed "$pkg" && return 0
        fi
        echo "!! pacman a échoué (essai $try/3) : un miroir répond mal (fichier trop gros, .sig illisible…)." >&2
        rm -f /var/cache/pacman/pkg/download-* /var/cache/pacman/pkg/*.part 2>/dev/null || true
        rm -rf /var/cache/pacman/pkg/download-* 2>/dev/null || true
        [ "$try" -lt 3 ] || break
        step "Changement de miroir puis nouvel essai"
        arch_rotate_mirrors
        pacman -Sy >/dev/null 2>&1 || true
    done
    cat >&2 <<MSG
Impossible d'installer $pkg : tous les miroirs essayés échouent.
À faire à la main, puis relance ce script :
    sudo cachyos-rate-mirrors      # CachyOS   (ou : sudo reflector --latest 10 --protocol https --sort rate --save /etc/pacman.d/mirrorlist)
    sudo pacman -Syu
    sudo pacman -S $pkg
MSG
    die "installation de $pkg impossible (voir ci-dessus)."
}

# --- 1. Apache
if [ -z "$(find_ctl)" ]; then
    step "Installation d'Apache"
    case "$FAMILY" in
        debian) apt-get update -qq && apt-get install -y apache2 ;;
        rhel)   if command -v dnf >/dev/null 2>&1; then dnf install -y httpd; else yum install -y httpd; fi ;;
        arch)   arch_install apache ;;
    esac
fi
CTL="$(find_ctl)"
[ -n "$CTL" ] || die "Apache introuvable après installation."

# --- 2. Modules nécessaires (headers, alias, autoindex, dir)
case "$FAMILY" in
    debian) a2enmod -q headers alias autoindex dir ;;
    arch)   for m in headers alias autoindex dir; do
                sed -i "s/^#\(LoadModule ${m}_module\)/\1/" /etc/httpd/conf/httpd.conf
            done
            grep -q '^ServerName' /etc/httpd/conf/httpd.conf || echo 'ServerName localhost' >> /etc/httpd/conf/httpd.conf ;;
    rhel)   : ;;  # déjà chargés par défaut
esac

# --- 3. Le site
step "Copie du site dans $WEB_DIR"
mkdir -p "$WEB_DIR"
# Sauvegarde (une seule fois) d'une éventuelle page existante, ex. la page par défaut d'Apache
if [ -f "$WEB_DIR/index.html" ] && [ ! -f "$WEB_DIR/index.html.bak" ] \
   && ! grep -q "Miroir ISO Linux" "$WEB_DIR/index.html"; then
    cp "$WEB_DIR/index.html" "$WEB_DIR/index.html.bak"
fi
mkdir -p "$WEB_DIR/logos"
if [ -f "$SRC_DIR/site/index.html" ]; then
    # Un dossier site/ est présent à côté du script : il est prioritaire
    cp -r "$SRC_DIR/site/." "$WEB_DIR/"
else
    # Sinon on utilise la page embarquée à la fin de ce script
    sed '1,/^__SITE_HTML__$/d' "$SELF" > "$WEB_DIR/index.html"
fi
chmod -R a+rX "$WEB_DIR"

# --- 3b. Logos des distributions (bibliothèque simple-icons), seulement ceux qui manquent
#     Un logo déjà présent dans $WEB_DIR/logos (le tien) n'est jamais écrasé.
#     Format "nom-dans-la-page:nom(s) possible(s) dans simple-icons"
LOGO_LIST="
archlinux:archlinux
debian:debian
fedora:fedora
gentoo:gentoo
nixos:nixos
opensuse:opensuse
proxmox:proxmox
void:voidlinux,void
qubes:qubesos,qubes
tails:tails
ubuntu:ubuntu
linuxmint:linuxmint
manjaro:manjaro
kali:kalilinux,kali
alpine:alpinelinux,alpine
rocky:rockylinux,rocky
almalinux:almalinux
centos:centos
popos:popos
elementary:elementary,elementaryos
zorin:zorin,zorinos
mxlinux:mxlinux
solus:solus
cachyos:cachyos
antix:antixlinux,antix
q4os:q4os
openmediavault:openmediavault
mageia:mageia
truenas:truenas
"
LOGO_BASES="${LOGO_BASES:-https://cdn.jsdelivr.net/npm/simple-icons@latest/icons https://raw.githubusercontent.com/simple-icons/simple-icons/develop/icons}"

download() {  # download <url> <fichier>
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --max-time 20 -o "$2" "$1" 2>/dev/null
    elif command -v wget >/dev/null 2>&1; then
        wget -q -T 20 -O "$2" "$1" 2>/dev/null
    else
        return 1
    fi
}

# curl absent (Debian minimale, par exemple) : on l'installe pour pouvoir récupérer les logos
if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    step "Installation de curl"
    case "$FAMILY" in
        debian) apt-get install -y curl ca-certificates >/dev/null 2>&1 || true ;;
        rhel)   (dnf install -y curl 2>/dev/null || yum install -y curl 2>/dev/null) >/dev/null || true ;;
        arch)   pacman -S --noconfirm --needed curl >/dev/null 2>&1 || true ;;
    esac
fi

# Logos absents de simple-icons : sources officielles des projets (dépôts / sites des distributions)
#   mageia : emblème officiel (Font Logos) puis mageia.org/about/media
#   q4os   : dépôt officiel q4os/q4os-branding
#   antix  : Wikimedia Commons (File:AntiX_logo.png)
official_urls() {
    case "$1" in
        mageia) echo "https://raw.githubusercontent.com/Lukas-W/font-logos/master/vectors/mageia.svg https://www.mageia.org/g/media/logo/mageia-2013.svg" ;;
        q4os)   echo "https://raw.githubusercontent.com/q4os/q4os-branding/master/logo_q4os/q4oslogo1-singlecolor.svg https://raw.githubusercontent.com/q4os/q4os-branding/master/logo_q4os/q4oslogo1-fullcolor.svg" ;;
        antix)  echo "https://commons.wikimedia.org/wiki/Special:FilePath/AntiX_logo.png" ;;
    esac
}

step "Téléchargement des logos manquants"
logos_ok=0; logos_missing=""
for entry in $LOGO_LIST; do
    slug="${entry%%:*}"; candidates="${entry#*:}"
    if [ -s "$WEB_DIR/logos/$slug.svg" ] || [ -s "$WEB_DIR/logos/$slug.png" ]; then
        continue
    fi
    found=""
    for name in ${candidates//,/ }; do
        for base in $LOGO_BASES; do
            tmp="$WEB_DIR/logos/.$slug.tmp"
            if download "$base/$name.svg" "$tmp" && grep -q "<svg" "$tmp" 2>/dev/null; then
                mv -f "$tmp" "$WEB_DIR/logos/$slug.svg"; found=1; break 2
            fi
            rm -f "$tmp"
        done
    done
    if [ -z "$found" ]; then
        for url in $(official_urls "$slug"); do
            tmp="$WEB_DIR/logos/.$slug.tmp"
            if download "$url" "$tmp"; then
                if grep -q "<svg" "$tmp" 2>/dev/null; then
                    mv -f "$tmp" "$WEB_DIR/logos/$slug.svg"; found=1; break
                elif [ "$(head -c 4 "$tmp" 2>/dev/null | tail -c 3)" = "PNG" ]; then
                    mv -f "$tmp" "$WEB_DIR/logos/$slug.png"; found=1; break
                fi
            fi
            rm -f "$tmp"
        done
    fi
    if [ -n "$found" ]; then logos_ok=$((logos_ok + 1)); else logos_missing="$logos_missing $slug"; fi
done
chmod -R a+rX "$WEB_DIR/logos"
echo "    $logos_ok logo(s) téléchargé(s)"
[ -z "$logos_missing" ] || echo "    introuvables (une lettre s'affichera, ou copie le logo dans $WEB_DIR/logos/) :$logos_missing"

# --- 4. Dossier des ISO + permissions (Apache doit pouvoir traverser chaque dossier parent)
if [ ! -d "$ISO_DIR" ]; then
    mkdir -p "$ISO_DIR"
    [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER": "$ISO_DIR" || true
fi
chmod -R o+rX "$ISO_DIR"
parent="$(dirname "$ISO_DIR")"
while [ "$parent" != "/" ]; do
    if [ $(( 8#$(stat -c %a "$parent") & 1 )) -eq 0 ]; then
        step "Autorisation de traverser $parent"
        chmod o+x "$parent"
    fi
    parent="$(dirname "$parent")"
done

# --- 4b. Le compte du serveur web peut-il vraiment lire le dossier ? (sinon ACL, puis diagnostic)
case "$FAMILY" in debian) WEBUSER=www-data ;; rhel) WEBUSER=apache ;; arch) WEBUSER=http ;; esac
web_can() {   # web_can <dossier> : l'utilisateur du serveur web peut-il le traverser et le lire ?
    id "$WEBUSER" >/dev/null 2>&1 || return 0
    if command -v runuser >/dev/null 2>&1; then runuser -u "$WEBUSER" -- test -r "$1" -a -x "$1" 2>/dev/null
    elif command -v sudo >/dev/null 2>&1; then sudo -n -u "$WEBUSER" test -r "$1" -a -x "$1" 2>/dev/null
    else return 0; fi
}
if ! web_can "$ISO_DIR"; then
    step "L'utilisateur « $WEBUSER » ne peut pas lire $ISO_DIR : ajout d'ACL"
    if command -v setfacl >/dev/null 2>&1; then
        p="$ISO_DIR"
        while [ "$p" != "/" ]; do
            web_can "$p" || setfacl -m "u:$WEBUSER:rx" "$p" 2>/dev/null || true
            p="$(dirname "$p")"
        done
    fi
    if ! web_can "$ISO_DIR"; then
        echo "ATTENTION : « $WEBUSER » ne peut toujours pas lire $ISO_DIR. Droits du chemin :" >&2
        namei -m "$ISO_DIR" >&2 2>/dev/null || ls -ld "$ISO_DIR" >&2
        echo "Corrige le dossier marqué sans « x » pour « autres » :  sudo chmod o+x <dossier>   (ou : sudo setfacl -m u:$WEBUSER:x <dossier>)" >&2
    fi
fi

# --- 5. Configuration Apache
[ "$FAMILY" = arch ] && mkdir -p /var/log/httpd
step "Écriture de $CONF"
{
    [ "$PORT" != "80" ] && echo "Listen $PORT"
    cat <<EOF
<VirtualHost *:$PORT>
    DocumentRoot $WEB_DIR

    ErrorLog  $LOGS/$SITE_NAME-error.log
    CustomLog $LOGS/$SITE_NAME-access.log combined

    # La page web et les logos
    <Directory $WEB_DIR>
        Options -Indexes
        AllowOverride None
        Require all granted
    </Directory>

    # Les ISO : un sous-dossier par distribution
    Alias /isos/ $ISO_DIR/
    <Directory $ISO_DIR/>
        Options +Indexes -ExecCGI
        AllowOverride None
        Require all granted
        IndexOptions SuppressColumnSorting SuppressDescription SuppressHTMLPreamble

        # Force le téléchargement des .iso
        <FilesMatch "\.iso\$">
            Header set Content-Disposition "attachment"
        </FilesMatch>
    </Directory>
</VirtualHost>
EOF
} > "$CONF"

# --- 6. Activation du site
case "$FAMILY" in
    debian)
        [ "$PORT" = "80" ] && a2dissite -q 000-default 2>/dev/null || true
        a2ensite -q "$SITE_NAME" ;;
    arch)
        grep -qF "extra/$SITE_NAME.conf" /etc/httpd/conf/httpd.conf \
            || echo "Include conf/extra/$SITE_NAME.conf" >> /etc/httpd/conf/httpd.conf ;;
esac

# --- 7. SELinux (Fedora/RHEL) : autoriser Apache à lire les ISO, même dans un home
if command -v getenforce >/dev/null 2>&1 && [ "$(getenforce)" = "Enforcing" ]; then
    step "Configuration SELinux"
    chcon -R -t httpd_sys_content_t "$WEB_DIR" "$ISO_DIR" || true
    setsebool -P httpd_read_user_content 1 || true
    if [ "$PORT" != "80" ] && command -v semanage >/dev/null 2>&1; then
        semanage port -a -t http_port_t -p tcp "$PORT" 2>/dev/null \
            || semanage port -m -t http_port_t -p tcp "$PORT" || true
    fi
fi

# --- 8. Pare-feu : ouvrir le port si un pare-feu est actif
if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    step "Ouverture du port $PORT (firewalld)"
    firewall-cmd --permanent --add-port="$PORT/tcp" >/dev/null && firewall-cmd --reload >/dev/null
elif command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    step "Ouverture du port $PORT (ufw)"
    ufw allow "$PORT/tcp" >/dev/null
fi

# --- 9. Démarrage
# Certains services bloquent /home (ProtectHome) : on l'autorise pour Apache seulement
case "$(systemctl show "$SERVICE" -p ProtectHome --value 2>/dev/null || true)" in
    yes|true|tmpfs)
        step "Autorisation de /home pour $SERVICE (ProtectHome=no)"
        mkdir -p "/etc/systemd/system/$SERVICE.service.d"
        printf '[Service]\nProtectHome=no\n' > "/etc/systemd/system/$SERVICE.service.d/iso-site.conf"
        systemctl daemon-reload ;;
esac
step "Vérification de la configuration"
"$CTL" configtest
systemctl enable "$SERVICE" >/dev/null 2>&1 || true
if ! systemctl restart "$SERVICE"; then
    echo "--- Dernières lignes du journal de $SERVICE :" >&2
    journalctl -u "$SERVICE" -n 15 --no-pager >&2 2>/dev/null || true
    die "Apache n'a pas démarré (voir ci-dessus). Cause fréquente : le port $PORT est déjà pris. Essaie :  sudo PORT=$ALT_PORT $0"
fi

# --- 9b. Nettoyage : l'ancien calcul des sommes de contrôle n'est plus utilisé
if [ -f /etc/systemd/system/iso-checksums.timer ] || [ -x /usr/local/bin/iso-checksums ]; then
    step "Suppression de l'ancien service de sommes de contrôle"
    systemctl disable --now iso-checksums.timer >/dev/null 2>&1 || true
    systemctl stop iso-checksums.service >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/iso-checksums.service /etc/systemd/system/iso-checksums.timer \
          /usr/local/bin/iso-checksums
    systemctl daemon-reload >/dev/null 2>&1 || true
    if [ -n "$(find "$ISO_DIR" -type f \( -name '*.iso.sha256' -o -name '*.iso.sha512' \) -print -quit 2>/dev/null)" ]; then
        echo "    Les fichiers .sha256/.sha512 déjà créés restent dans $ISO_DIR. Pour les supprimer :"
        echo "    find '$ISO_DIR' -type f \\( -name '*.iso.sha256' -o -name '*.iso.sha512' \\) -delete"
    fi
fi

# --- 10. Auto-test (utile quand on n'a que SSH, sans navigateur sur le serveur)
if command -v curl >/dev/null 2>&1; then
    sleep 1
    for path in / /isos/; do
        code="$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$PORT$path" || true)"
        if [ "$code" = "200" ]; then
            echo "Test http://localhost:$PORT$path : OK"
        else
            echo "Test http://localhost:$PORT$path : ÉCHEC (code $code), voir les logs Apache" >&2
            for lf in /var/log/apache2/$SITE_NAME-error.log /var/log/httpd/$SITE_NAME-error.log; do
                [ -f "$lf" ] && { echo "--- $lf :" >&2; tail -n 5 "$lf" >&2; }
            done
        fi
    done
fi

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
SUFFIX=""; [ "$PORT" != "80" ] && SUFFIX=":$PORT"
echo
echo "Terminé. Ouvre : http://${IP:-<ip-du-serveur>}$SUFFIX/"
echo "ISO    : $ISO_DIR/<distribution>/fichier.iso"
echo "Logos  : $WEB_DIR/logos/  (ex. ubuntu.svg, fedora.svg ; copie-les simplement dans ce dossier)"
exit 0

__SITE_HTML__
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Miroir ISO Linux</title>
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Crect width='24' height='24' rx='4' fill='%23ebe7d8'/%3E%3Cpath fill='%2317181f' fill-rule='evenodd' transform='translate%282.4 2.4%29 scale%28.8%29' d='M12 1a11 11 0 1 0 0 22 11 11 0 1 0 0-22zM12 5a7 7 0 1 0 0 14 7 7 0 1 0 0-14zM12 6a6 6 0 1 0 0 12 6 6 0 1 0 0-12zM12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5z'/%3E%3C/svg%3E">
<style>
  :root {
    color-scheme: dark;
    /* décor : parc d'attractions abandonné + station désertée (Crow Country, Signalis…) */
    /* palette « station » : phosphore vert, éclairage malade, noir profond */
    --void: #030705;
    --fogc: #0c1a12;
    --cream: #c6e8bf;
    --dim: #5f8f66;
    --alert: #ff4b3a;        /* alertes uniquement */
    /* fenêtres des ISO : style rétro conservé */
    --paper: #ebe7d8;
    --ink: #17181f;
    --label: #f6f3e8;
    --accent: #d9482b;
    --btn: #d8d3c2;
    --btn-shade: #9f9a88;
    --mono: "Courier New", Courier, "Liberation Mono", "DejaVu Sans Mono", monospace;
    --cond: Impact, "Arial Narrow", "Liberation Sans Narrow", "Helvetica Neue", sans-serif;
  }
  * { box-sizing: border-box; }
  /* accent propre à chaque secteur (noms --red / --amber conservés) */
  body {
    --acc-rgb: 109,255,122; --red-d: #14501f; --tag: "Cabine";
    --red: rgb(var(--acc-rgb)); --amber: rgb(var(--acc-rgb));
  }
  body[data-sector="server"]  { --acc-rgb: 204,226,74; --red-d: #4d5a10; --tag: "Unité"; }
  body[data-sector="rolling"] { --acc-rgb: 96,226,208; --red-d: #10504a; --tag: "Caisse"; }
  html { background: var(--void); }
  body {
    margin: 0; min-height: 100vh; display: flow-root; color: var(--cream);
    font: 16px/1.55 var(--mono);
  }
  ::selection { background: var(--red); color: #000; }

  /* ---------- Décor : scène 3D basse résolution dessinée en JS ---------- */
  #bg {
    position: fixed; inset: 0; width: 100%; height: 100%; z-index: -3;
    object-fit: cover; image-rendering: pixelated; image-rendering: crisp-edges;
  }
  .veil {
    position: fixed; inset: 0; z-index: -2; pointer-events: none;
    background:
      repeating-conic-gradient(#00000030 0 25%, #0000 0 50%) 0 0 / 4px 4px,
      radial-gradient(ellipse at 50% 45%, #0000 12%, #000000d0 95%),
      linear-gradient(#00000018, #00000066);
  }
  .crt {
    position: fixed; inset: 0; z-index: 60; pointer-events: none;
    background: repeating-linear-gradient(to bottom, #0000 0 2px, #00000040 2px 3px);
  }
  .tear {
    position: fixed; left: 0; right: 0; z-index: 61; pointer-events: none; height: 6px; top: 0;
    background: rgba(var(--acc-rgb),.14); opacity: 0; mix-blend-mode: screen;
  }
  .tear.on { animation: tear .35s steps(3) 1; }
  @keyframes tear {
    0% { opacity: 1; transform: translate(0, 20vh); } 33% { opacity: 1; transform: translate(14px, 46vh); }
    66% { opacity: 1; transform: translate(-10px, 71vh); } 100% { opacity: 0; transform: translate(0, 90vh); }
  }

  /* ---------- Ambiance station : éclairage de secours, coupures de courant ---------- */
  .alarm {
    position: fixed; inset: 0; z-index: -1; pointer-events: none;
    background:
      radial-gradient(ellipse at 50% 125%, rgba(var(--acc-rgb),.19), transparent 60%),
      radial-gradient(ellipse at 0 0, rgba(var(--acc-rgb),.11), transparent 50%),
      radial-gradient(ellipse at 100% 0, rgba(var(--acc-rgb),.09), transparent 45%);
    animation: alarm 5.5s ease-in-out infinite;
  }
  @keyframes alarm { 0%, 100% { opacity: .25; } 45%, 55% { opacity: 1; } }
  #blackout { position: fixed; inset: 0; z-index: 59; pointer-events: none; background: #000; opacity: 0; }

  @keyframes breathe { 0%, 100% { opacity: .0; } 50% { opacity: .35; } }
  .veil::after { content: ""; position: absolute; inset: 0; background: radial-gradient(ellipse at center, #0000 30%, #000 100%); animation: breathe 7s ease-in-out infinite; }

  .screen { max-width: 1100px; margin: 0 auto; padding: clamp(14px, 3.5vw, 32px) clamp(16px, 4vw, 36px) 100px; }

  /* ---------- Panneaux « terminal » : bord fin et angles marqués ---------- */
  .panel {
    position: relative; padding: 14px 18px; background: #020604d9; border: 1px solid rgba(var(--acc-rgb),0.27);
    box-shadow: 0 0 0 1px #000, 0 0 24px rgba(var(--acc-rgb),0.08) inset;
  }
  .panel::before, .panel::after {
    content: ""; position: absolute; width: 12px; height: 12px; pointer-events: none;
  }
  .panel::before { top: -4px; left: -4px; border-top: 2px solid var(--red); border-left: 2px solid var(--red); }
  .panel::after { bottom: -4px; right: -4px; border-bottom: 2px solid var(--red); border-right: 2px solid var(--red); }

  .sys {
    display: flex; justify-content: space-between; align-items: center; gap: 16px; flex-wrap: wrap;
    font-size: .78rem; letter-spacing: .22em; text-transform: uppercase; color: var(--dim);
  }
  .sys, .tab, .foot { color: var(--amber); text-shadow: 0 0 8px rgba(var(--acc-rgb),0.40); }
  .sys .id { color: var(--cream); text-shadow: none; max-width: 100%; overflow-wrap: anywhere; }
  .sys .id b { color: var(--red); font-weight: 400; text-shadow: 0 0 8px rgba(var(--acc-rgb),0.53); }
  .sys .id #secname:not(:empty)::before { content: " \00b7  "; white-space: pre; color: var(--dim); }
  .sys .id i { color: var(--red); font-style: normal; }
  .bars { display: inline-flex; gap: 2px; align-items: flex-end; height: 12px; margin-left: 10px; vertical-align: middle; }
  .bars b { width: 3px; background: var(--red); animation: lvl 1.7s steps(1) infinite; }
  .bars b:nth-child(1) { height: 4px; } .bars b:nth-child(2) { height: 7px; animation-delay: -.4s; }
  .bars b:nth-child(3) { height: 10px; animation-delay: -.9s; } .bars b:nth-child(4) { height: 12px; animation-delay: -1.3s; }
  @keyframes lvl { 0%, 60% { opacity: 1; } 61%, 100% { opacity: .25; } }

  /* ---------- Titre ---------- */
  .hero { position: relative; margin: clamp(14px, 3vw, 30px) 0 clamp(30px, 5vw, 52px); }
  .kicker { margin: 0 0 12px; color: var(--red); font-size: .8rem; letter-spacing: .4em; text-transform: uppercase; }
  h1 {
    position: relative; margin: 0 0 22px; font: 400 clamp(1.7rem, 8.2vw, 5.4rem)/1 var(--cond); white-space: nowrap;
    letter-spacing: .02em; text-transform: uppercase; color: var(--cream);
    text-shadow: 0 0 14px rgba(var(--acc-rgb),0.33), 3px 0 0 var(--red-d), -2px 0 0 #0a2a1066;
  }
  h1 em { font-style: normal; color: var(--red); }
  h1.glitch { animation: gl .22s steps(2) 1; }
  @keyframes gl {
    0% { transform: translateX(-6px) skewX(8deg); filter: hue-rotate(40deg); }
    50% { transform: translateX(8px); clip-path: inset(30% 0 35% 0); }
    100% { transform: none; }
  }
  .whisper { margin: 0 0 22px; color: var(--dim); font-size: .9rem; letter-spacing: .08em; font-style: italic; }
  .intro p { margin: 0; }
  .intro p::before { content: "> "; color: var(--red); }
  .intro p::after { content: "\2588"; color: var(--red); margin-left: 2px; animation: blink 1.1s steps(2) infinite; }
  @keyframes blink { 50% { opacity: 0; } }

  .tab {
    display: flex; align-items: center; gap: 14px; margin: 0 0 26px;
    font-size: .8rem; letter-spacing: .3em; text-transform: uppercase; color: var(--dim);
  }
  .tab span { color: var(--cream); }
  .tab::after {                                   /* bande de danger */
    content: ""; flex: 1; height: 7px; opacity: .7;
    background: repeating-linear-gradient(-45deg, #b8e03a 0 6px, #050805 6px 12px);
    -webkit-mask: linear-gradient(to right, #000, transparent); mask: linear-gradient(to right, #000, transparent);
  }

  /* ---------- Secteurs (catégories) ---------- */
  .tabs { display: flex; gap: 12px; flex-wrap: wrap; margin: 0 0 30px; }
  .tabs button {
    --c: 109,255,122;
    position: relative; display: grid; gap: 2px; min-width: 200px; padding: 10px 44px 10px 16px;
    font: inherit; text-align: left; text-transform: uppercase; letter-spacing: .14em; cursor: pointer;
    color: var(--dim); background: #020604d9; border: 1px solid rgba(var(--c),.3); box-shadow: 0 0 0 1px #000;
  }
  #tab-server { --c: 204,226,74; } #tab-rolling { --c: 96,226,208; }
  .tabs i { font-style: normal; font-size: .66rem; letter-spacing: .28em; }
  .tabs span { font-size: .98rem; color: var(--cream); }
  .tabs em { position: absolute; top: 9px; right: 12px; font-style: normal; font-size: .8rem; color: rgb(var(--c)); }
  .tabs button:hover { border-color: rgb(var(--c)); box-shadow: 0 0 0 1px #000, 0 0 14px rgba(var(--c),.2); }
  .tabs button[aria-selected="true"] { background: rgb(var(--c)); border-color: rgb(var(--c)); box-shadow: 0 0 0 1px #000, 0 0 22px rgba(var(--c),.4); }
  .tabs button[aria-selected="true"] i, .tabs button[aria-selected="true"] span, .tabs button[aria-selected="true"] em { color: #000; }
  .tabs button:focus-visible { outline: 2px dashed var(--alert); outline-offset: 3px; }
  .grid[hidden] { display: none; }
  @media (max-width: 600px) { .tabs button { flex: 1 1 100%; } }

  /* ---------- Chaque secteur a son apparence ---------- */
  .grid { counter-reset: c; }
  .card { position: relative; counter-increment: c; }
  .card::before {
    content: var(--tag) " " counter(c, decimal-leading-zero);
    position: absolute; top: -20px; left: 0; font-size: .64rem; letter-spacing: .26em;
    text-transform: uppercase; color: var(--dim);
  }
  .whisper, .kicker { transition: none; }

  /* 02 · Salle des machines : plaques industrielles, rivets, rayures de danger */
  body[data-sector="server"] .panel {
    border: 2px solid rgba(var(--acc-rgb),.55);
    clip-path: polygon(14px 0, 100% 0, 100% calc(100% - 14px), calc(100% - 14px) 100%, 0 100%, 0 14px);
  }
  body[data-sector="server"] .panel::before {
    top: 0; left: 0; right: 0; width: auto; height: 5px; border: 0; opacity: .85;
    background: repeating-linear-gradient(-45deg, var(--amber) 0 6px, #050805 6px 12px);
  }
  body[data-sector="server"] .panel::after { display: none; }
  body[data-sector="server"] h1 { letter-spacing: .05em; }
  body[data-sector="server"] .grid { gap: 40px 16px; grid-template-columns: repeat(auto-fill, minmax(214px, 1fr)); }
  body[data-sector="server"] .card { border-width: 2px; box-shadow: 0 0 0 4px #070c07, 0 0 0 5px rgba(var(--acc-rgb),.7); }
  body[data-sector="server"] .card:hover, body[data-sector="server"] .card:focus-within {
    box-shadow: 0 0 0 4px #070c07, 0 0 0 5px var(--amber), 0 0 18px rgba(var(--acc-rgb),.25);
  }
  body[data-sector="server"] .cbar { background: repeating-linear-gradient(-45deg, rgba(var(--acc-rgb),.4) 0 6px, #050805 6px 12px); }
  body[data-sector="server"] .cbar .name { padding: 0 8px; background: #020604; }
  body[data-sector="server"] .card::after, body[data-sector="server"] .cbar::before { display: none; }
  body[data-sector="server"] .tabs button { clip-path: polygon(10px 0, 100% 0, 100% 100%, 0 100%, 0 10px); }

  /* 03 · Soute en dérive : rien n'est amarré, tout flotte */
  body[data-sector="rolling"] .panel { border-style: dashed; border-radius: 14px; }
  body[data-sector="rolling"] .panel::before, body[data-sector="rolling"] .panel::after {
    width: 9px; height: 9px; border-radius: 50%; border: 1px solid var(--amber); background: #020604;
  }
  body[data-sector="rolling"] .panel::before { top: -5px; left: -5px; }
  body[data-sector="rolling"] .panel::after { bottom: -5px; right: -5px; }
  body[data-sector="rolling"] h1 { letter-spacing: -.04em; animation: drift 9s ease-in-out infinite; }
  body[data-sector="rolling"] .tabs button { border-style: dashed; border-radius: 18px; }
  body[data-sector="rolling"] .card { border-style: dashed; border-radius: 14px; }
  body[data-sector="rolling"] .card::after, body[data-sector="rolling"] .cbar::before {
    width: 9px; height: 9px; border-radius: 50%; border: 1px solid var(--amber); background: #020604;
  }
  body[data-sector="rolling"] .card::after { right: -5px; bottom: -5px; }
  body[data-sector="rolling"] .cbar::before { top: -5px; left: -5px; }
  body[data-sector="rolling"] .cbar { border-radius: 13px 13px 0 0; }
  body[data-sector="rolling"] .grid { gap: 50px 30px; }
  body[data-sector="rolling"] .card { animation: drift 8s ease-in-out infinite; }
  body[data-sector="rolling"] .card:nth-child(2n) { animation-duration: 10s; animation-delay: -2.7s; margin-top: 22px; }
  body[data-sector="rolling"] .card:nth-child(3n) { animation-duration: 7s; animation-delay: -5s; }
  body[data-sector="rolling"] .card:hover { animation-play-state: paused; }
  @keyframes drift { 0%, 100% { translate: 0 0; rotate: 0deg; } 50% { translate: 2px -9px; rotate: .7deg; } }

  .foot {
    position: fixed; left: 0; right: 0; bottom: 0; z-index: 40;
    display: flex; justify-content: space-between; gap: 12px; flex-wrap: wrap;
    padding: 9px clamp(16px, 4vw, 36px); font-size: .8rem; letter-spacing: .14em; text-transform: uppercase;
    background: #020503ee; border-top: 1px solid rgba(var(--acc-rgb),0.27); color: var(--dim);
  }
  .foot b { color: var(--red); font-weight: 400; animation: blink 2.4s steps(2) infinite; }
  .foot #count { color: var(--cream); }
  @media (max-width: 600px) { .foot { font-size: .66rem; letter-spacing: .06em; gap: 4px 12px; } .screen { padding-bottom: 130px; } }

  /* ---------- Cartes : un module « terminal » par ISO (les logos ne changent pas) ---------- */
  .grid {
    display: grid; gap: 34px 28px;
    grid-template-columns: repeat(auto-fill, minmax(230px, 1fr));
  }
  .card {
    display: flex; flex-direction: column; color: var(--cream);
    background: #020604e0; border: 1px solid rgba(var(--acc-rgb),0.35);
    box-shadow: 0 0 0 1px #000, 0 0 28px rgba(var(--acc-rgb),0.07) inset;
    transition: border-color .12s steps(2), box-shadow .12s steps(2);
  }
  .card::after {
    content: ""; position: absolute; right: -4px; bottom: -4px; width: 12px; height: 12px;
    border-right: 2px solid var(--red); border-bottom: 2px solid var(--red); pointer-events: none;
  }
  .card:hover, .card:focus-within {
    border-color: rgba(var(--acc-rgb),0.85);
    box-shadow: 0 0 0 1px #000, 0 0 28px rgba(var(--acc-rgb),0.14) inset, 0 0 18px rgba(var(--acc-rgb),0.25);
  }
  .cbar {
    position: relative; display: flex; align-items: center; gap: 10px; height: 28px; padding: 0 10px;
    background: rgba(var(--acc-rgb),0.12); border-bottom: 1px solid rgba(var(--acc-rgb),0.35);
  }
  .cbar::before {
    content: ""; position: absolute; top: -4px; left: -4px; width: 12px; height: 12px;
    border-top: 2px solid var(--red); border-left: 2px solid var(--red); pointer-events: none;
  }
  .cbar .close {
    flex: none; width: 8px; height: 8px; background: var(--red);
    box-shadow: 0 0 8px rgba(var(--acc-rgb),0.8); animation: blink 2.4s steps(2) infinite;
  }
  .cbar .name {
    min-width: 0; font-weight: 700; font-size: .8rem; line-height: 28px; letter-spacing: .14em;
    text-transform: uppercase; color: var(--cream);
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  .cbody {
    display: flex; flex-direction: column; align-items: center; gap: 14px;
    padding: 22px 16px 18px;
  }
  .logo {
    width: 108px; height: 108px; padding: 12px; display: flex; align-items: center; justify-content: center;
    background: repeating-linear-gradient(to bottom, rgba(2,16,6,.10) 0 1px, transparent 1px 3px), #d3e6cc;
    border: 1px solid rgba(var(--acc-rgb),0.55);
    box-shadow: 0 0 0 1px #000, inset 0 0 14px rgba(2,24,8,.35);
  }
  .logo img { max-width: 100%; max-height: 100%; object-fit: contain; }
  .logo canvas.px { width: 84px; height: 84px; display: block; image-rendering: pixelated; image-rendering: crisp-edges; }
  /* à la souris, le logo « tourne » à quelques images par seconde, comme un objet 3D de PS1 */
  .card:hover .logo canvas.px, .card:focus-within .logo canvas.px { animation: spin3d .96s steps(1) infinite; }
  @keyframes spin3d {
    0% { transform: scaleX(1); } 12.5% { transform: scaleX(.71); } 25% { transform: scaleX(.12); } 37.5% { transform: scaleX(-.71); }
    50% { transform: scaleX(-1); } 62.5% { transform: scaleX(-.71); } 75% { transform: scaleX(.12); } 87.5% { transform: scaleX(.71); }
  }
  .fallback {
    width: 72px; height: 72px; border-radius: 50%; display: flex; align-items: center;
    justify-content: center; font-size: 2.3rem; font-weight: 900; color: #fff;
  }
  .meta { font-size: .78rem; letter-spacing: .12em; text-transform: uppercase; color: var(--cream); min-height: 1.4em; }
  .meta:not(:empty)::before { content: "Capacité "; color: var(--dim); }
  .btn {
    display: block; margin: auto 16px 16px; padding: 9px 12px; text-align: center;
    font: 700 .85rem var(--mono); letter-spacing: .2em; text-transform: uppercase; text-decoration: none;
    color: var(--red); background: transparent; border: 1px solid var(--red);
    box-shadow: 0 0 12px rgba(var(--acc-rgb),0.18) inset;
  }
  .btn::before { content: "> "; }
  .btn:hover, .btn:focus-visible { background: var(--red); color: #020604; box-shadow: 0 0 16px rgba(var(--acc-rgb),0.5); }
  .btn:active { transform: translate(1px, 1px); }
  .btn:focus-visible { outline: 2px dashed var(--red); outline-offset: 3px; }

  .empty {
    margin: 0; padding: 20px; max-width: 46ch; color: var(--cream);
    background: #020604d9; border: 1px solid rgba(var(--acc-rgb),0.35);
  }

  @media (prefers-reduced-motion: reduce) {
    .bars b, .intro p::after, .foot b, .tear, h1, .alarm, .veil::after, .card, .cbar .close, .logo canvas.px { animation: none !important; }
    .alarm { opacity: .6; }
    .card { transition: none; }
  }
</style>
</head>
<body data-sector="desktop">
<canvas id="bg" aria-hidden="true"></canvas>
<div class="veil" aria-hidden="true"></div>
<div class="alarm" aria-hidden="true"></div>

<div class="screen">
  <div class="panel sys" aria-hidden="true">
    <span class="id">Archive&nbsp;ISO&nbsp;<i>//</i>&nbsp;Secteur&nbsp;<b id="secnum">--</b><span id="secname"></span></span>
    <span>Signal<span class="bars"><b></b><b></b><b></b><b></b></span></span>
  </div>

  <section class="hero">
    <p class="kicker" id="kicker">Réseau local &middot; verrouillé</p>
    <h1 id="title">Miroir <em>ISO</em> Linux</h1>
    <p class="whisper" id="whisper">Ne fais pas de bruit. Prends ce qu'il te faut.</p>
    <div class="panel intro"><p>Choisis une distribution, puis télécharge son ISO.</p></div>
  </section>

  <main>
    <div class="tab"><span>Manifeste de cargaison</span></div>
    <div id="tabs" class="tabs" role="tablist" aria-label="Secteurs"></div>
    <div id="sectors"></div>
    <p id="empty" class="empty" hidden>Aucun fichier ISO trouvé dans le dossier.</p>
  </main>
</div>

<footer class="foot"><span><b>&#9679;</b> Point de sauvegarde &mdash; <span id="count">Chargement…</span></span><span>Signal stable</span></footer>
<div class="crt" aria-hidden="true"></div>
<div id="blackout" aria-hidden="true"></div>
<div class="tear" id="tear" aria-hidden="true"></div>

<script>
// slug = nom du fichier logo dans /logos/<slug>.svg (ou .png)
const DISTROS = [
  { re: /ubuntu/i,        cat: "desktop", slug: "ubuntu",     name: "Ubuntu",         color: "#E95420" },
  { re: /debian/i,        cat: "desktop", slug: "debian",     name: "Debian",         color: "#A81D33" },
  { re: /fedora[-_ ]?kde/i, cat: "desktop", slug: "fedora",   name: "Fedora KDE",     color: "#51A2DA" },
  { re: /fedora/i,        cat: "desktop", slug: "fedora",     name: "Fedora",         color: "#51A2DA" },
  { re: /arch/i,          cat: "rolling", slug: "archlinux",  name: "Arch Linux",     color: "#1793D1" },
  { re: /mint/i,          cat: "desktop", slug: "linuxmint",  name: "Linux Mint",     color: "#87CF3E" },
  { re: /opensuse|suse/i, cat: "desktop", slug: "opensuse",   name: "openSUSE",       color: "#73BA25" },
  { re: /manjaro/i,       cat: "rolling", slug: "manjaro",    name: "Manjaro",        color: "#35BF5C" },
  { re: /kali/i,          cat: "rolling", slug: "kali",       name: "Kali Linux",     color: "#557C94" },
  { re: /alpine/i,        cat: "server", slug: "alpine",     name: "Alpine Linux",   color: "#0D597F" },
  { re: /mageia/i,        cat: "desktop", slug: "mageia",     name: "Mageia",         color: "#2397D4" },
  { re: /truenas|true[-_]?nas/i, cat: "server", slug: "truenas", name: "TrueNAS CE",   color: "#0095D5" },
  { re: /rocky/i,         cat: "server", slug: "rocky",      name: "Rocky Linux",    color: "#10B981" },
  { re: /alma/i,          cat: "server", slug: "almalinux",  name: "AlmaLinux",      color: "#0F4266" },
  { re: /centos/i,        cat: "server", slug: "centos",     name: "CentOS",         color: "#932279" },
  { re: /pop[-_]?os/i,    cat: "desktop", slug: "popos",      name: "Pop!_OS",        color: "#48B9C7" },
  { re: /elementary/i,    cat: "desktop", slug: "elementary", name: "elementary OS",  color: "#64BAFF" },
  { re: /zorin/i,         cat: "desktop", slug: "zorin",      name: "Zorin OS",       color: "#15A6F0" },
  { re: /nixos/i,         cat: "rolling", slug: "nixos",      name: "NixOS",          color: "#5277C3" },
  { re: /gentoo/i,        cat: "rolling", slug: "gentoo",     name: "Gentoo",         color: "#54487A" },
  { re: /mx[-_]?linux/i,  cat: "desktop", slug: "mxlinux",    name: "MX Linux",       color: "#333333" },
  { re: /tails/i,         cat: "rolling", slug: "tails",      name: "Tails",          color: "#56347C" },
  { re: /proxmox/i,       cat: "server", slug: "proxmox",    name: "Proxmox VE",     color: "#E57000" },
  { re: /void/i,          cat: "rolling", slug: "void",       name: "Void Linux",     color: "#478061" },
  { re: /qubes|cubes/i,   cat: "desktop", slug: "qubes",      name: "Qubes OS",       color: "#3874D8" },
  { re: /solus/i,         cat: "rolling", slug: "solus",      name: "Solus",          color: "#5294E2" },
  { re: /cachy/i,         cat: "rolling", slug: "cachyos",    name: "CachyOS",        color: "#08A283" },
  { re: /antix/i,         cat: "desktop", slug: "antix",       name: "antiX",          color: "#4B7BA7" },
  { re: /q4os[-_ ]?trinity/i, cat: "desktop", slug: "q4os",    name: "Q4OS Trinity",   color: "#1E5AA8" },
  { re: /q4os/i,          cat: "desktop", slug: "q4os",       name: "Q4OS",           color: "#1E5AA8" },
  { re: /openmediavault|(^|[^a-z])omv([^a-z]|$)/i, cat: "server", slug: "openmediavault", name: "OpenMediaVault", color: "#0DA0D6" },
];

function detect(filename) {
  const d = DISTROS.find(d => d.re.test(filename));
  if (d) return d;
  const base = filename.replace(/\.iso$/i, "").split(/[-_\d]/)[0] || filename;
  return { cat: "desktop", slug: base.toLowerCase(), name: base.charAt(0).toUpperCase() + base.slice(1), color: "#64748b" };
}

function humanSize(bytes) {
  if (!bytes) return "";
  const u = ["o", "Ko", "Mo", "Go", "To"];
  let i = 0, n = bytes;
  while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
  return n.toFixed(i > 1 ? 1 : 0).replace(".", ",") + " " + u[i];
}

// ---------- Logos « PS1 » : 28x28 px, 8 niveaux par canal, tramage, ombre portée, relief ----------
const PX = 28, BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
function hexRgb(h) {
  const m = /^#?([0-9a-f]{6})$/i.exec(h || ""), n = parseInt(m ? m[1] : "888888", 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}
// draw(ctx, taille) dessine la source ; renvoie un <canvas> pixelisé (ou null si le navigateur refuse de lire l'image)
function pixelize(draw, color, forceColor, label) {
  const c = document.createElement("canvas");
  c.width = c.height = PX;
  const x = c.getContext("2d", { willReadFrequently: true });
  draw(x, PX);
  let img;
  try { img = x.getImageData(0, 0, PX, PX); } catch (e) { return null; }
  const p = img.data;
  let n = 0, lum = 0, sat = 0;
  for (let i = 0; i < p.length; i += 4) if (p[i + 3] > 110) {
    n++; lum += (p[i] + p[i + 1] + p[i + 2]) / 3; sat += Math.max(p[i], p[i + 1], p[i + 2]) - Math.min(p[i], p[i + 1], p[i + 2]);
  }
  // un logo sombre et monochrome (cas des icônes simples) prend la couleur de la distribution
  const mono = !forceColor && n > 0 && lum / n < 90 && sat / n < 40, base = hexRgb(color);
  const mask = new Uint8Array(PX * PX), out = x.createImageData(PX, PX), o = out.data, STEP = 255 / 7;
  for (let yy = 0; yy < PX; yy++) for (let xx = 0; xx < PX; xx++) {
    const i = (yy * PX + xx) * 4;
    if (p[i + 3] < 110) continue;
    mask[yy * PX + xx] = 1;
    const sh = mono ? 1.15 - .5 * (yy / PX) : 1;                     // faux éclairage : clair en haut, sombre en bas
    const src = mono ? base : [p[i], p[i + 1], p[i + 2]];
    const d = (BAYER[(yy & 3) * 4 + (xx & 3)] - 7.5) * 3.4;
    for (let k = 0; k < 3; k++) o[i + k] = Math.max(0, Math.min(7, Math.round((src[k] * sh + d) / STEP))) * STEP;
    o[i + 3] = 255;
  }
  for (let yy = 1; yy < PX; yy++) for (let xx = 1; xx < PX; xx++) {   // ombre portée décalée d'un pixel
    if (!mask[yy * PX + xx] && mask[(yy - 1) * PX + xx - 1]) {
      const i = (yy * PX + xx) * 4; o[i] = 20; o[i + 1] = 22; o[i + 2] = 28; o[i + 3] = 255;
    }
  }
  x.clearRect(0, 0, PX, PX);
  x.putImageData(out, 0, 0);
  c.className = "px"; c.setAttribute("role", "img"); c.setAttribute("aria-label", label);
  return c;
}

function logoNode(d) {
  const wrap = document.createElement("div");
  wrap.className = "logo";
  const img = new Image();
  img.alt = d.name;
  img.src = `logos/${d.slug}.svg`;
  let triedPng = false;
  img.onload = () => {
    const ratio = img.naturalWidth && img.naturalHeight ? img.naturalWidth / img.naturalHeight : 1;
    const c = pixelize((x, N) => {
      const box = N - 4, w = ratio >= 1 ? box : box * ratio, h = ratio >= 1 ? box / ratio : box;
      x.imageSmoothingEnabled = true; x.drawImage(img, (N - w) / 2, (N - h) / 2, w, h);
    }, d.color, false, d.name);
    if (c) wrap.replaceChildren(c);                                  // sinon on garde l'image d'origine
  };
  img.onerror = () => {
    if (!triedPng) { triedPng = true; img.src = `logos/${d.slug}.png`; return; }
    const letter = d.name.charAt(0).toUpperCase();
    const c = pixelize((x, N) => {                                   // pas de logo : octogone + lettre, en basse résolution
      x.fillStyle = d.color; x.beginPath();
      for (let k = 0; k < 8; k++) {
        const a = (k + .5) * Math.PI / 4, px = N / 2 + Math.cos(a) * (N / 2 - 1.5), py = N / 2 + Math.sin(a) * (N / 2 - 1.5);
        k ? x.lineTo(px, py) : x.moveTo(px, py);
      }
      x.closePath(); x.fill();
      x.fillStyle = "#fff"; x.font = "bold 17px monospace"; x.textAlign = "center"; x.textBaseline = "middle";
      x.fillText(letter, N / 2, N / 2 + 1);
    }, d.color, true, d.name);
    wrap.innerHTML = "";
    if (c) { wrap.appendChild(c); return; }
    const fb = document.createElement("div");
    fb.className = "fallback"; fb.style.background = d.color; fb.textContent = letter;
    wrap.appendChild(fb);
  };
  wrap.appendChild(img);
  return wrap;
}

// Lit le listing HTML généré par Apache (mod_autoindex) et renvoie les entrées
async function listDir(path) {
  const res = await fetch(path, { cache: "no-store" });
  if (!res.ok) throw new Error(path + " : " + res.status);
  const doc = new DOMParser().parseFromString(await res.text(), "text/html");
  return [...doc.querySelectorAll("a")]
    .map(a => a.getAttribute("href"))
    // on ignore le lien "Parent Directory", les liens de tri et les liens externes
    .filter(h => h && !/^([a-z][a-z0-9+.-]*:|[/?#.])/i.test(h))
    .map(h => ({ href: h, isDir: h.endsWith("/"),
                 name: decodeURIComponent(h.replace(/\/$/, "")) }));
}

// Taille réelle du fichier via une requête HEAD (Content-Length)
async function fileSize(url) {
  try {
    const r = await fetch(url, { method: "HEAD" });
    return parseInt(r.headers.get("Content-Length"), 10) || 0;
  } catch (e) { return 0; }
}

function makeCard(d, file, href, size) {
  const card = document.createElement("div");
  card.className = "card";

  const bar = document.createElement("div");
  bar.className = "cbar";
  const close = document.createElement("span");
  close.className = "close";
  close.setAttribute("aria-hidden", "true");
  const name = document.createElement("span");
  name.className = "name"; name.textContent = d.name;
  bar.append(close, name);

  const body = document.createElement("div");
  body.className = "cbody";
  const meta = document.createElement("div");
  meta.className = "meta"; meta.textContent = humanSize(size);
  body.append(logoNode(d), meta);

  const btn = document.createElement("a");
  btn.className = "btn"; btn.textContent = "Télécharger";
  btn.href = href;
  btn.setAttribute("download", file);

  card.append(bar, body, btn);
  return card;
}

// Une seule carte par distribution : la version la plus récente (hors ARM si possible)
function pickLatest(list) {
  const nonArm = list.filter(f => !/arm64|aarch64|armhf|riscv/i.test(f.name));
  const pool = nonArm.length ? nonArm : list;
  return pool.slice().sort((a, b) =>
    a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" })).pop();
}

const ACC = { desktop: "109,255,122", server: "204,226,74", rolling: "96,226,208" };
const AMBIANCE = {
  desktop: ["Réseau local \u00b7 verrouillé", "Ne fais pas de bruit. Prends ce qu'il te faut."],
  server:  ["Réseau local \u00b7 alimentation auxiliaire", "Chaque machine écoute. Chaque machine attend."],
  rolling: ["Réseau local \u00b7 pressurisation perdue", "Rien n'est amarré. Tout dérive."],
};

const SECTORS = [
  { id: "desktop", n: "01", label: "Quartiers de l'équipage", kind: "Bureautique" },
  { id: "server",  n: "02", label: "Salle des machines",      kind: "Serveur" },
  { id: "rolling", n: "03", label: "Soute en dérive",         kind: "Rolling Release" },
];

// Trois secteurs : un onglet chacun, un seul affiché à la fois
function renderSectors(cards) {
  const tabs = document.getElementById("tabs"), host = document.getElementById("sectors");
  tabs.textContent = ""; host.textContent = "";
  const btns = {}, panes = {};
  SECTORS.forEach(sec => {
    const list = cards.filter(c => c.cat === sec.id);
    const b = document.createElement("button");
    b.type = "button"; b.id = "tab-" + sec.id; b.setAttribute("role", "tab");
    b.setAttribute("aria-controls", "pane-" + sec.id);
    [["i", "Secteur " + sec.n + " \u00b7 " + sec.kind], ["span", sec.label], ["em", String(list.length)]].forEach(([tag, txt]) => {
      const e = document.createElement(tag); e.textContent = txt; b.appendChild(e);
    });
    const pane = document.createElement("div");
    pane.className = "grid"; pane.id = "pane-" + sec.id; pane.setAttribute("role", "tabpanel");
    pane.setAttribute("aria-labelledby", b.id);
    if (list.length) list.forEach(c => pane.appendChild(c.el));
    else {
      const p = document.createElement("p"); p.className = "empty";
      p.textContent = "Secteur vide. Aucun signe de vie."; pane.appendChild(p);
    }
    b.addEventListener("click", () => show(sec.id, true));
    b.addEventListener("keydown", ev => {
      const i = SECTORS.findIndex(x => x.id === sec.id);
      const j = ev.key === "ArrowRight" ? (i + 1) % 3 : ev.key === "ArrowLeft" ? (i + 2) % 3 : -1;
      if (j >= 0) { ev.preventDefault(); show(SECTORS[j].id, true); btns[SECTORS[j].id].focus(); }
    });
    tabs.appendChild(b); host.appendChild(pane); btns[sec.id] = b; panes[sec.id] = pane;
  });

  function show(id, flash) {
    SECTORS.forEach(sec => {
      const on = sec.id === id;
      btns[sec.id].setAttribute("aria-selected", on); btns[sec.id].tabIndex = on ? 0 : -1;
      panes[sec.id].hidden = !on;
      if (on) {
        document.body.dataset.sector = sec.id;
        document.getElementById("kicker").textContent = AMBIANCE[sec.id][0];
        document.getElementById("whisper").textContent = AMBIANCE[sec.id][1];
        // l'en-tête « Archive ISO // Secteur NN » suit l'onglet
        document.getElementById("secnum").textContent = sec.n;
        document.getElementById("secname").textContent = sec.label;
      }
    });
    try { history.replaceState(null, "", "#" + id); } catch (e) {}
    const t = document.getElementById("tear");               // petit parasite au changement de secteur
    if (flash && t && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      t.classList.remove("on"); void t.offsetWidth; t.classList.add("on");
    }
    window.dispatchEvent(new Event("isosector"));            // le décor change de lieu
  }
  const wanted = location.hash.slice(1);
  const first = SECTORS.find(x => x.id === wanted) || SECTORS.find(x => cards.some(c => c.cat === x.id)) || SECTORS[0];
  show(first.id, false);
  window.addEventListener("hashchange", () => {            // lien direct : #server, #rolling, #desktop
    const sec = SECTORS.find(x => x.id === location.hash.slice(1));
    if (sec) show(sec.id, true);
  });
}

async function load() {
  const isIso = e => !e.isDir && /\.iso$/i.test(e.name);
  try {
    const root = await listDir("isos/");
    const found = [];   // { d, name, href }

    // Un dossier par distribution : isos/<distribution>/*.iso
    await Promise.all(root.filter(e => e.isDir).map(async dir => {
      const base = "isos/" + dir.href;
      const d = detect(dir.name);
      (await listDir(base)).filter(isIso)
        .forEach(f => found.push({ d, name: f.name, href: base + f.href }));
    }));

    // ISO posés directement à la racine de isos/ (facultatif)
    root.filter(isIso).forEach(f =>
      found.push({ d: detect(f.name), name: f.name, href: "isos/" + f.href }));

    // Regroupement : même distribution = une seule carte
    const groups = new Map();
    found.forEach(x => {
      if (!groups.has(x.d.name)) groups.set(x.d.name, []);
      groups.get(x.d.name).push(x);
    });
    const cards = await Promise.all([...groups.entries()].map(async ([key, list]) => {
      const best = pickLatest(list);
      const size = await fileSize(best.href);
      return { key, cat: best.d.cat || "desktop", el: makeCard(best.d, best.name, best.href, size) };
    }));

    const count = document.getElementById("count");
    if (!cards.length) {
      document.getElementById("empty").hidden = false;
      count.textContent = "Aucune image";
      return;
    }
    count.textContent = cards.length + (cards.length > 1 ? " images ISO disponibles" : " image ISO disponible");
    cards.sort((a, b) => a.key.localeCompare(b.key, undefined, { sensitivity: "base" }));
    renderSectors(cards);
  } catch (e) {
    const p = document.getElementById("empty");
    p.textContent = "Impossible de lire le dossier des ISO.";
    p.hidden = false;
    document.getElementById("count").textContent = "Erreur de lecture";
  }
}

// ---------- Décor : forêt dans la brume (224x126 px, 10 images/s, 15 bits, tramage) ----------
(function () {
  const cv = document.getElementById("bg");
  if (!cv || !cv.getContext) return;
  const W = 224, H = 126, HZ = 96;
  cv.width = W; cv.height = H;
  const g = cv.getContext("2d");
  const img = g.createImageData(W, H), px = img.data;
  const bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const lerp = (a, b, k) => a + (b - a) * k;
  const fr = v => v - Math.floor(v);
  const hash = n => fr(Math.sin(n * 127.1) * 43758.5453);
  let evT = -99, tearAt = 0;

  // trois plans d'arbres : lointain (pâle, noyé de brume), milieu, premier plan (presque noir)
  const LAYERS = [
    { n: 34, hMin: 56, hMax: 90, w: 1, base: HZ + 1, col: "rgb(26,56,40)",  sway: 1, fog: .12, fig: "rgb(14,30,22)", figH: 12 },
    { n: 18, hMin: 84, hMax: 124, w: 2, base: HZ + 6, col: "rgb(14,34,24)",  sway: 3, fog: .09, fig: "rgb(5,12,8)",  figH: 19 },
    { n: 6,  hMin: 130, hMax: 180, w: 5, base: HZ + 16, col: "rgb(1,6,3)", sway: 7, fog: 0,   fig: "rgb(1,5,3)",   figH: 30 },
  ];
  const trees = LAYERS.map((L, li) => Array.from({ length: L.n }, (_, i) => {
    const r = n => hash(li * 100 + i * 7 + n);
    const x = (i + .15 + r(1) * .7) * (W + 30) / L.n - 15;
    return { x, h: L.hMin + r(2) * (L.hMax - L.hMin), pine: r(3) > .62,
             br: Array.from({ length: 4 + ((r(4) * 3) | 0) }, (_, j) => ({ f: .3 + hash(li * 31 + i * 5 + j) * .65, d: hash(li * 17 + i * 3 + j) > .5 ? 1 : -1, l: .12 + hash(li * 13 + i + j * 2) * .22 })) };
  }));

  // silhouettes immobiles entre les arbres : elles avancent quand les lumières s'éteignent
  const figs = [[30,0],[72,0],[131,0],[176,0],[52,1],[108,1],[160,1],[92,2],[197,2]]
    .map(([x, l], i) => ({ x, l, size: .85 + hash(i + 3) * .35, p: i * 1.7, s: 0 }));

  function envelope(t) {
    const e = t - evT;
    if (e < 0 || e > 7) return 0;
    if (e < 1) return e;
    if (e < 5.5) return 1;
    return Math.max(0, (7 - e) / 1.5);
  }

  function drawTrees(li, t) {
    const L = LAYERS[li], ox = Math.sin(t * .08) * L.sway;
    g.fillStyle = L.col; g.strokeStyle = L.col; g.lineWidth = 1;
    trees[li].forEach(tr => {
      const x = Math.round(tr.x + ox), top = Math.round(L.base - tr.h);
      if (tr.pine) {                                             // sapin : étages de triangles
        const tiers = 4 + li;
        for (let k = 0; k < tiers; k++) {
          const y0 = top + k * tr.h / tiers * .75, wd = (k + 1.2) * (tr.h / 14) * (li ? 1 : .8);
          g.beginPath(); g.moveTo(x, y0 - 2); g.lineTo(x - wd, y0 + tr.h / tiers * 1.4); g.lineTo(x + wd, y0 + tr.h / tiers * 1.4); g.closePath(); g.fill();
        }
        g.fillRect(x, top, L.w, L.base - top);
      } else {                                                   // arbre mort : tronc + branches tordues
        g.fillRect(x, top, L.w, L.base - top);
        tr.br.forEach(b => {
          const by = L.base - tr.h * b.f, ln = tr.h * b.l;
          g.beginPath(); g.moveTo(x + L.w / 2, by); g.lineTo(x + L.w / 2 + b.d * ln, by - ln * .6);
          g.lineTo(x + L.w / 2 + b.d * ln * 1.3, by - ln * .5); g.stroke();
        });
      }
    });
  }

  function drawFigs(layer, t, burst, glitchFig) {
    const L = LAYERS[layer];
    figs.forEach((f, i) => {
      if (f.l !== layer) return;
      const s = f.s + (burst && i === glitchFig ? .6 : 0);
      const h = Math.round(L.figH * f.size * (1 + s * .3)), x = Math.round(f.x + Math.sin(t * .3 + f.p) * .6);
      const base = Math.round(L.base + 3 + s * 3);
      g.fillStyle = L.fig;
      g.fillRect(x - 1, base - h, 2, h - 2);                      // buste long et étroit
      g.fillRect(x - 1, base - h - 3, 3, 4);                      // tête un peu trop grosse
      g.fillRect(x - 2, base - h + 2, 1, Math.round(h * .65));    // bras ballants
      g.fillRect(x + 1, base - h + 2, 1, Math.round(h * .65));
      g.fillRect(x - 1, base - 2, 1, 3); g.fillRect(x, base - 2, 1, 3);
      g.fillStyle = "rgba(150,230,160,.22)"; g.fillRect(x + 1, base - h - 3, 1, 3);   // liseré sur la tête
    });
  }

  function fogBands(alpha, seed, t) {
    for (let i = 0; i < 4; i++) {
      const fx = ((t * (1.5 + i * .7) + (i + seed) * 53) % (W + 120)) - 90;
      g.fillStyle = `rgba(110,170,120,${alpha})`;
      g.fillRect(Math.round(fx), HZ - 12 + i * 6 + seed * 3, 110 + i * 14, 4 + (i & 1) * 2);
    }
    g.fillStyle = `rgba(90,150,105,${alpha * .8})`; g.fillRect(0, HZ - 4 + seed * 4, W, 9);
  }

  // =============== Quartiers de l'équipage : forêt dans la brume ===============
  function sceneForest(t, k, burst) {
    const glitchFig = Math.floor(tearAt * 7) % figs.length;
    const GX = 112 + Math.sin(t * .07) * 18;                         // lueur diffuse derrière les arbres
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        let r, gr, b;
        if (y < HZ) {
          const f = y / HZ, dx = x - GX, dy = y - (HZ - 8);
          const gl = Math.exp(-(dx * dx / 3400 + dy * dy / 420)) * 1.2;
          r = lerp(16, 56, f ** 1.1) + gl * 40; gr = lerp(38, 120, f ** 1.0) + gl * 80; b = lerp(26, 80, f ** 1.1) + gl * 50;
        } else {                                                     // sol de la forêt, noyé de brume
          const dd = y - HZ, m = Math.min(1, dd / 28), n = hash(x * .7 + y * 3.1) * 6;
          r = lerp(24, 2, m) + n * .3; gr = lerp(52, 6, m) + n; b = lerp(36, 4, m) + n * .5;
        }
        put(x, y, r, gr, b);
      }
    }
    g.putImageData(img, 0, 0);
    drawTrees(0, t); fogBands(LAYERS[0].fog + .06, 0, t); drawFigs(0, t, burst, glitchFig);
    drawTrees(1, t); fogBands(LAYERS[1].fog + .04, 1, t); drawFigs(1, t, burst, glitchFig);
    drawFigs(2, t, burst, glitchFig); drawTrees(2, t);
  }

  // =============== Salle des machines : couloir industriel, plafonniers qui s'éteignent un à un ===============
  const VX = W / 2, VY = H * .47, SP = 3.2, TINT = [1.28, 1.04, .45];
  function lamp(idx, t, camZ) {
    const ds = (idx + .5) * SP - camZ, e = t - evT;
    if (e >= 0 && e < 7) {
      if (e < 4.6 && ds > 14 - e * 3.6) return 0;                    // la nuit avance depuis le fond
      if (e >= 4.6 && e < 6) return 0;
      return Math.sin(t * 38 + idx * 5) > .2 ? 1 : 0;                // retour par à-coups
    }
    return Math.sin(t * (2 + hash(idx) * 6) + hash(idx) * 50) > .95 ? .15 : 1;
  }
  function sceneCorridor(t, k, burst) {
    const camZ = reduce ? 0 : t * .8;
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const ax = (x - VX) / (W * .5), ay = (y - VY) / (H * .5);
        const pxa = Math.abs(ax), pya = Math.abs(ay) * 1.25, u = Math.max(pxa, pya, .001);
        const d = .42 / u, along = d + camZ;
        let r, gr, b;
        if (u < .075) { r = 12; gr = 36 + 30 * Math.sin(t * 1.1) ** 2; b = 14; }      // porte au bout du couloir
        else {
          let base;
          if (pxa > pya) {                                           // paroi : panneaux, joints, conduit
            const v = ay / pxa;
            base = [34, 52, 42];
            if (fr(along / 1.6) < .05) base = [10, 18, 14];
            else if (v > -.2 && v < .02) base = [62, 88, 66];
            else if (v > .55 && v < .6) base = [20, 30, 24];
            if (hash(Math.floor(along / 1.6) * 3.1 + Math.floor((v + 2) * 4)) > .93) base = [44, 62, 48];
          } else if (ay > 0) {                                       // sol : caillebotis + ligne de guidage
            const v = ax / pya;
            base = [26, 38, 30];
            if (fr(along * 3) < .18 || fr(v * 4) < .1) base = [9, 15, 12];
            if (Math.abs(v) < .035) base = [88, 102, 30];
          } else {                                                   // plafond : conduits + plafonniers
            const v = ax / pya;
            base = [24, 36, 30];
            if (Math.abs(v) > .55 && Math.abs(v) < .72) base = [56, 76, 62];
            if (Math.abs(v) < .2) {
              const idx = Math.floor(along / SP), f = fr(along / SP);
              if (f > .22 && f < .78) base = lamp(idx, t, camZ) ? [214, 255, 206] : [20, 28, 24];
            }
          }
          const idx = Math.floor(along / SP);
          let light = .1;
          for (let q = -1; q <= 2; q++) {
            const c = (idx + q + .5) * SP, dd = along - c;
            light += lamp(idx + q, t, camZ) * Math.exp(-dd * dd / 1.5) * .95;
          }
          light = Math.min(1.2, light);
          const fg = Math.min(1, d / 10) * .8;
          r = lerp(base[0] * light, 6, fg); gr = lerp(base[1] * light * 1.05, 20, fg); b = lerp(base[2] * light, 12, fg);
        }
        put(x, y, r * TINT[0], gr * TINT[1], b * TINT[2]);           // teinte jaune-vert industrielle
      }
    }
    g.putImageData(img, 0, 0);
    for (let i = 0; i < 12; i++) {                                   // vapeur plus dense qu'ailleurs
      const f = ((t * .1 + i / 12) % 1), bx = (i * 41 + 9) % W;
      const a = Math.sin(f * Math.PI) * .17, sz = 3 + f * 14;
      g.fillStyle = `rgba(210,230,150,${a.toFixed(3)})`;
      g.fillRect(Math.round(bx + Math.sin(t * .6 + i) * 4 - sz / 2), Math.round(H - 6 - f * 52), Math.round(sz * 1.6), Math.round(sz));
    }
  }

  // =============== Soute en dérive : espace, caisses qui flottent, planète sombre, projecteur ===============
  const stars = Array.from({ length: 110 }, (_, i) => ({ x: hash(i * 3 + 1) * W, y: hash(i * 3 + 2) * H * .95, p: hash(i * 3 + 3) * 6, b: .3 + hash(i) * .7 }));
  const crates = Array.from({ length: 8 }, (_, i) => ({ x: hash(i + 50) * W, y: 14 + hash(i + 60) * 74, s: 4 + hash(i + 70) * 8, v: .8 + hash(i + 80) * 2.2, r: hash(i + 90) * 6, w: (hash(i + 95) - .5) * .6 }));
  function sceneHold(t, k, burst) {
    const PX = W * .84, PY = H * 1.36, PR = 94;
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const f = y / H;
        let r = lerp(2, 10, f), gr = lerp(7, 28, f ** 1.3), b = lerp(9, 32, f);
        const dx = x - PX, dy = y - PY, d = Math.sqrt(dx * dx + dy * dy);
        if (d < PR) {                                                // planète : bandes sombres + liseré d'atmosphère
          const band = .55 + .45 * Math.sin(y * .45 + Math.sin(x * .06) * 2);
          const limb = 1 - Math.max(0, (d - PR + 14)) / 14;
          r = 8 * band; gr = (30 + 26 * (1 - limb)) * band; b = (30 + 22 * (1 - limb)) * band;
          if (PR - d < 3) { const q = 1 - (PR - d) / 3; r += 30 * q; gr += 150 * q; b += 130 * q; }
        } else {
          const h = Math.exp(-(d - PR) / 7) * .5;
          r += h * 20; gr += h * 90; b += h * 80;
        }
        put(x, y, r, gr, b);
      }
    }
    g.putImageData(img, 0, 0);

    stars.forEach(s => {                                             // étoiles qui défilent lentement
      const sx = ((s.x - t * s.b * 1.6) % W + W) % W, tw = .35 + .65 * Math.max(0, Math.sin(t * 1.4 + s.p));
      g.fillStyle = `rgba(190,255,238,${(s.b * tw).toFixed(2)})`; g.fillRect(Math.round(sx), Math.round(s.y), 1, 1);
    });

    const ang = -.75 + Math.sin(t * .2) * .4;                        // projecteur qui balaie la soute
    g.fillStyle = "rgba(150,255,230,.06)";
    g.beginPath(); g.moveTo(0, H);
    g.lineTo(Math.cos(ang - .09) * 260, H + Math.sin(ang - .09) * 260);
    g.lineTo(Math.cos(ang + .09) * 260, H + Math.sin(ang + .09) * 260); g.closePath(); g.fill();

    crates.forEach(c => {                                            // caisses de fret
      const cx = ((c.x - t * c.v * .8) % (W + 50) + W + 50) % (W + 50) - 25, cy = c.y + Math.sin(t * .4 + c.r) * 4, a = c.r + t * c.w;
      const pts = [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([qx, qy]) => [Math.round(cx + (qx * Math.cos(a) - qy * Math.sin(a)) * c.s), Math.round(cy + (qx * Math.sin(a) + qy * Math.cos(a)) * c.s)]);
      g.fillStyle = "#020e0d"; g.strokeStyle = "rgba(96,226,208,.5)"; g.lineWidth = 1;
      g.beginPath(); pts.forEach((p, i) => i ? g.lineTo(p[0], p[1]) : g.moveTo(p[0], p[1])); g.closePath(); g.fill(); g.stroke();
      g.beginPath(); g.moveTo(pts[0][0], pts[0][1]); g.lineTo(pts[2][0], pts[2][1]); g.stroke();
    });

    // un corps qui tourne lentement dans le vide
    const fxp = ((t * 2.2) % (W + 60)) - 30, fyp = 46 + Math.sin(t * .3) * 10, fa = t * .5;
    const rot = (x, y) => [Math.round(fxp + x * Math.cos(fa) - y * Math.sin(fa)), Math.round(fyp + x * Math.sin(fa) + y * Math.cos(fa))];
    g.strokeStyle = "#010807"; g.lineWidth = 2;
    [[[0, -6], [0, 5]], [[0, -3], [-5, 1]], [[0, -3], [5, 0]], [[0, 5], [-3, 10]], [[0, 5], [3, 10]]].forEach(([p, q]) => {
      const A = rot(p[0], p[1]), B = rot(q[0], q[1]); g.beginPath(); g.moveTo(A[0], A[1]); g.lineTo(B[0], B[1]); g.stroke();
    });
    const hd = rot(0, -8); g.fillStyle = "#010807"; g.fillRect(hd[0] - 1, hd[1] - 1, 3, 3);
  }

  function put(x, y, r, gr, b) {                                     // pixel 15 bits avec tramage
    const dth = bayer[(y & 3) * 4 + (x & 3)] - 7.5, i = (y * W + x) * 4;
    px[i]     = Math.max(0, Math.min(255, r + dth)) & 0xF8;
    px[i + 1] = Math.max(0, Math.min(255, gr + dth)) & 0xF8;
    px[i + 2] = Math.max(0, Math.min(255, b + dth)) & 0xF8;
    px[i + 3] = 255;
  }

  const SCENES = { desktop: sceneForest, server: sceneCorridor, rolling: sceneHold };
  function frame(t) {
    const sec = document.body.dataset.sector || "desktop";
    const env = envelope(t), e = t - evT;
    let k = 1 - .88 * env;
    if (e > 5.5 && e < 7) k *= Math.sin(t * 38) > .2 ? 1 : .3;      // retour par à-coups
    if (!env) k *= Math.sin(t * 3.1) > .985 ? .55 : 1;              // vacillement discret
    const burst = t - tearAt < .35;
    SCENES[sec](t, k, burst);

    if (sec !== "server") { g.fillStyle = `rgba(0,0,0,${(1 - k).toFixed(2)})`; g.fillRect(0, 0, W, H); }   // coupure de lumière (le couloir gère les siennes)

    g.fillStyle = `rgba(${ACC[sec]},.4)`;                            // spores qui montent lentement
    for (let i = 0; i < 38; i++) {
      const sx = (hash(i) * W + Math.sin(t * .4 + i) * 5) | 0, sy = (H - ((t * (2 + hash(i + 9) * 3) + hash(i + 4) * H) % H)) | 0;
      g.fillRect(sx, sy, 1, 1);
    }
    g.fillStyle = `rgb(${ACC[sec]})`;                                // parasites
    for (let i = 0, n = burst ? 600 : 22; i < n; i++) g.fillRect((Math.random() * W) | 0, (Math.random() * H) | 0, burst ? 3 : 1, 1);
  }
  window.addEventListener("isosector", () => { tearAt = performance.now() / 1000; });

  // coupures de signal / bégaiement du titre, et « coupures de lumière »
  const title = document.getElementById("title"), tear = document.getElementById("tear");
  function hiccup() {
    if (!reduce) {
      tearAt = performance.now() / 1000;
      tear.classList.remove("on"); void tear.offsetWidth; tear.classList.add("on");
      title.classList.remove("glitch"); void title.offsetWidth; title.classList.add("glitch");
    }
    setTimeout(hiccup, 6000 + Math.random() * 9000);
  }
  function darkness() {
    evT = performance.now() / 1000;
    window.dispatchEvent(new Event("isodark"));      // le détecteur signale un contact tout proche
    setTimeout(() => {                               // dans le noir, deux silhouettes ont avancé
      for (let n = 0; n < 2; n++) {
        const f = figs[(Math.random() * figs.length) | 0];
        if (++f.s > 3) { f.s = 0; f.x = 14 + Math.random() * 196; }
      }
    }, 5000);
    setTimeout(darkness, 28000 + Math.random() * 22000);
  }

  if (reduce) { frame(3); return; }
  setTimeout(hiccup, 4000);
  setTimeout(darkness, 14000);
  let last = 0;
  (function loop(ts) {
    if (ts - last >= 100) { last = ts; frame(ts / 1000); }
    requestAnimationFrame(loop);
  })(0);
})();

// ---------- Coupures de courant : quelques clignotements rapides, à intervalles irréguliers ----------
(function () {
  const black = document.getElementById("blackout");
  if (!black || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  function brownout() {
    const seq = [[.6, 70], [0, 90], [.35, 60], [0, 400]];
    let i = 0;
    (function step() {
      if (i >= seq.length) { black.style.opacity = 0; return; }
      black.style.opacity = seq[i][0]; setTimeout(step, seq[i++][1]);
    })();
    setTimeout(brownout, 12000 + Math.random() * 20000);
  }
  setTimeout(brownout, 9000);
})();

load();
</script>
</body>
</html>
