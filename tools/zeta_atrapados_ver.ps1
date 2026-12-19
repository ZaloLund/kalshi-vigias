# zeta_atrapados_ver.ps1 - ATRAPADOS, SOLO DOWN (sombra, sin compras): cuantos casos van y, UNA sola vez con los primeros 450, el veredicto. Solo lee.
# Antes de los 450 no muestra resultados a proposito, para no decidir antes. Pasa si el neto y la diferencia contra el control son positivos con margen de 95% que no toque cero. 18/12 17:41: de 100 a 450 con 0 resultados vistos (con 100 el margen era +-9c). No se vuelve a mover.
param([string]$Archivo = '', [int]$Casos = 450)
$inv = [Globalization.CultureInfo]::InvariantCulture; if (-not $Archivo) { $Archivo = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros\zeta_atrapados.csv' }
if (-not (Test-Path $Archivo)) { 'ATRAPADOS, SOLO DOWN (sombra, no compra): todavia sin ventanas.'; return }
$w = @(Import-Csv $Archivo | Sort-Object { [long]$_.cierre }); $c = @($w | Where-Object { $_.estado -eq 'caso' })
"=== ATRAPADOS, SOLO DOWN (sombra, no compra): $($c.Count) casos de $Casos, en $($w.Count) ventanas | $((@($w | Group-Object estado | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) $($_.Count)" })) -join ', ') ==="
if ($c.Count -lt $Casos) { '  Sin veredicto ni resultados hasta completar los casos.'; return }
$c = @($c[0..($Casos - 1)]); $fin = [long]$c[-1].cierre; $net = { param([double]$a, $g) 100 * [int]$g - $a - 7 * $a / 100 * (1 - $a / 100) }
$g = @{}; foreach ($r in $w) { if ($r.estado -ne 'sin senal' -or [long]$r.cierre -gt $fin) { continue }; foreach ($m in 3..15) { $s = $r."a$m"; if (-not $s) { continue }; $a = [double]::Parse($s, $inv); $k = "$m|$([Math]::Floor($a / 10))"; if (-not $g.ContainsKey($k)) { $g[$k] = @(0, 0.0) }; $g[$k][0]++; $g[$k][1] += (& $net $a $r.gana_down) } }
$x = @(foreach ($r in $c) { $a = [double]::Parse($r.ask_senal_c, $inv); $n = & $net $a $r.gana_down; $q = $g["$($r.min_senal)|$([Math]::Floor($a / 10))"]; [pscustomobject]@{ Dia = $r.cierre_la.Substring(0, 10); G = [int]$r.gana_down; A = $a; N = $n; D = $(if ($q) { $n - $q[1] / $q[0] }); T = $(if ($r.btc_24h_pct) { [double]::Parse($r.btc_24h_pct, $inv) }) } })
$med = { param($l, $k) $n = $l.Count; $m = ($l | Measure-Object $k -Average).Average; $e1 = [Math]::Sqrt(($l | ForEach-Object { ($_.$k - $m) * ($_.$k - $m) } | Measure-Object -Sum).Sum / ($n - 1) / $n)
    $e2 = [Math]::Sqrt(($l | Group-Object Dia | ForEach-Object { $s = ($_.Group | ForEach-Object { $_.$k - $m } | Measure-Object -Sum).Sum; $s * $s } | Measure-Object -Sum).Sum) / $n; [pscustomobject]@{ M = $m; E = 1.96 * [Math]::Max($e1, $e2); N = $n } }
$a = & $med $x 'N'; $b = & $med @($x | Where-Object { $null -ne $_.D }) 'D'; $sg = { param($v) $v.ToString('+0.0;-0.0;0.0', $inv) }
"  Acierta $(($x | Measure-Object G -Sum).Sum) de $($x.Count), paga $((($x | Measure-Object A -Average).Average).ToString('0.0', $inv))c | neto $(& $sg $a.M)c (margen 95% +-$($a.E.ToString('0.0', $inv))) | contra el control $(& $sg $b.M)c (+-$($b.E.ToString('0.0', $inv)), $($b.N) casos con control)"
"  BTC en 24 h, promedio en los casos: $(& $sg ($x | Where-Object { $null -ne $_.T } | Measure-Object T -Average).Average)% (solo dato)"
if ($a.M - $a.E -gt 0 -and $b.M - $b.E -gt 0) { '  VEREDICTO: PASA. No compra sola: verlo con Zalo.' } else { '  VEREDICTO: NO PASA, se cierra.' }
