# kalshi_zeta.ps1 - Resumen de ZETA (version definitiva desde el 7/12, tools\zeta.ps1). PLATA DE MENTIRA, banca de $50.
# Muestra banca, aciertos y ganancia neta por regla (meta: medir el «80 %» de JAR/JAK), y la SOMBRA de salidas:
# que hubiera dado vender fijo a 70/75/80c o aguantar siempre, contra lo que decidio Zeta.
param([int]$Dias = 0, [switch]$Resumen)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$raiz = Split-Path $PSScriptRoot -Parent; $reg = Join-Path $raiz 'registros'
$kalshi = 'https://api.elections.kalshi.com/trade-api/v2'; $h = @{ 'User-Agent' = 'vigia-script' }
$D = { param($s) if ($s) { [double]::Parse($s, $inv) } else { 0 } }
$pl = { param($v) '{0}${1}' -f $(if ($v -ge 0) { '+' } else { '-' }), [Math]::Abs($v).ToString('0.00', $inv) }
function ComOrden([int]$n, [double]$c) { if ($n -le 0 -or $c -le 0 -or $c -ge 100) { return 0 }; $q = $c / 100; [Math]::Ceiling(7 * $n * $q * (1 - $q) - 1e-9) / 100 }
$res = @{}; $fr = Join-Path $reg 'practica_resultados.csv'; if (Test-Path $fr) { foreach ($r in (Import-Csv $fr)) { $res[$r.ticker] = $r.result } }
function Resultado([string]$tk) {
    if ($res.ContainsKey($tk)) { return $res[$tk] }
    try { $r = (Invoke-RestMethod "$kalshi/markets/$tk" -Headers $h -TimeoutSec 5).market.result; if ($r -in 'yes', 'no') { $res[$tk] = $r; return $r } } catch { }
    $null
}
$desde = if ($Dias -gt 0) { (Get-Date).Date.AddDays(1 - $Dias) } else { [datetime]::MinValue }
# 7/12 7:04 pm: cambio en Zeta (OK de Zalo): la toma exige bid >= max(70c, entrada + 15c) (10c al final) y las entradas de velas no compran
# arriba de 60c. Lo cerrado antes sale aparte como "(antes del cambio)".
$CAMBIO = [datetime]::ParseExact('2026-12-07 19:04:00', 'yyyy-MM-dd HH:mm:ss', $inv)

$banca = 50.0; $fB = Join-Path $reg 'zeta_banca.csv'
if (Test-Path $fB) { $u = Import-Csv $fB | Select-Object -Last 1; if ($u) { $banca = & $D $u.banca_usd } }
# 8/12 (OK de Zalo): en vivo solo ESTILO ZALO, RECHAZO MECHA e INDECISION (minuto 2-10, light 1/8); banca recargada a $50.
# Lo cerrado antes de la recarga sale como "(antes del 8/12)" y la linea de arriba cuenta solo desde la recarga.
$RECARGA = $null; if (Test-Path $fB) { $rc = Import-Csv $fB | Where-Object que -eq 'recarga 8/12' | Select-Object -First 1; if ($rc) { $RECARGA = [datetime]::ParseExact($rc.hora, 'yyyy-MM-dd HH:mm:ss', $inv) } }
# 9/12: hasta la corrida de las 11:30 am LA (036e68d) las velas de Coinbase llegaban 3-5 min tarde (copia cacheada, sin start/end).
# Todo lo que sale de velas (senales en sombra, ESTILO ZALO, entradas en vivo) se muestra tambien SOLO desde esa hora, para no mezclar.
$VELAS_OK = [datetime]'2026-12-09 11:30'
$abierta = $null; $fA = Join-Path $reg 'zeta_abierta.csv'
if (Test-Path $fA) { $abierta = Import-Csv $fA | Select-Object -First 1 }
$fC = Join-Path $reg 'zeta_cierres.csv'
$rows = @()
$mrC = @{}; $fO0 = Join-Path $reg 'zeta_operaciones.csv'   # minutos que faltaban al comprar (para ver por minuto de la ventana)
$zm = @{}; $fZM0 = Join-Path $reg 'zeta_salida_mecha.csv'; if (Test-Path $fZM0) { foreach ($o in (Import-Csv $fZM0)) { $zm[$o.clave] = & $D $o.mecha_c } }   # 7/12: salida por intentos fallidos
$zp = @{}; $fZP0 = Join-Path $reg 'zeta_salida_parejo.csv'; if (Test-Path $fZP0) { foreach ($o in (Import-Csv $fZP0)) { $zp[$o.clave] = & $D $o.parejo_c } }   # 7/12: parejo al final (JAR 9:15), vender en vez de aguantar
if (Test-Path $fO0) { foreach ($o in (Import-Csv $fO0 | Where-Object accion -eq 'compra')) { $mrC["$($o.hora)|$($o.ticker)"] = & $D $o.min_rest } }
if (Test-Path $fC) {
    $rows = @(Import-Csv $fC | Where-Object { [datetime]::ParseExact($_.hora_cierre, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $n = [int]$_.contratos; $P = & $D $_.entrada_c; $comE = & $D $_.comision_entrada_usd
        $r = Resultado $_.ticker; $fin = if ($r) { if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 } } else { -1 }
        $alt = { param($b) if ($b -gt 0) { $n * ($b - $P) / 100 - $comE - (ComOrden $n $b) } elseif ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null } }
        $hc = [datetime]::ParseExact($_.hora_cierre, 'yyyy-MM-dd HH:mm:ss', $inv); $antes = $hc -lt $CAMBIO
        $antes8 = (-not $RECARGA) -or [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -lt $RECARGA   # por la hora de COMPRA (la fila se escribe al final de la ventana)
        $k0 = ($_.clave.Split('|')[0..1] -join '|'); $tr = if ($mrC.ContainsKey($k0)) { $tq = 15 - $mrC[$k0]; if ($tq -lt 3) { '0-3' } elseif ($tq -lt 7) { '3-7' } elseif ($tq -lt 10) { '7-10' } else { '10+' } } else { '?' }
        [pscustomobject]@{ Tramo = $tr; Nuevo = -not $antes8; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Regla = $_.regla + $(if ($antes) { ' (antes del 7/12)' } elseif ($antes8) { ' (antes del 8/12)' } else { '' }); N = $n; P = $P; Neto = (& $D $_.neto_usd); Motivo = $_.motivo_salida
            B70 = (& $D $_.b70_c); B75 = (& $D $_.b75_c); B80 = (& $D $_.b80_c)
            F70 = (& $alt (& $D $_.b70_c)); F75 = (& $alt (& $D $_.b75_c)); F80 = (& $alt (& $D $_.b80_c)); FP = $(if ($zp.ContainsKey($_.clave)) { & $alt $zp[$_.clave] } else { & $D $_.neto_usd }); FM = $(if ($zm.ContainsKey($_.clave)) { & $alt $zm[$_.clave] } elseif ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null }); Agu = $(if ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null }) }
    })
}
$nue = @($rows | Where-Object Nuevo)
$tot = ($nue | Measure-Object Neto -Sum).Sum; if (-not $tot) { $tot = 0 }
$ac = @($nue | Where-Object { $_.Neto -gt 0 }).Count
$desdeTxt = if ($RECARGA) { 'recargada a $50 el ' + $RECARGA.ToString('d/M HH:mm', $inv) } else { 'recarga del 8/12 pendiente (la hace la primera vuelta sin compra abierta)' }
$linea = "ZETA (BTC 15 min, banca de mentira {5}): banca `${0} | desde la recarga {1} operaciones, aciertos {2} | neto {3}{4}" -f $banca.ToString('0.00', $inv), $nue.Count, $(if ($nue.Count) { "$([Math]::Round($ac / $nue.Count * 100))%" } else { '-' }), (& $pl $tot), $(if ($abierta) { " | abierta: $($abierta.regla) $($abierta.lado) $($abierta.contratos) a $($abierta.entrada_c)c" } else { '' }), $desdeTxt
if ($Resumen) { $linea; return }
"=== ZETA: compra y vende con el libro real, valor justo del spot y salida decidida en cada vuelta (plata de MENTIRA) ==="
$linea
if (-not $rows.Count) { "Todavia sin operaciones cerradas." }
""
foreach ($g in ($rows | Group-Object Regla | Sort-Object Name)) {
    $x = @($g.Group); $ctr = ($x | Measure-Object N -Sum).Sum
    $sum = { param($k) $v = @($x | Where-Object { $null -ne $_.$k }); if ($v.Count) { & $pl (($v | Measure-Object $k -Sum).Sum) } else { '-' } }
    "{0,-10} {1,3} oper. | aciertos {2,3}% | neto {3} ({4}c por contrato) | el bid llego a 70c: {5}%, 75c: {6}%, 80c: {7}%" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object { $_.Neto -gt 0 }).Count / $x.Count * 100), (& $pl (($x | Measure-Object Neto -Sum).Sum)), ((($x | Measure-Object Neto -Sum).Sum / $ctr * 100).ToString('+0.0;-0.0', $inv)), [Math]::Round(@($x | Where-Object { $_.B70 -gt 0 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.B75 -gt 0 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.B80 -gt 0 }).Count / $x.Count * 100)
    "           salidas en sombra (mismas compras): Zeta {0} | fijo 70c {1} | fijo 75c {2} | fijo 80c {3} | aguantar siempre {4} | intentos fallidos {5} | Zeta + parejo al final {6}" -f (& $pl (($x | Measure-Object Neto -Sum).Sum)), (& $sum 'F70'), (& $sum 'F75'), (& $sum 'F80'), (& $sum 'Agu'), (& $sum 'FM'), (& $sum 'FP')
}
""
"Por minuto de la ventana al comprar (JAR espera unos minutos antes de entrar):"
foreach ($tq in '0-3', '3-7', '7-10', '10+') { $x = @($rows | Where-Object Tramo -eq $tq); if ($x.Count) { "  min {0,-5} {1,3} oper. | aciertos {2,3}% | neto {3}" -f $tq, $x.Count, [Math]::Round(@($x | Where-Object { $_.Neto -gt 0 }).Count / $x.Count * 100), (& $pl (($x | Measure-Object Neto -Sum).Sum)) } }
""
"Por que vendio:"
$rows | Group-Object Motivo | Sort-Object Count -Descending | ForEach-Object { "  {0,3} x {1}: neto {2}" -f $_.Count, $_.Name, (& $pl (($_.Group | Measure-Object Neto -Sum).Sum)) }
$fO = Join-Path $reg 'zeta_operaciones.csv'
if (Test-Path $fO) { $cp = @(Import-Csv $fO | Where-Object accion -eq 'compra'); if ($cp.Count) { "Atraso medido de Kalshi vs spot al comprar: {0} s en promedio" -f ((($cp | ForEach-Object { & $D $_.atraso_s }) | Measure-Object -Average).Average).ToString('0.0', $inv) } }

# SALIDAS EN SOMBRA (7/12): entrada de mentira a 40-48c (la primera vez por lado y ventana), libro real cada ~1 s.
# Cada forma de salir sola o combinada (gana la que salta primero); si no salto ninguna, aguanta al cierre. Por contrato.
$fS = Join-Path $reg 'sombra_salidas.csv'
if (Test-Path $fS) {
    $formas = [ordered]@{ 'aguantar' = @(); 'fijo 75' = @('f75'); 'stop 30' = @('s30'); 'stop 25' = @('s25'); 'zona rota' = @('zona'); 'trailing 65/-10' = @('trail')
        '75 + stop 30' = @('f75', 's30'); '75 + zona rota' = @('f75', 'zona'); '75 + trailing' = @('f75', 'trail'); 'trailing + zona rota' = @('trail', 'zona') }
    # 7/12: + salida cuando aparece una senal de vela contraria (sombra_salidas_vela.csv)
    $ssv = @{}; $fSSV = Join-Path $reg 'sombra_salidas_vela.csv'; if (Test-Path $fSSV) { foreach ($x in (Import-Csv $fSSV)) { $ssv[$x.clave] = $x } }
    $formas['vela contraria'] = @('vela'); $formas['75 + vela contraria'] = @('f75', 'vela')
    $formas['intentos fallidos'] = @('mecha'); $formas['75 + intentos fallidos'] = @('f75', 'mecha')
    $ssm = @{}; $fSSM = Join-Path $reg 'sombra_salidas_mecha.csv'; if (Test-Path $fSSM) { foreach ($x in (Import-Csv $fSSM)) { $ssm[$x.clave] = $x } }
    $ss = @(Import-Csv $fS | Where-Object { [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Resultado $_.ticker; if (-not $r) { return }
        $x = $ssv[$_.clave]; $_ | Add-Member vela_c $(if ($x) { $x.contra_c } else { '' }) -Force; $_ | Add-Member vela_s $(if ($x) { $x.contra_s } else { '' }) -Force
        $y = $ssm[$_.clave]; $_ | Add-Member mecha_c $(if ($y) { $y.mecha_c } else { '' }) -Force; $_ | Add-Member mecha_s $(if ($y) { $y.mecha_s } else { '' }) -Force
        $P = & $D $_.entrada_c; $fin = if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 }
        $q = $P / 100; $comE = [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9)   # centavos, 1 contrato
        $o = [ordered]@{ Hora = $_.clave.Split('|')[0] }
        foreach ($fN in $formas.Keys) {
            $pri = $null; foreach ($k in $formas[$fN]) { if ($_."${k}_c" -ne '') { $sk = & $D $_."${k}_s"; if ($null -eq $pri -or $sk -lt $pri[0]) { $pri = @($sk, (& $D $_."${k}_c")) } } }
            $o[$fN] = if ($pri) { $q2 = $pri[1] / 100; $pri[1] - $P - $comE - [Math]::Ceiling(7 * $q2 * (1 - $q2) - 1e-9) } else { $fin - $P - $comE }
        }
        [pscustomobject]$o
    } | Sort-Object Hora)
    if ($ss.Count) {
        ""; "=== SALIDAS EN SOMBRA: entrada a 40-48c en el libro real, {0} entradas (c por contrato; mitades = primera y segunda mitad en el tiempo) ===" -f $ss.Count
        $m1 = @($ss | Select-Object -First ([int]($ss.Count / 2))); $m2 = @($ss | Select-Object -Skip ([int]($ss.Count / 2)))
        foreach ($fN in $formas.Keys) {
            $av = { param($z) if ($z.Count) { (($z | Measure-Object $fN -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' } else { '-' } }
            "{0,-22} {1,8} | mitad 1 {2,8} | mitad 2 {3,8}" -f $fN, (& $av $ss), (& $av $m1), (& $av $m2)
        }
        if ($ss.Count -lt 100) { "(faltan $(100 - $ss.Count) entradas para un veredicto)" }
    }
}

# SENALES DE VELAS EN SOMBRA (7/12, las que practico Zalo): volumen que se cansa, rechazo con mecha, vela de indecision.
# Cada senal = entrada de mentira al ask real del lado que marca. Por contrato, con comisiones: aguantar al cierre, vender fijo
# a 75c, o vender cuando aparece una senal contraria (si no aparece, aguanta). Veredicto con 100 entradas por senal.
$fV = Join-Path $reg 'sombra_velas.csv'
if (Test-Path $fV) {
    $sz = @{}; $fSZ0 = Join-Path $reg 'sombra_subidon_zona.csv'; if (Test-Path $fSZ0) { foreach ($o in (Import-Csv $fSZ0)) { $sz[$o.clave] = & $D $o.zona_c } }   # 7/12: zona rota del SUBIDON EN EL PISO
    $Cc = { param($c) $q = $c / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) }
    $filas = @(Get-Content $fV -Encoding UTF8 | Select-Object -Skip 1 | Where-Object { $_ } | ForEach-Object { $x = $_.Split(','); if ($x.Count -gt 13) { $x = @($x[0..3]) + @(($x[4..($x.Count - 9)] -join ';')) + @($x[($x.Count - 8)..($x.Count - 1)]) }; $x -join ',' })   # 7/12: filas viejas con coma en el detalle
    $vv = @($filas | ConvertFrom-Csv -Header clave,ticker,senal,lado,detalle,ask_c,min_rest,justo_c,max_bid_c,f75_c,f75_s,contra_c,contra_s | Where-Object { $_.senal -ne 'PRUEBA' -and ($_.senal -like 'ADELANTO*' -or $_.senal -like 'APERTURA*' -or $_.senal -like 'COMPRESION*' -or $_.senal -eq 'ROCKET + DIP (en el dip)' -or [double]::Parse($_.ask_c, $inv) -le 60) -and [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Resultado $_.ticker; if (-not $r) { return }
        $P = & $D $_.ask_c; $fin = if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 }; $comE = & $Cc $P
        $agu = $fin - $P - $comE
        $f75 = if ($_.f75_c) { $b = & $D $_.f75_c; $b - $P - $comE - (& $Cc $b) } else { $agu }
        $con = if ($_.contra_c) { $b = & $D $_.contra_c; $b - $P - $comE - $(if ($b -gt 0) { & $Cc $b } else { 0 }) } else { $agu }
        $tr = $($tq = 15 - (& $D $_.min_rest); if ($tq -lt 3) { '0-3' } elseif ($tq -lt 7) { '3-7' } elseif ($tq -lt 10) { '7-10' } else { '10+' })
        $mxb = & $D $_.max_bid_c; $fx = { param($t) if ($mxb -ge $t) { $t - $P - $comE - (& $Cc $t) } else { $agu } }
        $zr = if ($sz.ContainsKey($_.clave)) { $b = $sz[$_.clave]; $b - $P - $comE - $(if ($b -gt 0) { & $Cc $b } else { 0 }) } else { $agu }
        [pscustomobject]@{ S = $_.senal; Lado = $_.lado; P = $P; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Mx = $mxb; F70 = (& $fx 70); F90 = (& $fx 90); Zr = $zr; Tramo = $tr; Gana = ($fin -eq 100); Llego75 = [bool]$_.f75_c; Agu = $agu; F75 = $f75; Con = $con }
    })
    if ($vv.Count) {
        ""; "=== SENALES DE VELAS EN SOMBRA (Zalo): {0} entradas al libro real (c por contrato, con comisiones) ===" -f $vv.Count
        $avg = { param($z, $k) (($z | Measure-Object $k -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' }
        foreach ($g in ($vv | Group-Object S | Sort-Object Name)) {
            $x = @($g.Group)
            "{0,-28} n={1,3} | ask prom {2,4}c | gana al cierre {3,3}% | llega a 75c {4,3}% | aguantar {5,7} | fijo 75 {6,7} | vende con vela contraria {7,7}" -f $g.Name, $x.Count, (($x | Measure-Object P -Average).Average).ToString('0', $inv), [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object Llego75).Count / $x.Count * 100), (& $avg $x 'Agu'), (& $avg $x 'F75'), (& $avg $x 'Con')
        }
        $xo = @($vv | Where-Object { $_.Hora -ge $VELAS_OK })
        "Solo con velas al dia (desde el {0}; antes llegaban 3-5 min tarde): {1} entradas" -f $VELAS_OK.ToString('d/M h:mm tt', $inv), $xo.Count
        foreach ($g in ($xo | Group-Object S | Sort-Object Name)) { $x = @($g.Group); "  {0,-28} n={1,3} | gana al cierre {2,3}% | llega a 75c {3,3}% | aguantar {4,7} | fijo 75 {5,7} | vela contraria {6,7}" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object Llego75).Count / $x.Count * 100), (& $avg $x 'Agu'), (& $avg $x 'F75'), (& $avg $x 'Con') }
        # SUBIDON EN EL PISO (practica de Zalo 10:30): salidas de la idea (vender a 70, 75 o 90, aguantar, o cuando se rompe el piso)
        $x = @($vv | Where-Object { $_.S -like 'SUBIDON EN EL PISO*' })
        if ($x.Count) { "  SUBIDON EN EL PISO: llega a 70c {0}%, 75c {1}%, 90c {2}% | fijo 70 {3} | fijo 75 {4} | fijo 90 {5} | aguantar {6} | zona rota {7}" -f [Math]::Round(@($x | Where-Object { $_.Mx -ge 70 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.Mx -ge 75 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.Mx -ge 90 }).Count / $x.Count * 100), (& $avg $x 'F70'), (& $avg $x 'F75'), (& $avg $x 'F90'), (& $avg $x 'Agu'), (& $avg $x 'Zr') }
        $faltan = @($vv | Group-Object S | Where-Object { $_.Count -lt 100 }); if ($faltan.Count) { "(veredicto con 100 por senal: " + (($faltan | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', ') + ")" }
        # 7/12 (dato del Discord: JAR «nunca hace la call tan temprano, espera a ver un poco»): las mismas entradas segun el minuto de la ventana
        "Segun el minuto de la ventana en que salio la senal (todas las senales juntas; la regla de JAR es esperar unos minutos):"
        foreach ($tq in '0-3', '3-7', '7-10', '10+') { $x = @($vv | Where-Object Tramo -eq $tq); if ($x.Count) { "  min {0,-5} n={1,3} | gana al cierre {2,3}% | llega a 75c {3,3}% | aguantar {4,7} | fijo 75 {5,7} | vela contraria {6,7}" -f $tq, $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object Llego75).Count / $x.Count * 100), (& $avg $x 'Agu'), (& $avg $x 'F75'), (& $avg $x 'Con') } }
    }
    $fVV = Join-Path $reg 'sombra_velas_ventanas.csv'
    if (Test-Path $fVV) { $w = @(Import-Csv $fVV); if ($w.Count) { "Ventanas sin ninguna senal (Zalo: 'sin good entry no se juega'): {0} de {1}" -f @($w | Where-Object { [int]$_.senales -eq 0 }).Count, $w.Count } }
}

# FAVORITO EN SOMBRA (7/12, caso de JAR 7:21): DIP FAVORITO (el lado ganador se abarata respecto de su maximo de 2 min) y
# ADELANTO FAVORITO (libro 5c+ abajo del valor justo). Por contrato, con comisiones: aguantar, vender a entrada + 10c,
# vender a 90c, o vender apenas el bid paga lo mismo que aguantar (lo que hizo JAR). Si la salida no llego, aguanta.
$fF = Join-Path $reg 'sombra_favorito.csv'
if (Test-Path $fF) {
    $Cc = { param($c) $q = $c / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) }
    $ff = @(Import-Csv $fF | Where-Object { [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Resultado $_.ticker; if (-not $r) { return }
        $P = & $D $_.ask_c; $fin = if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 }; $comE = & $Cc $P; $agu = $fin - $P - $comE
        $sal = { param($c) if ($c) { $b = & $D $c; $b - $P - $comE - (& $Cc $b) } else { $agu } }
        [pscustomobject]@{ S = $_.senal; P = $P; Gana = ($fin -eq 100); Vende = [bool]($_.g10_c -or $_.bj_c); Agu = $agu; G10 = (& $sal $_.g10_c); B90 = (& $sal $_.b90_c); BJ = (& $sal $_.bj_c) }
    })
    if ($ff.Count) {
        ""; "=== FAVORITO EN SOMBRA (caso JAR 7:21): {0} entradas del lado favorito (c por contrato, con comisiones) ===" -f $ff.Count
        $avg = { param($z, $k) (($z | Measure-Object $k -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' }
        foreach ($g in ($ff | Group-Object S | Sort-Object Name)) {
            $x = @($g.Group)
            "{0,-21} n={1,3} | ask prom {2,3}c | gana al cierre {3,3}% | aguantar {4,7} | entrada+10 {5,7} | a 90c {6,7} | cuando el bid paga lo justo {7,7}" -f $g.Name, $x.Count, (($x | Measure-Object P -Average).Average).ToString('0', $inv), [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), (& $avg $x 'Agu'), (& $avg $x 'G10'), (& $avg $x 'B90'), (& $avg $x 'BJ')
        }
        # Re-entradas en la misma ventana (caso JAR 8:30-8:45): 2.a, 3.a y 4.a por separado, tamano light = 1/8 de la banca.
        $re = @($ff | Where-Object { $_.S -match '#\d$' })
        if ($re.Count) {
            "Re-entradas (despues de vender, tamano light 1/8 de la banca = `${0}):" -f ($banca / 8).ToString('0.00', $inv)
            foreach ($g in ($re | Group-Object { "re-entrada " + $_.S.Substring($_.S.Length - 2) } | Sort-Object Name)) {
                $x = @($g.Group); $usd = ($x | ForEach-Object { [Math]::Floor($banca / 8 / ($_.P / 100)) * $_.BJ / 100 } | Measure-Object -Sum).Sum
                "  {0}: n={1,3} | vendio con ganancia {2,3}% | gana al cierre {3,3}% | neto vendiendo a lo justo {4} por contrato, `${5} en total (light)" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object Vende).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), (& $avg $x 'BJ'), $usd.ToString('+0.00;-0.00', $inv)
            }
        }
        $faltan = @($ff | Group-Object S | Where-Object { $_.Count -lt 100 }); if ($faltan.Count) { "(veredicto con 100: " + (($faltan | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', ') + ")" }
    }
}

# ESTILO ZALO EN SOMBRA (7/12, practica de Zalo 10:30-11:30 pm): entra en el subidon o en un salto a favor, cobra en el primer
# salto (75c+ y entrada+15), corta rapido (13c abajo o vela fuerte en contra) y puede dar vuelta al otro lado en la misma ventana.
# Tamano light = 1/8 de la banca de Zeta. Por compra, con comisiones de entrada y de salida. Veredicto con 100.
$fEZ = Join-Path $reg 'estilo_zalo.csv'
if (Test-Path $fEZ) {
    $Cc = { param($c) $q = $c / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) }
    $ezv = @{}; $fEZV0 = Join-Path $reg 'estilo_zalo_variantes.csv'; if (Test-Path $fEZV0) { foreach ($o in (Import-Csv $fEZV0)) { $ezv[$o.clave] = $o } }   # 9/12: variantes del corte
    $ez = @(Import-Csv $fEZ | Where-Object { [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $P = & $D $_.ask_c; $comE = & $Cc $P
        if ($_.salida_c) { $b = & $D $_.salida_c; $c = $b - $P - $comE - $(if ($b -gt 0) { & $Cc $b } else { 0 }) }
        else { $r = Resultado $_.ticker; if (-not $r) { return }; $c = $(if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 }) - $P - $comE }
        $rr = Resultado $_.ticker; $agu = if ($rr) { $(if (($rr -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 }) - $P - $comE } else { $null }
        $vr = $ezv[$_.clave]; $alt = { param($x) if ($x) { $bb = & $D $x; $bb - $P - $comE - $(if ($bb -gt 0) { & $Cc $bb } else { 0 }) } else { $agu } }
        $n = [Math]::Floor($banca / 8 / ($P / 100))
        [pscustomobject]@{ P = $P; Tipo = $_.tipo; Agu = $agu; V20 = $(if ($vr) { & $alt $vr.corte20_c }); VZ = $(if ($vr) { & $alt $vr.zona_c }); VV = $(if ($vr) { & $alt $vr.vela_c }); TieneV = [bool]$vr; Motivo = $_.motivo; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); C = $c; Usd = $n * $c / 100 }
    })
    if ($ez.Count) {
        $g = @($ez | Where-Object { $_.C -gt 0 }); $p = @($ez | Where-Object { $_.C -le 0 })
        $pr = { param($z) if ($z.Count) { (($z | Measure-Object C -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' } else { '-' } }
        ""; "=== ESTILO ZALO EN SOMBRA (subidon/salto + cash rapido + corte + flip, light 1/8 = `${0}) ===" -f ($banca / 8).ToString('0.00', $inv)
        "{0} compras | ganadas {1} ({2}%) | cortadas o perdidas {3} | promedio ganado {4} vs perdido {5} | neto {6} por compra, {7} en total" -f $ez.Count, $g.Count, [Math]::Round($g.Count / $ez.Count * 100), $p.Count, (& $pr $g), (& $pr $p), (& $pr $ez), (& $pl (($ez | Measure-Object Usd -Sum).Sum))
        foreach ($k in 'Tipo', 'Motivo') {
            foreach ($gr in ($ez | Group-Object $k | Sort-Object Name)) { $x = @($gr.Group); "  {0,-28} n={1,3} | ganadas {2,3}% | promedio {3,7} | neto {4}" -f $gr.Name, $x.Count, [Math]::Round(@($x | Where-Object { $_.C -gt 0 }).Count / $x.Count * 100), (& $pr $x), (& $pl (($x | Measure-Object Usd -Sum).Sum)) }
        }
        $xv = @($ez | Where-Object { $_.TieneV -and $null -ne $_.Agu })
        if ($xv.Count) { "  variantes del corte (mismas {0} compras, c por compra): actual {1} | corte 20 {2} | sin corte, zona rota {3} | solo vela en contra {4} | aguantar siempre {5}" -f $xv.Count, (& $pr $xv), (($xv | Measure-Object V20 -Average).Average).ToString('+0.0;-0.0', $inv), (($xv | Measure-Object VZ -Average).Average).ToString('+0.0;-0.0', $inv), (($xv | Measure-Object VV -Average).Average).ToString('+0.0;-0.0', $inv), (($xv | Measure-Object Agu -Average).Average).ToString('+0.0;-0.0', $inv) }
        $xo = @($ez | Where-Object { $_.Hora -ge $VELAS_OK }); $go = @($xo | Where-Object { $_.C -gt 0 })
        "  solo con velas al dia (desde el {0}): {1} compras | ganadas {2} | promedio {3} | neto {4}" -f $VELAS_OK.ToString('d/M h:mm tt', $inv), $xo.Count, $go.Count, (& $pr $xo), $(if ($xo.Count) { & $pl (($xo | Measure-Object Usd -Sum).Sum) } else { '-' })
        if ($ez.Count -lt 100) { "(veredicto con 100: van $($ez.Count))" }
    }
}

# VENTANAS DE LA FED (8/12, idea de los TikToks): la decision de tasas mueve BTC distinto. Esas ventanas se miran aparte
# (siguen contando en los totales de arriba). Hora de Los Angeles; el anuncio del 9/12 es ~11 am (a confirmar).
$FED = @(@{ Nombre = 'Fed 9/12'; Ini = [datetime]'2026-12-09 10:45'; Fin = [datetime]'2026-12-09 12:15' })
$enFed = { param($t) foreach ($e in $FED) { if ($t -ge $e.Ini -and $t -lt $e.Fin) { return $e.Nombre } }; $null }
$fv1 = @($vv | Where-Object { & $enFed $_.Hora }); $fv2 = @($ez | Where-Object { & $enFed $_.Hora }); $fv3 = @($rows | Where-Object { & $enFed $_.Hora })
if ($fv1.Count -or $fv2.Count -or $fv3.Count) {
    ""; "=== VENTANAS DE LA FED (" + (($FED | ForEach-Object { "$($_.Nombre) $($_.Ini.ToString('HH:mm'))-$($_.Fin.ToString('HH:mm'))" }) -join ', ') + "): aparte, tambien cuentan arriba ==="
    if ($fv1.Count) { "  senales de velas: n={0} | gana al cierre {1}% | aguantar {2} | fijo 75 {3}" -f $fv1.Count, [Math]::Round(@($fv1 | Where-Object Gana).Count / $fv1.Count * 100), (& $avg $fv1 'Agu'), (& $avg $fv1 'F75') }
    if ($fv2.Count) { "  estilo Zalo (sombra): n={0} | ganadas {1}% | promedio {2}c" -f $fv2.Count, [Math]::Round(@($fv2 | Where-Object { $_.C -gt 0 }).Count / $fv2.Count * 100), (($fv2 | Measure-Object C -Average).Average).ToString('+0.0;-0.0', $inv) }
    if ($fv3.Count) { "  Zeta en vivo: {0} operaciones | aciertos {1}% | neto {2}" -f $fv3.Count, [Math]::Round(@($fv3 | Where-Object { $_.Neto -gt 0 }).Count / $fv3.Count * 100), (& $pl (($fv3 | Measure-Object Neto -Sum).Sum)) }
}

# RIESGO DE RUINA (8/12, idea de los TikToks; con 1/4 la banca se vacio): Monte Carlo de la banca de $50 con las compras reales
# de cada estrategia (se sortean con reposicion). Por compra se arriesga una fraccion fija de la banca; ruina = banca < $5.
# Ganancia por $ arriesgado de cada compra = neto en c por contrato / precio de entrada. 2000 corridas de 100 compras.
if (-not ('ZetaRuina' -as [type])) {
    Add-Type -TypeDefinition @'
public static class ZetaRuina {
    public static double[] Correr(double[] r, double f, int compras, int corridas, int semilla) {
        var rnd = new System.Random(semilla); int ruina = 0; var fin = new double[corridas];
        for (int k = 0; k < corridas; k++) {
            double b = 50;
            for (int i = 0; i < compras; i++) { b += b * f * r[rnd.Next(r.Length)]; if (b < 5) { ruina++; break; } }
            fin[k] = b;
        }
        System.Array.Sort(fin);
        return new double[] { (double)ruina / corridas, fin[corridas / 2] };
    }
}
'@
}
$sets = [ordered]@{}
foreach ($g in ($rows | Group-Object { ($_.Regla -replace ' \(antes del .*\)$', '') -replace ' (floja|fuerte)$', '' })) { $x = @($g.Group | Where-Object { $_.P -gt 0 -and $_.N -gt 0 }); if ($x.Count -ge 5) { $sets["Zeta: $($g.Name)"] = [double[]]@($x | ForEach-Object { $_.Neto / ($_.N * $_.P / 100) }) } }
foreach ($g in ($vv | Group-Object S)) { $x = @($g.Group | Where-Object { $_.P -gt 0 }); if ($x.Count -ge 5) { $sets["vela: $($g.Name) (aguantar)"] = [double[]]@($x | ForEach-Object { $_.Agu / $_.P }) } }
if ($ez.Count -ge 5) { $sets['ESTILO ZALO (sombra)'] = [double[]]@($ez | ForEach-Object { $_.C / $_.P }) }
if ($sets.Count) {
    ""; "=== RIESGO DE RUINA: banca `$50, 100 compras, 2000 corridas; ruina = menos de `$5 (muestras chicas: orientativo) ==="
    "{0,-46} {1,4} | {2,-22} | {3,-22} | {4,-22}" -f 'estrategia', 'n', 'arriesga 1/4', 'arriesga 1/8', 'arriesga 1/16'
    foreach ($k in $sets.Keys) {
        $r = $sets[$k]; $c = foreach ($f in 0.25, 0.125, 0.0625) { $o = [ZetaRuina]::Correr($r, $f, 100, 2000, 7); "ruina {0,3}% mediana `${1,6}" -f [Math]::Round($o[0] * 100), $o[1].ToString('0', $inv) }
        "{0,-46} {1,4} | {2,-22} | {3,-22} | {4,-22}" -f $k, $r.Count, $c[0], $c[1], $c[2]
    }
}

# TERMOMETRO DE KAISER (8/12, pedido de Zalo: que Kaiser le pase senales a Zeta). Kaiser anota cada minuto su termometro de
# Solana/memecoins en el repo publico ZaloLund/kaiser, rama termometro (termometro/termometro_kaiser.csv, push cada ~15 min: hora_utc, termometro 0-100, estado
# frio/tibio/caliente...). Solo en sombra: se busca el termometro del minuto de cada compra y se comparan aciertos y neto
# segun frio, tibio o caliente. Si el archivo todavia no existe, esta seccion no sale.
$tm = @{}
try {
    $txt = if ($env:KAISER_TERMO) { Get-Content $env:KAISER_TERMO -Raw } else { (Invoke-WebRequest 'https://raw.githubusercontent.com/ZaloLund/kaiser/termometro/termometro/termometro_kaiser.csv' -UseBasicParsing -TimeoutSec 10 -Headers @{ 'User-Agent' = 'vigia-script' }).Content }   # KAISER_TERMO: archivo local para probar
    foreach ($o in ($txt | ConvertFrom-Csv)) {
        $est = if ($o.estado) { $o.estado } elseif ($o.termometro) { $t0 = & $D $o.termometro; if ($t0 -lt 34) { 'frio' } elseif ($t0 -lt 67) { 'tibio' } else { 'caliente' } } else { $null }
        if ($est) { $tm[([datetime]::Parse($o.hora_utc, $inv, [Globalization.DateTimeStyles]::AdjustToUniversal)).ToString('yyyy-MM-dd HH:mm')] = $est }
    }
} catch { }
if ($tm.Count) {
    $tzLA = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
    $estDe = { param($h) $u = [TimeZoneInfo]::ConvertTimeToUtc([datetime]::SpecifyKind($h, 'Unspecified'), $tzLA); foreach ($m in 0, 1, 2) { $k = $u.AddMinutes(-$m).ToString('yyyy-MM-dd HH:mm'); if ($tm.ContainsKey($k)) { return $tm[$k] } }; 'sin dato' }
    ""; "=== TERMOMETRO DE KAISER (Solana/memecoins) como filtro, en sombra: {0} minutos con dato ===" -f $tm.Count
    $grupos = [ordered]@{ 'ESTILO ZALO (sombra)' = @($ez | ForEach-Object { [pscustomobject]@{ H = $_.Hora; Gana = ($_.C -gt 0); C = $_.C } })
        'senales de velas (aguantar)' = @($vv | ForEach-Object { [pscustomobject]@{ H = $_.Hora; Gana = $_.Gana; C = $_.Agu } })
        'Zeta en vivo desde la recarga' = @($nue | ForEach-Object { [pscustomobject]@{ H = $_.Hora; Gana = ($_.Neto -gt 0); C = $_.Neto / [Math]::Max(1, $_.N) * 100 } }) }
    foreach ($k in $grupos.Keys) {
        $x = @($grupos[$k] | ForEach-Object { $_ | Add-Member -Force Est (& $estDe $_.H) -PassThru } | Where-Object { $_.Est -ne 'sin dato' })
        if (-not $x.Count) { continue }
        "  {0}:" -f $k
        foreach ($g in ($x | Group-Object Est | Sort-Object Name)) { $y = @($g.Group); "    {0,-9} n={1,3} | ganadas {2,3}% | promedio {3}c por contrato" -f $g.Name, $y.Count, [Math]::Round(@($y | Where-Object Gana).Count / $y.Count * 100), (($y | Measure-Object C -Average).Average).ToString('+0.0;-0.0', $inv) }
    }
}

# SUGERENCIA KAISER (8/12, idea de Zalo: Kaiser como ANALISTA DE BTC). Kaiser lee el grafico (velas 1m/5m/15m/1h, estructura,
# zonas, volumen, FVG, rango de apertura, noticias) y deja una sugerencia por minuto en ZaloLund/kaiser, rama termometro,
# termometro/sugerencia_btc.csv (hora_utc, sugerencia Up/Down/esperar, confianza 0-100, motivo, btc_precio, ticker).
# Se mide en sombra REPRODUCIENDO cada sugerencia con el libro real que Zeta guarda cada ~1 s (registros/logs/*_zeta.csv):
# en cada ventana entra con la primera sugerencia Up/Down (al ask real de ese minuto, 3+ min al cierre); si la sugerencia da
# vuelta, entra del otro lado (hasta 4 por ventana). Salidas: aguantar, cash a 75, ESTILO ZALO (cash >= max(75, entrada+15),
# corte 13c abajo). Por contrato, con comisiones. Veredicto con 100.
$sg = @()
try {
    $fSugL = Join-Path $reg 'sugerencia_btc.csv'   # si el analista de Kaiser corre dentro de la corrida de Zeta, escribe aca
    $txt = if ($env:KAISER_SUG) { Get-Content $env:KAISER_SUG -Raw } elseif (Test-Path $fSugL) { Get-Content $fSugL -Raw } else { (Invoke-WebRequest 'https://raw.githubusercontent.com/ZaloLund/kaiser/termometro/btc/analista_btc.csv' -UseBasicParsing -TimeoutSec 10 -Headers @{ 'User-Agent' = 'vigia-script' }).Content }
    $sg = @($txt | ConvertFrom-Csv | Where-Object { $_.sugerencia -in 'Up', 'Down' })
} catch { }
if ($sg.Count) {
    $Cc = { param($c) $q = $c / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) }
    $tzLA = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
    $aLA = { param($s) [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::Parse($s, $inv, [Globalization.DateTimeStyles]::AdjustToUniversal), $tzLA) }
    $sg = @($sg | ForEach-Object { $_ | Add-Member -Force T (& $aLA $_.hora_utc) -PassThru } | Sort-Object T)
    $t0 = $sg[0].T.AddMinutes(-1); $t1 = $sg[-1].T.AddMinutes(16)
    # libro real por ticker (solo el tramo que hace falta)
    $lib = @{}
    $arch = @(Get-ChildItem (Join-Path $reg 'logs') -Filter '*_zeta.csv' -ErrorAction SilentlyContinue) + @(Get-Item (Join-Path $reg 'zeta_seg_log.csv') -ErrorAction SilentlyContinue)
    $s0 = $t0.ToString('yyyy-MM-dd HH:mm:ss', $inv); $s1 = $t1.ToString('yyyy-MM-dd HH:mm:ss', $inv); $minTk = @{}
    foreach ($a in $arch) {
        foreach ($ln in [IO.File]::ReadLines($a.FullName)) {   # rapido: filtra por hora como texto antes de partir la linea
            if ($ln.Length -lt 20 -or [string]::CompareOrdinal($ln.Substring(0, 19), $s0) -lt 0 -or [string]::CompareOrdinal($ln.Substring(0, 19), $s1) -gt 0) { continue }
            $x = $ln.Split(','); $t = [datetime]::ParseExact($x[0].Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', $inv)
            if (-not $lib.ContainsKey($x[1])) { $lib[$x[1]] = New-Object System.Collections.Generic.List[object] }
            $lib[$x[1]].Add([pscustomobject]@{ T = $t; UB = [double]::Parse($x[2], $inv); UA = [double]::Parse($x[3], $inv); DB = [double]::Parse($x[4], $inv); DA = [double]::Parse($x[5], $inv); MR = [double]::Parse($x[8], $inv) })
            $minTk[$t.ToString('yyyy-MM-dd HH:mm')] = $x[1]
        }
    }
    foreach ($k in @($lib.Keys)) { $lib[$k] = @($lib[$k] | Sort-Object T) }
    $estado = @{}; $ks = @()
    foreach ($s in $sg) {
        $tk = $s.ticker
        if (-not $tk) { $tk = $minTk[$s.T.ToString('yyyy-MM-dd HH:mm')] }
        if (-not $tk -or -not $lib.ContainsKey($tk)) { continue }
        $e = if ($estado.ContainsKey($tk)) { $estado[$tk] } else { @{ N = 0; Lado = '' } }
        if ($e.N -ge 4 -or $e.Lado -eq $s.sugerencia) { continue }
        $path = @($lib[$tk] | Where-Object { $_.T -ge $s.T }); if (-not $path.Count -or ($path[0].T - $s.T).TotalSeconds -gt 60) { continue }
        $up = $s.sugerencia -eq 'Up'; $P = if ($up) { $path[0].UA } else { $path[0].DA }
        if ($P -le 0 -or $P -ge 99 -or $path[0].MR -lt 3) { continue }
        $r = Resultado $tk; if (-not $r) { continue }
        $e.N++; $e.Lado = $s.sugerencia; $estado[$tk] = $e
        $comE = & $Cc $P; $fin = if (($r -eq 'yes') -eq $up) { 100 } else { 0 }; $agu = $fin - $P - $comE
        $vende = { param($b) $b - $P - $comE - (& $Cc $b) }
        $c75 = $agu; $cez = $agu; $hay75 = $false; $hayEz = $false
        foreach ($q in $path) {
            $b = if ($up) { $q.UB } else { $q.DB }; if ($b -le 0) { continue }
            if (-not $hay75 -and $b -ge 75) { $c75 = & $vende $b; $hay75 = $true }
            if (-not $hayEz -and ($b -ge [Math]::Max(75, $P + 15) -or $b -le $P - 13)) { $cez = & $vende $b; $hayEz = $true }
            if ($hay75 -and $hayEz) { break }
        }
        $cf = & $D $s.confianza; $tq = 15 - $path[0].MR
        $ks += [pscustomobject]@{ Conf = $(if ($cf -ge 75) { 'confianza 75+' } elseif ($cf -ge 50) { 'confianza 50-74' } else { 'confianza <50' }); Tramo = $(if ($tq -lt 3) { 'min 0-3' } elseif ($tq -lt 7) { 'min 3-7' } elseif ($tq -lt 10) { 'min 7-10' } else { 'min 10+' }); Flip = ($e.N -gt 1); Gana = ($fin -eq 100); Agu = $agu; C75 = $c75; Ez = $cez }
    }
    if ($ks.Count) {
        $av = { param($z, $k) (($z | Measure-Object $k -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' }
        $lin = { param($n, $z) "  {0,-16} n={1,3} | gana al cierre {2,3}% | aguantar {3,7} | cash 75 {4,7} | estilo Zalo {5,7}" -f $n, $z.Count, [Math]::Round(@($z | Where-Object Gana).Count / $z.Count * 100), (& $av $z 'Agu'), (& $av $z 'C75'), (& $av $z 'Ez') }
        ""; "=== SUGERENCIA KAISER (Kaiser como analista de BTC), en sombra con el libro real: {0} entradas de {1} sugerencias Up/Down ===" -f $ks.Count, $sg.Count
        & $lin 'todas' $ks
        foreach ($g in ($ks | Group-Object Conf | Sort-Object Name)) { & $lin $g.Name @($g.Group) }
        foreach ($g in ($ks | Group-Object Tramo | Sort-Object Name)) { & $lin $g.Name @($g.Group) }
        $fl = @($ks | Where-Object Flip); if ($fl.Count) { & $lin 'flips' $fl }
        if ($ks.Count -lt 100) { "(veredicto con 100: van $($ks.Count))" }
    }
}
