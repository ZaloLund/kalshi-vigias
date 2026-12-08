# kalshi_practica.ps1 - Resumen del BOT DE PRACTICA (pedido de Zalo, 1/12). Plata de MENTIRA: nunca compra de verdad.
# Los vigias anotan en registros\practica_compras.csv una "compra" de 1 contrato ($1 si gana) por cada regla que salta
# (1 por ventana, regla y lado), al precio de compra real de ese segundo. Esta tool busca el resultado oficial de cada
# ventana en la API publica de Kalshi y muestra, por regla, cuanto habria ganado o perdido (con y sin comision).
# 3/12 (pedido de Zalo): arriba va el RESULTADO POR DIA (NEAR, BTC, ganado/perdido, banca de $50 y CASH OUT),
# despues SUGERENCIAS (solo con 100+ compras) y VERSIONES A/B (topes de precio, momento y tamano de compra).
# Uso: powershell -ExecutionPolicy Bypass -File tools\kalshi_practica.ps1 [-Dias 1]   (Dias 0 = todo)

param([int]$Dias = 0, [string]$Archivo = "")   # -Archivo solo para pruebas
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$reg = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
$fC = if ($Archivo) { $Archivo } else { Join-Path $reg "practica_compras.csv" }
$fR = Join-Path $reg "practica_resultados.csv"
$BancaInicial = 50.0          # banca de mentira para ver si sube o baja (pedido de Zalo, 3/12)
$MIN_N = 100           # compras necesarias para sugerir algo (vara de Zalo)
if (-not (Test-Path $fC)) { "Todavia no hay compras de practica: los vigias anotan cuando salta una regla."; return }

$compras = @(Import-Csv $fC | ForEach-Object {
    [pscustomobject]@{ T = [datetime]::ParseExact($_.hora, 'yyyy-MM-dd HH:mm:ss', $inv); Moneda = $_.moneda; Ticker = $_.ticker
        Regla = $_.regla; Lado = $_.lado; Precio = [double]::Parse($_.precio_c, $inv); Min = [double]::Parse($_.min_rest, $inv) }
})
$desde = [datetime]::MinValue
if ($Dias -gt 0) { $desde = (Get-Date).Date.AddDays(1 - $Dias); $compras = @($compras | Where-Object { $_.T -ge $desde }) }
if ($compras.Count -eq 0) { "No hay compras de practica en ese periodo."; return }

# Resultados oficiales (guardados para no volver a pedirlos)
$res = @{}
if (Test-Path $fR) { foreach ($r in (Import-Csv $fR)) { $res[$r.ticker] = $r.result } }
function Get-Resultado([string]$tk) {
    if ($res.ContainsKey($tk)) { return $res[$tk] }
    try {
        $mk = (Invoke-RestMethod "https://api.elections.kalshi.com/trade-api/v2/markets/$tk" -Headers @{ 'User-Agent' = 'practica-script' } -TimeoutSec 8).market
        if ($mk.result -in 'yes', 'no') {
            $res[$tk] = $mk.result
            if (-not (Test-Path $fR)) { Add-Content $fR "ticker,result" -Encoding UTF8 }
            Add-Content $fR "$tk,$($mk.result)" -Encoding UTF8
            return $mk.result
        }
    } catch { }
    $null
}
foreach ($tk in ($compras.Ticker | Sort-Object -Unique)) { [void](Get-Resultado $tk) }

# COMISION DE KALSHI (1/12): por contrato = 7% x P x (1-P), redondeado para arriba al centavo (a 50c = 2c, a 90c = 1c).
# Se paga al comprar y al vender antes del cierre; al cierre (resultado oficial) no se paga.
function Comision([double]$precioC) { if ($precioC -le 0 -or $precioC -ge 100) { return 0 }; $q = $precioC / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) / 100 }
$filas = @(foreach ($c in $compras) {
    $r = $res[$c.Ticker]
    $estado = if (-not $r) { 'abierta' } elseif (($r -eq 'yes') -eq ($c.Lado -eq 'Up')) { 'gano' } else { 'perdio' }
    $neto = switch ($estado) { 'gano' { (100 - $c.Precio) / 100 } 'perdio' { -$c.Precio / 100 } default { 0 } }
    $c | Add-Member -NotePropertyName Estado -NotePropertyValue $estado -PassThru | Add-Member -NotePropertyName Neto -NotePropertyValue $neto -PassThru |
        Add-Member -NotePropertyName NetoC -NotePropertyValue $(if ($estado -eq 'abierta') { 0 } else { $neto - (Comision $c.Precio) }) -PassThru
})
$cerradas = @($filas | Where-Object Estado -ne 'abierta')
$plata = { param($v) if ($null -eq $v) { $v = 0 }; "{0}`${1}" -f $(if ($v -ge 0) { '+' } else { '-' }), [Math]::Abs($v).ToString('0.00', $inv) }
function Suma($xs, [string]$prop) { $s = ($xs | Measure-Object $prop -Sum).Sum; if ($null -eq $s) { 0 } else { [double]$s } }

# SCALPING DE PRACTICA: compra con la senal (ask) y vende (bid) segun la version (+5c/-5c/3 min, +10c, +15c)
$sc = @()
$fS = Join-Path $reg "practica_scalp.csv"
if (-not $Archivo -and (Test-Path $fS)) {
    $sc = @(Import-Csv $fS | ForEach-Object {
        $t = [datetime]::ParseExact($_.hora_entrada, 'yyyy-MM-dd HH:mm:ss', $inv)
        $ent = [double]::Parse($_.entrada_c, $inv)
        $sal = if ($_.salida_c) { [double]::Parse($_.salida_c, $inv) } else {
            # se quedo hasta el cierre: vale 100c si gano el lado, 0c si perdio
            $r = Get-Resultado $_.ticker
            if ($r) { if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 } } else { $null }
        }
        # comision: al comprar siempre; al vender solo si vendio antes del cierre (salida_c anotada)
        $com = (Comision $ent) + $(if ($_.salida_c) { Comision $sal } else { 0 })
        [pscustomobject]@{ T = $t; Moneda = $_.moneda; Senal = $_.senal; Neto = $(if ($null -ne $sal) { ($sal - $ent) / 100 } else { $null })
            NetoC = $(if ($null -ne $sal) { ($sal - $ent) / 100 - $com } else { $null }); Seg = [int]$_.segundos }
    })
    $sc = @($sc | Where-Object { $_.T -ge $desde -and $null -ne $_.Neto })
}

# CASH OUT MEDIDO (1/12): ¿vender cuando avisa fue mejor que aguantar hasta el cierre?
$co = @(); $coTodos = @()
$fCO = Join-Path $reg "practica_cashout.csv"
if (-not $Archivo -and (Test-Path $fCO)) {
    $coTodos = @(Import-Csv $fCO | ForEach-Object { $_ | Add-Member -NotePropertyName T -NotePropertyValue ([datetime]::ParseExact($_.hora, 'yyyy-MM-dd HH:mm:ss', $inv)) -PassThru } |
        Where-Object { $_.T -ge $desde })
    $co = @($coTodos | ForEach-Object {
        $r = Get-Resultado $_.ticker
        if ($r) {
            $venta = [double]::Parse($_.venta_c, $inv); $gano = ($r -eq 'yes') -eq ($_.lado -eq 'Up')
            # vender da venta - comision; aguantar da 100 (si gano) o 0. Diferencia = lo que te salvo (+) o te costo (-) vender
            [pscustomobject]@{ T = $_.T; Moneda = $_.moneda; Tipo = $_.tipo; Acerto = -not $gano; Dif = ($venta - $(if ($gano) { 100 } else { 0 })) / 100 - (Comision $venta) }
        }
    })
}

# VEREDICTO (3/12): con 100+ compras, la ganancia promedio por compra +- 2 errores (el margen de la suerte).
#   PROBADA = gana aun con el margen en contra | QUITAR = pierde aun con el margen a favor | DUDA = no se distingue de 0
function Veredicto([double[]]$v) {
    $n = $v.Count
    if ($n -eq 0) { return [pscustomobject]@{ N = 0; Prom = 0; Bajo = 0; Alto = 0; Estado = 'POCOS' } }
    $prom = ($v | Measure-Object -Average).Average
    $sd = if ($n -gt 1) { [Math]::Sqrt((($v | ForEach-Object { ($_ - $prom) * ($_ - $prom) }) | Measure-Object -Sum).Sum / ($n - 1)) } else { 0 }
    $err = 2 * $sd / [Math]::Sqrt($n)
    $estado = if ($n -lt $MIN_N) { 'POCOS' } elseif ($prom - $err -gt 0) { 'PROBADA' } elseif ($prom + $err -lt 0) { 'QUITAR' } else { 'DUDA' }
    [pscustomobject]@{ N = $n; Prom = $prom; Bajo = $prom - $err; Alto = $prom + $err; Estado = $estado }
}

$periodo = if ($Dias -gt 0) { "ultimos $Dias dia(s)" } else { "desde el inicio ($($compras[0].T.ToString('d MMM', $inv)))" }
"=== BOT DE PRACTICA (plata de mentira, 1 contrato por senal) - $periodo ==="
# MODO REALISTA (6/12): una linea con la banca aparte de $40 (detalle: tools\kalshi_realista.ps1)
if (-not $Archivo) { try { & (Join-Path $PSScriptRoot 'kalshi_zeta.ps1') -Dias $Dias -Resumen   # ZETA definitiva (7/12)
& (Join-Path $PSScriptRoot 'kalshi_realista.ps1') -Dias $Dias -Resumen } catch { "REALISTA: no se pudo leer ($($_.Exception.Message))" } }
""
# ---------- RESULTADO POR DIA (3/12) ----------
# Todas las operaciones cerradas: compras al cierre + scalping, CON comision. Banca de $50 que sube o baja con cada una.
$ops = @()
$ops += @($cerradas | ForEach-Object { [pscustomobject]@{ T = $_.T; Moneda = $_.Moneda; NetoC = $_.NetoC } })
$ops += @($sc | ForEach-Object { [pscustomobject]@{ T = $_.T; Moneda = $_.Moneda; NetoC = $_.NetoC } })
$ops = @($ops | Sort-Object T)
if ($ops.Count) {
    "=== RESULTADO POR DIA (compras al cierre + scalping, CON comision; banca de mentira de `$$($BancaInicial.ToString('0', $inv))) ==="
    "{0,-7} {1,8} {2,8} {3,8} | {4,8} {5,8} {6,8} | {7,8} {8,9} {9,16}" -f 'Dia', 'NEAR gan', 'NEAR perd', 'NEAR neto', 'BTC gan', 'BTC perd', 'BTC neto', 'TOTAL', 'Banca', 'CASH OUT avisos'
    $banca = $BancaInicial; $minB = $BancaInicial
    $tot = @{}
    foreach ($d in ($ops | Group-Object { $_.T.Date.ToString('yyyy-MM-dd') } | Sort-Object Name)) {
        $celdas = @()
        foreach ($mo in 'NEAR', 'BTC') {
            $x = @($d.Group | Where-Object Moneda -eq $mo)
            $g = Suma @($x | Where-Object { $_.NetoC -gt 0 }) 'NetoC'; $p = Suma @($x | Where-Object { $_.NetoC -lt 0 }) 'NetoC'
            $celdas += (& $plata $g), (& $plata $p), (& $plata ($g + $p))
            $tot["$mo|g"] += $g; $tot["$mo|p"] += $p
        }
        foreach ($o in $d.Group) { $banca += $o.NetoC; if ($banca -lt $minB) { $minB = $banca } }
        $coDia = @($coTodos | Where-Object { $_.T.Date.ToString('yyyy-MM-dd') -eq $d.Name })
        $coRes = @($co | Where-Object { $_.T.Date.ToString('yyyy-MM-dd') -eq $d.Name })
        $txtCo = if ($coDia.Count) { "{0} ({1})" -f $coDia.Count, (& $plata (Suma $coRes 'Dif')) } else { '0' }
        "{0,-7} {1,8} {2,8} {3,8} | {4,8} {5,8} {6,8} | {7,8} {8,9} {9,16}" -f ([datetime]$d.Name).ToString('d MMM', $inv), $celdas[0], $celdas[1], $celdas[2], $celdas[3], $celdas[4], $celdas[5], (& $plata (Suma $d.Group 'NetoC')), ('$' + $banca.ToString('0.00', $inv)), $txtCo
    }
    $nG = $tot['NEAR|g'] + 0; $nP = $tot['NEAR|p'] + 0; $bG = $tot['BTC|g'] + 0; $bP = $tot['BTC|p'] + 0
    "{0,-7} {1,8} {2,8} {3,8} | {4,8} {5,8} {6,8} | {7,8} {8,9} {9,16}" -f 'TOTAL', (& $plata $nG), (& $plata $nP), (& $plata ($nG + $nP)), (& $plata $bG), (& $plata $bP), (& $plata ($bG + $bP)), (& $plata ($nG + $nP + $bG + $bP)), ('$' + $banca.ToString('0.00', $inv)), ("{0} ({1})" -f $coTodos.Count, (& $plata (Suma $co 'Dif')))
    "Banca: empezo en `$$($BancaInicial.ToString('0.00', $inv)), ahora `$$($banca.ToString('0.00', $inv)) ({0}); el punto mas bajo fue `$$($minB.ToString('0.00', $inv))." -f (& $plata ($banca - $BancaInicial))
    "CASH OUT avisos = cuantas veces el vigia mando vender; entre parentesis, lo que vender dio frente a aguantar al cierre."
    ""
}

# ---------- SUGERENCIAS (3/12, pedido de Zalo: no cambiar solo, sugerir con numeros desde 100 compras) ----------
$ver = @{}
foreach ($g in ($cerradas | Group-Object Moneda, Regla)) { $ver["$($g.Group[0].Moneda)|$($g.Group[0].Regla)"] = Veredicto ([double[]]@($g.Group | ForEach-Object { $_.NetoC })) }
foreach ($g in ($sc | Group-Object Moneda, Senal)) { $ver["$($g.Group[0].Moneda)|$($g.Group[0].Senal) (scalp)"] = Veredicto ([double[]]@($g.Group | ForEach-Object { $_.NetoC })) }
foreach ($g in ($co | Group-Object Moneda, Tipo)) { $ver["$($g.Group[0].Moneda)|CASH OUT $($g.Group[0].Tipo)"] = Veredicto ([double[]]@($g.Group | ForEach-Object { $_.Dif })) }
"=== SUGERENCIAS (solo con $MIN_N+ compras; la decision es de Zalo) ==="
$listas = @($ver.GetEnumerator() | Where-Object { $_.Value.Estado -ne 'POCOS' } | Sort-Object { $_.Value.Prom })
if ($listas.Count -eq 0) {
    "Ninguna regla llego a $MIN_N compras todavia: no hay sugerencias."
} else {
    foreach ($e in $listas) {
        $v = $e.Value; $c = { param($x) "{0}{1}c" -f $(if ($x -ge 0) { '+' } else { '-' }), [Math]::Abs($x * 100).ToString('0.0', $inv) }
        $txt = switch ($v.Estado) {
            'QUITAR' { "SUGIERO QUITARLA o cambiarla: pierde $(& $c $v.Prom) por compra (entre $(& $c $v.Bajo) y $(& $c $v.Alto) con la suerte)" }
            'PROBADA' { "PROBADA: gana $(& $c $v.Prom) por compra (entre $(& $c $v.Bajo) y $(& $c $v.Alto) con la suerte)" }
            default { "TODAVIA NO SE SABE: $(& $c $v.Prom) por compra, pero puede ser suerte (entre $(& $c $v.Bajo) y $(& $c $v.Alto))" }
        }
        "{0,-32} {1,4} compras  {2}" -f ($e.Key -replace '\|', ' '), $v.N, $txt
    }
}
$cerca = @($ver.GetEnumerator() | Where-Object { $_.Value.Estado -eq 'POCOS' } | Sort-Object { $_.Value.N } -Descending | Select-Object -First 5)
if ($cerca.Count) { "Las mas cerca de $MIN_N`: " + (($cerca | ForEach-Object { "{0} {1}" -f ($_.Key -replace '\|', ' '), $_.Value.N }) -join ', ') }
""

foreach ($mo in ($filas.Moneda | Sort-Object -Unique)) {
    $fm = @($filas | Where-Object Moneda -eq $mo)
    "--- $mo (compras al cierre) ---"
    "{0,-18} {1,7} {2,6} {3,8} {4,10} {5,10} {6,12}" -f 'Regla', 'Compras', 'Gano', 'Acierto', 'Precio prom', 'Sin comis.', 'CON COMIS.'
    foreach ($g in ($fm | Group-Object Regla | Sort-Object Name)) {
        $cerr = @($g.Group | Where-Object Estado -ne 'abierta')
        $gan = @($cerr | Where-Object Estado -eq 'gano').Count
        $acierto = if ($cerr.Count) { "{0}%" -f [math]::Round($gan / $cerr.Count * 100) } else { '--' }
        $prom = ($g.Group | Measure-Object Precio -Average).Average
        $ab = @($g.Group | Where-Object Estado -eq 'abierta').Count
        "{0,-18} {1,7} {2,6} {3,8} {4,9}c {5,10} {6,12}{7}" -f $g.Name, $cerr.Count, $gan, $acierto, [math]::Round($prom), (& $plata (Suma $cerr 'Neto')), (& $plata (Suma $cerr 'NetoC')), $(if ($ab) { "  (+$ab abiertas)" } else { '' })
    }
    $cerrT = @($fm | Where-Object Estado -ne 'abierta')
    "TOTAL $mo : {0} sin comisiones, {1} CON comisiones" -f (& $plata (Suma $cerrT 'Neto')), (& $plata (Suma $cerrT 'NetoC'))
    ""
}
if ($sc.Count) {
    "=== SCALPING DE PRACTICA (compra con la senal y vende: base = +5c/-5c/3 min; '+10c' y '+15c' = vender a +-10c o +-15c, hasta 30 s del cierre) ==="
    foreach ($mo in ($sc.Moneda | Sort-Object -Unique)) {
        $fm = @($sc | Where-Object Moneda -eq $mo)
        "--- $mo ---"
        "{0,-22} {1,7} {2,6} {3,8} {4,10} {5,10} {6,12}" -f 'Senal', 'Vueltas', 'Gano', 'Acierto', 'Dura prom', 'Sin comis.', 'CON COMIS.'
        foreach ($g in ($fm | Group-Object Senal | Sort-Object Name)) {
            $gan = @($g.Group | Where-Object { $_.Neto -gt 0 }).Count
            "{0,-22} {1,7} {2,6} {3,7}% {4,9}s {5,10} {6,12}" -f $g.Name, $g.Count, $gan, [math]::Round($gan / $g.Count * 100), [math]::Round(($g.Group | Measure-Object Seg -Average).Average), (& $plata (Suma $g.Group 'Neto')), (& $plata (Suma $g.Group 'NetoC'))
        }
        "TOTAL SCALPING $mo : {0} sin comisiones, {1} CON comisiones" -f (& $plata (Suma $fm 'Neto')), (& $plata (Suma $fm 'NetoC'))
        ""
    }
}

# ---------- VERSIONES A/B (3/12) ----------
# Con las mismas compras al cierre: que habria pasado comprando solo hasta cierto precio, o solo con mas/menos de 5 min.
# Celda = ganancia promedio por compra CON comision (centavos) y cantidad. Para no creerle a la suerte: la mejor version
# se elige con una semana de datos y se confirma con la semana siguiente.
if ($cerradas.Count) {
    $vers = [ordered]@{ 'todas' = { $true }; 'hasta 45c' = { $args[0].Precio -le 45 }; 'hasta 55c' = { $args[0].Precio -le 55 }; 'hasta 65c' = { $args[0].Precio -le 65 }
        '+5 min' = { $args[0].Min -gt 5 }; '5 min o -' = { $args[0].Min -le 5 } }
    "=== VERSIONES A/B (compras al cierre, ganancia promedio por compra CON comision y cantidad) ==="
    "{0,-24}" -f 'Regla' + (($vers.Keys | ForEach-Object { "{0,13}" -f $_ }) -join '')
    foreach ($g in ($cerradas | Group-Object Moneda, Regla | Sort-Object Name)) {
        $linea = "{0,-24}" -f "$($g.Group[0].Moneda) $($g.Group[0].Regla)"
        foreach ($k in $vers.Keys) {
            $f = $vers[$k]; $x = @($g.Group | Where-Object { & $f $_ })
            $linea += "{0,13}" -f $(if ($x.Count) { $p = (Suma $x 'NetoC') / $x.Count * 100; "{0}{1}c ({2})" -f $(if ($p -ge 0) { '+' } else { '-' }), [Math]::Abs($p).ToString('0.0', $inv), $x.Count } else { '--' })
        }
        $linea
    }
    # TAMANO DE COMPRA: misma lista de compras al cierre (todas las reglas), con 3 formas de apostar la banca de $50.
    # Cuando se elija un grupo de reglas PROBADAS, esto se mira solo con esas.
    ""
    "TAMANO DE COMPRA (todas las compras al cierre, en orden, banca de `$$($BancaInicial.ToString('0', $inv))):"
    foreach ($modo in '1 contrato', '2% de la banca', '5% de la banca') {
        $b = $BancaInicial; $mn = $BancaInicial
        foreach ($o in ($cerradas | Sort-Object T)) {
            if ($b -le 0) { break }
            $cant = switch ($modo) { '1 contrato' { 1 } '2% de la banca' { $b * 0.02 / ($o.Precio / 100) } default { $b * 0.05 / ($o.Precio / 100) } }
            $b += $cant * $o.NetoC; if ($b -lt $mn) { $mn = $b }
        }
        "  {0,-16} termina en `${1,7}  ({2})  punto mas bajo `${3}" -f $modo, $b.ToString('0.00', $inv), (& $plata ($b - $BancaInicial)), $mn.ToString('0.00', $inv)
    }
    # CONFIANZA (6/12, OK de Zalo; idea de JAR «go light»): el vigia anota en practica_confianza.csv los puntos de cada
    # compra (0-2: otras reglas que ya compraron ese lado en la ventana + 1 si cuesta <=60c). Se compara «siempre 1
    # contrato» con «1/2/3 contratos segun puntos, y con 0 puntos vende en el CASH OUT si hubo (salida temprana)».
    $fCf = Join-Path $reg "practica_confianza.csv"
    if (-not $Archivo -and (Test-Path $fCf)) {
        $pts = @{}; foreach ($x in (Import-Csv $fCf)) { $pts["$($x.ticker)|$($x.regla)|$($x.lado)"] = [int]$x.puntos }
        $vtaCO = @{}; foreach ($x in $coTodos) { $k = "$($x.ticker)|$($x.tipo)|$($x.lado)"; if (-not $vtaCO.ContainsKey($k)) { $vtaCO[$k] = [double]::Parse($x.venta_c, $inv) } }
        $conP = @($cerradas | Where-Object { $pts.ContainsKey("$($_.Ticker)|$($_.Regla)|$($_.Lado)") } | Sort-Object T)
        if ($conP.Count) {
            ""
            "CONFIANZA (compras con puntaje desde el 6/12: $($conP.Count)):"
            foreach ($p in 0, 1, 2) { $x = @($conP | Where-Object { $pts["$($_.Ticker)|$($_.Regla)|$($_.Lado)"] -eq $p }); if ($x.Count) { "  {0} punto(s): {1,4} compras, {2}c por contrato" -f $p, $x.Count, ((Suma $x 'NetoC') / $x.Count * 100).ToString('+0.0;-0.0', $inv) } }
            foreach ($modo in 'siempre 1 contrato', '1/2/3 por confianza') {
                $b = 0.0; $pico = 0.0; $caida = 0.0; $n = 0
                foreach ($o in $conP) {
                    $k = "$($o.Ticker)|$($o.Regla)|$($o.Lado)"; $q = if ($modo -eq 'siempre 1 contrato') { 1 } else { $pts[$k] + 1 }
                    $v = $o.NetoC
                    if ($modo -ne 'siempre 1 contrato' -and $pts[$k] -eq 0 -and $vtaCO.ContainsKey($k)) { $vt = $vtaCO[$k]; $v = ($vt - $o.Precio) / 100 - (Comision $o.Precio) - (Comision $vt) }
                    $n += $q; $b += $q * $v; if ($b -gt $pico) { $pico = $b }; if ($pico - $b -gt $caida) { $caida = $pico - $b }
                }
                "  {0,-20} {1} con {2} contratos | peor caida -`${3}" -f $modo, (& $plata $b), $n, $caida.ToString('0.00', $inv)
            }
        }
    }
    ""
}

# ESTRATEGIA 6 (1/12): POR HORA. Mismas compras y vueltas, separadas por franja (hora de Los Angeles),
# para ver si alguna regla solo funciona a ciertas horas.
$franja = { param($t) $hh = $t.Hour; if ($hh -lt 6) { '0-6am' } elseif ($hh -lt 12) { '6am-12pm' } elseif ($hh -lt 18) { '12-6pm' } else { '6pm-12am' } }
$todo = @()
$todo += @($cerradas | ForEach-Object { [pscustomobject]@{ Regla = $_.Regla; Fr = (& $franja $_.T); Neto = $_.NetoC } })
$todo += @($sc | ForEach-Object { [pscustomobject]@{ Regla = "$($_.Senal) (scalp)"; Fr = (& $franja $_.T); Neto = $_.NetoC } })
if ($todo.Count) {
    $frs = '0-6am', '6am-12pm', '12-6pm', '6pm-12am'
    "=== POR HORA (NEAR + BTC juntos, resultado CON comisiones en `$ y cantidad) ==="
    "{0,-28} {1,13} {2,13} {3,13} {4,13}" -f 'Regla', $frs[0], $frs[1], $frs[2], $frs[3]
    foreach ($g in ($todo | Group-Object Regla | Sort-Object Name)) {
        $celdas = foreach ($f in $frs) { $x = @($g.Group | Where-Object Fr -eq $f); if ($x.Count) { $n = Suma $x 'Neto'; "{0}{1} ({2})" -f $(if ($n -ge 0) { '+' } else { '-' }), [Math]::Abs($n).ToString('0.00', $inv), $x.Count } else { '--' } }
        "{0,-28} {1,13} {2,13} {3,13} {4,13}" -f $g.Name, $celdas[0], $celdas[1], $celdas[2], $celdas[3]
    }
    ""
}
if ($co.Count) {
    "=== CASH OUT: si vendias cuando aviso vs aguantar hasta el cierre (CON comision) ==="
    "{0,-26} {1,7} {2,9} {3,8} {4,14}" -f 'Aviso', 'Avisos', 'Acerto', '%', 'Vender te dio'
    foreach ($g in ($co | Group-Object { "$($_.Moneda) CASH OUT $($_.Tipo)" } | Sort-Object Name)) {
        $ac = @($g.Group | Where-Object Acerto).Count
        "{0,-26} {1,7} {2,9} {3,7}% {4,14}" -f $g.Name, $g.Count, $ac, [math]::Round($ac / $g.Count * 100), (& $plata (Suma $g.Group 'Dif'))
    }
    "Acerto = el lado que mandaba vender termino PERDIENDO. 'Vender te dio' + = te salvo plata; - = aguantar era mejor."
    ""
}
# STATS PARA LOS VIGIAS (2/12; 3/12 + estado). Siempre desde el inicio (no usa -Dias): por moneda y regla, cuantas veces,
# cuantas gano, precio promedio, neto CON comision y ESTADO (PROBADA / QUITAR / DUDA / POCOS). Los CASH OUT van como
# "CASH OUT <tipo>" con gano = veces que vender salvo plata. Los vigias leen este archivo: suman el % a cada aviso y
# solo mandan al celular las reglas PROBADAS.
if (-not $Archivo -and $Dias -eq 0) {
    try {
        $st = @()
        foreach ($g in ($cerradas | Group-Object Moneda, Regla)) {
            $x = $g.Group; $v = $ver["$($x[0].Moneda)|$($x[0].Regla)"]
            $st += [pscustomobject]@{ moneda = $x[0].Moneda; regla = $x[0].Regla; n = $x.Count; gano = @($x | Where-Object Estado -eq 'gano').Count
                precio_prom = ($x | Measure-Object Precio -Average).Average.ToString('0.0', $inv); neto_c = (Suma $x 'NetoC').ToString('0.00', $inv); estado = $v.Estado }
        }
        foreach ($g in ($co | Group-Object Moneda, Tipo)) {
            $x = $g.Group; $v = $ver["$($x[0].Moneda)|CASH OUT $($x[0].Tipo)"]
            $st += [pscustomobject]@{ moneda = $x[0].Moneda; regla = "CASH OUT $($x[0].Tipo)"; n = $x.Count; gano = @($x | Where-Object { $_.Dif -gt 0 }).Count
                precio_prom = '0.0'; neto_c = (Suma $x 'Dif').ToString('0.00', $inv); estado = $v.Estado }
        }
        $fSt = Join-Path $reg "practica_stats.csv"
        $tmp = "$fSt.tmp"
        $st | Export-Csv $tmp -NoTypeInformation -Encoding UTF8
        Move-Item $tmp $fSt -Force
    } catch { "No se pudo guardar practica_stats.csv: $($_.Exception.Message)" }
}
"Cada compra = 1 contrato: si gana cobra `$1 menos lo que costo; si pierde, pierde lo que costo."
"Comision de Kalshi aprox.: 7% x P x (1-P) por contrato, redondeado al centavo (2c a 50c). Se paga al comprar y al vender."
"Con pocos dias los numeros son ruido: las SUGERENCIAS aparecen recien con $MIN_N+ compras por regla."
