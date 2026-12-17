# estudio_salidas.ps1 - 60 dias de TODAS las senales de Zeta con las salidas de zeta_salidas.ps1 (16/12). Plata de MENTIRA, solo mide.
# Entradas: estudio_historico.ps1 (el codigo real de las senales). Precios: bajar_kalshi_min.ps1. La 1.a de cada senal por ventana.
# Se vendio de verdad = el bid del minuto paso la meta por 1c o mas (+20c), o el bid con el que abre el minuto (las otras).
# 1) COMPRESION con +20c, los dos meses por separado. 2) las 3 salidas: se eligen en el 1.er mes y se juzgan en el 2.o.
# 3) -Historia f.csv: deja la suma por senal y dia HASTA ANTES de la sombra (9/12), que es lo que usa el interruptor (zeta_interruptor.ps1).
param([string]$Entradas, [string]$Kmin, [string]$Velas, [string]$Historia = '', [string]$Corte = '2026-11-15', [string]$Visto = '2026-12-08')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
. (Join-Path $PSScriptRoot 'zeta_salidas.ps1')
Add-Type -ReferencedAssemblies 'System.Core' -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class EntS { public long T, Cie; public string S, Tk, Dia; public bool Up, Gana; public double P; public int N; public double[] Ab, Mx, Falta; public bool[] Contra; }
public static class EstS { static CultureInfo I=CultureInfo.InvariantCulture; static double D(string s){return double.Parse(s,NumberStyles.Float,I);}
  public static List<EntS> Leer(string fe,string fk,string fv){ var tz=TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
    var K=new Dictionary<long,double[]>(); foreach(var l in File.ReadLines(fk)){ if(l.Length<9||l[0]!='1')continue; var x=l.Split(','); K[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])}; }
    var v=File.ReadLines(fv).Where(l=>l.Length>0&&l[0]=='1').Select(l=>l.Split(',').Select(D).ToArray()).OrderBy(x=>x[0]).ToArray(); var ix=new Dictionary<long,int>(); for(int i=0;i<v.Length;i++)ix[(long)v[i][0]]=i;
    var ya=new HashSet<string>(); var o=new List<EntS>();
    foreach(var l in File.ReadLines(fe).Skip(1)){ var x=l.Split(','); if(!ya.Add(x[2]+"|"+x[3]))continue; var e=new EntS{T=long.Parse(x[0]),Cie=long.Parse(x[1]),Tk=x[2],S=x[3],Up=x[4]=="Up",P=D(x[5]),Gana=x[7]=="1"};
      e.Dia=TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(e.T).UtcDateTime,tz).ToString("yyyy-MM-dd"); int n=(int)((e.Cie-e.T)/60); e.N=n; e.Ab=new double[n];e.Mx=new double[n];e.Falta=new double[n];e.Contra=new bool[n]; double ult=0;
      for(int i=0;i<n;i++){ double[] k; e.Falta[i]=n-i; if(K.TryGetValue(e.T+60*(i+1),out k)){ e.Ab[i]=e.Up?k[1]:100-k[0]; e.Mx[i]=Math.Max(e.Ab[i],e.Up?k[2]:100-k[3]); ult=e.Mx[i]; } else { e.Ab[i]=ult; e.Mx[i]=ult; }
        int j; if(i>0&&ix.TryGetValue(e.T+60*(i-1),out j)&&j>=60){ var w=new double[60]; for(int q=0;q<60;q++)w[q]=v[j-60+q][2]-v[j-60+q][1]; Array.Sort(w); double cu=(v[j][4]-v[j][3])*(e.Up?1:-1); e.Contra[i]=cu<0&&-cu>=0.5*w[30]; } }
      o.Add(e); } return o; } }
'@
$en = [EstS]::Leer($Entradas, $Kmin, $Velas); $net = @{}; foreach ($e in $en) { $net["$($e.Tk)|$($e.S)"] = [SalZ]::Netos($e.P, $e.Gana, $e.Ab, $e.Mx, $e.Contra, $e.Falta, 1) }
$fin = ($en | ForEach-Object Dia | Measure-Object -Maximum).Maximum; $ini = ($en | ForEach-Object Dia | Measure-Object -Minimum).Minimum
"entradas (1.a por ventana y senal): $($en.Count), del $ini al $fin | 1.er mes: antes del $Corte | 2.o: desde ahi | «sin la semana vista»: el 2.o hasta antes del $Visto"
$med = { param($q, $k) $q = @($q | Where-Object { $_ }); if (-not $q.Count) { return $null }
    $x = [double[]]@($q | ForEach-Object { $net["$($_.Tk)|$($_.S)"][$k] }); $h = [int]($x.Count / 2); $d = [ordered]@{}; for ($i = 0; $i -lt $x.Count; $i++) { $z = $q[$i].Dia; if (-not $d.Contains($z)) { $d[$z] = @(0, 0.0) }; $d[$z][0]++; $d[$z][1] += $x[$i] }
    [pscustomobject]@{ N = $x.Count; M = ($x | Measure-Object -Average).Average; A = $(if ($h) { ($x[0..($h - 1)] | Measure-Object -Average).Average } else { 0 }); B = ($x[$h..($x.Count - 1)] | Measure-Object -Average).Average; P = [SalZ]::Suerte([int[]]@($d.Values | ForEach-Object { $_[0] }), [double[]]@($d.Values | ForEach-Object { $_[1] }), 20000); Pos = @($x | Where-Object { $_ -gt 0 }).Count * 100 / $x.Count } }
$ver = { param($r) if (-not $r) { '-'.PadLeft(38) } else { '{0,6:+0.0;-0.0}c n={1,-4} ({2:+0.0;-0.0} / {3:+0.0;-0.0}) P={4:0.000}' -f $r.M, $r.N, $r.A, $r.B, $r.P } }
$m1 = { param($q) @($q | Where-Object { $_.Dia -lt $Corte }) }; $m2 = { param($q) @($q | Where-Object { $_.Dia -ge $Corte }) }; $m2s = { param($q) @($q | Where-Object { $_.Dia -ge $Corte -and $_.Dia -lt $Visto }) }
$gr = @($en | Sort-Object T | Group-Object S | Sort-Object Count -Descending)
""; "=== COMPRESION vendiendo a +20c (fijada por Z cerebro antes de mirar) ==="
$c = @(($gr | Where-Object { $_.Name -eq 'COMPRESION' }).Group); foreach ($k in 1, 0) { "{0,-9} 1.er mes {1} | 2.o {2} | 2.o sin la semana vista {3}" -f $SALIDAS_Z[$k], (& $ver (& $med (& $m1 $c) $k)), (& $ver (& $med (& $m2 $c) $k)), (& $ver (& $med (& $m2s $c) $k)) }
$v1 = & $med (& $m1 $c) 1; $v2 = & $med (& $m2 $c) 1; "llego a +20c (o gano al cierre): {0:0}% y {1:0}%" -f $v1.Pos, $v2.Pos
""; "=== LAS SALIDAS, todas las senales juntas: neto por contrato y que hace con cada tipo ==="
foreach ($k in 0..4) { $per = @($en | Where-Object { -not $_.Gana }); $gan = @($en | Where-Object Gana)
    "{0,-9} 1.er mes {1} | 2.o {2} | a las que perdian al cierre {3:+0.0;-0.0}c, a las que ganaban {4:+0.0;-0.0}c" -f $SALIDAS_Z[$k], (& $ver (& $med (& $m1 $en) $k)), (& $ver (& $med (& $m2 $en) $k)), (& $med $per $k).M, (& $med $gan $k).M }
""; "=== LAS 3 SALIDAS NUEVAS: elegidas en el 1.er mes (n>=40, las dos mitades en verde), juzgadas en el 2.o (P >= 1-0.05/k) ==="
$el = New-Object System.Collections.Generic.List[object]; $mir = 0
foreach ($g in $gr) { foreach ($k in 2, 3, 4) { $r = & $med (& $m1 $g.Group) $k; if (-not $r -or $r.N -lt 40) { continue }; $mir++; if ($r.A -gt 0 -and $r.B -gt 0) { $el.Add([pscustomobject]@{ G = $g; K = $k; R = $r }) } } }
$um = if ($el.Count) { 1 - 0.05 / $el.Count } else { 1 }; "miradas en el 1.er mes: $mir; elegidas: $($el.Count); umbral $($um.ToString('0.0000'))"
foreach ($x in ($el | Sort-Object { - $_.R.M })) { $r = & $med (& $m2s $x.G.Group) $x.K; $t = & $med (& $m2 $x.G.Group) $x.K; $pa = $r -and $r.N -ge 20 -and $r.A -gt 0 -and $r.B -gt 0 -and $r.P -ge $um; "{0,-36} {1,-6} 1.er {2} | 2.o sin vista {3} | 2.o entero {4} {5}" -f $x.G.Name, $SALIDAS_Z[$x.K], (& $ver $x.R), (& $ver $r), (& $ver $t), $(if ($pa) { 'PASA' } else { '' }) }
""; "=== EN VERDE EN LOS DOS MESES (cualquier salida, n>=40 en cada uno) ==="
$tot = 0; $ve = 0; foreach ($g in $gr) { foreach ($k in 0..4) { $a = & $med (& $m1 $g.Group) $k; $b = & $med (& $m2s $g.Group) $k; if (-not $a -or -not $b -or $a.N -lt 40 -or $b.N -lt 40) { continue }; $tot++; if ($a.M -gt 0 -and $b.M -gt 0) { $ve++; "{0,-36} {1,-9} {2} | {3}" -f $g.Name, $SALIDAS_Z[$k], (& $ver $a), (& $ver $b) } } }; "$ve de $tot"
if ($Historia) {
    $L = New-Object 'System.Collections.Generic.List[string]'; $L.Add('senal,dia,n,' + ($SALIDAS_Z -join ','))
    foreach ($g in $gr) { foreach ($d in ($g.Group | Where-Object { $_.Dia -lt '2026-12-09' } | Group-Object Dia | Sort-Object Name)) { $L.Add("$($g.Name),$($d.Name),$($d.Count)," + ((0..4 | ForEach-Object { $k = $_; (($d.Group | ForEach-Object { $net["$($_.Tk)|$($_.S)"][$k] }) | Measure-Object -Sum).Sum.ToString('0.00', $inv) }) -join ',')) } }
    [IO.File]::WriteAllLines($Historia, $L); "historia: $Historia ($($L.Count - 1) filas)"
}
