# Optimización segura de red/rendimiento para la PC (requiere admin)
$out = @()

# 1. ECN global (mejora latencia con congestión)
$r = netsh int tcp set global ecnc=enabled 2>&1 | Out-String
$out += "ECN: $r"

# 2. Plan de alto rendimiento (evita bajadas de reloj que causan piques de latencia)
$before = (powercfg /getactivescheme)
$r = powercfg /setactive 8c5e77da-c85c-41aa-b51a-ee7b24923a15 2>&1 | Out-String
$out += "Plan: antes=$before ; ahora: $r"
$out += (powercfg /getactivescheme)

# 3. MTU de la NIC (debería ser 1500)
$if = Get-NetAdapter | Where-Object { $_.Status -eq "Up" -and $_.MacAddress -eq "10-FF-E0-03-54-67" }
$out += "MTU Ethernet: $($if.MtuSize)"

# 4. DNS efectivo de la interfaz Ethernet
$dns = Get-DnsClientServerAddress -InterfaceIndex ($if.ifIndex) | Select-Object -ExpandProperty ServerAddresses -Unique
$out += "DNS Ethernet: $($dns -join ', ')"

$out | Set-Content -Path "C:\Users\Misael P\Downloads\dianoticar re dwiif\_win_tune_result.txt" -Encoding utf8
