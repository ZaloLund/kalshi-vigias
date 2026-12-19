# zeta_promedio_ver.ps1 - muestra PROMEDIO CASI CERRADO (solo sombra, aparte de las 195 del interruptor). Solo lee. Lo llama kalshi_zeta.ps1.
# Veredicto con 100 entradas limpias: neto en verde en las dos mitades y anti-suerte contando esta prueba (1 - 0.05/196), remuestreando dias. Precio = ask 2 s despues.
param([string]$Reg = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
. (Join-Path $PSScriptRoot 'zeta_salidas.ps1')
$fP = Join-Path $Reg 'zeta_promedio.csv'; $fR = Join-Path $Reg 'zeta_promedio_resultados.csv'
if (-not (Test-Path $fP)) { 'PROMEDIO CASI CERRADO (solo sombra): todavia sin ventanas.'; return }
$nu = { param($x) [double]::Parse($x, $inv) }; $rs = @{}; if (Test-Path $fR) { Import-Csv $fR | ForEach-Object { $rs[$_.ticker] = $_ } }
$w = @(Import-Csv $fP); $sg = { param($x) $x.ToString('+0.0;-0.0;0.0', $inv) }
"=== PROMEDIO CASI CERRADO (solo sombra, no compra): $($w.Count) ventanas: $((@($w | Group-Object estado | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) $($_.Count)" })) -join ' | ') ==="
$en = @($w | Where-Object { $_.estado -eq 'entra' -and $rs[$_.ticker] } | Sort-Object hora | ForEach-Object { $g = ($rs[$_.ticker].resultado -eq 'yes') -eq ($_.lado -eq 'Up'); $a = & $nu $_.ask2_c; $a1 = & $nu $_.ask_c
        $pg = if ($g) { 100 } else { 0 }; [pscustomobject]@{ Dia = $_.hora.Substring(0, 10); G = $g; A = $a; Net = $pg - $a - [SalZ]::Com($a); N0 = $pg - $a1 - [SalZ]::Com($a1) } })
if ($en.Count) {
    $m = ($en | Measure-Object Net -Average).Average; $k = [Math]::Floor($en.Count / 2); $h1 = if ($k) { ($en[0..($k - 1)] | Measure-Object Net -Average).Average } else { 0.0 }; $h2 = ($en[$k..($en.Count - 1)] | Measure-Object Net -Average).Average
    "  Entradas: $(@($en | Where-Object G).Count) de $($en.Count) ganadas, ask medio $((($en | Measure-Object A -Average).Average).ToString('0.0', $inv))c, neto $(& $sg $m)c por contrato con el ask de 2 s despues ($(& $sg (($en | Measure-Object N0 -Average).Average))c con el del momento)"
    if ($en.Count -ge 100) { $di = @($en | Group-Object Dia); $p = [SalZ]::Suerte([int[]]@($di | ForEach-Object { $_.Count }), [double[]]@($di | ForEach-Object { ($_.Group | Measure-Object Net -Sum).Sum }), 20000); $um = 1 - 0.05 / 196
        "  Mitades $(& $sg $h1)c / $(& $sg $h2)c, anti-suerte $($p.ToString('0.0000', $inv)) (hace falta $($um.ToString('0.0000', $inv))): $(if ($h1 -gt 0 -and $h2 -gt 0 -and $p -ge $um) { 'PASA (antes de comprar, preguntarle a Zalo)' } else { 'NO PASA: se cierra, sin variantes' })"
    } else { "  Sin veredicto hasta 100 entradas limpias (van $($en.Count))." }
} else { '  Sin entradas con resultado todavia.' }
# La chance, contra el resultado y contra el libro: todas las ventanas con dato bueno, entren o no
$bu = @($w | Where-Object { $_.estado -in 'entra', 'no entra', 'no se lleno' -and $_.chance_up_c -and $rs[$_.ticker] } | ForEach-Object { [pscustomobject]@{ P = & $nu $_.chance_up_c; L = ((& $nu $_.up_ask) + 100 - (& $nu $_.dn_ask)) / 2; Y = $(if ($rs[$_.ticker].resultado -eq 'yes') { 100.0 } else { 0.0 }); D = $(if ($rs[$_.ticker].valor_final) { (& $nu $rs[$_.ticker].valor_final) - (& $nu $_.estimado) }); Er = & $nu $_.error } })
if ($bu.Count) { $bd = @($bu | Where-Object { $null -ne $_.D })   # Kalshi a veces deja el valor final vacio
    $br = { param($c) ($bu | ForEach-Object { [Math]::Pow(($_.$c - $_.Y) / 100, 2) } | Measure-Object -Average).Average.ToString('0.0000', $inv) }
    "  La chance en $($bu.Count) ventanas buenas: error de la chance $(& $br 'P') vs error del precio del libro $(& $br 'L') (mas chico es mejor)"
    "  Promedio estimado vs el oficial: se corre $(& $sg ($bd | Measure-Object D -Average).Average) dolares de media; error tipico $([Math]::Sqrt(($bd | ForEach-Object { $_.D * $_.D } | Measure-Object -Average).Average).ToString('0.0', $inv)), la formula esperaba $((($bu | Measure-Object Er -Average).Average).ToString('0.0', $inv))"
    foreach ($t in @(0, 10), @(10, 30), @(30, 50), @(50, 70), @(70, 90), @(90, 100.01)) { $g = @($bu | Where-Object { $_.P -ge $t[0] -and $_.P -lt $t[1] }); if ($g.Count) { "    chance de Up {0,2}-{1,3}c: n={2,4} | decia {3,5}c | salio Up {4,5}%" -f $t[0], [int]$t[1], $g.Count, ($g | Measure-Object P -Average).Average.ToString('0.0', $inv), ($g | Measure-Object Y -Average).Average.ToString('0.0', $inv) } }
}
