#!/usr/bin/env python
# Regenera los datos embebidos de panel_evidencia.html a partir de
# evidencia_velocidad.csv. Se ejecuta solo despues de cada registro del
# registrador (lo llama registrar_velocidad.ps1) y se puede correr a mano:
#   python -I actualizar_panel.py
import json
import re
from pathlib import Path

BASE = Path(__file__).resolve().parent
CSV_PATH = BASE / "evidencia_velocidad.csv"
HTML_PATH = BASE / "panel_evidencia.html"

def parse_num(text):
    text = (text or "").strip()
    if not text or text == "-1":
        return None
    try:
        return float(text)
    except ValueError:
        return None

def main():
    rows = []
    if CSV_PATH.exists():
        with open(CSV_PATH, encoding="utf-8-sig") as f:
            for rec in __import__("csv").DictReader(f):
                ts = (rec.get("fecha_hora") or "").strip()
                if not ts:
                    continue
                rows.append({
                    "ts": ts.replace(" ", "T"),
                    "router": parse_num(rec.get("latencia_router_ms")),
                    "isp": parse_num(rec.get("latencia_isp_ms")),
                    "down": parse_num(rec.get("bajada_mbps")),
                    "up": parse_num(rec.get("subida_mbps")),
                })

    data = json.dumps(rows, ensure_ascii=False, separators=(",", ":"))
    html = HTML_PATH.read_text(encoding="utf-8")
    if "/*__EVIDENCIA_DATA__*/" not in html:
        print("ERROR: no esta el marcador /*__EVIDENCIA_DATA__*/ en panel_evidencia.html")
        raise SystemExit(1)
    html = re.sub(
        r"/\*__EVIDENCIA_DATA__\*/.*?/\*__END_DATA__\*/",
        "/*__EVIDENCIA_DATA__*/" + data + "/*__END_DATA__*/",
        html,
        flags=re.S,
    )
    HTML_PATH.write_text(html, encoding="utf-8")
    print(f"panel_evidencia.html actualizado con {len(rows)} registros.")

if __name__ == "__main__":
    main()
