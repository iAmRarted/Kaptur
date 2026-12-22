# Kaptur en KDE Plasma (Wayland)

## Objetivo
Usar la barra de Kaptur con Super+Shift+S en Fedora con KDE en Wayland, sin perder el soporte de XFCE/X11.

## Enfoques
- **A (elegido):** misma barra GTK3; Spectacle captura y gtk-layer-shell coloca la barra y la capa oscura. Cambio contenido; el resaltado de ventanas se obtiene de KWin.
- **B:** reescribir en Qt. Más integrado, pero es casi otra aplicación y no resuelve el resaltado.

## Cómo se comporta en KDE
- La barra sale arriba y la pantalla se oscurece; mismos botones, ajustes, Esc, Enter y flechas.
- Como en Windows 11 (corregido tras la primera prueba): todas las pantallas se congelan al abrir (también con apps a pantalla completa) y todo se elige sobre esa imagen, dentro de Kaptur.
- Área: arrastrar directamente; al soltar se captura. Forma libre: igual, dibujando el contorno.
- Ventana: se resalta al pasar el ratón y se captura con un clic. Las posiciones las da un script de KWin.
- Barra compacta solo con iconos; se esconde mientras se arrastra.
- Gotero: lupa con el píxel exacto; un clic copia su color (HEX, RGB o HSL, según los ajustes).
- Rapidez: Kaptur queda residente (servicio D-Bus con autoarranque) y captura cada monitor pidiéndoselo a KWin. Si KWin no lo permite, usa Spectacle, más lento.
- Portapapeles con `wl-copy`; "Abrir" con `xdg-open`.
- En XFCE/X11 nada cambia.

## Instalador
- Detecta XFCE/X11 (apt, como ahora) o KDE/Wayland (dnf).
- En KDE instala `gtk-layer-shell`, `wl-clipboard` y lo que falte.
- Super+Shift+S pasa de Spectacle a Kaptur; `--uninstall` lo devuelve. Impr Pant sigue abriendo Spectacle.

## Decisiones mías
- El código de la aplicación pasa a un archivo `Kaptur` en el repo (hoy solo existe dentro de `install-Kaptur.sh`, que se seguirá generando con `build-installer.py`).
- KDE en Fedora es lo único que pruebo. GNOME y otros escritorios quedan fuera.
- XFCE no lo puedo probar aquí; solo reviso que su código no cambie.

## Por comprobar al construir
- Captura de región de Spectacle en segundo plano.
- Monitores con escalas distintas (1.25 y 1) al elegir un monitor.
- Que el atajo se active sin cerrar sesión.
