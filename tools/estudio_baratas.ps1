# estudio_baratas.ps1 - la regla «esta si puede pasar» de Zalo para las BARATAS (11/12). Plata de MENTIRA.
# Reglas fijadas antes de mirar (vela c = la de 1 min recien cerrada; d = lado barato: Up si la compra Up cuesta 5-20c, Down si la Down):
#  1 tendencia corta hacia el objetivo: en las ultimas 5 velas, 3 o mas de los 4 minimos suben (Up) / maximos bajan (Down)
#  2 confirmacion: las ultimas N velas (N=1 o N=2, dos variantes) cierran a favor y ninguna de las ultimas 5 tiene cuerpo
#    en contra >= 1.5 velas normales (vela normal = mediana del rango de los 60 min anteriores)
#  3 el tiempo alcanza: (distancia al objetivo) / (min que faltan) <= movimiento medio por minuto de las ultimas 8 velas
#  Entra al ask de la apertura del minuto siguiente, quedando 2-13 min. Una por ventana (la primera que cumple).
#  Salidas: limite 30, 35, 45c (llena si la compra de ese lado pasa 1c arriba en algun minuto) o aguantar al cierre.
#  Comision 7*p*(1-p) en cada punta (al cierre no hay venta). 1.er mes elige (n>=40 y dos mitades positivas), 2.o juzga la mejor:
#  pasa con n>=20, las dos mitades positivas y bootstrap por dia >= 0.95. -Libros: compara el llenado con el libro por segundo.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11', [string]$Libros = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Bt { public long T, Cie; public string Tk; public bool Up; public double P; public bool[] Llega = new bool[4]; public double[] Net = new double[4]; }
public static class Bar {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public string Tk; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; public static double[] LIM = {30,35,45,100};
  static double D(string s){return double.Parse(s,I);} public static double Com(double p){return 7*(p/100)*(1-p/100);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",Tk=x[1],K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); }
  public static List<Bt> Correr(int nConf){ var r=new List<Bt>(); var hecho=new HashSet<long>();
    for(int c=62;c<V.Length;c++){ if(V[c][0]-V[c-61][0]!=3660)continue; long t=(long)V[c][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<120||f>780||hecho.Contains(cie))continue;
      W w; double[] m; if(!Ws.TryGetValue(cie,out w)||w.K<=0||!w.M.TryGetValue(t+60,out m))continue;
      bool up; double a; if(m[0]>=5&&m[0]<=20){up=true;a=m[0];} else if(100-m[1]>=5&&100-m[1]<=20){up=false;a=100-m[1];} else continue; int d=up?1:-1;
      var rg=new List<double>(); for(int j=c-60;j<c;j++)rg.Add(V[j][2]-V[j][1]); rg.Sort(); double med=rg[30]; if(med<=0)continue;
      int sube=0; for(int j=c-3;j<=c;j++){ if(up?V[j][1]>V[j-1][1]:V[j][2]<V[j-1][2])sube++; } if(sube<3)continue;
      bool ok=true; for(int j=c-nConf+1;j<=c;j++) if(d*(V[j][4]-V[j][3])<=0)ok=false; for(int j=c-4;j<=c;j++) if(-d*(V[j][4]-V[j][3])>=1.5*med)ok=false; if(!ok)continue;
      double rit=0; for(int j=c-7;j<=c;j++)rit+=Math.Abs(V[j][4]-V[j-1][4]); rit/=8; double pide=d*(w.K-V[c][4])/(f/60.0); if(pide>rit)continue;
      hecho.Add(cie); var e=new Bt{T=t,Cie=cie,Tk=w.Tk,Up=up,P=a}; bool gana=w.Yes==up; double agu=(gana?100:0)-a-Com(a);
      for(int k=0;k<3;k++){ e.Net[k]=agu; foreach(var kv in w.M){ if(kv.Key<t+60)continue; double bmx=up?kv.Value[2]:100-kv.Value[3]; if(bmx>=LIM[k]+1){e.Llega[k]=true;e.Net[k]=LIM[k]-a-Com(a)-Com(LIM[k]);break;} } }
      e.Llega[3]=gana; e.Net[3]=agu; r.Add(e); }
    return r; }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double[] Est(List<Bt> x,int k){ if(x.Count==0)return new double[9]; long mit=(x[0].T+x[x.Count-1].T)/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    int rc=0,pe=0; foreach(var o in x){ if(o.Net[k]>0)rc=0; else {rc++;pe=Math.Max(pe,rc);} }
    var g=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net[k])).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[rnd.Next(g.Length)]; if(s>0)ok++;}
    double p=x.Average(o=>o.P); double hace=(p+x.Average(o=>Com(o.P)))/(LIM[k]-(k<3?Com(LIM[k]):0))*100;
    return new[]{x.Count, x.Count(o=>o.Llega[k])*100.0/x.Count, hace, x.Average(o=>o.Net[k]), pe, a.Count>0?a.Average(o=>o.Net[k]):0, b.Count>0?b.Average(o=>o.Net[k]):0, ok/4000.0, p}; }
}
'@
[Bar]::Cargar($Kmin, $Velas)
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [Bar]::Z)).ToUnixTimeSeconds()
$fila = { param($n, $s) "  {0,-30} n={1,3} | paga {2,4:0.0}c | llega {3,3:0}% | hace falta {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | peor racha {6,2} | mitades {7:+0.0;-0.0} / {8:+0.0;-0.0} | bootstrap {9:0.00}" -f $n, $s[0], $s[8], $s[1], $s[2], $s[3], $s[4], $s[5], $s[6], $s[7] }
$sal = @('limite 30c', 'limite 35c', 'limite 45c', 'aguantar (llega = gana)'); $cands = @(); $todas = @{}
foreach ($nc in 1, 2) { $r = [Bar]::Correr($nc); $todas[$nc] = $r
    $m1 = [Collections.Generic.List[Bt]]@($r | Where-Object { $_.T -lt $cu }); $m2 = [Collections.Generic.List[Bt]]@($r | Where-Object { $_.T -ge $cu })
    ""; "CONFIRMACION de $nc vela(s): $($r.Count) entradas en 61 dias (Up $(@($r | Where-Object Up).Count), Down $(@($r | Where-Object { -not $_.Up }).Count))"
    foreach ($par in @('1.er MES', $m1), @('2.o MES', $m2)) { "  $($par[0]):"; foreach ($k in 0..3) { & $fila $sal[$k] ([Bar]::Est($par[1], $k)) } }
    foreach ($k in 0..3) { $s = [Bar]::Est($m1, $k); if ($s[0] -ge 40 -and $s[5] -gt 0 -and $s[6] -gt 0) { $cands += [pscustomobject]@{ N = "conf $nc, $($sal[$k])"; M = $s[3]; S2 = [Bar]::Est($m2, $k) } } } }
""; if (-not $cands.Count) { "JUICIO: ninguna variante fue positiva en las dos mitades del 1.er mes con n>=40; no hay nada que juzgar." } else {
    $q = @($cands | Sort-Object M -Descending)[0]; $s = $q.S2; "JUICIO ($($q.N), elegida en el 1.er mes con $('{0:+0.0;-0.0}' -f $q.M)c):"; & $fila '2.o mes' $s
    "  -> " + $(if ($s[0] -ge 20 -and $s[5] -gt 0 -and $s[6] -gt 0 -and $s[7] -ge 0.95) { 'PASA' } else { 'no pasa' }) }
if ($Libros) {
    $lib = @{}; foreach ($f in Get-ChildItem $Libros -Filter '*_zeta.csv') { foreach ($ln in [IO.File]::ReadLines($f.FullName)) { if ($ln.Length -lt 20 -or $ln[0] -ne '2') { continue }; $x = $ln.Split(','); if (-not $lib.ContainsKey($x[1])) { $lib[$x[1]] = New-Object System.Collections.Generic.List[object] }; $lib[$x[1]].Add(@($x[0], [double]::Parse($x[2], $inv), [double]::Parse($x[4], $inv))) } }
    $ig = 0; $di = 0; $nn = 0
    foreach ($nc in 1, 2) { foreach ($e in $todas[$nc]) { if (-not $lib.ContainsKey($e.Tk)) { continue }; $h0 = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($e.T).UtcDateTime, [Bar]::Z).ToString('yyyy-MM-dd HH:mm:ss', $inv)
        foreach ($k in 0..2) { $mx = 0.0; foreach ($q in $lib[$e.Tk]) { if ([string]::CompareOrdinal($q[0], $h0) -lt 0) { continue }; $b = if ($e.Up) { $q[1] } else { $q[2] }; if ($b -gt $mx) { $mx = $b } }
            $nn++; if (($mx -ge [Bar]::LIM[$k] + 1) -eq $e.Llega[$k]) { $ig++ } else { $di++ } } } }
    ""; "LIBRO POR SEGUNDO: $nn comparaciones (entrada x limite) en ventanas guardadas: coinciden $ig, distinto $di"
}
