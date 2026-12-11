# estudio_regimen.ps1 - busca una regla de Zeta que pase el anti-suerte SIN estirar los numeros (11/12, pedido de Zalo via cerebro).
# Plata de MENTIRA, solo lee archivos. Metodo fijado antes de mirar:
#  1) Las reglas se ELIGEN solo con el primer mes (hasta -Corte). 2) Las 3 mejores (n>=40, positivas en las dos mitades de ese mes)
#     se JUZGAN solo con el mes siguiente: pasan si n>=20, ganan con comision en las dos mitades y bootstrap por dia >= 1-0.05/3.
# Entradas: senales de vela de estudio_vivo.ps1 (-Vivo) + regla sola de VALOR JUSTO sobre todas las ventanas.
# Filtros: tendencia 1 h y 15 min (EMA 9/21) a favor/contra, regimen (eficiencia de 60 min: rango < 0.15, tendencia > 0.35),
#  ventaja = valor justo - ask (modelo normal con la volatilidad de 60 min), y lineas de Zalo: lugar del cierre entre el minimo (0) y el
#  maximo (1) de los ultimos 60 min, del lado de la compra (Up cerca del minimo = abajo; Down cerca del maximo = abajo).
param([string]$Kmin, [string]$Velas, [string]$Vivo, [string]$Corte = '2026-11-11')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class E { public long T; public string S; public bool Up; public double P, Net, Edge, Er, Pos; public int T1h, T15; }
public static class Rg {
  static CultureInfo I = CultureInfo.InvariantCulture; static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  public class W { public bool Yes; public double K; public Dictionary<long,double[]> M = new Dictionary<long,double[]>(); }
  public static Dictionary<long,W> Ws = new Dictionary<long,W>(); static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6])};}
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  static double Phi(double z){ double t=1/(1+0.3275911*Math.Abs(z)/Math.Sqrt(2)); double e=1-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-0.284496736)*t+0.254829592)*t*Math.Exp(-z*z/2); return 0.5*(1+(z<0?-e:e)); }
  static int Ema(List<double> c){ if(c.Count<25)return 0; double a=c[0],b=c[0]; foreach(var q in c){a=q*0.2+a*0.8;b=q*(2.0/22)+b*(20.0/22);} double x=c[c.Count-1]; return x>a&&a>b?1:(x<a&&a<b?-1:0); }
  // t = hora de la compra (fin de la vela recien cerrada). Devuelve null si falta algo.
  public static E Hacer(long t,string s,bool up,double askFijo){
    long cie=(t/900+1)*900; W w; int i; double[] m; if(!Ws.TryGetValue(cie,out w)||w.K<=0||!Ix.TryGetValue(t-60,out i)||i<1500)return null;
    if(!w.M.TryGetValue(t+60,out m))return null; double ask=askFijo>0?askFijo:(up?m[0]:100-m[1]); if(ask<=0||ask>=100)return null;
    double c=V[i][4], sum=0, s2=0, hi=double.MinValue, lo=double.MaxValue; for(int j=i-59;j<=i;j++){double d=V[j][4]-V[j-1][4];sum+=Math.Abs(d);s2+=d*d;hi=Math.Max(hi,V[j][2]);lo=Math.Min(lo,V[j][1]);}
    double sd=Math.Sqrt(s2/60); if(sd<=0||hi<=lo)return null; double mins=(cie-t)/60.0; double fu=Phi((c-w.K)/(sd*Math.Sqrt(mins)))*100;
    int sg=up?1:-1; var c15=new List<double>(); var c60=new List<double>(); for(int j=i-1500;j<=i;j++){long te=(long)V[j][0]+60; if(te%900==0)c15.Add(V[j][4]); if(te%3600==0)c60.Add(V[j][4]);}
    double pos=(c-lo)/(hi-lo); var e=new E{T=t,S=s,Up=up,P=ask,Net=(w.Yes==up?100:0)-ask-7*(ask/100)*(1-ask/100),Edge=(up?fu:100-fu)-ask,Er=Math.Abs(c-V[i-60][4])/sum,Pos=up?pos:1-pos,T1h=sg*Ema(c60),T15=sg*Ema(c15)}; return e; }
  // regla sola de valor justo: en cada ventana, el primer minuto con 5-13 min por delante en que un lado tiene ventaja >= x (ask 20-80)
  public static List<E> Justo(double x){ var r=new List<E>(); foreach(var kv in Ws){ for(long t=kv.Key-780;t<=kv.Key-300;t+=60){ E best=null; foreach(bool up in new[]{true,false}){var e=Hacer(t,"VALOR JUSTO",up,0); if(e!=null&&e.P>=20&&e.P<=80&&e.Edge>=x&&(best==null||e.Edge>best.Edge))best=e;} if(best!=null){r.Add(best);break;} } } return r; }
  public static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double Pb(List<E> x){ var g=x.GroupBy(o=>Dia(o.T)).Select(q=>q.Sum(o=>o.Net)).ToArray(); if(g.Length==0)return 0; var r=new Random(7);int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[r.Next(g.Length)]; if(s>0)ok++;} return ok/4000.0; }
  public static double[] Est(List<E> x){ if(x.Count==0)return new double[]{0,0,0,0,0}; long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList(); var b=x.Where(o=>o.T>=mit).ToList(); double m=x.Average(o=>o.Net); double sd=Math.Sqrt(x.Sum(o=>(o.Net-m)*(o.Net-m))/Math.Max(1,x.Count-1)); return new[]{x.Count,m,a.Count>0?a.Average(o=>o.Net):0,b.Count>0?b.Average(o=>o.Net):0,m/(sd/Math.Sqrt(x.Count))}; }
}
'@
[Rg]::Cargar($Kmin, $Velas)
$corteU = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($Corte, 'yyyy-MM-dd', $inv), [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))).ToUnixTimeSeconds()
$sen = New-Object 'System.Collections.Generic.List[E]'; foreach ($r in (Import-Csv $Vivo)) { $e = [Rg]::Hacer([long]$r.U, $r.S, ($r.Lado -eq 'Up'), [double]$r.P); if ($e) { $sen.Add($e) } }
"senales de vela con datos: $($sen.Count)"
# filtros (nombre -> condicion), y pares de la ventaja con los demas
$F = [ordered]@{
    'todas' = { $true }; '1h a favor' = { $global:o.T1h -eq 1 }; '1h en contra' = { $global:o.T1h -eq -1 }; '1h plana' = { $global:o.T1h -eq 0 }
    '15m a favor' = { $global:o.T15 -eq 1 }; '15m en contra' = { $global:o.T15 -eq -1 }; 'rango (ef<0.15)' = { $global:o.Er -lt 0.15 }; 'tendencia (ef>0.35)' = { $global:o.Er -gt 0.35 }
    'ventaja>=5' = { $global:o.Edge -ge 5 }; 'ventaja>=10' = { $global:o.Edge -ge 10 }; 'ventaja<=-5' = { $global:o.Edge -le -5 }
    'cerca de su linea (<0.33)' = { $global:o.Pos -lt 0.33 }; 'lejos de su linea (>0.67)' = { $global:o.Pos -gt 0.67 }; 'en la linea del medio' = { $global:o.Pos -ge 0.33 -and $global:o.Pos -le 0.67 }
}
$G = [ordered]@{}; foreach ($k in $F.Keys) { $G[$k] = $F[$k] }
foreach ($a in 'ventaja>=5', 'cerca de su linea (<0.33)', 'rango (ef<0.15)', 'tendencia (ef>0.35)') { foreach ($b in $F.Keys) { if ($b -ne $a -and $b -ne 'todas' -and -not $G.Contains("$b + $a")) { $fa = $F[$a]; $fb = $F[$b]; $G["$a + $b"] = { (& $fa) -and (& $fb) }.GetNewClosure() } } }
function Filtrar($lista, $f) { $o = New-Object 'System.Collections.Generic.List[E]'; foreach ($e in $lista) { $global:o = $e; if (& $f) { $o.Add($e) } }; , $o }
$cands = New-Object System.Collections.Generic.List[object]
$grupos = [ordered]@{ 'velas (todas)' = $sen; 'RECHAZO MECHA' = (Filtrar $sen { $global:o.S -eq 'RECHAZO MECHA' }); 'INDECISION' = (Filtrar $sen { $global:o.S -eq 'INDECISION' }) }
foreach ($x in 0, 5, 10, 15, 20) { $grupos["VALOR JUSTO sola, ventaja>=$x"] = [Rg]::Justo($x) }
foreach ($gn in $grupos.Keys) {
    $todo = $grupos[$gn]; $des = Filtrar $todo { $global:o.T -lt $corteU }; $hol = Filtrar $todo { $global:o.T -ge $corteU }
    $filtros = if ($gn -like 'VALOR JUSTO*') { [ordered]@{ 'todas' = { $true }; '1h a favor' = $F['1h a favor']; '1h en contra' = $F['1h en contra']; 'rango (ef<0.15)' = $F['rango (ef<0.15)']; 'tendencia (ef>0.35)' = $F['tendencia (ef>0.35)']; 'cerca de su linea (<0.33)' = $F['cerca de su linea (<0.33)']; 'lejos de su linea (>0.67)' = $F['lejos de su linea (>0.67)'] } } else { $G }
    foreach ($fn in $filtros.Keys) {
        $fb = $filtros[$fn]; $d = Filtrar $des $fb; $s = [Rg]::Est($d)
        $cands.Add([pscustomobject]@{ Regla = "$gn | $fn"; N = $s[0]; M = $s[1]; M1 = $s[2]; M2 = $s[3]; Tt = $s[4]; Hol = (Filtrar $hol $fb) })
    }
}
"reglas probadas en el mes de eleccion: $($cands.Count)"
$ok = @($cands | Where-Object { $_.N -ge 40 -and $_.M1 -gt 0 -and $_.M2 -gt 0 } | Sort-Object Tt -Descending)
"pasan la eleccion (n>=40, positivas en las dos mitades): $($ok.Count). Las 10 mejores:"
foreach ($c in ($ok | Select-Object -First 10)) { "  {0,-66} n={1,4} {2,6:+0.0;-0.0}c (mitades {3:+0.0;-0.0} / {4:+0.0;-0.0}) t={5:0.0}" -f $c.Regla, $c.N, $c.M, $c.M1, $c.M2, $c.Tt }
""; "JUICIO con el mes siguiente (desde $Corte), solo las 3 elegidas; pasa con n>=20, dos mitades positivas y bootstrap >= 0.983:"
foreach ($c in ($ok | Select-Object -First 3)) {
    $s = [Rg]::Est($c.Hol); $p = [Rg]::Pb($c.Hol); $pasa = $s[0] -ge 20 -and $s[2] -gt 0 -and $s[3] -gt 0 -and $p -ge 0.983
    "  {0,-66} n={1,4} {2,6:+0.0;-0.0}c (mitades {3:+0.0;-0.0} / {4:+0.0;-0.0}) bootstrap {5:0.000} -> {6}" -f $c.Regla, $s[0], $s[1], $s[2], $s[3], $p, $(if ($pasa) { 'PASA' } else { 'no pasa' })
}
""; "Referencia (sin elegir): el mismo juicio para todas las senales de vela y para la regla sola de valor justo:"
foreach ($c in @($cands | Where-Object { $_.Regla -like '*| todas' })) { $s = [Rg]::Est($c.Hol); "  {0,-66} n={1,4} {2,6:+0.0;-0.0}c" -f $c.Regla, $s[0], $s[1] }
