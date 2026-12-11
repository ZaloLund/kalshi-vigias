# estudio_lineas.ps1 - LINEAS ZALO (11/12): la estrategia que practica Zalo, repetida sobre dias pasados con precios reales de Kalshi
# por minuto (bajar_kalshi_min.ps1). Plata de MENTIRA, solo lee. Reglas fijadas antes de mirar:
#  - Ultimo movimiento grande: maximo y minimo de los 60 min ANTERIORES a la vela que cruza (rango de 4+ velas normales). Lineas:
#    maximo, minimo y medio.
#  - Una vela CIERRA pasando una linea (la anterior cerro del otro lado). Se mira la SIGUIENTE: si cierra de vuelta adentro = TRAMPA
#    (entra al reves de la ruptura); si se sostiene afuera = RUPTURA (entra a favor).
#  - Entra al cerrar esa vela siguiente, a 20-60c, con 5 a 13 min por delante; una por ventana. Comision 7*p*(1-p).
#  - «Para no perder» = cuanto hay que acertar con lo que se gana y se pierde de verdad en promedio (aguantando es casi el precio + comision).
#  - Salidas puestas antes de entrar: aguantar al cierre, vender a 75c, o vender a entrada + 20c (llena si la compra pasa 1c arriba).
param([string]$Kmin, [string]$Velas, [string]$Salida = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Lz { public long T; public string Tipo, Linea; public bool Up; public double P, Agu, F75, M20; }
public static class Lineas {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V;
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes"};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); }
  static double Com(double p){return 7*(p/100)*(1-p/100);}
  // devuelve la senal de la vela b (recien cerrada) o null: "TRAMPA|maximo|Down"
  public static string Senal(double[][] v,int b){
    int p=b-1; if(p<62)return null; double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>();
    for(int j=p-60;j<p;j++){hi=Math.Max(hi,v[j][2]);lo=Math.Min(lo,v[j][1]);rg.Add(v[j][2]-v[j][1]);} rg.Sort(); if(hi-lo<4*rg[30])return null;
    foreach(var ln in new[]{Tuple.Create("maximo",hi),Tuple.Create("minimo",lo),Tuple.Create("medio",(hi+lo)/2)}){ double L=ln.Item2;
      int sg = v[p-1][4]<=L&&v[p][4]>L ? 1 : (v[p-1][4]>=L&&v[p][4]<L ? -1 : 0); if(sg==0)continue;
      bool sigue = sg*(v[b][4]-L)>0; return (sigue?"RUPTURA":"TRAMPA")+"|"+ln.Item1+"|"+((sigue?sg:-sg)==1?"Up":"Down"); }
    return null; }
  public static List<Lz> Correr(){ var r=new List<Lz>(); var hecho=new HashSet<long>();
    for(int b=70;b<V.Length;b++){ if(V[b][0]-V[b-70][0]!=4200)continue; long t=(long)V[b][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<300||f>780||hecho.Contains(cie))continue;
      var s=Senal(V,b); if(s==null)continue; var x=s.Split('|'); bool up=x[2]=="Up"; W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))continue;
      double a=up?m[0]:100-m[1]; if(a<20||a>60)continue; hecho.Add(cie);
      double agu=(w.Yes==up?100:0)-a-Com(a); double f75=agu, m20=agu; bool h75=false,h20=false;
      foreach(var kv in w.M){ if(kv.Key<t+60)continue; double bmx=up?kv.Value[2]:100-kv.Value[3]; if(!h75&&bmx>=76){f75=75-a-Com(a)-Com(75);h75=true;} if(!h20&&bmx>=a+21){m20=20-Com(a)-Com(a+20);h20=true;} }
      r.Add(new Lz{T=t,Tipo=x[0],Linea=x[1],Up=up,P=a,Agu=agu,F75=f75,M20=m20}); }
    return r; }
  public static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static string Fila(string nom,List<Lz> x,Func<Lz,double> g){ if(x.Count==0)return "  "+nom+": n=0";
    double p=x.Average(o=>o.P); var gw=x.Where(o=>g(o)>0).Select(g).ToList(); var gl=x.Where(o=>g(o)<=0).Select(g).ToList(); double aw=gw.Count>0?gw.Average():0, al=gl.Count>0?-gl.Average():0; double be=aw+al>0?al/(aw+al)*100:0; int racha=0,peor=0; foreach(var o in x.OrderBy(o=>o.T)){ if(g(o)>0)racha=0; else {racha++; peor=Math.Max(peor,racha);} }
    long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    var dias=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(g)).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0; for(int j=0;j<dias.Length;j++)s+=dias[rnd.Next(dias.Length)]; if(s>0)ok++;}
    return string.Format(I,"  {0,-26} n={1,4} | acierta {2,3:0}% | paga {3,4:0.0}c | para no perder {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | peor racha {6,2} | mitades {7:+0.0;-0.0} / {8:+0.0;-0.0} | bootstrap {9:0.00}",
      nom,x.Count,x.Count(o=>g(o)>0)*100.0/x.Count,p,be,x.Average(g),peor,a.Count>0?a.Average(g):0,b.Count>0?b.Average(g):0,ok/4000.0); }
}
'@
[Lineas]::Cargar($Kmin, $Velas); $r = [Lineas]::Correr()
"LINEAS ZALO, $($r.Count) entradas en $(@($r | ForEach-Object { [Lineas]::Dia($_.T) } | Select-Object -Unique).Count) dias"
foreach ($sal in @('aguantar al cierre', { param($o) $o.Agu }), @('vender a 75c', { param($o) $o.F75 }), @('vender a entrada + 20c', { param($o) $o.M20 })) {
    ""; "Salida: $($sal[0])"; $g = [Func[Lz, double]]$sal[1]
    [Lineas]::Fila('TODAS', $r, $g)
    foreach ($k in ($r | Group-Object Tipo | Sort-Object Name)) { [Lineas]::Fila($k.Name, [Collections.Generic.List[Lz]]@($k.Group), $g) }
    foreach ($k in ($r | Group-Object { "$($_.Tipo) en $($_.Linea)" } | Sort-Object Name)) { [Lineas]::Fila($k.Name, [Collections.Generic.List[Lz]]@($k.Group), $g) }
}
if ($Salida) { $r | Select-Object @{ n = 'Hora'; e = { [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($_.T).UtcDateTime, [Lineas]::Z).ToString('yyyy-MM-dd HH:mm', $inv) } }, Tipo, Linea, @{ n = 'Lado'; e = { if ($_.Up) { 'Up' } else { 'Down' } } }, P, Agu, F75, M20 | Export-Csv $Salida -NoTypeInformation -Encoding UTF8 }
