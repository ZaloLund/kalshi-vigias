# bajar_kalshi_min.ps1 - baja el precio de Kalshi por minuto de TODAS las ventanas de BTC 15 min de los ultimos -Dias (API publica, solo
# lee) y las velas de 1 min de Coinbase. Deja dos csv para repetir ideas (estudio_ideas.ps1). Se puede cortar y retomar.
#   -Salida     : cierre,ticker,result,strike,t,ya_open,yb_open,yb_high,ya_low   (centavos; t = fin del minuto, unix)
#   -SalidaVelas: t,low,high,open,close,vol
param([int]$Dias = 60, [string]$Salida, [string]$SalidaVelas)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$h = @{ 'User-Agent' = 'vigia-script' }; $kal = 'https://api.elections.kalshi.com/trade-api/v2'
function Pedir([string]$url) { foreach ($k in 1..5) { try { return (Invoke-RestMethod $url -Headers $h -TimeoutSec 15) } catch { Start-Sleep ($k * 2) } }; $null }
$u1 = [long]([Math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 900) * 900); $u0 = $u1 - $Dias * 86400
if (-not (Test-Path $SalidaVelas)) {
    $d = @{}; $a = $u0 - 18000
    while ($a -lt $u1) {
        $b = [Math]::Min($u1, $a + 60 * 290); $r = Pedir ('https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=60&start={0}&end={1}' -f [DateTimeOffset]::FromUnixTimeSeconds($a).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), [DateTimeOffset]::FromUnixTimeSeconds($b).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv))
        foreach ($x in $r) { $d[[long]$x[0]] = $x -join ',' }; $a = $b; Start-Sleep -Milliseconds 120
    }
    [IO.File]::WriteAllLines($SalidaVelas, [string[]]@('t,low,high,open,close,vol') + [string[]]@($d.Keys | Sort-Object | ForEach-Object { $d[$_] }))
}
$ya = @{}; if (Test-Path $Salida) { foreach ($l in [IO.File]::ReadLines($Salida)) { $ya[$l.Split(',')[0]] = 1 } } else { [IO.File]::WriteAllText($Salida, "cierre,ticker,result,strike,t,ya_open,yb_open,yb_high,ya_low`r`n") }
$cur = ''; $mm = @()
do { $r = Pedir "$kal/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts=$u0&max_close_ts=$u1&cursor=$cur"; foreach ($m in $r.markets) { $mm += $m }; $cur = $r.cursor } while ($cur)
$c = 0
foreach ($m in $mm) {
    $cie = ([DateTimeOffset]::Parse($m.close_time, $inv)).ToUnixTimeSeconds(); if ($ya.ContainsKey("$cie") -or $m.result -notin 'yes', 'no') { continue }
    $r = Pedir "$kal/series/KXBTC15M/markets/$($m.ticker)/candlesticks?start_ts=$($cie - 840)&end_ts=$cie&period_interval=1"
    $sb = New-Object Text.StringBuilder
    foreach ($k in $r.candlesticks) { [void]$sb.Append(("{0},{1},{2},{3},{4},{5},{6},{7},{8}`r`n" -f $cie, $m.ticker, $m.result, $m.floor_strike, $k.end_period_ts, ([double]$k.yes_ask.open_dollars * 100), ([double]$k.yes_bid.open_dollars * 100), ([double]$k.yes_bid.high_dollars * 100), ([double]$k.yes_ask.low_dollars * 100))) }
    [IO.File]::AppendAllText($Salida, $sb.ToString()); $c++; Start-Sleep -Milliseconds 40
}
Write-Output "ventanas bajadas: $c de $($mm.Count)"
