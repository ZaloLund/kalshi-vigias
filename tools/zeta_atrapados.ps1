# zeta_atrapados.ps1 - ATRAPADOS, SOLO DOWN (18/12): regla nueva en SOMBRA, sin compras y fuera del interruptor. Escrita antes del primer caso:
# notas\estudio-btc-adelanto.md. No se ajusta. Corre al empezar cada corrida de la nube y arma las ventanas ya cerradas con el libro por segundo de Zeta.
# Vela trampa (1 min): su maximo pasa el de las 120 anteriores, volumen 1.5x su promedio o mas, cierra abajo de ese maximo viejo y delta positivo -> Down.
#   Precio y volumen de Coinbase, delta de Binance. Entra la primera de la ventana con 3+ min, al ask de Down de la 1.a foto de 3 a 10 s despues. Aguanta al cierre.
# Una fila por ventana en registros/zeta_atrapados.csv: la senal (si hubo) y el ask de Down a los 15..3 min que faltaban, que es de donde sale el control.
# -Desde (unix) y -Salida son solo para probar. Lo muestra zeta_atrapados_ver.ps1.
param([long]$Desde = 1797646500, [string]$Reg = '', [string]$Salida = '')
$ErrorActionPreference = 'Stop'; $inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; $cabH = @{ 'User-Agent' = 'vigia-script' }
if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }; if (-not $Salida) { $Salida = Join-Path $Reg 'zeta_atrapados.csv' }
$zona = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
function Unix([datetime]$t) { ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::SpecifyKind($t, 'Unspecified'), $zona)).ToUnixTimeMilliseconds() }
function Pedir([string]$u) { foreach ($k in 1..5) { try { return (Invoke-RestMethod $u -Headers $cabH -TimeoutSec 20) } catch { if ($k -eq 5) { throw }; Start-Sleep ($k * 2) } } }
$ult = $Desde; if (Test-Path $Salida) { foreach ($r in (Import-Csv $Salida)) { if ([long]$r.cierre -gt $ult) { $ult = [long]$r.cierre } } }
# --- libro por segundo: los registros que terminaron despues de la ultima ventana anotada ---
$asks = @{}; $tope = 0L
foreach ($f in (Get-ChildItem (Join-Path $Reg 'logs') -Filter '*_zeta.csv' | Sort-Object Name)) {
    if ((Unix ([datetime]::ParseExact($f.Name.Substring(0, 15), 'yyyy-MM-dd_HHmm', $inv))) / 1000 -lt $ult) { continue }
    foreach ($l in [IO.File]::ReadLines($f.FullName)) {
        if ($l.Length -lt 40 -or $l[0] -ne '2') { continue }; $x = $l.Split(','); if ($x.Count -lt 7) { continue }
        $t = [datetime]::MinValue; if (-not [datetime]::TryParseExact($x[0], 'yyyy-MM-dd HH:mm:ss.f', $inv, 'None', [ref]$t)) { continue }
        $ms = Unix $t; if ($ms -gt $tope) { $tope = $ms }; $sg = $ms / 1000 - [Math]::Floor($ms / 60000) * 60; if ($sg -lt 3 -or $sg -gt 10) { continue }
        $m0 = [long][Math]::Floor($ms / 60000) * 60; if (-not $asks.ContainsKey($m0) -or $ms -lt $asks[$m0][0]) { $asks[$m0] = @($ms, $x[1], [double]::Parse($x[5], $inv)) }
    }
}
$hasta = [long][Math]::Floor($tope / 900000) * 900   # una ventana partida entre dos corridas espera a la corrida siguiente
if ($hasta -le $ult) { "atrapados: nada nuevo (anotado hasta $([DateTimeOffset]::FromUnixTimeSeconds($ult).ToString('u')))"; return }
# --- velas de Coinbase (24 h antes, para la tendencia), delta de Binance y resultados ---
$velas = @{}; for ($a = $ult - 900 - 86400 - 600; $a -lt $hasta; $a += 17400) { $b = [Math]::Min($a + 17400, $hasta)
    foreach ($c in (Pedir ('https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=60&start={0}&end={1}' -f [DateTimeOffset]::FromUnixTimeSeconds($a).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), [DateTimeOffset]::FromUnixTimeSeconds($b).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)))) { $velas[[long]$c[0]] = [double[]]@($c[1], $c[2], $c[3], $c[4], $c[5]) }; Start-Sleep -Milliseconds 150 }
$delta = @{}; for ($a = $ult - 1800; $a -lt $hasta; $a += 60000) { foreach ($k in (Pedir "https://data-api.binance.vision/api/v3/klines?symbol=BTCUSDT&interval=1m&limit=1000&startTime=$($a * 1000)&endTime=$($hasta * 1000)")) { $delta[[long]$k[0] / 1000] = 2 * [double]::Parse($k[9], $inv) - [double]::Parse($k[5], $inv) } }
$res = @{}; $cur = ''; do { $r = Pedir "https://api.elections.kalshi.com/trade-api/v2/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts=$ult&max_close_ts=$($hasta + 1)&cursor=$cur"; foreach ($m in $r.markets) { $res[([DateTimeOffset]::Parse($m.close_time, $inv)).ToUnixTimeSeconds()] = @($m.ticker, $m.result) }; $cur = $r.cursor } while ($cur)
# --- ventana por ventana ---
$mins = 15..3; $filas = New-Object System.Collections.Generic.List[string]; $nS = 0
for ($cie = $ult + 900; $cie -le $hasta; $cie += 900) {
    $w = $res[$cie]; if (-not $w -or $w[1] -notin 'yes', 'no') { if ($cie -gt $hasta - 7200) { break }; continue }   # sin resultado todavia: se espera
    $sen = ''; $aS = ''; $tend = ''; $est = 'sin senal'; $falt = 0
    $pr = @(foreach ($m in $mins) { $t = $cie - 60 * $m; $q = $asks[$t]; if ($q -and $q[1] -eq $w[0] -and $q[2] -ge 1 -and $q[2] -le 99) { $q[2].ToString('0.0', $inv) } else { '' } })
    for ($i = 0; $i -lt $mins.Count -and -not $sen; $i++) {
        $t = $cie - 60 * $mins[$i] - 60; $v = $velas[$t]; if (-not $v -or -not $delta.ContainsKey($t)) { $falt++; continue }
        $mx = 0.0; $vo = 0.0; $ok = $true; for ($j = 1; $j -le 120; $j++) { $z = $velas[$t - 60 * $j]; if (-not $z) { $ok = $false; break }; if ($z[1] -gt $mx) { $mx = $z[1] }; $vo += $z[4] }
        if (-not $ok) { $falt++; continue }
        if ($v[1] -gt $mx -and $v[3] -lt $mx -and $v[4] -ge 1.5 * $vo / 120 -and $delta[$t] -gt 0) { $sen = $mins[$i]; $aS = $pr[$i]; $est = if ($aS) { 'caso' } else { 'sin precio' }; $nS++ }
    }
    if (-not $sen -and $falt) { $est = 'faltan velas' }; if ($est -eq 'sin senal' -and -not ($pr | Where-Object { $_ })) { $est = 'sin libro' }
    $tR = $cie - 60 * $(if ($sen) { [int]$sen } else { 15 }) - 60; if ($velas[$tR] -and $velas[$tR - 86400]) { $tend = (100 * ($velas[$tR][3] / $velas[$tR - 86400][3] - 1)).ToString('0.00', $inv) }
    $filas.Add((@([TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($cie).UtcDateTime, $zona).ToString('yyyy-MM-dd HH:mm', $inv), $cie, $w[0], [int]($w[1] -eq 'no'), $est, $sen, $aS, $tend) + $pr) -join ',')
}
if (-not $filas.Count) { 'atrapados: todavia sin ventanas con resultado'; return }
if (-not (Test-Path $Salida)) { [IO.File]::WriteAllText($Salida, 'cierre_la,cierre,ticker,gana_down,estado,min_senal,ask_senal_c,btc_24h_pct,' + (($mins | ForEach-Object { "a$_" }) -join ',') + "`r`n") }
[IO.File]::AppendAllText($Salida, ($filas -join "`r`n") + "`r`n"); "atrapados: $($filas.Count) ventanas nuevas, $nS con senal Down"
