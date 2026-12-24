# Mide la velocidad real de tu conexión (bajada y subida) usando Cloudflare.
# Ejecutar:  powershell -ExecutionPolicy Bypass -File .\medir_velocidad.ps1
$ErrorActionPreference = "Stop"

function Measure-Download([long]$bytes) {
    $url = "https://speed.cloudflare.com/__down?bytes=$bytes"
    $w = New-Object Net.WebClient; $w.Headers.Add("User-Agent","Mozilla/5.0")
    $tmp = Join-Path $env:TEMP ("spd_" + [guid]::NewGuid().ToString("n") + ".bin")
    $t0 = Get-Date
    $w.DownloadFile($url, $tmp)
    $dt = ((Get-Date) - $t0).TotalSeconds
    Remove-Item $tmp -ErrorAction SilentlyContinue
    return [math]::Round($bytes * 8.0 / 1e6 / $dt, 2)
}

function Measure-Upload([long]$bytes) {
    $data = New-Object byte[] $bytes
    (New-Object Random).NextBytes($data)
    $req = [System.Net.HttpWebRequest]::Create("https://speed.cloudflare.com/__up")
    $req.Method = "POST"; $req.ContentType = "application/octet-stream"; $req.UserAgent = "Mozilla/5.0"
    $t0 = Get-Date
    $s = $req.GetRequestStream(); $s.Write($data, 0, $data.Length); $s.Close()
    $resp = $req.GetResponse(); $resp.Close()
    $dt = ((Get-Date) - $t0).TotalSeconds
    return [math]::Round($bytes * 8.0 / 1e6 / $dt, 2)
}

$down = Measure-Download 50000000
$up   = Measure-Upload 5000000
$now  = Get-Date -Format "dd/MM/yyyy  HH:mm"

Write-Host ""
Write-Host "  ============ PRUEBA DE VELOCIDAD REAL ==========="
Write-Host "  Fecha/hora   : $now"
Write-Host "  BAJADA       : $down Mbps"
Write-Host "  SUBIDA       : $up Mbps"
Write-Host "  ================================================="
Write-Host ""
Write-Host "  Guarda estas cifras como evidencia. Si tu plan contratado"
Write-Host "  promete mas y aqui sale menos, eso demuestra que el cuello"
Write-Host "  de botella es el proveedor, no tu router."
