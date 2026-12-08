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

$banca = 50.0; $fB = Join-Path $reg 'zeta_banca.csv'
if (Test-Path $fB) { $u = Import-Csv $fB | Select-Object -Last 1; if ($u) { $banca = & $D $u.banca_usd } }
$abierta = $null; $fA = Join-Path $reg 'zeta_abierta.csv'
if (Test-Path $fA) { $abierta = Import-Csv $fA | Select-Object -First 1 }
$fC = Join-Path $reg 'zeta_cierres.csv'
$rows = @()
if (Test-Path $fC) {
    $rows = @(Import-Csv $fC | Where-Object { [datetime]::ParseExact($_.hora_cierre, 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $n = [int]$_.contratos; $P = & $D $_.entrada_c; $comE = & $D $_.comision_entrada_usd
        $r = Resultado $_.ticker; $fin = if ($r) { if (($r -eq 'yes') -eq ($_.lado -eq 'Up')) { 100 } else { 0 } } else { -1 }
        $alt = { param($b) if ($b -gt 0) { $n * ($b - $P) / 100 - $comE - (ComOrden $n $b) } elseif ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null } }
        [pscustomobject]@{ Regla = $_.regla; N = $n; P = $P; Neto = (& $D $_.neto_usd); Motivo = $_.motivo_salida
            B70 = (& $D $_.b70_c); B75 = (& $D $_.b75_c); B80 = (& $D $_.b80_c)
            F70 = (& $alt (& $D $_.b70_c)); F75 = (& $alt (& $D $_.b75_c)); F80 = (& $alt (& $D $_.b80_c)); Agu = $(if ($fin -ge 0) { $n * ($fin - $P) / 100 - $comE } else { $null }) }
    })
}
$tot = ($rows | Measure-Object Neto -Sum).Sum; if (-not $tot) { $tot = 0 }
$ac = @($rows | Where-Object { $_.Neto -gt 0 }).Count
$linea = "ZETA (BTC 15 min, banca de mentira `$50 desde el 7/12): banca `${0} | {1} operaciones, aciertos {2} | neto {3}{4}" -f $banca.ToString('0.00', $inv), $rows.Count, $(if ($rows.Count) { "$([Math]::Round($ac / $rows.Count * 100))%" } else { '-' }), (& $pl $tot), $(if ($abierta) { " | abierta: $($abierta.regla) $($abierta.lado) $($abierta.contratos) a $($abierta.entrada_c)c" } else { '' })
if ($Resumen) { $linea; return }
"=== ZETA: compra y vende con el libro real, valor justo del spot y salida decidida en cada vuelta (plata de MENTIRA) ==="
$linea
if (-not $rows.Count) { "Todavia sin operaciones cerradas." }
""
foreach ($g in ($rows | Group-Object Regla | Sort-Object Name)) {
    $x = @($g.Group); $ctr = ($x | Measure-Object N -Sum).Sum
    $sum = { param($k) $v = @($x | Where-Object { $null -ne $_.$k }); if ($v.Count) { & $pl (($v | Measure-Object $k -Sum).Sum) } else { '-' } }
    "{0,-10} {1,3} oper. | aciertos {2,3}% | neto {3} ({4}c por contrato) | el bid llego a 70c: {5}%, 75c: {6}%, 80c: {7}%" -f $g.Name, $x.Count, [Math]::Round(@($x | Where-Object { $_.Neto -gt 0 }).Count / $x.Count * 100), (& $pl (($x | Measure-Object Neto -Sum).Sum)), ((($x | Measure-Object Neto -Sum).Sum / $ctr * 100).ToString('+0.0;-0.0', $inv)), [Math]::Round(@($x | Where-Object { $_.B70 -gt 0 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.B75 -gt 0 }).Count / $x.Count * 100), [Math]::Round(@($x | Where-Object { $_.B80 -gt 0 }).Count / $x.Count * 100)
    "           salidas en sombra (mismas compras): Zeta {0} | fijo 70c {1} | fijo 75c {2} | fijo 80c {3} | aguantar siempre {4}" -f (& $pl (($x | Measure-Object Neto -Sum).Sum)), (& $sum 'F70'), (& $sum 'F75'), (& $sum 'F80'), (& $sum 'Agu')
}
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
    $ss = @(Import-Csv $fS | Where-Object { [datetime]::ParseExact($_.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv) -ge $desde } | ForEach-Object {
        $r = Resultado $_.ticker; if (-not $r) { return }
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
