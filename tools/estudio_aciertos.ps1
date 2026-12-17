# estudio_aciertos.ps1 - las 2 ideas que salieron de mirar los ACIERTOS de la sombra (zeta_aciertos.ps1 -Comparar, 9 al 16/12). Plata de MENTIRA.
#   A) pagar 60-85c   B) entrar con la tendencia de 1 h de BTC a favor (> 0.15%)   A+B) las dos juntas
# Se prueban en las semanas ANTERIORES (15/10 al 8/12), que no se usaron para encontrarlas. Fijado antes de mirar:
#   una entrada por ventana, el primer minuto (con 3 a 13 min por delante) en que un lado cumple; ask de Kalshi en la apertura del
#   minuto; aguantar al cierre; comision 7*p*(1-p). B sola compra a 20-85c. Pasa si el 1.er mes (antes de -Corte) y el 2.o son positivos
#   y el bootstrap por dia del 2.o es >= 1 - 0.05/3 = 0.983.
# Ademas, las senales COMPRESION / APERTURA no hacen falta aca: se mide la idea sola, en todas las ventanas.
param([string]$Kmin, [string]$Velas, [string]$Corte = '2026-11-14', [string]$Hasta = '2026-12-09')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public static class AcE {
  static CultureInfo I = CultureInfo.InvariantCulture; public static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  class W { public bool Yes; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  static SortedDictionary<long,W> Ws = new SortedDictionary<long,W>(); static Dictionary<long,double> C = new Dictionary<long,double>();
  static double D(string s){return double.Parse(s,I);}
  public static void Cargar(string k,string v){ foreach(var l in File.ReadLines(k).Skip(1)){var x=l.Split(',');if(x.Length<9)continue;long c=long.Parse(x[0]);W w;if(!Ws.TryGetValue(c,out w)){w=new W{Yes=x[2]=="yes"};Ws[c]=w;}w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6])};}
    foreach(var l in File.ReadLines(v).Skip(1)){var x=l.Split(',');C[long.Parse(x[0])]=D(x[4]);} }
  // devuelve {t, neto, paga, gana}
  public static List<double[]> Correr(double pmin,double pmax,bool tend){ var o=new List<double[]>();
    foreach(var p in Ws){ long cie=p.Key; foreach(var kv in p.Value.M){ long t=kv.Key-60; long f=cie-t; if(f>780||f<180)continue; double a,b; if(!C.TryGetValue(t-60,out a)||!C.TryGetValue(t-3660,out b))continue; double td=(a/b-1)*100; bool hecho=false;
        foreach(bool up in new[]{true,false}){ double ask=up?kv.Value[0]:100-kv.Value[1]; if(ask<pmin||ask>pmax)continue; if(tend&&(up?td:-td)<=0.15)continue;
          bool g=p.Value.Yes==up; o.Add(new[]{t,(g?100:0)-ask-7*(ask/100)*(1-ask/100),ask,g?1:0}); hecho=true; break; }
        if(hecho)break; } }
    return o; }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  public static double[] Est(List<double[]> x,double a,double b){ x=x.Where(o=>o[0]>=a&&o[0]<b).ToList(); if(x.Count==0)return new double[5]; var g=x.GroupBy(o=>Dia((long)o[0])).Select(q=>q.Sum(o=>o[1])).ToArray(); var r=new Random(7); int ok=0; for(int i=0;i<10000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[r.Next(g.Length)];if(s>0)ok++;}
    return new[]{x.Count,x.Average(o=>o[3])*100,x.Average(o=>o[2]+7*(o[2]/100)*(1-o[2]/100)),x.Average(o=>o[1]),ok/10000.0}; }
}
'@
[AcE]::Cargar($Kmin, $Velas); $aU = { param($d) ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc([datetime]::ParseExact($d, 'yyyy-MM-dd', $inv), [AcE]::Z)).ToUnixTimeSeconds() }; $cu = & $aU $Corte; $ha = & $aU $Hasta
foreach ($q in @('A) pagar 60-85c', 60, 85, $false), @('B) tendencia de 1 h a favor', 20, 85, $true), @('A+B) 60-85c con tendencia', 60, 85, $true)) {
    $r = [AcE]::Correr($q[1], $q[2], $q[3]); $e1 = [AcE]::Est($r, 0, $cu); $e2 = [AcE]::Est($r, $cu, $ha); $e3 = [AcE]::Est($r, $ha, 1e12)
    "$($q[0]): $(if ($e1[3] -gt 0 -and $e2[3] -gt 0 -and $e2[4] -ge (1 - 0.05 / 3)) { 'PASA' } else { 'no pasa' })"
    foreach ($z in @("1.er mes", $e1), @("2.o, hasta el $Hasta", $e2), @('despues (donde se vio)', $e3)) { "  {0,-24} n={1,4} | acierta {2,3:0}% (hace falta {3,3:0}%) | {4,5:+0.0;-0.0}c | bootstrap {5:0.000}" -f $z[0], $z[1][0], $z[1][1], $z[1][2], $z[1][3], $z[1][4] } }
