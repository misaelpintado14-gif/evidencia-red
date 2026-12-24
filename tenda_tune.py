#!/usr/bin/env python3
"""Tenda V03.03.01.40 — leer estado y aplicar optimizaciones reales.
Uso:
  python -I tenda_tune.py read
  python -I tenda_tune.py dns <dns1> <dns2>
  python -I tenda_tune.py mtu <valor>
  python -I tenda_tune.py wanspeed <auto|1000M|100M|10M>
  python -I tenda_tune.py wifi <canal> <bw 20|40> <potencia 0-100>
"""
import base64
import http.cookiejar
import json
import os
import sys
import urllib.parse
import urllib.request

BASE = "http://192.168.0.1"
PW = os.environ.get("TENDA_PASSWORD", "")

_opener = None


def login():
    global _opener
    if _opener is not None:
        return _opener
    jar = http.cookiejar.CookieJar()
    _opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    enc = base64.b64encode(PW.encode()).decode()
    body = urllib.parse.urlencode({"password": enc}).encode()
    req = urllib.request.Request(
        BASE + "/login/Auth",
        data=body,
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Referer": BASE + "/login.html",
            "X-Requested-With": "XMLHttpRequest",
        },
    )
    _opener.open(req, timeout=10).read()
    return _opener


def get(url):
    req = urllib.request.Request(BASE + "/" + url.lstrip("/"),
                                 headers={"Referer": BASE + "/"})
    with login().open(req, timeout=12) as r:
        raw = r.read().decode("utf-8", "replace")
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"_raw": raw[:400]}


def post(url, fields):
    body = "&".join(f"{k}={urllib.parse.quote(str(v), safe='')}" for k, v in fields).encode()
    req = urllib.request.Request(
        BASE + "/" + url.lstrip("/"),
        data=body,
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Referer": BASE + "/",
            "X-Requested-With": "XMLHttpRequest",
        },
    )
    raw = login().open(req, timeout=15).read().decode("utf-8", "replace")
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"_raw": raw[:200]}


def systools():
    return get("goform/getSysTools")


def cmd_read():
    out = {}
    for name in ("goform/getSysTools", "goform/getWifi", "goform/getWAN",
                 "goform/getStatus", "goform/getQos"):
        out[name] = get(name)
    print(json.dumps(out, indent=2, ensure_ascii=False))


def cmd_dns(d1, d2):
    st = systools()
    lan = st["lanCfg"]
    # lanDhcpStartIP/EndIP el formulario los manda completos
    data = {
        "module3": "lanCfg",
        "lanIP": lan["lanIP"],
        "lanMask": lan["lanMask"],
        "dhcpEn": lan["dhcpEn"],
        "lanDhcpStartIP": lan["lanDhcpStartIP"],
        "lanDhcpEndIP": lan["lanDhcpEndIP"],
        "lanDns1": d1,
        "lanDns2": d2,
    }
    print("envio:", data)
    print("resp:", post("goform/setSysTools", list(data.items())))


def cmd_mtu(val):
    st = systools()
    w = st["wanAdvCfg"]
    data = {
        "module2": "wanAdvCfg",
        "wanServerName": w.get("wanServerName", ""),
        "wanServiceName": w.get("wanServiceName", ""),
        "wanMTU": val,
        "macClone": w["macClone"],
        "wanMAC": w["macCurrentWan"].replace("-", ":").upper(),
        "wanSpeed": w["wanSpeed"],
    }
    print("envio:", data)
    print("resp:", post("goform/setSysTools", list(data.items())))


def cmd_wanspeed(val):
    st = systools()
    w = st["wanAdvCfg"]
    data = {
        "module2": "wanAdvCfg",
        "wanServerName": w.get("wanServerName", ""),
        "wanServiceName": w.get("wanServiceName", ""),
        "wanMTU": w["wanMTU"],
        "macClone": w["macClone"],
        "wanMAC": w["macCurrentWan"].replace("-", ":").upper(),
        "wanSpeed": val,
    }
    print("envio:", data)
    print("resp:", post("goform/setSysTools", list(data.items())))


def cmd_wifi(channel, bw, power):
    w = get("goform/getWifi")
    m1 = w.get("module1", w.get("wifiBasic", {}))
    m5 = w.get("module5", w.get("wifiAdv", {}))
    print("basico actual:", json.dumps(m1, ensure_ascii=False))
    print("avanzado actual:", json.dumps(m5, ensure_ascii=False))


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args or args[0] == "read":
        cmd_read()
    elif args[0] == "dns":
        cmd_dns(args[1], args[2])
    elif args[0] == "mtu":
        cmd_mtu(args[1])
    elif args[0] == "wanspeed":
        cmd_wanspeed(args[1])
    elif args[0] == "wifi":
        cmd_wifi(*args[1:])
    else:
        print(__doc__)
