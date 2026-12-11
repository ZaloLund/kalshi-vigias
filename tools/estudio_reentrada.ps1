# estudio_reentrada.ps1 - LINEAS ZALO con RE-ENTRADAS en la misma ventana (11/12, Zalo opera varias veces por ventana). Plata de MENTIRA.
# Senal = la de estudio_lineas.ps1 (primera linea cruzada en ese minuto), comprando a 20-60c con 2-13 min por delante.
# UNA: solo la primera senal de cada ventana. VARIAS: despues de cada salida se permite otra entrada si aparece otra senal
#   (la entrada tiene que ser despues del minuto de la salida). Salidas: +10c, +20c (llena si la compra de ese lado pasa 1c
#   arriba en algun minuto), bid >= valor justo, aguantar al cierre (aguantando no hay re-entrada: ya estas adentro hasta el final).
# Comision 7*p*(1-p) en cada punta. Se informa: c por contrato, c por ventana con entradas, comisiones totales, peor racha,
#   1.er mes y 2.o mes por separado (corte -Corte), bootstrap por dia del 2.o mes.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Tr { public long T, Cie, Sale; public double Net, Com; }
public static class Reent {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  class Sg { public long T, Cie; public bool Up; public double P; }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>(); static List<Sg> Sgs = new List<Sg>();
  static double D(string s){return double.Parse(s,I);} static double Com(double p){return 7*(p/100)*(1-p/100);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static double Phi(double z){ double t=1/(1+0.3275911*Math.Abs(z)/Math.Sqrt(2)); double e=1-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-0.284496736)*t+0.254829592)*t*Math.Exp(-z*z/2); return 0.5*(1+(z<0?-e:e)); }
  static double FairUp(long t,long cie,double K){ int i; if(K<=0||!Ix.TryGetValue(t-60,out i)||i<61)return -1; double s2=0; for(int j=i-59;j<=i;j++){double d=V[j][4]-V[j-1][4];s2+=d*d;} double sd=Math.Sqrt(s2/60); if(sd<=0)return -1; return Phi((V[i][4]-K)/(sd*Math.Sqrt((cie-t)/60.0)))*100; }
  public static void Senales(){
    for(int b=82;b<V.Length;b++){ if(V[b][0]-V[b-82][0]!=4920)continue; int p=b-1; long t=(long)V[b][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<120||f>780)continue;
      double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>(); for(int j=p-60;j<p;j++){hi=Math.Max(hi,V[j][2]);lo=Math.Min(lo,V[j][1]);rg.Add(V[j][2]-V[j][1]);} rg.Sort(); if(rg[30]<=0||hi-lo<4*rg[30])continue;
      W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))continue; double[] ls={hi,lo,(hi+lo)/2};
      for(int li=0;li<3;li++){ double L=ls[li]; int sg=V[p-1][4]<=L&&V[p][4]>L?1:(V[p-1][4]>=L&&V[p][4]<L?-1:0); if(sg==0)continue;
        bool sigue=sg*(V[b][4]-L)>0; bool up=(sigue?sg:-sg)==1; double a=up?m[0]:100-m[1]; if(a>=20&&a<=60)Sgs.Add(new Sg{T=t,Cie=cie,Up=up,P=a}); break; } } }
  // s: 0=+10, 1=+20, 2=valor justo, 3=aguantar
  static Tr Salir(Sg g,int s){ var w=Ws[g.Cie]; double a=g.P; var r=new Tr{T=g.T,Cie=g.Cie,Sale=g.Cie,Net=(w.Yes==g.Up?100:0)-a-Com(a),Com=Com(a)};
    if(s==3)return r;
    foreach(var kv in w.M){ if(kv.Key<g.T+60)continue;
      if(s<2){ double obj=a+(s==0?10:20); if(obj>99)break; double bmx=g.Up?kv.Value[2]:100-kv.Value[3]; if(bmx>=obj+1){r.Net=obj-a-Com(a)-Com(obj);r.Com=Com(a)+Com(obj);r.Sale=kv.Key;return r;} }
      else { long tm=kv.Key-60; if(tm<=g.T||g.Cie-tm<60)continue; double fu=FairUp(tm,g.Cie,w.K); double bid=g.Up?kv.Value[1]:100-kv.Value[0]; if(fu>=0&&bid>0&&bid>=(g.Up?fu:100-fu)){r.Net=bid-a-Com(a)-Com(bid);r.Com=Com(a)+Com(bid);r.Sale=tm;return r;} } }
    return r; }
  public static List<Tr> Correr(int s,bool varias){ var o=new List<Tr>(); long cieAct=-1, libre=0;
    foreach(var g in Sgs){ if(g.Cie!=cieAct){cieAct=g.Cie;libre=0;} else if(!varias||libre<0)continue; if(g.T<libre)continue;
      var r=Salir(g,s); o.Add(r); libre=(varias&&r.Sale<g.Cie)?r.Sale:-1; }
    return o; }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double[] Est(List<Tr> x){ if(x.Count==0)return new double[8]; int rc=0,pe=0; foreach(var o in x){ if(o.Net>0)rc=0; else {rc++;pe=Math.Max(pe,rc);} }
    var g=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net)).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[rnd.Next(g.Length)]; if(s>0)ok++;}
    int nw=x.Select(o=>o.Cie).Distinct().Count();
    return new[]{x.Count, nw, x.Average(o=>o.Net), x.Sum(o=>o.Net)/nw, x.Sum(o=>o.Com), pe, ok/4000.0, x.Count(o=>o.Net>0)*100.0/x.Count}; }
}
'@
[Reent]::Cargar($Kmin, $Velas); [Reent]::Senales()
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [Reent]::Z)).ToUnixTimeSeconds()
$sal = @('+10c', '+20c', 'bid >= valor justo', 'aguantar')
"LINEAS ZALO a 20-60c, 61 dias. Una entrada por ventana contra varias (re-entrada despues de cada salida):"
foreach ($s in 0..3) { ""; "SALIDA $($sal[$s]):"
    foreach ($v in $false, $true) { $r = [Reent]::Correr($s, $v)
        foreach ($par in @('1.er mes', @($r | Where-Object { $_.T -lt $cu })), @('2.o mes', @($r | Where-Object { $_.T -ge $cu }))) {
            $e = [Reent]::Est([Collections.Generic.List[Tr]]$par[1])
            "  {0,-6} {1}: entradas {2,4} en {3,4} ventanas | acierta {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | {6,6:+0.0;-0.0}c por ventana | comisiones {7,6:0}c | peor racha {8,2} | bootstrap {9:0.00}" -f $(if ($v) { 'VARIAS' } else { 'UNA' }), $par[0], $e[0], $e[1], $e[7], $e[2], $e[3], $e[4], $e[5], $e[6] } } }
