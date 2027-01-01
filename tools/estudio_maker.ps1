# estudio_maker.ps1 - ¿Orden esperando (maker) en vez de comprar al toque en BTC 15 min? (23/12). Solo mide con operaciones publicas ya cerradas:
# no compra, no toca registros ni estrategias. Reglas escritas antes de mirar: notas\estudio-btc-adelanto.md (23/12). No se ajustan.
# Uso: -Carpeta c -Bajar            baja (y guarda) las ventanas que faltan; se puede cortar y seguir
#      -Carpeta c -Mitad 1|2        analiza esa mitad (la 2 se abre UNA sola vez)
param([string]$Carpeta, [switch]$Bajar, [int]$Mitad = 0, [int]$Hilos = 6, [int]$Max = 100000)
$ErrorActionPreference = 'Stop'; [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
Add-Type -ReferencedAssemblies System.Net.Http, System.Core -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization; using System.Text; using System.Net.Http; using System.Threading; using System.Threading.Tasks; using System.Text.RegularExpressions;
public static class Mk { static CultureInfo I=CultureInfo.InvariantCulture; const string B="https://api.elections.kalshi.com/trade-api/v2";
  static HttpClient h; static long D0=Unix("2026-10-24"), D1=Unix("2026-11-23"), D2=Unix("2026-12-23"), CUT;
  static long Unix(string d){ var tz=TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time"); return new DateTimeOffset(TimeZoneInfo.ConvertTimeToUtc(DateTime.ParseExact(d,"yyyy-MM-dd",I),tz)).ToUnixTimeSeconds(); }
  static string Get(string u){ for(int r=0;;r++){ try{ var x=h.GetAsync(u).Result; if((int)x.StatusCode==429||(int)x.StatusCode>=500){ if(r>12)throw new Exception("HTTP "+(int)x.StatusCode); Thread.Sleep(1000*(r+1)); continue; } x.EnsureSuccessStatusCode(); return x.Content.ReadAsStringAsync().Result; }catch(AggregateException){ if(r>12)throw; Thread.Sleep(1000*(r+1)); } } }
  static string Cur(string j){ var m=Regex.Match(j,"\"cursor\":\"([^\"]*)\""); return m.Success?m.Groups[1].Value:""; }
  public static string Bajar(string dir,int hilos,int max){ h=new HttpClient(); h.Timeout=TimeSpan.FromSeconds(40); h.DefaultRequestHeaders.Add("User-Agent","vigia-script"); System.Net.ServicePointManager.DefaultConnectionLimit=hilos+2;
    CUT=DateTimeOffset.Parse(Regex.Match(Get(B+"/historical/cutoff"),"\"trades_created_ts\":\"([^\"]+)\"").Groups[1].Value,I).ToUnixTimeSeconds(); string fv=Path.Combine(dir,"ventanas.csv");
    if(!File.Exists(fv)){ var sb=new StringBuilder(); var vis=new HashSet<string>();
      foreach(var ep in new[]{"/historical/markets?series_ticker=KXBTC15M&limit=1000","/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts="+D0+"&max_close_ts="+D2}){ string c="";
        do{ var j=Get(B+ep+"&cursor="+Uri.EscapeDataString(c)); bool viejo=false;
          foreach(Match m in Regex.Matches(j,"\\{\"can_close_early.*?\"ticker\":\"(KXBTC15M-[^\"]+)\"")){ var s=m.Value; var t=m.Groups[1].Value; var ct=Regex.Match(s,"\"close_time\":\"([^\"]+)\""); var rs=Regex.Match(s,"\"result\":\"([a-z]*)\"");
            long cl=DateTimeOffset.Parse(ct.Groups[1].Value,I).ToUnixTimeSeconds(); if(cl<D0)viejo=true; if(cl<D0||cl>=D2||(cl/900)%2!=0||!rs.Success||(rs.Groups[1].Value!="yes"&&rs.Groups[1].Value!="no")||!vis.Add(t))continue; sb.AppendLine(t+","+cl+","+rs.Groups[1].Value); }
          c=Cur(j); if(viejo&&ep.StartsWith("/historical"))break; }while(c!=""); }
      File.WriteAllText(fv,sb.ToString()); }
    var vs=File.ReadAllLines(fv).Where(l=>l.Length>0).Select(l=>l.Split(',')).OrderBy(x=>long.Parse(x[1])).ToList(); int hechas=0,err=0; var lk=new object();
    var falta=vs.Where(v=>!File.Exists(Path.Combine(dir,v[0]+".txt"))).OrderBy(v=>(long.Parse(v[1])/900)%4).Take(max).ToList();
    Parallel.ForEach(falta,new ParallelOptions{MaxDegreeOfParallelism=hilos},v=>{ try{ long cl=long.Parse(v[1]); var ag=new Dictionary<string,double>(); var ids=new HashSet<string>(); int n=0;
        var eps=new List<string>(); if(cl-900<CUT)eps.Add("/historical/trades"); if(cl>CUT)eps.Add("/markets/trades");
        foreach(var ep in eps){ string c=""; do{ var j=Get(B+ep+"?ticker="+v[0]+"&limit=1000&cursor="+Uri.EscapeDataString(c)); int k=0;
          foreach(Match m in Regex.Matches(j,"\\{\"count_fp\":\"([0-9.]+)\",\"created_time\":\"([^\"]+)\",\"is_block_trade\":(true|false),\"no_price_dollars\":\"([0-9.]+)\".*?\"taker_side\":\"(yes|no)\",\"ticker\":\"[^\"]+\",\"trade_id\":\"([^\"]+)\",\"yes_price_dollars\":\"([0-9.]+)\"")){ k++;
            if(m.Groups[3].Value=="true"||!ids.Add(m.Groups[6].Value))continue; long t=DateTimeOffset.Parse(m.Groups[2].Value,I).ToUnixTimeSeconds(); int mi=(int)((t-(cl-900))/60); if(mi<0||mi>14)continue;
            bool tY=m.Groups[5].Value=="yes"; double p=double.Parse(tY?m.Groups[4].Value:m.Groups[7].Value,I)*100; // el maker compro el otro lado a este precio
            string key=mi+","+(tY?"no":"yes")+","+Math.Round(p,2).ToString("0.00",I); double q; ag.TryGetValue(key,out q); ag[key]=q+double.Parse(m.Groups[1].Value,I); n++; }
          if(k!=Regex.Matches(j,"\"trade_id\":").Count||j.IndexOf("\"trades\"")<0)throw new Exception("pagina incompleta"); c=Cur(j); if(k==0)c=""; }while(c!=""); }
        if(n==0)throw new Exception("sin operaciones");
        File.WriteAllText(Path.Combine(dir,v[0]+".tmp"),"#"+n+"\n"+string.Join("\n",ag.Select(z=>z.Key+","+z.Value.ToString("0.##",I)))); File.Move(Path.Combine(dir,v[0]+".tmp"),Path.Combine(dir,v[0]+".txt"));
        lock(lk){ hechas++; if(hechas%50==0)Console.WriteLine(DateTime.Now.ToString("HH:mm")+" "+hechas+" de "+falta.Count); } }catch(Exception e){ lock(lk){ err++; Console.WriteLine("error "+v[0]+": "+e.Message); } } });
    return "ventanas: "+vs.Count+" | bajadas ahora: "+hechas+" | errores: "+err+" | faltan: "+vs.Count(v=>!File.Exists(Path.Combine(dir,v[0]+".txt"))); }
  class Cel{ public List<double[]> w=new List<double[]>(); }
  public static string Analizar(string dir,int mitad,string[] cel){ var sb=new StringBuilder(); var vs=File.ReadAllLines(Path.Combine(dir,"ventanas.csv")).Where(l=>l.Length>0).Select(l=>l.Split(',')).ToList();
    long a=mitad==1?D0:D1, b=mitad==1?D1:D2; int nv=0,falt=0; long ops=0; var C=new Dictionary<string,Cel>();
    foreach(var v in vs){ long cl=long.Parse(v[1]); if(cl<a||cl>=b)continue; var f=Path.Combine(dir,v[0]+".txt"); if(!File.Exists(f)){falt++;continue;} nv++; var acc=new Dictionary<string,double[]>();
      foreach(var l in File.ReadLines(f)){ if(l.StartsWith("#")){ops+=long.Parse(l.Substring(1));continue;} if(l.Length==0)continue; var x=l.Split(','); int mi=int.Parse(x[0]); double p=double.Parse(x[2],I), q=double.Parse(x[3],I); bool g=x[1]==v[2];
        int tr=Math.Min(9,(int)(p/10)); string k1=(tr*10)+"-"+(tr*10+9)+"c|min "+(mi<5?"0-4":mi<10?"5-9":"10-14");
        foreach(var k in new[]{k1,"TOTAL"}){ double[] s; if(!acc.TryGetValue(k,out s))acc[k]=s=new double[3]; s[0]+=q*((g?100:0)-p); s[1]+=q; s[2]+=q*p; } }
      foreach(var z in acc){ Cel c; if(!C.TryGetValue(z.Key,out c))C[z.Key]=c=new Cel(); c.w.Add(z.Value); } }
    double zc=mitad==1?2.96:Z(0.05/Math.Max(1,cel.Length)); sb.AppendLine("Mitad "+mitad+": "+nv+" ventanas ("+falt+" sin bajar), "+ops.ToString("N0",I)+" operaciones | z = "+zc.ToString("0.00",I)+" de un lado");
    sb.AppendLine("tramo|parte, contratos, precio medio, neto por contrato (sin comision de maker), margen, limite de abajo, ventanas");
    foreach(var k in C.Keys.OrderBy(k=>k=="TOTAL"?"~":k.Split('|')[1].Replace("0-4","a").Replace("5-9","b").Replace("10-14","c")+k.Split('|')[0].PadLeft(7))){ if(mitad==2&&!cel.Contains(k))continue; var w=C[k].w; double P=w.Sum(x=>x[0]),Q=w.Sum(x=>x[1]); if(Q<=0)continue; double r=P/Q;
      double se=Math.Sqrt(w.Sum(x=>(x[0]-r*x[1])*(x[0]-r*x[1]))*w.Count/(w.Count-1.0))/Q; string pas=(r-zc*se>0)?"  <-- PASA":"";
      sb.AppendLine(k.PadRight(18)+" "+Q.ToString("N0",I).PadLeft(13)+" "+(w.Sum(x=>x[2])/Q).ToString("0.0",I).PadLeft(6)+"c "+r.ToString("+0.00;-0.00",I).PadLeft(7)+"c  +-"+(zc*se).ToString("0.00",I)+"  "+(r-zc*se).ToString("+0.00;-0.00",I)+"  "+w.Count+pas); }
    return sb.ToString(); }
  static double Z(double p){ double lo=0,hi=8; for(int i=0;i<60;i++){ double m=(lo+hi)/2; if(0.5*Erfc(m/Math.Sqrt(2))>p)lo=m; else hi=m; } return (lo+hi)/2; }
  static double Erfc(double x){ double t=1/(1+0.5*x); return t*Math.Exp(-x*x-1.26551223+t*(1.00002368+t*(0.37409196+t*(0.09678418+t*(-0.18628806+t*(0.27886807+t*(-1.13520398+t*(1.48851587+t*(-0.82215223+t*0.17087277))))))))); } }
'@
[void](New-Item -ItemType Directory -Force $Carpeta)
if ($Bajar) { [Mk]::Bajar($Carpeta, $Hilos, $Max) }
if ($Mitad) { $f = Join-Path $Carpeta 'pasan_mitad1.txt'
    if ($Mitad -eq 2) { if (-not (Test-Path $f)) { throw 'primero la mitad 1' }; if (Test-Path (Join-Path $Carpeta 'mitad2_abierta.txt')) { throw 'la mitad 2 ya se abrio una vez: ver mitad2_abierta.txt' } }
    $cel = @(if ($Mitad -eq 2) { Get-Content $f | Where-Object { $_ } }); if ($Mitad -eq 2 -and -not $cel.Count) { 'Ningun tramo paso la mitad 1: la mitad 2 no se abre.'; return }; $r = [Mk]::Analizar($Carpeta, $Mitad, $cel); $r
    if ($Mitad -eq 1) { [IO.File]::WriteAllLines($f, [string[]]@($r -split "`r?`n" | Where-Object { $_ -match 'PASA' } | ForEach-Object { $_.Substring(0, 18).Trim() })) } else { [IO.File]::WriteAllText((Join-Path $Carpeta 'mitad2_abierta.txt'), $r) } }
