# Registrador automatico de velocidad (funciona solo, deja evidencia).
# En cada ejecucion mide: latencia al router, ping al gateway del ISP,
# bajada y subida reales, y lo guarda en un CSV para que se acumule evidencia.
#
#  Ejecutar una vez:
#     powershell -ExecutionPolicy Bypass -File .\registrar_velocidad.ps1
#  (Se puede programar para que corra solo varias veces al dia. Ve al final.)
$ErrorActionPreference = "Stop"
$logDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$logFile  = Join-Path $logDir "evidencia_velocidad.csv"

function Measure-DownloadMbps([long]$bytes) {
    try {
        $url = "https://speed.cloudflare.com/__down?bytes=$bytes"
        $w = New-Object Net.WebClient; $w.Headers.Add("User-Agent","Mozilla/5.0")
        $tmp = Join-Path $env:TEMP ("spd_" + [guid]::NewGuid().ToString("n") + ".bin")
        $t0 = Get-Date
        $w.DownloadFile($url, $tmp)
        $dt = ((Get-Date) - $t0).TotalSeconds
        Remove-Item $tmp -ErrorAction SilentlyContinue
        return [math]::Round($bytes * 8.0 / 1e6 / $dt, 2)
    } catch { return -1 }
}

function Measure-UploadMbps([long]$bytes) {
    try {
        $data = New-Object byte[] $bytes
        (New-Object Random).NextBytes($data)
        $req = [System.Net.HttpWebRequest]::Create("https://speed.cloudflare.com/__up")
        $req.Method = "POST"; $req.ContentType = "application/octet-stream"; $req.UserAgent = "Mozilla/5.0"
        $t0 = Get-Date
        $s = $req.GetRequestStream(); $s.Write($data, 0, $data.Length); $s.Close()
        $resp = $req.GetResponse(); $resp.Close()
        $dt = ((Get-Date) - $t0).TotalSeconds
        return [math]::Round($bytes * 8.0 / 1e6 / $dt, 2)
    } catch { return -1 }
}

function Average-Latency($target, [int]$count = 5) {
    try {
        $sum = 0.0; $ok = 0
        for ($i = 0; $i -lt $count; $i++) {
            $r = Test-Connection -ComputerName $target -Count 1 -ErrorAction SilentlyContinue
            if ($r) { $sum += [double]$r.ResponseTime; $ok++ }
        }
        if ($ok -gt 0) { return [math]::Round($sum / $ok, 2) }
        return -1
    } catch { return -1 }
}

$routerMs = Average-Latency "192.168.0.1"   # tu red local: debe ser ~0-1 ms
$ispMs    = Average-Latency "192.168.5.32"   # el gateway del ISP (la "pierna de afuera")
$down     = Measure-DownloadMbps 50000000     # 50 MB de bajada
$up       = Measure-UploadMbps   5000000      # 5 MB de subida
$ts       = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

# Encabezado del CSV solo si no existe
if (-not (Test-Path $logFile)) {
    "fecha_hora,latencia_router_ms,latencia_isp_ms,bajada_mbps,subida_mbps" | Set-Content $logFile -Encoding utf8
}
"$ts,$routerMs,$ispMs,$down,$up" | Add-Content $logFile -Encoding utf8

# Regenera el panel de evidencia (grafica + reclamo) con los datos nuevos.
# Si Python no esta instalado, la corrida no falla por eso.
try {
    $panelGen = Join-Path $logDir "actualizar_panel.py"
    if (Test-Path $panelGen) {
        python -I $panelGen 2>$null
    }
} catch {}

Write-Host ""
Write-Host "  ========= REGISTRADO A LAS $ts ========="
Write-Host "  Latencia local (router) : $routerMs ms"
Write-Host "  Latencia ISP (gateway)  : $ispMs ms"
Write-Host "  Bajada                  : $down Mbps"
Write-Host "  Subida                  : $up Mbps"
Write-Host "  Guardado en: $logFile"
Write-Host "  ================================================="
Write-Host ""
Write-Host "  Cada linea del CSV es una prueba con su fecha y hora. Cuantas"
Write-Host "  mas acumules (especialmente a horas pico), mas fuerte es el"
Write-Host "  reclamo: si la bajada cae mientras tu red local sigue en ~0 ms,"
Write-Host "  eso es la prueba de que lo baja el proveedor, no tu router."
