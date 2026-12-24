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

# ============================================================================
# AUTOCUIDADO: si la medicion cae, no se queda mirando - lo soluciona.
# Acciones seguras, por nivel (de menor a mayor intensidad):
#   1) bajada baja  -> refresca la cache de DNS (suele ser la lentitud)
#   2) bajada en 0  -> ademas renueva el lease de IP del adaptador WAN
# Se registra cada accion en cuidado_red.log para dejar evidencia.
# ============================================================================
function Invoke-AutoCare([double]$down) {
    $careLog = Join-Path $logDir "cuidado_red.log"
    function Write-Care($msg) {
        $line = ("[" + (Get-Date -Format "yyyy-MM-dd HH:mm:ss") + "] " + $msg)
        Add-Content $careLog $line -Encoding utf8
        Write-Host "  [autocuidado] $msg"
    }
    if ($down -le 0) {
        # sin medicion: renovar el lease del adaptador WAN (el que tiene la ruta por defecto).
        # Funciona igual si va por WiFi o por Ethernet.
        $wan = (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
                Where-Object { $_.NextHop -eq "0.0.0.0" } |
                Select-Object -First 1)
        $wanName = $null
        if ($wan) {
            $wanName = (Get-NetAdapter -IfIndex $wan.InterfaceIndex -ErrorAction SilentlyContinue).Name
        }
        if ($wanName) {
            try {
                ipconfig /release $wanName *> $null
                Start-Sleep 2
                ipconfig /renew  $wanName *> $null
                Write-Care "bajada=0: lease de IP renovado en '$wanName'."
            } catch { Write-Care "no se pudo renovar IP: $($_.Exception.Message)" }
        } else {
            Write-Care "bajada=0: no se encontro adaptador WAN para renovar."
        }
    }
    elseif ($down -lt 12) {
        # caida parcial: solo refresca DNS (no toca la conexion)
        try {
            ipconfig /flushdns *> $null
            Write-Care "bajada baja ($down Mbps): cache de DNS refrescada."
        } catch { Write-Care "no se pudo refrescar DNS: $($_.Exception.Message)" }
    }
}

# ============================================================================
# AJUSTE DEL ROUTER: si la pierna local del Tenda no esta optima
# (antijam apagado, 40 MHz en zona congestionada, etc.), lo corrige solo con
# tenda_tune.py autotune. El WiFi solo se corta unos segundos cuando hay un
# cambio real; si ya esta bien, no toca nada.
# El password del router viaja en la variable de entorno de usuario
# TENDA_PASSWORD (guardada con `setx`, cifrada con DPAPI en HKCU\Environment).
# La tarea programada la hereda en cada sesion. Nunca va en un archivo del
# repo. Si no esta disponible, el paso se omite y la corrida no falla.
# ============================================================================
function Invoke-RouterTune {
    $tune    = Join-Path $logDir "tenda_tune.py"
    $careLog = Join-Path $logDir "cuidado_red.log"
    if (-not (Test-Path $tune)) { return }
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) {
        Write-Host "  [router-tune] python no disponible; se omite (la evidencia no se afecta)."
        return
    }
    $pw = $env:TENDA_PASSWORD
    if (-not $pw) {
        Write-Host "  [router-tune] sin TENDA_PASSWORD en el entorno; se omite (la evidencia no se afecta)."
        return
    }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $raw = & $py.Source -I $tune autotune 2>&1 | Out-String
        $ok  = ($LASTEXITCODE -eq 0)
        $lines = @($raw -split "`r?`n" | Where-Object { $_.Trim() })
        $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content $careLog ("[$stamp] [router-tune] " + ($lines -join " | ")) -Encoding utf8
        if ($ok) {
            $body = $lines -join "`n  [router-tune] "
            Write-Host "  [router-tune] $body"
        } else {
            Write-Host "  [router-tune] fallo esta vez (no afecta la medicion ni la publicacion)."
        }
    }
    catch {
        # El tune nunca puede tumbar el ciclo: el fallo se registra y se sigue.
        $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        try {
            Add-Content $careLog ("[$stamp] [router-tune] fallo inesperado: " + $_.Exception.Message) -Encoding utf8
        } catch {}
        Write-Host "  [router-tune] fallo inesperado (no afecta la medicion ni la publicacion): $($_.Exception.Message)"
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
}

# ============================================================================
# PUBLICACION AUTOMATICA -> GitHub Pages (el sitio se actualiza solo)
# Sube el panel + la evidencia; si git no esta o la conexion cae, la corrida
# no falla por eso: la evidencia queda guardada local y se sube en la proxima.
# ============================================================================
function Publish-ToGitHub {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { Write-Host "  [auto-publicar] git no disponible; se omite." ; return }
    Push-Location $logDir
    # git (ejecutable nativo) manda banners a stderr; bajo EAP=Stop eso lanzaria
    # error aunque el push sea exitoso. Bajamos a SilentlyContinue y leemos $LASTEXITCODE.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    try {
        # mantener index.html (el que sirve GitHub Pages) en sintonia con el panel
        Copy-Item -Path (Join-Path $logDir "panel_evidencia.html") `
                  -Destination (Join-Path $logDir "index.html") -Force
        git add panel_evidencia.html index.html evidencia_velocidad.csv
        # solo se hace commit si hay cambios reales (git --quiet: exit 1 = hay diff)
        git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            git commit -m "auto: registro $ts + evidencia" -q
            git push origin main 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  [auto-publicar] sitio actualizado: https://misaelpintado14-gif.github.io/evidencia-red/"
            } else {
                Write-Host "  [auto-publicar] el push fallo esta vez (la evidencia sigue local, se subira en la proxima)."
            }
        } else {
            Write-Host "  [auto-publicar] sin cambios nuevos; el sitio ya esta al dia."
        }
    } catch {
        Write-Host "  [auto-publicar] fallo esta vez (la evidencia sigue local): $($_.Exception.Message)"
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }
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

# AUTOCUIDADO: si la medicion cae, no se queda mirando - lo soluciona.
# DNS primero (la lentitud mas comun); solo renueva IP si no hay bajada.
Invoke-AutoCare $down

# ROUTER-TUNE: la pierna local del Tenda se mantiene optima sola cada ciclo.
Invoke-RouterTune

# PUBLICACION AUTOMATICA: el sitio vivo se actualiza solo con lo nuevo.
Publish-ToGitHub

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
