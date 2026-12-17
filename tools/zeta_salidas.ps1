# zeta_salidas.ps1 - LAS SALIDAS DE ZETA, una sola cuenta para el estudio de 60 dias y para el interruptor (16/12). Plata de MENTIRA.
# Escritas ANTES de mirar resultados (16/12) y no se ajustan despues. Buscan separar la «perdida que iba ganando» de la «ganadora que sigue»:
#   aguanta  : hasta el cierre (para comparar).
#   +20c     : vende apenas el bid llega a entrada + 20c (hipotesis de Z cerebro con COMPRESION).
#   mitad    : DEVUELVE LA MITAD. Ya llego a +20c; si al cerrar un minuto el bid devolvio la mitad o mas de lo que iba ganando -> vende.
#              (la ganadora que sigue no devuelve; la que se da vuelta sale todavia en verde)
#   vela     : VELA EN CONTRA. Va ganando 10c o mas al cerrar un minuto y la vela de 1 min de BTC que cerro va en contra, con cuerpo de
#              la mitad o mas de lo que mide una vela normal (mediana de las 60 anteriores) -> vende.
#   final    : FINAL INDECISO. Al cerrar un minuto faltan 4 min o menos, va ganando 10c o mas, pero el bid todavia esta abajo de 80c -> vende.
# mitad, vela y final se miran una vez por minuto, al cerrar la vela, y venden al bid de ese momento. Comision exacta en las dos puntas.
$SALIDAS_Z = 'aguanta', '+20c', 'mitad', 'vela', 'final'
if (-not ('SalZ' -as [type])) { Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Linq;
public static class SalZ {
  public static double Com(double p){ return p<=0||p>=100?0:7*(p/100)*(1-p/100); }
  // Minuto i (0 = el de la entrada): ab = bid al empezar, mx = bid mas alto adentro, contra = la vela que cerro justo antes va en contra, falta = min al cierre.
  // margen: cuanto tiene que pasar el bid la meta para creer que se vendio (1 con datos por minuto, 0 con el libro por segundo).
  public static double[] Netos(double P, bool gana, double[] ab, double[] mx, bool[] contra, double[] falta, double margen){
    double ag=(gana?100:0)-P-Com(P); var r=new double[]{ag,ag,ag,ag,ag}; var ya=new bool[5]; double pico=0;
    for(int i=0;i<ab.Length;i++){
      if(i>0){ double b=ab[i]; if(b>=1&&b<=99){ double v=b-P-Com(P)-Com(b);
        if(!ya[2]&&pico>=P+20&&b<=P+(pico-P)/2){ya[2]=true;r[2]=v;}
        if(!ya[3]&&b>=P+10&&contra[i]){ya[3]=true;r[3]=v;}
        if(!ya[4]&&falta[i]<=4.01&&b>=P+10&&b<80){ya[4]=true;r[4]=v;} } }
      if(!ya[1]&&P+20<=99&&mx[i]>=P+20+margen){ya[1]=true;r[1]=20-Com(P)-Com(P+20);}
      if(mx[i]>pico)pico=mx[i]; }
    return r; }
  // P(media > 0) remuestreando DIAS enteros (los casos de un mismo dia se parecen). n y s = casos y suma por dia.
  public static double Suerte(int[] n, double[] s, int veces){ var g=new Random(7); int D=n.Length, ok=0; if(D<3)return 0; for(int v=0;v<veces;v++){ double t=0; for(int j=0;j<D;j++)t+=s[g.Next(D)]; if(t>0)ok++; } return (double)ok/veces; }
}
'@ }
