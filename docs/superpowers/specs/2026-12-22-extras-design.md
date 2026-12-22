# Kaptur: texto, anotaciones y otros extras

## Objetivo
Acercar Kaptur a la herramienta de recortes de Windows 11 y añadir algunas cosas propias. Solo en KDE/Wayland; en XFCE nada cambia.

## Enfoques
- **A (elegido):** ampliar la barra y la pantalla congelada que ya existen; lo que tarda o debe seguir vivo (leer texto, fijar) va en un proceso aparte, como la notificación.
- **B:** una ventana de edición separada, como la de Windows. Más sitio, pero es otra aplicación y añade un paso a cada captura.

## Cómo se comporta
- **Copiar texto o QR:** modo nuevo. Se arrastra una zona; si contiene un QR se copia su contenido y, si no, el texto. La notificación enseña lo copiado y ofrece «Abrir enlace» si el QR es una dirección web. Todo ocurre en el equipo (ZBar y Tesseract, español e inglés).
- **Tamaño:** al seleccionar se ve el tamaño en píxeles reales.
- **Repetir zona:** la tecla R captura otra vez la última área.
- **Retardo:** 3, 5 o 10 segundos; la barra se cierra y vuelve a salir con la pantalla de ese momento.
- **Historial de colores:** con el gotero elegido se ven los últimos ocho; un clic vuelve a copiarlos.
- **Grabar:** abre la grabación de región de Spectacle, que ya guarda en MP4, WebM o GIF.
- **Anotar:** interruptor de la barra, apagado de serie: así la captura sigue siendo inmediata. Encendido, tras seleccionar salen flecha, recuadro, rotulador, texto, pixelar, colores y deshacer. Enter entrega la captura; Esc vuelve a la selección. Las flechas mueven la selección y Mayús+flechas cambia su tamaño.
- **Fijar:** la captura queda flotando encima de todo, en el mismo sitio. Se arrastra para moverla y se cierra con doble clic, clic derecho o Esc. Está en la notificación y en la barra de anotar.

## Decisiones mías
- Grabar se delega en Spectacle: hacerlo dentro de Kaptur exige el portal de pantalla, PipeWire y codificadores para llegar a lo mismo.
- El retardo no muestra cuenta atrás, porque podría salir en la captura.
- Pixelar usa bloques grandes, pero no es un borrado: para contraseñas conviene un recuadro que no las incluya.
- La ventana fijada es una ventana normal que KWin mantiene encima; Wayland no deja pedirlo desde la aplicación.
