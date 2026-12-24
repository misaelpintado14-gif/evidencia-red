# Instala la tarea programada "RegistrarVelocidadRed".
# Corre registrar_velocidad.ps1 y deja la evidencia en el CSV + regenera el panel.
#
# Disparadores:
#   - cada 4 horas (ciclo principal)
#   - al iniciar sesion (catch-up: si salio del ciclo con el PC apagado,
#     StartWhenAvailable ya dispara la corrida perdida al volver)
#   - al encender el PC (requiere ejecutar este script con permisos de
#     administrador; si no hay, se deja listo el comando exacto al final)
#
#  Ejecutar: powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar_task.ps1
#  (Opcional, solo para el disparador de arranque: ejecutarlo desde una
#   PowerShell como Administrador.)
$ErrorActionPreference = "Stop"
$scriptPath = "C:\Users\Misael P\Downloads\dianoticar re dwiif\registrar_velocidad.ps1"

$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""

$baseTriggers = @(
    New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 4) -RepetitionDuration (New-TimeSpan -Days 3650)
    New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
)

# StartWhenAvailable: las horas perdidas con el PC apagado se corren en cuanto
# el equipo este disponible. Con baterias o sin, tope de 10 min por corrida.
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)

# La tarea existe: reemplazarla para no duplicar.
$existing = Get-ScheduledTask -TaskName "RegistrarVelocidadRed" -ErrorAction SilentlyContinue
if ($existing) { Unregister-ScheduledTask -TaskName "RegistrarVelocidadRed" -Confirm:$false }

Register-ScheduledTask -TaskName "RegistrarVelocidadRed" -Action $action -Trigger $baseTriggers -Settings $settings -Description "Registra la velocidad de internet cada 4 horas como evidencia (red local vs proveedor). Tambien al iniciar sesion para cubrir horas perdidas." | Out-Null

# El disparador de 'al encender el PC' necesita permisos de administrador.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    $task = Get-ScheduledTask -TaskName "RegistrarVelocidadRed"
    try {
        Set-ScheduledTask -TaskName "RegistrarVelocidadRed" -Trigger (@($task.Triggers) + @((New-ScheduledTaskTrigger -AtStartup))) | Out-Null
        $startupAdded = $true
    } catch { $startupAdded = $false }
} else { $startupAdded = $false }

# La primera corrida, ya.
Start-ScheduledTask -TaskName "RegistrarVelocidadRed"
$st = Get-ScheduledTask -TaskName "RegistrarVelocidadRed"
Write-Host "  Tarea instalada: RegistrarVelocidadRed"
Write-Host "  Estado: $($st.State)  |  Proxima ejecucion: $($st.NextRunTime)"
$extra = if ($startupAdded) { " + arranque del PC" } else { "" }
Write-Host "  Disparadores: cada 4 h + inicio de sesion$extra"
Write-Host "  Cada corrida mide bajada/subida/latencia, guarda en evidencia_velocidad.csv"
Write-Host "  y regenera panel_evidencia.html (grafica + reclamo) solo."
if (-not $startupAdded) {
    Write-Host ""
    Write-Host "  NOTA: el disparador 'al encender el PC' no se pudo agregar (falta"
    Write-Host "  administrador). Sin el, StartWhenAvailable ya cubre las horas"
    Write-Host "  perdidas al volver a encender. Para agregarlo, ejecuta en una"
    Write-Host "  PowerShell COMO ADMINISTRADOR:"
    Write-Host "    powershell -NoProfile -File `"$PSCommandPath`""
}
