# estudio_delta.ps1 - DELTA Y ABSORCION DE SEGUNDOS contra el libro real de Kalshi (18/12). Solo estudio: no compra ni toca registros.
# Pregunta: las compras y ventas a mercado de BTC (Binance, segundo a segundo) avisan antes de que se mueva Kalshi, lo bastante para pagar el costo?
# Las 3 variantes y el filtro quedaron escritos antes de mirar: notas\estudio-btc-adelanto.md (18/12). No se agregan mas.
# Uso: estudio_delta.ps1 [-Guardar carpeta]  (guarda lo bajado de Binance y los resultados para repetirlo rapido) [-Prueba azar]
param([string]$Guardar = (Join-Path $env:TEMP 'estudio_delta'), [string]$Reg = '', [string]$Prueba = '')
$ErrorActionPreference = 'Stop'; [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }; [void](New-Item -ItemType Directory -Force $Guardar)
Add-Type -ReferencedAssemblies System.Net.Http, System.Core -TypeDefinition @'
using System; using System.Collections.Generic; using System.Linq; using System.IO; using System.Net.Http; using System.Threading.Tasks; using System.Globalization; using System.Text;
public static class Dl {
  static CultureInfo I=CultureInfo.InvariantCulture; static double D(string s){return double.Parse(s,I);}
  static long Ms(DateTime u){ return (long)(u-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalMilliseconds; }
  class Q { public long t; public double ub,ua,db,da; }
  class C { public string tk; public long t; public int lado,dia; public double ask,bid,costo,net; public double[] mov=new double[4]; public bool gana; }
  static double[] pr, dl; static long s0; static int N;
  static string Baja(HttpClient h,string u){ for(int r=0;;r++){ try{ return h.GetStringAsync(u).Result; }catch(Exception){ if(r>5)throw; System.Threading.Thread.Sleep(1500*(r+1)); } } }
  public static string Correr(string[] fs,string dir,string prueba){
    System.Net.ServicePointManager.SecurityProtocol=System.Net.SecurityProtocolType.Tls12; System.Net.ServicePointManager.DefaultConnectionLimit=6; var sb=new StringBuilder();
    var ve=new Dictionary<string,List<Q>>(); var cierre=new Dictionary<string,long>(); int malas=0;
    foreach(var f in fs) using(var sr=new StreamReader(new FileStream(f,FileMode.Open,FileAccess.Read,FileShare.ReadWrite))){ string ln; sr.ReadLine();
      while((ln=sr.ReadLine())!=null){ var x=ln.Split(','); DateTime d; if(x.Length<9||!DateTime.TryParseExact(x[0],"yyyy-MM-dd HH:mm:ss.f",I,DateTimeStyles.None,out d)){malas++;continue;}
        var q=new Q{t=Ms(DateTime.SpecifyKind(d.AddHours(8),DateTimeKind.Utc)),ub=D(x[2]),ua=D(x[3]),db=D(x[4]),da=D(x[5])}; if(q.ub<=0||q.db<=0||q.ua>=100||q.da>=100)continue;
        List<Q> l; if(!ve.TryGetValue(x[1],out l)){ ve[x[1]]=l=new List<Q>(); var p=x[1].Split('-')[1]; var et=DateTime.ParseExact(p,"yyMMMddHHmm",I); cierre[x[1]]=Ms(DateTime.SpecifyKind(et.AddHours(5),DateTimeKind.Utc)); } l.Add(q); } }
    foreach(var k in ve.Keys.ToList()) ve[k]=ve[k].OrderBy(q=>q.t).ToList();
    s0=(cierre.Values.Min()/1000-1800)/1000*1000; long s1=cierre.Values.Max()/1000; N=(int)(s1-s0)+1; pr=new double[N]; dl=new double[N];
    using(var h=new HttpClient()){ h.Timeout=TimeSpan.FromSeconds(25); var st=new List<long>(); for(long s=s0;s<=s1;s+=1000)st.Add(s);
      Parallel.ForEach(st,new ParallelOptions{MaxDegreeOfParallelism=5},s=>{ string f=Path.Combine(dir,"b"+s+".txt"),j; if(File.Exists(f))j=File.ReadAllText(f); else { j=Baja(h,"https://data-api.binance.vision/api/v3/klines?symbol=BTCUSDT&interval=1s&limit=1000&startTime="+s*1000+"&endTime="+(s*1000+999999)); if(s+1000<=s1)File.WriteAllText(f,j); }
        foreach(var r in j.Trim('[',']').Split(new[]{"],["},StringSplitOptions.RemoveEmptyEntries)){ var x=r.Replace("\"","").Split(','); if(x.Length<10)continue; long i=long.Parse(x[0])/1000-s0; if(i>=0&&i<N){ pr[i]=D(x[4]); dl[i]=2*D(x[9])-D(x[5]); } } });
      var res=new Dictionary<string,string>(); string fr=Path.Combine(dir,"resultados.csv"); if(File.Exists(fr))foreach(var l in File.ReadAllLines(fr)){var x=l.Split(',');res[x[0]]=x[1];}
      if(ve.Keys.Any(k=>!res.ContainsKey(k))){ string cur=""; do{ string j=Baja(h,"https://api.elections.kalshi.com/trade-api/v2/markets?series_ticker=KXBTC15M&status=settled&limit=1000&min_close_ts="+(s0)+"&cursor="+cur);
          foreach(System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(j,"\"result\":\"(yes|no)\".*?\"ticker\":\"(KXBTC15M-[^\"]+)\""))res[m.Groups[2].Value]=m.Groups[1].Value;
          cur=System.Text.RegularExpressions.Regex.Match(j,"\"cursor\":\"([^\"]*)\"").Groups[1].Value; }while(cur!=""); File.WriteAllLines(fr,res.Select(k=>k.Key+","+k.Value)); }
      int vacios=pr.Count(x=>x==0); sb.AppendLine("Libro: "+ve.Count+" ventanas, "+ve.Values.Sum(l=>l.Count)+" fotos | Binance: "+N+" segundos, "+vacios+" sin dato | con resultado: "+ve.Keys.Count(k=>res.ContainsKey(k))+" | renglones malos "+malas);
      if(prueba=="azar"){ var g=new Random(11); int c=g.Next(20000,60000); dl=dl.Select((x,i)=>dl[(i+c)%N]).ToArray(); pr=pr.Select((x,i)=>pr[(i+c)%N]).ToArray(); sb.AppendLine("PRUEBA: Binance corrido "+c+" s (no tendria que avisar nada)"); }
      if(prueba=="trampa"){ dl=dl.Select((x,i)=>i+60<N&&pr[i]>0?(pr[i+60]-pr[i])*(i%200==0?5:0.01):0).ToArray(); sb.AppendLine("PRUEBA: el delta es el futuro (tendria que ganar)"); }
      for(int i=1;i<N;i++)if(pr[i]==0)pr[i]=pr[i-1];
      var ac=new double[N+1]; for(int i=0;i<N;i++)ac[i+1]=ac[i]+dl[i];
      Var("1) DELTA 10 s, a favor",10,false,ve,cierre,res,ac,sb); Var("2) DELTA 60 s, a favor",60,false,ve,cierre,res,ac,sb); Var("3) ABSORCION 30 s, al reves",30,true,ve,cierre,res,ac,sb); }
    return sb.ToString(); }
  static Q Antes(List<Q> l,long ms,long tope){ int a=0,b=l.Count-1,r=-1; while(a<=b){int m=(a+b)/2; if(l[m].t<=ms){r=m;a=m+1;}else b=m-1;} return r>=0&&ms-l[r].t<=tope?l[r]:null; }
  static Q Desde(List<Q> l,long ms,long tope){ int a=0,b=l.Count-1,r=-1; while(a<=b){int m=(a+b)/2; if(l[m].t>=ms){r=m;b=m-1;}else a=m+1;} return r>=0&&l[r].t-ms<=tope?l[r]:null; }
  static double Med(Q q,int lado){ double u=(q.ub+q.ua)/2; return lado>0?u:100-u; }
  static string S(double x){ return x.ToString("+0.0;-0.0;0.0",I); }
  static void Var(string nom,int L,bool abs,Dictionary<string,List<Q>> ve,Dictionary<string,long> cierre,Dictionary<string,string> res,double[] ac,StringBuilder sb){
    var cs=new List<C>(); int fuertes=0,movido=0;
    foreach(var kv in ve){ string r; if(!res.TryGetValue(kv.Key,out r))continue; long ce=cierre[kv.Key]; var l=kv.Value;
      for(long fin=ce/1000-840;fin<=ce/1000-60;fin++){ int i=(int)(fin-s0); if(i-L-300<0||i>=N)continue;  // segundos completos [fin-L, fin): terminaron justo en fin
        double d=ac[i]-ac[i-L]; double s=0; int n=0; for(int k=i-L;k-L>=i-L-300;k-=L){ double z=ac[k]-ac[k-L]; s+=z*z;n++; } if(n<5||s<=0)continue; if(Math.Abs(d)<3*Math.Sqrt(s/n))continue;
        int lado=Math.Sign(d); if(abs){ if(lado*(pr[i-1]-pr[i-L-1])>0)continue; lado=-lado; } fuertes++;
        var a=Antes(l,(fin-L)*1000,4000); var b=Antes(l,fin*1000,4000); if(a==null||b==null)continue; if(Med(b,lado)-Med(a,lado)>1.0001){movido++;continue;}
        var e=Desde(l,fin*1000+1000,3000); if(e==null)continue; double ask=lado>0?e.ua:e.da,bid=lado>0?e.ub:e.db; if(ask<10||ask>90)continue;
        var c=new C{tk=kv.Key,t=e.t,lado=lado,ask=ask,bid=bid,gana=(r=="yes")==(lado>0)}; double com=7*ask/100*(1-ask/100); c.costo=(ask-bid)/2+com; c.net=(c.gana?100:0)-ask-com; c.dia=(int)((e.t/1000-8*3600)/86400);
        int[] hz={5,15,30,60}; for(int k=0;k<4;k++){ var q=Antes(l,e.t+hz[k]*1000,4000); c.mov[k]=q==null?double.NaN:Med(q,lado)-Med(e,lado); } cs.Add(c); break; } }
    cs=cs.OrderBy(c=>c.t).ToList(); int T=cs.Count; sb.AppendLine(""); sb.AppendLine(nom+": "+T+" entradas en "+cs.Select(c=>c.dia).Distinct().Count()+" dias (segundos con senal "+fuertes+", Kalshi ya se habia movido en "+movido+")"); if(T<4)return;
    var dd=cs.GroupBy(c=>c.dia).ToList(); double p=Suerte(dd.Select(g=>g.Count()).ToArray(),dd.Select(g=>g.Sum(c=>c.net)).ToArray(),50000); double h1=cs.Take(T/2).Average(c=>c.net),h2=cs.Skip(T/2).Average(c=>c.net),m=cs.Average(c=>c.net); double um=1-0.05/199, ee=Math.Sqrt(cs.Sum(c=>(c.net-m)*(c.net-m))/(T-1)/T);
    sb.AppendLine("  Al cierre: acierta "+(100.0*cs.Count(c=>c.gana)/T).ToString("0.0",I)+"%, paga "+cs.Average(c=>c.ask).ToString("0.0",I)+"c + comision | neto "+S(m)+"c (+-"+ee.ToString("0.0",I)+") | mitades "+S(h1)+" / "+S(h2)+" | anti-suerte "+p.ToString("0.0000",I)+" (hace falta "+um.ToString("0.0000",I)+") -> "+(T>=100&&h1>0&&h2>0&&p>=um?"PASA":"NO PASA"));
    string[] nh={"5 s","15 s","30 s","60 s"}; var o=new List<string>(); for(int k=0;k<4;k++){ var v=cs.Select(c=>c.mov[k]).Where(x=>!double.IsNaN(x)).ToList(); double mm=v.Average(); o.Add(nh[k]+" "+mm.ToString("+0.00;-0.00",I)+"c (+-"+Math.Sqrt(v.Sum(x=>(x-mm)*(x-mm))/(v.Count-1)/v.Count).ToString("0.00",I)+")"); }
    sb.AppendLine("  Kalshi despues, hacia ese lado: "+string.Join(" | ",o)+" || entrar cuesta "+cs.Average(c=>c.costo).ToString("0.00",I)+"c"); }
  static double Suerte(int[] n,double[] s,int veces){ var g=new Random(7); int D=n.Length,ok=0; if(D<3)return 0; for(int v=0;v<veces;v++){ double t=0; for(int j=0;j<D;j++)t+=s[g.Next(D)]; if(t>0)ok++; } return (double)ok/veces; }
}
'@
$fs = @(Get-ChildItem (Join-Path $Reg 'logs') -Filter '*_zeta.csv' | Sort-Object Name | ForEach-Object FullName)
[Dl]::Correr([string[]]$fs, $Guardar, $Prueba)
