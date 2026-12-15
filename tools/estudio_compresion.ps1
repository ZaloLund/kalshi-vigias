# estudio_compresion.ps1 - COMPRESION + RUPTURA, COMPRESION y APERTURA: rompe en 60 dias con precios reales de Kalshi (14/12). Plata de MENTIRA.
# Senales: las MISMAS reglas de zeta.ps1 (Compresion-Revisar y Apertura-Revisar; si cambian alla, cambiar aca), con velas de 1 min.
# Entrada: ask de Kalshi en la apertura del minuto siguiente al cierre de la vela, 20-85c, mas de 3 min por delante, una por ventana.
# Salidas: aguantar al cierre, o +20c (llena si la compra de ese lado pasa 1c arriba en algun minuto; si no llega, aguanta).
# Comision 7*p*(1-p) en cada punta (al cierre no hay venta).
# Metodo fijado antes de mirar: el 1.er mes elige la salida de cada senal y exige n>=40 y las dos mitades positivas. El 2.o juzga:
#   pasa con n>=20, las dos mitades positivas y bootstrap por dia >= 1 - 0.05/3 = 0.983 (3 senales).
#   Como las senales se eligieron mirando la sombra del 8 al 14/12, el JUICIO es con el 2.o mes ANTES de -Visto (esa semana no puede
#   juzgarse a si misma); el 2.o mes entero se muestra al lado.
# -Sombra: compara con registros/sombra_velas.csv (¿mismas senales?, ¿mismo precio?). -Libros: compara ask_c con el libro por segundo.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-14', [string]$Visto = '2026-12-08', [string]$Sombra = '', [string]$Libros = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Cp { public int S; public long T, Cie; public string Tk; public bool Up, Gana, En; public double P; public double[] Net = new double[2]; }
public static class Comp {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public string Tk; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static SortedDictionary<long,W> Ws = new SortedDictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  static double D(string s){return double.Parse(s,I);} public static double Com(double p){return 7*(p/100)*(1-p/100);}
  public static int Ventanas(){return Ws.Count;}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9||x[3]=="")continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",Tk=x[1],K=D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static void Poner(List<Cp> o,HashSet<int> ya,int s,bool up,long t,long cie,W w){ if(cie-t<=180)return; double[] m; if(!w.M.TryGetValue(t+60,out m))return; double a=up?m[0]:100-m[1];
    var e=new Cp{S=s,T=t,Cie=cie,Tk=w.Tk,Up=up,P=a,Gana=w.Yes==up}; e.En=a>=20&&a<=85&&!ya.Contains(s); if(e.En)ya.Add(s);
    double agu=(e.Gana?100:0)-a-Com(a); e.Net[0]=agu; e.Net[1]=agu; if(a+20<=99) foreach(var kv in w.M){ if(kv.Key<t+60)continue; double b=up?kv.Value[2]:100-kv.Value[3]; if(b>=a+21){e.Net[1]=20-Com(a)-Com(a+20);break;} }
    o.Add(e); }
  public static List<Cp> Correr(){ var o=new List<Cp>();
    foreach(var par in Ws){ long cie=par.Key, ini=cie-900; W w=par.Value; double K=w.K; if(K<=0)continue; var ya=new HashSet<int>(); bool hD=false,hU=false,hR=false,hA=false; bool hay=false,cUp=false; double niv=0;
      for(long tv=ini+180;tv<cie-120;tv+=60){ int i; if(!Ix.TryGetValue(tv,out i)||i<66||V[i][0]-V[i-65][0]!=3900)continue; long t=tv+60; double C=V[i][4];
        if(hay&&!hR&&(cUp?C>niv:C<niv)){ hR=true; Poner(o,ya,0,cUp,t,cie,w); }
        { var rr=new double[60]; for(int j=0;j<60;j++)rr[j]=V[i-64+j][2]-V[i-64+j][1]; Array.Sort(rr); double md=rr[30];
          double mx=double.MinValue,mn=double.MaxValue; for(int j=i-3;j<=i;j++){mx=Math.Max(mx,V[j][2]);mn=Math.Min(mn,V[j][1]);}
          if(md>0&&mx-mn<=3*md){ double tol=Math.Max(K*0.0002,0.15*md); Func<int,double> H=q=>V[i-3+q][2], L=q=>V[i-3+q][1], X=q=>V[i-3+q][4];
            if(!hD&&X(1)<K&&X(2)<K&&X(3)<K&&Math.Max(H(2),H(3))<=Math.Max(H(0),H(1))&&Math.Max(Math.Max(H(1),H(2)),H(3))<=K*1.0003){ int n=0; for(int q=0;q<4;q++)if(L(q)<=mn+tol)n++; if(n>=2){hD=true;hay=true;cUp=false;niv=mn;Poner(o,ya,1,false,t,cie,w);} }
            if(!hU&&X(1)>K&&X(2)>K&&X(3)>K&&Math.Min(L(2),L(3))>=Math.Min(L(0),L(1))&&Math.Min(Math.Min(L(1),L(2)),L(3))>=K*0.9997){ int n=0; for(int q=0;q<4;q++)if(H(q)>=mx-tol)n++; if(n>=2){hU=true;hay=true;cUp=true;niv=mx;Poner(o,ya,1,true,t,cie,w);} } } }
        if(!hA){ int a; if(Ix.TryGetValue(ini,out a)&&a+2<V.Length&&V[a+2][0]==ini+120){ double hi=Math.Max(V[a][2],Math.Max(V[a+1][2],V[a+2][2])),lo=Math.Min(V[a][1],Math.Min(V[a+1][1],V[a+2][1])); if(C>hi||C<lo){ hA=true; double vm=0; for(int j=i-20;j<i;j++)vm+=V[j][5]; vm/=20; double r=vm>0?V[i][5]/vm:1; if(r>=0.5&&r<0.8)Poner(o,ya,2,C>hi,t,cie,w); } } }
      } }
    return o; }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  // n, paga, acierta %, hace falta %, c por contrato, +-error (por dia), peor racha, mitad1, mitad2, bootstrap
  public static double[] Est(List<Cp> x,int k){ if(x.Count<2)return new double[10]; long mit=(x[0].T+x[x.Count-1].T)/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList();
    int rc=0,pe=0; foreach(var o in x){ if(o.Net[k]>0)rc=0; else {rc++;pe=Math.Max(pe,rc);} }
    var gw=x.Where(o=>o.Net[k]>0).ToList(); var gl=x.Where(o=>o.Net[k]<=0).ToList(); double aw=gw.Count>0?gw.Average(o=>o.Net[k]):0, al=gl.Count>0?-gl.Average(o=>o.Net[k]):0;
    var g=x.GroupBy(o=>Dia(o.T)).Select(q=>new[]{q.Sum(o=>o.Net[k]),q.Count()}).ToArray(); var rnd=new Random(7); int ok=0; var ms=new List<double>(); for(int i=0;i<10000;i++){double s=0,n=0;for(int j=0;j<g.Length;j++){var q=g[rnd.Next(g.Length)];s+=q[0];n+=q[1];} ms.Add(s/n); if(s>0)ok++;} double mm=ms.Average();
    return new[]{x.Count,x.Average(o=>o.P),gw.Count*100.0/x.Count,aw+al>0?al/(aw+al)*100:0,x.Average(o=>o.Net[k]),Math.Sqrt(ms.Average(q=>(q-mm)*(q-mm))),pe,a.Count>0?a.Average(o=>o.Net[k]):0,b.Count>0?b.Average(o=>o.Net[k]):0,ok/10000.0}; }
}
'@
[Comp]::Cargar($Kmin, $Velas); $todo = [Comp]::Correr(); $r = @($todo | Where-Object En)
$aU = { param($d) ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($d, 'yyyy-MM-dd', $inv), [Comp]::Z)).ToUnixTimeSeconds() }
$aLA = { param($t) [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($t).UtcDateTime, [Comp]::Z).ToString('yyyy-MM-dd HH:mm:ss', $inv) }
$cu = & $aU $Corte; $vi = & $aU $Visto; $nom = 'COMPRESION + RUPTURA', 'COMPRESION', 'APERTURA: rompe'; $sal = 'aguantar', '+20c'
"ventanas: $([Comp]::Ventanas()) | de $(& $aLA ($r | Measure-Object T -Minimum).Minimum) a $(& $aLA ($r | Measure-Object T -Maximum).Maximum) (hora de LA)"
$fila = { param($n, $s) "  {0,-34} n={1,4} | paga {2,3:0}c | acierta {3,3:0}% | hace falta {4,3:0}% | {5,5:+0.0;-0.0}c +-{6:0.0} | peor racha {7,2} | mitades {8:+0.0;-0.0} / {9:+0.0;-0.0} | bootstrap {10:0.000}" -f $n, $s[0], $s[1], $s[2], $s[3], $s[4], $s[5], $s[6], $s[7], $s[8], $s[9] }
$li = { param($q) $z = New-Object "System.Collections.Generic.List[Cp]"; foreach ($y in $q) { if ($y) { $z.Add($y) } }; , $z }
foreach ($k in 0..2) { $x = @($r | Where-Object S -eq $k); ""; "$($nom[$k]): $($x.Count) entradas"
    $pp = @('1.er mes', (& $li ($x | Where-Object { $_.T -lt $cu }))), @("2.o mes antes del $Visto", (& $li ($x | Where-Object { $_.T -ge $cu -and $_.T -lt $vi }))), @('2.o mes entero', (& $li ($x | Where-Object { $_.T -ge $cu }))), @("del $Visto en adelante (vista)", (& $li ($x | Where-Object { $_.T -ge $vi }))), @('60 dias menos la semana vista', (& $li ($x | Where-Object { $_.T -lt $vi })))
    foreach ($s in 0, 1) { " $($sal[$s]):"; foreach ($q in $pp) { & $fila $q[0] ([Comp]::Est($q[1], $s)) } }
    $e = 0, 1 | Sort-Object { - ([Comp]::Est($pp[0][1], $_))[4] } | Select-Object -First 1; $a = [Comp]::Est($pp[0][1], $e); $j = [Comp]::Est($pp[1][1], $e)
    $elige = $a[0] -ge 40 -and $a[7] -gt 0 -and $a[8] -gt 0; $pasa = $elige -and $j[0] -ge 20 -and $j[7] -gt 0 -and $j[8] -gt 0 -and $j[9] -ge (1 - 0.05 / 3)
    " -> 1.er mes elige '$($sal[$e])' ($(if ($elige) { 'cumple n>=40 y dos mitades positivas' } else { 'NO cumple n>=40 y dos mitades positivas' })); juicio: $(if ($pasa) { 'PASA' } else { 'no pasa' })" }
if ($Sombra) {
    ""; "CONTRA LA SOMBRA (ventanas bajadas; misma ventana, senal y lado):"; $ix = @{}; foreach ($e in $todo) { $ix["$($e.Tk)|$($nom[$e.S])|$(if ($e.Up) { 'Up' } else { 'Down' })"] = $e }
    $tks = @{}; foreach ($l in [IO.File]::ReadLines($Kmin)) { $tks[$l.Split(',')[1]] = 1 }
    $so = @(Get-Content $Sombra -Encoding UTF8 | Select-Object -Skip 1 | ConvertFrom-Csv -Header clave, ticker, senal, lado, detalle, ask_c, min_rest | Where-Object { $_.senal -in $nom -and $tks.ContainsKey($_.ticker) })
    foreach ($k in 0..2) { $q = @($so | Where-Object { $_.senal -eq $nom[$k] }); $d = @(); $si = 0; foreach ($f in $q) { $e = $ix["$($f.ticker)|$($f.senal)|$($f.lado)"]; if ($e) { $si++; $d += [double]::Parse($f.ask_c, $inv) - $e.P } }
        $ds = @($d | Sort-Object); "  {0,-22} en la sombra {1,3} | la repeticion encuentra {2,3} | ask de la sombra menos el de la repeticion: media {3:+0.0;-0.0}c, mediana {4:+0.0;-0.0}c, |dif| media {5:0.0}c" -f $nom[$k], $q.Count, $si, ($d | Measure-Object -Average).Average, $(if ($ds.Count) { $ds[[int][Math]::Floor($ds.Count / 2)] }), ($d | ForEach-Object { [Math]::Abs($_) } | Measure-Object -Average).Average }
    if ($Libros) {
        $qt = @{}; foreach ($f in $so) { $qt[$f.ticker] = 1 }
        $lib = @{}; foreach ($f in Get-ChildItem $Libros -Filter '*_zeta.csv') { foreach ($ln in [IO.File]::ReadLines($f.FullName)) { if ($ln.Length -lt 20 -or $ln[0] -ne '2') { continue }; $x = $ln.Split(','); if ($qt.ContainsKey($x[1])) { $ll = "$($x[1])|$($x[0].Substring(0, 19))"; if (-not $lib.ContainsKey($ll)) { $lib[$ll] = New-Object System.Collections.Generic.List[object] }; $lib[$ll].Add($x) } } }
        $ok = 0; $mal = 0; $sin = 0; $peor = 0.0
        foreach ($f in $so) { $h0 = [datetime]::ParseExact($f.clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv); $mejor = $null
            foreach ($s in -2..2) { foreach ($x in $lib["$($f.ticker)|$($h0.AddSeconds($s).ToString('yyyy-MM-dd HH:mm:ss', $inv))"]) { if (-not $x) { continue }; $a = if ($f.lado -eq 'Up') { [double]::Parse($x[3], $inv) } else { [double]::Parse($x[5], $inv) }; $z = [Math]::Abs($a - [double]::Parse($f.ask_c, $inv)); if ($null -eq $mejor -or $z -lt $mejor) { $mejor = $z } } }
            if ($null -eq $mejor) { $sin++ } elseif ($mejor -le 0.5) { $ok++ } else { $mal++; $peor = [Math]::Max($peor, $mejor) } }
        "  ask_c contra el libro por segundo (+-2 s): igual $ok, distinto $mal (peor $($peor.ToString('0.0', $inv))c), sin registro de ese segundo $sin" }
}
