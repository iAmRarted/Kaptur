#!/usr/bin/env python3
"""Genera install-Kaptur.sh incrustando Kaptur en installer.template.sh.

Uso: python3 build-installer.py [ruta/a/Kaptur] [version]
"""
import os, sys

here = os.path.dirname(os.path.abspath(__file__))
src = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/.local/bin/Kaptur")
version = sys.argv[2] if len(sys.argv) > 2 else "3.1"

tpl = open(os.path.join(here, "installer.template.sh"), encoding="utf-8").read()
script = open(src, encoding="utf-8").read().rstrip("\n")
assert "KAPTUR_EOF" not in script, "el script contiene el marcador del heredoc"

out_path = os.path.join(here, "install-Kaptur.sh")
with open(out_path, "w", encoding="utf-8") as f:
    f.write(tpl.replace("@VERSION@", version).replace("@SCRIPT@", script))
os.chmod(out_path, 0o755)
print("generado", out_path)
