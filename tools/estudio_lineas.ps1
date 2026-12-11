# estudio_lineas.ps1 - LINEAS ZALO (11/12): la estrategia que practica Zalo, repetida sobre dias pasados con precios reales de Kalshi
# por minuto (bajar_kalshi_min.ps1). Plata de MENTIRA, solo lee. Reglas fijadas antes de mirar:
#  - Ultimo movimiento grande: maximo y minimo de los 60 min ANTERIORES a la vela que cruza (rango de 4+ velas normales). Lineas:
#    maximo, minimo y medio.
#  - Una vela CIERRA pasando una linea (la anterior cerro del otro lado). Se mira la SIGUIENTE: si cierra de vuelta adentro = TRAMPA
#    (entra al reves de la ruptura); si se sostiene afuera = RUPTURA (entra a favor).
#  - Entra al cerrar esa vela siguiente, a 20-60c, con 5 a 13 min por delante; una por ventana. Comision 7*p*(1-p).
#  - «Para no perder» = cuanto hay que acertar con lo que se gana y se pierde de verdad en promedio (aguantando es casi el precio + comision).
#  - Salidas puestas antes de entrar: aguantar al cierre, vender a 75c, o vender a entrada + 20c (llena si la compra pasa 1c arriba).
#  - -Bandas (11/12, idea de Zalo): la MISMA senal a cualquier precio 2-98c, con dos salidas dinamicas mas: D1 = vender cuando el bid
#    (apertura de un minuto posterior) >= valor justo de ese minuto; D2 = D1 o vender si el valor justo cae debajo de lo pagado. Valor
#    justo = Phi((spot - objetivo) / (sd 1 min de 60 min * raiz(min que faltan))). Se elige franja y salida con el 1.er mes (antes de
#    -Corte) y se juzga SOLO con el 2.o: pasa con n>=20, las dos mitades positivas y bootstrap >= 0.95.
param([string]$Kmin, [string]$Velas, [string]$Salida = '', [double]$Min = 20, [double]$Max = 60, [switch]$Bandas, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Lz { public long T; public string Tipo, Linea; public bool Up; public double P, Agu, F75, M20, D1, D2; }
public static class Lineas {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static double Phi(double z){ double t=1/(1+0.3275911*Math.Abs(z)/Math.Sqrt(2)); double e=1-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-0.284496736)*t+0.254829592)*t*Math.Exp(-z*z/2); return 0.5*(1+(z<0?-e:e)); }
  static double FairUp(long t,long cie,double K){ int i; if(K<=0||!Ix.TryGetValue(t-60,out i)||i<61)return -1; double s2=0; for(int j=i-59;j<=i;j++){double d=V[j][4]-V[j-1][4];s2+=d*d;} double sd=Math.Sqrt(s2/60); if(sd<=0)return -1; return Phi((V[i][4]-K)/(sd*Math.Sqrt((cie-t)/60.0)))*100; }
  static double Com(double p){return 7*(p/100)*(1-p/100);}
  // devuelve la senal de la vela b (recien cerrada) o null: "TRAMPA|maximo|Down"
  public static string Senal(double[][] v,int b){
    int p=b-1; if(p<62)return null; double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>();
    for(int j=p-60;j<p;j++){hi=Math.Max(hi,v[j][2]);lo=Math.Min(lo,v[j][1]);rg.Add(v[j][2]-v[j][1]);} rg.Sort(); if(hi-lo<4*rg[30])return null;
    foreach(var ln in new[]{Tuple.Create("maximo",hi),Tuple.Create("minimo",lo),Tuple.Create("medio",(hi+lo)/2)}){ double L=ln.Item2;
      int sg = v[p-1][4]<=L&&v[p][4]>L ? 1 : (v[p-1][4]>=L&&v[p][4]<L ? -1 : 0); if(sg==0)continue;
      bool sigue = sg*(v[b][4]-L)>0; return (sigue?"RUPTURA":"TRAMPA")+"|"+ln.Item1+"|"+((sigue?sg:-sg)==1?"Up":"Down"); }
    return null; }
  public static List<Lz> Correr(double amin,double amax){ var r=new List<Lz>(); var hecho=new HashSet<long>();
    for(int b=70;b<V.Length;b++){ if(V[b][0]-V[b-70][0]!=4200)continue; long t=(long)V[b][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<300||f>780||hecho.Contains(cie))continue;
      var s=Senal(V,b); if(s==null)continue; var x=s.Split('|'); bool up=x[2]=="Up"; W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))continue;
      double a=up?m[0]:100-m[1]; if(a<amin||a>amax)continue; hecho.Add(cie);
      double agu=(w.Yes==up?100:0)-a-Com(a); double f75=agu, m20=agu; bool h75=false,h20=false;
      foreach(var kv in w.M){ if(kv.Key<t+60)continue; double bmx=up?kv.Value[2]:100-kv.Value[3]; if(!h75&&bmx>=76){f75=75-a-Com(a)-Com(75);h75=true;} if(!h20&&a+20<=99&&bmx>=a+21){m20=20-Com(a)-Com(a+20);h20=true;} }
      double d1=agu,d2=agu; bool x1=false,x2=false; foreach(var kv in w.M){ long tm=kv.Key-60; if(tm<=t||cie-tm<60)continue; double fu=FairUp(tm,cie,w.K); if(fu<0)continue; double fj=up?fu:100-fu, bid=up?kv.Value[1]:100-kv.Value[0]; if(bid<=0)continue; double v=bid-a-Com(a)-Com(bid); if(!x1&&bid>=fj){d1=v;x1=true;} if(!x2&&(bid>=fj||fj<a)){d2=v;x2=true;} }
      r.Add(new Lz{T=t,Tipo=x[0],Linea=x[1],Up=up,P=a,Agu=agu,F75=f75,M20=m20,D1=d1,D2=d2}); }
    return r; }
  public static double[] Nums(List<Lz> x,Func<Lz,double> g){ if(x.Count==0)return new double[5]; long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList(); var dias=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(g)).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0; for(int j=0;j<dias.Length;j++)s+=dias[rnd.Next(dias.Length)]; if(s>0)ok++;} return new[]{x.Count,x.Average(g),a.Count>0?a.Average(g):0,b.Count>0?b.Average(g):0,ok/4000.0}; }
  public static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static string Fila(string nom,List<Lz> x,Func<Lz,double> g){ if(x.Count==0)return "  "+nom+": n=0";
    double p=x.Average(o=>o.P); var gw=x.Where(o=>g(o)>0).Select(g).ToList(); var gl=x.Where(o=>g(o)<=0).Select(g).ToList(); double aw=gw.Count>0?gw.Average():0, al=gl.Count>0?-gl.Average():0; double be=aw+al>0?al/(aw+al)*100:0; int racha=0,peor=0; foreach(var o in x.OrderBy(o=>o.T)){ if(g(o)>0)racha=0; else {racha++; peor=Math.Max(peor,racha);} }
    long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    var dias=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(g)).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0; for(int j=0;j<dias.Length;j++)s+=dias[rnd.Next(dias.Length)]; if(s>0)ok++;}
    return string.Format(I,"  {0,-26} n={1,4} | acierta {2,3:0}% | paga {3,4:0.0}c | para no perder {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | peor racha {6,2} | mitades {7:+0.0;-0.0} / {8:+0.0;-0.0} | bootstrap {9:0.00}",
      nom,x.Count,x.Count(o=>g(o)>0)*100.0/x.Count,p,be,x.Average(g),peor,a.Count>0?a.Average(g):0,b.Count>0?b.Average(g):0,ok/4000.0); }
}
'@
[Lineas]::Cargar($Kmin, $Velas); $r = [Lineas]::Correr($(if ($Bandas) { 2 } else { $Min }), $(if ($Bandas) { 98 } else { $Max }))
if (-not $Bandas) {
"LINEAS ZALO, $($r.Count) entradas en $(@($r | ForEach-Object { [Lineas]::Dia($_.T) } | Select-Object -Unique).Count) dias"
foreach ($sal in @('aguantar al cierre', { param($o) $o.Agu }), @('vender a 75c', { param($o) $o.F75 }), @('vender a entrada + 20c', { param($o) $o.M20 })) {
    ""; "Salida: $($sal[0])"; $g = [Func[Lz, double]]$sal[1]
    [Lineas]::Fila('TODAS', $r, $g)
    foreach ($k in ($r | Group-Object Tipo | Sort-Object Name)) { [Lineas]::Fila($k.Name, [Collections.Generic.List[Lz]]@($k.Group), $g) }
    foreach ($k in ($r | Group-Object { "$($_.Tipo) en $($_.Linea)" } | Sort-Object Name)) { [Lineas]::Fila($k.Name, [Collections.Generic.List[Lz]]@($k.Group), $g) }
}
}
if ($Salida) { $r | Select-Object @{ n = 'Hora'; e = { [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($_.T).UtcDateTime, [Lineas]::Z).ToString('yyyy-MM-dd HH:mm', $inv) } }, Tipo, Linea, @{ n = 'Lado'; e = { if ($_.Up) { 'Up' } else { 'Down' } } }, P, Agu, F75, M20 | Export-Csv $Salida -NoTypeInformation -Encoding UTF8 }
if ($Bandas) {
    $cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [Lineas]::Z)).ToUnixTimeSeconds()
    $sal = [ordered]@{ 'aguantar' = { param($o) $o.Agu }; 'entrada + 20c' = { param($o) $o.M20 }; 'bid >= justo' = { param($o) $o.D1 }; 'bid >= justo o justo < pagado' = { param($o) $o.D2 } }
    $ban = [ordered]@{ '2-20c' = @(2, 20); '20-60c' = @(20, 60); '60-98c' = @(60, 98.01) }
    $L = { param($z) [Collections.Generic.List[Lz]]@($z) }
    $cands = @()
    foreach ($mes in @('1.er MES (para elegir)', $true), @('2.o MES (juicio)', $false)) {
        ""; "=== $($mes[0]) ==="
        foreach ($bn in $ban.Keys) { $z = @($r | Where-Object { $_.P -ge $ban[$bn][0] -and $_.P -lt $ban[$bn][1] -and (($_.T -lt $cu) -eq $mes[1]) })
            foreach ($sn in $sal.Keys) { $g = [Func[Lz, double]]$sal[$sn]; $lz = & $L $z; [Lineas]::Fila("$bn, $sn", $lz, $g) -replace '^  (.{26})', '  $1' | ForEach-Object { $_ }
                if ($mes[1]) { $nu = [Lineas]::Nums($lz, $g); $cands += [pscustomobject]@{ B = $bn; S = $sn; N = $nu } } } }
    }
    ""; $el = @($cands | Where-Object { $_.N[0] -ge 40 -and $_.N[2] -gt 0 -and $_.N[3] -gt 0 } | Sort-Object { $_.N[1] } -Descending)
    if (-not $el.Count) { "JUICIO: ninguna franja y salida fue positiva en las dos mitades del 1.er mes (n>=40): no hay nada que juzgar." }
    else { $q = $el[0]; $z = @($r | Where-Object { $_.P -ge $ban[$q.B][0] -and $_.P -lt $ban[$q.B][1] -and $_.T -ge $cu }); $nu = [Lineas]::Nums((& $L $z), [Func[Lz, double]]$sal[$q.S])
        "JUICIO de la elegida ($($q.B), $($q.S); 1.er mes {0:+0.0;-0.0}c): 2.o mes n={1} {2:+0.0;-0.0}c, mitades {3:+0.0;-0.0} / {4:+0.0;-0.0}, bootstrap {5:0.00} -> {6}" -f $q.N[1], $nu[0], $nu[1], $nu[2], $nu[3], $nu[4], $(if ($nu[0] -ge 20 -and $nu[2] -gt 0 -and $nu[3] -gt 0 -and $nu[4] -ge 0.95) { 'PASA' } else { 'no pasa' }) }
}
