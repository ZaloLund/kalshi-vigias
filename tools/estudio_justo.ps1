# estudio_justo.ps1 - idea de Zalo (11/12): entrar a CUALQUIER precio cuando el valor justo propio esta arriba del ask, y salir con
# SALIDA DINAMICA. Plata de MENTIRA, solo lee (bajar_kalshi_min.ps1). Reglas fijadas antes de mirar:
#  - Valor justo de Up = Phi((spot - objetivo) / (sd * raiz(min que faltan))), sd = movimiento tipico de 1 min en los ultimos 60 min.
#    Solo con velas YA cerradas. Precios = apertura de cada minuto en Kalshi (ask para comprar, bid para vender). Comision 7*p*(1-p).
#  - Entra: la 1.a vez en la ventana (2 a 14 min por delante) que un lado tiene valor justo >= ask + X (X = 5, 10, 15), ask 2-98c.
#  - Salidas: A) vender cuando el bid >= valor justo de ese minuto; B) A o vender si el valor justo cae debajo de lo que pago;
#    C) aguantar al cierre (referencia).
#  - Se ELIGE la mejor (X, salida) con el 1.er mes (n>=40, positiva en sus dos mitades) y se JUZGA solo con el 2.o mes.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Jt { public long T; public double P, Net; }
public static class Justo {
  static CultureInfo I = CultureInfo.InvariantCulture; static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static double Phi(double z){ double t=1/(1+0.3275911*Math.Abs(z)/Math.Sqrt(2)); double e=1-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-0.284496736)*t+0.254829592)*t*Math.Exp(-z*z/2); return 0.5*(1+(z<0?-e:e)); }
  static double Com(double p){return 7*(p/100)*(1-p/100);}
  static double FairUp(long t,long cie,double K){ int i; if(!Ix.TryGetValue(t-60,out i)||i<61)return -1; double s2=0; for(int j=i-59;j<=i;j++){double d=V[j][4]-V[j-1][4];s2+=d*d;} double sd=Math.Sqrt(s2/60); if(sd<=0)return -1; return Phi((V[i][4]-K)/(sd*Math.Sqrt((cie-t)/60.0)))*100; }
  // salida: 0 aguantar, 1 bid >= justo, 2 = 1 o justo < pagado
  public static List<Jt> Correr(double x,int salida){ var r=new List<Jt>();
    foreach(var kv in Ws){ var w=kv.Value; if(w.K<=0)continue; long cie=kv.Key; bool dentro=false; bool up=false; double pago=0; long t0=0;
      foreach(var m in w.M){ long t=m.Key-60; long f=cie-t; double fu=FairUp(t,cie,w.K); if(fu<0)continue; double ya=m.Value[0], yb=m.Value[1];
        if(!dentro){ if(f<120||f>840)continue; foreach(bool u in new[]{true,false}){ double a=u?ya:100-yb, fj=u?fu:100-fu; if(a>=2&&a<=98&&fj>=a+x){dentro=true;up=u;pago=a;t0=t;break;} } continue; }
        if(salida==0||f<60)continue; double bid=up?yb:100-ya, fn=up?fu:100-fu; if(bid<=0)continue;
        if(bid>=fn||(salida==2&&fn<pago)){ r.Add(new Jt{T=t0,P=pago,Net=bid-pago-Com(pago)-Com(bid)}); dentro=false; break; } }
      if(dentro) r.Add(new Jt{T=t0,P=pago,Net=(w.Yes==up?100:0)-pago-Com(pago)}); }
    return r.OrderBy(o=>o.T).ToList(); }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double[] Est(List<Jt> x){ if(x.Count==0)return new double[7]; long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    var gw=x.Where(o=>o.Net>0).ToList(); var gl=x.Where(o=>o.Net<=0).ToList(); double aw=gw.Count>0?gw.Average(o=>o.Net):0, al=gl.Count>0?-gl.Average(o=>o.Net):0;
    int rc=0,pe=0; foreach(var o in x){ if(o.Net>0)rc=0; else {rc++; pe=Math.Max(pe,rc);} }
    var dias=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net)).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<dias.Length;j++)s+=dias[rnd.Next(dias.Length)]; if(s>0)ok++;}
    return new[]{x.Count, gw.Count*100.0/x.Count, x.Average(o=>o.P), aw+al>0?al/(aw+al)*100:0, x.Average(o=>o.Net), pe, a.Count>0?a.Average(o=>o.Net):0, b.Count>0?b.Average(o=>o.Net):0, ok/4000.0}; }
}
'@
[Justo]::Cargar($Kmin, $Velas)
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))).ToUnixTimeSeconds()
$nom = @{ 0 = 'aguantar al cierre'; 1 = 'vender si bid >= justo'; 2 = 'bid >= justo o justo < pagado' }
$fila = { param($n, $s) "  {0,-44} n={1,4} | acierta {2,3:0}% | paga {3,4:0.0}c | para no perder {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | peor racha {6,2} | mitades {7:+0.0;-0.0} / {8:+0.0;-0.0} | bootstrap {9:0.00}" -f $n, $s[0], $s[1], $s[2], $s[3], $s[4], $s[5], $s[6], $s[7], $s[8] }
$res = @()
foreach ($x in 5, 10, 15) { foreach ($sa in 0, 1, 2) {
    $r = [Justo]::Correr($x, $sa); $a = [Collections.Generic.List[Jt]]@($r | Where-Object { $_.T -lt $cu }); $b = [Collections.Generic.List[Jt]]@($r | Where-Object { $_.T -ge $cu })
    $res += [pscustomobject]@{ N = "justo >= ask + $x, $($nom[$sa])"; A = [Justo]::Est($a); B = [Justo]::Est($b) } } }
"1.er MES (para elegir):"; foreach ($q in $res) { & $fila $q.N $q.A }
$el = @($res | Where-Object { $_.A[0] -ge 40 -and $_.A[6] -gt 0 -and $_.A[7] -gt 0 } | Sort-Object { $_.A[4] } -Descending)
""; "2.o MES (juicio; pasa con n>=20, las dos mitades positivas y bootstrap >= 0.95):"
if (-not $el.Count) { "  ninguna variante fue positiva en las dos mitades del 1.er mes: no hay nada que juzgar." } else { $q = $el[0]; & $fila "ELEGIDA: $($q.N)" $q.B; "  -> " + $(if ($q.B[0] -ge 20 -and $q.B[6] -gt 0 -and $q.B[7] -gt 0 -and $q.B[8] -ge 0.95) { 'PASA' } else { 'no pasa' }) }
""; "2.o MES, todas (referencia):"; foreach ($q in $res) { & $fila $q.N $q.B }
