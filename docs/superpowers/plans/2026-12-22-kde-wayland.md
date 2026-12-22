# Kaptur en KDE Wayland: plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (o subagent-driven-development). Pasos con casillas (`- [ ]`).

**Goal:** la barra de Kaptur con Super+Shift+S en Fedora KDE Wayland, sin perder XFCE/X11.
**Architecture:** un solo script con dos caminos según `XDG_SESSION_TYPE`; en Wayland captura Spectacle y gtk-layer-shell coloca las ventanas.
**Tech Stack:** Python 3, GTK3 (PyGObject), GtkLayerShell, Spectacle 6, wl-copy, bash, unittest.
**Spec:** docs/superpowers/specs/2026-12-22-kde-wayland-design.md

## Global Constraints
- El camino X11/XFCE no cambia de comportamiento.
- Sin commits ni push hasta que el usuario lo pida.
- Versión del instalador: 4.0.
- Sin dependencias de test nuevas: `python3 -m unittest discover -s tests -v`.

## Review Focus
- Elegir un monitor con escalas 1.25 y 1: el recorte coincide con ese monitor.
- Cancelar la selección de región (Esc): no guarda, no copia, no notifica y el proceso termina.
- Capa a pantalla completa: Esc siempre la cierra; nunca deja el escritorio bloqueado.
- Desinstalar: Super+Shift+S vuelve a Spectacle aunque se haya instalado dos veces.
- La barra, la capa o los ajustes no aparecen en la captura.

### Task 1: el código de la app como archivo propio
**Files:** Create `Kaptur`, `tests/test_build.py`. Modify `build-installer.py`.
- [ ] Extraer a `Kaptur` el heredoc `KAPTUR_EOF` de `install-Kaptur.sh`, byte a byte.
- [ ] Test `test_installer_embeds_app`: el heredoc de `install-Kaptur.sh` es igual a `Kaptur` (`assertEqual`).
- [ ] `build-installer.py`: origen por defecto `<repo>/Kaptur`, versión `"4.0"`.
- [ ] `python3 build-installer.py` y el test pasa.

### Task 2: captura, portapapeles y abrir en Wayland
**Files:** Modify `Kaptur`. Create `tests/test_wayland.py` (carga `Kaptur` con `importlib.machinery.SourceFileLoader`).
**Produces:** `is_wayland() -> bool`; `shot_command(mode: str, out: str, pointer: bool, wayland: bool) -> list[str]`; `monitor_crop(rects: list[tuple], index: int, img_w: int, img_h: int) -> tuple | None`.
- [ ] Tests (fallan primero):
  - `shot_command("region","/t.png",False,True) == ["spectacle","-b","-n","-r","-o","/t.png"]`
  - `"window" -> "-u"`, `"full" -> "-f"`, `pointer=True` añade `"-p"`
  - `shot_command("region","/t.png",True,False) == ["xfce4-screenshooter","-r","-m","-s","/t.png"]`
  - `monitor_crop([(0,0,2048,1152),(2048,0,1920,1080)], 1, 4960, 1440) == (2560,0,2400,1350)`
  - índice -1 o fuera de rango -> `None`
- [ ] `monitor_crop`: escala = `img_w / ancho de la unión lógica`, aplicada al rectángulo lógico.
- [ ] Wayland: `copy_png_to_clipboard` usa `wl-copy --type image/png`; "Abrir" usa `xdg-open`.
- [ ] Tests en verde.

### Task 3: barra y capa con layer-shell
**Files:** Modify `Kaptur`.
- [ ] En Wayland, `gi.require_version("GtkLayerShell","0.1")`; si falta, mensaje claro y salida 1.
- [ ] Una `Dim` por monitor en capa `TOP`, anclada a los cuatro bordes, `exclusive_zone -1`.
- [ ] `Bar` en capa `OVERLAY`, anclada arriba con margen 24, teclado `EXCLUSIVE`; ajustes como superficie propia debajo.
- [ ] El selector de carpeta se ve y se puede usar (ocultar capas mientras está abierto).
- [ ] Modo ventana: clic en la capa -> ocultar todo -> `spectacle -u`. Sin `xdotool` ni resaltado.
- [ ] `python3 -m py_compile Kaptur` y tests en verde.

### Task 4: instalador
**Files:** Modify `installer.template.sh`; regenerar `install-Kaptur.sh`.
- [ ] Detectar `XFCE`+`x11` (igual que hoy) o `KDE`+`wayland`; otro caso, `die`.
- [ ] KDE: paquetes `python3-gobject gtk3 gtk-layer-shell wl-clipboard spectacle xdg-user-dirs librsvg2` con `rpm -q` / `sudo dnf install`.
- [ ] Atajo: `~/.local/share/applications/net.local.kaptur.desktop` con `X-KDE-Shortcuts=Meta+Shift+S`; con `kwriteconfig6` en `kglobalshortcutsrc` quitarlo de `org.kde.spectacle.desktop` guardando el valor previo en `Kaptur.previous-shortcut` (no sobrescribirlo si ya existe).
- [ ] `--uninstall` restaura ese valor y borra el .desktop.
- [ ] `bash -n install-Kaptur.sh`, `--dry-run` sin cambios, `tests/test_build.py` en verde.

### Task 5: instalar y verificar en la sesión real
- [ ] `./install-Kaptur.sh` (el usuario escribe la contraseña de sudo).
- [ ] Comprobar que Spectacle `-b -r` abre el selector y que el atajo responde sin cerrar sesión.
- [ ] Recorrer con el usuario: área, ventana, pantalla completa, cada monitor, Esc, portapapeles, archivo.
