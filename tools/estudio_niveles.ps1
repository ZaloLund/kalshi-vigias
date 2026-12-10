# estudio_niveles.ps1 - repite SOPORTE Y RESISTENCIA (zeta_niveles.ps1) sobre lo ya pasado, con el libro REAL de Kalshi que Zeta
# guardo cada ~1 s (registros/logs/*_zeta.csv). Plata de MENTIRA: no opera. Cada vela cerrada se evalua solo con lo que se sabia
# en ese momento; la compra se anota al ask real 2 s despues del cierre de la vela. Deja el detalle en -Salida (csv).
# Uso: estudio_niveles.ps1 [-Desde '2026-12-07 18:00'] [-Salida .tmp\niveles.csv] [-Ver]   (hora de Los Angeles)
param([string]$Desde = '2026-12-07 18:00', [string]$Salida = '', [switch]$Ver)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent; $reg = Join-Path $base 'registros'; $h = @{ 'User-Agent' = 'vigia-script' }
$tz = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
. (Join-Path $PSScriptRoot 'zeta_niveles.ps1')
function Bajar([int]$seg, [long]$u0, [long]$u1) {
    $d = @{}; $a = $u0
    while ($a -lt $u1) {
        $b = [Math]::Min($u1, $a + $seg * 290); $url = 'https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity={0}&start={1}&end={2}' -f $seg, [DateTimeOffset]::FromUnixTimeSeconds($a).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), [DateTimeOffset]::FromUnixTimeSeconds($b).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)
        $r = Invoke-RestMethod $url -Headers $h -TimeoutSec 15; foreach ($x in $r) { $d[[long]$x[0]] = $x }; $a = $b; Start-Sleep -Milliseconds 150
    }
    , @($d.Keys | Sort-Object | ForEach-Object { , $d[$_] })
}
$u0 = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Desde, 'yyyy-MM-dd HH:mm', $inv), $tz)).ToUnixTimeSeconds(); $u1 = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$todas = Bajar 60 ($u0 - 290 * 60) $u1; $script:velas60 = Bajar 3600 ($u0 - 280 * 3600) $u1
Write-Output "velas de 1 min: $($todas.Count) | de 1 h: $($script:velas60.Count)"
# libro por ticker
$lib = @{}; $porMin = @{}; $s0 = $Desde + ':00'
foreach ($a in @(Get-ChildItem (Join-Path $reg 'logs') -Filter '*_zeta.csv' -ErrorAction SilentlyContinue) + @(Get-Item (Join-Path $reg 'zeta_seg_log.csv') -ErrorAction SilentlyContinue)) {
    foreach ($ln in [IO.File]::ReadLines($a.FullName)) {
        if ($ln.Length -lt 20 -or $ln[0] -ne '2' -or [string]::CompareOrdinal($ln.Substring(0, 19), $s0) -lt 0) { continue }
        $x = $ln.Split(','); if (-not $lib.ContainsKey($x[1])) { $lib[$x[1]] = New-Object System.Collections.Generic.List[object] }
        # hora, up_bid, up_ask, down_bid, down_ask, spot, min_rest
        $fila = [object[]]@($x[0].Substring(0, 19), [double]::Parse($x[2], $inv), [double]::Parse($x[3], $inv), [double]::Parse($x[4], $inv), [double]::Parse($x[5], $inv), [double]::Parse($x[6], $inv), [double]::Parse($x[8], $inv)); $lib[$x[1]].Add($fila)
        $mk = $x[0].Substring(0, 16); if (-not $porMin.ContainsKey($mk)) { $porMin[$mk] = New-Object System.Collections.Generic.List[string] }; if (-not $porMin[$mk].Contains($x[1])) { $porMin[$mk].Add($x[1]) }
    }
}
foreach ($k in @($lib.Keys)) { $lib[$k] = @($lib[$k] | Sort-Object { $_[0] }) }
Write-Output "ventanas con libro: $($lib.Count)"
$res = @{}; function Resultado([string]$tk) { if ($res.ContainsKey($tk)) { return $res[$tk] }; try { $r = (Invoke-RestMethod "https://api.elections.kalshi.com/trade-api/v2/markets/$tk" -Headers $h -TimeoutSec 8).market.result; if ($r -in 'yes', 'no') { $res[$tk] = $r; return $r } } catch { }; $null }
$Cc = { param($c) $q = $c / 100; [Math]::Ceiling(7 * $q * (1 - $q) - 1e-9) }
$fuera = 0; $filas = New-Object System.Collections.Generic.List[object]; $hechos = @{}
for ($i = 100; $i -lt $todas.Count - 1; $i++) {
    if ([long]$todas[$i][0] -lt $u0) { continue }
    $script:velas1 = @($todas[([Math]::Max(0, $i - 288))..($i + 1)])   # $i = recien cerrada; $i+1 ocupa el lugar de la vela en curso (no se mira)
    foreach ($s in @(Soporte-Revisar)) {
        if (-not $s) { continue }
        $hl = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds([long]$todas[$i][0] + 62).UtcDateTime, $tz); $ht = $hl.ToString('yyyy-MM-dd HH:mm:ss', $inv); $tope = $hl.AddSeconds(15).ToString('yyyy-MM-dd HH:mm:ss', $inv)
        if ($Ver) { "  {0} {1} {2} | {3}" -f $ht, $s.S, $s.Lado, $s.Det }
        $entra = $null; foreach ($tk in @($porMin[$ht.Substring(0, 16)])) { if (-not $tk) { continue }; foreach ($q in $lib[$tk]) { if ([string]::CompareOrdinal($q[0], $ht) -ge 0) { if ([string]::CompareOrdinal($q[0], $tope) -le 0) { $entra = $q; $tkE = $tk }; break } }; if ($entra) { break } }
        if (-not $entra) { $fuera++; continue }
        $up = $s.Lado -eq 'Up'; $pe = if ($up) { $entra[2] } else { $entra[4] }
        if ($pe -lt 20 -or $pe -gt 60 -or $entra[6] -lt 3) { continue }
        $cl = "$tkE|$($s.S)|$($s.Lado)"; if ($hechos.ContainsKey($cl)) { continue }; $hechos[$cl] = 1   # una por ventana, senal y lado
        $rr = Resultado $tkE; if (-not $rr) { continue }
        $ce = & $Cc $pe; $agu = $(if (($rr -eq 'yes') -eq $up) { 100 } else { 0 }) - $pe - $ce; $c75 = $agu; $cNi = $agu; $cMix = $agu; $h75 = $false; $hNi = $false; $hMix = $false
        $meta = Nivel-Siguiente $s.Lado $entra[5]
        foreach ($q in $lib[$tkE]) {
            if ([string]::CompareOrdinal($q[0], $entra[0]) -le 0) { continue }
            $b = if ($up) { $q[1] } else { $q[3] }; if ($b -le 0) { continue }
            $ll = $meta -gt 0 -and $(if ($up) { $q[5] -ge $meta } else { $q[5] -le $meta }); $ven = $b - $pe - $ce - (& $Cc $b)
            if (-not $h75 -and $b -ge 75) { $c75 = $ven; $h75 = $true }
            if (-not $hNi -and $ll) { $cNi = $ven; $hNi = $true }
            if (-not $hMix -and ($ll -or $b -ge 75)) { $cMix = $ven; $hMix = $true }
            if ($h75 -and $hNi) { break }
        }
        $filas.Add([pscustomobject]@{ Hora = $ht; Ticker = $tkE; S = $s.S; Lado = $s.Lado; P = $pe; Agu = $agu; C75 = $c75; Nivel = $cNi; Mixta = $cMix; Meta = [Math]::Round($meta); Llego = $hNi; Practica = ($ht -ge '2026-12-09 19:45:00' -and $ht -le '2026-12-09 21:45:00'); Det = $s.Det })
    }
}
Write-Output "compras: $($filas.Count) (sin libro a esa hora: $fuera)"
if ($Salida) { $filas | Export-Csv $Salida -NoTypeInformation -Encoding UTF8 }
$av = { param($z, $k) (($z | Measure-Object $k -Average).Average).ToString('+0.0;-0.0', $inv) }
$lin = { param($nom, $z) "  {0,-30} n={1,3} | gana al cierre {2,3}% | aguantar {3,6}c | cash 75 {4,6}c | nivel {5,6}c | nivel o 75 {6,6}c" -f $nom, $z.Count, [Math]::Round(@($z | Where-Object { $_.Agu -gt 0 }).Count / $z.Count * 100), (& $av $z 'Agu'), (& $av $z 'C75'), (& $av $z 'Nivel'), (& $av $z 'Mixta') }
foreach ($t in @(@('ANTES de la practica de Zalo (la prueba limpia)', $false), @('DURANTE la practica (de ahi salieron las ideas: no cuenta)', $true))) {
    $z = @($filas | Where-Object { $_.Practica -eq $t[1] }); if (-not $z.Count) { continue }
    "$($t[0]):"; foreach ($g in ($z | Group-Object S | Sort-Object Name)) { & $lin $g.Name @($g.Group) }; & $lin 'todas' $z
}
