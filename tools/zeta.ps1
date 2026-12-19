# zeta.ps1 - ZETA (version definitiva, 7/12; OK de Zalo via Z cerebro): el bot de BTC 15 min con PLATA DE MENTIRA.
# Nunca manda una orden real ni toca una cuenta: solo lee datos publicos (libro de Kalshi y spot de Coinbase) y anota.
#
# Cada ~1 s lee el LIBRO REAL de Kalshi (/orderbook: ask para comprar, bid para vender; nunca /markets) y el spot de BTC.
# Si el libro tiene mas de 5 s, no opera. Banca de mentira de $50 (recargas 7/12 y 8/12), 1/16 de la banca por compra (10/12; antes 1/8).
#
# CAMBIO 8/12 (OK de Zalo via Z cerebro: «tu dale lo que tengas que hacer»; en 107 operaciones $50 -> $7, ADELANTO perdia en
# todas sus variantes y aguantar ADELANTO al cierre costo -$38.77). Desde el 8/12 en VIVO solo opera, en el minuto 2-10 de la
# ventana y con tamano fijo light (1/8):
#   ESTILO ZALO   : la misma entrada y salida que su sombra (subidon/salto, cash bid >= max(75, entrada+15), corte 13c abajo o
#                   vela fuerte en contra, y flip al otro lado si la sombra da vuelta). Hasta 4 compras por ventana.
#   RECHAZO MECHA / INDECISION : la senal de vela (lado a 20-60c) y AGUANTA al cierre: en sombra es lo que mejor dio
#                   (RECHAZO MECHA +11.6c aguantando vs -3.5c fijo 75 y +8.0c con vela contraria, n=12; INDECISION n=3).
#   JAK ZONA y ADELANTO pasan a sombra (sombra_velas.csv como 'JAK ZONA (sombra)' / 'ADELANTO (sombra)'). Veredicto con 100.
# Lo de abajo (ENTRADAS / SALIDA) describe las reglas viejas: la salida vieja queda solo para compras de antes del cambio.
#
# VALOR JUSTO: chance de que gane Up segun el spot = Normal(z), z = distancia% al objetivo / (volatilidad de 1 min * raiz(min
#   que faltan)). Es la misma cuenta de la tabla medida de 60 dias (tabla_prob_btc.csv) y la normal la sigue de cerca.
# ATRASO: Kalshi reacciona tarde al spot. Cada minuto se mide en vivo cuantos segundos tarda el libro en seguir al spot.
#   Se entra solo si el libro TODAVIA no se movio (el ask esta por debajo del valor justo); si ya se movio, no se entra.
# ENTRADAS:
#   JAK ZONA  (el metodo de JAR/JAK, «good entry»): el lado cuesta 38-48c; el spot rebota en una zona de soporte/demanda de
#             las velas de 15 min / 1 h a favor de ese lado; la ultima vela de 1 min lo confirma; 5+ min al cierre; y el
#             libro no se adelanto (valor justo >= ask - 3).
#   ADELANTO  (lo que ya tenia Zeta, ahora con el libro real): el spot se movio y el libro quedo atrasado: valor justo
#             8c+ arriba del ask, ask 20-80c, 3+ min al cierre.
# SALIDA (cada vuelta; regla de oro: sin senal clara, lo que pierda menos):
#   - vender si el bid (menos la comision) ya vale tanto como aguantar (valor justo); con bid 70c+ se vende salvo que el spot
#     siga empujando (valor justo 3c+ arriba del bid) -> aguanta al cierre.
#   - JAK ZONA: si el spot rompe la zona en contra, corta al bid (stop).
#   - ultimos 2 min con bid 50-70c (tierra de nadie): vende si aguantar no vale mas.
# EN SOMBRA, por cada compra: que hubiera dado vender fijo a 70, 75 u 80c, o aguantar siempre.
# Registros: registros/zeta_operaciones.csv, zeta_cierres.csv, zeta_abierta.csv; cada vuelta registros/zeta_seg_log.csv.
# Aviso al celu SOLO al cerrar: «✅ Zeta · regla · LADO · +$x · banca $y».
param([int]$Minutos = 340, [double]$Segundos = 1, [switch]$SinCelular)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$kalshi = 'https://api.elections.kalshi.com/trade-api/v2'
$h = @{ 'User-Agent' = 'vigia-script' }
$reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'
$fOps = Join-Path $reg 'zeta_operaciones.csv'; $fCie = Join-Path $reg 'zeta_cierres.csv'; $fAb = Join-Path $reg 'zeta_abierta.csv'; $fSeg = Join-Path $reg 'zeta_seg_log.csv'; $fBan = Join-Path $reg 'zeta_banca.csv'
$BANCA_INI = 50.0
function F([double]$x, [string]$f = '0.00') { $x.ToString($f, $inv) }
function Ahora { (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv) }
function ComOrden([int]$n, [double]$c) { if ($n -le 0 -or $c -le 0 -or $c -ge 100) { return 0 }; $q = $c / 100; [Math]::Ceiling(7 * $n * $q * (1 - $q) - 1e-9) / 100 }   # dolares
function Phi([double]$x) {   # normal acumulada (Abramowitz-Stegun)
    $t = 1 / (1 + 0.2316419 * [Math]::Abs($x)); $d = 0.3989422804 * [Math]::Exp(-$x * $x / 2)
    $p = $d * $t * (0.3193815 + $t * (-0.3565638 + $t * (1.781478 + $t * (-1.821256 + $t * 1.330274))))
    if ($x -ge 0) { 1 - $p } else { $p }
}
function Celular([string]$texto) {
    Write-Output "  [zeta] celular: $texto"
    if ($SinCelular) { return }
    try {
        $tf = Join-Path $reg '.ntfy_topic'; if (-not (Test-Path $tf)) { return }
        $topic = (Get-Content $tf -Raw).Trim()
        Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic" -Body ([Text.Encoding]::UTF8.GetBytes($texto)) -TimeoutSec 5 -Headers @{ 'Title' = 'Zeta (BTC)'; 'Priority' = 'default'; 'Tags' = 'moneybag' } | Out-Null
    } catch { }
}
function Anotar([string]$f, [string]$cab, [object[]]$v) {
    if (-not (Test-Path $f)) { Add-Content $f $cab -Encoding UTF8 }
    Add-Content $f (($v | ForEach-Object { "$_" -replace ',', ';' }) -join ',') -Encoding UTF8   # 7/12: sin comas adentro de un valor (corren las columnas)
}

. (Join-Path $PSScriptRoot 'zeta_pendientes.ps1')   # 16/12: cierres pendientes y candado
# --- banca y compra abierta de corridas anteriores ---
$script:banca = $BANCA_INI
if (Test-Path $fBan) { $ult = Import-Csv $fBan | Select-Object -Last 1; if ($ult) { $script:banca = [double]::Parse($ult.banca_usd, $inv) } }
function Guardar-Banca([string]$que) { Anotar $fBan 'hora,banca_usd,que' @((Ahora), (F $script:banca), $que) }
# 8/12: recarga a $50 de mentira para comparar limpio desde el cambio. Una sola vez, en la primera vuelta sin compra abierta
# (asi la compra vieja que quedaba abierta no se mezcla). El reporte cuenta desde la fila 'recarga 8/12' de zeta_banca.csv.
$script:recargado = (Test-Path $fBan) -and [bool](Select-String -Path $fBan -Pattern 'recarga 8/12' -SimpleMatch -Quiet)
function Recargar {
    if ($script:recargado -or $script:pos) { return }
    $script:banca = 50.0; Guardar-Banca 'recarga 8/12'; $script:recargado = $true
    Write-Output "  [zeta] banca recargada a `$50 de mentira (cambio del 8/12)"
}
$script:pos = $null
if (Test-Path $fAb) {
    $a = Import-Csv $fAb | Select-Object -First 1
    if ($a) { $script:pos = [pscustomobject]@{ Clave = $a.clave; Tk = $a.ticker; Regla = $a.regla; Lado = $a.lado; P = [double]::Parse($a.entrada_c, $inv); N = [int]$a.contratos
        Com = [double]::Parse($a.comision_usd, $inv); Zona = [double]::Parse($a.zona, $inv); ZArriba = ($a.zona_arriba -eq '1'); Cierre = [datetime]::Parse($a.cierre_utc, $inv).ToUniversalTime()
        B70 = [double]::Parse($a.b70, $inv); B75 = [double]::Parse($a.b75, $inv); B80 = [double]::Parse($a.b80, $inv); Fuerte = ($a.fuerte -ne '0') } }
}
function Guardar-Abierta {
    $cab = 'clave,ticker,regla,lado,entrada_c,contratos,comision_usd,zona,zona_arriba,cierre_utc,b70,b75,b80,fuerte'
    Set-Content $fAb $cab -Encoding UTF8   # sin compra abierta queda solo el encabezado (git no ve archivos borrados con registros/*.csv)
    $p = $script:pos; if (-not $p) { return }
    Remove-Item $fAb -Force
    Anotar $fAb $cab @($p.Clave, $p.Tk, $p.Regla, $p.Lado, (F $p.P '0.0'), $p.N, (F $p.Com), (F $p.Zona), $(if ($p.ZArriba) { 1 } else { 0 }), $p.Cierre.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), (F $p.B70 '0.0'), (F $p.B75 '0.0'), (F $p.B80 '0.0'), $(if ($p.Fuerte) { 1 } else { 0 }))
}
$script:somb = New-Object System.Collections.Generic.List[object]   # compras ya cerradas que siguen midiendo la sombra hasta el cierre
function Cerrar([double]$salida, [string]$motivo, [bool]$vendida) {
    # $salida en centavos: bid de venta, o 100/0 al cierre de la ventana
    $p = $script:pos; $n = $p.N
    $comV = if ($vendida) { ComOrden $n $salida } else { 0 }
    $neto = $n * ($salida - $p.P) / 100 - $p.Com - $comV
    Bloquear; try {
    $script:banca = [Math]::Round($script:banca + $n * $salida / 100 - $comV, 4); Guardar-Banca "$(if ($vendida) { 'venta' } else { 'cierre' }) $($p.Tk)"
    Anotar $fOps 'hora,ticker,regla,lado,accion,precio_c,contratos,comision_usd,motivo,valor_justo_c,spot,atraso_s,min_rest,banca_usd' @((Ahora), $p.Tk, $p.Regla, $p.Lado, $(if ($vendida) { 'venta' } else { 'cierre' }), (F $salida '0.0'), $n, (F $comV), $motivo, (F $script:fairLado '0.0'), (F $script:spot), (F $script:atraso '0.0'), (F $script:minRest '0.0'), (F $script:banca))
    $p | Add-Member -Force Salida $salida; $p | Add-Member -Force Neto $neto; $p | Add-Member -Force Motivo $motivo; $p | Add-Member -Force BancaD $script:banca
    $script:somb.Add($p); Guardar-Pendientes; $script:pos = $null; Guardar-Abierta
    } finally { Soltar }; Pedir-Subida
    $ic = if ($neto -ge 0) { [char]::ConvertFromUtf32(0x2705) } else { [char]::ConvertFromUtf32(0x274C) }   # 7/12: sin BOM el emoji literal llegaba roto
    $sg = if ($neto -ge 0) { '+' } else { '-' }
    Celular ("{0} Zeta{6}{1}{6}{2}{6}{3}`${4}{6}banca `${5}" -f $ic, $p.Regla, $p.Lado.ToUpper(), $sg, (F ([Math]::Abs($neto))), (F $script:banca), " $([char]0x00B7) ")
    if ($p.Regla -like 'AUTO *') { Auto-Revisar $p.Regla }   # 16/12: INTERRUPTOR
}
# Sombra: despues de vender se sigue mirando el bid hasta el cierre (vender fijo a 70/75/80 = el bid de la primera vez que
# llego). La fila de zeta_cierres.csv se escribe al cerrar la ventana; el resumen calcula fijo 70/75/80 y aguantar con el resultado.
function Sombra-Seguir([bool]$todas) {
    foreach ($p in $script:somb.ToArray()) {
        if (-not $todas -and $script:libro -and $p.Tk -eq $script:libro.Tk) {
            $bid = if ($p.Lado -eq 'Up') { $script:libro.UpBid } else { $script:libro.DnBid }
            $b0 = "$($p.B70)|$($p.B75)|$($p.B80)"
            if ($bid -ge 70 -and -not $p.B70) { $p.B70 = $bid }; if ($bid -ge 75 -and -not $p.B75) { $p.B75 = $bid }; if ($bid -ge 80 -and -not $p.B80) { $p.B80 = $bid }
            if ($b0 -ne "$($p.B70)|$($p.B75)|$($p.B80)") { Guardar-Pendientes }
            continue
        }
        Bloquear; try {
        Anotar $fCie 'clave,ticker,regla,lado,entrada_c,contratos,comision_entrada_usd,salida_c,neto_usd,banca_usd,motivo_salida,b70_c,b75_c,b80_c,hora_cierre' @($p.Clave, $p.Tk, $p.Regla, $p.Lado, (F $p.P '0.00'), $p.N, (F $p.Com), (F $p.Salida '0.0'), (F $p.Neto), (F $p.BancaD), $p.Motivo, (F $p.B70 '0.0'), (F $p.B75 '0.0'), (F $p.B80 '0.0'), (Ahora))
        $script:somb.Remove($p) | Out-Null; Guardar-Pendientes
        } finally { Soltar }
    }
}
Leer-Pendientes; if ($script:pos -and (Abierta-YaCerrada $script:pos)) { $script:pos = $null; Guardar-Abierta }   # 16/12: retomar despues de un corte
$script:resT = [datetime]::MinValue
function Resultado([string]$tk) {
    if (((Get-Date) - $script:resT).TotalSeconds -lt 10) { return $null }
    $script:resT = Get-Date
    try { $r = (Invoke-RestMethod "$kalshi/markets/$tk" -Headers $h -TimeoutSec 5).market.result; if ($r -in 'yes', 'no') { return $r } } catch { }
    $null
}

# --- mercado, libro, spot ---
$script:m = $null; $script:strike = 0; $script:cierreU = [datetime]::MinValue; $script:desf = 0.0
function Mercado {
    $r = Invoke-RestMethod "$kalshi/markets?series_ticker=KXBTC15M&status=open&limit=5" -Headers $h -TimeoutSec 5
    $mm = $r.markets | Sort-Object { [datetime]$_.close_time } | Select-Object -First 1
    $script:m = $mm; $script:strike = [double]$mm.floor_strike; $script:cierreU = ([datetime]$mm.close_time).ToUniversalTime()
    $script:entradasV = 0; $script:toque = $null
    # desfase Coinbase vs indice de Kalshi: ultima ventana liquidada (valor final vs vela de Coinbase de ese minuto)
    try {
        $s = (Invoke-RestMethod "$kalshi/markets?series_ticker=KXBTC15M&status=settled&limit=1" -Headers $h -TimeoutSec 5).markets[0]
        $fin = ([datetime]$s.close_time).ToUniversalTime(); $ini = $fin.AddSeconds(-60)
        $raw = Invoke-RestMethod "https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=60&start=$($ini.ToString('yyyy-MM-ddTHH:mm:ssZ'))&end=$($fin.ToString('yyyy-MM-ddTHH:mm:ssZ'))" -Headers $h -TimeoutSec 5
        $v = @($raw | ForEach-Object { , $_ }) | Select-Object -Last 1
        $cb = ([double]$v[3] + [double]$v[4]) / 2
        $d = ([double]::Parse($s.expiration_value, $inv) - $cb) / $cb
        if ([Math]::Abs($d) -lt 0.002) { $script:desf = $d }
    } catch { }
}
function Libro {
    $t0 = Get-Date
    $ob = (Invoke-RestMethod "$kalshi/markets/$($script:m.ticker)/orderbook?depth=10" -Headers $h -TimeoutSec 3).orderbook_fp
    $lv = { param($l) @(@($l) | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ P = [double]::Parse($_[0], $inv) * 100; Q = [double]::Parse($_[1], $inv) } } | Sort-Object P -Descending) }
    $y = & $lv $ob.yes_dollars; $n = & $lv $ob.no_dollars
    $script:libro = [pscustomobject]@{ T = $t0.AddSeconds(((Get-Date) - $t0).TotalSeconds / 2); Tk = $script:m.ticker
        UpBid = $(if ($y.Count) { $y[0].P } else { 0 }); DnBid = $(if ($n.Count) { $n[0].P } else { 0 })
        UpBids = $y; DnBids = $n }
    $script:libro | Add-Member UpAsk $(if ($n.Count) { 100 - $n[0].P } else { 100 })
    $script:libro | Add-Member DnAsk $(if ($y.Count) { 100 - $y[0].P } else { 100 })
}
function Spot { [double]::Parse((Invoke-RestMethod 'https://api.exchange.coinbase.com/products/BTC-USD/ticker' -Headers $h -TimeoutSec 3).price, $inv) }

# --- 9/12: VELAS AL SEGUNDO (pedido de Zalo) ---
# tools\btc_segundo.ps1 corre al lado (lo lanza nube_correr.ps1), escucha cada operacion de Coinbase por WebSocket y deja las
# velas de 1 min de los ultimos ~30 min en registros/.btc_ws_velas.csv (demora medida ~0.05 s). Si el archivo esta fresco
# (< 5 s), esas velas reemplazan a las de /candles en los minutos recientes: las senales ven la vela que cierra al segundo.
# Si el WebSocket se cae, queda /candles con start/end como respaldo. $script:velasFuente dice cual se uso.
$script:velasCB = @(); $script:velasFuente = 'candles'; $fWSV = Join-Path $reg '.btc_ws_velas.csv'; $fWSE = Join-Path $reg '.btc_ws_estado.csv'
function Velas-WS {
    $script:velasFuente = 'candles'
    try {
        if (-not (Test-Path $fWSV) -or ((Get-Date) - (Get-Item $fWSV).LastWriteTime).TotalSeconds -gt 5) { return }
        $d = @{}; foreach ($x in $script:velasCB) { $d[[long]$x[0]] = $x }
        $n = 0
        foreach ($l in [IO.File]::ReadAllLines($fWSV)) {
            if ($l -notmatch '^\d') { continue }
            $c = $l.Split(','); $d[[long]$c[0]] = @([long]$c[0], [double]::Parse($c[1], $inv), [double]::Parse($c[2], $inv), [double]::Parse($c[3], $inv), [double]::Parse($c[4], $inv), [double]::Parse($c[5], $inv)); $n++
        }
        if ($n -eq 0) { return }
        $script:velas1 = @($d.Keys | Sort-Object | ForEach-Object { , $d[$_] } | Select-Object -Last 290)
        $script:velasFuente = 'websocket'
    } catch { }
}
# INDICE PROXY (como CF Benchmarks, con el que liquida Kalshi: promedio de varios exchanges, y para el cierre el promedio de
# las lecturas por segundo del ultimo minuto). En sombra: en el ultimo minuto de cada ventana junta Coinbase y el indice, y al
# cambiar de ventana anota en registros/indice_proxy.csv que habria dicho cada uno contra el objetivo. El reporte lo compara con
# el resultado real de Kalshi (caso del 7/12: Coinbase daba Up y cerro Down).
$script:ixTk = ''; $script:ixStrike = 0; $script:ixL = New-Object System.Collections.Generic.List[object]; $script:ixDem = -1; $fIX = Join-Path $reg 'indice_proxy.csv'
function Indice-Proxy([double]$segR) {
    $lb = $script:libro
    if ($script:ixTk -and $lb.Tk -ne $script:ixTk -and $script:ixL.Count) {
        $L = $script:ixL; $cbP = ($L | Measure-Object Cb -Average).Average; $ixP = ($L | Measure-Object Ix -Average).Average
        Anotar $fIX 'ticker,objetivo,lecturas,coinbase_final,coinbase_prom60,indice_final,indice_prom60,demora_ws_s,velas' @($script:ixTk, (F $script:ixStrike), $L.Count, (F $L[-1].Cb), (F $cbP '0.00'), (F $L[-1].Ix), (F $ixP '0.00'), (F $script:ixDem '0.000'), $script:velasFuente)
        $script:ixL.Clear()
    }
    $script:ixTk = $lb.Tk; $script:ixStrike = $script:strike
    if ($segR -gt 62) { return }
    $ix = 0.0
    try { if ((Test-Path $fWSE) -and ((Get-Date) - (Get-Item $fWSE).LastWriteTime).TotalSeconds -le 5) { $c = ([IO.File]::ReadAllLines($fWSE))[1].Split(','); $ix = [double]::Parse($c[4], $inv); $script:ixDem = [double]::Parse($c[7], $inv) } } catch { }
    if ($ix -gt 0) { $script:ixL.Add([pscustomobject]@{ Cb = $script:spot; Ix = $ix }) }
}

# --- volatilidad, velas de 1 min y zonas ---
$script:sd1 = 0.05; $script:velas1 = @(); $script:velasT = [datetime]::MinValue; $script:zonas = @(); $script:zonasT = [datetime]::MinValue
function Velas {
    if (((Get-Date) - $script:velasT).TotalSeconds -ge 10) {   # 7/12: cada 10 s (antes 30) para ver enseguida la vela que cierra
        $script:velasT = Get-Date
        try {
            # 9/12: SIN start/end Coinbase da una copia cacheada que llega 3-5 min tarde (las senales salian en el minuto 1, 6 u 11
            # de la ventana, y por eso Zeta en vivo casi no entraba en el minuto 2-10). Con start/end llega la vela en curso.
            $fU = [DateTimeOffset]::UtcNow
            $raw = Invoke-RestMethod ("https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=60&start={0}&end={1}" -f $fU.AddMinutes(-290).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), $fU.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)) -Headers $h -TimeoutSec 5
            $v = @($raw | ForEach-Object { , $_ } | Sort-Object { [long]$_[0] })   # viejas primero; [t, low, high, open, close, vol]
            # 7/12: Coinbase entrega las velas de 1 min ~2 min tarde y a veces sin la que esta en curso. Las senales leen v[-2] como
            # la recien cerrada, asi que si la ultima ya cerro se agrega una copia como "en curso" para no perder una vela.
            if ($v.Count -and [long]$v[-1][0] + 60 -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) { $u = $v[-1]; $v += , @(([long]$u[0] + 60), $u[4], $u[4], $u[4], $u[4], 0) }
            $script:velasCB = $v; $script:velas1 = $v
            $ret = for ($j = $v.Count - 61; $j -lt $v.Count - 1; $j++) { ([double]$v[$j + 1][4] - [double]$v[$j][4]) / [double]$v[$j][4] * 100 }
            $mu = ($ret | Measure-Object -Average).Average
            $sd = [Math]::Sqrt((($ret | ForEach-Object { ($_ - $mu) * ($_ - $mu) }) | Measure-Object -Average).Average)
            if ($sd -gt 0) { $script:sd1 = $sd }
        } catch { }
    }
    Velas-WS
    if (((Get-Date) - $script:zonasT).TotalMinutes -ge 5) {
        $script:zonasT = Get-Date
        try {
            $niv = @(); $ref = 0
            foreach ($g in 900, 3600) {
                $fU = [DateTimeOffset]::UtcNow   # 9/12: con start/end (sin eso, copia cacheada atrasada)
                $raw = Invoke-RestMethod ("https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity={0}&start={1}&end={2}" -f $g, $fU.AddSeconds(-$g * 290).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), $fU.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)) -Headers $h -TimeoutSec 5
                $v = @($raw | ForEach-Object { , $_ } | Sort-Object { [long]$_[0] })
                for ($i = 2; $i -lt $v.Count - 2; $i++) {
                    $hi = [double]$v[$i][2]; $lo = [double]$v[$i][1]; $esH = $true; $esL = $true
                    foreach ($j in ($i - 2), ($i - 1), ($i + 1), ($i + 2)) { if ([double]$v[$j][2] -ge $hi) { $esH = $false }; if ([double]$v[$j][1] -le $lo) { $esL = $false } }
                    if ($esH) { $niv += $hi }; if ($esL) { $niv += $lo }
                }
                if ($g -eq 3600) { $script:velas60 = $v }   # 9/12: para NIVELES OBVIOS (dia anterior, apertura del dia)
                $ref = [double]$v[-1][4]
            }
            $z = @(); foreach ($n in ($niv | Where-Object { [Math]::Abs($_ - $ref) / $ref -le 0.015 } | Sort-Object)) { if (-not $z.Count -or ($n - $z[-1]) / $n -gt 0.0005) { $z += $n } }
            $script:zonas = $z
        } catch { }
    }
}
function Justo([double]$spot, [double]$segR) {   # chance de Up en centavos
    if ($script:strike -le 0) { return -1 }
    $d = ($spot * (1 + $script:desf) - $script:strike) / $script:strike * 100
    $min = [Math]::Max($segR / 60, 0.02)
    [Math]::Min(99.5, [Math]::Max(0.5, 100 * (Phi ($d / ($script:sd1 * [Math]::Sqrt($min))))))
}

# --- atraso en vivo: cuantos segundos tarda el medio del libro en seguir al valor justo ---
$hist = New-Object System.Collections.Generic.List[object]
$script:atraso = 0; $script:atrasoT = Get-Date
function Medir-Atraso {
    if (((Get-Date) - $script:atrasoT).TotalSeconds -lt 60) { return }
    $script:atrasoT = Get-Date
    $x = @($hist | Where-Object { $_.Tk -eq $script:m.ticker -and $_.Mid -gt 3 -and $_.Mid -lt 97 -and $_.Justo -ge 0 }); if ($x.Count -lt 120) { return }
    $dt = ($x[-1].T - $x[0].T).TotalSeconds / ($x.Count - 1); if ($dt -le 0) { return }
    $mejor = -2; $mejorL = 0
    for ($L = 0; $L -le [int](20 / $dt); $L++) {
        $a = New-Object System.Collections.Generic.List[double]; $b = New-Object System.Collections.Generic.List[double]
        for ($i = $L + 3; $i -lt $x.Count; $i++) { $a.Add($x[$i - $L].Justo - $x[$i - $L - 3].Justo); $b.Add($x[$i].Mid - $x[$i - 3].Mid) }
        if ($a.Count -lt 60) { continue }
        $ma = ($a | Measure-Object -Average).Average; $mb = ($b | Measure-Object -Average).Average
        $sab = 0; $saa = 0; $sbb = 0; for ($k = 0; $k -lt $a.Count; $k++) { $sab += ($a[$k] - $ma) * ($b[$k] - $mb); $saa += ($a[$k] - $ma) * ($a[$k] - $ma); $sbb += ($b[$k] - $mb) * ($b[$k] - $mb) }
        if ($saa -gt 0 -and $sbb -gt 0) { $c = $sab / [Math]::Sqrt($saa * $sbb); if ($c -gt $mejor) { $mejor = $c; $mejorL = $L } }
    }
    $script:atraso = [Math]::Round($mejorL * $dt, 1)
}

# --- comprar al libro real (asks = 100 - bids del otro lado), hasta 1c mas caro que el mejor ask ---
function Comprar([string]$regla, [string]$lado, [string]$motivo, [double]$zona, [bool]$zArriba, [bool]$fuerte = $true) {
    # 7/12 7:15 pm (filosofia de Zalo: vivir del cash out; como JAR): senal fuerte = 1/4 de la banca; floja = la mitad (1/8).
    $lb = $script:libro
    $niveles = if ($lado -eq 'Up') { $lb.DnBids } else { $lb.UpBids }
    if (-not $niveles.Count) { return }
    # 8/12: tamano fijo light (1/8) para todo, para que una mala no vacie la banca. $fuerte queda solo en el nombre de la regla.
    # 10/12 (decision de Zalo): RECHAZO MECHA e INDECISION, las dos que compran en vivo, a 1/16 de la banca.
    $parte = if ($regla -in 'RECHAZO MECHA', 'INDECISION' -or $regla -like 'AUTO *') { 16 } else { 8 }
    $best = 100 - $niveles[0].P; $plata = $script:banca / $parte; $n = 0; $costo = 0.0
    foreach ($l in $niveles) {
        $pr = 100 - $l.P; if ($pr -gt $best + 1) { break }
        $q = [Math]::Min([Math]::Floor($l.Q), [Math]::Floor(($plata - $costo - (ComOrden ($n + 1) $pr)) / ($pr / 100)))
        if ($q -le 0) { break }
        $n += $q; $costo += $q * $pr / 100
    }
    $n = [int]$n; if ($n -lt 1) { return }
    $prom = $costo / $n * 100; $com = ComOrden $n $prom
    if ($costo + $com -gt $script:banca) { return }
    Bloquear; try {
    $script:banca = [Math]::Round($script:banca - $costo - $com, 4); Guardar-Banca "compra $($script:m.ticker)"
    $clave = "$(Ahora)|$($script:m.ticker)|$regla|$lado"
    $script:pos = [pscustomobject]@{ Clave = $clave; Tk = $script:m.ticker; Regla = $regla; Lado = $lado; P = [Math]::Round($prom, 2); N = $n; Com = $com; Zona = $zona; ZArriba = $zArriba; Cierre = $script:cierreU; Fuerte = $fuerte; B70 = 0.0; B75 = 0.0; B80 = 0.0 }
    $script:entradasV++
    Guardar-Abierta
    Anotar $fOps 'hora,ticker,regla,lado,accion,precio_c,contratos,comision_usd,motivo,valor_justo_c,spot,atraso_s,min_rest,banca_usd' @((Ahora), $script:m.ticker, $regla, $lado, 'compra', (F $prom '0.0'), $n, (F $com), $motivo, (F $script:fairLado '0.0'), (F $script:spot), (F $script:atraso '0.0'), (F $script:minRest '0.0'), (F $script:banca))
    } finally { Soltar }; Pedir-Subida
    Write-Output "  [zeta] COMPRA $regla $lado $n a $(F $prom '0.0')c ($motivo) banca `$$(F $script:banca)"
}

# SESGO (7/12, medido en la primera prueba): el valor justo del modelo quedaba ~5c por debajo del libro en toda la ventana
# (diferencia entre Coinbase y el indice de Kalshi, colas de la volatilidad). Eso no es atraso: es un nivel. Se corrige con la
# mediana de (medio del libro - valor justo) de los ultimos 3 min de la ventana. Asi el valor justo corregido solo se separa
# del libro cuando el spot se mueve y el libro todavia no lo siguio (el atraso). Sin 30+ lecturas: valor justo = medio del libro.
$script:sesgo = $null; $script:sesgoT = [datetime]::MinValue
function Medir-Sesgo([string]$tk) {
    if (((Get-Date) - $script:sesgoT).TotalSeconds -lt 10) { return }
    $script:sesgoT = Get-Date
    $rr = @($hist | Where-Object { $_.Tk -eq $tk -and $_.Mid -gt 5 -and $_.Mid -lt 95 -and $_.Justo -ge 0 -and ((Get-Date) - $_.T).TotalSeconds -le 180 } | ForEach-Object { $_.Mid - $_.Justo } | Sort-Object)
    $script:sesgo = if ($rr.Count -ge 30) { $rr[[int]($rr.Count / 2)] } else { $null }
}

# SALIDAS EN SOMBRA (7/12, pedido de Zalo via Z cerebro: «vender en el momento exacto»). No compra nada: la primera vez en la
# ventana que un lado cuesta 40-48c en el ask (2+ min al cierre) se abre una entrada de mentira y se anota, con el bid real,
# cuando hubiera salido cada forma: fijo a 75c, stop en el bid de 30c o 25c, stop si el spot rompe la zona (la de las velas de
# 15 min/1 h mas cercana del lado a favor) y trailing (llego a 65c y bajo 10c). Si nunca salio, aguanta al cierre.
# Registro: registros/sombra_salidas.csv (_c = bid de salida, _s = segundos desde la entrada). Resumen en kalshi_zeta.ps1.
# SALIDA POR INTENTOS FALLIDOS (7/12, Zalo 7:45-8:00 pm: Up a 33c, vendio a 47c porque «intentaba subir pero no llegaba»; termino
# Down). Si estas en Up y las 2 ultimas velas de 1 min cerradas despues de entrar tienen mecha de arriba >= cuerpo y >= la de abajo
# y la segunda no hace nuevo maximo (tolerancia 0.01%) -> vender al bid. Down al reves (mechas abajo, sin nuevo minimo).
# Caso de hoy: 7:47 y 7:48 (techos 47,136 y 47,122) -> salia al cerrar 7:48, antes de la roja grande de 7:50.
# Se anota para SALIDAS EN SOMBRA (sombra_salidas_mecha.csv) y para las compras de Zeta (zeta_salida_mecha.csv); Zeta no la usa todavia.
function Mechas-Fallidas([string]$lado, [datetime]$desde) {
    $v = $script:velas1; if ($v.Count -lt 3) { return $false }
    $c1 = $v[-3]; $c2 = $v[-2]
    if ([long]$c1[0] + 60 -le ([DateTimeOffset]$desde.ToUniversalTime()).ToUnixTimeSeconds()) { return $false }   # las 2 cerraron despues de entrar
    foreach ($c in $c1, $c2) {
        $o = [double]$c[3]; $cl = [double]$c[4]; $cu = [Math]::Abs($cl - $o)
        $me = if ($lado -eq 'Up') { [double]$c[2] - [Math]::Max($o, $cl) } else { [Math]::Min($o, $cl) - [double]$c[1] }
        $otra = if ($lado -eq 'Up') { [Math]::Min($o, $cl) - [double]$c[1] } else { [double]$c[2] - [Math]::Max($o, $cl) }   # la mecha en contra tiene que ser la mas larga (si no, es indecision pareja)
        if ($me -le 0 -or $me -lt $cu -or $me -lt $otra) { return $false }
    }
    if ($lado -eq 'Up') { [double]$c2[2] -le [double]$c1[2] * 1.0001 } else { [double]$c2[1] -ge [double]$c1[1] * 0.9999 }
}
$script:ssMecha = @{}; $fSSM = Join-Path $reg 'sombra_salidas_mecha.csv'; $fZM = Join-Path $reg 'zeta_salida_mecha.csv'
# PAREJO AL FINAL (7/12, call de JAR 9:15: cerro DOWN por $7 con el spot de Coinbase $18 arriba; el cierre es un promedio).
# Si en el ultimo minuto el spot esta a $20 o menos del objetivo, vender al bid en vez de aguantar. Solo se anota (sombra).
$fZP = Join-Path $reg 'zeta_salida_parejo.csv'
$script:ss = New-Object System.Collections.Generic.List[object]; $script:ssHecho = @{}
$fSS = Join-Path $reg 'sombra_salidas.csv'
$ssKeys = 'f75', 's30', 's25', 'zona', 'trail'
function Salidas-Sombra([double]$segR, [bool]$todas) {
    $lb = $script:libro
    foreach ($e in $script:ss.ToArray()) {
        if ($todas -or $e.Tk -ne $lb.Tk) {
            $v = @($e.Clave, $e.Tk, $e.Lado, (F $e.P '0.0'), (F $e.Mr '0.0'), (F $e.Zona)); foreach ($k in $ssKeys) { $v += $(if ($e.C.ContainsKey($k)) { F $e.C[$k] '0.0' } else { '' }); $v += $(if ($e.C.ContainsKey($k)) { F $e.S[$k] '0' } else { '' }) }
            Anotar $fSS 'clave,ticker,lado,entrada_c,min_rest,zona,f75_c,f75_s,s30_c,s30_s,s25_c,s25_s,zona_c,zona_s,trail_c,trail_s' $v
            $script:ss.Remove($e) | Out-Null; continue
        }
        $bid = if ($e.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }; $sec = ((Get-Date) - $e.T).TotalSeconds
        if ($bid -gt $e.Max) { $e.Max = $bid }
        $rompe = $e.Zona -gt 0 -and $(if ($e.Lado -eq 'Up') { $script:spot -lt $e.Zona * (1 - 0.0005) } else { $script:spot -gt $e.Zona * (1 + 0.0005) })
        $ev = @{ f75 = ($bid -ge 75); s30 = ($bid -gt 0 -and $bid -le 30); s25 = ($bid -gt 0 -and $bid -le 25); zona = $rompe; trail = ($e.Max -ge 65 -and $bid -le $e.Max - 10) }
        foreach ($k in $ssKeys) { if ($ev[$k] -and -not $e.C.ContainsKey($k)) { $e.C[$k] = $bid; $e.S[$k] = $sec } }
        if ($bid -gt 0 -and -not $script:ssMecha.ContainsKey($e.Clave) -and (Mechas-Fallidas $e.Lado $e.T)) { $script:ssMecha[$e.Clave] = 1; Anotar $fSSM 'clave,mecha_c,mecha_s' @($e.Clave, (F $bid '0.0'), (F $sec '0')) }
    }
    if ($todas -or $segR -lt 120) { return }
    foreach ($lado in 'Up', 'Down') {
        $ask = if ($lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }; $k = "$($lb.Tk)|$lado"
        if ($ask -lt 40 -or $ask -gt 48 -or $script:ssHecho.ContainsKey($k)) { continue }
        $script:ssHecho[$k] = 1
        $zz = if ($lado -eq 'Up') { @($script:zonas | Where-Object { $_ -lt $script:spot -and ($script:spot - $_) / $_ -le 0.005 }) | Select-Object -Last 1 } else { @($script:zonas | Where-Object { $_ -gt $script:spot -and ($_ - $script:spot) / $_ -le 0.005 }) | Select-Object -First 1 }
        $script:ss.Add([pscustomobject]@{ Clave = "$(Ahora)|$k"; Tk = $lb.Tk; Lado = $lado; P = $ask; Mr = $segR / 60; Zona = $(if ($zz) { [double]$zz } else { 0 }); T = Get-Date; Max = 0.0; C = @{}; S = @{} })
    }
}

# SENALES DE VELAS EN SOMBRA (7/12, las que Zalo practico en vivo, via Z cerebro). No compran: cada senal abre una entrada de
# mentira al ask real del lado que marca (ask 20-80c, 3+ min al cierre) y se sigue con el bid real hasta el cierre.
# Se miran las velas de 1 min de Coinbase YA CERRADAS (la ultima = la que acaba de cerrar):
#   VOLUMEN CANSADO: 3 velas seguidas del mismo color con el volumen bajando -> se agota: entrada al OTRO lado (el giro).
#   RECHAZO MECHA:   una vela llega a una zona (15 min/1 h) o al techo/piso de las 15 anteriores, deja una mecha de 2x el cuerpo
#                    y 50%+ del rango hacia ese lado, y la siguiente cierra en contra -> entrada al otro lado.
#   INDECISION:      cuerpo de 30% o menos del rango, mechas de 25%+ para los dos lados (rango 3/4 de lo normal o mas); la siguiente
#                    cierra afuera de ese rango -> entrada hacia donde rompio.
# Salida: tambien se anota cuando aparece una senal CONTRARIA (para las entradas de velas y para las de SALIDAS EN SOMBRA).
# Regla de Zalo: «si no hay good entry, ese mercado no se juega» -> el resumen cuenta ventanas sin ninguna senal.
# Registros: registros/sombra_velas.csv (una fila por entrada) y sombra_salidas_vela.csv (salida por senal contraria).
$script:velaVista = 0; $script:sv = New-Object System.Collections.Generic.List[object]
$fSV = Join-Path $reg 'sombra_velas.csv'; $fSSV = Join-Path $reg 'sombra_salidas_vela.csv'; $fVV = Join-Path $reg 'sombra_velas_ventanas.csv'
$script:vvTk = $null; $script:vvN = 0
function Senales-Velas {
    $v = $script:velas1; if ($v.Count -lt 25) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:velaVista) { return @() }
    $script:velaVista = $tv
    $c = @(for ($i = $v.Count - 21; $i -le $v.Count - 2; $i++) { [pscustomobject]@{ L = [double]$v[$i][1]; H = [double]$v[$i][2]; O = [double]$v[$i][3]; C = [double]$v[$i][4]; V = [double]$v[$i][5] } })
    $out = @(); $a = $c[-2]; $b = $c[-1]
    $t3 = @($c[-3], $c[-2], $c[-1])
    $vb = $t3[0].V -gt $t3[1].V -and $t3[1].V -gt $t3[2].V
    if ($vb -and @($t3 | Where-Object { $_.C -gt $_.O }).Count -eq 3) { $out += [pscustomobject]@{ S = 'VOLUMEN CANSADO'; Lado = 'Down'; Det = '3 verdes con volumen bajando' } }
    if ($vb -and @($t3 | Where-Object { $_.C -lt $_.O }).Count -eq 3) { $out += [pscustomobject]@{ S = 'VOLUMEN CANSADO'; Lado = 'Up'; Det = '3 rojas con volumen bajando' } }
    $rA = $a.H - $a.L
    if ($rA -gt 0) {
        $cuerpo = [Math]::Abs($a.C - $a.O); $mS = $a.H - [Math]::Max($a.O, $a.C); $mI = [Math]::Min($a.O, $a.C) - $a.L
        $ant = @($c[0..($c.Count - 3)] | Select-Object -Last 15)
        $techo = $a.H -ge ($ant | Measure-Object H -Maximum).Maximum -or @($script:zonas | Where-Object { $a.H -ge $_ * (1 - 0.0003) -and [Math]::Max($a.O, $a.C) -lt $_ }).Count
        $piso = $a.L -le ($ant | Measure-Object L -Minimum).Minimum -or @($script:zonas | Where-Object { $a.L -le $_ * (1 + 0.0003) -and [Math]::Min($a.O, $a.C) -gt $_ }).Count
        if ($techo -and $mS -ge 2 * $cuerpo -and $mS -ge 0.5 * $rA -and $b.C -lt $b.O) { $out += [pscustomobject]@{ S = 'RECHAZO MECHA'; Lado = 'Down'; Det = "mecha arriba en $(F $a.H '0'), siguiente roja" } }
        if ($piso -and $mI -ge 2 * $cuerpo -and $mI -ge 0.5 * $rA -and $b.C -gt $b.O) { $out += [pscustomobject]@{ S = 'RECHAZO MECHA'; Lado = 'Up'; Det = "mecha abajo en $(F $a.L '0'), siguiente verde" } }
        $rr = @($c | ForEach-Object { $_.H - $_.L } | Sort-Object); $med = $rr[[int]($rr.Count / 2)]
        if ($rA -ge 0.75 * $med -and $cuerpo -le 0.3 * $rA -and $mS -ge 0.25 * $rA -and $mI -ge 0.25 * $rA) {
            if ($b.C -gt $a.H) { $out += [pscustomobject]@{ S = 'INDECISION'; Lado = 'Up'; Det = 'la siguiente cerro arriba del rango' } }
            elseif ($b.C -lt $a.L) { $out += [pscustomobject]@{ S = 'INDECISION'; Lado = 'Down'; Det = 'la siguiente cerro abajo del rango' } }
        }
    }
    $out
}
# AGOTAMIENTO DESPUES DE UN BANG (7/12, caso de Zalo 6:09 pm: BTC subio $440 en 4 min, mecha larga arriba, volumen bajando,
# objetivo de la ventana nueva cerca del techo y BTC devolvio). BANG = movida de 5 min de 6x o mas el rango normal de 1 min
# (mediana de las 60 anteriores; es el 2% mas grande de una semana). Despues (en 6 velas o menos) una vela en el extremo con
# mecha de 50%+ del rango y al menos el cuerpo, y la siguiente con menos volumen y sin nuevo extremo -> lado contrario al bang
# por 20 min (se cancela si el spot pasa el extremo). Entra una vez por ventana; «AGOTAMIENTO BANG» si el objetivo esta a 40% o
# menos de la movida desde el extremo, si no «(obj lejos)», para comparar. Historial de 7 dias, solo spot: 44 senales, a los
# 10 min devolvio en 52% (igual que ir contra cualquier movida de 5 min); falta ver si con el objetivo cerca paga en Kalshi.
$script:bang = $null; $script:bangVista = 0
function Bang-Revisar {
    $v = $script:velas1; if ($v.Count -lt 75) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:bangVista) { return @() }
    $script:bangVista = $tv
    $N = $v.Count - 1   # v[N] = vela en curso; b = v[N-1] (recien cerrada), a = v[N-2]
    $c = { param($i, $k) [double]$v[$i][$k] }   # 1 low, 2 high, 3 open, 4 close, 5 vol
    $ia = $N - 2; $ib = $N - 1
    foreach ($i in ($ia - 6)..$ia) {
        $w = [double[]]@(for ($j = $i - 60; $j -lt $i; $j++) { (& $c $j 2) - (& $c $j 1) }); [array]::Sort($w); $md = $w[30]; if ($md -le 0) { continue }
        $lo = [double]::MaxValue; $hi = 0.0; for ($j = $i - 4; $j -le $i; $j++) { $lo = [Math]::Min($lo, (& $c $j 1)); $hi = [Math]::Max($hi, (& $c $j 2)) }   # 0.0: con 0 entero [Math]::Max redondea a entero
        $up = if ((& $c $i 2) -ge $hi) { (& $c $i 2) - $lo } else { 0.0 }; $dn = if ((& $c $i 1) -le $lo) { $hi - (& $c $i 1) } else { 0.0 }
        $dd = if ($up -ge $dn) { 1 } else { -1 }; $mov = [Math]::Max($up, $dn); if ($mov / $md -lt 6) { continue }
        $ex = if ($dd -eq 1) { ($i..$ia | ForEach-Object { & $c $_ 2 } | Measure-Object -Maximum).Maximum } else { ($i..$ia | ForEach-Object { & $c $_ 1 } | Measure-Object -Minimum).Minimum }
        $aH = & $c $ia 2; $aL = & $c $ia 1; $aO = & $c $ia 3; $aC = & $c $ia 4; $rg = $aH - $aL; if ($rg -le 0) { return @() }
        $mecha = if ($dd -eq 1) { $aH - [Math]::Max($aO, $aC) } else { [Math]::Min($aO, $aC) - $aL }
        $enExt = if ($dd -eq 1) { $aH -ge $ex * (1 - 0.0005) } else { $aL -le $ex * (1 + 0.0005) }
        $sinNuevo = if ($dd -eq 1) { (& $c $ib 2) -le $aH } else { (& $c $ib 1) -ge $aL }
        if ($enExt -and $mecha -ge 0.5 * $rg -and $mecha -ge [Math]::Abs($aC - $aO) -and (& $c $ib 5) -lt (& $c $ia 5) -and $sinNuevo) {
            $script:bang = [pscustomobject]@{ Dir = $dd; Lado = $(if ($dd -eq 1) { 'Down' } else { 'Up' }); Ext = $(if ($dd -eq 1) { $aH } else { $aL }); Mov = $mov; K = $mov / $md; T = Get-Date; Tks = @{} }
            Write-Output "  [zeta] BANG agotado (sombra): $(if ($dd -eq 1) { 'subida' } else { 'bajada' }) de `$$(F $mov '0') ($(F ($mov / $md) '0.0')x), extremo $(F $script:bang.Ext '0') -> $($script:bang.Lado) por 20 min" | Out-Host
        }
        return @()
    }
    @()
}
# ROCKET + DIP CHICO = SIGUE (7/12, caso de Zalo 6:30 pm; lo contrario de AGOTAMIENTO). ROCKET = vela de 1 min de 3x+ el rango
# normal que cierra en el 25% de su punta (sin rechazo). DIP SANO = 1 a 3 velas contrarias que devuelven 50% o menos del rocket,
# con menos volumen que el rocket, alguna con mecha de 30%+ a favor del rocket, sin pasar la punta (tolerancia 0.02%).
#   'ROCKET + DIP'             : la vela siguiente vuelve a favor del rocket -> entrada del lado del rocket.
#   'ROCKET + DIP (en el dip)' : al cerrar la 1a vela del dip, si el valor justo cubre el ask (20-85c; antes 40-60c fijos) -> entrada.
# Si el rocket tiene mecha larga en la punta o el dip devuelve mas de la mitad, NO es esto (es agotamiento).
$script:rocketVista = 0; $script:rocketHecho = @{}
function Rocket-Revisar {
    $v = $script:velas1; if ($v.Count -lt 70) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:rocketVista) { return @() }
    $script:rocketVista = $tv
    $N = $v.Count - 1; $ib = $N - 1   # b = recien cerrada
    $c = { param($i, $k) [double]$v[$i][$k] }   # 1 low, 2 high, 3 open, 4 close, 5 vol
    $out = @()
    foreach ($r in ($ib - 4)..($ib - 1)) {
        $key = [long]$v[$r][0]
        $rH = & $c $r 2; $rL = & $c $r 1; $rO = & $c $r 3; $rC = & $c $r 4; $rV = & $c $r 5; $rg = $rH - $rL; if ($rg -le 0 -or $rC -eq $rO) { continue }
        $w = [double[]]@(for ($j = $r - 60; $j -lt $r; $j++) { (& $c $j 2) - (& $c $j 1) }); [array]::Sort($w); if ($rg -lt 3 * $w[30]) { continue }
        $dd = if ($rC -gt $rO) { 1 } else { -1 }
        if ($(if ($dd -eq 1) { ($rC - $rL) / $rg } else { ($rH - $rC) / $rg }) -lt 0.75) { continue }   # cierra en la punta
        $finDip = if ($r + 1 -eq $ib) { $ib } else { $ib - 1 }   # si b es la 1a del dip: variante en el dip; si no, b confirma
        $ok = $true; $mechaOk = $false; $ext = if ($dd -eq 1) { [double]::MaxValue } else { 0.0 }
        for ($j = $r + 1; $j -le $finDip; $j++) {
            $o = & $c $j 3; $cl = & $c $j 4; $hh = & $c $j 2; $ll = & $c $j 1; $rj = $hh - $ll
            if (($dd -eq 1 -and $cl -ge $o) -or ($dd -eq -1 -and $cl -le $o)) { $ok = $false; break }
            if ((& $c $j 5) -ge $rV) { $ok = $false; break }
            if (($dd -eq 1 -and $hh -gt $rH * 1.0002) -or ($dd -eq -1 -and $ll -lt $rL * 0.9998)) { $ok = $false; break }
            if ($rj -gt 0 -and $(if ($dd -eq 1) { ([Math]::Min($o, $cl) - $ll) / $rj } else { ($hh - [Math]::Max($o, $cl)) / $rj }) -ge 0.3) { $mechaOk = $true }
            $ext = if ($dd -eq 1) { [Math]::Min($ext, $ll) } else { [Math]::Max($ext, $hh) }
        }
        if (-not $ok -or ($finDip - $r) -gt 3) { continue }
        $dev = if ($dd -eq 1) { ($rH - $ext) / $rg } else { ($ext - $rL) / $rg }
        if ($dev -gt 0.5 -or -not $mechaOk) { continue }
        $lado = if ($dd -eq 1) { 'Up' } else { 'Down' }
        $det = "rocket {0} de `${1} ({2}x)  dip de {3} velas devolvio {4}%" -f $(if ($dd -eq 1) { 'verde' } else { 'roja' }), (F $rg '0'), (F ($rg / $w[30]) '0.0'), ($finDip - $r), (F ($dev * 100) '0')
        if ($finDip -eq $ib) {
            if (-not $script:rocketHecho.ContainsKey("$key|dip")) { $script:rocketHecho["$key|dip"] = 1; $out += [pscustomobject]@{ S = 'ROCKET + DIP (en el dip)'; Lado = $lado; Det = $det; Min = 20; Max = 85; ConJusto = $true } }
        } else {
            $bO = & $c $ib 3; $bC = & $c $ib 4
            if ((($dd -eq 1 -and $bC -gt $bO) -or ($dd -eq -1 -and $bC -lt $bO)) -and -not $script:rocketHecho.ContainsKey("$key|sigue")) { $script:rocketHecho["$key|sigue"] = 1; $out += [pscustomobject]@{ S = 'ROCKET + DIP'; Lado = $lado; Det = $det } }
        }
    }
    $out
}
# COMPRESION BAJO (o SOBRE) EL OBJETIVO + RUPTURA (7/12, caso de 7:00-7:15 pm, objetivo 46,817.93: techos mas bajos, el spot no
# En sombra se anota hasta 85c (las demas senales hasta 60c): en 7 dias el mercado cerro del lado de la senal 76% (COMPRESION, n=433)
# y 88% (RUPTURA, n=169), pero para entonces Kalshi ya lo cobra caro; la sombra mide si al precio real queda ventaja.
# cierra arriba del objetivo, piso tocado 2 veces, a las 7:05 rompe el piso y cae). Con las ultimas 4 velas cerradas de la ventana:
#   Down: las 3 ultimas cierran abajo del objetivo; el techo de las 2 ultimas no pasa el de las 2 anteriores; ninguna de las 3
#         ultimas sube mas de 0.03% sobre el objetivo; el rango de las 4 es de 3x el normal o menos; el piso (minimo) tocado 2+
#         veces (a 0.02% o 15% del rango normal) -> 'COMPRESION' Down. Si despues una vela cierra abajo del piso ->
#         'COMPRESION + RUPTURA' Down (la entrada fuerte). Una de cada por ventana. Up al reves (piso mas alto, techo tocado).
$script:comp = $null; $script:compVista = 0; $script:compHecho = @{}
function Compresion-Revisar {
    $v = $script:velas1; if ($v.Count -lt 66 -or $script:strike -le 0 -or -not $script:m) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:compVista) { return @() }
    $script:compVista = $tv
    $tk = $script:m.ticker; $ini = ([DateTimeOffset]$script:cierreU).ToUnixTimeSeconds() - 900; $K = $script:strike
    $out = @(); $b = $v[-2]
    # ruptura de una compresion ya vista en esta ventana
    $cp = $script:comp
    if ($cp -and $cp.Tk -eq $tk -and -not $script:compHecho.ContainsKey("$tk|rup")) {
        $bC = [double]$b[4]
        if (($cp.Lado -eq 'Down' -and $bC -lt $cp.Nivel) -or ($cp.Lado -eq 'Up' -and $bC -gt $cp.Nivel)) {
            $script:compHecho["$tk|rup"] = 1
            $out += [pscustomobject]@{ S = 'COMPRESION + RUPTURA'; Lado = $cp.Lado; Min = 20; Max = 85; Det = "cerro {0} rompiendo el {1} {2} (objetivo {3})" -f (F $bC '0'), $(if ($cp.Lado -eq 'Down') { 'piso' } else { 'techo' }), (F $cp.Nivel '0'), (F $K '0') }
        }
    }
    $w4 = @($v[($v.Count - 5)..($v.Count - 2)]); if ([long]$w4[0][0] -lt $ini) { return $out }   # 4 cerradas dentro de la ventana
    $H = [double[]]@($w4 | ForEach-Object { [double]$_[2] }); $L = [double[]]@($w4 | ForEach-Object { [double]$_[1] }); $C = [double[]]@($w4 | ForEach-Object { [double]$_[4] })
    $rr = [double[]]@(for ($j = $v.Count - 66; $j -lt $v.Count - 6; $j++) { [double]$v[$j][2] - [double]$v[$j][1] }); [array]::Sort($rr); $md = $rr[30]
    $maxH = ($H | Measure-Object -Maximum).Maximum; $minL = ($L | Measure-Object -Minimum).Minimum
    if ($md -le 0 -or ($maxH - $minL) -gt 3 * $md) { return $out }
    $tol = [Math]::Max($K * 0.0002, 0.15 * $md)
    foreach ($lado in 'Down', 'Up') {
        if ($script:compHecho.ContainsKey("$tk|$lado")) { continue }
        if ($lado -eq 'Down') {
            $ok = $C[1] -lt $K -and $C[2] -lt $K -and $C[3] -lt $K -and [Math]::Max($H[2], $H[3]) -le [Math]::Max($H[0], $H[1]) -and [Math]::Max([Math]::Max($H[1], $H[2]), $H[3]) -le $K * 1.0003
            $nivel = $minL; $toques = @($L | Where-Object { $_ -le $minL + $tol }).Count
        } else {
            $ok = $C[1] -gt $K -and $C[2] -gt $K -and $C[3] -gt $K -and [Math]::Min($L[2], $L[3]) -ge [Math]::Min($L[0], $L[1]) -and [Math]::Min([Math]::Min($L[1], $L[2]), $L[3]) -ge $K * 0.9997
            $nivel = $maxH; $toques = @($H | Where-Object { $_ -ge $maxH - $tol }).Count
        }
        if ($ok -and $toques -ge 2) {
            $script:compHecho["$tk|$lado"] = 1; $script:comp = [pscustomobject]@{ Tk = $tk; Lado = $lado; Nivel = $nivel }
            $out += [pscustomobject]@{ S = 'COMPRESION'; Lado = $lado; Min = 20; Max = 85; Det = "4 velas {0} del objetivo {1} con {2} {3} tocado {4} veces" -f $(if ($lado -eq 'Down') { 'abajo' } else { 'arriba' }), (F $K '0'), $(if ($lado -eq 'Down') { 'piso' } else { 'techo' }), (F $nivel '0'), $toques }
        }
    }
    $out
}
# SUBIDON EN EL PISO (7/12, practica de Zalo 10:30-10:45: Up cayo de 68 a ~29 con BTC $22 bajo el objetivo; entro Up a 32
# cuando salio una vela verde fuerte en el piso y vendio a 90). Es ROCKET + DIP al reves: primero el dip, despues el subidon.
# Vela recien cerrada: rango >= 2x el normal (mediana de 60), cierra en el 40% de arriba, su minimo es el piso de las ultimas 5
# y el cierre esta a $30 o menos del objetivo -> Up. Down al reves. Se anota si ese lado cuesta 10-35c. Zona = el piso de la vela:
# si el spot lo rompe (0.05%) se anota el bid (sombra_subidon_zona.csv) para comparar con 70/75/90 y aguantar.
$script:subVista = 0
# Visitas previas a un nivel (piso si $piso, techo si no) entre las velas $i0..$i1: tramos de velas seguidas que lo tocaron
# (a 0.02% o 25% del rango normal). 0 = es la primera visita.
function Visitas([double]$nivel, [bool]$piso, [int]$i0, [int]$i1, [double]$md) {
    $v = $script:velas1; $tol = [Math]::Max($nivel * 0.0002, 0.25 * $md); $n = 0; $antes = $false
    for ($j = [Math]::Max(0, $i0); $j -le $i1; $j++) {
        $toca = if ($piso) { [Math]::Abs([double]$v[$j][1] - $nivel) -le $tol } else { [Math]::Abs([double]$v[$j][2] - $nivel) -le $tol }
        if ($toca -and -not $antes) { $n++ }; $antes = $toca
    }
    $n
}
function Subidon-Revisar {
    $v = $script:velas1; if ($v.Count -lt 66 -or $script:strike -le 0 -or -not $script:m) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:subVista) { return @() }
    $script:subVista = $tv
    $b = $v[-2]; $L = [double]$b[1]; $H = [double]$b[2]; $O = [double]$b[3]; $C = [double]$b[4]; $rg = $H - $L
    if ($rg -le 0 -or $C -eq $O) { return @() }
    $rr = [double[]]@(for ($j = $v.Count - 62; $j -lt $v.Count - 2; $j++) { [double]$v[$j][2] - [double]$v[$j][1] }); [array]::Sort($rr); $md = $rr[30]
    if ($md -le 0 -or $rg -lt 2 * $md) { return @() }
    $K = $script:strike; $cAj = $C * (1 + $script:desf); if ([Math]::Abs($cAj - $K) -gt 30) { return @() }
    $prev = @($v[($v.Count - 6)..($v.Count - 3)])
    if ($C -gt $O) {
        if (($C - $L) / $rg -lt 0.6 -or $L -gt (($prev | ForEach-Object { [double]$_[1] } | Measure-Object -Minimum).Minimum)) { return @() }
        $lado = 'Up'; $zona = $L
    } else {
        if (($H - $C) / $rg -lt 0.6 -or $H -lt (($prev | ForEach-Object { [double]$_[2] } | Measure-Object -Maximum).Maximum)) { return @() }
        $lado = 'Down'; $zona = $H
    }
    # 8/12 (TikToks, filtro PRIMERA VISITA): la primera vez que el precio toca un piso pesa; a la 2.a o 3.a suele atravesarlo.
    $vis = Visitas $zona ($lado -eq 'Up') ($v.Count - 62) ($v.Count - 7) $md
    [pscustomobject]@{ S = 'SUBIDON EN EL PISO' + $(if ($vis -eq 0) { ' (1.a visita)' } else { ' (2.a+ visita)' }); Lado = $lado; Min = 10; Max = 35; Zona = $zona
        Det = "vela {0} de `${1} ({2}x) en el {3} {4}; cierre a `${5} del objetivo" -f $(if ($lado -eq 'Up') { 'verde' } else { 'roja' }), (F $rg '0'), (F ($rg / $md) '0.0'), $(if ($lado -eq 'Up') { 'piso' } else { 'techo' }), (F $zona '0'), (F ($cAj - $K) '0') }
}
$fSZ = Join-Path $reg 'sombra_subidon_zona.csv'

# 8/12 (ideas de 30 TikToks que mando Zalo; detalle en kalshi\notas\tiktoks-ideas-2026-12-08.md). En sombra, veredicto con 100.
# RANGO DE APERTURA + VOLUMEN: maximo y minimo de BTC en los minutos 0-3 de la ventana (3 velas de 1 min). La primera vela
# cerrada despues que cierra afuera del rango marca el lado (un ranking de 7 anios dice que opening range + momentum gana).
#   volumen de la vela de ruptura >= 0.8x el promedio de 20  -> 'APERTURA: rompe con volumen' (sigue, mismo lado)
#   volumen < 0.5x el promedio                               -> 'APERTURA: rompe sin volumen' (vuelve al rango: el otro lado)
#   en el medio                                              -> 'APERTURA: rompe'
# Una por ventana. Se anota con el lado a 10-85c (el momentum se paga caro; la sombra mide si queda ventaja).
$script:apVista = 0; $script:apHecho = @{}
function Apertura-Revisar {
    $v = $script:velas1; if ($v.Count -lt 30 -or -not $script:m) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:apVista) { return @() }
    $script:apVista = $tv
    $tk = $script:m.ticker; if ($script:apHecho.ContainsKey($tk)) { return @() }
    $ini = ([DateTimeOffset]$script:cierreU).ToUnixTimeSeconds() - 900
    if ($tv -lt $ini + 180) { return @() }
    $or = @($v | Where-Object { [long]$_[0] -ge $ini -and [long]$_[0] -lt $ini + 180 }); if ($or.Count -lt 3) { return @() }
    $hi = ($or | ForEach-Object { [double]$_[2] } | Measure-Object -Maximum).Maximum; $lo = ($or | ForEach-Object { [double]$_[1] } | Measure-Object -Minimum).Minimum
    $b = $v[-2]; $C = [double]$b[4]; $vb = [double]$b[5]
    $lado = if ($C -gt $hi) { 'Up' } elseif ($C -lt $lo) { 'Down' } else { $null }
    if (-not $lado) { return @() }
    $script:apHecho[$tk] = 1; $script:apPend = @{ Tk = $tk; Lado = $lado; T = $tv; C = $C }
    $vm = (@($v[($v.Count - 22)..($v.Count - 3)]) | ForEach-Object { [double]$_[5] } | Measure-Object -Average).Average
    $rat = if ($vm -gt 0) { $vb / $vm } else { 1 }
    $otro = if ($lado -eq 'Up') { 'Down' } else { 'Up' }
    $s, $l = if ($rat -ge 0.8) { 'APERTURA: rompe con volumen', $lado } elseif ($rat -lt 0.5) { 'APERTURA: rompe sin volumen', $otro } else { 'APERTURA: rompe', $lado }
    [pscustomobject]@{ S = $s; Lado = $l; Min = 10; Max = 85; Det = "cerro {0} {1} del rango de apertura {2}-{3}; volumen {4}x el promedio" -f (F $C '0'), $(if ($lado -eq 'Up') { 'arriba' } else { 'abajo' }), (F $lo '0'), (F $hi '0'), (F $rat '0.00') }
}
# BART SIMPSON: subida (o bajada) vertical de 1-2 velas (>= 4x el rango normal), despues 3 a 8 velas planas arriba (cada una
# <= 1.2x el normal, todas juntas <= 2x, sin devolver mas del 40% de la subida) y una vela que cierra abajo del piso plano ->
# el otro lado (suele volver al inicio de la subida). Pariente de AGOTAMIENTO BANG. Lado a 20-60c.
$script:bartVista = 0
# ---- 9/12: ideas de los TikToks de Zalo (via cerebro), todas EN SOMBRA ----
$tzZ = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
$aLAz = { param([long]$t) [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($t).UtcDateTime, $tzZ) }
$medZ = { param($v, [int]$ib) $rr = [double[]]@(for ($j = [Math]::Max(0, $ib - 60); $j -lt $ib; $j++) { [double]$v[$j][2] - [double]$v[$j][1] }); [array]::Sort($rr); if ($rr.Count) { $rr[[int]($rr.Count / 2)] } else { 0 } }
# SPRING DE WYCKOFF (el BART dado vuelta): rango de 20 velas (alto <= 8x el rango normal), 1-2 velas rompen el piso y la vela
# recien cerrada vuelve a cerrar adentro -> Up. Al reves arriba (upthrust) -> Down. Lado a 20-60c.
$script:sprVista = 0
function Spring-Revisar {
    $v = $script:velas1; if ($v.Count -lt 90) { return @() }
    $ib = $v.Count - 2; $tv = [long]$v[$ib][0]; if ($tv -le $script:sprVista) { return @() }; $script:sprVista = $tv
    $md = & $medZ $v ($ib - 25); if ($md -le 0) { return @() }
    $C = [double]$v[$ib][4]
    foreach ($k in 1, 2) {
        $r1 = $ib - $k - 1; $r0 = $r1 - 19
        $fl = (@($r0..$r1) | ForEach-Object { [double]$v[$_][1] } | Measure-Object -Minimum).Minimum; $ce = (@($r0..$r1) | ForEach-Object { [double]$v[$_][2] } | Measure-Object -Maximum).Maximum
        if ($ce - $fl -gt 8 * $md) { continue }
        $rl = (@(($ib - $k)..$ib) | ForEach-Object { [double]$v[$_][1] } | Measure-Object -Minimum).Minimum; $rh = (@(($ib - $k)..$ib) | ForEach-Object { [double]$v[$_][2] } | Measure-Object -Maximum).Maximum
        $pc = [double]$v[$ib - 1][4]
        if ($rl -lt $fl - 0.1 * $md -and $C -gt $fl -and $C -gt [double]$v[$ib][3]) { return [pscustomobject]@{ S = 'SPRING (Wyckoff)'; Lado = 'Up'; Det = "rompio el piso {0} del rango hasta {1} y volvio a cerrar adentro en {2} vela(s)" -f (F $fl '0'), (F $rl '0'), ($k + 1) } }
        if ($rh -gt $ce + 0.1 * $md -and $C -lt $ce -and $C -lt [double]$v[$ib][3]) { return [pscustomobject]@{ S = 'UPTHRUST (Wyckoff)'; Lado = 'Down'; Det = "rompio el techo {0} del rango hasta {1} y volvio a cerrar adentro en {2} vela(s)" -f (F $ce '0'), (F $rh '0'), ($k + 1) } }
    }
    @()
}
# NIVELES OBVIOS (la profecia autocumplida): numeros redondos de $500, maximo y minimo del dia anterior (UTC), apertura del dia
# (UTC) y la EMA 200 de 1 min. La vela recien cerrada toca el nivel viniendo del otro lado y cierra rebotando -> ese lado. Para
# comparar, lo mismo en un NIVEL CUALQUIERA (redondo + $237, que nadie mira). Uno por nivel cada 30 min. Lado a 20-60c.
$script:nvVista = 0; $script:nvHecho = @{}
function Nivel-Revisar {
    $v = $script:velas1; if ($v.Count -lt 210) { return @() }
    $ib = $v.Count - 2; $tv = [long]$v[$ib][0]; if ($tv -le $script:nvVista) { return @() }; $script:nvVista = $tv
    $md = & $medZ $v $ib; if ($md -le 0) { return @() }
    $L = [double]$v[$ib][1]; $H = [double]$v[$ib][2]; $C = [double]$v[$ib][4]; $pc = [double]$v[$ib - 1][4]
    $nv = @()
    $r0 = [Math]::Floor($C / 500) * 500; foreach ($r in ($r0 - 500), $r0, ($r0 + 500), ($r0 + 1000)) { $nv += , @('NIVEL OBVIO: redondo $500', $r); $nv += , @('NIVEL CUALQUIERA (control)', $r + 237) }
    $k = 2 / 201; $e = [double]$v[0][4]; for ($j = 1; $j -le $ib; $j++) { $e = [double]$v[$j][4] * $k + $e * (1 - $k) }; $nv += , @('NIVEL OBVIO: EMA 200', $e)
    $h60 = $script:velas60
    if ($h60 -and $h60.Count -gt 30) {
        $hoy = [DateTimeOffset]::FromUnixTimeSeconds($tv).UtcDateTime.Date; $ayer = $hoy.AddDays(-1)
        $dA = @($h60 | Where-Object { [DateTimeOffset]::FromUnixTimeSeconds([long]$_[0]).UtcDateTime.Date -eq $ayer })
        $dH = @($h60 | Where-Object { [DateTimeOffset]::FromUnixTimeSeconds([long]$_[0]).UtcDateTime.Date -eq $hoy })
        if ($dA.Count -ge 20) { $nv += , @('NIVEL OBVIO: dia anterior', ($dA | ForEach-Object { [double]$_[2] } | Measure-Object -Maximum).Maximum); $nv += , @('NIVEL OBVIO: dia anterior', ($dA | ForEach-Object { [double]$_[1] } | Measure-Object -Minimum).Minimum) }
        if ($dH.Count) { $nv += , @('NIVEL OBVIO: apertura del dia', [double]$dH[0][3]) }
    }
    $tol = 0.25 * $md
    foreach ($n in $nv) {
        $nivN = $n[1]; $key = "$($n[0])|$([Math]::Round($nivN))"
        if ($script:nvHecho.ContainsKey($key) -and $tv - $script:nvHecho[$key] -lt 1800) { continue }
        if ($pc -gt $nivN + $tol -and $L -le $nivN + $tol -and $C -gt $nivN + $tol) { $script:nvHecho[$key] = $tv; return [pscustomobject]@{ S = $n[0]; Lado = 'Up'; Det = "toco {0} desde arriba y cerro rebotando en {1}" -f (F $nivN '0'), (F $C '0') } }
        if ($pc -lt $nivN - $tol -and $H -ge $nivN - $tol -and $C -lt $nivN - $tol) { $script:nvHecho[$key] = $tv; return [pscustomobject]@{ S = $n[0]; Lado = 'Down'; Det = "toco {0} desde abajo y cerro rebotando en {1}" -f (F $nivN '0'), (F $C '0') } }
    }
    @()
}
# ORB 30 NY (el mejor del ranking del Nasdaq): rango de 6:30 a 7:00 am LA (los primeros 30 min de Nueva York). La primera vela
# de 1 min que cierra afuera entre 7:00 y 9:00 am LA -> ese lado. Una por dia, de lunes a viernes. Lado a 10-85c.
$script:orbDia = ''; $script:orbVista = 0
function Orb-Revisar {
    $v = $script:velas1; if ($v.Count -lt 60) { return @() }
    $ib = $v.Count - 2; if ([long]$v[$ib][0] -le $script:orbVista) { return @() }; $script:orbVista = [long]$v[$ib][0]; $tl = & $aLAz ([long]$v[$ib][0])
    if ($tl.DayOfWeek -in 'Saturday', 'Sunday' -or $script:orbDia -eq $tl.ToString('yyyy-MM-dd')) { return @() }
    $m = $tl.Hour * 60 + $tl.Minute; if ($m -lt 420 -or $m -ge 540) { return @() }
    $or = @($v | Where-Object { $x = & $aLAz ([long]$_[0]); $x.Date -eq $tl.Date -and ($x.Hour * 60 + $x.Minute) -ge 390 -and ($x.Hour * 60 + $x.Minute) -lt 420 }); if ($or.Count -lt 25) { return @() }
    $hi = ($or | ForEach-Object { [double]$_[2] } | Measure-Object -Maximum).Maximum; $lo = ($or | ForEach-Object { [double]$_[1] } | Measure-Object -Minimum).Minimum; $C = [double]$v[$ib][4]
    $lado = if ($C -gt $hi) { 'Up' } elseif ($C -lt $lo) { 'Down' } else { $null }; if (-not $lado) { return @() }
    $script:orbDia = $tl.ToString('yyyy-MM-dd')
    [pscustomobject]@{ S = 'ORB 30 NY'; Lado = $lado; Min = 10; Max = 85; Det = "cerro {0} afuera del rango 6:30-7:00 LA {1}-{2}" -f (F $C '0'), (F $lo '0'), (F $hi '0') }
}
# RUPTURA CONFIRMADA (TikTok: no entrar cuando rompe, esperar el cierre y una vela de continuacion): cuando APERTURA rompe, se
# espera la vela siguiente; si cierra mas alla en la misma direccion -> 'APERTURA: confirmada'. Se compara con entrar al romper.
$script:apPend = $null
function Confirmada-Revisar {
    $p = $script:apPend; $v = $script:velas1; if (-not $p -or $v.Count -lt 3 -or -not $script:m) { return @() }
    $ib = $v.Count - 2; $tv = [long]$v[$ib][0]; if ($tv -le $p.T) { return @() }
    $script:apPend = $null
    if ($p.Tk -ne $script:m.ticker -or $tv -ne $p.T + 60) { return @() }
    $C = [double]$v[$ib][4]
    if (($p.Lado -eq 'Up' -and $C -gt $p.C) -or ($p.Lado -eq 'Down' -and $C -lt $p.C)) { return [pscustomobject]@{ S = 'APERTURA: confirmada'; Lado = $p.Lado; Min = 10; Max = 85; Det = "la vela siguiente a la ruptura cerro en {0}, mas alla de {1}" -f (F $C '0'), (F $p.C '0') } }
    @()
}

# 9/12 (ideas de otros bots, via cerebro): REVERSION DE PICO. Vela de 1 min que se mueve 0.12%+ y en los 5 minutos siguientes
# ninguna vela cierra mas alla de ella (el pico no se confirma) -> lado contrario. Una vez por pico. En sombra.
$script:revVista = 0
function Reversion-Revisar {
    $v = $script:velas1; if ($v.Count -lt 10) { return @() }
    $ib = $v.Count - 2; $ip = $ib - 5; $tp = [long]$v[$ip][0]; if ($tp -le $script:revVista) { return @() }
    $o = [double]$v[$ip][3]; $cp = [double]$v[$ip][4]; if ($o -le 0) { return @() }
    $mv = ($cp - $o) / $o * 100; if ([Math]::Abs($mv) -lt 0.12) { return @() }
    $script:revVista = $tp
    $cs = @(($ip + 1)..$ib | ForEach-Object { [double]$v[$_][4] })
    if ($mv -gt 0 -and ($cs | Measure-Object -Maximum).Maximum -le $cp) { return [pscustomobject]@{ S = 'REVERSION DE PICO'; Lado = 'Down'; Det = "pico de +{0}% en 1 min sin confirmar en 5 min" -f (F $mv '0.00') } }
    if ($mv -lt 0 -and ($cs | Measure-Object -Minimum).Minimum -ge $cp) { return [pscustomobject]@{ S = 'REVERSION DE PICO'; Lado = 'Up'; Det = "pico de {0}% en 1 min sin confirmar en 5 min" -f (F $mv '0.00') } }
    @()
}
function Bart-Revisar {
    $v = $script:velas1; if ($v.Count -lt 75) { return @() }
    $tv = [long]$v[-2][0]; if ($tv -le $script:bartVista) { return @() }
    $script:bartVista = $tv
    $ib = $v.Count - 2; $c = { param($i, $k) [double]$v[$i][$k] }   # 1 low, 2 high, 3 open, 4 close
    $rr = [double[]]@(for ($j = $ib - 70; $j -lt $ib - 10; $j++) { (& $c $j 2) - (& $c $j 1) }); [array]::Sort($rr); $md = $rr[30]; if ($md -le 0) { return @() }
    foreach ($k in 3..8) {
        $f0 = $ib - $k; $f1 = $ib - 1
        $fh = (@($f0..$f1) | ForEach-Object { & $c $_ 2 } | Measure-Object -Maximum).Maximum; $fl = (@($f0..$f1) | ForEach-Object { & $c $_ 1 } | Measure-Object -Minimum).Minimum
        if ($fh - $fl -gt 2 * $md -or @($f0..$f1 | Where-Object { (& $c $_ 2) - (& $c $_ 1) -gt 1.2 * $md }).Count) { continue }
        foreach ($ns in 1, 2) {
            $s0 = $f0 - $ns; $mov = (& $c ($f0 - 1) 4) - (& $c $s0 3)
            if ([Math]::Abs($mov) -lt 4 * $md) { continue }
            $bC = & $c $ib 4
            if ($mov -gt 0 -and $fl -ge (& $c $s0 3) + 0.6 * $mov -and $bC -lt $fl) { return [pscustomobject]@{ S = 'BART SIMPSON'; Lado = 'Down'; Det = "subida de `${0} en {1} vela(s), {2} planas arriba y rompe el piso {3}" -f (F $mov '0'), $ns, $k, (F $fl '0') } }
            if ($mov -lt 0 -and $fh -le (& $c $s0 3) + 0.6 * $mov -and $bC -gt $fh) { return [pscustomobject]@{ S = 'BART SIMPSON'; Lado = 'Up'; Det = "bajada de `${0} en {1} vela(s), {2} planas abajo y rompe el techo {3}" -f (F (-$mov) '0'), $ns, $k, (F $fh '0') } }
        }
    }
    @()
}
# 9/12 noche (practica de Zalo): SOPORTE Y RESISTENCIA en sombra; ver tools\zeta_niveles.ps1
. (Join-Path $PSScriptRoot 'zeta_niveles.ps1')
. (Join-Path $PSScriptRoot 'zeta_fvg.ps1')   # 18/12: FVG (hueco), en sombra
. (Join-Path $PSScriptRoot 'zeta_auto.ps1')   # 16/12: INTERRUPTOR
$script:nivHecho = @{}; $fSN = Join-Path $reg 'sombra_nivel_salida.csv'
# FILTRO DE TIEMPO (10/12, practica de Zalo): dolares por minuto que faltan al objetivo contra el ritmo (|cambio| medio por minuto, 15 min). Solo se anota.
$fST = Join-Path $reg 'sombra_tiempo.csv'
function Tiempo-Anotar([string]$clave, [string]$lado, [double]$segR) {
    $v = $script:velas1; if ($v.Count -lt 20 -or $script:strike -le 0 -or $segR -lt 30) { return }
    $suma = 0.0; for ($j = $v.Count - 16; $j -le $v.Count - 2; $j++) { $suma += [Math]::Abs([double]$v[$j][4] - [double]$v[$j - 1][4]) }
    $pide = $(if ($lado -eq 'Up') { 1 } else { -1 }) * ($script:strike - $script:spot * (1 + $script:desf)) / ($segR / 60)
    Anotar $fST 'clave,pide_min,ritmo_min' @($clave, (F $pide '0.00'), (F ($suma / 15) '0.00'))
}
function Velas-Sombra([double]$segR, [double]$justoUp, [bool]$todas) {
    $lb = $script:libro
    # ventanas con y sin senal («si no hay good entry, no se juega»)
    if ($script:vvTk -and ($todas -or $script:vvTk -ne $lb.Tk)) { Anotar $fVV 'ticker,senales' @($script:vvTk, $script:vvN); $script:vvTk = $null }
    if (-not $todas -and -not $script:vvTk) { $script:vvTk = $lb.Tk; $script:vvN = 0 }
    foreach ($e in $script:sv.ToArray()) {
        if ($todas -or $e.Tk -ne $lb.Tk) {
            Anotar $fSV 'clave,ticker,senal,lado,detalle,ask_c,min_rest,justo_c,max_bid_c,f75_c,f75_s,contra_c,contra_s' @($e.Clave, $e.Tk, $e.S, $e.Lado, ($e.Det -replace ',', ';'), (F $e.P '0.0'), (F $e.Mr '0.0'), (F $e.J '0.0'), (F $e.Max '0.0'), $(if ($e.F75) { F $e.F75 '0.0' } else { '' }), $(if ($e.F75) { F $e.F75s '0' } else { '' }), $(if ($null -ne $e.Ct) { F $e.Ct '0.0' } else { '' }), $(if ($null -ne $e.Ct) { F $e.Cts '0' } else { '' }))
            if ($null -ne $e.Zr) { Anotar $fSZ 'clave,zona_c,zona_s' @($e.Clave, (F $e.Zr '0.0'), (F $e.Zrs '0')) }
            if ($e.Meta -gt 0) { Anotar $fSN 'clave,meta,nivel_c,nivel_s' @($e.Clave, (F $e.Meta), $(if ($null -ne $e.Nv) { F $e.Nv '0.0' } else { '' }), $(if ($null -ne $e.Nv) { F $e.Nvs '0' } else { '' })) }
            $script:sv.Remove($e) | Out-Null; continue
        }
        $bid = if ($e.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }
        if ($bid -gt $e.Max) { $e.Max = $bid }
        if ($e.Meta -gt 0 -and $null -eq $e.Nv -and $bid -gt 0 -and $(if ($e.Lado -eq 'Up') { $script:spot -ge $e.Meta } else { $script:spot -le $e.Meta })) { $e.Nv = $bid; $e.Nvs = ((Get-Date) - $e.T).TotalSeconds }   # SALIDA EN EL NIVEL
        if ($bid -ge 75 -and -not $e.F75) { $e.F75 = $bid; $e.F75s = ((Get-Date) - $e.T).TotalSeconds }
        if ($e.Zona -and $null -eq $e.Zr -and $bid -gt 0 -and $(if ($e.Lado -eq 'Up') { $script:spot -lt $e.Zona * (1 - 0.0005) } else { $script:spot -gt $e.Zona * (1 + 0.0005) })) { $e.Zr = $bid; $e.Zrs = ((Get-Date) - $e.T).TotalSeconds }
    }
    # la salida por senal contraria de las entradas de SALIDAS EN SOMBRA se escribe aparte cuando esas se cierran
    foreach ($k in @($script:ssVela.Keys)) { if ($todas -or -not ($script:ss | Where-Object { $_.Clave -eq $k })) { $x = $script:ssVela[$k]; Anotar $fSSV 'clave,contra_c,contra_s' @($k, (F $x[0] '0.0'), (F $x[1] '0')); $script:ssVela.Remove($k) } }
    if ($todas) { return }
    $sen = @(Senales-Velas) + @(Bang-Revisar) + @(Rocket-Revisar) + @(Compresion-Revisar) + @(Subidon-Revisar) + @(Apertura-Revisar) + @(Bart-Revisar) + @(Reversion-Revisar) + @(Spring-Revisar) + @(Nivel-Revisar) + @(Orb-Revisar) + @(Confirmada-Revisar) + @(Soporte-Revisar) + @(Fvg-Revisar)
    $script:senTick = $sen   # ESTILO ZALO usa las senales de esta vuelta
    $script:senVivo = @($sen)   # 8/12: Zeta en vivo compra RECHAZO MECHA e INDECISION
    # AGOTAMIENTO BANG activo: entra una vez por ventana mientras dure (20 min), aunque el bang haya sido en la ventana anterior
    $bg = $script:bang
    if ($bg -and (((Get-Date) - $bg.T).TotalMinutes -gt 20 -or $(if ($bg.Dir -eq 1) { $script:spot -gt $bg.Ext * 1.0005 } else { $script:spot -lt $bg.Ext * 0.9995 }))) { $script:bang = $null; $bg = $null }
    if ($bg -and -not $bg.Tks.ContainsKey($lb.Tk) -and $script:strike -gt 0) {
        $ask = if ($bg.Lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
        if ($segR -ge 180 -and $ask -ge 20 -and $ask -le 60) {
            $bg.Tks[$lb.Tk] = 1; $cerca = [Math]::Abs($script:strike - $bg.Ext) -le 0.4 * $bg.Mov
            $sen += [pscustomobject]@{ S = $(if ($cerca) { 'AGOTAMIENTO BANG' } else { 'AGOTAMIENTO BANG (obj lejos)' }); Lado = $bg.Lado; Det = "bang de {0} a {1} (`${2}, {3}x), objetivo {4}" -f $(if ($bg.Dir -eq 1) { 'subida' } else { 'bajada' }), (F $bg.Ext '0'), (F $bg.Mov '0'), (F $bg.K '0.0'), (F $script:strike '0') }
        }
    }
    foreach ($s in $sen) {
        if ($s.S -eq '_bang') { continue }
        $script:vvN++
        Write-Output "  [zeta] senal de vela (sombra): $($s.S) -> $($s.Lado) ($($s.Det))"
        # senal contraria: salida para lo que estaba del otro lado
        if ($s.SinContra -and $script:nivHecho.ContainsKey("$($lb.Tk)|$($s.S)|$($s.Lado)")) { continue }   # 9/12: SOPORTE Y RESISTENCIA: una por ventana, senal y lado
        if (-not $s.SinContra) {   # ... y no cierran a las demas (no cambia lo que ya se venia midiendo)
        foreach ($e in $script:sv) { if ($e.Tk -eq $lb.Tk -and $e.Lado -ne $s.Lado -and $null -eq $e.Ct) { $e.Ct = $(if ($e.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }); $e.Cts = ((Get-Date) - $e.T).TotalSeconds } }
        foreach ($e in $script:ss) { if ($e.Tk -eq $lb.Tk -and $e.Lado -ne $s.Lado -and -not $script:ssVela.ContainsKey($e.Clave)) { $script:ssVela[$e.Clave] = @($(if ($e.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }), ((Get-Date) - $e.T).TotalSeconds) } }
        }
        $ask = if ($s.Lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
        $aMin = if ($s.Min) { $s.Min } else { 20 }; $aMax = if ($s.Max) { $s.Max } else { 60 }   # 7/12 7:04 pm: velas estilo JAK no compran arriba de 60c (antes 80)
        # 7/12 7:40 pm (caso de JAR 7:21): el dip del rocket se mide contra el valor justo, no con 40-60c fijos
        if ($s.ConJusto -and $justoUp -ge 0 -and $(if ($s.Lado -eq 'Up') { $justoUp } else { 100 - $justoUp }) -lt $ask) { continue }
        if ($segR -lt 180 -or $ask -lt $aMin -or $ask -gt $aMax) { continue }
        if ($s.SinContra) { $script:nivHecho["$($lb.Tk)|$($s.S)|$($s.Lado)"] = 1 }
        $script:sv.Add([pscustomobject]@{ Clave = "$(Ahora)|$($lb.Tk)|$($s.S)|$($s.Lado)"; Tk = $lb.Tk; S = $s.S; Lado = $s.Lado; Det = $s.Det; P = $ask; Mr = $segR / 60
            J = $(if ($justoUp -ge 0) { if ($s.Lado -eq 'Up') { $justoUp } else { 100 - $justoUp } } else { -1 }); T = Get-Date; Max = 0.0; F75 = 0.0; F75s = 0.0; Ct = $null; Cts = 0.0; Zona = $s.Zona; Zr = $null; Zrs = 0.0; Meta = (Nivel-Siguiente $s.Lado $script:spot); Nv = $null; Nvs = 0.0 })
            Tiempo-Anotar $script:sv[$script:sv.Count - 1].Clave $s.Lado $segR
    }
}
$script:ssVela = @{}

# FAVORITO EN SOMBRA (7/12, caso de JAR 7:21 pm: «Up if it dips», spot $97 arriba del objetivo, entro a 69c y vendio a ~89c en
# 2 min aunque Kalshi decia 90.8%). Leccion: lejos del objetivo el lado ganador casi no se abarata, asi que el «dip» se mide
# en relacion al precio y al valor justo, no con 40-60c fijos. Solo del lado favorito (valor justo 60c+), ask 55-92c, 3+ min:
#   DIP FAVORITO      : el ask bajo de su maximo de los ultimos 2 min por lo menos max(4c, 30% de lo que le faltaba a 100c)
#                       y el valor justo sigue cubriendo el ask (el dip no lo justifica el spot).
#   ADELANTO FAVORITO : el libro quedo 5c+ abajo del valor justo (lo de JAR en la practica: libro atrasado).
# Salidas medidas: aguantar al cierre, vender a entrada + 10c, vender a 90c, y vender apenas el bid (menos comision) paga lo
# mismo que aguantar (la regla de oro de Zeta; JAR cobro ~89c con 90.8% de chance). Registro: registros/sombra_favorito.csv.
$script:fv = New-Object System.Collections.Generic.List[object]; $script:fvHecho = @{}; $script:fvHist = New-Object System.Collections.Generic.List[object]
$fFV = Join-Path $reg 'sombra_favorito.csv'
function Favorito-Sombra([double]$segR, [double]$justoUp, [bool]$todas) {
    $lb = $script:libro
    foreach ($e in $script:fv.ToArray()) {
        if ($todas -or $e.Tk -ne $lb.Tk) {
            $o = { param($c, $s) if ($c) { @((F $c '0.0'), (F $s '0')) } else { @('', '') } }
            Anotar $fFV 'clave,ticker,senal,lado,ask_c,min_rest,justo_c,max_bid_c,g10_c,g10_s,b90_c,b90_s,bj_c,bj_s' (@($e.Clave, $e.Tk, $e.S, $e.Lado, (F $e.P '0.0'), (F $e.Mr '0.0'), (F $e.J '0.0'), (F $e.Max '0.0')) + (& $o $e.G10 $e.G10s) + (& $o $e.B90 $e.B90s) + (& $o $e.BJ $e.BJs))
            $script:fv.Remove($e) | Out-Null; continue
        }
        $bid = if ($e.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }; $sec = ((Get-Date) - $e.T).TotalSeconds
        if ($bid -gt $e.Max) { $e.Max = $bid }
        if (-not $e.G10 -and $bid -ge $e.P + 10) { $e.G10 = $bid; $e.G10s = $sec }
        if (-not $e.B90 -and $bid -ge 90) { $e.B90 = $bid; $e.B90s = $sec }
        if (-not $e.BJ -and $bid -gt 0 -and $justoUp -ge 0) {
            $q = $bid / 100; $neto = $bid - [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9)
            $j = if ($e.Lado -eq 'Up') { $justoUp } else { 100 - $justoUp }
            if ($neto -ge $j -and $bid -gt $e.P) { $e.BJ = $bid; $e.BJs = $sec }
        }
    }
    if ($todas -or $justoUp -lt 0) { return }
    $script:fvHist.Add([pscustomobject]@{ T = Get-Date; Tk = $lb.Tk; Up = $lb.UpAsk; Dn = $lb.DnAsk })
    while ($script:fvHist.Count -and ((Get-Date) - $script:fvHist[0].T).TotalSeconds -gt 120) { $script:fvHist.RemoveAt(0) }
    if ($segR -lt 180) { return }
    foreach ($lado in 'Up', 'Down') {
        $ask = if ($lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }; $j = if ($lado -eq 'Up') { $justoUp } else { 100 - $justoUp }
        if ($j -lt 60 -or $ask -lt 55 -or $ask -gt 92) { continue }
        $mx = ($script:fvHist | Where-Object { $_.Tk -eq $lb.Tk } | ForEach-Object { if ($lado -eq 'Up') { $_.Up } else { $_.Dn } } | Measure-Object -Maximum).Maximum
        $nuevos = @()
        # 7/12 (caso JAR 8:30-8:45): se puede volver a entrar en la misma ventana despues de "vender" (la anterior del mismo
        # tipo y lado llego a entrada+10 o a lo justo), hasta 4 por lado. Las re-entradas van como "#2", "#3", "#4" (tamano light, 1/8).
        $puede = { param($k) $h = $script:fvHecho[$k]; (-not $h) -or ($h.N -lt 4 -and ($h.Ult.G10 -or $h.Ult.BJ)) }
        $kD = "$($lb.Tk)|$lado|dip"; $kA = "$($lb.Tk)|$lado|adel"
        if ((& $puede $kD) -and $mx - $ask -ge [Math]::Max(4, 0.3 * (100 - $mx)) -and $j -ge $ask) { $nuevos += , @('DIP FAVORITO', $kD) }
        if ((& $puede $kA) -and $j - $ask -ge 5) { $nuevos += , @('ADELANTO FAVORITO', $kA) }
        foreach ($nv in $nuevos) {
            $k = $nv[1]; $n = if ($script:fvHecho[$k]) { $script:fvHecho[$k].N + 1 } else { 1 }
            $s = if ($n -gt 1) { "$($nv[0]) #$n" } else { $nv[0] }
            Write-Output "  [zeta] favorito (sombra): $s $lado a $(F $ask '0')c (valor justo $(F $j '0')c, maximo 2 min $(F $mx '0')c)"
            $e = [pscustomobject]@{ Clave = "$(Ahora)|$($lb.Tk)|$s|$lado"; Tk = $lb.Tk; S = $s; Lado = $lado; P = $ask; Mr = $segR / 60; J = $j; T = Get-Date; Max = 0.0; G10 = 0.0; G10s = 0.0; B90 = 0.0; B90s = 0.0; BJ = 0.0; BJs = 0.0 }
            $script:fv.Add($e); $script:fvHecho[$k] = @{ N = $n; Ult = $e }
        }
    }
}

# ESTILO ZALO (7/12, practica de Zalo 10:30-11:30 pm: 6 ganadas de +16 a +58c y ~3 cortadas chicas). Estrategia completa,
# solo en sombra (Zeta en vivo no cambia hasta el veredicto con 100). Una compra de mentira a la vez, tamano light (1/8 de la banca):
#   Entrada : SUBIDON EN EL PISO (lado a 10-60c) o un SALTO a favor = vela de 1 min recien cerrada con rango >= 2x el normal y
#             cierre en el 40% de su punta, con ese lado a 20-60c (incluye el 50/50 a ~50c con el chart a favor). 2+ min restantes.
#   Cash    : en el primer salto, bid >= max(75c, entrada + 15c).
#   Corte   : bid 13c o mas abajo de la entrada, o vela fuerte en contra (mismo criterio que el salto, al reves).
#   Flip    : despues de cortar puede entrar al otro lado en la misma ventana si aparece la senal (si la vela en contra sirve
#             de salto, entra en el acto). Hasta 4 entradas por ventana. Sin salida -> aguanta al cierre.
# Registro: registros/estilo_zalo.csv (una fila por compra, con la salida y el motivo; el reporte cobra comisiones).
$EZ_VIVO = $false   # 9/12: ESTILO ZALO solo en sombra (ver ENTRADA)
$VELAS_VIVO = $false   # 11/12 (decision de Zalo): RECHAZO MECHA e INDECISION dejan de comprar; siguen medidas en sombra (sombra_velas.csv). Para volver: $true.
# 9/12 (cerebro: CPI 10/12 y demas): FILTRO DE NOTICIAS en vivo. Lee contexto_btc.txt (raiz del repo, lo mantiene Kaiser; hora de LA)
# cada 10 min; de 30 min antes a 30 min despues de cada evento Zeta no entra en vivo (la sombra sigue midiendo).
$script:notT = [datetime]::MinValue; $script:notEv = @(); $fCtxZ = Join-Path (Split-Path $reg -Parent) 'contexto_btc.txt'
function En-Noticia {
    if (((Get-Date) - $script:notT).TotalMinutes -ge 10) {
        $script:notT = Get-Date; $ev = @()
        try { foreach ($l in (Get-Content $fCtxZ -Encoding UTF8)) { if ($l -match '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s*\|') { $ev += [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm', $inv) } } } catch { }
        $script:notEv = $ev
    }
    $ah = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))
    foreach ($t in $script:notEv) { if ([Math]::Abs(($ah - $t).TotalMinutes) -le 30) { return $true } }
    $false
}
$script:ez = $null; $script:ezUlt = $null; $script:senTick = @(); $script:senVivo = @(); $script:fzTick = 0; $script:ezNueva = $null; $script:ezN = @{}; $script:ezVista = 0; $fEZ = Join-Path $reg 'estilo_zalo.csv'
$script:ezVar = New-Object System.Collections.Generic.List[object]; $fEZV = Join-Path $reg 'estilo_zalo_variantes.csv'
function EZ-Anotar($p, $sal, [string]$mot) {
    Anotar $fEZ 'clave,ticker,lado,tipo,n_ventana,ask_c,min_rest,salida_c,motivo,seg' @($p.Clave, $p.Tk, $p.Lado, $p.Tipo, $p.N, (F $p.P '0.0'), (F $p.Mr '0.0'), $(if ($null -ne $sal) { F $sal '0.0' } else { '' }), $mot, (F (((Get-Date) - $p.T).TotalSeconds) '0'))
}
function Estilo-Zalo([double]$segR, [bool]$todas) {
    $lb = $script:libro; $p = $script:ez
    if ($p -and ($todas -or $p.Tk -ne $lb.Tk)) { EZ-Anotar $p $null 'aguanta al cierre'; $script:ez = $null; $p = $null }
    if ($todas) {   # fin de la corrida: las variantes abiertas quedan como «aguanta»
        foreach ($w in $script:ezVar) { Anotar $fEZV 'clave,corte20_c,zona_c,vela_c' (@($w.Clave) + @(foreach ($k in 'c20', 'zona', 'vela') { if ($null -ne $w.V[$k]) { F $w.V[$k] '0.0' } else { '' } })) }
        $script:ezVar.Clear(); return
    }
    # vela fuerte recien cerrada (una vez por vela): +1 verde, -1 roja, 0 nada
    $fz = 0; $v = $script:velas1
    if ($v.Count -ge 64 -and [long]$v[-2][0] -gt $script:ezVista) {
        $script:ezVista = [long]$v[-2][0]
        $b = $v[-2]; $L = [double]$b[1]; $H = [double]$b[2]; $O = [double]$b[3]; $C = [double]$b[4]; $rg = $H - $L
        $rr = [double[]]@(for ($j = $v.Count - 62; $j -lt $v.Count - 2; $j++) { [double]$v[$j][2] - [double]$v[$j][1] }); [array]::Sort($rr)
        if ($rg -gt 0 -and $rr[30] -gt 0 -and $rg -ge 2 * $rr[30]) { if ($C -gt $O -and ($C - $L) / $rg -ge 0.6) { $fz = 1 } elseif ($C -lt $O -and ($H - $C) / $rg -ge 0.6) { $fz = -1 } }
    }
    $script:fzTick = $fz   # 8/12: Zeta en vivo corta ESTILO ZALO con la vela fuerte en contra
    $sub = @($script:senTick | Where-Object { $_.S -like 'SUBIDON EN EL PISO*' }); $script:senTick = @()
    # 9/12 (cerebro: el corte a 13c hundia a ESTILO ZALO, 6 de 6 negativos): VARIANTES DEL CORTE en sombra, sobre las mismas
    # compras. Todas cobran igual (bid >= max(75, entrada+15)) y cambian solo el corte: 'corte 20' (bid 20c abajo), 'zona rota'
    # (sin corte por precio; vende si el spot rompe 0.05% el piso de la vela de entrada, o el techo si es Down) y 'solo vela'
    # (corta solo con vela fuerte en contra). Sin salida = aguanta. Registro: registros/estilo_zalo_variantes.csv.
    foreach ($w in $script:ezVar.ToArray()) {
        if ($w.Tk -ne $lb.Tk) {
            $o = { param($k) if ($null -ne $w.V[$k]) { F $w.V[$k] '0.0' } else { '' } }
            Anotar $fEZV 'clave,corte20_c,zona_c,vela_c' @($w.Clave, (& $o 'c20'), (& $o 'zona'), (& $o 'vela'))
            $script:ezVar.Remove($w) | Out-Null; continue
        }
        $bw = if ($w.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }; if ($bw -le 0) { continue }
        $cash = $bw -ge [Math]::Max(75, $w.P + 15)
        $rota = $w.Zona -gt 0 -and $(if ($w.Lado -eq 'Up') { $script:spot -lt $w.Zona * (1 - 0.0005) } else { $script:spot -gt $w.Zona * (1 + 0.0005) })
        $cv = ($w.Lado -eq 'Up' -and $fz -eq -1) -or ($w.Lado -eq 'Down' -and $fz -eq 1)
        if ($null -eq $w.V['c20'] -and ($cash -or $bw -le $w.P - 20)) { $w.V['c20'] = $bw }
        if ($null -eq $w.V['zona'] -and ($cash -or $rota)) { $w.V['zona'] = $bw }
        if ($null -eq $w.V['vela'] -and ($cash -or $cv)) { $w.V['vela'] = $bw }
    }
    if ($p) {
        $bid = if ($p.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }
        $contra = ($p.Lado -eq 'Up' -and $fz -eq -1) -or ($p.Lado -eq 'Down' -and $fz -eq 1)
        $mot = if ($bid -gt 0 -and $bid -ge [Math]::Max(75, $p.P + 15)) { 'cash en el salto' } elseif ($bid -gt 0 -and $bid -le $p.P - 13) { 'corte: bid 13c abajo' } elseif ($contra -and $bid -gt 0) { 'corte: vela fuerte en contra' } else { $null }
        if (-not $mot) { return }
        Write-Output "  [zeta] estilo Zalo (sombra): vende $($p.Lado) a $(F $bid '0')c ($mot), habia entrado a $(F $p.P '0')c"
        EZ-Anotar $p $bid $mot; $script:ez = $null
    }
    if ($segR -lt 120) { return }
    $n = if ($script:ezN.ContainsKey($lb.Tk)) { $script:ezN[$lb.Tk] } else { 0 }; if ($n -ge 4) { return }
    $cand = @()
    foreach ($s in $sub) { $cand += , @($s.Lado, 'subidon', 10, 60, [double]$s.Zona) }
    if ($fz -ne 0) { $cand += , @($(if ($fz -eq 1) { 'Up' } else { 'Down' }), 'salto', 20, 60, $(if ($fz -eq 1) { $L } else { $H })) }
    foreach ($c in $cand) {
        $ask = if ($c[0] -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
        if ($ask -lt $c[2] -or $ask -gt $c[3]) { continue }
        $n++; $script:ezN[$lb.Tk] = $n
        $tipo = if ($n -gt 1 -and $script:ezUlt -and $script:ezUlt.Tk -eq $lb.Tk -and $script:ezUlt.Lado -ne $c[0]) { "$($c[1]) (flip)" } else { $c[1] }
        $script:ez = [pscustomobject]@{ Clave = "$(Ahora)|$($lb.Tk)|$($c[0])"; Tk = $lb.Tk; Lado = $c[0]; Tipo = $tipo; N = $n; P = $ask; Mr = $segR / 60; T = Get-Date }
        $script:ezUlt = $script:ez
        $script:ezVar.Add([pscustomobject]@{ Clave = $script:ez.Clave; Tk = $lb.Tk; Lado = $c[0]; P = $ask; Zona = [double]$c[4]; V = @{ c20 = $null; zona = $null; vela = $null } })
        $script:ezNueva = $script:ez   # 8/12: Zeta en vivo copia esta compra (si esta en el minuto 2-10)
        Write-Output "  [zeta] estilo Zalo (sombra): compra $($c[0]) a $(F $ask '0')c ($tipo, entrada $n de la ventana)"
        break
    }
}

# 8/12: las reglas viejas de Zeta (JAK ZONA, ADELANTO) ya no compran en vivo: se anotan en sombra con las senales de velas
# (aguantar, fijo 75, vela contraria). Una por regla, lado y ventana.
$script:exHecho = @{}
function Sombra-Vieja([string]$S, [string]$lado, [string]$det, [double]$segR, [double]$justoUp) {
    $lb = $script:libro; $k = "$($lb.Tk)|$S|$lado"; if ($script:exHecho.ContainsKey($k)) { return }
    $script:exHecho[$k] = 1; $ask = if ($lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
    Write-Output "  [zeta] regla vieja (sombra): $S $lado a $(F $ask '0')c ($det)"
    $script:sv.Add([pscustomobject]@{ Clave = "$(Ahora)|$($lb.Tk)|$S|$lado"; Tk = $lb.Tk; S = $S; Lado = $lado; Det = $det; P = $ask; Mr = $segR / 60
        J = $(if ($lado -eq 'Up') { $justoUp } else { 100 - $justoUp }); T = Get-Date; Max = 0.0; F75 = 0.0; F75s = 0.0; Ct = $null; Cts = 0.0; Zona = $null; Zr = $null; Zrs = 0.0 })
}

# --- vuelta principal ---
$fin = (Get-Date).AddMinutes($Minutos)
Write-Output "Zeta prendida $(Get-Date -Format 'HH:mm') por $Minutos min, banca `$$(F $script:banca)$(if ($script:pos) { ", compra abierta $($script:pos.Tk)" })"

while ((Get-Date) -lt $fin) {
    $t0 = Get-Date
    try {
        $ahoraU = (Get-Date).ToUniversalTime()
        if (-not $script:m -or $ahoraU -ge $script:cierreU) { Mercado; if ($ahoraU -ge $script:cierreU) { Start-Sleep 2 }; continue }
        if ($script:strike -le 0) { $script:m = $null; Start-Sleep 2; continue }
        Libro; $script:spot = Spot; Velas
        $segR = ($script:cierreU - $ahoraU).TotalSeconds; $script:minRest = $segR / 60
        $fUp = Justo $script:spot $segR
        $lb = $script:libro; $mid = ($lb.UpBid + $lb.UpAsk) / 2
        $hist.Add([pscustomobject]@{ T = Get-Date; Tk = $lb.Tk; Spot = $script:spot; Mid = $mid; Justo = $fUp })
        while ($hist.Count -gt 0 -and ((Get-Date) - $hist[0].T).TotalMinutes -gt 10) { $hist.RemoveAt(0) }
        Medir-Atraso
        Medir-Sesgo $lb.Tk; $fRaw = $fUp
        $fUp = if ($null -ne $script:sesgo -and $fUp -ge 0) { [Math]::Min(99.5, [Math]::Max(0.5, $fUp + $script:sesgo)) } else { $mid }
        Salidas-Sombra $segR $false
        Velas-Sombra $segR $fUp $false
        Favorito-Sombra $segR $fUp $false
        Estilo-Zalo $segR $false
        Indice-Proxy $segR
        Anotar $fSeg 'hora,ticker,up_bid,up_ask,down_bid,down_ask,spot,justo_up,min_rest,atraso_s,banca,justo_modelo_up,sesgo' @($lb.T.ToString('yyyy-MM-dd HH:mm:ss.f', $inv), $lb.Tk, (F $lb.UpBid '0.0'), (F $lb.UpAsk '0.0'), (F $lb.DnBid '0.0'), (F $lb.DnAsk '0.0'), (F $script:spot), (F $fUp '0.0'), (F $script:minRest '0.0'), (F $script:atraso '0.0'), (F $script:banca), (F $fRaw '0.0'), $(if ($null -ne $script:sesgo) { F $script:sesgo '0.0' } else { '' }))
        $fresco = ((Get-Date) - $lb.T).TotalSeconds -le 5

        # compra abierta de una ventana ya cerrada: se liquida con el resultado de Kalshi
        if ($script:pos -and $script:pos.Tk -ne $lb.Tk) {
            $r = Resultado $script:pos.Tk
            if ($r) { $g = ($r -eq 'yes') -eq ($script:pos.Lado -eq 'Up'); $script:fairLado = 0; Cerrar $(if ($g) { 100 } else { 0 }) $(if ($g) { 'cierre: gano' } else { 'cierre: perdio' }) $false }
        }
        # --- SALIDA ---
        elseif ($script:pos -and $fresco) {
            $p = $script:pos
            $bid = if ($p.Lado -eq 'Up') { $lb.UpBid } else { $lb.DnBid }
            $justo = if ($p.Lado -eq 'Up') { $fUp } else { 100 - $fUp }; $script:fairLado = $justo
            if ($bid -ge 70 -and -not $p.B70) { $p.B70 = $bid }; if ($bid -ge 75 -and -not $p.B75) { $p.B75 = $bid }; if ($bid -ge 80 -and -not $p.B80) { $p.B80 = $bid }
            $neto = $bid - (ComOrden $p.N $bid) / $p.N * 100   # lo que deja vender, en centavos por contrato
            $mot = $null
            if ($p.Regla -like 'AUTO *') { $mot = Auto-Salida $p $bid $segR }   # 16/12: INTERRUPTOR (zeta_auto.ps1)
            elseif ($p.Regla -like 'ESTILO ZALO*') {
                # 8/12: como su sombra. Cash en el primer salto; corte rapido si se da vuelta.
                $contra = ($p.Lado -eq 'Up' -and $script:fzTick -eq -1) -or ($p.Lado -eq 'Down' -and $script:fzTick -eq 1)
                if ($bid -gt 0 -and $bid -ge [Math]::Max(75, $p.P + 15)) { $mot = 'cash en el salto: bid 75+ y 15c+ sobre la entrada' }
                elseif ($bid -gt 0 -and $bid -le $p.P - 13) { $mot = 'corte: bid 13c abajo de la entrada' }
                elseif ($contra -and $bid -gt 0) { $mot = 'corte: vela fuerte en contra' }
            } elseif ($p.Regla -in 'RECHAZO MECHA', 'INDECISION') {
                # 8/12: aguanta al cierre (en sombra aguantar le gano a fijo 75 y a vender con vela contraria)
            } else {
            # --- salida vieja (compras de antes del 8/12) ---
            if ($p.Regla -like 'JAK ZONA*' -and $p.Zona -gt 0 -and $bid -gt 0) {
                $rompe = if ($p.ZArriba) { ($p.Zona - $script:spot) / $p.Zona -ge 0.0005 } else { ($script:spot - $p.Zona) / $p.Zona -ge 0.0005 }
                if ($rompe) { $mot = 'stop: el spot rompio la zona' }
            }
            # 7/12 7:04 pm (OK de Zalo via Z cerebro): la toma exige bid >= max(70c, entrada + 15c); con 2 min o menos, entrada + 10c.
            # 7/12 7:15 pm: segun la confianza (como JAR): fuerte vende desde max(75c, entrada + 15c); floja desde max(65c, entrada + 10c).
            # Ultimos 2 min: max(65c, entrada + 10c) para las dos.
            # Antes vendia a 70c algo comprado a 69c (-$0.27 con comision).
            $minToma = if ($segR -le 120 -or -not $p.Fuerte) { [Math]::Max(65.0, $p.P + 10) } else { [Math]::Max(75.0, $p.P + 15) }
            if (-not $mot -and $bid -ge $minToma -and $neto -ge $justo - 3) { $mot = $(if ($p.Fuerte -and $segR -gt 120) { 'toma fuerte: bid 75+ y 15c+ sobre la entrada' } else { 'toma floja o final: bid 65+ y 10c+ sobre la entrada' }) }
            if (-not $mot -and $bid -gt 0 -and $neto -ge $justo + 3) { $mot = 'el bid paga mas que aguantar' }
            if (-not $mot -and $segR -le 120 -and $bid -ge 50 -and $bid -lt 70 -and $neto -ge $justo - 1) { $mot = 'ultimos 2 min, tierra de nadie' }
            }
            # salida por intentos fallidos: solo se anota (en sombra) para comparar con lo que hizo Zeta
            if ($bid -gt 0 -and -not $p.Mecha -and (Mechas-Fallidas $p.Lado ([datetime]::ParseExact($p.Clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv)))) { $p | Add-Member -Force Mecha $true; Anotar $fZM 'clave,mecha_c,min_rest' @($p.Clave, (F $bid '0.0'), (F $script:minRest '0.0')) }
            if ($bid -gt 0 -and -not $p.Parejo -and $segR -le 60 -and $script:strike -gt 0 -and [Math]::Abs($script:spot * (1 + $script:desf) - $script:strike) -le 20) { $p | Add-Member -Force Parejo $true; Anotar $fZP 'clave,parejo_c,dist_usd,seg_rest' @($p.Clave, (F $bid '0.0'), (F ($script:spot * (1 + $script:desf) - $script:strike) '0.00'), (F $segR '0')) }
            if ($mot) { Cerrar $bid $mot $true }
            else { Guardar-Abierta }
        }
        # --- ENTRADA ---
        Recargar
        # 8/12: en vivo solo ESTILO ZALO, RECHAZO MECHA e INDECISION, en el minuto 2-10 de la ventana (faltan 5-13 min), light 1/8.
        $ezCompra = $script:ezNueva; $script:ezNueva = $null
        $enHora = $segR -ge 300 -and $segR -le 780 -and -not (En-Noticia)   # 9/12: sin entradas en vivo +-30 min de una noticia (contexto_btc.txt)
        if (-not $script:pos -and $fresco -and $enHora -and $script:banca -ge 1 -and $script:entradasV -lt 4 -and $fUp -ge 0) {
            # 9/12 ~4 pm (cerebro, para cuidar la banca: 4 de 4 perdidas en vivo por el corte a 13c, banca $46.03): ESTILO ZALO queda SOLO
            # EN SOMBRA hasta decidir el corte. En vivo quedan RECHAZO MECHA e INDECISION. Para volver: $EZ_VIVO = $true.
            if ($EZ_VIVO -and $ezCompra -and $ezCompra.Tk -eq $lb.Tk) {
                $script:fairLado = if ($ezCompra.Lado -eq 'Up') { $fUp } else { 100 - $fUp }
                Comprar "ESTILO ZALO $($ezCompra.Tipo)" $ezCompra.Lado ("estilo Zalo: {0} a {1}c, entrada {2} de la ventana" -f $ezCompra.Tipo, (F $ezCompra.P '0'), $ezCompra.N) 0 $false $false
            }
            if ($VELAS_VIVO -and -not $script:pos -and $segR -ge 180) {
                foreach ($s in @($script:senVivo | Where-Object { $_.S -in 'RECHAZO MECHA', 'INDECISION' })) {
                    $ask = if ($s.Lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
                    if ($ask -ge 20 -and $ask -le 60) { $script:fairLado = if ($s.Lado -eq 'Up') { $fUp } else { 100 - $fUp }; Comprar $s.S $s.Lado $s.Det 0 $false $false; break }
                }
            }
        }
        # 16/12: INTERRUPTOR. Solo compra lo que paso todo el filtro (registros/zeta_interruptor.csv). Sin reglas prendidas no hace nada.
        Auto-Leer; Auto-Entrar $t0 ($fresco -and $fUp -ge 0 -and $segR -ge 180 -and $script:banca -ge 1 -and $script:entradasV -lt 4 -and -not (En-Noticia)) $fUp
        # Reglas viejas: ya no compran, se anotan en sombra (siempre, haya o no compra abierta)
        if ($fresco -and $fUp -ge 0) {
            # toque y rebote en una zona (como JAR FLIP/LOCK), con la ultima vela de 1 min a favor
            $t = $script:toque
            if ($t -and ((Get-Date) - $t.T).TotalSeconds -gt 60) { $t = $null; $script:toque = $null }
            if (-not $t) {
                foreach ($z in $script:zonas) {
                    if ([Math]::Abs($script:spot - $z) / $z -le 0.0003) {
                        $prev = $hist | Where-Object { ((Get-Date) - $_.T).TotalSeconds -ge 15 } | Select-Object -Last 1
                        if ($prev -and [Math]::Abs($prev.Spot - $z) / $z -gt 0.0003) { $script:toque = [pscustomobject]@{ T = Get-Date; Z = $z; Arriba = ($prev.Spot -gt $z) } }
                        break
                    }
                }
            } else {
                $reb = if ($t.Arriba) { ($script:spot - $t.Z) / $t.Z -ge 0.0004 } else { ($t.Z - $script:spot) / $t.Z -ge 0.0004 }
                if ($reb) {
                    $script:toque = $null
                    $lado = if ($t.Arriba) { 'Up' } else { 'Down' }
                    $ask = if ($lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
                    $justo = if ($lado -eq 'Up') { $fUp } else { 100 - $fUp }; $script:fairLado = $justo
                    $vc = $script:velas1; $okVela = $false
                    if ($vc.Count -ge 2) { $u = $vc[-2]; $okVela = if ($lado -eq 'Up') { [double]$u[4] -gt [double]$u[3] -and $script:spot -gt [double]$u[4] } else { [double]$u[4] -lt [double]$u[3] -and $script:spot -lt [double]$u[4] } }
                    if ($ask -ge 38 -and $ask -le 48 -and $segR -ge 300 -and $okVela -and $justo -ge $ask - 3) {
                        $fu = $justo -ge $ask + 3   # fuerte: el valor justo ademas lo respalda
                        $vz = $script:velas1; $vis = 0; if ($vz.Count -ge 70) { $rz = [double[]]@(for ($j = $vz.Count - 62; $j -lt $vz.Count - 2; $j++) { [double]$vz[$j][2] - [double]$vz[$j][1] }); [array]::Sort($rz); $vis = Visitas $t.Z $t.Arriba ($vz.Count - 62) ($vz.Count - 4) $rz[30] }
                        Sombra-Vieja $(if ($vis -eq 0) { 'JAK ZONA (sombra, 1.a visita)' } else { 'JAK ZONA (sombra, 2.a+ visita)' }) $lado ("rebote en {0} {1} y vela 1 min a favor{2}" -f $(if ($t.Arriba) { 'soporte' } else { 'resistencia' }), (F $t.Z '0'), $(if ($fu) { '; fuerte' } else { '' })) $segR $fUp
                    }
                }
            }
            # ADELANTO: el spot ya se movio y el libro todavia no (atraso medido en vivo)
            if ($segR -ge 180) {
                foreach ($lado in 'Up', 'Down') {
                    $ask = if ($lado -eq 'Up') { $lb.UpAsk } else { $lb.DnAsk }
                    $justo = if ($lado -eq 'Up') { $fUp } else { 100 - $fUp }
                    if ($ask -ge 20 -and $ask -le 80 -and $justo - $ask -ge 8) { Sombra-Vieja 'ADELANTO (sombra)' $lado ("valor justo {0}c vs ask {1}c{2}" -f (F $justo '0'), (F $ask '0'), $(if ($justo - $ask -ge 12) { '; fuerte' } else { '' })) $segR $fUp; break }
                }
            }
        }
        Sombra-Seguir $false
    } catch { Write-Output "  [zeta] error: $($_.Exception.Message)" }
    $espera = $Segundos - ((Get-Date) - $t0).TotalSeconds
    if ($espera -gt 0) { Start-Sleep -Milliseconds ([int]($espera * 1000)) }
}
Guardar-Abierta; Sombra-Seguir $true; Salidas-Sombra 0 $true; Velas-Sombra 0 -1 $true; Favorito-Sombra 0 -1 $true; Estilo-Zalo 0 $true
Write-Output "Zeta apagada $(Get-Date -Format 'HH:mm'), banca `$$(F $script:banca)"
