#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Kaptur — instalador
#  Barra de captura estilo Windows 11 (Super+Shift+S) para Kali Linux / XFCE y Fedora / KDE Wayland.
#
#  Uso:   ./install-Kaptur.sh [opciones]
#    --uninstall     desinstala (restaura el atajo anterior si lo había)
#    --purge         con --uninstall, borra también configuración y caché
#    --dry-run       muestra lo que haría sin cambiar nada
#    --no-deps       no instala paquetes (apt / dnf)
#    --no-shortcut   no registra el atajo Super+Shift+S
#    --force         sobrescribe un atajo Super+Shift+S ya existente sin preguntar
#    -y, --yes       responde "sí" a todas las preguntas
#    -h, --help      esta ayuda
#
#  Variables: PREFIX (carpeta del script, por defecto ~/.local/bin)
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

APP="Kaptur"
VERSION="@VERSION@"
BIN_DIR="${PREFIX:-$HOME/.local/bin}"
TARGET="$BIN_DIR/$APP"
CONF="$HOME/.config/Kaptur.ini"
CACHE="$HOME/.cache/Kaptur"
STATE="$HOME/.config/Kaptur.previous-shortcut"
CHANNEL="xfce4-keyboard-shortcuts"
SHORTCUT_PROP="${CAPTURA_SHORTCUT_PROP:-/commands/custom/<Shift><Super>s}"  # (la variable es solo para pruebas)

UNINSTALL=0 PURGE=0 DRY=0 DEPS=1 SHORTCUT=1 FORCE=0 YES=0
for a in "$@"; do
  case "$a" in
    --uninstall) UNINSTALL=1 ;;
    --purge) PURGE=1 ;;
    --dry-run) DRY=1 ;;
    --no-deps) DEPS=0 ;;
    --no-shortcut) SHORTCUT=0 ;;
    --force) FORCE=1 ;;
    -y|--yes) YES=1 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Opción desconocida: $a (usa --help)" >&2; exit 2 ;;
  esac
done

if [ -t 1 ]; then B=$'\e[1m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'; else B= G= Y= R= N=; fi
info() { echo "${B}==>${N} $*"; }
ok()   { echo "  ${G}✔${N} $*"; }
warn() { echo "  ${Y}!${N} $*"; }
die()  { echo "${R}✘ $*${N}" >&2; exit 1; }
run()  { if [ "$DRY" = 1 ]; then echo "  [dry-run] $*"; else "$@"; fi; }
ask()  { # ask "pregunta" -> 0 si sí
  [ "$YES" = 1 ] && return 0
  [ "$DRY" = 1 ] && { echo "  [dry-run] preguntaría: $1"; return 0; }
  [ -t 0 ] || return 1
  read -r -p "  $1 [s/N] " r; [[ "$r" =~ ^[sSyY]$ ]]
}
xget() { xfconf-query -c "$CHANNEL" -p "$SHORTCUT_PROP" 2>/dev/null || true; }

[ "$(id -u)" -ne 0 ] || die "No lo ejecutes como root: instala en tu usuario (te pedirá sudo solo para los paquetes)."

KDE=0
case "${XDG_CURRENT_DESKTOP:-}" in *KDE*) [ "${XDG_SESSION_TYPE:-}" = "wayland" ] && KDE=1 ;; esac
DESKTOP_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/applications/net.local.kaptur.desktop"

SERVICE_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/dbus-1/services/net.local.Kaptur.service"
AUTOSTART_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/net.local.kaptur.desktop"

# Servicio residente en KDE: evita arrancar Python y GTK en cada captura.
kde_bus() { gdbus call --session -d org.freedesktop.DBus -o /org/freedesktop/DBus -m "org.freedesktop.DBus.$1" "${@:2}" 2>/dev/null; }
kde_service_stop() {
  case "$(kde_bus NameHasOwner net.local.Kaptur)" in *true*)
    gdbus call --session -d net.local.Kaptur -o /net/local/Kaptur -m net.local.Kaptur.Quit >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      case "$(kde_bus NameHasOwner net.local.Kaptur)" in *true*) sleep 0.2 ;; *) break ;; esac
    done ;;
  esac
}
kde_service_start() {
  mkdir -p "$(dirname "$SERVICE_FILE")" "$(dirname "$AUTOSTART_FILE")"
  printf '[D-BUS Service]\nName=net.local.Kaptur\nExec="%s" --service\n' "$TARGET" > "$SERVICE_FILE"
  printf '[Desktop Entry]\nType=Application\nName=Kaptur\nExec="%s" --service\nIcon=spectacle\nOnlyShowIn=KDE;\n' "$TARGET" > "$AUTOSTART_FILE"
  kde_service_stop
  kde_bus ReloadConfig >/dev/null || true
  kde_bus StartServiceByName net.local.Kaptur 0 >/dev/null
}

# Atajo global en KDE, vía kglobalaccel (se aplica sin cerrar sesión).
#   kde_keys take|release <archivo_de_estado> <force 0|1>
kde_keys() {
  python3 -I - "$@" <<'PY'
import os, sys, time
from gi.repository import Gio, GLib

KEY = 0x10000000 | 0x02000000 | ord("S")  # Meta+Shift+S
OURS = "net.local.kaptur.desktop"
SPECTACLE = "org.kde.spectacle.desktop"
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)


def call(method, sig=None, *args):
    v = GLib.Variant(sig, args) if sig else None
    return bus.call_sync("org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel",
                         method, v, None, 0, -1, None).unpack()


def action(comp, name):
    for a in call("allActionsForComponent", "(as)", [comp, name, "", ""])[0]:
        if a[0] == comp and a[1] == name:
            return a
    return None


def keys(a):
    return [k[0][0] for k in call("shortcutKeys", "(as)", a)[0] if k[0][0]]


def set_keys(a, ks):
    call("setForeignShortcutKeys", "(asa(ai))", a, [([k, 0, 0, 0],) for k in ks])


mode, state, force = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
if mode == "take":
    for _ in range(50):  # kglobalaccel tarda un momento en ver el .desktop nuevo
        ours = action(OURS, "_launch")
        if ours:
            break
        time.sleep(0.2)
    if not ours:
        sys.exit("KDE no ha registrado todavía Kaptur")
    holders = [h for h in call("globalShortcutsByKey", "((ai)(i))", ([KEY, 0, 0, 0],), (0,))[0]
               if h[2] != OURS]
    foreign = [h[3] for h in holders if h[2] != SPECTACLE]
    if foreign and not force:
        sys.exit("Meta+Shift+S lo usa %s; repite con --force para reemplazarlo" % ", ".join(foreign))
    saved = []
    for h in holders:
        a = action(h[2], h[0])
        current = keys(a)
        saved.append("\t".join([h[2], h[0], " ".join(map(str, current))]))
        set_keys(a, [k for k in current if k != KEY])
    if saved and not os.path.exists(state):  # no pisar lo guardado al reinstalar
        with open(state, "w") as f:
            f.write("\n".join(saved) + "\n")
    set_keys(ours, [KEY])
    if KEY not in keys(ours):
        sys.exit("no se pudo asignar Meta+Shift+S")
else:
    ours = action(OURS, "_launch")
    if ours:
        set_keys(ours, [])
    if os.path.exists(state):
        with open(state) as f:
            for line in f.read().splitlines():
                comp, name, ks = line.split("\t")
                a = action(comp, name)
                if a:
                    set_keys(a, [int(k) for k in ks.split()])
        os.remove(state)
PY
}

# ───────────────────────────── desinstalar ─────────────────────────────
if [ "$UNINSTALL" = 1 ]; then
  info "Desinstalando $APP"
  if [ "$KDE" = 1 ]; then
    run kde_keys release "$STATE" 0
    run kde_service_stop
    run rm -f "$DESKTOP_FILE" "$SERVICE_FILE" "$AUTOSTART_FILE"
    run kbuildsycoca6
    ok "atajo Super+Shift+S devuelto"
  elif command -v xfconf-query >/dev/null 2>&1; then
    cur="$(xget)"
    if [ "$cur" = "$TARGET" ]; then
      if [ -s "$STATE" ]; then
        prev="$(cat "$STATE")"
        run xfconf-query -c "$CHANNEL" -p "$SHORTCUT_PROP" -s "$prev"
        ok "atajo restaurado: $prev"
      else
        run xfconf-query -c "$CHANNEL" -p "$SHORTCUT_PROP" -r
        ok "atajo Super+Shift+S eliminado"
      fi
      run rm -f "$STATE"
    elif [ -n "$cur" ]; then
      warn "Super+Shift+S apunta a otra cosa ($cur); no lo toco"
    fi
  fi
  if [ -e "$TARGET" ]; then run rm -f "$TARGET"; ok "borrado $TARGET"; else warn "$TARGET no existe"; fi
  if [ "$PURGE" = 1 ]; then run rm -rf "$CONF" "$CACHE"; ok "configuración y caché borradas"
  else echo "  (se conserva $CONF; usa --purge para borrarla)"; fi
  echo; ok "Listo."; exit 0
fi

# ───────────────────────────── 1. entorno ─────────────────────────────
info "Comprobando el entorno"
command -v python3 >/dev/null || die "Falta python3."
if [ "$KDE" = 1 ]; then
  ok "KDE Plasma sobre Wayland"
else
  case "${XDG_CURRENT_DESKTOP:-}" in *XFCE*) ;; *)
    die "Este instalador es para XFCE/X11 o KDE/Wayland (detectado: '${XDG_CURRENT_DESKTOP:-desconocido}', ${XDG_SESSION_TYPE:-?})." ;; esac
  [ "${XDG_SESSION_TYPE:-x11}" = "x11" ] || die "En XFCE necesita una sesión X11 (detectado: ${XDG_SESSION_TYPE})."
  [ -n "${DISPLAY:-}" ] || warn "DISPLAY vacío: ¿estás en una sesión gráfica?"
  ok "XFCE sobre X11"
fi

# ───────────────────────────── 2. dependencias ─────────────────────────────
if [ "$DEPS" = 1 ] && [ "$KDE" = 1 ]; then
  info "Dependencias"
  missing=()
  for p in python3-gobject python3-cairo gtk3 gtk-layer-shell wl-clipboard spectacle xdg-user-dirs xdg-utils librsvg2 \
           tesseract tesseract-langpack-spa tesseract-langpack-eng zbar; do
    rpm -q "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "  Faltan: ${missing[*]}"
    ask "¿Instalarlos con dnf (sudo)?" || die "Instala los paquetes que faltan o usa --no-deps."
    run sudo dnf install -y "${missing[@]}"
  else
    ok "todos los paquetes presentes"
  fi
elif [ "$DEPS" = 1 ]; then
  info "Dependencias"
  PKGS=(xfce4-screenshooter xdotool xclip libnotify-bin python3-gi gir1.2-gtk-3.0
        gir1.2-gdkpixbuf-2.0 librsvg2-common xdg-user-dirs)
  missing=()
  for p in "${PKGS[@]}"; do
    dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "  Faltan: ${missing[*]}"
    if ask "¿Instalarlos con apt (sudo)?"; then
      run sudo apt-get update -qq
      run sudo apt-get install -y "${missing[@]}"
    else
      die "Instala los paquetes que faltan o usa --no-deps si ya los tienes por otra vía."
    fi
  else
    ok "todos los paquetes presentes"
  fi
  # exo-open (acciones Abrir / Abrir carpeta de la notificación): paquete según versión de XFCE
  if ! command -v exo-open >/dev/null 2>&1; then
    warn "exo-open no está instalado (los botones Abrir/Abrir carpeta de la notificación no funcionarán)"
    if ask "¿Intentar instalar libexo-utils / exo-utils?"; then
      run sudo apt-get install -y libexo-utils 2>/dev/null || run sudo apt-get install -y exo-utils || warn "no se pudo instalar exo-open"
    fi
  fi
else
  info "Dependencias: omitidas (--no-deps)"
fi

if command -v xfconf-query >/dev/null 2>&1; then
  comp="$(xfconf-query -c xfwm4 -p /general/use_compositing 2>/dev/null || echo "?")"
  if [ "$comp" = "true" ]; then ok "compositor de xfwm4 activo (necesario para oscurecer la pantalla)"
  else warn "compositor de xfwm4 desactivado ($comp): la capa oscura no se verá. Actívalo en Ajustes > Ajustes del gestor de ventanas (retoques) > Compositor."; fi
fi

# ───────────────────────────── 3. script ─────────────────────────────
info "Instalando $APP en $TARGET"
run mkdir -p "$BIN_DIR"
if [ "$DRY" = 1 ]; then
  echo "  [dry-run] escribiría el script embebido (v$VERSION) en $TARGET"
else
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' EXIT
  cat > "$tmp" <<'KAPTUR_EOF'
@SCRIPT@
KAPTUR_EOF
  if [ -e "$TARGET" ] && ! cmp -s "$tmp" "$TARGET"; then
    cp "$TARGET" "$TARGET.bak"; warn "ya existía una versión distinta; copia en $TARGET.bak"
  fi
  install -m 0755 "$tmp" "$TARGET"
  python3 -I -m py_compile "$TARGET" || die "El script instalado no compila."
  rm -rf "$BIN_DIR/__pycache__"
  ok "instalado y comprobado"
fi
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR no está en tu PATH (el atajo usa la ruta completa, así que funciona igual)";; esac

if [ "$KDE" = 1 ]; then
  info "Servicio en segundo plano"
  if run kde_service_start; then ok "en marcha (y al iniciar sesión)"
  else warn "no ha arrancado; Kaptur funcionará igual, pero tardará más en abrirse"; fi
fi

# ───────────────────────────── 4. atajo ─────────────────────────────
if [ "$SHORTCUT" = 1 ] && [ "$KDE" = 1 ]; then
  info "Atajo Super+Shift+S"
  if [ "$DRY" = 1 ]; then
    echo "  [dry-run] crearía $DESKTOP_FILE y le daría Meta+Shift+S"
  else
    mkdir -p "$(dirname "$DESKTOP_FILE")"
    printf '[Desktop Entry]\nType=Application\nName=Kaptur\nExec=gdbus call --session -d net.local.Kaptur -o /net/local/Kaptur -m net.local.Kaptur.Open\nIcon=spectacle\nNoDisplay=true\nX-KDE-Shortcuts=Meta+Shift+S\n' > "$DESKTOP_FILE"
    kbuildsycoca6 >/dev/null 2>&1 || true
    if kde_keys take "$STATE" "$FORCE"; then ok "Super+Shift+S → $TARGET"
    else warn "asígnalo a mano en Preferencias del sistema > Teclado > Atajos"; fi
  fi
elif [ "$SHORTCUT" = 1 ]; then
  info "Atajo Super+Shift+S"
  if ! command -v xfconf-query >/dev/null 2>&1; then
    warn "xfconf-query no encontrado. Asígnalo a mano: Ajustes > Teclado > Atajos de aplicación > Añadir: $TARGET"
  else
    cur="$(xget)"
    do_set=1
    if [ -n "$cur" ] && [ "$cur" != "$TARGET" ]; then
      echo "  Super+Shift+S ya está asignado a: $cur"
      if [ "$FORCE" = 1 ] || ask "¿Reemplazarlo? (se guardará para poder restaurarlo al desinstalar)"; then
        [ "$DRY" = 1 ] || printf '%s\n' "$cur" > "$STATE"
      else
        do_set=0; warn "atajo sin cambios"
      fi
    fi
    if [ "$do_set" = 1 ]; then
      run xfconf-query -c "$CHANNEL" -p "$SHORTCUT_PROP" -n -t string -s "$TARGET"
      [ "$DRY" = 1 ] || { [ "$(xget)" = "$TARGET" ] && ok "Super+Shift+S → $TARGET" || warn "no pude verificar el atajo; asígnalo a mano desde Ajustes > Teclado"; }
    fi
  fi
else
  info "Atajo: omitido (--no-shortcut)"
fi

echo
ok "Instalación completada (v$VERSION). Pulsa ${B}Super+Shift+S${N} para abrir la barra."
echo "  Desinstalar: ./$(basename "$0") --uninstall   (añade --purge para borrar también la configuración)"
