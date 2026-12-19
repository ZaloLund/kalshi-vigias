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
# 16/12: ventas que estan en zeta_operaciones.csv (y en la banca) pero no en zeta_cierres.csv. La fila del cierre se escribe recien al
# terminar la ventana; si la corrida de la nube se cancela antes de guardarla, se pierde (9/12 11:29:40, 20 s antes del cierre). Se rearman
# de operaciones SIN tocar los registros. No se sabe si el bid llego despues a 70/75/80: no entran en las salidas en sombra.
$cierres = @(); if (Test-Path $fC) { $cierres = @(Import-Csv $fC) }; $recup = @()
if ((Test-Path $fO0) -and $cierres.Count) {
    $kC = @{}; foreach ($c0 in $cierres) { $k = "$($c0.ticker)|$($c0.regla)|$($c0.lado)|$($c0.contratos)|$(& $D $c0.entrada_c)"; $kC[$k] = 1 + $kC[$k] }
    $ent = @{}
    foreach ($o in (Import-Csv $fO0)) {
        $k0 = "$($o.ticker)|$($o.regla)|$($o.lado)"; if ($o.accion -eq 'compra') { $ent[$k0] = $o; continue }
        $e0 = $ent[$k0]; if (-not $e0 -or $o.accion -notin 'venta', 'cierre') { continue }
        $k = "$k0|$($o.contratos)|$(& $D $e0.precio_c)"; if ($kC[$k] -gt 0) { $kC[$k]--; continue }
        $ne = [int]$o.contratos * ((& $D $o.precio_c) - (& $D $e0.precio_c)) / 100 - (& $D $e0.comision_usd) - (& $D $o.comision_usd)
        $recup += [pscustomobject]@{ clave = "$($e0.hora)|$($o.ticker)|$($o.regla)|$($o.lado)"; ticker = $o.ticker; regla = $o.regla; lado = $o.lado; entrada_c = $e0.precio_c; contratos = $o.contratos; comision_entrada_usd = $e0.comision_usd; salida_c = $o.precio_c
            neto_usd = $ne.ToString('0.00', $inv); banca_usd = $o.banca_usd; motivo_salida = $o.motivo; b70_c = ''; b75_c = ''; b80_c = ''; hora_cierre = $o.hora; recup = '1' }
    }
    $cierres = @(@($cierres) + @($recup) | Sort-Object clave)
}
if ($cierres.Count) {
    $rows = @($cierres | Where-Object { [datetime]::ParseExact($_.hora_cierre, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $n = [int]$_.contratos; $P = & $D $_.entrada_c; $comE = & $D $_.comision_entrada_usd
        $r = Resultado $_.ticker; $fin = if ($r) { if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 } } else { -1 }
        $alt = { param($b) if ($b -gt 0) { $n * ($b - $P) / 100 - $comE - (ComOrden $n $b) } elseif ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null } }
        $hc = [datetime]::ParseExact($_.hora_cierre, 'yyyy-MM-dd HH:mm:ss', $inv); $antes = $hc -lt $CAMBIO
        $antes8 = (-not $RECARGA) -or [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -lt $RECARGA   # por la hora de COMPRA (la fila se escribe al final de la ventana)
        $k0 = ($_.clave.Split('|')[0..1] -join '|'); $tr = if ($mrC.ContainsKey($k0)) { $tq = 15 - $mrC[$k0]; if ($tq -lt 3) { '0-3' } elseif ($tq -lt 7) { '3-7' } elseif ($tq -lt 10) { '7-10' } else { '10+' } } else { '?' }
        [pscustomobject]@{ Recup = ($_.recup -eq '1'); Tramo = $tr; Nuevo = -not $antes8; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Regla = $_.regla + $(if ($antes) { ' (antes del 7/12)' } elseif ($antes8) { ' (antes del 8/12)' } else { '' }); N = $n; P = $P; Neto = (& $D $_.neto_usd); Motivo = $_.motivo_salida
            B70 = (& $D $_.b70_c); B75 = (& $D $_.b75_c); B80 = (& $D $_.b80_c)
            F70 = (& $alt (& $D $_.b70_c)); F75 = (& $alt (& $D $_.b75_c)); F80 = (& $alt (& $D $_.b80_c)); FP = $(if ($zp.ContainsKey($_.clave)) { & $alt $zp[$_.clave] } else { & $D $_.neto_usd }); FM = $(if ($zm.ContainsKey($_.clave)) { & $alt $zm[$_.clave] } elseif ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null }); Agu = $(if ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null }) }
    })
}
$nue = @($rows | Where-Object Nuevo)
$tot = ($nue | Measure-Object Neto -Sum).Sum; if (-not $tot) { $tot = 0 }
$ac = @($nue | Where-Object { $_.Neto -gt 0 }).Count
$desdeTxt = if ($RECARGA) { 'recargada a $50 el ' + $RECARGA.ToString('d/M HH:mm', $inv) } else { 'recarga del 8/12 pendiente (la hace la primera vuelta sin compra abierta)' }
$linea = "ZETA (BTC 15 min, banca de mentira {5}): banca `${0} | desde la recarga {1} operaciones, aciertos {2} | neto {3}{4}" -f $banca.ToString('0.00', $inv), $nue.Count, $(if ($nue.Count) { "$([Math]::Round($ac / $nue.Count * 100))%" } else { '-' }), (& $pl $tot), $(if ($abierta) { " | abierta: $($abierta.regla) $($abierta.lado) $($abierta.contratos) a $($abierta.entrada_c)c" } else { '' }), $desdeTxt
# 16/12 (Zalo): los aciertos adelante, siempre con el % que hacia falta al lado
$gwZ = @($nue | Where-Object { $_.Neto -gt 0 }); $glZ = @($nue | Where-Object { $_.Neto -le 0 })
if ($gwZ.Count -and $glZ.Count) { $awZ = ($gwZ | Measure-Object Neto -Average).Average; $alZ = - ($glZ | Measure-Object Neto -Average).Average; $linea += " | para no perder hacia falta acertar $([Math]::Round($alZ / ($awZ + $alZ) * 100))%" }
if ($Resumen) { $linea; try { & (Join-Path $PSScriptRoot 'zeta_aciertos.ps1') -Dias $Dias -Linea -Res $res } catch { "ZETA en sombra: no se pudo leer ($($_.Exception.Message))" }; try { & (Join-Path $PSScriptRoot 'zeta_interruptor_ver.ps1') -Linea } catch { "INTERRUPTOR: no se pudo leer ($($_.Exception.Message))" }; return }
"=== ZETA: compra y vende con el libro real, valor justo del spot y salida decidida en cada vuelta (plata de MENTIRA) ==="
$linea
$rc = @($rows | Where-Object Recup)
if ($rc.Count) { "NOTA: {0} ventas rearmadas desde zeta_operaciones.csv (se corto la nube antes de anotar el cierre; la banca ya las tenia). Desde la recarga: {1}" -f $rc.Count, (($rc | Where-Object Nuevo | ForEach-Object { "$($_.Hora.ToString('d/M HH:mm', $inv)) $($_.Regla) $(& $pl $_.Neto)" }) -join '; ') }
if ($RECARGA -and $Dias -eq 0 -and -not $abierta) { $df = $banca - (50 + $tot); if ([Math]::Abs($df) -le 0.05) { "La banca cuadra: `$50 $(& $pl $tot) = `$$($banca.ToString('0.00', $inv))" } else { "OJO: la banca no cuadra con las operaciones, diferencia $(& $pl $df)" } }
""; try { & (Join-Path $PSScriptRoot 'zeta_aciertos.ps1') -Dias $Dias -Comparar -Res $res } catch { "ACIERTOS: no se pudo leer ($($_.Exception.Message))" }; ""
try { & (Join-Path $PSScriptRoot 'zeta_interruptor_ver.ps1') } catch { "INTERRUPTOR: no se pudo leer ($($_.Exception.Message))" }; ""   # 16/12
try { & (Join-Path $PSScriptRoot 'zeta_promedio_ver.ps1') } catch { "PROMEDIO CASI CERRADO: no se pudo leer ($($_.Exception.Message))" }; ""   # 16/12
try { & (Join-Path $PSScriptRoot 'zeta_atrapados_ver.ps1') } catch { "ATRAPADOS: no se pudo leer ($($_.Exception.Message))" }; ""   # 18/12
if (-not $rows.Count) { "Todavia sin operaciones cerradas." }
""
foreach ($g in ($rows | Group-Object Regla | Sort-Object Name)) {
    $x = @($g.Group); $xs = @($x | Where-Object { -not $_.Recup }); $ctr = ($x | Measure-Object N -Sum).Sum
    $sum = { param($k) $v = @($xs | Where-Object { $null -ne $_.$k }); if ($v.Count) { & $pl (($v | Measure-Object $k -Sum).Sum) } else { '-' } }
    "{0,-10} {1,3} oper. | aciertos {2,3}% | neto {3} ({4}c por contrato) | el bid llego a 70c: {5}%, 75c: {6}%, 80c: {7}%" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object { $_.Neto -gt 0 }).Count / $x.Count * 100), (& $pl (($x | Measure-Object Neto -Sum).Sum)), ((($x | Measure-Object Neto -Sum).Sum / $ctr * 100).ToString('+0.0;-0.0', $inv)), [Math]::Round(@($xs | Where-Object { $_.B70 -gt 0 }).Count / [Math]::Max(1, $xs.Count) * 100), [Math]::Round(@($xs | Where-Object { $_.B75 -gt 0 }).Count / [Math]::Max(1, $xs.Count) * 100), [Math]::Round(@($xs | Where-Object { $_.B80 -gt 0 }).Count / [Math]::Max(1, $xs.Count) * 100)
    if (-not $xs.Count) { "           (rearmadas: no se sabe si el bid llego a 70/75/80c)"; continue }
    "           salidas en sombra (mismas compras): Zeta {0} | fijo 70c {1} | fijo 75c {2} | fijo 80c {3} | aguantar siempre {4} | intentos fallidos {5} | Zeta + parejo al final {6}" -f (& $pl (($xs | Measure-Object Neto -Sum).Sum)), (& $sum 'F70'), (& $sum 'F75'), (& $sum 'F80'), (& $sum 'Agu'), (& $sum 'FM'), (& $sum 'FP')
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
    $sti = @{}; $fST0 = Join-Path $reg 'sombra_tiempo.csv'; if (Test-Path $fST0) { foreach ($o in (Import-Csv $fST0)) { $sti[$o.clave] = (& $D $o.pide_min) -gt (& $D $o.ritmo_min) } }   # 10/12: FILTRO DE TIEMPO
    $snv = @{}; $fSN0 = Join-Path $reg 'sombra_nivel_salida.csv'; if (Test-Path $fSN0) { foreach ($o in (Import-Csv $fSN0)) { $snv[$o.clave] = $o.nivel_c } }   # 9/12: SALIDA EN EL NIVEL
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
        [pscustomobject]@{ S = $_.senal; Lado = $_.lado; P = $P; Det = $_.detalle; Mr = (& $D $_.min_rest); HayT = $sti.ContainsKey($_.clave); Lejos = [bool]$sti[$_.clave]; HayN = $snv.ContainsKey($_.clave); Niv = $(if ($snv[$_.clave]) { $bn = & $D $snv[$_.clave]; $bn - $P - $comE - $(if ($bn -gt 0) { & $Cc $bn } else { 0 }) } else { $agu }); LlegoN = [bool]$snv[$_.clave]; Tk = $_.ticker; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Mx = $mxb; F70 = (& $fx 70); F90 = (& $fx 90); Zr = $zr; Tramo = $tr; Gana = ($fin -eq 100); Llego75 = [bool]$_.f75_c; Agu = $agu; F75 = $f75; Con = $con }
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
        # SALIDA EN EL NIVEL (practica de Zalo 9/12): vender cuando el spot llega al proximo piso o techo, contra aguantar y fijo 75
        $xn = @($vv | Where-Object HayN); if ($xn.Count) { "SALIDA EN EL NIVEL (mismas entradas):"; foreach ($g in @($xn | Group-Object S | Sort-Object Name) + @([pscustomobject]@{ Name = 'todas'; Group = $xn })) { $x = @($g.Group); "  {0,-30} n={1,3} | llega al nivel {2,3}% | en el nivel {3,7} | aguantar {4,7} | fijo 75 {5,7}" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object LlegoN).Count / $x.Count * 100), (& $avg $x 'Niv'), (& $avg $x 'Agu'), (& $avg $x 'F75') } }
        # FILTRO DE TIEMPO (10/12): las entradas que piden mas $/min que el ritmo reciente son peores?
        $xt = @($vv | Where-Object HayT); if ($xt.Count) { "FILTRO DE TIEMPO (pide = falta al objetivo por minuto, contra el ritmo):"; foreach ($g in @($xt | Group-Object S | Sort-Object Name) + @([pscustomobject]@{ Name = 'todas'; Group = $xt })) { $xa = @($g.Group | Where-Object { -not $_.Lejos }); $xb = @($g.Group | Where-Object Lejos); "  {0,-30} quedan n={1,3} {2,7} | descarta n={3,3} {4,7}" -f $g.Name, $xa.Count, $(if ($xa.Count) { & $avg $xa 'Agu' }), $xb.Count, $(if ($xb.Count) { & $avg $xb 'Agu' }) } }
        # LINEAS ZALO (11/12, la estrategia de Zalo): la 1.a por ventana con 5-13 min por delante. Por dia y en total, con 3 salidas.
        $lz = @($vv | Where-Object { $_.S -like 'LINEAS ZALO*' -and $_.Mr -ge 5 -and $_.Mr -le 13 } | Sort-Object Hora | Group-Object Tk | ForEach-Object { $_.Group[0] })
        if ($lz.Count) {
            $Fl = { param($x, $k) $gw = @($x | Where-Object { $_.$k -gt 0 }); $gl = @($x | Where-Object { $_.$k -le 0 }); $aw = if ($gw.Count) { ($gw | Measure-Object $k -Average).Average } else { 0 }; $al = if ($gl.Count) { - ($gl | Measure-Object $k -Average).Average } else { 0 }
                $r = 0; $pe = 0; foreach ($o in $x) { if ($o.$k -gt 0) { $r = 0 } else { $r++; if ($r -gt $pe) { $pe = $r } } }
                "n={0,3} acierta {1,3}% paga {2,4}c para no perder {3,3}% | {4,7} por contrato | peor racha {5}" -f $x.Count, [Math]::Round($gw.Count / $x.Count * 100), (($x | Measure-Object P -Average).Average).ToString('0', $inv), $(if ($gl.Count -and $aw + $al -gt 0) { [Math]::Round($al / ($aw + $al) * 100) } else { '-' }), (& $avg $x $k), $pe }
            foreach ($o in $lz) { $o | Add-Member -Force L75 $(if ($o.Mx -ge 76) { 75 - $o.P - (& $Cc $o.P) - (& $Cc 75) } else { $o.Agu }); $o | Add-Member -Force L20 $(if ($o.Mx -ge $o.P + 21) { 20 - (& $Cc $o.P) - (& $Cc ($o.P + 20)) } else { $o.Agu }) }
            ""; "=== LINEAS ZALO EN SOMBRA (la estrategia de Zalo; 60 dias en tools\estudio_lineas.ps1). Plata de mentira. ==="
            foreach ($q in @('aguantar', 'Agu'), @('vender a 75c', 'L75'), @('entrada + 20c', 'L20')) { "  {0,-14} {1}" -f $q[0], (& $Fl $lz $q[1]) }
            "  Por dia (aguantar | vender a entrada + 20c):"
            foreach ($diaG in ($lz | Group-Object { $_.Hora.ToString('yyyy-MM-dd', $inv) } | Sort-Object Name)) { "    {0}  {1}  |  {2}" -f $diaG.Name, (& $Fl @($diaG.Group) 'Agu'), (& $Fl @($diaG.Group) 'L20') }
            # 11/12 (Zalo la sigue aparte): en 60 dias dio 81% contra 75% necesario, +3.9c, n=31, elegida despues de mirar (no paso el anti-suerte)
            $rm = @($lz | Where-Object S -eq 'LINEAS ZALO: RUPTURA en maximo')
            "  RUPTURA en el maximo, vender a +20c (60 dias: n=31, acierta 81%, hacia falta 75%, +3.9c):"
            if ($rm.Count) { "    total       {0}" -f (& $Fl $rm 'L20'); foreach ($diaG in ($rm | Group-Object { $_.Hora.ToString('yyyy-MM-dd', $inv) } | Sort-Object Name)) { "    {0}  {1}" -f $diaG.Name, (& $Fl @($diaG.Group) 'L20') } } else { "    todavia ninguna en sombra" }
            # 11/12: la mejor del MAPA DE VARIANTES (tools\estudio_mapa.ps1): 1.er mes +8.9c (n=44), 2.o mes +7.3c (n=60), bootstrap 0.91: no paso, se vigila
            $vm = @($vv | Where-Object { $_.S -eq 'LINEAS ZALO: RUPTURA en medio' -and $_.P -ge 40 -and $_.P -lt 60 -and $_.Mr -ge 9 -and $_.Mr -le 13 -and $_.Det -match 'rango ([\d.]+)x; volumen ([\d.]+)x' -and [double]::Parse($Matches[1], $inv) -ge 6 -and [double]::Parse($Matches[1], $inv) -lt 10 -and [double]::Parse($Matches[2], $inv) -lt 1 } | Sort-Object Hora | Group-Object Tk | ForEach-Object { $_.Group[0] })
            "  A VIGILAR: RUPTURA en la linea del medio, 40-60c, faltan 9-13 min, rango 6-10, volumen bajo, aguantar (60 dias: 1.er mes +8.9c, 2.o +7.3c; no paso el anti-suerte):"
            if ($vm.Count) { "    total       {0}" -f (& $Fl $vm 'Agu'); foreach ($diaG in ($vm | Group-Object { $_.Hora.ToString('yyyy-MM-dd', $inv) } | Sort-Object Name)) { "    {0}  {1}" -f $diaG.Name, (& $Fl @($diaG.Group) 'Agu') } } else { "    todavia ninguna en sombra" }
        }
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
        [pscustomobject]@{ P = $P; Tipo = $_.tipo; Tk = $_.ticker; Agu = $agu; V20 = $(if ($vr) { & $alt $vr.corte20_c }); VZ = $(if ($vr) { & $alt $vr.zona_c }); VV = $(if ($vr) { & $alt $vr.vela_c }); TieneV = [bool]$vr; Motivo = $_.motivo; Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); C = $c; Usd = $n * $c / 100 }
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
$FED = @(@{ Nombre = 'Fed 9/12'; Ini = [datetime]'2026-12-09 10:45'; Fin = [datetime]'2026-12-09 12:15' }, @{ Nombre = 'CPI 10/12'; Ini = [datetime]'2026-12-10 05:15'; Fin = [datetime]'2026-12-10 06:45' })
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
        $ks += [pscustomobject]@{ Hora = $s.T; Gana2 = ($fin -eq 100); Conf = $(if ($cf -ge 75) { 'confianza 75+' } elseif ($cf -ge 50) { 'confianza 50-74' } else { 'confianza <50' }); Tramo = $(if ($tq -lt 3) { 'min 0-3' } elseif ($tq -lt 7) { 'min 3-7' } elseif ($tq -lt 10) { 'min 7-10' } else { 'min 10+' }); Flip = ($e.N -gt 1); Gana = ($fin -eq 100); Agu = $agu; C75 = $c75; Ez = $cez }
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

# ===================================================================================================================
# IDEAS DE OTROS BOTS DE BTC 15 MIN (9/12, pedido de Zalo via cerebro). Todo en sombra, sobre las mismas entradas de las
# senales de velas ($vv) y de ESTILO ZALO ($ez). Comisiones: aca se cobra ceil(7*p*(1-p)) por CONTRATO, que es igual o mas
# caro que el redondeo por ORDEN de Kalshi (Zeta en vivo ya cobra por orden, ComOrden): si una regla gana aca, gana alla.
#  - VENTANA :00/:15/:30/:45 (un bot dice que la de :00 gana): resultado segun el minuto en que empieza la ventana.
#  - ORDEN LIMITE (maker, sin comision en esta serie): en vez de comprar al ask, dejo una orden 3c y 5c abajo. Se llena si en
#    lo que queda de ventana el ask de ese lado baja hasta mi precio (sin cola: optimista). Se mide si conviene y si las que se
#    llenan son justo las malas (otro vendedor dice -5.8c en vivo por eso). Ultimas 48 h, con el libro por segundo de Zeta.
#  - CONSENSO (bot de cassandraeloge): la senal coincide con el resultado de la ventana ANTERIOR y/o con SUGERENCIA KAISER.
#  - CUIDAR LA BANCA: ESTILO ZALO con freno (3 perdidas seguidas = no mas ese dia) y tope diario de -$10; Kelly 0.25.
#  - ANTI-SUERTE (bikigrg11): una senal PASA solo si con n>=20 gana despues de comision, gana en las dos mitades del tiempo y
#    el bootstrap da P(promedio>0) >= 1-0.05/k (k = cantidad de senales probadas, correccion por muchas pruebas).
# ===================================================================================================================
[Threading.Thread]::CurrentThread.CurrentCulture = $inv   # numeros con punto en todo lo que sigue
$ventL = { param($tk) if ($tk -match '-(\d{2})$') { ':{0:00}' -f ((([int]$Matches[1]) + 45) % 60) } else { '?' } }
$prevTk = { param($tk) if ($tk -match '^(KXBTC15M)-(\d{2}[A-Z]{3}\d{2})(\d{2})(\d{2})-\d{2}$') { $d = [datetime]::ParseExact($Matches[2] + $Matches[3] + $Matches[4], 'yyMMMddHHmm', $inv).AddMinutes(-15); '{0}-{1}{2}{3}-{4}' -f $Matches[1], $d.ToString('yy', $inv), $d.ToString('MMM', $inv).ToUpper(), $d.ToString('ddHHmm', $inv), $d.ToString('mm', $inv) } }
$avO = { param($z, $k) if (@($z).Count) { ((@($z) | Measure-Object $k -Average).Average).ToString('+0.0;-0.0', $inv) + 'c' } else { '-' } }
$vvI = @($vv | Where-Object { $_.Tk })
if ($vvI.Count) {
    ""; "=== IDEAS DE OTROS BOTS (en sombra, mismas entradas; c por contrato con comision) ==="
    "Por ventana (minuto en que empieza):"
    foreach ($g in ($vvI | Group-Object { & $ventL $_.Tk } | Sort-Object Name)) { $x = @($g.Group); "  senales de velas {0}  n={1,3} | gana al cierre {2,3}% | aguantar {3,7} | fijo 75 {4,7}" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), (& $avO $x 'Agu'), (& $avO $x 'F75') }
    $ezI = @($ez | Where-Object { $_.Tk }); foreach ($g in ($ezI | Group-Object { & $ventL $_.Tk } | Sort-Object Name)) { $x = @($g.Group); "  estilo Zalo      {0}  n={1,3} | promedio {2,7}" -f $g.Name, $x.Count, (& $avO $x 'C') }

    # CONSENSO: ventana anterior y Kaiser
    $kmin = @{}; foreach ($s in $sg) { if ($s.T) { $kmin[$s.T.ToString('yyyy-MM-dd HH:mm')] = $s.sugerencia } }
    $con = foreach ($e in $vvI) {
        $pr = Resultado (& $prevTk $e.Tk); $pa = if ($pr) { $(if ($pr -eq 'yes') { 'Up' } else { 'Down' }) } else { $null }
        $ka = $kmin[$e.Hora.ToString('yyyy-MM-dd HH:mm')]
        [pscustomobject]@{ Prev = $(if (-not $pa) { 'sin dato' } elseif ($pa -eq $e.Lado) { 'igual' } else { 'contra' }); Kai = $(if (-not $ka) { 'sin dato' } elseif ($ka -eq $e.Lado) { 'igual' } else { 'contra' }); Agu = $e.Agu; F75 = $e.F75; Gana = $e.Gana }
    }
    "Consenso (senales de velas):"
    foreach ($k in 'Prev', 'Kai') { foreach ($g in ($con | Group-Object $k | Sort-Object Name)) { $x = @($g.Group); "  {0,-28} n={1,3} | gana al cierre {2,3}% | aguantar {3,7} | fijo 75 {4,7}" -f $(if ($k -eq 'Prev') { "ventana anterior $($g.Name)" } else { "Kaiser $($g.Name)" }), $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), (& $avO $x 'Agu'), (& $avO $x 'F75') } }
    $x = @($con | Where-Object { $_.Prev -eq 'igual' -and $_.Kai -eq 'igual' }); if ($x.Count) { "  {0,-28} n={1,3} | gana al cierre {2,3}% | aguantar {3,7} | fijo 75 {4,7}" -f 'las dos a favor', $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), (& $avO $x 'Agu'), (& $avO $x 'F75') }

    # ORDEN LIMITE (maker), ultimas 48 h
    $vvL = @($vvI | Where-Object { $_.Hora -ge (Get-Date).AddHours(-48) })
    if ($vvL.Count) {
        $q0 = ($vvL | Measure-Object Hora -Minimum).Minimum.ToString('yyyy-MM-dd HH:mm:ss', $inv); $q1 = ($vvL | Measure-Object Hora -Maximum).Maximum.AddMinutes(16).ToString('yyyy-MM-dd HH:mm:ss', $inv)
        $tks = @{}; foreach ($e in $vvL) { $tks[$e.Tk] = $true }
        $lb2 = @{}
        foreach ($a in @(Get-ChildItem (Join-Path $reg 'logs') -Filter '*_zeta.csv' -ErrorAction SilentlyContinue) + @(Get-Item (Join-Path $reg 'zeta_seg_log.csv') -ErrorAction SilentlyContinue)) {
            foreach ($ln in [IO.File]::ReadLines($a.FullName)) {
                if ($ln.Length -lt 20 -or [string]::CompareOrdinal($ln.Substring(0, 19), $q0) -lt 0 -or [string]::CompareOrdinal($ln.Substring(0, 19), $q1) -gt 0) { continue }
                $x = $ln.Split(','); if (-not $tks.ContainsKey($x[1])) { continue }
                if (-not $lb2.ContainsKey($x[1])) { $lb2[$x[1]] = New-Object System.Collections.Generic.List[object] }
                $lb2[$x[1]].Add(@([datetime]::ParseExact($x[0].Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', $inv), [double]::Parse($x[3], $inv), [double]::Parse($x[5], $inv)))
            }
        }
        $mk = foreach ($e in $vvL) {
            if (-not $lb2.ContainsKey($e.Tk)) { continue }
            $fin = if ($e.Gana) { 100 } else { 0 }; $o = [ordered]@{ Agu = $e.Agu }
            foreach ($dd in 3, 5) {
                $L = $e.P - $dd; $ll = $false
                foreach ($q in $lb2[$e.Tk]) { if ($q[0] -le $e.Hora) { continue }; $a = if ($e.Lado -eq 'Up') { $q[1] } else { $q[2] }; if ($a -gt 0 -and $a -le $L) { $ll = $true; break } }
                $o["L$dd"] = $ll; $o["C$dd"] = $(if ($ll) { $fin - $L } else { 0 })
            }
            [pscustomobject]$o
        }
        $mk = @($mk)
        if ($mk.Count) {
            "Orden limite en vez de comprar al ask (ultimas 48 h, {0} senales con libro; sin comision de maker; si no se llena = 0):" -f $mk.Count
            "  comprar al ask (taker)      aguantar {0} por senal" -f (& $avO $mk 'Agu')
            foreach ($dd in 3, 5) {
                $si = @($mk | Where-Object { $_."L$dd" }); $no = @($mk | Where-Object { -not $_."L$dd" })
                "  limite {0}c abajo: se llena {1,3}% | {2} por senal | las llenadas al ask habrian dado {3}, las no llenadas {4}" -f $dd, [Math]::Round($si.Count / $mk.Count * 100), (& $avO $mk "C$dd"), (& $avO $si 'Agu'), (& $avO $no 'Agu')
            }
        }
    }
}

# CUIDAR LA BANCA (ESTILO ZALO en orden): freno de 3 perdidas seguidas por dia y tope diario de -$10
if ($ez.Count) {
    $sec = @($ez | Sort-Object Hora); $normal = ($sec | Measure-Object Usd -Sum).Sum
    $fr = 0.0; $tp = 0.0
    foreach ($g in ($sec | Group-Object { $_.Hora.Date })) {
        $racha = 0; $stop = $false; foreach ($x in $g.Group) { if ($stop) { break }; $fr += $x.Usd; if ($x.Usd -le 0) { $racha++ } else { $racha = 0 }; if ($racha -ge 3) { $stop = $true } }
        $dia = 0.0; foreach ($x in $g.Group) { if ($dia -le -10) { break }; $dia += $x.Usd; $tp += $x.Usd }
    }
    "Cuidar la banca (ESTILO ZALO, {0} compras): normal {1} | con freno de 3 perdidas seguidas {2} | con tope diario -`$10 {3}" -f $sec.Count, (& $pl $normal), (& $pl $fr), (& $pl $tp)
}

# ANTI-SUERTE + KELLY 0.25: por senal de velas (aguantar y fijo 75) y ESTILO ZALO
if (-not ('ZetaBoot' -as [type])) {
    Add-Type -TypeDefinition @'
public static class ZetaBoot {
    public static double ProbPositivo(double[] x, int veces, int semilla) {
        var r = new System.Random(semilla); int pos = 0; int n = x.Length;
        for (int b = 0; b < veces; b++) { double s = 0; for (int i = 0; i < n; i++) s += x[r.Next(n)]; if (s > 0) pos++; }
        return (double)pos / veces;
    }
}
'@
}
$cands = @()
foreach ($g in ($vv | Group-Object S)) { $x = @($g.Group | Sort-Object Hora); foreach ($k in 'Agu', 'F75') { $cands += [pscustomobject]@{ N = "$($g.Name) / $(if ($k -eq 'Agu') { 'aguantar' } else { 'fijo 75' })"; X = [double[]]@($x | ForEach-Object { $_.$k }) } } }
if ($ez.Count) { $cands += [pscustomobject]@{ N = 'ESTILO ZALO'; X = [double[]]@($ez | Sort-Object Hora | ForEach-Object { $_.C }) } }
$prob = @($cands | Where-Object { $_.X.Count -ge 20 })
if ($prob.Count) {
    $kk = $prob.Count; $um = 1 - 0.05 / $kk
    ""; "=== ANTI-SUERTE: una senal pasa si gana con comision, en las dos mitades y con bootstrap >= {0:0.000} ({1} pruebas con n>=20) ===" -f $um, $kk
    foreach ($c in ($prob | Sort-Object { -($_.X | Measure-Object -Average).Average })) {
        $x = $c.X; $n = $x.Count; $m = ($x | Measure-Object -Average).Average
        $hm = [int]($n / 2); $m1 = ($x[0..($hm - 1)] | Measure-Object -Average).Average; $m2 = ($x[$hm..($n - 1)] | Measure-Object -Average).Average
        $pb = [ZetaBoot]::ProbPositivo($x, 2000, 7)
        $w = @($x | Where-Object { $_ -gt 0 }); $l = @($x | Where-Object { $_ -le 0 })
        $kel = if ($w.Count -and $l.Count) { $b = ($w | Measure-Object -Average).Average / [Math]::Max(0.01, -($l | Measure-Object -Average).Average); $p = $w.Count / $n; [Math]::Max(0, 0.25 * ($p - (1 - $p) / $b)) } else { 0 }
        $falla = @(); if ($m -le 0) { $falla += 'pierde' }; if ($m1 -le 0 -or $m2 -le 0) { $falla += 'no en las 2 mitades' }; if ($pb -lt $um) { $falla += 'puede ser suerte' }
        "  {0,-40} n={1,3} | {2,6}c | mitades {3,6}/{4,6} | bootstrap {5:0.000} | Kelly 0.25: {6,4:0.0}% | {7}" -f $c.N, $n, $m.ToString('+0.0;-0.0', $inv), $m1.ToString('+0.0;-0.0', $inv), $m2.ToString('+0.0;-0.0', $inv), $pb, (100 * $kel), $(if ($falla.Count) { 'NO: ' + ($falla -join ', ') } else { 'PASA' })
    }
}

# INDICE PROXY (velas al segundo, 9/12): que habria dicho Coinbase al cierre vs el promedio del ultimo minuto vs el indice
$fIXr = Join-Path $reg 'indice_proxy.csv'
if (Test-Path $fIXr) {
    $ix = @(Import-Csv $fIXr | ForEach-Object { $r = Resultado $_.ticker; if (-not $r) { return }; $o = & $D $_.objetivo; $up = $r -eq 'yes'
        [pscustomobject]@{ Cb = (((& $D $_.coinbase_final) -ge $o) -eq $up); Cb60 = (((& $D $_.coinbase_prom60) -ge $o) -eq $up); Ix60 = (((& $D $_.indice_prom60) -ge $o) -eq $up); Dem = & $D $_.demora_ws_s; Ws = ($_.velas -eq 'websocket') } })
    if ($ix.Count) {
        $pc = { param($k) [Math]::Round(@($ix | Where-Object $k).Count / $ix.Count * 100, 1) }
        ""; "=== INDICE PROXY (con que liquida Kalshi), {0} ventanas: acierta el resultado Coinbase al cierre {1}% | promedio 60 s de Coinbase {2}% | promedio 60 s del indice (Coinbase+Kraken+Bitstamp) {3}% ===" -f $ix.Count, (& $pc 'Cb'), (& $pc 'Cb60'), (& $pc 'Ix60')
        "  demora del WebSocket (mediana de las medianas): {0:0.000} s | velas al segundo en uso: {1} de {2} ventanas" -f (@($ix | Sort-Object Dem)[[int]($ix.Count / 2)].Dem), @($ix | Where-Object Ws).Count, $ix.Count
    }
}

# ===================================================================================================================
# POR HORA DEL DIA (9/12, pedido de Zalo: «mira cual es la mejor hora para operar»). Hora de LA. Sesiones: Europa 0:00-6:30,
# apertura EE. UU. 6:30-8:00, EE. UU. 8:00-13:00, tarde 13:00-17:00, Asia/noche 17:00-24:00. Para senales de velas, ESTILO
# ZALO, SUGERENCIA KAISER y Zeta en vivo: n, % que gana al cierre, c por contrato (aguantar, con comision) y el rango promedio
# de BTC en la ventana de 15 min (velas de 15 min de Coinbase, ultimos 7 dias). Semana vs fin de semana. Una hora es «mejor»
# solo si pasa el ANTI-SUERTE (n>=20, gana, en las 2 mitades, bootstrap con correccion por la cantidad de pruebas).
# ===================================================================================================================
[Threading.Thread]::CurrentThread.CurrentCulture = $inv
$sesion = { param([datetime]$t) $m = $t.Hour * 60 + $t.Minute; if ($m -lt 390) { '1 Europa 0:00-6:30' } elseif ($m -lt 480) { '2 apertura EE.UU. 6:30-8' } elseif ($m -lt 780) { '3 EE.UU. 8-13' } elseif ($m -lt 1020) { '4 tarde 13-17' } else { '5 Asia/noche 17-24' } }
$tzH = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
$rangos = @()
try {
    $fU = [DateTimeOffset]::UtcNow
    foreach ($k in 0..2) {
        $e1 = $fU.AddMinutes(-15 * 280 * $k); $e0 = $e1.AddMinutes(-15 * 280)
        $raw = Invoke-RestMethod ("https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=900&start={0}&end={1}" -f $e0.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), $e1.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)) -Headers $h -TimeoutSec 10
        foreach ($c in $raw) { $t = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds([long]$c[0]).UtcDateTime, $tzH); $rangos += [pscustomobject]@{ Hora = $t; R = [double]$c[2] - [double]$c[1] } }
    }
} catch { }
$grupos = @()
$grupos += , @('senales de velas', @($vv | ForEach-Object { [pscustomobject]@{ Hora = $_.Hora; Gana = $_.Gana; C = $_.Agu } }))
$grupos += , @('ESTILO ZALO', @($ez | ForEach-Object { [pscustomobject]@{ Hora = $_.Hora; Gana = ($_.C -gt 0); C = $_.C } }))
$grupos += , @('SUGERENCIA KAISER', @($ks | Where-Object { $_.Hora } | ForEach-Object { [pscustomobject]@{ Hora = $_.Hora; Gana = $_.Gana2; C = $_.Agu } }))
$fCv = Join-Path $reg 'zeta_cierres.csv'
if (Test-Path $fCv) { $grupos += , @('Zeta en vivo', @($cierres | Where-Object { [double]::Parse($_.contratos, $inv) -gt 0 } | ForEach-Object { $n = [double]::Parse($_.neto_usd, $inv); [pscustomobject]@{ Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Gana = ($n -gt 0); C = 100 * $n / [double]::Parse($_.contratos, $inv) } })) }
$lnH = { param($nom, $x) $x = @($x); if (-not $x.Count) { return }; "  {0,-26} n={1,4} | gana {2,3}% | {3,7} por contrato" -f $nom, $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), ((($x | Measure-Object C -Average).Average).ToString('+0.0;-0.0', $inv) + 'c') }
""; "=== POR HORA DEL DIA (hora de LA; aguantar al cierre, con comision) ==="
if ($rangos.Count) {
    "Rango promedio de BTC en 15 min (ultimos {0} dias):" -f [Math]::Round((($rangos | Measure-Object Hora -Maximum).Maximum - ($rangos | Measure-Object Hora -Minimum).Minimum).TotalDays)
    foreach ($g in ($rangos | Group-Object { & $sesion $_.Hora } | Sort-Object Name)) { "  {0,-26} `${1,4} | semana `${2,4} | finde `${3,4}" -f $g.Name.Substring(2), [Math]::Round(($g.Group | Measure-Object R -Average).Average), [Math]::Round((@($g.Group | Where-Object { $_.Hora.DayOfWeek -notin 'Saturday', 'Sunday' }) | Measure-Object R -Average).Average), [Math]::Round((@($g.Group | Where-Object { $_.Hora.DayOfWeek -in 'Saturday', 'Sunday' }) | Measure-Object R -Average).Average) }
}
$pruebas = @()
foreach ($gr in $grupos) {
    $nom = $gr[0]; $x = @($gr[1]); if (-not $x.Count) { continue }
    "{0} ({1}):" -f $nom, $x.Count
    foreach ($g in ($x | Group-Object { & $sesion $_.Hora } | Sort-Object Name)) { & $lnH $g.Name.Substring(2) $g.Group; $pruebas += [pscustomobject]@{ N = "$nom / $($g.Name.Substring(2))"; X = [double[]]@($g.Group | Sort-Object Hora | ForEach-Object { $_.C }) } }
    & $lnH 'semana (lun-vie)' @($x | Where-Object { $_.Hora.DayOfWeek -notin 'Saturday', 'Sunday' })
    & $lnH 'fin de semana' @($x | Where-Object { $_.Hora.DayOfWeek -in 'Saturday', 'Sunday' })
    if ($nom -eq 'senales de velas') {
        "  por hora (bloques de 1 h):"
        foreach ($g in ($x | Group-Object { $_.Hora.Hour } | Sort-Object { [int]$_.Name })) { $y = @($g.Group); "    {0,2}h n={1,3} | gana {2,3}% | {3,7}" -f [int]$g.Name, $y.Count, [Math]::Round(@($y | Where-Object Gana).Count / $y.Count * 100), ((($y | Measure-Object C -Average).Average).ToString('+0.0;-0.0', $inv) + 'c') }
    }
}
$prH = @($pruebas | Where-Object { $_.X.Count -ge 20 })
if ($prH.Count) {
    $umH = 1 - 0.05 / $prH.Count
    "Anti-suerte por sesion (n>=20; {0} pruebas; bootstrap >= {1:0.000}):" -f $prH.Count, $umH
    foreach ($c in $prH) {
        $x = $c.X; $n = $x.Count; $m = ($x | Measure-Object -Average).Average; $hm = [int]($n / 2)
        $m1 = ($x[0..($hm - 1)] | Measure-Object -Average).Average; $m2 = ($x[$hm..($n - 1)] | Measure-Object -Average).Average; $pb = [ZetaBoot]::ProbPositivo($x, 2000, 11)
        $fa = @(); if ($m -le 0) { $fa += 'pierde' }; if ($m1 -le 0 -or $m2 -le 0) { $fa += 'no en las 2 mitades' }; if ($pb -lt $umH) { $fa += 'puede ser suerte' }
        "  {0,-44} n={1,3} | {2,6}c | mitades {3,6}/{4,6} | bootstrap {5:0.000} | {6}" -f $c.N, $n, $m.ToString('+0.0;-0.0', $inv), $m1.ToString('+0.0;-0.0', $inv), $m2.ToString('+0.0;-0.0', $inv), $pb, $(if ($fa.Count) { 'NO: ' + ($fa -join ', ') } else { 'PASA' })
    }
}

# ===================================================================================================================
# IDEAS DE LOS TIKTOKS DE ZALO (9/12, via cerebro), en sombra sobre las senales de velas ($vv):
#  - TRES TEMPORALIDADES: entrar solo si la tendencia de 1 h (EMA 9/21 con la vela de 1 h ya cerrada) va a favor.
#  - KILLZONES (hora de LA): Londres 23-2, NY 4-7, superposicion 5-9, silver bullet 7-8. Se solapan: cada una aparte.
#  - FILTRO DE NOTICIAS: +-30 min de cada evento de contexto_btc.txt (Fed, CPI, empleo... se agregan ahi) contra el resto.
#  - CANDADO DIARIO: ESTILO ZALO y Zeta en vivo parando el dia al llegar a +$2 o +$5, contra seguir.
# Las senales nuevas (SPRING/UPTHRUST, NIVEL OBVIO vs NIVEL CUALQUIERA, ORB 30 NY, APERTURA: confirmada) salen arriba,
# en SENALES DE VELAS, y pasan por el ANTI-SUERTE como todas.
# ===================================================================================================================
[Threading.Thread]::CurrentThread.CurrentCulture = $inv
$vvT = @($vv)
if ($vvT.Count) {
    ""; "=== IDEAS DE LOS TIKTOKS (senales de velas, aguantar al cierre con comision) ==="
    $lnT = { param($nom, $x) $x = @($x); if (-not $x.Count) { return }; "  {0,-34} n={1,4} | gana {2,3}% | aguantar {3,7} | fijo 75 {4,7}" -f $nom, $x.Count, [Math]::Round(@($x | Where-Object Gana).Count / $x.Count * 100), ((($x | Measure-Object Agu -Average).Average).ToString('+0.0;-0.0', $inv) + 'c'), ((($x | Measure-Object F75 -Average).Average).ToString('+0.0;-0.0', $inv) + 'c') }
    # tendencia de 1 h
    $t1h = @{}
    try {
        $fU = [DateTimeOffset]::UtcNow; $raw = @()
        foreach ($k in 0, 1) { $e1 = $fU.AddHours(-290 * $k); $rr1 = Invoke-RestMethod ("https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=3600&start={0}&end={1}" -f $e1.AddHours(-290).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), $e1.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)) -Headers $h -TimeoutSec 10; foreach ($x in $rr1) { $raw += , $x } }
        $c1 = @($raw | Sort-Object { [long]$_[0] } -Unique)
        $e9 = [double]$c1[0][4]; $e21 = $e9
        foreach ($c in $c1) { $p = [double]$c[4]; $e9 = $p * 0.2 + $e9 * 0.8; $e21 = $p * (2 / 22) + $e21 * (1 - 2 / 22); $t1h[[long]$c[0] + 3600] = $(if ($p -gt $e9 -and $e9 -gt $e21) { 'Up' } elseif ($p -lt $e9 -and $e9 -lt $e21) { 'Down' } else { '' }) }
    } catch { }
    if ($t1h.Count) {
        $tzT = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        $con1 = foreach ($e in $vvT) { $u = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc($e.Hora, $tzT)).ToUnixTimeSeconds(); $hc = $u - ($u % 3600); $tr = $t1h[$hc]; $e | Add-Member -Force T1h $(if (-not $tr) { 'sin tendencia' } elseif ($tr -eq $e.Lado) { 'a favor' } else { 'en contra' }) -PassThru }
        "Tendencia de 1 h (tres temporalidades):"
        foreach ($g in ($con1 | Group-Object T1h | Sort-Object Name)) { & $lnT "1 h $($g.Name)" $g.Group }
    }
    "Killzones (hora de LA):"
    $mm = { param($t) $t.Hour * 60 + $t.Minute }
    & $lnT 'Londres 11 pm-2 am' @($vvT | Where-Object { $m = & $mm $_.Hora; $m -ge 1380 -or $m -lt 120 })
    & $lnT 'NY 4-7 am' @($vvT | Where-Object { $m = & $mm $_.Hora; $m -ge 240 -and $m -lt 420 })
    & $lnT 'superposicion 5-9 am' @($vvT | Where-Object { $m = & $mm $_.Hora; $m -ge 300 -and $m -lt 540 })
    & $lnT 'silver bullet 7-8 am' @($vvT | Where-Object { $m = & $mm $_.Hora; $m -ge 420 -and $m -lt 480 })
    & $lnT 'fuera de las killzones' @($vvT | Where-Object { $m = & $mm $_.Hora; -not ($m -ge 1380 -or $m -lt 120 -or ($m -ge 240 -and $m -lt 540)) })
    # noticias
    $fCtx = Join-Path (Split-Path $reg -Parent) 'contexto_btc.txt'
    $ev = @(); if (Test-Path $fCtx) { foreach ($l in (Get-Content $fCtx -Encoding UTF8)) { if ($l -match '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s*\|\s*(.+)$') { $ev += [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm', $inv) } } }
    if ($ev.Count) {
        $cerca = { param($t) foreach ($x in $ev) { if ([Math]::Abs(($t - $x).TotalMinutes) -le 30) { return $true } }; $false }
        "Noticias ({0} eventos en contexto_btc.txt, +-30 min):" -f $ev.Count
        & $lnT 'cerca de una noticia' @($vvT | Where-Object { & $cerca $_.Hora })
        & $lnT 'lejos de noticias' @($vvT | Where-Object { -not (& $cerca $_.Hora) })
    }
}
# candado diario
$cand = @()
if ($ez.Count) { $cand += , @('ESTILO ZALO', @($ez | Sort-Object Hora)) }
if (Test-Path (Join-Path $reg 'zeta_cierres.csv')) { $cand += , @('Zeta en vivo', @($cierres | ForEach-Object { [pscustomobject]@{ Hora = [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); Usd = [double]::Parse($_.neto_usd, $inv) } } | Sort-Object Hora)) }
foreach ($cd in $cand) {
    $x = @($cd[1]); if (-not $x.Count) { continue }
    $res2 = foreach ($meta in 0, 2, 5) {
        $tot = 0.0; foreach ($g in ($x | Group-Object { $_.Hora.Date })) { $dia = 0.0; foreach ($y in $g.Group) { if ($meta -gt 0 -and $dia -ge $meta) { break }; $dia += $y.Usd }; $tot += $dia }
        "{0} {1}" -f $(if ($meta) { "parar en +`$$meta" } else { 'seguir siempre' }), (& $pl $tot)
    }
    "Candado diario ({0}, {1} operaciones): {2}" -f $cd[0], $x.Count, ($res2 -join ' | ')
}
