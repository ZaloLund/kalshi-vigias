# nube_correr.ps1 - Corre los dos vigias (NEAR y BTC) en GitHub Actions durante -Minutos y guarda la practica en el repo.
# Practica con plata de MENTIRA: solo lee datos publicos de Kalshi y de exchanges; nunca compra nada.
# Lo lanza .github/workflows/vigias.yml. Cada 15 min (y al final): corre el resumen de practica y sube los CSV.
param([int]$Minutos = 340)
$ErrorActionPreference = 'Continue'
$raiz = Split-Path $PSScriptRoot -Parent
Set-Location $raiz
$reg = Join-Path $raiz "registros"

# Canal de avisos (secreto de GitHub): se escribe solo en el disco del runner, nunca en el repo (.gitignore)
if ($env:NTFY_TOPIC) { [IO.File]::WriteAllText((Join-Path $reg ".ntfy_topic"), $env:NTFY_TOPIC.Trim()) }

# 16/12: candado con Zeta (zeta_pendientes.ps1): la foto nunca sale con una compra o venta anotada a medias. -Rapido: solo los registros de Zeta.
$candado = New-Object Threading.Mutex($false, 'zeta_registros')
function Guardar([string]$msg, [switch]$Rapido) {
    if (-not $Rapido) { powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "kalshi_practica.ps1") | Out-Null }
    # registros/*.csv incluye practica_realista.csv (MODO REALISTA, 6/12) y practica_confianza.csv
    try { [void]$candado.WaitOne(15000) } catch { }
    try { if ($Rapido) { git add registros/zeta_*.csv 2>$null } else { git add registros/*.csv registros/logs 2>$null } } finally { try { $candado.ReleaseMutex() } catch { } }
    git diff --cached --quiet
    if ($LASTEXITCODE -ne 0) { git commit -q -m $msg }
    # 7/12: merge en vez de rebase. El rebase reescribia los CSV que los vigias tienen abiertos
    # ("unable to unlink ... could not detach HEAD") y git quedaba trabado el resto de la corrida (se perdieron los datos de 4-6 pm).
    # El merge solo toca lo que cambio en origin (tools/), y ante choque gana lo de la nube (-X ours).
    # Se sube siempre (aunque no haya commit nuevo) para no dejar varado un commit de una vuelta que fallo.
    for ($i = 0; $i -lt 3; $i++) {
        if ((Test-Path .git\rebase-merge) -or (Test-Path .git\rebase-apply)) { git rebase --abort 2>$null }
        if (Test-Path .git\MERGE_HEAD) { git merge --abort 2>$null }
        git checkout -q HEAD -- . ':(exclude)registros' 2>$null   # lo que fuera de registros/ quedo a medias de una vuelta fallida
        git fetch -q origin main
        git merge -q --no-edit -X ours origin/main
        if ($LASTEXITCODE -ne 0) { git merge --abort 2>$null }
        git push -q origin HEAD:main
        if ($LASTEXITCODE -eq 0) { break }
        Start-Sleep 10
    }
}

$comunes = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\kalshi_vigia.ps1', '-Continuo', '-DejarDormir', '-Segundos', '2', '-MaxMinutos', "$Minutos")
$pN = Start-Process powershell -ArgumentList $comunes -NoNewWindow -PassThru -RedirectStandardOutput "vigia_near.out" -RedirectStandardError "vigia_near.err"
$pB = Start-Process powershell -ArgumentList ($comunes + @('-Moneda', 'BTC', '-SoloTren')) -NoNewWindow -PassThru -RedirectStandardOutput "vigia_btc.out" -RedirectStandardError "vigia_btc.err"
# ZETA (7/12): el bot de BTC con plata de mentira, en su propia vuelta de ~1 s (libro real + spot). Ver tools\zeta.ps1.
$pZ = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\zeta.ps1', '-Minutos', "$Minutos") -NoNewWindow -PassThru -RedirectStandardOutput "zeta.out" -RedirectStandardError "zeta.err"
# INTERRUPTOR (16/12): una vez por corrida revisa si alguna senal + salida pasa TODO el filtro y la prende (plata de mentira). Zeta lo relee cada minuto.
$pI = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\zeta_interruptor.ps1', '-Aplicar') -NoNewWindow -PassThru -RedirectStandardOutput "interruptor.out" -RedirectStandardError "interruptor.err"
# PROMEDIO CASI CERRADO (16/12): una idea de entrada solo en sombra, sin compras. Usa el indice de btc_segundo.ps1. Ver tools\zeta_promedio.ps1.
$pP = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\zeta_promedio.ps1', '-Minutos', "$Minutos") -NoNewWindow -PassThru -RedirectStandardOutput "zeta_promedio.out" -RedirectStandardError "zeta_promedio.err"
# ATRAPADOS, SOLO DOWN (18/12): una vez por corrida arma las ventanas ya cerradas. Solo sombra, sin compras. Ver zeta_atrapados.ps1.
$pA = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\zeta_atrapados.ps1') -NoNewWindow -PassThru -RedirectStandardOutput "zeta_atrapados.out" -RedirectStandardError "zeta_atrapados.err"
# ANALISTA DE BTC de Kaiser (8/12, pedido de Zalo): una sugerencia por minuto (Up/Down/esperar, confianza, motivo) en
# registros/sugerencia_btc.csv, solo con datos publicos de Coinbase. No opera: el reporte de Zeta la mide en sombra (SUGERENCIA KAISER).
# Copia de ZaloLund/kaiser (tools/kaiser_btc_analista.ps1 y contexto_btc.txt con la Fed); la mantiene el chat de Kaiser.
$pK = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\kaiser_btc_analista.ps1', '-MaxMinutos', "$Minutos", '-Salida', 'registros\sugerencia_btc.csv', '-Contexto', 'contexto_btc.txt') -NoNewWindow -PassThru -RedirectStandardOutput "kaiser_analista.out" -RedirectStandardError "kaiser_analista.err"
# VELAS AL SEGUNDO (9/12, pedido de Zalo): WebSocket de Coinbase + indice proxy (Coinbase, Kraken, Bitstamp). Zeta lee sus archivos.
$pW = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'tools\btc_segundo.ps1', '-Minutos', "$Minutos") -NoNewWindow -PassThru -RedirectStandardOutput "btc_segundo.out" -RedirectStandardError "btc_segundo.err"
Write-Output "Vigias prendidos a las $(Get-Date -Format 'HH:mm') (hora de Los Angeles), por $Minutos min."

$fin = (Get-Date).AddMinutes($Minutos + 2)
$fSubir = Join-Path $reg ".zeta_subir"; $subido = Get-Date
while ((Get-Date) -lt $fin -and -not ($pN.HasExited -and $pB.HasExited)) {
    # 16/12: cada 5 s mira si Zeta compro o vendio (.zeta_subir) y sube enseguida sus registros, para que un corte no se los coma
    $prox = (Get-Date).AddSeconds([Math]::Max(5, [Math]::Min(900, ($fin - (Get-Date)).TotalSeconds)))
    while ((Get-Date) -lt $prox) {
        Start-Sleep 5
        $t = if (Test-Path $fSubir) { (Get-Item $fSubir -Force).LastWriteTime } else { $subido }
        if ($t -gt $subido) { $subido = $t; Guardar "zeta: compra o venta (practica) $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -Rapido }
    }
    foreach ($m in 'near', 'btc') {
        $l = Join-Path $reg "vigia_${m}_log.csv"
        $hace = if (Test-Path $l) { [math]::Round(((Get-Date) - (Get-Item $l).LastWriteTime).TotalSeconds) } else { -1 }
        Write-Output "$(Get-Date -Format 'HH:mm') vigia $m`: ultimo registro hace $hace s"
    }
    Guardar "practica: datos de la nube $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
}
foreach ($p in $pN, $pB, $pZ, $pK, $pW, $pI, $pP, $pA) { if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }

# Los registros segundo a segundo de esta corrida van a registros/logs (uno por corrida, para medir estrategias despues)
$sello = Get-Date -Format 'yyyy-MM-dd_HHmm'
foreach ($m in 'near', 'btc') {
    $l = Join-Path $reg "vigia_${m}_log.csv"
    if (Test-Path $l) { Move-Item $l (Join-Path $reg "logs\${sello}_${m}.csv") -Force }
}
$lp = Join-Path $reg "poly_btc_log.csv"   # Polymarket vs Kalshi cada 10 s (3/12)
if (Test-Path $lp) { Move-Item $lp (Join-Path $reg "logs\${sello}_poly_btc.csv") -Force }
foreach ($m in 'near', 'btc') {   # libro real cada vuelta (7/12)
    $lb = Join-Path $reg "libro_${m}_log.csv"
    if (Test-Path $lb) { Move-Item $lb (Join-Path $reg "logs\${sello}_libro_${m}.csv") -Force }
}
$lz = Join-Path $reg "zeta_seg_log.csv"   # Zeta: libro + spot + valor justo cada ~1 s
if (Test-Path $lz) { Move-Item $lz (Join-Path $reg "logs\${sello}_zeta.csv") -Force }
Guardar "practica: fin de corrida $sello"
foreach ($f in 'vigia_near.err', 'vigia_btc.err', 'zeta.err', 'kaiser_analista.err', 'btc_segundo.err', 'interruptor.err', 'zeta_promedio.err', 'zeta_atrapados.err') { if ((Test-Path $f) -and (Get-Item $f).Length) { Write-Output "== $f"; Get-Content $f -Tail 20 } }
Write-Output "Listo."
