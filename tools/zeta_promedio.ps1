# zeta_promedio.ps1 - PROMEDIO CASI CERRADO (16/12): una idea de entrada SOLO EN SOMBRA. No compra, no toca la banca y no entra en el interruptor.
# Kalshi liquida con el promedio de los ultimos 60 s. A 20 s del cierre 40 ya estan hechos: el libro podria seguir al precio del momento.
# REGLA FIJA (escrita antes de mirar datos; no se cambia): a 20 s del cierre, estimado = (40 x promedio del indice en esos 40 s + 20 x indice ahora) / 60;
#   error = sigma de 1 s (ultimos 5 min) x raiz(20^3/3) / 60; chance = Normal((estimado - objetivo) / error). Entra (en la sombra) del lado con
#   chance - ask - comision de 5c o mas, ask 10-90c y cantidad en el libro. Aguanta al cierre. Se juzga con el ask de 2 s despues de decidir.
# Indice = promedio de Coinbase, Kraken y Bitstamp (btc_segundo.ps1); solo lecturas con los 3. «dato tarde» (no cuenta): ultimo dato con mas de 3 s,
#   reloj corrido mas de 1 s (la demora medida con Coinbase), menos de 30 de los 40 segundos con dato, menos de 4 min de historia, o la decision salio con menos de 17 s por delante.
# Anota TODAS las ventanas: registros/zeta_promedio.csv (al decidir) y zeta_promedio_resultados.csv (resultado oficial, despues). Lo muestra zeta_promedio_ver.ps1.
param([int]$Minutos = 340, [string]$Reg = '')
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
$api = 'https://api.elections.kalshi.com/trade-api/v2'; $cabH = @{ 'User-Agent' = 'vigia-script' }
$fP = Join-Path $Reg 'zeta_promedio.csv'; $fR = Join-Path $Reg 'zeta_promedio_resultados.csv'; $fE = Join-Path $Reg '.btc_ws_estado.csv'
$CAB = 'hora,ticker,objetivo,seg_rest,dato_utc,dato_atraso_s,reloj_s,seg_con_dato,historia_s,prom40,indice,estimado,sigma_1s,error,chance_up_c,libro_utc,up_ask,up_cant,dn_ask,dn_cant,lado,ventaja_c,ask_c,cant,libro2_utc,ask2_c,cant2,estado,motivo'
function N2([double]$x, [string]$fm = '0.00') { $x.ToString($fm, $inv) }
function Hora-Utc([datetime]$t) { $t.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $inv) }
function Phi([double]$x) { $t = 1 / (1 + 0.2316419 * [Math]::Abs($x)); $dd = 0.3989422804 * [Math]::Exp(-$x * $x / 2); $p = $dd * $t * (0.3193815 + $t * (-0.3565638 + $t * (1.781478 + $t * (-1.821256 + $t * 1.330274)))); if ($x -ge 0) { 1 - $p } else { $p } }
function Com([double]$c) { if ($c -le 0 -or $c -ge 100) { 0.0 } else { 7 * ($c / 100) * (1 - $c / 100) } }
function Escribir([string]$f, [string]$cab, [string]$l) { if (-not (Test-Path $f)) { [IO.File]::WriteAllText($f, "$cab`r`n") }; [IO.File]::AppendAllText($f, "$l`r`n") }

# La cuenta, sola (para probarla): $lec = lecturas {T (utc), I, Op (utc de la ultima operacion)} en orden; $ya = ahora; $cie = cierre. Solo mira lecturas hasta $ya.
function Calcular($lec, [datetime]$ya, [datetime]$cie, [double]$obj) {
    $v = @($lec | Where-Object { $_.T -le $ya }); $o = @{ Ok = $false; Que = ''; Seg = 0; Hist = 0.0; Atraso = 999.0; Dato = $null }
    if ($v.Count -lt 2) { $o.Que = 'sin datos del indice'; return $o }
    $u = $v[-1]; $o.Dato = $u.T; $o.Atraso = [Math]::Max(($ya - $u.T).TotalSeconds, ($ya - $u.Op).TotalSeconds); $o.Ind = $u.I
    $d5 = @($v | Where-Object { ($ya - $_.T).TotalSeconds -le 300 }); $o.Hist = ($ya - $d5[0].T).TotalSeconds
    $s2 = 0.0; $st = 0.0   # sigma de 1 s: cambios al cuadrado / segundos (las lecturas vienen cada ~1 s, no exacto); un hueco de 5 s o mas no se usa
    for ($i = 1; $i -lt $d5.Count; $i++) { $dt = ($d5[$i].T - $d5[$i - 1].T).TotalSeconds; if ($dt -gt 0 -and $dt -lt 5) { $s2 += [Math]::Pow($d5[$i].I - $d5[$i - 1].I, 2); $st += $dt } }
    $o.Sig = if ($st -gt 0) { [Math]::Sqrt($s2 / $st) } else { 0.0 }
    $ini = $cie.AddSeconds(-60); $por = @{}   # un dato por segundo, como cuenta Kalshi
    foreach ($x in $v) { if ($x.T -gt $ini) { $por[[int][Math]::Floor(($x.T - $ini).TotalSeconds)] = $x.I } }
    $k40 = @($por.Keys | Where-Object { $_ -lt 40 }); $o.Seg = $k40.Count
    if ($k40.Count) { $sm = 0.0; foreach ($k in $k40) { $sm += $por[$k] }; $o.P40 = $sm / $k40.Count; $o.Est = (40 * $o.P40 + 20 * $u.I) / 60; $o.Err = $o.Sig * [Math]::Sqrt([Math]::Pow(20, 3) / 3) / 60
        $o.Up = 100 * $(if ($o.Err -gt 0) { Phi (($o.Est - $obj) / $o.Err) } elseif ($o.Est -ge $obj) { 1.0 } else { 0.0 }) }
    if ($o.Atraso -gt 3) { $o.Que = "indice con $(N2 $o.Atraso '0.0') s de atraso" } elseif ($o.Seg -lt 30) { $o.Que = "solo $($o.Seg) de 40 segundos con dato" } elseif ($o.Hist -lt 240) { $o.Que = 'menos de 4 min de historia' } elseif ($o.Err -le 0) { $o.Que = 'sin volatilidad medida' } else { $o.Ok = $true }
    $o
}
function Elegir([double]$up, $b) {   # el lado que mas ventaja deja entre los que cumplen; si ninguno cumple, el de mas ventaja y por que no
    $ll = @(foreach ($s in @(@('Up', $up, $b.UA, $b.UQ), @('Down', (100 - $up), $b.DA, $b.DQ))) { $vj = $s[1] - $s[2] - (Com $s[2])
        $q = if ($s[3] -lt 1) { 'sin cantidad en el libro' } elseif ($s[2] -lt 10 -or $s[2] -gt 90) { 'ask fuera de 10-90c' } elseif ($vj -lt 5) { 'ventaja de menos de 5c' } else { '' }
        [pscustomobject]@{ Lado = $s[0]; Ask = $s[2]; Cant = $s[3]; Vent = $vj; Que = $q } })
    $si = @($ll | Where-Object { -not $_.Que } | Sort-Object Vent -Descending); if ($si.Count) { $si[0] } else { @($ll | Sort-Object Vent -Descending)[0] }
}
if ($env:ZETA_PRUEBA) { return }   # para probar las cuentas sin prender la vuelta

function Foto([string]$tk) {   # el libro real: ask de un lado = 100 - el mejor bid del otro. La hora es la de llegada.
    $ob = (Invoke-RestMethod "$api/markets/$tk/orderbook?depth=10" -Headers $cabH -TimeoutSec 3).orderbook_fp; $t = [datetime]::UtcNow
    $mj = { param($l) $p = 0.0; $q = 0.0; foreach ($n in @($l)) { if ($n) { $c = [double]::Parse($n[0], $inv) * 100; if ($c -gt $p) { $p = $c; $q = [double]::Parse($n[1], $inv) } } }; , @($p, $q) }
    $y = & $mj $ob.yes_dollars; $n = & $mj $ob.no_dollars
    @{ T = $t; UA = 100 - $n[0]; UQ = $n[1]; DA = 100 - $y[0]; DQ = $y[1] }
}
$lecturas = New-Object System.Collections.Generic.List[object]; $ultH = ''; $reloj = 99.0
function Leer-Indice { try { $c = ([IO.File]::ReadAllLines($fE))[1].Split(','); if ($c[0] -eq $script:ultH) { return }; $script:ultH = $c[0]; if ($c[5] -ne '3') { return }
        $lecturas.Add([pscustomobject]@{ T = [DateTimeOffset]::Parse($c[0], $inv).UtcDateTime; I = [double]::Parse($c[4], $inv); Op = [DateTimeOffset]::Parse($c[6], $inv).UtcDateTime }); $script:reloj = [double]::Parse($c[7], $inv); while ($lecturas.Count -gt 600) { $lecturas.RemoveAt(0) } } catch { } }
$hechas = @{}; if (Test-Path $fP) { Import-Csv $fP | ForEach-Object { $hechas[$_.ticker] = 1 } }
$falta = New-Object System.Collections.Generic.List[string]; $con = @{}; if (Test-Path $fR) { Import-Csv $fR | ForEach-Object { $con[$_.ticker] = 1 } }; foreach ($k in $hechas.Keys) { if (-not $con[$k]) { $falta.Add($k) } }
$tRes = [datetime]::MinValue; $tMk = [datetime]::MinValue; $mk = $null; $cierre = [datetime]::MinValue; $fin = (Get-Date).AddMinutes($Minutos)
Write-Output "zeta_promedio (sombra): prendido, $($hechas.Count) ventanas de antes"
while ((Get-Date) -lt $fin) {
    Leer-Indice; $u = [datetime]::UtcNow; $sr = ($cierre - $u).TotalSeconds
    if ($sr -lt 0) { $mk = $null }
    if (-not $mk -and ($u - $tMk).TotalSeconds -ge 5) {   # mercado abierto con su objetivo ya fijado
        $tMk = $u; try { $mm = @((Invoke-RestMethod "$api/markets?series_ticker=KXBTC15M&status=open&limit=5" -Headers $cabH -TimeoutSec 4).markets | Sort-Object { [DateTimeOffset]::Parse($_.close_time, $inv) })[0]
            if ($mm -and $mm.floor_strike) { $cierre = [DateTimeOffset]::Parse($mm.close_time, $inv).UtcDateTime; if ($cierre -gt [datetime]::UtcNow) { $mk = $mm } } } catch { }
        continue
    }
    if ($mk -and -not $hechas[$mk.ticker] -and $sr -le 20 -and $sr -gt 0) {
        $tk = $mk.ticker; $obj = [double]$mk.floor_strike; $hechas[$tk] = 1; $falta.Add($tk)
        try {
            $f1 = Foto $tk; Leer-Indice; $ya = [datetime]::UtcNow; $c = Calcular $lecturas $ya $cierre $obj; $quedan = ($cierre - $ya).TotalSeconds; $e = $null; $f2 = $null; $a2 = 0.0; $q2 = 0.0
            if ($c.ContainsKey('Up')) { $e = Elegir $c.Up $f1 }
            $que = $c.Que; $estado = if (-not $c.Ok) { 'dato tarde' } elseif ([Math]::Abs($script:reloj) -gt 1) { $que = "reloj corrido $(N2 $script:reloj '0.0') s"; 'dato tarde' } elseif ($quedan -lt 17) { $que = "decidio a $(N2 $quedan '0.0') s"; 'dato tarde' } elseif ($e.Que) { $que = $e.Que; 'no entra' } else { 'entra' }
            $esp = 2000 - ([datetime]::UtcNow - $ya).TotalMilliseconds; if ($esp -gt 0) { Start-Sleep -Milliseconds ([int]$esp) }
            try { $f2 = Foto $tk } catch { }
            if ($f2 -and $e) { if ($e.Lado -eq 'Up') { $a2 = $f2.UA; $q2 = $f2.UQ } else { $a2 = $f2.DA; $q2 = $f2.DQ } }
            if ($estado -eq 'entra' -and (-not $f2 -or $q2 -lt 1 -or $a2 -ge 100)) { $estado = 'no se lleno'; $que = 'sin ask 2 s despues' }
            $v = @((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $tk, (N2 $obj), (N2 $quedan '0.0'), $(if ($c.Dato) { Hora-Utc $c.Dato }), (N2 $c.Atraso), (N2 $script:reloj), $c.Seg, (N2 $c.Hist '0'), $(if ($c.ContainsKey('P40')) { N2 $c.P40 }), $(if ($c.ContainsKey('Ind')) { N2 $c.Ind }), $(if ($c.ContainsKey('Est')) { N2 $c.Est }), $(if ($c.ContainsKey('Sig')) { N2 $c.Sig '0.000' }), $(if ($c.ContainsKey('Err')) { N2 $c.Err '0.000' }), $(if ($c.ContainsKey('Up')) { N2 $c.Up }),
                (Hora-Utc $f1.T), (N2 $f1.UA '0.0'), (N2 $f1.UQ '0'), (N2 $f1.DA '0.0'), (N2 $f1.DQ '0'), $(if ($e) { $e.Lado }), $(if ($e) { N2 $e.Vent }), $(if ($e) { N2 $e.Ask '0.0' }), $(if ($e) { N2 $e.Cant '0' }), $(if ($f2) { Hora-Utc $f2.T }), $(if ($f2 -and $e) { N2 $a2 '0.0' }), $(if ($f2 -and $e) { N2 $q2 '0' }), $estado, $que)
        } catch { $v = @((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $tk, (N2 $obj), (N2 $sr '0.0')) + @('') * 23 + @('error', ("$($_.Exception.Message)" -replace '[,\r\n]', ' ')) }
        Escribir $fP $CAB ($v -join ',')
        Write-Output "$($v[0]) $tk $($v[27]) $($v[28]) chance Up $($v[14])c, Up a $($v[16])c / Down a $($v[18])c"
    }
    if ($falta.Count -and ($u - $tRes).TotalSeconds -ge 10 -and ($sr -gt 40 -or $sr -lt 0)) {   # resultado oficial, nunca cerca de la decision
        $tRes = $u; $tk = $falta[0]; $falta.RemoveAt(0)
        try { $x = (Invoke-RestMethod "$api/markets/$tk" -Headers $cabH -TimeoutSec 4).market; if ($x.result -in 'yes', 'no') { Escribir $fR 'ticker,resultado,valor_final' "$tk,$($x.result),$($x.expiration_value)" } else { $falta.Add($tk) } } catch { $falta.Add($tk) }
    }
    Start-Sleep -Milliseconds $(if ($sr -gt 20 -and $sr -lt 20.3) { [int](($sr - 20) * 1000) + 1 } else { 250 })
}
