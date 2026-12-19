# estudio_fvg.ps1 - FVG (hueco), 18/12: 1) rehace la senal en C#, aparte de zeta_fvg.ps1, para ver que las dos digan lo mismo. 2) cuanto cambia entrar
# en el segundo exacto del toque, con el libro por segundo (registros\logs), contra entrar al cerrar la vela. Solo mide: no decide, no compra.
# Uso: estudio_fvg.ps1 -Entradas h.csv -Kmin k.csv -Velas v.csv      (h.csv = estudio_historico.ps1 -Solo Fvg-Revisar)
param([string]$Entradas, [string]$Kmin, [string]$Velas, [string]$Reg = '')
$ErrorActionPreference = 'Stop'; [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture; if (-not $Reg) { $Reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
Add-Type -ReferencedAssemblies System.Core -TypeDefinition @'
using System; using System.IO; using System.Linq; using System.Collections.Generic; using System.Globalization; using System.Text;
public static class Fv { static CultureInfo I=CultureInfo.InvariantCulture; static double D(string s){return double.Parse(s,I);} class Q{public long t;public double ub,ua,db,da,s;} class H{public int i,sg;public double b,o;}
  static double Com(double p){return 7*p/100*(1-p/100);}
  static string R(string n,List<double> x){ if(x.Count<2)return n+": n="+x.Count; double m=x.Average(),e=Math.Sqrt(x.Sum(z=>(z-m)*(z-m))/(x.Count-1)/x.Count); return string.Format(I,"{0}: n={1}, neto al cierre {2:+0.0;-0.0}c (+-{3:0.0})",n,x.Count,m,e); }
  public static string Correr(string fe,string fk,string fv,string[] logs){ var sb=new StringBuilder(); var v=File.ReadLines(fv).Where(l=>l.Length>0&&l[0]=='1').Select(l=>l.Split(',').Select(D).ToArray()).OrderBy(x=>x[0]).ToArray();
    var res=new Dictionary<long,string[]>(); foreach(var l in File.ReadLines(fk)){ if(l.Length<9||l[0]!='1')continue; var x=l.Split(','); res[long.Parse(x[0])]=new[]{x[1],x[2]}; }
    var hs=new List<H>(); for(int i=22;i<v.Length;i++){ int sg=v[i][1]>v[i-2][2]?1:v[i][2]<v[i-2][1]?-1:0; if(sg==0)continue; double b=sg==1?v[i][1]:v[i][2],o=sg==1?v[i-2][2]:v[i-2][1],at=0; for(int j=i-13;j<=i;j++)at+=v[j][2]-v[j][1]; if(Math.Abs(b-o)<0.25*at/14)continue;
      double mx=double.MinValue,mn=double.MaxValue; for(int j=i-22;j<=i-3;j++){mx=Math.Max(mx,v[j][2]);mn=Math.Min(mn,v[j][1]);} if(sg==1?v[i][2]>mx:v[i][1]<mn)hs.Add(new H{i=i,sg=sg,b=b,o=o}); }
    // senal al cerrar la vela: t = fin de esa vela
    var mia=new Dictionary<long,H>(); int nunca=0,anula=0; var toque=new List<KeyValuePair<int,H>>(); foreach(var h in hs){ bool hecho=false; for(int j=h.i+1;j<=h.i+30&&j<v.Length;j++){ bool to=h.sg==1?v[j][1]<=h.b:v[j][2]>=h.b, del=h.sg*(v[j][4]-h.o)<0; if(to)toque.Add(new KeyValuePair<int,H>(j,h)); if(del){anula++;hecho=true;break;} if(to){ long t=(long)v[j][0]+60; H z; if(!mia.TryGetValue(t,out z)||z.i<h.i)mia[t]=h; hecho=true;break; } } if(!hecho)nunca++; }
    sb.AppendLine("Huecos a favor: "+hs.Count+" | vuelven al borde y valen: "+(hs.Count-nunca-anula)+" | anulados por un cierre del otro lado: "+anula+" | no vuelven en 30 min: "+nunca);
    var real=new Dictionary<long,string>(); long t0=long.MaxValue,t1=0; foreach(var l in File.ReadLines(fe).Skip(1)){ var x=l.Split(','); long t=long.Parse(x[0]); real[t]=x[4]; t0=Math.Min(t0,t);t1=Math.Max(t1,t); }
    int ig=0,dif=0; foreach(var k in real){ H h; if(mia.TryGetValue(k.Key,out h)&&(h.sg==1)==(k.Value=="Up"))ig++; else dif++; }
    int sob=mia.Count(k=>k.Key>=t0&&k.Key<=t1&&!real.ContainsKey(k.Key)&&res.ContainsKey((k.Key/900+1)*900)&&(k.Key/900+1)*900-k.Key-1>=180);
    sb.AppendLine("Codigo de Zeta vs esta cuenta aparte: "+ig+" iguales de "+real.Count+", "+dif+" distintas; "+sob+" que Zeta no anoto (sin precio ese minuto, o ya habia una de ese lado en la ventana)");
    // el segundo del toque, con el libro y el precio por segundo
    var L=new List<Q>(); foreach(var f in logs)foreach(var l in File.ReadLines(f).Skip(1)){ var x=l.Split(','); DateTime d; if(x.Length<9||!DateTime.TryParseExact(x[0],"yyyy-MM-dd HH:mm:ss.f",I,DateTimeStyles.None,out d))continue; L.Add(new Q{t=(long)(DateTime.SpecifyKind(d.AddHours(8),DateTimeKind.Utc)-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalMilliseconds,ub=D(x[2]),ua=D(x[3]),db=D(x[4]),da=D(x[5]),s=D(x[6])}); } L=L.OrderBy(q=>q.t).ToList(); var ts=L.Select(q=>q.t).ToArray();
    Func<long,int> Des=ms=>{int a=Array.BinarySearch(ts,ms);return a<0?~a:a;}; var ya1=new HashSet<long>(); var ya2=new HashSet<long>(); var n1=new List<double>(); var n2=new List<double>(); var a1=new List<double>(); var a2=new List<double>(); var dd=new HashSet<long>();
    foreach(var k in toque.OrderBy(z=>v[z.Key][0]).ThenByDescending(z=>z.Value.i)){ long m0=(long)v[k.Key][0]; H h=k.Value; int a=Des(m0*1000),q=-1; if(a>=L.Count||L[a].t>m0*1000+5000)continue; for(int j=a;j<L.Count&&L[j].t<(m0+60)*1000;j++)if(h.sg*(L[j].s-h.b)<=0){q=j;break;} if(q<0)continue;
      long cie=(L[q].t/900000+1)*900; string[] r; if(!res.TryGetValue(cie,out r))continue; bool g=(r[1]=="yes")==(h.sg==1); int e=Des(L[q].t+1000); if(e>=L.Count||L[e].t>L[q].t+4000||cie*1000-L[e].t<180000)continue; double p=h.sg==1?L[e].ua:L[e].da; if(p<1||p>99||!ya1.Add(cie))continue; n1.Add((g?100:0)-p-Com(p)); a1.Add(p); dd.Add(m0/86400); }
    foreach(var k in mia.OrderBy(z=>z.Key)){ int e=Des(k.Key*1000+1000); long cie=(k.Key/900+1)*900; string[] r; if(e>=L.Count||L[e].t>k.Key*1000+5000||cie*1000-L[e].t<180000||!res.TryGetValue(cie,out r))continue; double p=k.Value.sg==1?L[e].ua:L[e].da; if(p<1||p>99||!ya2.Add(cie))continue; bool g=(r[1]=="yes")==(k.Value.sg==1); n2.Add((g?100:0)-p-Com(p)); a2.Add(p); }
    sb.AppendLine("Con el libro por segundo ("+dd.Count+" dias, la 1.a de cada ventana):"); sb.AppendLine("  "+R("en el segundo del toque",n1)+(a1.Count>0?", paga "+a1.Average().ToString("0.0",I)+"c":"")); sb.AppendLine("  "+R("al cerrar la vela (la regla de Zeta)",n2)+(a2.Count>0?", paga "+a2.Average().ToString("0.0",I)+"c":""));
    return sb.ToString(); } }
'@
$fs = @(Get-ChildItem (Join-Path $Reg 'logs') -Filter '*_zeta.csv' | Sort-Object Name | ForEach-Object FullName)
[Fv]::Correr($Entradas, $Kmin, $Velas, [string[]]$fs)
