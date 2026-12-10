# estudio_vivo.ps1 - repite la regla EN VIVO de Zeta (RECHAZO MECHA + INDECISION, minuto 2-9, 20-60c, aguantar al cierre) sobre
# dias pasados: velas de Coinbase + compra/venta REAL de Kalshi por minuto (API publica candlesticks). Plata de MENTIRA, no opera.
# Cada senal usa solo lo que se sabia al cerrar la vela; compra al ask de apertura del minuto siguiente. Comision 7*p*(1-p).
# Uso: estudio_vivo.ps1 -Dias 30 -Salida .tmp\vivo.csv   (despues se analiza el csv)
param([int]$Dias = 30, [string]$Salida = 'estudio_vivo.csv')
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$h = @{ 'User-Agent' = 'vigia-script' }; $tz = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time'); $kal = 'https://api.elections.kalshi.com/trade-api/v2'
function Pedir([string]$url) { foreach ($k in 1..5) { try { return (Invoke-RestMethod $url -Headers $h -TimeoutSec 15) } catch { Start-Sleep ($k * 2) } }; $null }
function Bajar([int]$seg, [long]$u0, [long]$u1) {
    $d = @{}; $a = $u0
    while ($a -lt $u1) {
        $b = [Math]::Min($u1, $a + $seg * 290)
        $r = Pedir ('https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity={0}&start={1}&end={2}' -f $seg, [DateTimeOffset]::FromUnixTimeSeconds($a).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv), [DateTimeOffset]::FromUnixTimeSeconds($b).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv))
        foreach ($x in $r) { $d[[long]$x[0]] = $x }; $a = $b; Start-Sleep -Milliseconds 120
    }
    $n = $d.Count; $m = New-Object 'double[,]' $n, 6; $i = 0
    foreach ($k in ($d.Keys | Sort-Object)) { for ($j = 0; $j -lt 6; $j++) { $m[$i, $j] = [double]$d[$k][$j] }; $i++ }
    , $m
}
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Linq;
public static class VivoZ {
  // t, low, high, open, close, vol
  static int Ult(double[,] m, int seg, double ahora) { int lo=0, hi=m.GetLength(0); while (lo<hi) { int q=(lo+hi)/2; if (m[q,0] <= ahora) lo=q+1; else hi=q; } return lo-1; } // ultima que ya empezo
  static List<double> Zonas(double[,] m15, double[,] m60, double ahora) {
    var niv = new List<double>(); double r0 = 0;
    foreach (var par in new[]{ Tuple.Create(m15,900), Tuple.Create(m60,3600) }) {
      var m = par.Item1; int u = Ult(m, par.Item2, ahora - par.Item2); if (u < 10) continue; // solo velas cerradas
      int ini = Math.Max(2, u-287);
      for (int i=ini; i<=u-2; i++) { double H=m[i,2], L=m[i,1]; bool eH=true, eL=true; foreach (int j in new[]{i-2,i-1,i+1,i+2}) { if (m[j,2]>=H) eH=false; if (m[j,1]<=L) eL=false; } if (eH) niv.Add(H); if (eL) niv.Add(L); }
      r0 = m[u,4];
    }
    var z = new List<double>(); foreach (var n in niv.Where(x => Math.Abs(x-r0)/r0 <= 0.015).OrderBy(x=>x)) if (z.Count==0 || (n-z[z.Count-1])/n > 0.0005) z.Add(n);
    return z;
  }
  public static int Tend(double[,] m60, double ahora) {
    int u = Ult(m60, 3600, ahora-3600); if (u < 60) return 0; int s = Math.Max(0,u-285); double ea=m60[s,4], eb=ea;
    for (int i=s;i<=u;i++) { double q=m60[i,4]; ea=q*0.2+ea*0.8; eb=q*(2.0/22)+eb*(20.0/22); }
    double c=m60[u,4]; return c>ea && ea>eb ? 1 : (c<ea && ea<eb ? -1 : 0);
  }
  public static List<string> Senales(double[,] v, double[,] m15, double[,] m60, double desde) {
    var sal = new List<string>(); int n = v.GetLength(0); List<double> zonas = null; double zT = 0;
    for (int ib=70; ib<n; ib++) {
      if (v[ib,0] < desde) continue; double fin = v[ib,0]+60; long mod = ((long)fin) % 900; if (mod < 120 || mod > 540) continue;
      int ia = ib-1; if (zonas==null || fin-zT>=300) { zonas = Zonas(m15,m60,fin); zT = fin; }
      double L=v[ia,1],H=v[ia,2],O=v[ia,3],C=v[ia,4]; double bH=v[ib,2],bO=v[ib,3],bC=v[ib,4]; double rA=H-L; if (rA<=0) continue;
      double cu=Math.Abs(C-O), mS=H-Math.Max(O,C), mI=Math.Min(O,C)-L; double mxH=double.MinValue, mnL=double.MaxValue;
      for (int j=ia-15;j<ia;j++) { mxH=Math.Max(mxH,v[j,2]); mnL=Math.Min(mnL,v[j,1]); }
      bool techo = H>=mxH || zonas.Any(z => H>=z*(1-0.0003) && Math.Max(O,C)<z); bool piso = L<=mnL || zonas.Any(z => L<=z*(1+0.0003) && Math.Min(O,C)>z);
      string s=null, l=null;
      if (techo && mS>=2*cu && mS>=0.5*rA && bC<bO) { s="RECHAZO MECHA"; l="Down"; }
      else if (piso && mI>=2*cu && mI>=0.5*rA && bC>bO) { s="RECHAZO MECHA"; l="Up"; }
      else { var rr=new List<double>(); for (int j=ib-19;j<=ib;j++) rr.Add(v[j,2]-v[j,1]); rr.Sort(); double med=rr[10];
        if (rA>=0.75*med && cu<=0.3*rA && mS>=0.25*rA && mI>=0.25*rA) { if (bC>H) { s="INDECISION"; l="Up"; } else if (bC<L) { s="INDECISION"; l="Down"; } } }
      if (s==null) continue;
      double d60 = (bC - v[Math.Max(0,ib-60),4]) / v[Math.Max(0,ib-60),4] * 100;
      sal.Add(((long)fin)+"|"+s+"|"+l+"|"+Tend(m60,fin)+"|"+d60.ToString("0.000",System.Globalization.CultureInfo.InvariantCulture));
    }
    return sal;
  }
}
'@
$u1 = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $u0 = [long]([Math]::Floor(($u1 - $Dias * 86400) / 900) * 900)
$v1 = Bajar 60 ($u0 - 7200) $u1; $v15 = Bajar 900 ($u0 - 300 * 900) $u1; $v60 = Bajar 3600 ($u0 - 300 * 3600) $u1
Write-Output "velas 1m/15m/1h: $($v1.GetLength(0)) / $($v15.GetLength(0)) / $($v60.GetLength(0))"
$sen = [VivoZ]::Senales($v1, $v15, $v60, $u0); Write-Output "senales: $($sen.Count)"
# resultado de cada ventana por hora de cierre
$mer = @{}; $cur = ''
do { $r = Pedir "$kal/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts=$u0&max_close_ts=$($u1)&cursor=$cur"; foreach ($m in $r.markets) { $mer[([DateTimeOffset]::Parse($m.close_time, $inv)).ToUnixTimeSeconds()] = $m }; $cur = $r.cursor } while ($cur)
Write-Output "ventanas con resultado: $($mer.Count)"
$out = New-Object System.Collections.Generic.List[object]; $vv = @{}; $sin = 0; $cajon = @{}
foreach ($s in $sen) {
    $p = $s.Split('|'); $t = [long]$p[0]; $cie = [long]([Math]::Floor($t / 900) + 1) * 900; if ($vv.ContainsKey($cie)) { continue }   # una compra por ventana
    $m = $mer[$cie]; if (-not $m -or $m.result -notin 'yes', 'no') { $sin++; continue }
    if (-not $cajon.ContainsKey($cie)) { $r = Pedir "$kal/series/KXBTC15M/markets/$($m.ticker)/candlesticks?start_ts=$($cie - 840)&end_ts=$cie&period_interval=1"; $q = @{}; foreach ($k in $r.candlesticks) { $q[[long]$k.end_period_ts] = $k }; $cajon[$cie] = $q; Start-Sleep -Milliseconds 60 }
    $k = $cajon[$cie][$t + 60]; if (-not $k) { $sin++; continue }
    $up = $p[2] -eq 'Up'; $ask = if ($up) { [double]$k.yes_ask.open_dollars * 100 } else { 100 - [double]$k.yes_bid.open_dollars * 100 }
    if ($ask -lt 20 -or $ask -gt 60) { continue }
    $vv[$cie] = 1; $hl = [TimeZoneInfo]::ConvertTimeFromUtc([DateTimeOffset]::FromUnixTimeSeconds($t).UtcDateTime, $tz); $q = $ask / 100
    $neto = $(if (($m.result -eq 'yes') -eq $up) { 100 } else { 0 }) - $ask - 7 * $q * (1 - $q); $dir = if ($up) { 1 } else { -1 }
    $out.Add([pscustomobject]@{ U = $t; Hora = $hl.ToString('yyyy-MM-dd HH:mm', $inv); Ticker = $m.ticker; S = $p[1]; Lado = $p[2]; P = [Math]::Round($ask, 1); Neto = [Math]::Round($neto, 2); Gana = [int]($neto -gt 0); T1h = [int]$p[3] * $dir; D60 = [double]$p[4] * $dir })
}
Write-Output "compras: $($out.Count) (sin precio o resultado: $sin)"
$out | Export-Csv $Salida -NoTypeInformation -Encoding UTF8
