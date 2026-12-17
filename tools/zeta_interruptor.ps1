# zeta_interruptor.ps1 - EL INTERRUPTOR DE ZETA (16/12, pedido de Zalo: que opere sola). Plata de MENTIRA: nunca una orden real ni una cuenta.
# Corre al empezar cada corrida de la nube (nube_correr.ps1). Mira cada pareja senal + salida y PRENDE sola la que cumple TODO:
#   1. 100+ casos limpios en sombra (desde el 9/12 11:30 am; si una regla ya salio, solo los de despues) y neto positivo.
#   2. neto positivo en las dos mitades de esos casos.
#   3. neto positivo en los dos meses del historial, con 40+ casos en cada uno (15/10-14/11 y 15/11-8/12; tools/zeta_historia.csv, hecho con estudio_salidas.ps1).
#   4. anti-suerte: P(media > 0) con historial + sombra, remuestreando dias (20 dias o mas), >= 1 - 0.05 / (TODAS las parejas miradas).
# Una salida por senal (la de mejor P). Si no pasa ninguna, no compra: el filtro NO se afloja para que haya compras.
# Las compras y la SALIDA automatica (30 compras en negativo, o -20% de la banca con la que entro) las hace zeta.ps1 (Auto-*).
# Registros: registros/zeta_interruptor.csv (solo se AGREGA: ENTRA / SALE) y zeta_interruptor_estado.csv (foto de la ultima revision).
# Sin -Aplicar solo mira. -Reg / -Historia / -Resultados: para probar con casos armados.
param([switch]$Aplicar, [switch]$SinCelular, [string]$Reg = '', [string]$Historia = '', [string]$Resultados = '')
$ErrorActionPreference = 'Stop'; $inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
. (Join-Path $PSScriptRoot 'zeta_salidas.ps1')
if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }; if (-not $Historia) { $Historia = Join-Path $PSScriptRoot 'zeta_historia.csv' }
$MINIMO = 100; $CORTE = '2026-11-15'; $VELAS_OK = [datetime]'2026-12-09 11:30'
$fEv = Join-Path $Reg 'zeta_interruptor.csv'; $fEs = Join-Path $Reg 'zeta_interruptor_estado.csv'
if (-not ('IntZ' -as [type])) { Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class CasoZ { public string S, Tk; public DateTime H; public bool Up, Gana, Limpio; public double P, Mr; public double[] Net, Ab, Mx, Falta; public bool[] Contra; }
public static class IntZ { static CultureInfo I = CultureInfo.InvariantCulture; class Q { public DateTime H; public double U, D; } class V { public double O, C, A=0, B=1e12; }
  static Dictionary<string,List<Q>> L = new Dictionary<string,List<Q>>(); static SortedDictionary<long,V> Ve = new SortedDictionary<long,V>();
  public static void Libros(string dir, string[] mas, HashSet<string> tks){ L.Clear(); Ve.Clear(); var fs0=Directory.Exists(dir)?Directory.GetFiles(dir,"*_zeta.csv").ToList():new List<string>(); fs0.AddRange(mas.Where(File.Exists)); fs0.Sort();
    foreach(var f in fs0) using(var fs=new FileStream(f,FileMode.Open,FileAccess.Read,FileShare.ReadWrite)) using(var sr=new StreamReader(fs)){ string ln;
      while((ln=sr.ReadLine())!=null){ if(ln.Length<20||ln[0]!='2')continue; var x=ln.Split(','); if(x.Length<7)continue; DateTime h; if(!DateTime.TryParseExact(x[0],"yyyy-MM-dd HH:mm:ss.f",I,DateTimeStyles.None,out h))continue; double u,d,s;
        if(double.TryParse(x[6],NumberStyles.Float,I,out s)&&s>0){ long m=h.Ticks/TimeSpan.TicksPerMinute; V v; if(!Ve.TryGetValue(m,out v)){v=new V{O=s};Ve[m]=v;} v.C=s; v.A=Math.Max(v.A,s); v.B=Math.Min(v.B,s); }
        if(!tks.Contains(x[1])||!double.TryParse(x[2],NumberStyles.Float,I,out u)||!double.TryParse(x[4],NumberStyles.Float,I,out d)||(u<=0&&d<=0))continue; List<Q> q; if(!L.TryGetValue(x[1],out q)){q=new List<Q>();L[x[1]]=q;} q.Add(new Q{H=h,U=u,D=d}); } }
    foreach(var q in L.Values)q.Sort((a,b)=>a.H.CompareTo(b.H)); }
  // limpio = el libro por segundo esta entero (sin cortes de mas de 20 s) desde la entrada hasta el cierre
  public static void Medir(CasoZ e){ List<Q> q; if(!L.TryGetValue(e.Tk,out q))return; DateTime cie=e.H.AddMinutes(e.Mr), m0=new DateTime(e.H.Ticks/TimeSpan.TicksPerMinute*TimeSpan.TicksPerMinute), ant=e.H;
    int n=(int)Math.Ceiling((cie-m0).TotalMinutes-0.2); if(n<1)return; var ab=new double[n]; var mx=new double[n]; var fa=new double[n]; var co=new bool[n]; var hay=new bool[n]; for(int i=0;i<n;i++)fa[i]=n-i;
    foreach(var r in q){ if(r.H<e.H.AddSeconds(1))continue; if((r.H-ant).TotalSeconds>20)return; ant=r.H; double b=e.Up?r.U:r.D; int i=(int)((r.H-m0).TotalMinutes); if(i>=n)i=n-1; if(!hay[i]&&(i==0||(r.H-m0).TotalSeconds>=i*60+5)){hay[i]=true;ab[i]=b;} if(b>mx[i])mx[i]=b; }
    if((cie-ant).TotalSeconds>20)return; long M=m0.Ticks/TimeSpan.TicksPerMinute;
    for(int i=1;i<n;i++){ V v; if(!Ve.TryGetValue(M+i-1,out v))continue; var w=new List<double>(); for(int j=1;j<=60;j++){V z; if(Ve.TryGetValue(M+i-1-j,out z))w.Add(z.A-z.B);} if(w.Count<20)continue; w.Sort(); double cu=(v.C-v.O)*(e.Up?1:-1); co[i]=cu<0&&-cu>=0.5*w[w.Count/2]; }
    e.Ab=ab; e.Mx=mx; e.Contra=co; e.Falta=fa; e.Limpio=true; }
}
'@ }
# --- resultados de Kalshi (publico): los guardados y, de lo que falta, los ultimos 1000 por pagina ---
$res = @{}; $fr = if ($Resultados) { $Resultados } else { Join-Path $Reg 'practica_resultados.csv' }
if (Test-Path $fr) { foreach ($r in (Import-Csv $fr)) { if ($r.result -in 'yes', 'no') { $res[$r.ticker] = $r.result } } }
if (-not $Resultados) { $cur = ''; $u0 = [DateTimeOffset]::UtcNow.AddDays(-12).ToUnixTimeSeconds()
    for ($i = 0; $i -lt 4; $i++) { try { $r = Invoke-RestMethod "https://api.elections.kalshi.com/trade-api/v2/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts=$u0&cursor=$cur" -Headers @{ 'User-Agent' = 'vigia-script' } -TimeoutSec 20 } catch { break }; foreach ($m in $r.markets) { if ($m.result -in 'yes', 'no') { $res[$m.ticker] = $m.result } }; $cur = $r.cursor; if (-not $cur) { break } } }
# --- eventos anteriores: ultimo estado de cada senal ---
$vivas = @{}; $salio = @{}
if (Test-Path $fEv) { foreach ($e in (Import-Csv $fEv)) { if ($e.evento -eq 'ENTRA') { $vivas[$e.senal] = $e } elseif ($e.evento -eq 'SALE') { $vivas.Remove($e.senal); $salio[$e.senal] = [datetime]::ParseExact($e.hora, 'yyyy-MM-dd HH:mm:ss', $inv) } } }
# --- casos en sombra ---
$casos = New-Object 'System.Collections.Generic.List[CasoZ]'; $ya = @{}; $tks = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($l in [IO.File]::ReadAllLines((Join-Path $Reg 'sombra_velas.csv'))) {
    $x = $l.Split(','); if ($x.Count -lt 13 -or $x[0] -notmatch '^\d{4}-') { continue }; $n = $x.Count; $S = $x[2]; if ($S -eq 'PRUEBA' -or $ya.ContainsKey("$($x[1])|$S")) { continue }
    $hh = [datetime]::ParseExact($x[0].Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); if ($hh -lt $VELAS_OK -or ($salio.ContainsKey($S) -and $hh -lt $salio[$S])) { continue }
    if (-not $res.ContainsKey($x[1])) { continue }; $ya["$($x[1])|$S"] = 1
    $c = New-Object CasoZ; $c.S = $S; $c.Tk = $x[1]; $c.H = $hh; $c.Up = $x[3] -eq 'Up'; $c.Gana = ($res[$x[1]] -eq 'yes') -eq $c.Up; $c.P = [double]::Parse($x[$n - 8], $inv); $c.Mr = [double]::Parse($x[$n - 7], $inv); $casos.Add($c); [void]$tks.Add($c.Tk)
}
[IntZ]::Libros((Join-Path $Reg 'logs'), [string[]]@((Join-Path $Reg 'zeta_seg_log.csv')), $tks); foreach ($c in $casos) { [IntZ]::Medir($c); if ($c.Limpio) { $c.Net = [SalZ]::Netos($c.P, $c.Gana, $c.Ab, $c.Mx, $c.Contra, $c.Falta, 0) } }
# --- historial: por senal, dias con n y suma de cada salida ---
$his = @{}; foreach ($r in (Import-Csv $Historia)) { if (-not $his.ContainsKey($r.senal)) { $his[$r.senal] = New-Object System.Collections.Generic.List[object] }; $his[$r.senal].Add($r) }
$nS = $SALIDAS_Z.Count; $k = $his.Count * $nS; $um = 1 - 0.05 / [Math]::Max(1, $k); $fil = New-Object System.Collections.Generic.List[object]
foreach ($S in $his.Keys) {
    $q = @($casos | Where-Object { $_.S -eq $S -and $_.Limpio } | Sort-Object H)
    for ($j = 0; $j -lt $nS; $j++) {
        $sal = $SALIDAS_Z[$j]; $h1n = 0; $h1 = 0.0; $h2n = 0; $h2 = 0.0; $dn = New-Object 'System.Collections.Generic.List[int]'; $ds = New-Object 'System.Collections.Generic.List[double]'
        foreach ($r in $his[$S]) { $a = [int]$r.n; $b = [double]::Parse($r.$sal, $inv); $dn.Add($a); $ds.Add($b); if ($r.dia -lt $CORTE) { $h1n += $a; $h1 += $b } else { $h2n += $a; $h2 += $b } }
        $n = $q.Count; $t = 0.0; $ma = 0.0; $mb = 0.0; $h = [int][Math]::Floor($n / 2); $dd = [ordered]@{}
        for ($i = 0; $i -lt $n; $i++) { $v = $q[$i].Net[$j]; $t += $v; if ($i -lt $h) { $ma += $v } else { $mb += $v }; $z = $q[$i].H.ToString('yyyy-MM-dd'); if (-not $dd.Contains($z)) { $dd[$z] = @(0, 0.0) }; $dd[$z][0]++; $dd[$z][1] += $v }
        foreach ($z in $dd.Values) { $dn.Add([int]$z[0]); $ds.Add([double]$z[1]) }
        $P = if ($dn.Count -lt 20) { 0.0 } else { [SalZ]::Suerte($dn.ToArray(), $ds.ToArray(), 5000) }; if ($P -gt 0.98) { $P = [SalZ]::Suerte($dn.ToArray(), $ds.ToArray(), 200000) }
        $falta = @()
        if ($n -lt $MINIMO) { $falta += "le faltan $($MINIMO - $n) casos limpios (tiene $n)" }
        if ($n -gt 0 -and $t -le 0) { $falta += ("en sombra pierde {0:0.0}c por contrato" -f (-$t / $n)) }
        if ($n -gt 1 -and $t -gt 0 -and ($ma -le 0 -or $mb -le 0)) { $falta += 'una mitad de la sombra esta en rojo' }
        $m1 = if ($h1n) { $h1 / $h1n } else { 0 }; $m2 = if ($h2n) { $h2 / $h2n } else { 0 }
        $hc = $h1n -ge 40 -and $h2n -ge 40; if (-not $hc) { $falta += "historial con pocos casos ($h1n y $h2n; hacen falta 40 por mes)" }
        if ($m1 -le 0) { $falta += ("1.er mes del historial en {0:+0.0;-0.0;0.0}c" -f $m1) }; if ($m2 -le 0) { $falta += ("2.o mes del historial en {0:+0.0;-0.0;0.0}c" -f $m2) }
        if ($P -lt $um) { $falta += ("anti-suerte {0:0.0000} y hace falta {1:0.0000}" -f $P, $um) }
        $pasos = [int]($n -ge $MINIMO) + [int]($t -gt 0 -and $ma -gt 0 -and $mb -gt 0) + [int]($m1 -gt 0 -and $hc) + [int]($m2 -gt 0 -and $hc) + [int]($P -ge $um)
        $fil.Add([pscustomobject]@{ Senal = $S; Salida = $sal; N = $n; Neto = $(if ($n) { $t / $n } else { 0 }); Mit1 = $(if ($h) { $ma / $h } else { 0 }); Mit2 = $(if ($n) { $mb / ($n - $h) } else { 0 }); Mes1 = $m1; N1 = $h1n; Mes2 = $m2; N2 = $h2n; P = $P; Pasos = $pasos; Pasa = ($falta.Count -eq 0); Falta = ($falta -join '; ') })
    }
}
$orden = @($fil | Sort-Object @{ E = { $_.Pasa }; Descending = $true }, @{ E = { $_.Pasos }; Descending = $true }, @{ E = { $_.P }; Descending = $true }); $ahora = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv)
$pasan = @($orden | Where-Object Pasa | Group-Object Senal | ForEach-Object { $_.Group[0] })
"INTERRUPTOR: $k parejas senal + salida, umbral anti-suerte $($um.ToString('0.0000')); $(@($casos | Where-Object Limpio).Count) casos limpios de $($casos.Count). Pasan: $($pasan.Count). Prendidas: $($vivas.Count)."
foreach ($o in ($orden | Select-Object -First 8)) { "  {0,-36} {1,-9} {2} de 5 | sombra n={3,-4} {4,5:+0.0;-0.0}c | meses {5,5:+0.0;-0.0} / {6,5:+0.0;-0.0}c | {7}" -f $o.Senal, $o.Salida, $o.Pasos, $o.N, $o.Neto, $o.Mes1, $o.Mes2, $(if ($o.Pasa) { 'PASA TODO' } else { $o.Falta }) }
if (-not $Aplicar) { return }
$L = @('hora,senal,salida,pasos,casos,neto_c,mitad1_c,mitad2_c,mes1_c,n_mes1,mes2_c,n_mes2,p,umbral,parejas,pasa,falta')
$L += @($orden | ForEach-Object { '{0},{1},{2},{3},{4},{5:0.00},{6:0.00},{7:0.00},{8:0.00},{9},{10:0.00},{11},{12:0.00000},{13:0.00000},{14},{15},{16}' -f $ahora, $_.Senal, $_.Salida, $_.Pasos, $_.N, $_.Neto, $_.Mit1, $_.Mit2, $_.Mes1, $_.N1, $_.Mes2, $_.N2, $_.P, $um, $k, [int]$_.Pasa, ($_.Falta -replace ',', ';') })
[IO.File]::WriteAllLines($fEs, [string[]]$L)
$banca = 0.0; $fB = Join-Path $Reg 'zeta_banca.csv'; if (Test-Path $fB) { $banca = [double]::Parse((Import-Csv $fB | Select-Object -Last 1).banca_usd, $inv) }
foreach ($o in $pasan) {
    if ($vivas.ContainsKey($o.Senal)) { continue }
    if (-not (Test-Path $fEv)) { [IO.File]::WriteAllText($fEv, "hora,evento,senal,salida,banca_usd,motivo`r`n") }
    [IO.File]::AppendAllText($fEv, ("{0},ENTRA,{1},{2},{3:0.00},{4}`r`n" -f $ahora, $o.Senal, $o.Salida, $banca, ("{0} casos a {1:+0.0}c; meses {2:+0.0} y {3:+0.0}c; anti-suerte {4:0.0000}" -f $o.N, $o.Neto, $o.Mes1, $o.Mes2, $o.P)))
    "ENTRA: $($o.Senal) con salida $($o.Salida)"
    $tf = Join-Path $Reg '.ntfy_topic'
    if (-not $SinCelular -and (Test-Path $tf)) { try { Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$((Get-Content $tf -Raw).Trim())" -Body ([Text.Encoding]::UTF8.GetBytes("Zeta prendio una regla (practica, plata de mentira): $($o.Senal), salida $($o.Salida)")) -TimeoutSec 5 -Headers @{ 'Title' = 'Zeta (BTC)'; 'Tags' = 'robot' } | Out-Null } catch { } }
}
