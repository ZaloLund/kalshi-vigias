# estudio_mapa.ps1 - MAPA DE VARIANTES de LINEAS ZALO (11/12, pedido de Zalo: una sola estrategia, probar todo adentro). Plata de MENTIRA.
# Datos: bajar_kalshi_min.ps1 (precio de Kalshi por minuto + velas de 1 min). Metodo fijado antes de mirar:
#  - Senal base = la de estudio_lineas.ps1, pero cada linea por separado. Dimensiones (todas las combinaciones):
#    linea (maximo/minimo/medio/cualquiera) x tipo (TRAMPA/RUPTURA/cualquiera) x precio (2-20/20-40/40-60/60-80/80-98) x
#    minutos que faltan (2-5/5-9/9-13) x rango del movimiento (4-6/6-10/10+ velas normales) x volumen de la vela que cruza contra
#    las 20 anteriores (bajo <1x / alto >=1x / cualquiera) x salida (aguantar / +10c / +20c / vender a 75c / bid >= valor justo).
#  - Una entrada por ventana y variante (la primera que cumple). Comision 7*p*(1-p) en cada punta.
#  - ELEGIR solo con el 1.er mes (antes de -Corte): n>=40 y positiva en sus dos mitades. JUZGAR solo con el 2.o mes las 3 mejores:
#    pasa con n>=20, positiva en sus dos mitades y bootstrap por dia >= 1 - 0.05/3.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Ev { public long T, Cie; public int Lin, Tipo, Pb, Fb, Rb, Vb; public double P; public double[] X = new double[5]; }
public class Res { public string Nom; public int N; public double M, M1, M2, Boot, Acierta, Hace; public List<double[]> Hol; }
public static class Mapa {
  static CultureInfo I = CultureInfo.InvariantCulture; static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  public static List<Ev> Evs = new List<Ev>();
  public static string[] LIN={"maximo","minimo","medio"}, TIPO={"TRAMPA","RUPTURA"}, PRE={"2-20c","20-40c","40-60c","60-80c","80-98c"}, FAL={"faltan 2-5","faltan 5-9","faltan 9-13"}, RAN={"rango 4-6","rango 6-10","rango 10+"}, VOL={"volumen bajo","volumen alto"}, SAL={"aguantar","+10c","+20c","vender a 75c","bid >= justo"};
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static double Phi(double z){ double t=1/(1+0.3275911*Math.Abs(z)/Math.Sqrt(2)); double e=1-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-0.284496736)*t+0.254829592)*t*Math.Exp(-z*z/2); return 0.5*(1+(z<0?-e:e)); }
  static double FairUp(long t,long cie,double K){ int i; if(K<=0||!Ix.TryGetValue(t-60,out i)||i<61)return -1; double s2=0; for(int j=i-59;j<=i;j++){double d=V[j][4]-V[j-1][4];s2+=d*d;} double sd=Math.Sqrt(s2/60); if(sd<=0)return -1; return Phi((V[i][4]-K)/(sd*Math.Sqrt((cie-t)/60.0)))*100; }
  static double Com(double p){return 7*(p/100)*(1-p/100);}
  public static void Eventos(){
    for(int b=82;b<V.Length;b++){ if(V[b][0]-V[b-82][0]!=4920)continue; int p=b-1; long t=(long)V[b][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<120||f>780)continue;
      double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>(); for(int j=p-60;j<p;j++){hi=Math.Max(hi,V[j][2]);lo=Math.Min(lo,V[j][1]);rg.Add(V[j][2]-V[j][1]);} rg.Sort(); double k=(hi-lo)/rg[30]; if(rg[30]<=0||k<4)continue;
      double vm=0; for(int j=p-20;j<p;j++)vm+=V[j][5]; vm/=20; if(vm<=0)continue;
      W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))continue;
      double[] ls={hi,lo,(hi+lo)/2};
      for(int li=0;li<3;li++){ double L=ls[li]; int sg=V[p-1][4]<=L&&V[p][4]>L?1:(V[p-1][4]>=L&&V[p][4]<L?-1:0); if(sg==0)continue;
        bool sigue=sg*(V[b][4]-L)>0; bool up=(sigue?sg:-sg)==1; double a=up?m[0]:100-m[1]; if(a<2||a>98)continue;
        var e=new Ev{T=t,Cie=cie,Lin=li,Tipo=sigue?1:0,P=a,Pb=a<20?0:a<40?1:a<60?2:a<80?3:4,Fb=f<300?0:f<540?1:2,Rb=k<6?0:k<10?1:2,Vb=V[p][5]<vm?0:1};
        double agu=(w.Yes==up?100:0)-a-Com(a); for(int s=0;s<5;s++)e.X[s]=agu; bool[] h=new bool[5];
        foreach(var kv in w.M){ if(kv.Key<t+60)continue; double bmx=up?kv.Value[2]:100-kv.Value[3];
          if(!h[1]&&a+10<=99&&bmx>=a+11){e.X[1]=10-Com(a)-Com(a+10);h[1]=true;} if(!h[2]&&a+20<=99&&bmx>=a+21){e.X[2]=20-Com(a)-Com(a+20);h[2]=true;} if(!h[3]&&a<75&&bmx>=76){e.X[3]=75-a-Com(a)-Com(75);h[3]=true;}
          long tm=kv.Key-60; if(!h[4]&&tm>t&&cie-tm>=60){ double fu=FairUp(tm,cie,w.K); double bid=up?kv.Value[1]:100-kv.Value[0]; if(fu>=0&&bid>0&&bid>=(up?fu:100-fu)){e.X[4]=bid-a-Com(a)-Com(bid);h[4]=true;} } }
        Evs.Add(e); } }
    Evs=Evs.OrderBy(e=>e.T).ToList(); }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double Boot(List<double[]> x){ var g=x.GroupBy(o=>Dia((long)o[0])).Select(q=>q.Sum(o=>o[1])).ToArray(); if(g.Length==0)return 0; var r=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[r.Next(g.Length)]; if(s>0)ok++;} return ok/4000.0; }
  public static Res Medir(string nom,List<double[]> x){ var r=new Res{Nom=nom,N=x.Count}; if(x.Count==0)return r; r.M=x.Average(o=>o[1]); long mit=((long)x[0][0]+(long)x[x.Count-1][0])/2;
    var a=x.Where(o=>o[0]<mit).ToList(); var b=x.Where(o=>o[0]>=mit).ToList(); r.M1=a.Count>0?a.Average(o=>o[1]):0; r.M2=b.Count>0?b.Average(o=>o[1]):0;
    var gw=x.Where(o=>o[1]>0).ToList(); var gl=x.Where(o=>o[1]<=0).ToList(); double aw=gw.Count>0?gw.Average(o=>o[1]):0, al=gl.Count>0?-gl.Average(o=>o[1]):0; r.Acierta=gw.Count*100.0/x.Count; r.Hace=aw+al>0?al/(aw+al)*100:0; return r; }
  public static List<Res> Correr(long corte){ var sal=new List<Res>();
    for(int li=-1;li<3;li++)for(int ti=-1;ti<2;ti++)for(int pb=0;pb<5;pb++)for(int fb=0;fb<3;fb++)for(int rb=0;rb<3;rb++)for(int vb=-1;vb<2;vb++)for(int s=0;s<5;s++){
      if(s==3&&pb>=3)continue; if((s==1&&pb==4)||(s==2&&pb==4))continue;
      var d=new List<double[]>(); var h=new List<double[]>(); var hecho=new HashSet<long>();
      foreach(var e in Evs){ if(hecho.Contains(e.Cie))continue; if((li>=0&&e.Lin!=li)||(ti>=0&&e.Tipo!=ti)||e.Pb!=pb||e.Fb!=fb||e.Rb!=rb||(vb>=0&&e.Vb!=vb))continue; hecho.Add(e.Cie); (e.T<corte?d:h).Add(new double[]{e.T,e.X[s]}); }
      var r=Medir(string.Format("{0} | {1} | {2} | {3} | {4} | {5} | {6}", li<0?"cualquier linea":"linea "+LIN[li], ti<0?"trampa o ruptura":TIPO[ti], PRE[pb], FAL[fb], RAN[rb], vb<0?"cualquier volumen":VOL[vb], SAL[s]), d); r.Hol=h; sal.Add(r); }
    return sal; }
  // mapa por dimension: todas las entradas (una por ventana) del 1.er y 2.o mes, aguantando
  public static string Dim(string nom,Func<Ev,int> f,string[] et,long corte,int s){ var o=new List<string>(); for(int k=0;k<et.Length;k++){ var d=new List<double[]>();var h=new List<double[]>();var hd=new HashSet<long>();var hh=new HashSet<long>();
      foreach(var e in Evs){ if(f(e)!=k)continue; if(e.T<corte){ if(hd.Add(e.Cie))d.Add(new double[]{e.T,e.X[s]}); } else { if(hh.Add(e.Cie))h.Add(new double[]{e.T,e.X[s]}); } }
      var a=Medir("",d); var b=Medir("",h); o.Add(string.Format(I,"    {0,-14} 1.er mes n={1,4} {2,6:+0.0;-0.0}c | 2.o mes n={3,4} {4,6:+0.0;-0.0}c",et[k],a.N,a.M,b.N,b.M)); }
    return nom+":\n"+string.Join("\n",o); }
}
'@
[Mapa]::Cargar($Kmin, $Velas); [Mapa]::Eventos()
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))).ToUnixTimeSeconds()
"cruces de linea con precio: $([Mapa]::Evs.Count)"
""; "MAPA POR DIMENSION (cada una sola, aguantando al cierre; una entrada por ventana):"
[Mapa]::Dim('linea', [Func[Ev, int]] { param($e) $e.Lin }, [Mapa]::LIN, $cu, 0); [Mapa]::Dim('tipo', [Func[Ev, int]] { param($e) $e.Tipo }, [Mapa]::TIPO, $cu, 0)
[Mapa]::Dim('precio', [Func[Ev, int]] { param($e) $e.Pb }, [Mapa]::PRE, $cu, 0); [Mapa]::Dim('minutos', [Func[Ev, int]] { param($e) $e.Fb }, [Mapa]::FAL, $cu, 0)
[Mapa]::Dim('rango', [Func[Ev, int]] { param($e) $e.Rb }, [Mapa]::RAN, $cu, 0); [Mapa]::Dim('volumen', [Func[Ev, int]] { param($e) $e.Vb }, [Mapa]::VOL, $cu, 0)
"salida (todas las entradas a 2-60c):"; foreach ($s in 0..4) { [Mapa]::Dim("  $([Mapa]::SAL[$s])", [Func[Ev, int]] { param($e) if ($e.P -le 60) { 0 } else { 1 } }, @('2-60c', '60-98c'), $cu, $s) | Select-Object -First 1 }
$todo = [Mapa]::Correr($cu)
$el = @($todo | Where-Object { $_.N -ge 40 -and $_.M1 -gt 0 -and $_.M2 -gt 0 } | Sort-Object M -Descending)
""; "VARIANTES probadas: $($todo.Count). Positivas en las dos mitades del 1.er mes con n>=40: $($el.Count). Las 10 mejores del 1.er mes:"
foreach ($r in ($el | Select-Object -First 10)) { "  {0,-112} n={1,3} acierta {2,3:0}% hace falta {3,3:0}% {4,6:+0.0;-0.0}c" -f $r.Nom, $r.N, $r.Acierta, $r.Hace, $r.M }
""; "JUICIO con el 2.o mes (las 3 mejores; pasa con n>=20, dos mitades positivas y bootstrap >= 0.983):"
foreach ($r in ($el | Select-Object -First 3)) { $h = [Mapa]::Medir($r.Nom, $r.Hol); $b = [Mapa]::Boot($r.Hol)
    "  {0,-112} n={1,3} acierta {2,3:0}% hace falta {3,3:0}% {4,6:+0.0;-0.0}c (mitades {5:+0.0;-0.0} / {6:+0.0;-0.0}) bootstrap {7:0.00} -> {8}" -f $r.Nom, $h.N, $h.Acierta, $h.Hace, $h.M, $h.M1, $h.M2, $b, $(if ($h.N -ge 20 -and $h.M1 -gt 0 -and $h.M2 -gt 0 -and $b -ge 0.983) { 'PASA' } else { 'no pasa' }) }
$pos2 = @($el | ForEach-Object { $h = [Mapa]::Medir('', $_.Hol); if ($h.N -ge 20 -and $h.M -gt 0) { 1 } }).Count
""; "Control: de las $($el.Count) elegidas en el 1.er mes, $pos2 siguen positivas en el 2.o (si fuera puro azar, cerca de la mitad)."
