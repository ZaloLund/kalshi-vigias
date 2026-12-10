# estudio_ideas.ps1 - ideas de la practica de Zalo del 10/12, repetidas sobre dias pasados con precios reales de Kalshi (bajar_kalshi_min.ps1).
# Plata de MENTIRA. Reglas fijadas ANTES de mirar resultados:
#  FILTRO DE TIEMPO: pide = (objetivo - spot)/minutos que faltan, en contra; ritmo = promedio |cierre - cierre anterior| de 15 min. Descarta pide > ritmo.
#  BARATO: 1a vez que un lado abre el minuto a 5-12c con 3 a 13 min por delante; orden limite de venta a 35 o 45 (llena si la compra
#          llega a 1c MAS que la limite; «toque» = llega justo) o aguantar. Comision de 7% en las dos puntas (la peor). Una por ventana y lado.
#  DOBLE PISO: minimo local a 0-0.5 velas normales ARRIBA del minimo de los 20 min previos (3+ min antes), con rebote de 1.5x en el medio,
#          y la vela siguiente verde -> Up. DOBLE TECHO al reves.
#  TRAMPA SIG: viene de adentro, cierra afuera del nivel (3+ giros) por menos de $15 y la SIGUIENTE cierra adentro -> contrario. Cualquier volumen.
#  Entradas de velas: 20-60c, faltan 5-13 min, aguantar al cierre, una por ventana.
param([string]$Kmin, [string]$Velas, [string]$Vivo = '', [string]$Sombra = '', [string]$Libros = '')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization;
public class Op { public string S; public bool Up; public long T; public double P, Net, Pide, Ritmo; }
public static class Ideas {
  static CultureInfo I = CultureInfo.InvariantCulture; static TimeZoneInfo Z = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
  public class W { public string Tk; public bool Yes; public double K; public SortedDictionary<long,double[]> M = new SortedDictionary<long,double[]>(); }
  public static SortedDictionary<long,W> Ws = new SortedDictionary<long,W>(); public static Dictionary<string,long> Tk = new Dictionary<string,long>();
  public static double[][] V; static Dictionary<long,int> Ix = new Dictionary<long,int>();
  static double D(string s) { return double.Parse(s, I); }
  public static void Cargar(string k, string v) {
    foreach (var l in File.ReadLines(k).Skip(1)) { var x=l.Split(','); if (x.Length<9) continue; long c=long.Parse(x[0]); W w; if(!Ws.TryGetValue(c,out w)){w=new W{Tk=x[1],Yes=x[2]=="yes",K=x[3]==""?0:D(x[3])};Ws[c]=w;Tk[x[1]]=c;} w.M[long.Parse(x[4])]=new[]{D(x[5]),D(x[6]),D(x[7]),D(x[8])}; }
    V=File.ReadLines(v).Skip(1).Select(l=>l.Split(',').Select(D).ToArray()).ToArray(); for(int i=0;i<V.Length;i++)Ix[(long)V[i][0]]=i; }
  public static double Com(double p){return 7*(p/100)*(1-p/100);}
  static double Bid0(double[] m,bool up){return up?m[1]:100-m[0];} static double Ask0(double[] m,bool up){return up?m[0]:100-m[1];} static double BidMax(double[] m,bool up){return up?m[2]:100-m[3];}
  public static bool Pide(long t,long cie,bool up,double k,out double pide,out double ritmo){ pide=0;ritmo=0; int i; if(!Ix.TryGetValue(t-60,out i)||i<16||k<=0)return false; double s=0; for(int j=i-14;j<=i;j++)s+=Math.Abs(V[j][4]-V[j-1][4]); ritmo=s/15; pide=(up?1:-1)*(k-V[i][4])/((cie-t)/60.0); return true; }
  public static List<Op> Barato(double lim,double paso){ var r=new List<Op>(); foreach(var kv in Ws) foreach(bool up in new[]{true,false}) { var w=kv.Value; var ms=w.M.ToList(); for(int i=0;i<ms.Count;i++){ long t=ms[i].Key-60; long f=kv.Key-t; if(f<180||f>780)continue; double a=Ask0(ms[i].Value,up); if(a<5||a>12)continue;
      double net=double.NaN; if(lim>0)for(int j=i;j<ms.Count;j++) if(BidMax(ms[j].Value,up)>=lim+paso){net=lim-a-Com(a)-Com(lim);break;} if(double.IsNaN(net))net=(w.Yes==up?100:0)-a-Com(a); var o=new Op{S="B",Up=up,T=t,P=a,Net=net}; Pide(t,kv.Key,up,w.K,out o.Pide,out o.Ritmo); r.Add(o); break; } } return r; }
  static List<double> Niv(List<double> p,double tol){ var o=p.OrderBy(x=>x).ToArray(); var c=new List<double[]>(); for(int i=0;i<o.Length;i++){double s=0;int n=0;for(int j=i;j<o.Length&&o[j]<=o[i]+2*tol;j++){s+=o[j];n++;}double m=s/n,rd=Math.Round(m/100)*100; if(Math.Abs(m-rd)<=tol){if(n>=2)c.Add(new[]{rd,n});}else if(n>=3)c.Add(new[]{m,n});} var r=new List<double>(); foreach(var x in c.OrderByDescending(x=>x[1]))if(r.All(y=>Math.Abs(y-x[0])>2*tol))r.Add(x[0]); return r; }
  public static List<string> Senales(){ var sal=new List<string>(); for(int b=290;b<V.Length;b++){ long t=(long)V[b][0]+60; long f=900-t%900; if(f<360||f>780)continue; if(V[b][0]-V[b-60][0]!=3600)continue;
      var rg=new List<double>();for(int j=b-60;j<b;j++)rg.Add(V[j][2]-V[j][1]);rg.Sort();double med=rg[30];if(med<=0)continue; int p=b-1;
      foreach(int sg in new[]{1,-1}){ Func<int,double> lo=j=>sg==1?V[j][1]:-V[j][2], hi=j=>sg==1?V[j][2]:-V[j][1]; double o=sg*V[b][3],c=sg*V[b][4];
        if(lo(p)<lo(p-1)&&lo(p)<=lo(b)&&c>o){ int q=-1;double mn=double.MaxValue;for(int j=p-20;j<p;j++)if(lo(j)<mn){mn=lo(j);q=j;} if(q<=p-3&&lo(p)>=mn&&lo(p)-mn<=0.5*med){double mx=double.MinValue;for(int j=q+1;j<p;j++)mx=Math.Max(mx,hi(j)); if(mx>=mn+1.5*med)sal.Add(t+"|"+(sg==1?"DOBLE PISO":"DOBLE TECHO")+"|"+(sg==1?"Up":"Down"));} } }
      double tol=Math.Max(0.5*med,V[b][4]*0.0002); bool cerca=Math.Abs(V[p][4]-V[b][4])>0; if(!cerca)continue;
      var pl=new List<double>();var ph=new List<double>();for(int j=b-284;j<=b-6;j++){if(V[j][1]<V[j-1][1]&&V[j][1]<V[j-2][1]&&V[j][1]<=V[j+1][1]&&V[j][1]<=V[j+2][1])pl.Add(V[j][1]);if(V[j][2]>V[j-1][2]&&V[j][2]>V[j-2][2]&&V[j][2]>=V[j+1][2]&&V[j][2]>=V[j+2][2])ph.Add(V[j][2]);}
      if(V[p][4]>V[b][4])foreach(var n in Niv(ph,tol))if(V[p-1][4]<=n&&V[p][4]>n&&V[p][4]-n<15&&V[b][4]<=n){sal.Add(t+"|TRAMPA SIG TECHO|Down");break;}
      if(V[p][4]<V[b][4])foreach(var n in Niv(pl,tol))if(V[p-1][4]>=n&&V[p][4]<n&&n-V[p][4]<15&&V[b][4]>=n){sal.Add(t+"|TRAMPA SIG PISO|Up");break;}
    } return sal; }
  public static Op Entrar(long t,string s,bool up){ long cie=(t/900+1)*900; W w; double[] m; if(!Ws.TryGetValue(cie,out w)||!w.M.TryGetValue(t+60,out m))return null; double a=Ask0(m,up); if(a<20||a>60)return null; var o=new Op{S=s,Up=up,T=t,P=a,Net=(w.Yes==up?100:0)-a-Com(a)}; if(!Pide(t,cie,up,w.K,out o.Pide,out o.Ritmo))o.Ritmo=-1; return o; }
  public static string Est(string nom,List<Op> x){ if(x.Count<2)return string.Format("  {0,-38} n={1}",nom,x.Count); double m=x.Average(o=>o.Net); long mit=(x.Min(o=>o.T)+x.Max(o=>o.T))/2; var a=x.Where(o=>o.T<mit).ToList();var b=x.Where(o=>o.T>=mit).ToList(); return string.Format(I,"  {0,-38} n={1,4} gana {2,3:0}% precio {3,4:0.0} | {4,6:+0.0;-0.0}c | mitades {5:+0.0;-0.0} / {6:+0.0;-0.0} | P(>0) {7:0.000}",nom,x.Count,x.Count(o=>o.Net>0)*100.0/x.Count,x.Average(o=>o.P),m,a.Count>0?a.Average(o=>o.Net):0,b.Count>0?b.Average(o=>o.Net):0,Pb(x)); }
  static string Dia(long t){return TimeZoneInfo.ConvertTimeFromUtc(DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime,Z).ToString("yyyyMMdd");}
  static double Pb(List<Op> x){ var g=x.GroupBy(o=>Dia(o.T)).Select(q=>new[]{q.Sum(o=>o.Net),q.Count()}).ToArray(); var r=new Random(7);int ok=0; for(int i=0;i<4000;i++){double s=0;for(int j=0;j<g.Length;j++)s+=g[r.Next(g.Length)][0]; if(s>0)ok++;} return ok/4000.0; }
}
'@
[Ideas]::Cargar($Kmin, $Velas); "ventanas: $([Ideas]::Ws.Count) | velas: $([Ideas]::V.Length)"
$L = { , (New-Object 'System.Collections.Generic.List[Op]') }
$ent = & $L; $hecho = @{}; foreach ($s in [Ideas]::Senales()) { $p = $s.Split('|'); $cl = "$([long]([Math]::Floor([long]$p[0]/900)))|$($p[1])"; if ($hecho[$cl]) { continue }; $o = [Ideas]::Entrar([long]$p[0], $p[1], ($p[2] -eq 'Up')); if ($o) { $hecho[$cl] = 1; $ent.Add($o) } }
"3 y 4) DOBLE PISO/TECHO y TRAMPA por la vela siguiente (aguantar):"
foreach ($g in ($ent | Group-Object S)) { $x = & $L; $g.Group | ForEach-Object { $x.Add($_) }; [Ideas]::Est($g.Name, $x) }
"2) BARATO 5-12c:"
foreach ($q in @('aguantar', 0, 0), @('limite 35 (pasa de largo)', 35, 1), @('limite 35 (toque)', 35, 0), @('limite 45 (pasa de largo)', 45, 1), @('limite 45 (toque)', 45, 0)) { [Ideas]::Est($q[0], [Ideas]::Barato($q[1], $q[2])) }
"1) FILTRO DE TIEMPO:"
$viv = & $L; if ($Vivo) { Import-Csv $Vivo | ForEach-Object { $o = [Ideas]::Entrar([long]$_.U, $_.S, ($_.Lado -eq 'Up')); if ($o -and $o.Ritmo -ge 0) { $viv.Add($o) } } }
$sombras = & $L
if ($Sombra) { Import-Csv $Sombra | ForEach-Object { $k = 0L; $pr = 0.0; if ([Ideas]::Tk.TryGetValue($_.ticker, [ref]$k) -and [double]::TryParse($_.ask_c, 'Any', $inv, [ref]$pr) -and $pr -ge 5 -and $pr -le 90) { $w = [Ideas]::Ws[$k]; $hora = ([datetime]::ParseExact($_.clave.Substring(0, 16), 'yyyy-MM-dd HH:mm', $inv)); $u = ([DateTimeOffset][TimeZoneInfo]::ConvertTimeToUtc($hora, [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'))).ToUnixTimeSeconds(); if ($u -lt $k) { $o = New-Object Op; $o.S = $_.senal; $o.Up = $_.lado -eq 'Up'; $o.T = $u; $o.P = $pr; $o.Net = $(if ($w.Yes -eq $o.Up) { 100 } else { 0 }) - $pr - [Ideas]::Com($pr); $pi = 0.0; $ri = 0.0; if ([Ideas]::Pide($u, $k, $o.Up, $w.K, [ref]$pi, [ref]$ri)) { $o.Pide = $pi; $o.Ritmo = $ri; $sombras.Add($o) } } } } }
foreach ($par in @('VIVO 60 dias', $viv), @('DOBLE/TRAMPA', $ent), @('SOMBRAS (todas)', $sombras), @('BARATO aguantar', [Ideas]::Barato(0, 0)), @('BARATO limite 35', [Ideas]::Barato(35, 1))) {
    $si = & $L; $no = & $L; foreach ($o in $par[1]) { if ($o.Ritmo -le 0) { continue }; if ($o.Pide -gt $o.Ritmo) { $no.Add($o) } else { $si.Add($o) } }; [Ideas]::Est("$($par[0]): quedan", $si); [Ideas]::Est("$($par[0]): descarta", $no) }
foreach ($t in @($viv, $ent, $sombras)) { foreach ($g in ($t | Group-Object S)) { $si = & $L; $no = & $L; foreach ($o in $g.Group) { if ($o.Ritmo -le 0) { continue }; if ($o.Pide -gt $o.Ritmo) { $no.Add($o) } else { $si.Add($o) } }; if ($no.Count -ge 10) { [Ideas]::Est("  $($g.Name): quedan", $si); [Ideas]::Est("  $($g.Name): descarta", $no) } } }
# libro por segundo: BARATO con la limite de verdad (la compra pasa de largo) en las ventanas que Zeta guardo
if ($Libros) {
    $vt = @{}; foreach ($f in Get-ChildItem $Libros -Filter '*_zeta.csv') { foreach ($ln in [IO.File]::ReadLines($f.FullName)) { if ($ln.Length -lt 20 -or $ln[0] -ne '2') { continue }; $x = $ln.Split(','); if (-not $vt.ContainsKey($x[1])) { $vt[$x[1]] = New-Object System.Collections.Generic.List[object] }; $vt[$x[1]].Add([double[]]@([double]::Parse($x[2], $inv), [double]::Parse($x[3], $inv), [double]::Parse($x[4], $inv), [double]::Parse($x[5], $inv), [double]::Parse($x[8], $inv))) } }
    $sal = @{}; foreach ($q in 'aguantar', 'limite 35', 'limite 45') { $sal[$q] = & $L }
    foreach ($tk in $vt.Keys) { $k = 0L; if (-not [Ideas]::Tk.TryGetValue($tk, [ref]$k)) { continue }; $w = [Ideas]::Ws[$k]; $fi = $vt[$tk]; if ($fi[$fi.Count - 1][4] -gt 0.5) { continue }   # ventana cortada: no se sabe como siguio
        foreach ($up in $true, $false) { $ia = if ($up) { 1 } else { 3 }; $ibb = $ia - 1; for ($i = 0; $i -lt $fi.Count; $i++) { $f = $fi[$i]; if ($f[4] -lt 3 -or $f[4] -gt 13 -or $f[$ia] -lt 5 -or $f[$ia] -gt 12) { continue }
            $mx = 0.0; for ($j = $i + 1; $j -lt $fi.Count; $j++) { if ($fi[$j][$ibb] -gt $mx) { $mx = $fi[$j][$ibb] } }; $a = $f[$ia]; $ag = $(if ($w.Yes -eq $up) { 100 } else { 0 }) - $a - [Ideas]::Com($a)
            foreach ($q in @('aguantar', 999), @('limite 35', 35), @('limite 45', 45)) { $o = New-Object Op; $o.S = 'L'; $o.Up = $up; $o.T = $k; $o.P = $a; $o.Net = if ($mx -ge $q[1] + 1) { $q[1] - $a - [Ideas]::Com($a) - [Ideas]::Com($q[1]) } else { $ag }; $sal[$q[0]].Add($o) }; break } } }
    "2b) BARATO 5-12c con el libro por segundo:"; foreach ($q in 'aguantar', 'limite 35', 'limite 45') { [Ideas]::Est($q, $sal[$q]) }
}
