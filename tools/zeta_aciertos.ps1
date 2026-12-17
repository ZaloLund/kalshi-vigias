# zeta_aciertos.ps1 - ACIERTOS de Zeta, adelante de todo (16/12, pedido de Zalo). Solo lee los registros. Plata de MENTIRA, no compra nada.
# Lo llama kalshi_zeta.ps1 (reporte entero). Suelto: zeta_aciertos.ps1 [-Dias N] [-Comparar]
# 1) ACIERTOS por senal en sombra: % que gano al cierre y, al lado, el % que hacia falta para no perder = precio pagado + comision
#    (un acierto paga 100c). «margen» = lo que queda por contrato aguantando al cierre, con las perdidas adentro.
# 2) GANAR ANTES DE PERDER: desde la entrada, ¿que hace primero el bid: subir X c o bajar X c? X = 5, 10 y 20c, fijados antes de mirar.
#    Sale del libro real por segundo (registros/logs/*_zeta.csv). «hace falta» cuenta las dos comisiones y el bid real del momento.
#    Si el libro se corta mas de 20 s antes de saberlo, esa entrada no cuenta. Si llega al cierre sin ninguna de las dos, vale el cierre.
# Cada senal cuenta una vez por ventana (la primera). Comision exacta: 7*p*(1-p), sin redondear.
# 1b) PERDIO e iba + (16/12, idea de Zalo: vivir del cash out): de las perdidas, cuantas habian ido ganando +10 / +20 / +30c.
# 3) -Comparar: en que se parecen las que ganaron (hora, minutos, precio, tendencia). Son ideas para probar con datos nuevos, NO reglas.
param([int]$Dias = 0, [switch]$Comparar, [switch]$Linea, [hashtable]$Res = $null, [string]$Reg = '')
$inv = [Globalization.CultureInfo]::InvariantCulture
$culA = [Threading.Thread]::CurrentThread.CurrentCulture; try { [Threading.Thread]::CurrentThread.CurrentCulture = $inv
if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
$VELAS_OK = [datetime]'2026-12-09 11:30'   # antes las velas llegaban 3-5 min tarde: esas senales no cuentan
$des = $VELAS_OK; if ($Dias -gt 0) { $d0 = (Get-Date).Date.AddDays(1 - $Dias); if ($d0 -gt $des) { $des = $d0 } }
$fV = Join-Path $Reg 'sombra_velas.csv'; if (-not (Test-Path $fV)) { return }
if (-not $Res) { $Res = @{}; $fr = Join-Path $Reg 'practica_resultados.csv'; if (Test-Path $fr) { foreach ($r in (Import-Csv $fr)) { $Res[$r.ticker] = $r.result } } }
$sinR = @{}
function ResZ([string]$tk) {
    if ($Res.ContainsKey($tk)) { return $Res[$tk] }; if ($sinR.ContainsKey($tk)) { return $null }
    try { $r = (Invoke-RestMethod "https://api.elections.kalshi.com/trade-api/v2/markets/$tk" -Headers @{ 'User-Agent' = 'vigia-script' } -TimeoutSec 5).market.result; if ($r -in 'yes', 'no') { $Res[$tk] = $r; return $r } } catch { }
    $sinR[$tk] = 1; $null
}
if (-not ('AciZ' -as [type])) { Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class EnZ { public string S, Tk; public DateTime H; public bool Up, Gana; public double P, Mr, Max, Tend = double.NaN; public int[] Pri = new int[3]; public double[] Net = new double[3]; public double Agu; public double[] Azar = {double.NaN,double.NaN,double.NaN}; }
public static class AciZ {
  static CultureInfo I = CultureInfo.InvariantCulture; public static double[] X = {5,10,20};
  class Q { public DateTime H; public double U, D; }
  static Dictionary<string,List<Q>> L = new Dictionary<string,List<Q>>(); static Dictionary<long,double> Sp = new Dictionary<long,double>();
  public static double Com(double p){ return p<=0||p>=100?0:7*(p/100)*(1-p/100); }
  public static void Libros(string dir, HashSet<string> tks){ L.Clear(); Sp.Clear();
    foreach(var f in Directory.GetFiles(dir,"*_zeta.csv")) using(var fs=new FileStream(f,FileMode.Open,FileAccess.Read,FileShare.ReadWrite)) using(var sr=new StreamReader(fs)){ string ln;
      while((ln=sr.ReadLine())!=null){ if(ln.Length<20||ln[0]!='2')continue; var x=ln.Split(','); if(x.Length<7)continue; DateTime h; if(!DateTime.TryParseExact(x[0],"yyyy-MM-dd HH:mm:ss.f",I,DateTimeStyles.None,out h))continue;
        double u,d,s; if(!double.TryParse(x[2],NumberStyles.Float,I,out u)||!double.TryParse(x[4],NumberStyles.Float,I,out d))continue;
        if(double.TryParse(x[6],NumberStyles.Float,I,out s)&&s>0)Sp[h.Ticks/TimeSpan.TicksPerMinute]=s;
        if(!tks.Contains(x[1])||(u<=0&&d<=0))continue; List<Q> q; if(!L.TryGetValue(x[1],out q)){q=new List<Q>();L[x[1]]=q;} q.Add(new Q{H=h,U=u,D=d}); } }
    foreach(var q in L.Values)q.Sort((a,b)=>a.H.CompareTo(b.H)); }
  // Pri: 1 = sube primero, -1 = baja primero, 0 = no se sabe (libro cortado), 2 = la distancia no entra (arriba de 99c o abajo de 1c)
  public static void Medir(EnZ e){ e.Agu=(e.Gana?100:0)-e.P-Com(e.P); long mn=e.H.Ticks/TimeSpan.TicksPerMinute; double a=0,b=0; bool ha=false,hb=false; for(int k=0;k<3;k++){ if(!ha&&Sp.TryGetValue(mn-k,out a))ha=true; if(!hb&&Sp.TryGetValue(mn-60-k,out b))hb=true; } if(ha&&hb)e.Tend=(a/b-1)*100*(e.Up?1:-1);
    List<Q> q; bool hay=L.TryGetValue(e.Tk,out q);
    for(int k=0;k<3;k++){ if(e.P+X[k]>99||e.P-X[k]<1){e.Pri[k]=2;continue;} if(!hay)continue; DateTime ant=e.H, cierre=e.H.AddMinutes(e.Mr); bool corte=false, pri=true;
      foreach(var r in q){ if(r.H<e.H.AddSeconds(1))continue; if((r.H-ant).TotalSeconds>20){corte=true;break;} ant=r.H; double bid=e.Up?r.U:r.D; if(pri){pri=false;e.Azar[k]=Math.Max(0,Math.Min(1,(bid-e.P+X[k])/(2*X[k])))*100;}
        if(bid>=e.P+X[k]){e.Pri[k]=1;e.Net[k]=bid-e.P-Com(e.P)-Com(bid);break;} if(bid<=e.P-X[k]){e.Pri[k]=-1;e.Net[k]=bid-e.P-Com(e.P)-Com(bid);break;} }
      if(e.Pri[k]==0&&!corte&&(cierre-ant).TotalSeconds<=20){ e.Pri[k]=e.Gana?1:-1; e.Net[k]=e.Agu; } } }
  // error de la media agrupando por ventana
  public static double Err(double[] v,string[] g){ if(v.Length<2)return 0; double m=v.Average(); var d=new Dictionary<string,double>(); for(int i=0;i<v.Length;i++){double s;d.TryGetValue(g[i],out s);d[g[i]]=s+v[i]-m;} return Math.Sqrt(d.Values.Sum(s=>s*s))/v.Length; }
}
'@ }
$lista = New-Object 'System.Collections.Generic.List[EnZ]'; $ya = @{}; $tks = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($l in [IO.File]::ReadAllLines($fV)) {
    $x = $l.Split(','); if ($x.Count -lt 13 -or $x[0] -notmatch '^\d{4}-') { continue }
    $n = $x.Count; $S = $x[2]; if ($S -eq 'PRUEBA' -or $ya.ContainsKey("$($x[1])|$S")) { continue }
    $hh = [datetime]::ParseExact($x[0].Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); if ($hh -lt $des) { continue }
    $r = ResZ $x[1]; if (-not $r) { continue }; $ya["$($x[1])|$S"] = 1
    $e = New-Object EnZ; $e.S = $S; $e.Tk = $x[1]; $e.H = $hh; $e.Up = $x[3] -eq 'Up'; $e.Gana = ($r -eq 'yes') -eq $e.Up; $e.P = [double]::Parse($x[$n - 8], $inv); $e.Mr = [double]::Parse($x[$n - 7], $inv); $e.Max = [double]::Parse($x[$n - 5], $inv)
    $lista.Add($e); [void]$tks.Add($e.Tk)
}
if (-not $lista.Count) { return }
$ac = { param($q) @($q | Where-Object Gana).Count * 100 / @($q).Count }; $nec = { param($q) (($q | ForEach-Object { $_.P + [AciZ]::Com($_.P) }) | Measure-Object -Average).Average }
if ($Linea) { "ZETA en sombra: ACIERTA {0:0}% (hace falta {1:0}%) en {2} senales desde el {3}" -f (& $ac $lista), (& $nec $lista), $lista.Count, $des.ToString('d/M', $inv); return }
$logs = Join-Path $Reg 'logs'; $hayL = Test-Path $logs; if ($hayL) { [AciZ]::Libros($logs, $tks) }
foreach ($e in $lista) { [AciZ]::Medir($e) }
$pr = { param($q, $k) $z = @($q | Where-Object { [Math]::Abs($_.Pri[$k]) -eq 1 }); if (-not $z.Count) { return '-'.PadLeft(16) }
    $g = @($z | Where-Object { $_.Pri[$k] -eq 1 }); $b = @($z | Where-Object { $_.Pri[$k] -eq -1 }); $aw = if ($g.Count) { ($g | ForEach-Object { $_.Net[$k] } | Measure-Object -Average).Average } else { 0 }; $al = if ($b.Count) { - ($b | ForEach-Object { $_.Net[$k] } | Measure-Object -Average).Average } else { 0 }
    $ne = if ($g.Count -and $b.Count -and $aw + $al -gt 0) { '{0:0}' -f ($al / ($aw + $al) * 100) } else { '-' }
    "{0,3:0}% ({1,2}%) {2,5}" -f ($g.Count * 100 / $z.Count), $ne, "n=$($z.Count)" }
# 16/12: de las que PERDIERON, cuantas habian ido ganando +10, +20 y +30c en algun momento (max_bid_c = mejor bid real visto despues de entrar)
$iba = { param($q) $z = @($q | Where-Object { -not $_.Gana }); if (-not $z.Count) { return "-".PadLeft(15) }; "{0,3:0} /{1,3:0} /{2,3:0}%" -f @(10, 20, 30 | ForEach-Object { $m = $_; @($z | Where-Object { $_.Max -ge $_.P + $m }).Count * 100 / $z.Count }) }
$fila = { param($nom, $q) $q = @($q); $er = [AciZ]::Err([double[]]@($q | ForEach-Object Agu), [string[]]@($q | ForEach-Object Tk))
    "{0,-34} {1,4} | {2,4:0}%  ({3,3:0}%) | {4,6:+0.0;-0.0}c +-{5,-4:0.0} | {9} | {6} | {7} | {8}" -f $nom, $q.Count, (& $ac $q), (& $nec $q), ($q | Measure-Object Agu -Average).Average, $er, (& $pr $q 0), (& $pr $q 1), (& $pr $q 2), (& $iba $q) }
$vent = @($lista | Group-Object Tk).Count
"=== ACIERTOS DE ZETA (en sombra, plata de MENTIRA; desde el $($des.ToString('d/M h:mm tt', $inv))): acierta {0:0}% y hace falta {1:0}% | {2} senales en {3} ventanas ===" -f (& $ac $lista), (& $nec $lista), $lista.Count, $vent
"Entre parentesis, lo que HACE FALTA para no perder segun el precio pagado y la comision. Si el acierto no lo pasa, pierde plata."
"PERDIO e iba + = de las que perdio al cierre, cuantas habian ido ganando +10 / +20 / +30c en algun momento. Ojo: vender siempre ahi tambien corta a las ganadoras."
"{0,-34} {1,4} | {2,-13} | {3,-13} | {4,-15} | {5,-16} | {6,-16} | {7}" -f 'senal', 'n', 'ACIERTA', 'margen', 'PERDIO e iba +', 'SUBE 5c antes', 'SUBE 10c antes', 'SUBE 20c antes de bajar lo mismo'
& $fila 'TODAS' $lista
if ($hayL) { $az = @(0..2 | ForEach-Object { $k = $_; ($lista | Where-Object { [Math]::Abs($_.Pri[$k]) -eq 1 -and -not [double]::IsNaN($_.Azar[$k]) } | ForEach-Object { $_.Azar[$k] } | Measure-Object -Average).Average }); "{0,-34} {1,4} | {1,-13} | {1,-13} | {1,-15} | {2,3:0}%              | {3,3:0}%              | {4,3:0}%" -f '  (una moneda al aire daria)', '', $az[0], $az[1], $az[2] }
$lz = @($lista | Where-Object { $_.S -like 'LINEAS ZALO*' -and $_.Mr -ge 5 -and $_.Mr -le 13 } | Sort-Object H | Group-Object Tk | ForEach-Object { $_.Group[0] }); if ($lz.Count) { & $fila 'LINEAS ZALO (1.a por ventana)' $lz }
$gs = @($lista | Group-Object S | ForEach-Object { [pscustomobject]@{ N = $_.Name; Q = $_.Group; M = ($_.Group | Measure-Object Agu -Average).Average } } | Sort-Object M -Descending)
foreach ($g in ($gs | Where-Object { $_.Q.Count -ge 30 })) { & $fila $g.N $g.Q }
$po = @($gs | Where-Object { $_.Q.Count -lt 30 }); if ($po.Count) { "Con menos de 30 casos (todavia no dicen nada):"; foreach ($g in $po) { & $fila $g.N $g.Q } }
if (-not $hayL) { '(sin registros/logs: no se puede saber que paso primero)' }
"margen = por contrato, aguantando al cierre, perdidas incluidas. $($gs.Count) senales miradas a la vez: las de arriba pueden estar ahi por suerte; para creerles, 60 dias y anti-suerte."
if ($Comparar) {
    ""; "=== LAS QUE GANARON contra LAS QUE PERDIERON (ideas para probar con datos nuevos, NO reglas) ==="
    "margen = acierta menos hace falta, en c por contrato. Asi el precio no engania: lo caro acierta mas, pero tambien necesita mas."
    $cortes = [ordered]@{
        'hora de LA' = { param($e) '{0:00}-{1:00} h' -f ([Math]::Floor($e.H.Hour / 4) * 4), ([Math]::Floor($e.H.Hour / 4) * 4 + 4) }
        'minutos que faltan' = { param($e) if ($e.Mr -lt 5) { '3-5' } elseif ($e.Mr -lt 9) { '5-9' } else { '9-15' } }
        'precio pagado' = { param($e) if ($e.P -lt 35) { '10-35c' } elseif ($e.P -lt 50) { '35-50c' } elseif ($e.P -le 60) { '50-60c' } else { '60-85c' } }
        'tendencia de 1 h de BTC' = { param($e) if ([double]::IsNaN($e.Tend)) { '(sin dato)' } elseif ($e.Tend -gt 0.15) { 'a favor' } elseif ($e.Tend -lt -0.15) { 'en contra' } else { 'plana (+-0.15%)' } }
        'lado' = { param($e) if ($e.Up) { 'Up' } else { 'Down' } } }
    foreach ($c in $cortes.Keys) { "$($c):"; foreach ($g in ($lista | Group-Object { & $cortes[$c] $_ } | Sort-Object Name)) { $q = @($g.Group); $dd = @($q | Group-Object { $_.H.Date } | ForEach-Object { ($_.Group | Measure-Object Agu -Average).Average })
            "  {0,-16} n={1,4} en {2,3} ventanas | acierta {3,3:0}% (hace falta {4,3:0}%) | {5,6:+0.0;-0.0}c +-{6:0.0} | dias en positivo {7} de {8}" -f $g.Name, $q.Count, @($q | Group-Object Tk).Count, (& $ac $q), (& $nec $q), ($q | Measure-Object Agu -Average).Average, [AciZ]::Err([double[]]@($q | ForEach-Object Agu), [string[]]@($q | ForEach-Object Tk)), @($dd | Where-Object { $_ -gt 0 }).Count, $dd.Count } }
}
} finally { [Threading.Thread]::CurrentThread.CurrentCulture = $culA }
