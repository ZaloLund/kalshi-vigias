# estudio_filtros.ps1 - FILTROS DE LECTURA de Zalo dentro de LINEAS ZALO (11/12; kalshi\notas\practica-zalo.md). Plata de MENTIRA.
# Base = LINEAS ZALO de estudio_lineas.ps1: 20-60c, faltan 5-13 min, aguantar al cierre, una por ventana (la 1.a que pasa el filtro).
# Filtros (fijados antes de mirar). p = vela que cruza la linea, b = la siguiente (la que decide), d = lado de la compra:
#   1 sin ruptura justito: descarta RUPTURA que cruzo por menos de $15 con volumen < 1x
#   2 ruptura fuerte: RUPTURA solo con volumen >= 3x y cuerpo de la vela que cruza >= 1.5 velas normales (TRAMPA igual)
#   3 trampa clara: TRAMPA solo si la ruptura fue justito (< $15) con volumen < 1x (RUPTURA igual)
#   4 mecha a favor: la vela b tiene mecha del lado contrario a la compra >= 40% de su rango y cierra a favor
#   5 estructura: los 3 minimos antes del cruce suben (Up) o los 3 maximos bajan (Down)
#   6 retest: la misma linea ya se habia cruzado para el mismo lado en los 15 min anteriores (rompe, vuelve, respeta)
#   7 sin velas encerradas: descarta si los 5 cierres anteriores quedaron en el 30% del medio del rango
#   8 tiempo alcanza: lo que falta al objetivo por minuto (en contra) <= lo que BTC se viene moviendo por minuto (15 min)
#   9 volumen relativo >= 1.5x en la vela que cruza
#  10 vela que decide con cuerpo >= 50% de su rango
#  11 impulso: las ultimas 4 velas van a favor de la compra
#  12 cerca del objetivo: |spot - objetivo| < 0.5 x (vela normal x raiz(min que faltan))
#  13 lejos del objetivo: lo mismo > 1
# Metodo: cada filtro solo con el 1.er mes. Los 3 mejores (n>=40, positivos en sus dos mitades) se combinan de a 2 y de a 3. La mejor
# de todo eso en el 1.er mes se JUZGA una sola vez con el 2.o mes: pasa con n>=20, las dos mitades positivas y bootstrap >= 0.95.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Fe { public long T, Cie; public bool Ruptura; public double P, Net; public bool[] F = new bool[14]; }
public static class Filtros {
  static CultureInfo I = CultureInfo.InvariantCulture; static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public double K; public Dictionary<long,double[]> M = new Dictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; public static List<Fe> Evs = new List<Fe>();
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); }
  public static void Eventos(){
    for(int b=82;b<V.Length;b++){ if(V[b][0]-V[b-82][0]!=4920)continue; int p=b-1; long t=(long)V[b][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<300||f>780)continue;
      double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>(); for(int j=p-60;j<p;j++){hi=Math.Max(hi,V[j][2]);lo=Math.Min(lo,V[j][1]);rg.Add(V[j][2]-V[j][1]);} rg.Sort(); double med=rg[30]; if(med<=0||hi-lo<4*med)continue;
      double vm=0; for(int j=p-20;j<p;j++)vm+=V[j][5]; vm/=20; W w; double[] m; if(vm<=0||!Ws.TryGetValue(cie,out w)||w.K<=0||!w.M.TryGetValue(t+60,out m))continue;
      double[] ls={hi,lo,(hi+lo)/2};
      for(int li=0;li<3;li++){ double L=ls[li]; int sg=V[p-1][4]<=L&&V[p][4]>L?1:(V[p-1][4]>=L&&V[p][4]<L?-1:0); if(sg==0)continue;
        bool sigue=sg*(V[b][4]-L)>0; int d=sigue?sg:-sg; bool up=d==1; double a=up?m[0]:100-m[1]; if(a<20||a>60)break;
        var e=new Fe{T=t,Cie=cie,Ruptura=sigue,P=a,Net=(w.Yes==up?100:0)-a-7*(a/100)*(1-a/100)};
        double pasa=sg*(V[p][4]-L), volr=V[p][5]/vm, cuerpoP=Math.Abs(V[p][4]-V[p][3])/med; double rb=V[b][2]-V[b][1], ob=V[b][3], cb=V[b][4];
        double mecha= rb<=0?0:(up?(Math.Min(ob,cb)-V[b][1]):(V[b][2]-Math.Max(ob,cb)))/rb;
        bool justito=pasa<15&&volr<1;
        e.F[1]=!(sigue&&justito); e.F[2]=!sigue||(volr>=3&&cuerpoP>=1.5); e.F[3]=sigue||justito;
        e.F[4]=mecha>=0.4&&d*(cb-ob)>0;
        e.F[5]=up?(V[p-3][1]<V[p-2][1]&&V[p-2][1]<V[p-1][1]):(V[p-3][2]>V[p-2][2]&&V[p-2][2]>V[p-1][2]);
        bool rt=false; for(int j=p-15;j<=p-2;j++) if(d*(V[j][4]-L)>0&&d*(V[j-1][4]-L)<=0)rt=true; e.F[6]=rt;
        bool enc=true; double mid=(hi+lo)/2; for(int j=p-5;j<p;j++) if(Math.Abs(V[j][4]-mid)>=0.15*(hi-lo))enc=false; e.F[7]=!enc;
        double rit=0; for(int j=b-14;j<=b;j++)rit+=Math.Abs(V[j][4]-V[j-1][4]); rit/=15; double pide=d*(w.K-cb)/(f/60.0); e.F[8]=pide<=rit;
        e.F[9]=volr>=1.5; e.F[10]=rb>0&&Math.Abs(cb-ob)>=0.5*rb; e.F[11]=d*(cb-V[b-4][4])>0;
        double z=Math.Abs(cb-w.K)/(med*Math.Sqrt(f/60.0)); e.F[12]=z<0.5; e.F[13]=z>1; e.F[0]=true;
        Evs.Add(e); break; } }
    Evs=Evs.OrderBy(o=>o.T).ToList(); }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  // devuelve n, media, mitad1, mitad2, acierta %, hace falta %, peor racha, bootstrap
  public static double[] Medir(int[] fs,long desde,long hasta){ var x=new List<Fe>(); var hecho=new HashSet<long>();
    foreach(var e in Evs){ if(e.T<desde||e.T>=hasta||hecho.Contains(e.Cie))continue; if(fs.Any(k=>!e.F[k]))continue; hecho.Add(e.Cie); x.Add(e); }
    if(x.Count==0)return new double[8]; long mit=(x[0].T+x[x.Count-1].T)/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    var gw=x.Where(o=>o.Net>0).ToList(); var gl=x.Where(o=>o.Net<=0).ToList(); double aw=gw.Count>0?gw.Average(o=>o.Net):0, al=gl.Count>0?-gl.Average(o=>o.Net):0;
    int rc=0,pe=0; foreach(var o in x){ if(o.Net>0)rc=0; else {rc++;pe=Math.Max(pe,rc);} }
    var g=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net)).ToArray(); var r=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[r.Next(g.Length)]; if(s>0)ok++;}
    return new[]{x.Count,x.Average(o=>o.Net),a.Count>0?a.Average(o=>o.Net):0,b.Count>0?b.Average(o=>o.Net):0,gw.Count*100.0/x.Count,aw+al>0?al/(aw+al)*100:0,pe,ok/4000.0}; }
}
'@
[Filtros]::Cargar($Kmin, $Velas); [Filtros]::Eventos()
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))).ToUnixTimeSeconds(); $fin = [long]::MaxValue
$nom = @('ninguno (LINEAS ZALO base)', 'sin ruptura justito', 'ruptura fuerte (3x)', 'trampa clara', 'mecha a favor', 'estructura a favor', 'solo retest', 'sin velas encerradas', 'tiempo alcanza', 'volumen >= 1.5x', 'vela que decide con cuerpo', 'impulso de 4 velas', 'cerca del objetivo', 'lejos del objetivo')
$fila = { param($n, $s) "  {0,-46} n={1,4} | acierta {2,3:0}% | hace falta {3,3:0}% | {4,6:+0.0;-0.0}c por contrato | peor racha {5,2} | mitades {6:+0.0;-0.0} / {7:+0.0;-0.0}" -f $n, $s[0], $s[4], $s[5], $s[1], $s[6], $s[2], $s[3] }
"1.er MES, cada filtro solo:"; $uno = @()
foreach ($k in 0..13) { $s = [Filtros]::Medir([int[]]@($k), 0, $cu); & $fila $nom[$k] $s; if ($k -gt 0) { $uno += [pscustomobject]@{ K = $k; S = $s } } }
$base = [Filtros]::Medir([int[]]@(0), 0, $cu)
$top = @($uno | Where-Object { $_.S[0] -ge 40 -and $_.S[2] -gt 0 -and $_.S[3] -gt 0 -and $_.S[1] -gt $base[1] } | Sort-Object { $_.S[1] } -Descending | Select-Object -First 3)
""; "Los mejores del 1.er mes (n>=40, positivos en las dos mitades): $(@($top | ForEach-Object { $nom[$_.K] }) -join ', ')"
$cand = @(); foreach ($t in $top) { $cand += , @($t.K) }
for ($i = 0; $i -lt $top.Count; $i++) { for ($j = $i + 1; $j -lt $top.Count; $j++) { $cand += , @($top[$i].K, $top[$j].K) } }; if ($top.Count -eq 3) { $cand += , @($top[0].K, $top[1].K, $top[2].K) }
"1.er MES, combinaciones:"; $res = @()
foreach ($c in $cand | Where-Object { $_.Count -gt 1 }) { $s = [Filtros]::Medir([int[]]$c, 0, $cu); & $fila (($c | ForEach-Object { $nom[$_] }) -join ' + ') $s }
foreach ($c in $cand) { $res += [pscustomobject]@{ C = $c; S = [Filtros]::Medir([int[]]$c, 0, $cu) } }
$el = @($res | Where-Object { $_.S[0] -ge 40 -and $_.S[2] -gt 0 -and $_.S[3] -gt 0 } | Sort-Object { $_.S[1] } -Descending)
""; if (-not $el.Count) { "JUICIO: ningun filtro ni combinacion fue positivo en las dos mitades del 1.er mes; no hay nada que juzgar." } else {
    $q = $el[0]; $h = [Filtros]::Medir([int[]]$q.C, $cu, $fin); $n = ($q.C | ForEach-Object { $nom[$_] }) -join ' + '
    "JUICIO con el 2.o mes (una sola, elegida en el 1.er mes con {0:+0.0;-0.0}c):" -f $q.S[1]; & $fila $n $h
    "  bootstrap {0:0.00} -> {1}" -f $h[7], $(if ($h[0] -ge 20 -and $h[2] -gt 0 -and $h[3] -gt 0 -and $h[7] -ge 0.95) { 'PASA' } else { 'no pasa' }) }
""; "2.o MES, cada filtro solo (referencia, no se elige con esto):"; foreach ($k in 0..13) { & $fila $nom[$k] ([Filtros]::Medir([int[]]@($k), $cu, $fin)) }
