# estudio_historico.ps1 - pasa el CODIGO REAL de las senales de Zeta (zeta.ps1 + zeta_niveles.ps1, sin copiarlo) por los ultimos 60 dias.
# Plata de MENTIRA: no opera, no anota nada en registros. Simula el reloj y el libro minuto a minuto con los precios reales de Kalshi
# (bajar_kalshi_min.ps1) y junta cada entrada que la sombra hubiera anotado. Sin las senales que viven dentro del minuto (ADELANTO, JAK ZONA).
# Uso: estudio_historico.ps1 -Kmin k.csv -Velas v.csv -Salida h.csv [-Procesos 10]      (se reparte solo en procesos por dias)
# -Solo Fvg-Revisar: corre una sola funcion de senales (18/12)
param([string]$Kmin, [string]$Velas, [string]$Salida, [int]$Procesos = 10, [long]$Desde = 0, [long]$Hasta = 0, [string]$V15 = '', [string]$V60 = '', [string]$Solo = '')
$ErrorActionPreference = 'Stop'; $invH = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $invH
if (-not $Hasta) {
    # --- jefe: baja velas de 15 min y 1 h y reparte los dias ---
    function Bajar([int]$seg, [long]$u0, [long]$u1, [string]$f) {
        $d = @{}; $a = $u0
        while ($a -lt $u1) { $b = [Math]::Min($u1, $a + $seg * 290); $r = $null
            foreach ($k in 1..5) { try { $r = Invoke-RestMethod ('https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity={0}&start={1}&end={2}' -f $seg, [DateTimeOffset]::FromUnixTimeSeconds($a).ToString('yyyy-MM-ddTHH:mm:ssZ', $invH), [DateTimeOffset]::FromUnixTimeSeconds($b).ToString('yyyy-MM-ddTHH:mm:ssZ', $invH)) -Headers @{ 'User-Agent' = 'vigia-script' } -TimeoutSec 15; break } catch { Start-Sleep ($k * 2) } }
            foreach ($x in $r) { $d[[long]$x[0]] = $x -join ',' }; $a = $b; Start-Sleep -Milliseconds 120 }
        [IO.File]::WriteAllLines($f, [string[]]@($d.Keys | Sort-Object | ForEach-Object { $d[$_] }))
    }
    $c0 = [long]::MaxValue; $c1 = 0L; foreach ($l in [IO.File]::ReadLines($Kmin)) { if ($l[0] -ne '1') { continue }; $c = [long]$l.Substring(0, 10); if ($c -lt $c0) { $c0 = $c }; if ($c -gt $c1) { $c1 = $c } }
    $v15f = "$Salida.v15"; $v60f = "$Salida.v60"; Bajar 900 ($c0 - 300 * 900) $c1 $v15f; Bajar 3600 ($c0 - 300 * 3600) $c1 $v60f
    $z = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'); $dias = @(); $t = $c0 - 900; $dia = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($t).UtcDateTime, $z).Date
    $cor = @($t); while ($true) { $dia = $dia.AddDays(1); $u = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc($dia, $z)).ToUnixTimeSeconds(); if ($u -ge $c1) { break }; $cor += $u }; $cor += $c1
    $n = $cor.Count - 1; $pp = @(); $q0 = 0
    for ($k = 1; $k -le $Procesos; $k++) { $q1 = [int][Math]::Round($n * $k / $Procesos); if ($q1 -le $q0) { continue }
        $pp += Start-Process powershell -PassThru -WindowStyle Hidden -RedirectStandardError "$Salida.$k.err" -ArgumentList ("-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Kmin `"$Kmin`" -Velas `"$Velas`" -Salida `"$Salida.$k`" -Desde $($cor[$q0]) -Hasta $($cor[$q1]) -V15 `"$v15f`" -V60 `"$v60f`"" + $(if ($Solo) { " -Solo `"$Solo`"" })); $q0 = $q1 }
    $pp | Wait-Process
    $sw = New-Object IO.StreamWriter($Salida, $false); $sw.WriteLine('t,cierre,ticker,senal,lado,ask,min_rest,gana'); $tot = 0
    for ($k = 1; $k -le $Procesos; $k++) { if (Test-Path "$Salida.$k") { foreach ($l in [IO.File]::ReadLines("$Salida.$k")) { $sw.WriteLine($l); $tot++ } } else { "OJO: el proceso $k no dejo nada" }; $er = Get-Item "$Salida.$k.err" -ErrorAction SilentlyContinue; if ($er -and $er.Length) { "ERROR proceso ${k}:"; Get-Content $er.FullName -TotalCount 5 } }
    $sw.Close(); "entradas: $tot"; return
}
# --- obrero: carga zeta.ps1 hasta la vuelta principal en una carpeta temporal (no toca registros) ---
$tmpH = Join-Path ([IO.Path]::GetTempPath()) "zhist_$PID"; [void](New-Item -ItemType Directory -Force "$tmpH\tools", "$tmpH\registros")
$txt = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'zeta.ps1')); $corte = $txt.IndexOf('# --- vuelta principal ---'); if ($corte -lt 0) { throw 'no encuentro la vuelta principal en zeta.ps1' }
[IO.File]::WriteAllText("$tmpH\tools\zeta_corta.ps1", $txt.Substring(0, $corte), (New-Object Text.UTF8Encoding $true)); Get-ChildItem $PSScriptRoot -Filter 'zeta_*.ps1' | Copy-Item -Destination "$tmpH\tools"
$pKmin = $Kmin; $pVelas = $Velas; $pSal = $Salida; $pDes = $Desde; $pHas = $Hasta; $p15 = $V15; $p60 = $V60; $pSolo = $Solo
. "$tmpH\tools\zeta_corta.ps1" -SinCelular
if ($pSolo) { foreach ($fn in 'Senales-Velas', 'Bang-Revisar', 'Rocket-Revisar', 'Compresion-Revisar', 'Subidon-Revisar', 'Apertura-Revisar', 'Bart-Revisar', 'Reversion-Revisar', 'Spring-Revisar', 'Nivel-Revisar', 'Orb-Revisar', 'Confirmada-Revisar', 'Soporte-Revisar', 'Fvg-Revisar') { if ($fn -ne $pSolo) { Set-Item "function:$fn" { } } } }   # 18/12: una sola senal, mas rapido
function Anotar { }; function Guardar-Banca { }; function Guardar-Abierta { }; function Celular { }
$script:simT = [datetime]'2026-01-01'
function Get-Date { param([string]$Format) if ($Format) { $script:simT.ToString($Format, $invH) } else { $script:simT } }
$zLA = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
$leer = { param($f) $o = New-Object 'System.Collections.Generic.List[object]'; foreach ($l in [IO.File]::ReadLines($f)) { if ($l[0] -ne '1') { continue }; $x = $l.Split(','); $o.Add([object[]]@([long]$x[0], [double]::Parse($x[1], $invH), [double]::Parse($x[2], $invH), [double]::Parse($x[3], $invH), [double]::Parse($x[4], $invH), [double]::Parse($x[5], $invH))) }; , $o }
$a1 = & $leer $pVelas; $a15 = & $leer $p15; $a60 = & $leer $p60
$ix = @{}; for ($i = 0; $i -lt $a1.Count; $i++) { $ix[[long]$a1[$i][0]] = $i }
$pre = @{}; $ven = @{}
foreach ($l in [IO.File]::ReadLines($pKmin)) { if ($l[0] -ne '1') { continue }; $c = [long]$l.Substring(0, 10); if ($c -le $pDes - 7200 -or $c -gt $pHas) { continue }; $x = $l.Split(','); if ($x[3] -eq '') { continue }
    $pre[[long]$x[4]] = @([double]::Parse($x[5], $invH), [double]::Parse($x[6], $invH)); if (-not $ven.ContainsKey($c)) { $ven[$c] = [pscustomobject]@{ ticker = $x[1]; gana = $x[2]; K = [double]::Parse($x[3], $invH) } } }
$cuantas = { param($a, [long]$t, [int]$seg) $lo = 0; $hi = $a.Count; while ($lo -lt $hi) { $m0 = [int][Math]::Floor(($lo + $hi) / 2); if ([long]$a[$m0][0] -lt $t) { $lo = $m0 + 1 } else { $hi = $m0 } }; $lo }   # cuantas empezaron antes de t
$script:sal0 = New-Object 'System.Collections.Generic.List[string]'
for ($t = $pDes - 3600; $t -lt $pHas; $t += 60) {
    $i = $ix[[long]($t - 60)]; if ($null -eq $i -or $i -lt 290 -and $i -lt 100) { continue }
    $cie = [long]([Math]::Floor($t / 900) + 1) * 900; $w = $ven[$cie]; if (-not $w) { continue }
    $segR = $cie - $t - 1; $u = $a1[$i]
    $script:simT = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($t + 1).UtcDateTime, $zLA)
    $script:velas1 = @($a1.GetRange([Math]::Max(0, $i - 288), [Math]::Min(289, $i + 1))) + @(, [object[]]@($t, $u[4], $u[4], $u[4], $u[4], 0.0))
    if ($t % 900 -eq 0 -or -not $script:zonas.Count) {
        $niv = @(); $ref = 0.0
        foreach ($g in @(900, $a15), @(3600, $a60)) { $n9 = & $cuantas $g[1] $t $g[0]; if ($n9 -and [long]$g[1][$n9 - 1][0] + $g[0] -gt $t) { $n9-- }   # solo cerradas + la que recien empieza
            $vg = @($g[1].GetRange([Math]::Max(0, $n9 - 289), [Math]::Min(289, $n9))) + @(, [object[]]@($t, $u[4], $u[4], $u[4], $u[4], 0.0))
            for ($k = 2; $k -lt $vg.Count - 2; $k++) { $hi9 = $vg[$k][2]; $lo9 = $vg[$k][1]
                if ($vg[$k - 2][2] -lt $hi9 -and $vg[$k - 1][2] -lt $hi9 -and $vg[$k + 1][2] -lt $hi9 -and $vg[$k + 2][2] -lt $hi9) { $niv += $hi9 }; if ($vg[$k - 2][1] -gt $lo9 -and $vg[$k - 1][1] -gt $lo9 -and $vg[$k + 1][1] -gt $lo9 -and $vg[$k + 2][1] -gt $lo9) { $niv += $lo9 } }
            if ($g[0] -eq 3600) { $script:velas60 = $vg }; $ref = $u[4] }
        $zz = @(); foreach ($n9 in ($niv | Where-Object { [Math]::Abs($_ - $ref) / $ref -le 0.015 } | Sort-Object)) { if (-not $zz.Count -or ($n9 - $zz[-1]) / $n9 -gt 0.0005) { $zz += $n9 } }; $script:zonas = $zz
    }
    $s2 = 0.0; $nn = 0; for ($k = [Math]::Max(1, $i - 59); $k -le $i; $k++) { $rr9 = ($a1[$k][4] - $a1[$k - 1][4]) / $a1[$k - 1][4] * 100; $s2 += $rr9 * $rr9; $nn++ }; if ($s2 -gt 0) { $script:sd1 = [Math]::Sqrt($s2 / $nn) }
    $script:m = $w; $script:strike = $w.K; $script:cierreU = [DateTimeOffset]::FromUnixTimeSeconds($cie).UtcDateTime; $script:spot = $u[4]; $script:desf = 0.0
    $pq = $pre[[long]($t + 60)]; $ua = 100.0; $ub = 0.0; if ($pq) { $ua = $pq[0]; $ub = $pq[1] } elseif ($segR -ge 180) { $ua = 1000.0; $ub = -900.0 }   # sin precio: no entra
    $script:libro = [pscustomobject]@{ T = $script:simT; Tk = $w.ticker; UpBid = $ub; UpAsk = $ua; DnBid = 100 - $ua; DnAsk = 100 - $ub }
    [void](Velas-Sombra $segR (Justo $script:spot $segR) $false)
    if ($t -ge $pDes) { foreach ($e in $script:sv) { $script:sal0.Add(('{0},{1},{2},{3},{4},{5},{6},{7}' -f $t, $cie, $e.Tk, $e.S, $e.Lado, $e.P.ToString('0.0', $invH), $e.Mr.ToString('0.0', $invH), [int](($w.gana -eq 'yes') -eq ($e.Lado -eq 'Up')))) } }
    $script:sv.Clear()
}
[IO.File]::WriteAllLines($pSal, $script:sal0); Remove-Item -Recurse -Force $tmpH
