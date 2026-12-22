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
VERSION="4.0"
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
  for p in python3-gobject python3-cairo gtk3 gtk-layer-shell wl-clipboard spectacle xdg-user-dirs xdg-utils librsvg2; do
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
#!/usr/bin/python3
# Barra de captura estilo Windows 11 para XFCE y KDE/Wayland (Super+Shift+S)
#   Kaptur            -> abre la barra
#   Kaptur --notify … -> (interno) notificación con acciones
import gi, collections, colorsys, concurrent.futures, gc, json, os, sys, subprocess, time, configparser
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gtk, Gdk, GLib, GdkX11, GdkPixbuf, Gio

CONF = os.path.expanduser("~/.config/Kaptur.ini")
CACHE = os.path.expanduser("~/.cache/Kaptur")
SHOT = "xfce4-screenshooter"
SELF = os.path.abspath(__file__)
MODES = (("Área", "region", "crop"), ("Ventana", "window", "window"),
         ("Pantalla completa", "full", "maximize"))
WAYLAND_MODES = MODES + (("Forma libre", "free", "free"), ("Gotero: copiar un color", "color", "pipette"))
DIM = 0.45  # opacidad de la capa oscura

# Iconos Feather (los mismos de react-icons/fi), en SVG incrustado.
ICONS = {
    "crop": '<path d="M6.13 1L6 16a2 2 0 0 0 2 2h15"/><path d="M1 6.13L16 6a2 2 0 0 1 2 2v15"/>',
    "window": '<rect x="2" y="4" width="20" height="16" rx="2" ry="2"/><line x1="2" y1="9" x2="22" y2="9"/>',
    "maximize": '<path d="M8 3H5a2 2 0 0 0-2 2v3m18 0V5a2 2 0 0 0-2-2h-3m0 18h3a2 2 0 0 0 2-2v-3M3 16v3a2 2 0 0 0 2 2h3"/>',
    "pipette": '<path d="M2 22l1-1h3l9-9"/><path d="M3 21v-3l9-9"/><path d="M15 6l3.400-3.400a2.100 2.100 0 1 1 3 3L18 9l.4.4a2.100 2.100 0 1 1-3 3l-3.800-3.800a2.100 2.100 0 1 1 3-3L15 6"/>',
    "free": '<path d="M12 3c5 0 9 2.6 9 6.2S17.500 15.500 12 15.500c-1.800 0-3.500-.3-4.900-.8"/><path d="M12 3C7 3 3 5.600 3 9.200c0 2 1.200 3.800 3.200 4.900"/><circle cx="6.500" cy="15.500" r="2"/><path d="M7 17.500c.5 1.500 0 3-1.500 4"/>',
    "clipboard": '<path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"/><rect x="8" y="2" width="8" height="4" rx="1" ry="1"/>',
    "save": '<path d="M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z"/><polyline points="17 21 17 13 7 13 7 21"/><polyline points="7 3 7 8 15 8"/>',
    "folder": '<path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>',
    "settings": '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
    "x": '<line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>',
}


def icon(name, color="#eeeeee", size=18):
    """Gtk.Image con un icono Feather dibujado desde SVG (sin emojis)."""
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 24 24" '
           'fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" '
           'stroke-linejoin="round">%s</svg>' % (size, size, color, ICONS[name]))
    loader = GdkPixbuf.PixbufLoader.new_with_type("svg")
    loader.write(svg.encode())
    loader.close()
    return Gtk.Image.new_from_pixbuf(loader.get_pixbuf())


def set_icon(button, name, color="#eeeeee", label=None):
    button.set_image(icon(name, color))
    button.set_always_show_image(True)
    if label is not None:
        button.set_label(label)
EXT = {"png": ".png", "jpeg": ".jpg", "webp": ".webp"}
NAMES = {"png": "PNG", "jpeg": "JPG", "webp": "WebP"}


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()


def is_wayland():
    return os.environ.get("XDG_SESSION_TYPE") == "wayland" or bool(os.environ.get("WAYLAND_DISPLAY"))


def norm_rect(x0, y0, x1, y1):
    return (min(x0, x1), min(y0, y1), abs(x1 - x0), abs(y1 - y0))


def window_at(windows, px, py):
    """Rectángulo de la ventana más alta en (px, py); `windows` va de abajo a arriba."""
    for x, y, w, h in reversed(windows):
        if x <= px < x + w and y <= py < y + h:
            return (x, y, w, h)
    return None


def color_text(rgb, fmt):
    if fmt == "hex":
        return "#%02X%02X%02X" % rgb
    if fmt == "rgb":
        return "rgb(%d, %d, %d)" % rgb
    h, l, s = colorsys.rgb_to_hls(*(v / 255 for v in rgb))
    return "hsl(%d, %d%%, %d%%)" % (round(h * 360) % 360, round(s * 100), round(l * 100))


def overlap(a, b):
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


# Un monitor congelado: posición lógica y su imagen (cairo) a resolución real.
Shot = collections.namedtuple("Shot", "x y w h scale surface")


def pixbuf_surface(pix, w, h):
    """Pixbuf -> superficie cairo de w x h píxeles."""
    surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
    cr = cairo.Context(surf)
    cr.scale(w / pix.get_width(), h / pix.get_height())
    Gdk.cairo_set_source_pixbuf(cr, pix, 0, 0)
    cr.paint()
    surf.flush()
    return surf


class Frozen:
    """Todas las pantallas congeladas. windows: [(x, y, w, h)] de abajo a arriba."""

    def __init__(self, shots, windows=(), cursor=None):
        self.shots, self.windows, self.cursor = shots, windows, cursor

    def bounds(self):
        x, y = min(s.x for s in self.shots), min(s.y for s in self.shots)
        return (x, y, max(s.x + s.w for s in self.shots) - x,
                max(s.y + s.h for s in self.shots) - y)

    def shot_at(self, x, y):
        for s in self.shots:
            if s.x <= x < s.x + s.w and s.y <= y < s.y + s.h:
                return s
        return None

    def pixel(self, x, y):
        """(monitor, columna, fila, (r, g, b)) del píxel real bajo (x, y), o None."""
        s = self.shot_at(x, y)
        if not s:
            return None
        col = min(int((x - s.x) * s.scale), s.surface.get_width() - 1)
        row = min(int((y - s.y) * s.scale), s.surface.get_height() - 1)
        i = row * s.surface.get_stride() + col * 4
        b, g, r = s.surface.get_data()[i:i + 3]
        return s, col, row, (r, g, b)

    def crop(self, rect, points=None):
        """Recorte a la resolución real del monitor más nítido que toque.
        Con `points`, solo lo de dentro del trazo; el resto queda transparente."""
        bx, by, bw, bh = self.bounds()
        x, y = max(rect[0], bx), max(rect[1], by)
        w = min(rect[0] + rect[2], bx + bw) - x
        h = min(rect[1] + rect[3], by + bh) - y
        shots = [s for s in self.shots if overlap((x, y, w, h), s[:4])]
        f = max((s.scale for s in shots), default=1)
        pw, ph = max(1, round(w * f)), max(1, round(h * f))
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32 if points else cairo.FORMAT_RGB24, pw, ph)
        cr = cairo.Context(surf)
        if points:
            for px, py in points:
                cr.line_to((px - x) * f, (py - y) * f)
            cr.close_path()
            cr.clip()
        for s in shots:
            cr.save()
            cr.translate(round((s.x - x) * f), round((s.y - y) * f))
            cr.scale(f / s.scale, f / s.scale)
            cr.set_source_surface(s.surface, 0, 0)
            cr.get_source().set_extend(cairo.EXTEND_PAD)  # al ampliar, no mezclar el borde
            cr.rectangle(0, 0, s.surface.get_width(), s.surface.get_height())
            cr.fill()
            cr.restore()
        return Gdk.pixbuf_get_from_surface(surf, 0, 0, pw, ph)


KWIN_JS = """
var ws = workspace.stackingOrder.filter(function (w) {
    return !w.minimized && !w.deleted && w.opacity > 0 && !(w.skipTaskbar && w.skipSwitcher)
        && (w.normalWindow || w.dialog || w.utility)
        && (w.onAllDesktops || w.desktops.indexOf(workspace.currentDesktop) >= 0);
}).map(function (w) { var g = w.frameGeometry; return [g.x, g.y, g.width, g.height]; });
var sc = workspace.screens.map(function (s) {
    var g = s.geometry; return [g.x, g.y, g.width, g.height, s.devicePixelRatio, s.name]; });
var c = workspace.cursorPos;
callDBus("%s", "/Kaptur", "net.local.Kaptur", "Layout", JSON.stringify([sc, ws, [c.x, c.y]]));
"""


def kwin_layout():
    """(monitores, ventanas, cursor) según KWin; Wayland no deja preguntarlo de otra forma."""
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop, got = GLib.MainLoop(), []

    def on_call(_c, _s, _p, _i, _m, params, inv):
        inv.return_value(None)
        got.append(json.loads(params.unpack()[0]))
        loop.quit()

    node = Gio.DBusNodeInfo.new_for_xml(
        '<node><interface name="net.local.Kaptur"><method name="Layout">'
        '<arg type="s" direction="in"/></method></interface></node>')
    reg = bus.register_object("/Kaptur", node.interfaces[0], on_call, None, None)
    path, name = os.path.join(CACHE, "layout.js"), "kaptur-%d" % os.getpid()
    with open(path, "w") as f:
        f.write(KWIN_JS % bus.get_unique_name())

    def kwin(obj, iface, method, args=None):
        return bus.call_sync("org.kde.KWin", obj, "org.kde.kwin." + iface, method, args,
                             None, Gio.DBusCallFlags.NONE, 2000, None).unpack()
    try:
        num = kwin("/Scripting", "Scripting", "loadScript", GLib.Variant("(ss)", (path, name)))[0]
        kwin("/Scripting/Script%d" % num, "Script", "run")
        if not got:
            timer = GLib.timeout_add(1500, loop.quit)
            loop.run()
            if got:
                GLib.source_remove(timer)
        kwin("/Scripting", "Scripting", "unloadScript", GLib.Variant("(s)", (name,)))
    except GLib.Error as e:
        print("Kaptur: KWin no da la lista de ventanas:", e.message, file=sys.stderr)
    bus.unregister_object(reg)
    if got:
        return [tuple(v) for v in got[0][0]], [tuple(v) for v in got[0][1]], tuple(got[0][2])
    disp = Gdk.Display.get_default()  # sin KWin: monitores de GDK y ninguna ventana
    mons = [disp.get_monitor(i) for i in range(disp.get_n_monitors())]
    return [(m.get_geometry().x, m.get_geometry().y, m.get_geometry().width,
             m.get_geometry().height, m.get_scale_factor(), None) for m in mons], [], None


def kwin_shot(screen, pointer):
    """Captura un monitor pidiéndosela a KWin (decenas de ms). Lanza excepción si no puede."""
    x, y, w, h, _scale, name = screen
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    rfd, wfd = os.pipe()
    with open(rfd, "rb") as pipe:
        fds = Gio.UnixFDList.new()
        try:
            fds.append(wfd)  # duplica el descriptor
        finally:
            os.close(wfd)
        opts = {"native-resolution": GLib.Variant("b", True),
                "include-cursor": GLib.Variant("b", pointer)}
        res, _fds = bus.call_with_unix_fd_list_sync(
            "org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2",
            "CaptureScreen", GLib.Variant("(sa{sv}h)", (name, opts, 0)), None,
            Gio.DBusCallFlags.NONE, 3000, fds, None)
        del fds  # cierra nuestra copia: si no, la lectura no terminaría nunca
        data = bytearray(pipe.read())
    info = res.unpack()[0]
    pw, ph, stride, fmt = info["width"], info["height"], info["stride"], info["format"]
    if len(data) != stride * ph:
        raise ValueError("imagen incompleta")
    if fmt in (4, 5, 6):  # QImage RGB32 / ARGB32: igual que cairo
        surf = cairo.ImageSurface.create_for_data(data, cairo.FORMAT_RGB24, pw, ph, stride)
    elif fmt in (16, 17, 18):  # QImage RGBX8888 / RGBA8888: igual que GdkPixbuf
        data[3::4] = b"\xff" * (len(data) // 4)  # el cuarto canal no es transparencia
        surf = pixbuf_surface(GdkPixbuf.Pixbuf.new_from_bytes(
            GLib.Bytes.new(bytes(data)), GdkPixbuf.Colorspace.RGB, True, 8, pw, ph, stride), pw, ph)
    else:
        raise ValueError("formato de imagen %d no previsto" % fmt)
    return Shot(x, y, w, h, pw / w, surf)


def spectacle_shots(screens, pointer):
    """Plan B, lento: una captura de todo el escritorio con Spectacle, repartida por monitor."""
    out = os.path.join(os.environ.get("XDG_RUNTIME_DIR", CACHE), "kaptur-%d.ppm" % os.getpid())
    # -i: proceso propio; si no, una instancia abierta responde antes de escribir
    cmd = ["spectacle", "-i", "-b", "-n", "-f"] + (["-p"] if pointer else []) + ["-o", out]
    try:
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        pix = GdkPixbuf.Pixbuf.new_from_file(out)
    except (OSError, subprocess.TimeoutExpired, GLib.Error) as e:
        raise RuntimeError("no se ha podido capturar la pantalla: %s" % e)
    finally:
        if os.path.exists(out):
            os.remove(out)
    left, top = min(s[0] for s in screens), min(s[1] for s in screens)
    f = pix.get_width() / (max(s[0] + s[2] for s in screens) - left)
    return [Shot(x, y, w, h, scale, pixbuf_surface(
        crop_to_rect(pix, *(round(v * f) for v in (x - left, y - top, w, h))),
        round(w * scale), round(h * scale))) for x, y, w, h, scale, _name in screens]


def freeze(pointer):
    """Congela todas las pantallas a la vez."""
    screens, windows, cursor = kwin_layout()
    try:
        with concurrent.futures.ThreadPoolExecutor(len(screens)) as pool:
            shots = list(pool.map(lambda s: kwin_shot(s, pointer), screens))
    except (GLib.Error, ValueError, TypeError, OSError) as e:
        print("Kaptur: captura directa no disponible, uso Spectacle:", e, file=sys.stderr)
        shots = spectacle_shots(screens, pointer)
    return Frozen(shots, windows, cursor)


LayerShell = None  # GtkLayerShell, solo en Wayland


def load_layer_shell():
    global LayerShell, cairo
    import cairo
    try:
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import GtkLayerShell
    except (ValueError, ImportError):
        sys.exit("Kaptur: falta gtk-layer-shell (sudo dnf install gtk-layer-shell)")
    if not GtkLayerShell.is_supported():
        sys.exit("Kaptur: este compositor Wayland no admite layer-shell")
    LayerShell = GtkLayerShell


def pictures():
    return run(["xdg-user-dir", "PICTURES"]) or os.path.expanduser("~")


# ───────────────────────── configuración ─────────────────────────
class Config:
    def __init__(self):
        self.cp = configparser.ConfigParser(interpolation=None)  # el patrón lleva '%'
        self.cp.read(CONF)
        s = self.cp["main"] if self.cp.has_section("main") else {}
        g = lambda k, d: s.get(k, d) if hasattr(s, "get") else d
        old = g("dest", "")  # migración desde la v1/v2
        self.mode = g("mode", "region")
        # en Wayland no se empieza en pantalla completa: capturaría nada más abrir
        if self.mode not in (("region", "window", "free") if LayerShell
                             else ("region", "window", "full")):
            self.mode = "region"
        self.to_clip = self._b(g("to_clip", "0" if old == "file" else "1"))
        self.to_file = self._b(g("to_file", "1" if old == "file" else "0"))
        if not (self.to_clip or self.to_file):
            self.to_clip = True
        self.folder = g("folder", "") or pictures()
        self.pattern = g("pattern", "") or "Screenshot_%F_%H_%M_%S"
        self.fmt = g("fmt", "png")
        if self.fmt not in EXT:
            self.fmt = "png"
        try:
            self.quality = max(1, min(100, int(g("quality", "90"))))
        except ValueError:
            self.quality = 90
        self.pointer = self._b(g("pointer", "0"))
        self.notify = self._b(g("notify", "1"))
        self.color = g("color", "hex")
        if self.color not in ("hex", "rgb", "hsl"):
            self.color = "hex"
        try:
            self.monitor = int(g("monitor", "-1"))
        except ValueError:
            self.monitor = -1

    @staticmethod
    def _b(v):
        return str(v).lower() in ("1", "true", "yes", "on")

    def save(self):
        self.cp["main"] = {
            "mode": self.mode, "to_clip": int(self.to_clip), "to_file": int(self.to_file),
            "folder": self.folder, "pattern": self.pattern, "fmt": self.fmt,
            "quality": str(self.quality), "pointer": int(self.pointer),
            "notify": int(self.notify), "monitor": str(self.monitor), "color": self.color}
        os.makedirs(os.path.dirname(CONF), exist_ok=True)
        with open(CONF, "w") as f:
            self.cp.write(f)


# ───────────────────── post-proceso de la captura ─────────────────────
def crop_to_rect(pixbuf, x, y, w, h):
    """Recorta un pixbuf a (x,y,w,h) limitando al tamaño real de la imagen."""
    x = max(0, min(x, pixbuf.get_width() - 1))
    y = max(0, min(y, pixbuf.get_height() - 1))
    w = max(1, min(w, pixbuf.get_width() - x))
    h = max(1, min(h, pixbuf.get_height() - y))
    return pixbuf.new_subpixbuf(x, y, w, h)


def monitor_rect(index):
    """Rectángulo (en píxeles de dispositivo) del monitor `index`, o None."""
    disp = Gdk.Display.get_default()
    if index < 0 or index >= disp.get_n_monitors():
        return None
    m = disp.get_monitor(index)
    g, sc = m.get_geometry(), m.get_scale_factor()
    return (g.x * sc, g.y * sc, g.width * sc, g.height * sc)


def unique_path(folder, base, ext):
    path = os.path.join(folder, base + ext)
    n = 1
    while os.path.exists(path):
        path = os.path.join(folder, "%s_%d%s" % (base, n, ext))
        n += 1
    return path


def save_pixbuf(pixbuf, path, fmt, quality):
    if fmt == "jpeg" and pixbuf.get_has_alpha():  # JPG no tiene transparencia
        pixbuf = pixbuf.composite_color_simple(
            pixbuf.get_width(), pixbuf.get_height(), GdkPixbuf.InterpType.NEAREST,
            255, 8, 0xffffff, 0xffffff)
    if fmt == "png":
        pixbuf.savev(path, "png", [], [])
    else:
        pixbuf.savev(path, fmt, ["quality"], [str(quality)])


def copy_png_to_clipboard(png_path):
    cmd = (["wl-copy", "--type", "image/png"] if is_wayland()
           else ["xclip", "-selection", "clipboard", "-t", "image/png"])
    # sin tuberías de salida: wl-copy se queda en segundo plano y las bloquearía
    with open(png_path, "rb") as f:
        subprocess.run(cmd, stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def copy_color(cfg, text):
    subprocess.run(["wl-copy", "--", text], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if cfg.notify:
        Gio.bus_get_sync(Gio.BusType.SESSION, None).call(
            "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
            "org.freedesktop.Notifications", "Notify",
            GLib.Variant("(susssasa{sv}i)", ("Kaptur", 0, "color-picker", "Color copiado",
                                             text, [], {}, 3000)),
            None, Gio.DBusCallFlags.NONE, -1, None, None)


def finish(cfg, tmp, m):
    """Recorta/convierte, guarda y/o copia. Devuelve (ruta_guardada|None, png_cache)."""
    pix = GdkPixbuf.Pixbuf.new_from_file(tmp)
    if m == "full":
        r = monitor_rect(cfg.monitor)
        if r:
            pix = crop_to_rect(pix, *r)
    return deliver(cfg, pix)


def deliver(cfg, pix):
    """Guarda y/o copia el recorte. Devuelve (ruta_guardada|None, png_cache)."""
    os.makedirs(CACHE, exist_ok=True)
    png = os.path.join(CACHE, "last.png")
    pix.savev(png, "png", [], [])
    saved = None
    if cfg.to_file:
        os.makedirs(cfg.folder, exist_ok=True)
        base = time.strftime(cfg.pattern)
        saved = unique_path(cfg.folder, base, EXT[cfg.fmt])
        save_pixbuf(pix, saved, cfg.fmt, cfg.quality)
    if cfg.to_clip:
        copy_png_to_clipboard(png)
    return saved, png


# ───────────────────── notificación con acciones ─────────────────────
def notify_main(image, folder, clip):
    """Proceso hijo: muestra la notificación y atiende sus botones."""
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    N = "org.freedesktop.Notifications"
    actions = ["open", "Abrir"]
    if folder:
        actions += ["folder", "Abrir carpeta"]
    actions += ["copy", "Copiar"]
    summary = "Captura guardada" if folder else "Captura copiada al portapapeles"
    body = image if folder else "Pulsa Copiar para volver a copiarla"
    nid = bus.call_sync(
        N, "/org/freedesktop/Notifications", N, "Notify",
        GLib.Variant("(susssasa{sv}i)",
                     ("Kaptur", 0, image, summary, body, actions, {}, -1)),
        GLib.VariantType("(u)"), Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
    loop = GLib.MainLoop()

    def on_signal(_c, _s, _p, _i, name, params):
        args = params.unpack()
        if args[0] != nid:
            return
        if name == "ActionInvoked":
            act = args[1]
            opener = "xdg-open" if is_wayland() else "exo-open"
            if act == "open":
                subprocess.Popen([opener, image])
            elif act == "folder":
                subprocess.Popen([opener, folder])
            elif act == "copy":
                copy_png_to_clipboard(os.path.join(CACHE, "last.png"))
            loop.quit()
        elif name == "NotificationClosed":
            loop.quit()

    bus.signal_subscribe(N, N, None, "/org/freedesktop/Notifications", None,
                         Gio.DBusSignalFlags.NONE, on_signal)
    GLib.timeout_add_seconds(20, loop.quit)
    loop.run()


# ───────────────────────────── interfaz ─────────────────────────────
class Dim(Gtk.Window):
    """Capa negra translúcida a pantalla completa, detrás de la barra.
    En modo ventana resalta la ventana bajo el cursor y avisa del clic."""

    def __init__(self, on_pick):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.on_pick = on_pick
        self.pick = False
        self.hover = None  # (xid, x, y, w, h)
        self.set_app_paintable(True)
        self.set_decorated(False)
        self.set_accept_focus(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_keep_above(True)
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)
        self.add_events(Gdk.EventMask.POINTER_MOTION_MASK |
                        Gdk.EventMask.BUTTON_PRESS_MASK |
                        Gdk.EventMask.LEAVE_NOTIFY_MASK)
        self.connect("draw", self.on_draw)
        self.connect("motion-notify-event", self.on_motion)
        self.connect("button-press-event", self.on_click)
        self.connect("leave-notify-event", self.on_leave)
        scr = self.get_screen()
        self.move(0, 0)
        self.resize(scr.get_width(), scr.get_height())
        self.skip = set()  # xids que no se pueden elegir (barra, capa)

    def set_pick(self, on):
        self.pick = on
        self.hover = None
        gw = self.get_window()
        if gw:
            gw.set_cursor(Gdk.Cursor.new_for_display(
                Gdk.Display.get_default(), Gdk.CursorType.CROSSHAIR) if on else None)
        self.queue_draw()

    def on_draw(self, _w, cr):
        cr.set_operator(1)  # SOURCE
        cr.set_source_rgba(0, 0, 0, DIM)
        cr.paint()
        if self.hover:
            _, x, y, w, h = self.hover
            cr.set_operator(0)  # CLEAR: deja ver la ventana sin oscurecer
            cr.rectangle(x, y, w, h)
            cr.fill()
            cr.set_operator(2)  # OVER
            cr.set_source_rgba(0.30, 0.64, 1.0, 1.0)
            cr.set_line_width(3)
            cr.rectangle(x + 1.5, y + 1.5, w - 3, h - 3)
            cr.stroke()
        return False

    def window_at(self, px, py):
        stack = self.get_screen().get_window_stack() or []
        for win in reversed(stack):  # de arriba a abajo
            try:
                if win.get_xid() in self.skip or not win.is_viewable():
                    continue
                if win.get_state() & Gdk.WindowState.ICONIFIED:
                    continue
                if win.get_type_hint() in (Gdk.WindowTypeHint.DOCK,
                                           Gdk.WindowTypeHint.DESKTOP):
                    continue
                r = win.get_frame_extents()
            except Exception:
                continue
            if r.x <= px < r.x + r.width and r.y <= py < r.y + r.height:
                return (win.get_xid(), r.x, r.y, r.width, r.height)
        return None

    def on_motion(self, _w, ev):
        if not self.pick:
            return
        h = self.window_at(int(ev.x_root), int(ev.y_root))
        if h != self.hover:
            self.hover = h
            self.queue_draw()

    def on_leave(self, *_):
        if self.hover:
            self.hover = None
            self.queue_draw()

    def on_click(self, _w, ev):
        if self.pick and ev.button == 1 and self.hover:
            self.on_pick(self.hover[0])
        return True


class Controls:
    """Lo que comparten la barra de X11 y la de Wayland."""

    def dest_buttons(self, box):
        cfg = self.cfg
        self.t_clip = Gtk.ToggleButton()
        self.t_file = Gtk.ToggleButton()
        set_icon(self.t_clip, "clipboard")
        set_icon(self.t_file, "save")
        self.t_clip.set_tooltip_text("Copiar al portapapeles")
        self.t_file.set_tooltip_text("Guardar como archivo")
        self.t_clip.set_active(cfg.to_clip)
        self.t_file.set_active(cfg.to_file)
        for t, key in ((self.t_clip, "to_clip"), (self.t_file, "to_file")):
            t.set_can_focus(False)
            t.connect("toggled", self.on_dest, key)
            box.pack_start(t, False, False, 0)

    def settings_grid(self):
        cfg = self.cfg
        grid = Gtk.Grid(column_spacing=14, row_spacing=10)
        grid.set_border_width(14)
        row = [0]

        def add(label, widget):
            lb = Gtk.Label(label=label, xalign=0)
            grid.attach(lb, 0, row[0], 1, 1)
            widget.set_halign(Gtk.Align.END)
            grid.attach(widget, 1, row[0], 1, 1)
            row[0] += 1
            return lb

        def switch(key):
            sw = Gtk.Switch()
            sw.set_active(getattr(cfg, key))
            sw.connect("notify::active", lambda s, _p: self.set_opt(key, s.get_active()))
            return sw

        # en Wayland la pantalla ya está congelada: se aplica al volver a abrir la barra
        add("Incluir puntero (próxima captura)" if LayerShell else "Incluir puntero del ratón",
            switch("pointer"))
        add("Notificación con acciones", switch("notify"))

        combo = Gtk.ComboBoxText()
        avail = {f.get_name() for f in GdkPixbuf.Pixbuf.get_formats() if f.is_writable()}
        fmts = [f for f in ("png", "jpeg", "webp") if f in avail] or ["png"]
        for f in fmts:
            combo.append(f, NAMES[f])
        combo.set_active_id(cfg.fmt if cfg.fmt in fmts else fmts[0])
        add("Formato", combo)

        spin = Gtk.SpinButton.new_with_range(10, 100, 5)
        spin.set_value(cfg.quality)
        spin.connect("value-changed", lambda s: self.set_opt("quality", int(s.get_value())))
        qlabel = add("Calidad", spin)

        def fmt_changed(c):
            self.set_opt("fmt", c.get_active_id())
            lossy = c.get_active_id() != "png"
            spin.set_sensitive(lossy)
            qlabel.set_sensitive(lossy)
        combo.connect("changed", fmt_changed)
        fmt_changed(combo)

        if LayerShell:
            cc = Gtk.ComboBoxText()
            for f in ("hex", "rgb", "hsl"):
                cc.append(f, f.upper())
            cc.set_active_id(cfg.color)
            cc.connect("changed", lambda c: self.set_opt("color", c.get_active_id()))
            add("Color del gotero", cc)

        entry = Gtk.Entry()
        entry.set_width_chars(24)
        entry.set_text(cfg.pattern)
        entry.set_tooltip_text("Patrón strftime, p. ej. Captura_%F_%H-%M-%S")
        entry.connect("changed", lambda e: self.set_opt("pattern", e.get_text() or "Screenshot_%F_%H_%M_%S"))
        add("Nombre del archivo", entry)

        self.l_folder = Gtk.Button()
        set_icon(self.l_folder, "folder")
        self.l_folder.set_can_focus(False)
        self.l_folder.set_tooltip_text("Cambiar la carpeta donde se guardan las capturas")
        self.l_folder.connect("clicked", self.on_folder)
        add("Carpeta", self.l_folder)
        self.refresh_folder_btn()

        # monitor (solo si hay varios)
        disp = Gdk.Display.get_default()
        if disp.get_n_monitors() > 1:
            mc = Gtk.ComboBoxText()
            mc.append("-1", "Todos")
            for i in range(disp.get_n_monitors()):
                mc.append(str(i), "%d: %s" % (i + 1, disp.get_monitor(i).get_model() or "monitor"))
            mc.set_active_id(str(cfg.monitor) if 0 <= cfg.monitor < disp.get_n_monitors() else "-1")
            mc.connect("changed", lambda c: self.set_opt("monitor", int(c.get_active_id())))
            add("Monitor (pantalla completa)", mc)

        grid.show_all()
        return grid

    def set_opt(self, key, value):
        setattr(self.cfg, key, value)
        self.cfg.save()

    def refresh_folder_btn(self):
        if hasattr(self, "l_folder"):
            home = os.path.expanduser("~")
            p = self.cfg.folder
            p = "~" + p[len(home):] if p.startswith(home) else p
            self.l_folder.set_label(p if len(p) <= 30 else "…" + p[-29:])

    def mark(self, m):
        for k, b in self.buttons.items():
            ctx = b.get_style_context()
            (ctx.add_class if k == m else ctx.remove_class)("sel")

    def on_dest(self, btn, key):
        if getattr(self, "_busy", False):
            return
        setattr(self.cfg, key, btn.get_active())
        if not (self.cfg.to_clip or self.cfg.to_file):
            # no se permite apagar los dos: reactivar el que se acaba de apagar
            self._busy = True
            btn.set_active(True)
            self._busy = False
            setattr(self.cfg, key, True)
        self.cfg.save()
        self.refresh_folder_btn()

    def announce(self, saved, png):
        if self.cfg.notify:
            subprocess.Popen(
                [sys.executable, SELF, "--notify", saved or png,
                 os.path.dirname(saved) if saved else "", "1" if self.cfg.to_clip else "0"],
                start_new_session=True, stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL)


class Bar(Controls, Gtk.Window):
    def __init__(self, cfg):
        super().__init__(title="Captura")
        self.cfg = cfg
        self.dim = Dim(self.capture_window)
        self.dim.show_all()

        self.set_type_hint(Gdk.WindowTypeHint.DIALOG)
        self.set_decorated(False)
        self.set_keep_above(True)
        self.set_resizable(False)
        self.set_border_width(8)
        self.connect("key-press-event", self.on_key)
        self.connect("destroy", Gtk.main_quit)

        css = Gtk.CssProvider()
        css.load_from_data(b"""
            window.bar { background: #2b2b2f; border: 1px solid #555; border-radius: 10px; }
            button {
                color: #eee; background: #3a3a40; border: 2px solid transparent; padding: 8px 14px; }
            button:hover { background: #4a4a52; }
            button.sel, button.toggle:checked { border-color: #4da3ff; background: #44454d; }
            button:disabled { color: #777; }
            window.bar label { color: #eee; }
            window.bar entry, window.bar spinbutton { color: #eee; background: #1f1f23; }
            separator { background: #555; }
        """)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.get_style_context().add_class("bar")

        box = Gtk.Box(spacing=8)
        self.add(box)

        # modos
        self.buttons = {}
        for label, m, ic in MODES:
            b = Gtk.Button()
            set_icon(b, ic, label=label)
            b.set_can_focus(False)
            b.connect("clicked", self.on_mode_click, m)
            box.pack_start(b, False, False, 0)
            self.buttons[m] = b
        self.mark(cfg.mode)

        box.pack_start(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL), False, False, 4)

        # destinos (toggles independientes: ambos = portapapeles + archivo)
        self.dest_buttons(box)

        # ajustes (popover con toggles)
        self.gear = Gtk.ToggleButton()
        set_icon(self.gear, "settings")
        self.gear.set_can_focus(False)
        self.gear.set_tooltip_text("Ajustes")
        self.settings = self.build_settings(self.gear)
        self.gear.connect("toggled", self.toggle_settings)
        box.pack_start(self.gear, False, False, 0)

        x = Gtk.Button()
        set_icon(x, "x")
        x.set_can_focus(False)
        x.connect("clicked", lambda *_: Gtk.main_quit())
        box.pack_start(x, False, False, 0)

        self.show_all()
        self.place()
        self.present_with_time(Gtk.get_current_event_time())
        GLib.timeout_add(80, self.after_show)

    # ── ajustes ──
    def build_settings(self, relative):
        # Ventana propia (un popover quedaba recortado por la altura de la barra)
        win = Gtk.Window()
        win.set_decorated(False)
        win.set_type_hint(Gdk.WindowTypeHint.DIALOG)
        win.set_keep_above(True)
        win.set_resizable(False)
        win.set_transient_for(self)
        win.get_style_context().add_class("bar")
        win.connect("delete-event", lambda w, _e: w.hide_on_delete())
        win.connect("key-press-event", self.on_settings_key)
        win.add(self.settings_grid())
        return win

    def on_settings_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:  # Esc cierra solo los ajustes
            self.gear.set_active(False)
            return True
        return False

    def toggle_settings(self, btn):
        win = self.settings
        if not btn.get_active():
            win.hide()
            self.force_focus()
            return
        win.show_all()
        bx, by = self.get_position()
        bw, bh = self.get_size()
        ww, _ = win.get_size()
        win.move(bx + bw - ww, by + bh + 8)
        try:
            self.dim.skip.add(win.get_window().get_xid())
        except Exception:
            pass
        win.present_with_time(Gtk.get_current_event_time())

    # ── ayudas ──
    def place(self):
        disp = Gdk.Display.get_default()
        _s, px, py = disp.get_default_seat().get_pointer().get_position()
        g = disp.get_monitor_at_point(px, py).get_geometry()
        w, _ = self.get_size()
        self.move(g.x + (g.width - w) // 2, g.y + 24)

    def force_focus(self):
        # xfwm4 impide robar el foco al lanzar desde un atajo: lo forzamos
        try:
            xid = str(self.get_window().get_xid())
            subprocess.run(["xdotool", "windowactivate", "--sync", xid],
                           timeout=2, capture_output=True)
            subprocess.run(["xdotool", "windowfocus", xid],
                           timeout=2, capture_output=True)
        except Exception:
            pass

    def after_show(self):
        try:
            self.dim.skip = {self.get_window().get_xid(), self.dim.get_window().get_xid()}
        except Exception:
            pass
        self.force_focus()
        self.dim.set_pick(self.cfg.mode == "window")
        return False

    def select(self, m):
        self.cfg.mode = m
        self.cfg.save()
        self.mark(m)
        self.dim.set_pick(m == "window")

    # ── eventos ──
    def on_mode_click(self, _b, m):
        self.select(m)
        if m != "window":  # ventana espera al clic sobre la ventana elegida
            self.capture(m)

    def on_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            Gtk.main_quit()
        elif ev.keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            if self.cfg.mode != "window":
                self.capture(self.cfg.mode)
        elif ev.keyval in (Gdk.KEY_Left, Gdk.KEY_Right):
            order = [m for _, m, _i in MODES]
            i = order.index(self.cfg.mode) + (1 if ev.keyval == Gdk.KEY_Right else -1)
            self.select(order[i % len(order)])

    def on_folder(self, _b):
        self.dim.hide()
        dlg = Gtk.FileChooserDialog(
            title="Carpeta donde guardar las capturas", transient_for=self,
            action=Gtk.FileChooserAction.SELECT_FOLDER)
        dlg.add_buttons("Cancelar", Gtk.ResponseType.CANCEL, "Elegir", Gtk.ResponseType.OK)
        dlg.set_keep_above(True)
        dlg.set_filename(self.cfg.folder)
        if dlg.run() == Gtk.ResponseType.OK and dlg.get_filename():
            self.cfg.folder = dlg.get_filename()
            self.cfg.save()
            self.refresh_folder_btn()
        dlg.destroy()
        self.dim.show()
        self.dim.set_pick(self.cfg.mode == "window")
        self.present_with_time(Gtk.get_current_event_time())
        GLib.timeout_add(80, lambda: (self.force_focus(), False)[1])

    def capture_window(self, xid):
        self.capture("window", xid)

    def capture(self, m, xid=None):
        cfg = self.cfg
        self.settings.hide()
        self.hide()
        self.dim.hide()
        while Gtk.events_pending():
            Gtk.main_iteration()
        if m == "window" and xid:
            subprocess.run(["xdotool", "windowactivate", "--sync", str(xid)],
                           capture_output=True)
        time.sleep(0.35)

        os.makedirs(CACHE, exist_ok=True)
        tmp = os.path.join(CACHE, "tmp.png")
        if os.path.exists(tmp):
            os.remove(tmp)
        cmd = [SHOT, {"region": "-r", "window": "-w", "full": "-f"}[m]]
        if cfg.pointer:
            cmd.append("-m")
        cmd += ["-s", tmp]
        subprocess.run(cmd, capture_output=True)

        if os.path.exists(tmp):  # si se cancela la selección no hay archivo
            saved, png = finish(cfg, tmp, m)
            os.remove(tmp)
            self.announce(saved, png)
        Gtk.main_quit()


# ───────────────────────── interfaz en Wayland ─────────────────────────
W11_CSS = b"""
    .kaptur { background: #202020; border: 1px solid #3c3c3c; border-radius: 8px; color: #eee; }
    .kaptur label { color: #eee; }
    .kaptur button { color: #eee; background: transparent; background-image: none;
        box-shadow: none; border: none; border-bottom: 3px solid transparent;
        border-radius: 5px; padding: 8px 10px 5px 10px; }
    .kaptur button:hover { background: #333333; }
    .kaptur button.sel, .kaptur button.toggle:checked {
        background: #2d2d2d; border-bottom-color: #4cc2ff; }
    .kaptur button:disabled { color: #777; }
    .kaptur entry, .kaptur spinbutton { color: #eee; background: #1a1a1a; }
    .kaptur separator { background: #3c3c3c; }
"""
LOUPE_N, LOUPE_CELL = 11, 12  # píxeles ampliados por lado y tamaño de cada uno
LOUPE_W, LOUPE_H = LOUPE_N * LOUPE_CELL + 8, LOUPE_N * LOUPE_CELL + 52


def loupe_rect(x, y, geo):
    """Sitio de la lupa junto al cursor, sin salirse del monitor `geo`."""
    lx = x + 20 if x + 20 + LOUPE_W <= geo[0] + geo[2] else x - 20 - LOUPE_W
    ly = y + 20 if y + 20 + LOUPE_H <= geo[1] + geo[3] else y - 20 - LOUPE_H
    return (lx, ly, LOUPE_W, LOUPE_H)


class Snip(Gtk.Window):
    """Un monitor de la pantalla congelada, donde se elige qué capturar."""

    def __init__(self, bar, monitor, keyboard):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.bar = bar
        g = monitor.get_geometry()
        self.geo = (g.x, g.y, g.width, g.height)
        self.set_app_paintable(True)
        self.set_decorated(False)
        ls = LayerShell
        ls.init_for_window(self)
        # "dock": con un nombre propio, KWin la trata como ventana normal y la anima
        ls.set_namespace(self, "dock")
        # OVERLAY: por encima también de las aplicaciones a pantalla completa
        ls.set_layer(self, ls.Layer.OVERLAY)
        for edge in (ls.Edge.LEFT, ls.Edge.RIGHT, ls.Edge.TOP, ls.Edge.BOTTOM):
            ls.set_anchor(self, edge, True)
        ls.set_exclusive_zone(self, -1)
        ls.set_monitor(self, monitor)
        ls.set_keyboard_mode(self, ls.KeyboardMode.EXCLUSIVE if keyboard else ls.KeyboardMode.NONE)
        self.image = self.render(monitor.get_scale_factor())
        self.layers = Gtk.Overlay()
        self.add(self.layers)
        self.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
                        Gdk.EventMask.BUTTON_RELEASE_MASK)
        self.connect("draw", self.on_draw)
        self.connect("realize", lambda *_: self.get_window().set_cursor(
            Gdk.Cursor.new_from_name(self.get_display(), "crosshair")))
        self.connect("key-press-event", bar.on_key)
        at = lambda ev: (g.x + ev.x, g.y + ev.y)
        self.connect("button-press-event", lambda _w, ev: bar.press(ev.button, *at(ev)))
        self.connect("motion-notify-event", lambda _w, ev: bar.motion(*at(ev)))
        self.connect("button-release-event", lambda _w, ev: bar.release(ev.button, *at(ev)))

    def render(self, sf):
        """Imagen del monitor a la escala con la que dibuja GTK, para redibujar rápido."""
        x, y, w, h = self.geo
        shot = self.bar.frozen.shot_at(x, y)
        if shot and shot.scale == sf == 1:
            return shot.surface
        surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w * sf, h * sf)
        if shot:
            cr = cairo.Context(surf)
            cr.scale(sf / shot.scale, sf / shot.scale)
            cr.set_source_surface(shot.surface, 0, 0)
            cr.get_source().set_filter(cairo.FILTER_BILINEAR)
            cr.paint()
        surf.set_device_scale(sf, sf)
        return surf

    def on_draw(self, _w, cr):
        bar = self.bar
        cr.save()
        cr.set_source_surface(self.image, 0, 0)
        cr.paint()
        cr.translate(-self.geo[0], -self.geo[1])
        if bar.mode == "color":  # sin oscurecer, para ver los colores reales
            self.draw_loupe(cr)
        else:
            cr.rectangle(*self.geo)
            if bar.sel:
                cr.rectangle(*bar.sel)
            cr.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
            cr.set_source_rgba(0, 0, 0, DIM)
            cr.fill()
            for q in bar.points:
                cr.line_to(*q)
            if bar.sel:
                cr.rectangle(*bar.sel)
            cr.set_source_rgb(1, 1, 1)
            cr.set_line_width(2)
            cr.stroke()
        cr.restore()
        return False  # GTK dibuja encima la barra

    def draw_loupe(self, cr):
        got = self.bar.cursor and self.bar.frozen.pixel(*self.bar.cursor)
        if not got or got[0][:2] != self.geo[:2]:
            return
        shot, col, row, rgb = got
        x, y, w, h = loupe_rect(*self.bar.cursor, self.geo)
        side, half = LOUPE_N * LOUPE_CELL, LOUPE_N // 2
        cr.rectangle(x, y, w, h)
        cr.set_source_rgb(0.125, 0.125, 0.125)
        cr.fill_preserve()
        cr.set_source_rgb(0.35, 0.35, 0.35)
        cr.set_line_width(1)
        cr.stroke()
        cr.save()
        cr.translate(x + 4, y + 4)
        cr.rectangle(0, 0, side, side)
        cr.clip()
        cr.scale(LOUPE_CELL, LOUPE_CELL)
        cr.set_source_surface(shot.surface, half - col, half - row)
        cr.get_source().set_filter(cairo.FILTER_NEAREST)
        cr.paint()
        cr.restore()
        for color, grow in ((0, 1), (1, 0)):  # marco negro y blanco: se ve sobre cualquier color
            cr.set_source_rgb(color, color, color)
            cr.set_line_width(1.5)
            cr.rectangle(x + 4 + half * LOUPE_CELL - grow, y + 4 + half * LOUPE_CELL - grow,
                         LOUPE_CELL + 2 * grow, LOUPE_CELL + 2 * grow)
            cr.stroke()
        fmt = self.bar.cfg.color
        cr.set_source_rgb(*(v / 255 for v in rgb))
        cr.rectangle(x + 8, y + side + 14, 26, 26)
        cr.fill()
        cr.set_source_rgb(1, 1, 1)
        cr.select_font_face("sans-serif", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(12)
        cr.move_to(x + 40, y + side + 25)
        cr.show_text(color_text(rgb, fmt))
        cr.select_font_face("sans-serif")
        cr.set_font_size(10)
        cr.set_source_rgb(0.7, 0.7, 0.7)
        cr.move_to(x + 40, y + side + 40)
        cr.show_text(color_text(rgb, "rgb" if fmt == "hex" else "hex"))

    def damage(self, rect):
        x, y, w, h = rect
        self.queue_draw_area(int(x - self.geo[0]) - 3, int(y - self.geo[1]) - 3,
                             int(w) + 8, int(h) + 8)


class SnipBar(Controls):
    """La barra en Wayland. Vive dentro del Snip del monitor donde está el cursor, así
    nunca queda tapada. Coordenadas lógicas de todo el escritorio."""

    def __init__(self, cfg, frozen):
        self.cfg, self.frozen = cfg, frozen
        self.mode = cfg.mode
        self.sel = self.start = None  # selección y origen del arrastre
        self.points = []  # trazo de la forma libre
        self.cursor = frozen.cursor
        self.closed = False

        css = Gtk.CssProvider()
        css.load_from_data(W11_CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        disp = Gdk.Display.get_default()
        mons = [disp.get_monitor(i) for i in range(disp.get_n_monitors())]
        here = 0
        for i, m in enumerate(mons):
            g = m.get_geometry()
            if self.cursor and window_at([(g.x, g.y, g.width, g.height)], *self.cursor):
                here = i
        self.snips = [Snip(self, m, i == here) for i, m in enumerate(mons)]
        self.host = self.snips[here]

        box = Gtk.Box(spacing=4)
        box.set_border_width(5)
        self.buttons = {}
        for label, m, ic in WAYLAND_MODES:
            self.buttons[m] = self.button(box, Gtk.Button(), ic, label, self.on_mode_click, m)
        self.mark(self.mode)
        box.pack_start(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL), False, False, 4)
        self.dest_buttons(box)
        self.gear = self.button(box, Gtk.ToggleButton(), "settings", "Ajustes", self.on_gear)
        self.button(box, Gtk.Button(), "x", "Cerrar (Esc)", lambda *_: self.close())
        self.panel = self.float(box, 24)
        self.settings = None  # se construye al abrirlos por primera vez
        for s in self.snips:
            s.show_all()
        if self.cursor:
            self.motion(*self.cursor)

    @staticmethod
    def button(box, b, ic, tip, action, *args):
        set_icon(b, ic)
        b.set_tooltip_text(tip)
        b.set_can_focus(False)
        b.connect("clicked", action, *args)
        box.pack_start(b, False, False, 0)
        return b

    def float(self, child, margin):
        """Coloca `child` en un panel centrado arriba, sobre la imagen congelada."""
        panel = Gtk.EventBox()
        panel.get_style_context().add_class("kaptur")
        panel.set_halign(Gtk.Align.CENTER)
        panel.set_valign(Gtk.Align.START)
        panel.set_margin_top(margin)
        panel.add(child)
        for sig in ("button-press-event", "button-release-event", "motion-notify-event"):
            panel.connect(sig, lambda *_: True)  # que no llegue a la imagen de detrás
        panel.connect("realize", lambda w: w.get_window().set_cursor(
            Gdk.Cursor.new_from_name(w.get_display(), "default")))
        self.host.layers.add_overlay(panel)
        return panel

    # ── cierre y entrega ──
    def close(self):
        if not self.closed:
            self.closed = True
            for s in self.snips:
                s.destroy()
            Gtk.main_quit()

    def hide(self):
        for s in self.snips:
            s.hide()
        while Gtk.events_pending():
            Gtk.main_iteration()

    def capture(self, rect, points=None):
        if self.closed:
            return
        self.hide()
        self.announce(*deliver(self.cfg, self.frozen.crop(rect, points)))
        self.close()

    def capture_full(self):
        rect = self.frozen.bounds()
        if 0 <= self.cfg.monitor < len(self.snips):
            rect = self.snips[self.cfg.monitor].geo
        self.capture(rect)

    def pick_color(self):
        got = self.cursor and self.frozen.pixel(*self.cursor)
        if got and not self.closed:
            self.hide()
            copy_color(self.cfg, color_text(got[3], self.cfg.color))
            self.close()

    # ── selección ──
    def marks(self):
        """Zonas dibujadas ahora mismo, para redibujar solo eso."""
        out = [self.sel] if self.sel else []
        if self.points:
            out.append(self.bbox())
        if self.mode == "color" and self.cursor:
            out += [loupe_rect(*self.cursor, s.geo) for s in self.snips]
        return out

    def update(self, sel=None, points=(), cursor=None):
        old = self.marks()
        self.sel, self.points = sel, list(points)
        self.cursor = cursor or self.cursor
        for rect in old + self.marks():
            for s in self.snips:
                s.damage(rect)

    def bbox(self):
        xs, ys = [q[0] for q in self.points], [q[1] for q in self.points]
        return (min(xs), min(ys), max(xs) - min(xs), max(ys) - min(ys))

    def press(self, button, x, y):
        if button == 3:
            self.close()
        elif button != 1:
            return True
        elif self.gear.get_active():  # el primer clic solo cierra los ajustes
            self.gear.set_active(False)
        elif self.mode == "color":
            self.update(cursor=(x, y))
            self.pick_color()
        elif self.mode == "window":
            rect = window_at(self.frozen.windows, x, y)
            if rect:
                self.capture(rect)
        elif self.mode in ("region", "free"):
            self.start = (x, y)
            self.panel.hide()
        return True

    def motion(self, x, y):
        cur = (x, y)
        if self.start and self.mode == "region":
            self.update(norm_rect(*self.start, x, y), cursor=cur)
        elif self.start:
            self.update(points=(self.points or [self.start]) + [cur], cursor=cur)
        elif self.mode == "window":
            rect = window_at(self.frozen.windows, x, y)
            if rect != self.sel:
                self.update(rect, cursor=cur)
        elif self.mode == "color":
            self.update(cursor=cur)
        else:
            self.cursor = cur
        return True

    def release(self, button, x, y):
        if button != 1 or not self.start:
            return True
        self.motion(x, y)
        self.start = None
        rect = self.bbox() if self.points else self.sel
        if rect and rect[2] >= 4 and rect[3] >= 4:
            self.capture(rect, self.points or None)
        else:  # un clic sin arrastrar no captura
            self.update()
            self.panel.show()
        return True

    # ── botones y teclado ──
    def select(self, m):
        self.mode = m
        if m in ("region", "window", "free"):  # los otros no se recuerdan
            self.cfg.mode = m
            self.cfg.save()
        self.mark(m)
        self.sel, self.points = None, []
        for s in self.snips:
            s.queue_draw()
        if self.cursor:
            self.motion(*self.cursor)

    def on_mode_click(self, _b, m):
        self.gear.set_active(False)
        if m == "full":
            self.capture_full()
        else:
            self.select(m)

    def on_gear(self, btn):
        if btn.get_active() and not self.settings:
            grid = self.settings_grid()
            self.settings = self.float(grid, 24 + self.panel.get_allocated_height() + 8)
        if self.settings:
            self.settings.set_visible(btn.get_active())
        self.host.set_focus(None)

    def on_key(self, _w, ev):
        if self.gear.get_active():  # con los ajustes abiertos se puede escribir en ellos
            if ev.keyval == Gdk.KEY_Escape:
                self.gear.set_active(False)
                return True
            return False
        if ev.keyval == Gdk.KEY_Escape:
            self.close()
        elif ev.keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            if self.mode == "full":
                self.capture_full()
            elif self.mode == "color":
                self.pick_color()
        elif ev.keyval in (Gdk.KEY_Left, Gdk.KEY_Right) and not self.start:
            order = [m for _, m, _i in WAYLAND_MODES]
            i = order.index(self.mode) + (1 if ev.keyval == Gdk.KEY_Right else -1)
            self.select(order[i % len(order)])
        return True

    def on_folder(self, _b):
        self.gear.set_active(False)
        self.hide()  # taparía el diálogo
        dlg = Gtk.FileChooserDialog(title="Carpeta donde guardar las capturas",
                                    action=Gtk.FileChooserAction.SELECT_FOLDER)
        dlg.add_buttons("Cancelar", Gtk.ResponseType.CANCEL, "Elegir", Gtk.ResponseType.OK)
        dlg.set_filename(self.cfg.folder)
        if dlg.run() == Gtk.ResponseType.OK and dlg.get_filename():
            self.set_opt("folder", dlg.get_filename())
            self.refresh_folder_btn()
        dlg.destroy()
        for s in self.snips:
            s.show()


# ───────────────────────── servicio en segundo plano ─────────────────────────
BUS_NAME, BUS_PATH = "net.local.Kaptur", "/net/local/Kaptur"


def open_wayland():
    cfg = Config()
    SnipBar(cfg, freeze(cfg.pointer))
    Gtk.main()


def serve():
    """Kaptur residente: con todo cargado, la barra sale casi al instante."""
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop, busy = GLib.MainLoop(), []

    def open_once():
        try:
            open_wayland()
        except Exception as e:  # un fallo no debe tumbar el servicio
            print("Kaptur:", e, file=sys.stderr)
        finally:
            busy.clear()
            gc.collect()  # suelta ya las imágenes, que ocupan bastante
        return False

    def on_call(_c, _s, _p, _i, method, _params, inv):
        inv.return_value(None)
        if method == "Quit":
            if Gtk.main_level():  # con la barra abierta hay que salir también de ella
                Gtk.main_quit()
            loop.quit()
        elif not busy:  # una sola barra a la vez
            busy.append(True)
            GLib.idle_add(open_once, priority=GLib.PRIORITY_HIGH)

    node = Gio.DBusNodeInfo.new_for_xml(
        '<node><interface name="net.local.Kaptur"><method name="Open"/>'
        '<method name="Quit"/></interface></node>')
    bus.register_object(BUS_PATH, node.interfaces[0], on_call, None, None)
    Gio.bus_own_name_on_connection(bus, BUS_NAME, Gio.BusNameOwnerFlags.DO_NOT_QUEUE,
                                   None, lambda *_: loop.quit())  # ya hay otro
    loop.run()


def main_wayland():
    if "--service" in sys.argv:
        load_layer_shell()
        serve()
        return
    try:
        Gio.bus_get_sync(Gio.BusType.SESSION, None).call_sync(
            BUS_NAME, BUS_PATH, BUS_NAME, "Open", None, None, Gio.DBusCallFlags.NONE, 5000, None)
    except GLib.Error:  # sin servicio instalado: abrir aquí mismo
        load_layer_shell()
        open_wayland()


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--notify":
        notify_main(sys.argv[2], sys.argv[3], sys.argv[4] == "1")
        return
    os.makedirs(CACHE, exist_ok=True)
    if is_wayland():
        main_wayland()
        return
    # una sola barra a la vez: si el atajo se pulsa con la barra abierta, no abrir otra
    import fcntl
    global _LOCK
    _LOCK = open(os.path.join(CACHE, "lock"), "w")
    try:
        fcntl.flock(_LOCK, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return
    cfg = Config()
    Bar(cfg)
    Gtk.main()


if __name__ == "__main__":
    main()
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
