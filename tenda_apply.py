"""Aplica cambios al Tenda con payloads exactos tomados del JS del router.

Uso:
  python -I tenda_apply.py mtu 1500
  python -I tenda_apply.py wanspeed auto|100m|1000m
  python -I tenda_apply.py verify
  python -I tenda_apply.py reboot   (reinicia el router; corta la red ~1 min)
"""
from __future__ import annotations

import base64
import http.cookiejar
import json
import os
import sys
import time
import urllib.parse
import urllib.request

BASE = "http://192.168.0.1"
PW = os.environ.get("TENDA_PASSWORD", "")
_opener: urllib.request.OpenerDirector | None = None


def opener() -> urllib.request.OpenerDirector:
    global _opener
    if _opener is None:
        jar = http.cookiejar.CookieJar()
        _opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
        _login()
    return _opener


def _login(retries: int = 3) -> None:
    """Login con reintentos: el router a veces responde con la pagina de
    login si llegan pedidos rapidos seguidos (rechazo transitorio)."""
    global _opener
    assert _opener is not None
    enc = base64.b64encode(PW.encode()).decode("ascii")
    body = urllib.parse.urlencode({"password": enc}).encode("ascii")
    for attempt in range(retries):
        req = urllib.request.Request(
            BASE + "/login/Auth",
            data=body,
            method="POST",
            headers={
                "Content-Type": "application/x-www-form-urlencoded",
                "Referer": BASE + "/login.html",
            },
        )
        with _opener.open(req, timeout=8) as resp:
            resp.read()
            final_url = resp.geturl().lower()
        if "login" not in final_url:
            return
        time.sleep(2 + attempt)
    raise RuntimeError("No se pudo iniciar sesion en el router")


# El router devuelve respuesta vacía si el GET goform no incluye el
# parámetro modules que la UI misma usa; se replica desde el inspector.
_MODULES: dict[str, str] = {
    "goform/getSysTools": "loginAuth,wanAdvCfg,lanCfg,softWare,wifiRelay,remoteWeb,isWifiClients,systemInfo,sysTime",
}


def get(path: str) -> dict:
    q = path.lstrip("/")
    if q in _MODULES:
        q = f"{q}?random=0.555&modules={urllib.parse.quote(_MODULES[q])}"
    req = urllib.request.Request(
        BASE + "/" + q,
    )
    with opener().open(req, timeout=10) as resp:
        raw = resp.read().decode("utf-8", "replace")
    return json.loads(raw)


def post(path: str, fields: list[tuple[str, object]]) -> dict:
    body = "&".join(f"{k}={urllib.parse.quote(str(v), safe='')}" for k, v in fields).encode("ascii")
    req = urllib.request.Request(
        BASE + "/" + path.lstrip("/"),
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Referer": BASE + "/system.html",
        },
    )
    with opener().open(req, timeout=15) as resp:
        raw = resp.read().decode("utf-8", "replace")
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"_raw": raw[:300]}


def wan_adv_fields(override: dict) -> list[tuple[str, object]]:
    """Payload module2=wanAdvCfg con todos los campos originales + overrides."""
    st = get("goform/getSysTools")
    w = st["wanAdvCfg"]
    data = {
        "module2": "wanAdvCfg",
        "wanServerName": w.get("wanServerName", ""),
        "wanServiceName": w.get("wanServiceName", ""),
        "wanMTU": w["wanMTU"],
        "macClone": w["macClone"],
        "wanMAC": w["macCurrentWan"].upper(),
        "wanSpeed": w["wanSpeed"],
    }
    data.update(override)
    return list(data.items())


def cmd_mtu(val: str) -> None:
    fields = wan_adv_fields({"wanMTU": val})
    print("enviando:", dict(fields))
    print("respuesta:", post("goform/setSysTools", fields))


def cmd_wanspeed(val: str) -> None:
    mapping = {"auto": "Auto", "100m": "100", "1000m": "1000"}
    if val not in mapping:
        print(f"valor inválido: {val} (usa auto|100m|1000m)")
        sys.exit(1)
    fields = wan_adv_fields({"wanSpeed": mapping[val]})
    print("enviando:", dict(fields))
    print("respuesta:", post("goform/setSysTools", fields))


def cmd_verify() -> None:
    st = get("goform/getSysTools")
    print(json.dumps(st["wanAdvCfg"], indent=2, ensure_ascii=False))
    print(json.dumps(st["lanCfg"], indent=2, ensure_ascii=False))


def cmd_reboot() -> None:
    import random as _rnd
    req = urllib.request.Request(
        f"{BASE}/goform/sysReboot?random={_rnd.random():.3f}",
        method="POST",
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Referer": BASE + "/system.html",
        },
    )
    try:
        with opener().open(req, timeout=8) as resp:
            resp.read()
    except Exception:
        pass  # el router corta la conexion al instante; es normal
    print("Reinicio enviado. El router corta la red ~1 minuto y vuelve solo.")


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        sys.exit(1)
    if args[0] == "mtu":
        cmd_mtu(args[1])
    elif args[0] == "wanspeed":
        cmd_wanspeed(args[1])
    elif args[0] == "verify":
        cmd_verify()
    elif args[0] == "reboot":
        cmd_reboot()
    else:
        print(__doc__)
        sys.exit(1)
