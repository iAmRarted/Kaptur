#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Kaptur — instalador
#  Barra de captura estilo Windows 11 (Super+Shift+S) para Kali Linux / XFCE.
#
#  Uso:   ./install-Kaptur.sh [opciones]
#    --uninstall     desinstala (restaura el atajo anterior si lo había)
#    --purge         con --uninstall, borra también configuración y caché
#    --dry-run       muestra lo que haría sin cambiar nada
#    --no-deps       no instala paquetes con apt
#    --no-shortcut   no registra el atajo Super+Shift+S
#    --force         sobrescribe un atajo Super+Shift+S ya existente sin preguntar
#    -y, --yes       responde "sí" a todas las preguntas
#    -h, --help      esta ayuda
#
#  Variables: PREFIX (carpeta del script, por defecto ~/.local/bin)
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

APP="Kaptur"
VERSION="3.1"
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

[ "$(id -u)" -ne 0 ] || die "No lo ejecutes como root: instala en tu usuario (te pedirá sudo solo para apt)."

# ───────────────────────────── desinstalar ─────────────────────────────
if [ "$UNINSTALL" = 1 ]; then
  info "Desinstalando $APP"
  if command -v xfconf-query >/dev/null 2>&1; then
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
case "${XDG_CURRENT_DESKTOP:-}" in *XFCE*) ;; *)
  die "Este instalador es para XFCE (detectado: '${XDG_CURRENT_DESKTOP:-desconocido}'). Ejecútalo desde una sesión XFCE." ;; esac
[ "${XDG_SESSION_TYPE:-x11}" = "x11" ] || die "Necesita una sesión X11 (detectado: ${XDG_SESSION_TYPE})."
[ -n "${DISPLAY:-}" ] || warn "DISPLAY vacío: ¿estás en una sesión gráfica?"
command -v python3 >/dev/null || die "Falta python3."
ok "XFCE sobre X11, python3 $(python3 -c 'import sys;print("%d.%d"%sys.version_info[:2])')"

# ───────────────────────────── 2. dependencias ─────────────────────────────
if [ "$DEPS" = 1 ]; then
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
# Barra de captura estilo Windows 11 para XFCE (Super+Shift+S)
#   Kaptur            -> abre la barra
#   Kaptur --notify … -> (interno) notificación con acciones
import gi, os, sys, subprocess, time, configparser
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
DIM = 0.45  # opacidad de la capa oscura

# Iconos Feather (los mismos de react-icons/fi), en SVG incrustado.
ICONS = {
    "crop": '<path d="M6.13 1L6 16a2 2 0 0 0 2 2h15"/><path d="M1 6.13L16 6a2 2 0 0 1 2 2v15"/>',
    "window": '<rect x="2" y="4" width="20" height="16" rx="2" ry="2"/><line x1="2" y1="9" x2="22" y2="9"/>',
    "maximize": '<path d="M8 3H5a2 2 0 0 0-2 2v3m18 0V5a2 2 0 0 0-2-2h-3m0 18h3a2 2 0 0 0 2-2v-3M3 16v3a2 2 0 0 0 2 2h3"/>',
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
        if self.mode not in ("region", "window", "full"):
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
            "notify": int(self.notify), "monitor": str(self.monitor)}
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
    if fmt == "png":
        pixbuf.savev(path, "png", [], [])
    else:
        pixbuf.savev(path, fmt, ["quality"], [str(quality)])


def copy_png_to_clipboard(png_path):
    with open(png_path, "rb") as f:
        subprocess.run(["xclip", "-selection", "clipboard", "-t", "image/png"],
                       stdin=f, capture_output=True)


def finish(cfg, tmp, m):
    """Recorta/convierte, guarda y/o copia. Devuelve (ruta_guardada|None, png_cache)."""
    pix = GdkPixbuf.Pixbuf.new_from_file(tmp)
    if m == "full":
        r = monitor_rect(cfg.monitor)
        if r:
            pix = crop_to_rect(pix, *r)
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
            if act == "open":
                subprocess.Popen(["exo-open", image])
            elif act == "folder":
                subprocess.Popen(["exo-open", folder])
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


class Bar(Gtk.Window):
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
        cfg = self.cfg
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
        grid = Gtk.Grid(column_spacing=14, row_spacing=10)
        grid.set_border_width(14)
        win.add(grid)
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

        add("Incluir puntero del ratón", switch("pointer"))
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

    def set_opt(self, key, value):
        setattr(self.cfg, key, value)
        self.cfg.save()

    # ── ayudas ──
    def refresh_folder_btn(self):
        if hasattr(self, "l_folder"):
            home = os.path.expanduser("~")
            p = self.cfg.folder
            p = "~" + p[len(home):] if p.startswith(home) else p
            self.l_folder.set_label(p if len(p) <= 30 else "…" + p[-29:])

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

    def mark(self, m):
        for k, b in self.buttons.items():
            ctx = b.get_style_context()
            (ctx.add_class if k == m else ctx.remove_class)("sel")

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
            if cfg.notify:
                subprocess.Popen(
                    [sys.executable, SELF, "--notify", saved or png,
                     os.path.dirname(saved) if saved else "", "1" if cfg.to_clip else "0"],
                    start_new_session=True, stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL)
        Gtk.main_quit()


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--notify":
        notify_main(sys.argv[2], sys.argv[3], sys.argv[4] == "1")
        return
    # una sola barra a la vez: si el atajo se pulsa con la barra abierta, no abrir otra
    import fcntl
    os.makedirs(CACHE, exist_ok=True)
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

# ───────────────────────────── 4. atajo ─────────────────────────────
if [ "$SHORTCUT" = 1 ]; then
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
