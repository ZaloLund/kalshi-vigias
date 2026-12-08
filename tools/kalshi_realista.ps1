# kalshi_realista.ps1 - Resumen de Zeta REALISTA (Zeta = nombre del bot, 6/12): MODO REALISTA del bot de practica de BTC (6/12, OK de Zalo). Plata de MENTIRA:
# nunca se manda una orden ni se toca una cuenta. El vigia de BTC anota en registros\practica_realista.csv cada compra
# que simula como si fuera real: con el atraso medido (lectura + decision + envio), comprando al ask con la profundidad
# del libro (hasta un tope de ask de la senal + 2c), comision real de Kalshi, hasta $3 por compra y banca aparte de $40.
# Solo reglas PROBADAS de BTC + ADELANTO 0.08/0.12. Se aguanta al cierre (paga $1 por contrato si gana).
# Esta tool lista cada compra (hora, regla, lado, entrada, salida, gano/perdio y la banca despues), las "no llenadas" con
# su motivo, y compara cada dia con la simulacion actual (1 contrato al ask del segundo de la senal) de las MISMAS senales.
# Uso: powershell -ExecutionPolicy Bypass -File tools\kalshi_realista.ps1 [-Dias 1] [-Resumen]   (-Resumen = 1 linea)

param([int]$Dias = 0, [switch]$Resumen)
if (-not $Resumen) { & (Join-Path $PSScriptRoot 'kalshi_zeta.ps1') -Dias $Dias; "" }   # ZETA definitiva (7/12) arriba de todo
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$reg = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
$fRe = Join-Path $reg "practica_realista.csv"
$BancaIni = 40.0
if (-not (Test-Path $fRe)) { "Zeta REALISTA: todavia sin compras (corre desde el 6/12, solo BTC y reglas PROBADAS + ADELANTO)."; return }

$res = @{}
$fR = Join-Path $reg "practica_resultados.csv"
if (Test-Path $fR) { foreach ($r in (Import-Csv $fR)) { if ($r.result -in 'yes', 'no') { $res[$r.ticker] = $r.result } } }
function Get-Resultado([string]$tk) {
    if ($res.ContainsKey($tk)) { return $res[$tk] }
    try {
        $mk = (Invoke-RestMethod "https://api.elections.kalshi.com/trade-api/v2/markets/$tk" -Headers @{ 'User-Agent' = 'practica-script' } -TimeoutSec 8).market
        if ($mk.result -in 'yes', 'no') { $res[$tk] = $mk.result; return $mk.result }
    } catch { }
    $res[$tk] = $null; $null
}
function Comision([double]$pc) { if ($pc -le 0 -or $pc -ge 100) { return 0 }; $q = $pc / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) / 100 }
$D = { param($s) [double]::Parse($s, $inv) }
$plata = { param($v) "{0}`${1}" -f $(if ($v -ge 0) { '+' } else { '-' }), [Math]::Abs($v).ToString('0.00', $inv) }
$cent = { param($v) "{0}{1}c" -f $(if ($v -ge 0) { '+' } else { '-' }), [Math]::Abs($v).ToString('0.0', $inv) }

# Simulacion actual de las mismas senales (practica_compras: 1 contrato al ask del segundo de la senal)
$sim = @{}
$fC = Join-Path $reg "practica_compras.csv"
if (Test-Path $fC) { foreach ($c in (Import-Csv $fC)) { if ($c.moneda -eq 'BTC') { $sim["$($c.ticker)|$($c.regla)|$($c.lado)"] = & $D $c.precio_c } } }

$idx = 0
$ops = @(Import-Csv $fRe | ForEach-Object {
    $idx++
    $t = [datetime]::ParseExact($_.hora_senal, 'yyyy-MM-dd HH:mm:ss', $inv)
    $cant = [int]$_.contratos; $costo = & $D $_.costo_usd; $com = & $D $_.comision_usd
    $r = Get-Resultado $_.ticker
    $gano = if ($r) { ($r -eq 'yes') -eq ($_.lado -eq 'Up') } else { $null }
    $neto = if ($cant -gt 0 -and $null -ne $gano) { $(if ($gano) { $cant } else { 0 }) - $costo - $com } else { $null }
    $k = "$($_.ticker)|$($_.regla)|$($_.lado)"
    $pSim = if ($sim.ContainsKey($k)) { $sim[$k] } else { & $D $_.ask_senal_c }
    $netoSim = if ($null -ne $gano) { $(if ($gano) { (100 - $pSim) / 100 } else { -$pSim / 100 }) - (Comision $pSim) } else { $null }
    [pscustomobject]@{ T = $t; Ticker = $_.ticker; Regla = $_.regla; Lado = $_.lado; Cant = $cant; Precio = & $D $_.precio_prom_c
        AskS = & $D $_.ask_senal_c; AskD = & $D $_.ask_despues_c; Tope = & $D $_.tope_c; Costo = $costo; Com = $com; Atraso = & $D $_.atraso_s
        Estado = $_.estado; Motivo = $_.motivo; Gano = $gano; Neto = $neto; NetoSim = $netoSim; Idx = $idx }
} | Sort-Object T, Idx)

# Banca en orden (siempre desde el inicio): sube o baja cuando la compra se resuelve
$banca = $BancaIni
foreach ($o in $ops) {
    if ($null -ne $o.Neto) { $banca += $o.Neto }
    $o | Add-Member -NotePropertyName Banca -NotePropertyValue $(if ($null -ne $o.Neto) { $banca } else { $null })
}
$abiertasCosto = (($ops | Where-Object { $_.Cant -gt 0 -and $null -eq $_.Neto } | ForEach-Object { $_.Costo + $_.Com }) | Measure-Object -Sum).Sum
$libre = $banca - [double]$abiertasCosto

$desde = if ($Dias -gt 0) { (Get-Date).Date.AddDays(1 - $Dias) } else { [datetime]::MinValue }
$sel = @($ops | Where-Object { $_.T -ge $desde })
$llen = @($sel | Where-Object { $_.Cant -gt 0 })
$noL = @($sel | Where-Object { $_.Cant -eq 0 })
$parc = @($sel | Where-Object Estado -eq 'parcial')
$prom = { param($xs, $f) if (@($xs).Count) { (@($xs | ForEach-Object $f) | Measure-Object -Average).Average } else { 0 } }
$cAtraso = & $prom $llen { $_.AskD - $_.AskS }          # cuanto cambio el ask mientras llegaba la orden
$cLibro = & $prom $llen { $_.Precio - $_.AskD }         # cuanto de mas por tener que ir a niveles siguientes del libro
$sAtraso = & $prom $sel { $_.Atraso }
$cNoL = & $prom $noL { if ($_.AskD -ge 0) { $_.AskD - $_.AskS } else { 0 } }   # en las no llenadas: cuanto se habia ido el ask
$nAb = @($ops | Where-Object { $_.Cant -gt 0 -and $null -eq $_.Neto }).Count
$cerr = @($llen | Where-Object { $null -ne $_.Neto })
$cxR = if ($cerr.Count) { (($cerr | Measure-Object Neto -Sum).Sum) / (($cerr | Measure-Object Cant -Sum).Sum) * 100 } else { 0 }
$cmpS = @($sel | Where-Object { $null -ne $_.NetoSim })
$cxS = if ($cmpS.Count) { ($cmpS | Measure-Object NetoSim -Sum).Sum / $cmpS.Count * 100 } else { 0 }

$linea = "Zeta REALISTA (banca aparte de `$40): banca `${0} ({1}; libre `${10} con {11} abiertas), {2} compras ({3} parciales), {4} no llenadas (el ask se habia ido {12}), precio de entrada vs senal: {5} por atraso y {6} por libro (+ = pago mas) (atraso promedio {7} s) | ganancia por contrato: realista {8} vs simulacion actual {9}" -f `
    $banca.ToString('0.00', $inv), (& $plata ($banca - $BancaIni)), $llen.Count, $parc.Count, $noL.Count, (& $cent $cAtraso), (& $cent $cLibro), $sAtraso.ToString('0.0', $inv), (& $cent $cxR), (& $cent $cxS), $libre.ToString('0.00', $inv), $nAb, (& $cent $cNoL)
# SOMBRA LIBRO (6/12): las mismas senales decididas con el libro fresco (registros\sombra_libro.csv). c/contrato = 1 contrato
# comprado al ask REAL del libro y aguantado al cierre, con comision, solo si la regla seguiria disparando con ese precio.
# «vs /markets» = las mismas senales al precio viejo de la senal (lo que cuenta la practica). Veredicto con 100+ senales.
$lineaSombra = $null; $tablaSombra = @()
$fSo = Join-Path $reg "sombra_libro.csv"
if (Test-Path $fSo) {
    $so = @(Import-Csv $fSo | Where-Object { [datetime]::ParseExact($_.hora, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Get-Resultado $_.ticker; if (-not $r) { return }
        $g = ($r -eq 'yes') -eq ($_.lado -eq 'Up'); $pl = & $D $_.ask_libro_c; $ps = & $D $_.ask_senal_c
        [pscustomobject]@{ Regla = "$($_.moneda) $($_.regla)"; Sigue = ($_.sigue -eq 'si'); NL = $(if ($pl -gt 0) { $(if ($g) { (100 - $pl) / 100 } else { -$pl / 100 }) - (Comision $pl) } else { $null })
            NS = $(if ($g) { (100 - $ps) / 100 } else { -$ps / 100 }) - (Comision $ps); Dif = $pl - $ps }
    })
    $partes = @()
    foreach ($g in ($so | Group-Object Regla | Sort-Object Name)) {
        $x = @($g.Group); $si = @($x | Where-Object { $_.Sigue -and $null -ne $_.NL })
        $v = [double[]]@($si | ForEach-Object { $_.NL }); $m = if ($v.Count) { ($v | Measure-Object -Average).Average } else { 0 }
        $err = if ($v.Count -gt 1) { 2 * [Math]::Sqrt((($v | ForEach-Object { ($_ - $m) * ($_ - $m) }) | Measure-Object -Sum).Sum / ($v.Count - 1)) / [Math]::Sqrt($v.Count) } else { 0 }
        $ver = if ($v.Count -lt 100) { "faltan $(100 - $v.Count) para veredicto" } elseif ($m - $err -gt 0) { 'PROBADA con libro' } elseif ($m + $err -lt 0) { 'QUITAR (pierde con libro)' } else { 'NO SE SABE (puede ser 0)' }
        $tablaSombra += "{0,-24} {1,4} senales, {2,4} seguirian ({3,3}%) | libro {4} vs /markets {5} por contrato | libro {6} mas caro en prom. | {7}" -f $g.Name, $x.Count, $si.Count, [Math]::Round($si.Count / [Math]::Max(1, $x.Count) * 100), (& $cent ($m * 100)), (& $cent ((@($x | ForEach-Object { $_.NS }) | Measure-Object -Average).Average * 100)), (& $cent ((@($x | Where-Object { $_.Dif -gt -99 } | ForEach-Object { $_.Dif }) | Measure-Object -Average).Average)), $ver
        $partes += "{0} {1} ({2})" -f $g.Name, (& $cent ($m * 100)), $si.Count
    }
    if ($partes.Count) { $lineaSombra = "SOMBRA LIBRO (decidir con el libro fresco, c/contrato): " + ($partes -join ' | ') }
}
# JAR FLIP / LOCK EN SOMBRA (7/12): 1 contrato al ask real del libro; salidas: aguantar al cierre, vender al bid a 85c o a 90c
# (si nunca llego, aguanta al cierre). Con comision de Kalshi.
$lineaJar = $null; $tablaJar = @()
$fJ = Join-Path $reg "sombra_jar.csv"
if (Test-Path $fJ) {
    $sal = @{}; $fJS = Join-Path $reg "sombra_jar_salidas.csv"
    if (Test-Path $fJS) { foreach ($x in (Import-Csv $fJS)) { $sal["$($x.clave)|$($x.salida)"] = & $D $x.bid_c } }
    $jr = @(Import-Csv $fJ | Where-Object { [datetime]::ParseExact($_.hora, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Get-Resultado $_.ticker; if (-not $r) { return }
        $g = ($r -eq 'yes') -eq ($_.lado -eq 'Up'); $p = & $D $_.ask_libro_c
        $aguanta = $(if ($g) { (100 - $p) / 100 } else { -$p / 100 }) - (Comision $p)
        $v85 = if ($sal.ContainsKey("$($_.clave)|85")) { $b = $sal["$($_.clave)|85"]; ($b - $p) / 100 - (Comision $p) - (Comision $b) } else { $aguanta }
        $v90 = if ($sal.ContainsKey("$($_.clave)|90")) { $b = $sal["$($_.clave)|90"]; ($b - $p) / 100 - (Comision $p) - (Comision $b) } else { $aguanta }
        [pscustomobject]@{ Regla = $_.regla; G = $g; P = $p; A = $aguanta; V85 = $v85; V90 = $v90 }
    })
    $pj = @()
    foreach ($g in ($jr | Group-Object Regla | Sort-Object Name)) {
        $x = @($g.Group); $av = { param($f) (& $cent ((@($x | ForEach-Object $f) | Measure-Object -Average).Average * 100)) }
        $tablaJar += "{0,-9} {1,4} compras, gana {2,3}%, precio {3,3:0}c | aguantar {4} | vender a 85c {5} | a 90c {6} por contrato{7}" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object G).Count / $x.Count * 100), ($x | Measure-Object P -Average).Average, (& $av { $_.A }), (& $av { $_.V85 }), (& $av { $_.V90 }), $(if ($x.Count -lt 100) { " (faltan $(100 - $x.Count) para veredicto)" } else { '' })
        $pj += "{0} {1} aguantar {2} ({3})" -f $g.Name, '', (& $av { $_.A }), $x.Count
    }
    if ($pj.Count) { $lineaJar = "SOMBRA JAR (libro real, c/contrato): " + ($pj -join ' | ') -replace '  ', ' ' }
}
# JAK 45-75 / 45-80 y JAR SCALP 20-62 EN SOMBRA (7/12): entra al ask real del libro, vende cuando el bid llega a la venta o
# aguanta al cierre. Por contrato y con 1/4 de una banca de mentira de $40 (en orden, comision real por orden).
$lineaJak = $null; $tablaJak = @()
$fK = Join-Path $reg "sombra_jak.csv"
if (Test-Path $fK) {
    $salK = @{}; $fKS = Join-Path $reg "sombra_jak_salidas.csv"
    if (Test-Path $fKS) { foreach ($x in (Import-Csv $fKS)) { $salK[$x.clave] = & $D $x.bid_c } }
    $kr = @(Import-Csv $fK | Where-Object { [datetime]::ParseExact($_.hora, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Get-Resultado $_.ticker; if (-not $r) { return }
        $g = ($r -eq 'yes') -eq ($_.lado -eq 'Up'); $p = & $D $_.ask_libro_c
        $llego = $salK.ContainsKey($_.clave); $fin = if ($llego) { $salK[$_.clave] } elseif ($g) { 100 } else { 0 }
        [pscustomobject]@{ Regla = $_.regla; Hora = $_.hora; P = $p; Fin = $fin; Llego = $llego; Mr = (& $D $_.min_rest)
            Neto = ($fin - $p) / 100 - (Comision $p) - $(if ($llego) { Comision $fin } else { 0 }) }
    })
    $pk = @()
    foreach ($g in ($kr | Group-Object Regla | Sort-Object Name)) {
        $x = @($g.Group | Sort-Object Hora); $pm = ($x | Measure-Object P -Average).Average; $ve = [int]$g.Name.Split('-')[-1]
        $b = 40.0
        foreach ($z in $x) { $n = [Math]::Floor(($b / 4) * 100 / $z.P); if ($n -lt 1) { continue }
            $q = $z.P / 100; $c = [Math]::Ceiling(7 * $n * $q * (1 - $q) - 1e-9) / 100
            if ($z.Llego) { $q2 = $z.Fin / 100; $c += [Math]::Ceiling(7 * $n * $q2 * (1 - $q2) - 1e-9) / 100 }
            $b += $n * ($z.Fin - $z.P) / 100 - $c }
        $tr = foreach ($t in @(@('+10', { $_.Mr -gt 10 }), @('5-10', { $_.Mr -ge 5 -and $_.Mr -le 10 }), @('-5', { $_.Mr -lt 5 }))) { $y = @($x | Where-Object $t[1]); if ($y.Count) { "{0} min {1}% de {2}" -f $t[0], [Math]::Round(@($y | Where-Object Llego).Count / $y.Count * 100), $y.Count } }
        $tablaJak += "{0,-16} {1,4} entradas, precio {2,3:0}c | llega a {3}c: {4,3}% (equilibrio ~{5:0}%) [{6}] | neto {7} por contrato | banca `$40 con 1/4: `${8}{9}" -f $g.Name, $x.Count, $pm, $ve, [Math]::Round(@($x | Where-Object Llego).Count / $x.Count * 100), ($pm / $ve * 100), ($tr -join ', '), (& $cent ((@($x.Neto) | Measure-Object -Average).Average * 100)), $b.ToString('0.00', $inv), $(if ($x.Count -lt 100) { " (faltan $(100 - $x.Count) para veredicto)" } else { '' })
        $pk += "{0} {1} ({2})" -f $g.Name, (& $cent ((@($x.Neto) | Measure-Object -Average).Average * 100)), $x.Count
    }
    if ($pk.Count) { $lineaJak = "SOMBRA JAK (libro real, c/contrato): " + ($pk -join ' | ') }
}
if ($Resumen) { $linea; if ($lineaSombra) { $lineaSombra }; if ($lineaJar) { $lineaJar }; if ($lineaJak) { $lineaJak }; return }

$periodo = if ($Dias -gt 0) { "ultimos $Dias dia(s)" } else { "desde el inicio" }
"=== Zeta REALISTA - BTC (plata de MENTIRA, nunca se manda una orden) - $periodo ==="
$linea
"Banca libre ahora: `$$($libre.ToString('0.00', $inv)) (lo que esta en compras abiertas no se puede usar hasta el cierre)."
""
"=== POR DIA: REALISTA vs SIMULACION ACTUAL (mismas senales; la simulacion compra 1 contrato al ask del segundo de la senal) ==="
"{0,-7} {1,7} {2,8} {3,7} {4,9} {5,10} {6,9} | {7,10} {8,11}" -f 'Dia', 'Senales', 'Llenadas', 'No llen', 'Contratos', 'REALISTA', 'Banca', 'c/contr R', 'SIM c/contr'
$bD = $BancaIni
foreach ($o in ($ops | Where-Object { $_.T -lt $desde })) { if ($null -ne $o.Neto) { $bD += $o.Neto } }
foreach ($d in ($sel | Group-Object { $_.T.Date.ToString('yyyy-MM-dd') } | Sort-Object Name)) {
    $x = @($d.Group); $xl = @($x | Where-Object { $_.Cant -gt 0 }); $xc = @($xl | Where-Object { $null -ne $_.Neto })
    $nR = [double](($xc | Measure-Object Neto -Sum).Sum); $bD += $nR
    $cR = if ($xc.Count) { $nR / (($xc | Measure-Object Cant -Sum).Sum) * 100 } else { 0 }
    $xs = @($x | Where-Object { $null -ne $_.NetoSim }); $cS = if ($xs.Count) { ($xs | Measure-Object NetoSim -Sum).Sum / $xs.Count * 100 } else { 0 }
    $ab = @($xl | Where-Object { $null -eq $_.Neto }).Count
    "{0,-7} {1,7} {2,8} {3,7} {4,9} {5,10} {6,9} | {7,10} {8,11}{9}" -f ([datetime]$d.Name).ToString('d MMM', $inv), $x.Count, $xl.Count, ($x.Count - $xl.Count), (($xl | Measure-Object Cant -Sum).Sum + 0), (& $plata $nR), ('$' + $bD.ToString('0.00', $inv)), (& $cent $cR), (& $cent $cS), $(if ($ab) { "  (+$ab abiertas)" } else { '' })
}
""
"=== CADA COMPRA (entrada = contratos x precio promedio; salida = 100c si gano, 0c si perdio) ==="
"{0,-14} {1,-18} {2,-5} {3,6} {4,-13} {5,8} {6,9} {7,9} {8,7}" -f 'Hora', 'Regla', 'Lado', 'Senal', 'Entrada', 'Salida', 'Gano/perd', 'Banca', 'Atraso'
foreach ($o in ($sel | Where-Object { $_.Cant -gt 0 })) {
    $sal = if ($null -eq $o.Gano) { 'abierta' } elseif ($o.Gano) { '100c' } else { '0c' }
    "{0,-14} {1,-18} {2,-5} {3,5}c {4,-13} {5,8} {6,9} {7,9} {8,6}s{9}" -f $o.T.ToString('d/M h:mm tt', $inv), $o.Regla, $o.Lado, $o.AskS.ToString('0', $inv), ("{0} x {1}c" -f $o.Cant, $o.Precio.ToString('0.0', $inv)), $sal,
        $(if ($null -ne $o.Neto) { & $plata $o.Neto } else { '--' }), $(if ($null -ne $o.Banca) { '$' + $o.Banca.ToString('0.00', $inv) } else { '--' }), $o.Atraso.ToString('0.0', $inv), $(if ($o.Estado -eq 'parcial') { "  (parcial: $($o.Motivo))" } else { '' })
}
if ($noL.Count) {
    ""
    "=== NO LLENADAS ($($noL.Count)) ==="
    foreach ($o in $noL) { "{0,-14} {1,-18} {2,-5} senal {3}c -> {4}" -f $o.T.ToString('d/M h:mm tt', $inv), $o.Regla, $o.Lado, $o.AskS.ToString('0', $inv), $o.Motivo }
}
""
"Atraso = segundos entre que se leyo el mercado que dio la senal y que la orden habria llegado (lectura + decision + envio)."
"'por atraso' = cuanto subio el ask en ese tiempo; 'por libro' = cuanto de mas por comprar en niveles siguientes. Tope = ask de la senal + 2c."
"Ojo (6/12): el ask de /markets (el que usa la simulacion actual) puede estar viejo varios segundos; el libro (/orderbook) es el precio real. Por eso Zeta REALISTA compra con el libro."
if ($tablaSombra.Count) { ""; "=== SOMBRA LIBRO: las mismas senales decididas con el libro fresco (/orderbook), 1 contrato, aguantar ==="; $tablaSombra }
if ($tablaJar.Count) { ""; "=== SOMBRA JAR: FLIP (lado perdedor 35-45c tras rebote en zona) y LOCK (lider 50-62c), libro real, 1 contrato ==="; $tablaJar }
if ($tablaJak.Count) { ""; "=== SOMBRA JAK: entra al lado a 40-50c (JAK) o 18-25c (JAR SCALP) en el libro real, vende a 75/80/62c o al cierre ==="; $tablaJak }
