# estudio_rechazo.ps1 - setup de Zalo (11/12): REChAZO BARATO en el maximo/minimo de LINEAS ZALO con venta limite. Plata de MENTIRA.
# Reglas fijadas antes de mirar (velas de 1 min de Coinbase + precio de Kalshi por minuto, bajar_kalshi_min.ps1):
#  - Lineas = maximo y minimo de los 60 min ANTES de la vela c (rango de 4+ velas normales; vela normal = mediana de esos 60).
#  - Vela c (recien cerrada) llega al MAXIMO (su alto >= maximo - 0.25 velas normales), es grande (rango >= 1.5 velas normales),
#    tiene mecha de arriba >= 50% de su rango y cierra debajo del maximo -> compra DOWN. Al reves en el MINIMO -> compra UP.
#  - Ese lado tiene que costar 5-15c (ask en la apertura del minuto siguiente) y quedar 2 a 13 min. Una por ventana.
#  - Venta limite puesta al entrar en 30, 35 o 45c: se llena si la compra de ese lado pasa 1c arriba en algun minuto (desde el de la
#    entrada). Si no llega, aguanta al cierre. Comision 7*p*(1-p) en cada punta.
#  - «Hace falta» = (entrada + comision) / (limite - comision): el % que tiene que llegar a la limite, contando que las que no llegan
#    terminan casi siempre en 0.
#  - Se ELIGE la limite con el 1.er mes y se JUZGA con el 2.o: pasa con n>=20, las dos mitades positivas y bootstrap por dia >= 0.95.
#  - -Libros: compara el «llega» por minuto con el libro por segundo de Zeta (registros/logs/*_zeta.csv) donde hay los dos.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-11', [string]$Libros = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Rc { public long T, Cie; public string Tk; public bool Up; public double P; public bool[] Llega = new bool[3]; public double[] Net = new double[3]; }
public static class Rech {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public string Tk; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; public static double[] LIM = {30,35,45};
  static double D(string s){return double.Parse(s,I);} static double Com(double p){return 7*(p/100)*(1-p/100);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",Tk=x[1]};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); }
  public static List<Rc> Correr(){ var r=new List<Rc>(); var hecho=new HashSet<long>();
    for(int c=62;c<V.Length;c++){ if(V[c][0]-V[c-61][0]!=3660)continue; long t=(long)V[c][0]+60; long cie=(t/900+1)*900; long f=cie-t; if(f<120||f>780||hecho.Contains(cie))continue;
      double hi=double.MinValue,lo=double.MaxValue; var rg=new List<double>(); for(int j=c-60;j<c;j++){hi=Math.Max(hi,V[j][2]);lo=Math.Min(lo,V[j][1]);rg.Add(V[j][2]-V[j][1]);} rg.Sort(); double med=rg[30]; if(med<=0||hi-lo<4*med)continue;
      double L=V[c][1],H=V[c][2],O=V[c][3],C=V[c][4],R=H-L; if(R<1.5*med)continue; bool up;
      if(H>=hi-0.25*med&&(H-Math.Max(O,C))>=0.5*R&&C<hi)up=false; else if(L<=lo+0.25*med&&(Math.Min(O,C)-L)>=0.5*R&&C>lo)up=true; else continue;
      W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))continue; double a=up?m[0]:100-m[1]; if(a<5||a>15)continue; hecho.Add(cie);
      var e=new Rc{T=t,Cie=cie,Tk=w.Tk,Up=up,P=a}; double agu=(w.Yes==up?100:0)-a-Com(a);
      for(int k=0;k<3;k++){ e.Net[k]=agu; foreach(var kv in w.M){ if(kv.Key<t+60)continue; double bmx=up?kv.Value[2]:100-kv.Value[3]; if(bmx>=LIM[k]+1){e.Llega[k]=true;e.Net[k]=LIM[k]-a-Com(a)-Com(LIM[k]);break;} } }
      r.Add(e); }
    return r; }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double[] Est(List<Rc> x,int k){ if(x.Count==0)return new double[8]; long mit=(x[0].T+x[x.Count-1].T)/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    int rc=0,pe=0; foreach(var o in x){ if(o.Net[k]>0)rc=0; else {rc++;pe=Math.Max(pe,rc);} }
    var g=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net[k])).ToArray(); var rnd=new Random(7); int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[rnd.Next(g.Length)]; if(s>0)ok++;}
    double p=x.Average(o=>o.P); double hace=(p+x.Average(o=>Com(o.P)))/(LIM[k]-Com(LIM[k]))*100;
    return new[]{x.Count, x.Count(o=>o.Llega[k])*100.0/x.Count, hace, x.Average(o=>o.Net[k]), pe, a.Count>0?a.Average(o=>o.Net[k]):0, b.Count>0?b.Average(o=>o.Net[k]):0, ok/4000.0, p}; }
}
'@
[Rech]::Cargar($Kmin, $Velas); $r = [Rech]::Correr()
$cu = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [Rech]::Z)).ToUnixTimeSeconds()
$m1 = [Collections.Generic.List[Rc]]@($r | Where-Object { $_.T -lt $cu }); $m2 = [Collections.Generic.List[Rc]]@($r | Where-Object { $_.T -ge $cu })
"RECHAZO BARATO en el maximo/minimo: $($r.Count) entradas en 61 dias (Up $(@($r | Where-Object Up).Count), Down $(@($r | Where-Object { -not $_.Up }).Count))"
$fila = { param($n, $s) "  {0,-24} n={1,3} | paga {2,4:0.0}c | llega a la limite {3,3:0}% | hace falta {4,3:0}% | {5,6:+0.0;-0.0}c por contrato | peor racha {6,2} | mitades {7:+0.0;-0.0} / {8:+0.0;-0.0} | bootstrap {9:0.00}" -f $n, $s[0], $s[8], $s[1], $s[2], $s[3], $s[4], $s[5], $s[6], $s[7] }
foreach ($par in @('1.er MES (para elegir)', $m1), @('2.o MES (juicio)', $m2)) { ""; $par[0]; foreach ($k in 0..2) { & $fila "limite $([Rech]::LIM[$k])c" ([Rech]::Est($par[1], $k)) } }
$el = @(0..2 | Where-Object { $s = [Rech]::Est($m1, $_); $s[0] -ge 40 -and $s[5] -gt 0 -and $s[6] -gt 0 } | Sort-Object { - ([Rech]::Est($m1, $_))[3] })
""; if (-not $el.Count) { "JUICIO: ninguna limite fue positiva en las dos mitades del 1.er mes con n>=40; no hay nada que juzgar." } else { $k = $el[0]; $s = [Rech]::Est($m2, $k); "JUICIO (limite $([Rech]::LIM[$k])c, elegida en el 1.er mes): " + $(if ($s[0] -ge 20 -and $s[5] -gt 0 -and $s[6] -gt 0 -and $s[7] -ge 0.95) { 'PASA' } else { 'no pasa' }) }
if ($Libros) {
    # el libro por segundo de Zeta: para las ventanas que coinciden, ¿la limite se habria llenado de verdad?
    $lib = @{}; foreach ($f in Get-ChildItem $Libros -Filter '*_zeta.csv') { foreach ($ln in [IO.File]::ReadLines($f.FullName)) { if ($ln.Length -lt 20 -or $ln[0] -ne '2') { continue }; $x = $ln.Split(','); if (-not $lib.ContainsKey($x[1])) { $lib[$x[1]] = New-Object System.Collections.Generic.List[object] }; $lib[$x[1]].Add(@($x[0], [double]::Parse($x[2], $inv), [double]::Parse($x[4], $inv))) } }
    $ig = 0; $di = 0; $nn = 0
    foreach ($e in $r) { if (-not $lib.ContainsKey($e.Tk)) { continue }; $h0 = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($e.T).UtcDateTime, [Rech]::Z).ToString('yyyy-MM-dd HH:mm:ss', $inv)
        foreach ($k in 0..2) { $mx = 0.0; foreach ($q in $lib[$e.Tk]) { if ([string]::CompareOrdinal($q[0], $h0) -lt 0) { continue }; $b = if ($e.Up) { $q[1] } else { $q[2] }; if ($b -gt $mx) { $mx = $b } }
            $nn++; if (($mx -ge [Rech]::LIM[$k] + 1) -eq $e.Llega[$k]) { $ig++ } else { $di++ } } }
    ""; "LIBRO POR SEGUNDO: $nn comparaciones (entrada x limite) en ventanas guardadas: coinciden $ig, distinto $di"
}
