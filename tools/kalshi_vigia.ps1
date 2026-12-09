# kalshi_vigia.ps1
# Vigila un mercado de 15 min de Kalshi y TERMINA apenas pasa algo que vale la pena avisar.
# Pensado para correr en segundo plano: cuando termina, Claude lee la alerta y avisa a Zalo.
# Solo lee datos publicos. No opera.
#
# Alertas:
#   - El precio (ajustado al indice de Kalshi) cruza el objetivo
#   - El colchon real cruza 0.55 / 0.45 y se sostiene dos lecturas
#   - Volumen de un minuto 10 veces mayor que lo normal (compra/venta gigante)
#   - BTC se mueve mas de 0.2% en un minuto
#   - El precio se ACERCA al objetivo (+-0.15%) con mas de 5 min: direccion de BTC en ~3 min
#   - Faltan 2 minutos para el cierre (ultimo resumen)
#
# Uso: powershell -File tools\kalshi_vigia.ps1 [-Moneda NEAR] [-Segundos 15] [-MaxMinutos 14]

param(
    [string]$Moneda = "NEAR",
    [int]$Segundos = 5,
    [int]$MaxMinutos = 14,
    [switch]$Continuo,  # no se apaga en cada alerta ni al cambiar de ventana; avisa en pantalla
    [switch]$SoloTren,  # solo notifica (pantalla/celular) las alertas de TREN; el resto queda en el registro
    [switch]$DejarDormir  # (2/12) no pide que la PC siga despierta: lo usan los vigias automaticos (tools\vigias_auto.ps1)
)
# Modo continuo: pedirle a Windows que NO se duerma mientras el vigia corre (la pantalla si puede apagarse).
# No cambia ninguna configuracion: el pedido se termina solo cuando el vigia se cierra. Cerrar la tapa igual duerme.
if ($Continuo -and -not $DejarDormir) {
    try {
        Add-Type -Name Energia -Namespace Vigia -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
        [Vigia.Energia]::SetThreadExecutionState([uint32]"0x80000001") | Out-Null   # ES_CONTINUOUS | ES_SYSTEM_REQUIRED
        Write-Output "PC sin suspension mientras corre el vigia."
    } catch { Write-Output "No se pudo pedir que la PC no se duerma." }
}
$script:ultAviso = @{}
$script:pendBTC = $null
# PROBABILIDAD MEDIDA (pedido de Zalo, 29/11): tabla armada con 60 dias de historia por tools\kalshi_probabilidad.ps1.
# Celdas por firmeza (Z = distancia / (volatilidad * raiz(min que faltan))) y minutos que faltan. La tendencia y BTC
# se midieron y NO mejoraban la chance (validado en 15 dias que la tabla no vio), por eso se usa solo Z y tiempo.
$script:tablaProb = @{}
try {
    $tpf = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\tabla_prob_$($Moneda.ToLower()).csv"
    foreach ($r in (Import-Csv $tpf)) { if ($r.s -eq '*') { $script:tablaProb["$($r.z),$($r.t)"] = @(([double]$r.gana / [double]$r.n), [int]$r.n) } }
} catch { }
$script:probAvisada = $null
$avisadaNueva = $true

$ErrorActionPreference = "Stop"
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$Moneda = $Moneda.ToUpper()
$kalshi = "https://api.elections.kalshi.com/trade-api/v2"
$h = @{ "User-Agent" = "vigia-script" }
$log = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\vigia_$($Moneda.ToLower())_log.csv"
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null

function F([double]$x, [string]$fmt) { $x.ToString($fmt, $inv) }
# 9/12: Coinbase SIN start/end devuelve una copia cacheada de 3-5 min de atraso; siempre pedir las velas con start/end (UTC).
function Url-Velas([string]$prod, [int]$g) { $f = [DateTimeOffset]::UtcNow; "https://api.exchange.coinbase.com/products/$prod/candles?granularity=$g&start=$($f.AddSeconds(-$g * 290).ToString('yyyy-MM-ddTHH:mm:ssZ', $inv))&end=$($f.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv))" }
function Pct([double]$x) { ($(if ($x -ge 0) { "+" } else { "" })) + (F $x "0.000") + "%" }
function Hora { (Get-Date).ToString("h:mm:ss tt", $inv) }

function Get-Mercado {
    $r = Invoke-RestMethod "$kalshi/markets?series_ticker=KX$($Moneda)15M&status=open&limit=5" -Headers $h
    $r.markets | Sort-Object { [datetime]$_.close_time } | Select-Object -First 1
}

function Get-Desfase {
    try {
        $r = Invoke-RestMethod "$kalshi/markets?series_ticker=KX$($Moneda)15M&status=settled&limit=1" -Headers $h
        $s = $r.markets[0]
        $fin = ([datetime]$s.close_time).ToUniversalTime(); $ini = $fin.AddSeconds(-60)
        $u = "https://api.exchange.coinbase.com/products/$Moneda-USD/candles?granularity=60&start=$($ini.ToString('yyyy-MM-ddTHH:mm:ssZ'))&end=$($fin.ToString('yyyy-MM-ddTHH:mm:ssZ'))"
        $v = Invoke-RestMethod $u -Headers $h
        $vela = $v | Where-Object { [double]$_[0] -eq ([DateTimeOffset]$ini).ToUnixTimeSeconds() } | Select-Object -First 1
        if (-not $vela) { $vela = $v[-1] }
        $cb = ([double]$vela[3] + [double]$vela[4]) / 2
        return ([double]::Parse($s.expiration_value, $inv) - $cb) / $cb
    } catch { return 0.001 }
}

# INDICE DE KALSHI EN VIVO (30/11): Kalshi publica cada segundo su indice (CF Benchmarks) en un archivo publico.
# Resuelve con la serie "timeseries_adjusted": verificado el 30/11 7:15 PM, el promedio del minuto antes de abrir
# dio el objetivo exacto (BTC 60249.68 vs 60249.97; NEAR 3.3000 vs 3.2990). Devuelve $null si falla o esta viejo.
function Get-IndiceKalshi([string]$sym) {
    try {
        $j = Invoke-RestMethod "https://kalshi-public-docs.s3.amazonaws.com/external/crypto/$($sym.ToLower())_history.json" -TimeoutSec 4
        $edadI = ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - [long]$j.maturity_ts_ms) / 1000
        if ($edadI -gt 15 -or $j.timeseries.Count -eq 0) { return $null }
        # 30/11 7:20 PM: el "NOW" de la pagina de Kalshi = "timeseries" = promedio de los ultimos 60 s de la serie
        # ajustada (comprobado 6 veces seguidas, igual al 0.0001). Es lo que Zalo ve y lo que paga si cerrara ahora.
        [double]$j.timeseries[-1]
    } catch { $null }
}

function Get-PrecioMulti([string]$sym) {
    # Mediana de varias exchanges (el indice de Kalshi mezcla varias). Coinbase sola se congela con poco volumen.
    $l = @()
    try { $l += [double]::Parse((Invoke-RestMethod "https://api.exchange.coinbase.com/products/$sym-USD/ticker" -Headers $h -TimeoutSec 4).price, $inv) } catch { }
    try { $l += [double]::Parse((Invoke-RestMethod "https://api.kraken.com/0/public/Ticker?pair=$($sym)USD" -Headers $h -TimeoutSec 4).result.PSObject.Properties.Value.c[0], $inv) } catch { }
    try { $l += [double]::Parse((Invoke-RestMethod "https://www.bitstamp.net/api/v2/ticker/$($sym.ToLower())usd/" -Headers $h -TimeoutSec 4).last, $inv) } catch { }
    try { $l += [double]::Parse((Invoke-RestMethod "https://api.binance.us/api/v3/ticker/price?symbol=$($sym)USDT" -Headers $h -TimeoutSec 4).price, $inv) } catch { }
    $o = $l | Sort-Object
    if ($o.Count -eq 0) { throw "sin precio" }
    if ($o.Count % 2) { $o[[int](($o.Count - 1) / 2)] } else { ($o[$o.Count / 2 - 1] + $o[$o.Count / 2]) / 2 }
}

function Show-Aviso([string]$texto) {
    # 29/11 (pedido de Zalo): PC y celular avisan SOLO lo importante. Los demas avisos se apilaban en la pantalla
    # (son tipo "recordatorio": quedan fijos hasta cerrarlos) y tapaban lo que pasaba en tiempo real.
    # El resto sigue quedando en el registro del vigia.
    # 29/11 (2do pedido): solo MAXIMA importancia = TREN FUERTE, CASH OUT (de un tren fuerte) y BUENA OPORTUNIDAD.
    # 29/11 (3er pedido): vuelve el CRUCE del objetivo ("ahora gana el Up/Down"): Zalo quiere enterarse de cada cambio de lado.
    if ($texto -notmatch 'TREN FUERTE|CASH OUT|BUENA OPORTUNIDAD|ALTA PROBABILIDAD|NEAR REACCIONO|AL CONTRARIO|cruzo el objetivo|ESTA DECIDIDO|BTC DRASTICO') { return }
    # MODO SILENCIO (2/12): si existe registros\.silencio, el vigia junta datos (registro y practica) pero no avisa
    # ni en la PC ni en el celular. Lo crea tools\vigias_auto.ps1 al iniciar sesion; «avisos» lo borra.
    $regA = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
    if (Test-Path (Join-Path $regA ".silencio")) { return }
    # 6/12 (pedido de Zalo): NEAR sin avisos de ningun tipo (ni PC ni celular). Todo sigue en el registro y la practica.
    if ($Moneda -eq 'NEAR') { return }
    # SOLO LO PROBADO (3/12, pedido de Zalo: "mandame lo que realmente sirva"): PC y celular avisan solo si la regla de
    # este aviso esta PROBADA en esta moneda (100+ compras y gana con comision aun con el margen de la suerte; lo calcula
    # kalshi_practica.ps1 en practica_stats.csv). CASH OUT igual. Lo que no es una regla medida (AL CONTRARIO, BTC
    # DRASTICO...) ya no avisa. Todo sigue en el registro y en el «panel». registros\.avisos_todos = modo viejo (todo).
    $rk = $script:reglaAviso; $script:reglaAviso = $null
    if (-not (Test-Path (Join-Path $regA ".avisos_todos"))) {
        if (-not $rk) { return }
        $e = $script:stats["$Moneda|$rk"]
        if (-not $e -or $e.estado -ne 'PROBADA') { return }
    }
    # 29/11 (pedido de Zalo): TREN FUERTE y BUENA OPORTUNIDAD avisan UNA sola vez por ventana y por lado,
    # aunque salten los dos o el tren se repita (el resto queda en el registro).
    if ($texto -match 'TREN FUERTE|BUENA OPORTUNIDAD' -and $texto -match '(?:SUBETE AL TREN DE|BUENA OPORTUNIDAD en) \w+: (Up|Down)') {
        if (-not $script:yaAvisado) { $script:yaAvisado = @{} }
        $claveV = "$($script:ticker)-$($matches[1])"
        if ($script:yaAvisado.ContainsKey($claveV)) { return }
        $script:yaAvisado[$claveV] = $true
    }
    # Notificacion de Windows al instante (no depende de que Claude responda)
    # Notificacion "toast" de Windows (la de la esquina, con sonido). Probada el 28/11.
    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
        $seguro = [System.Security.SecurityElement]::Escape($texto)
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml("<toast scenario=`"reminder`"><visual><binding template=`"ToastGeneric`"><text>Kalshi $Moneda</text><text>$seguro</text></binding></visual><audio src=`"ms-winsoundevent:Notification.Looping.Alarm`" loop=`"false`"/></toast>")
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show([Windows.UI.Notifications.ToastNotification]::new($xml))
    } catch { try { [console]::Beep(1200, 400) } catch { } }
    # Aviso al celular por ntfy (29/11): canal secreto guardado en registros\.ntfy_topic. Solo viaja el texto de la alerta.
    try {
        $tf = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\.ntfy_topic"
        # 29/11 (pedido de Zalo): al celular SOLO lo importante (ntfy gratis = 250 por dia y se gastaban ~4 por minuto).
        # El resto sigue saliendo en la pantalla de la PC y en el registro.
        $alCelular = $true   # el filtro de importancia ya se hizo al principio de Show-Aviso
        if ($alCelular -and (Test-Path $tf)) {
            $topic = (Get-Content $tf -Raw).Trim()
            $cuerpo = [System.Text.Encoding]::UTF8.GetBytes($texto)
            $prio = if ($texto -match 'TREN DE|BUENA OPORTUNIDAD|CASH OUT|ALTA PROBABILIDAD') { "urgent" } else { "high" }
            $tag = if ($texto -match 'CASH OUT') { "warning" } elseif ($texto -match 'ALTA PROBABILIDAD') { "dart" } elseif ($texto -match 'TREN DE') { "steam_locomotive" } else { "rotating_light" }
            Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic" -Body $cuerpo -TimeoutSec 5 -Headers @{ "Title" = "Kalshi $Moneda"; "Priority" = $prio; "Tags" = $tag } | Out-Null
        }
    } catch { }
}

# TIEMPO HASTA EL OBJETIVO (idea de Zalo, 29/11): la distancia al objetivo se traduce en segundos.
# Puntos: NEAR 1 punto = 0.0001 / BTC 1 punto = 1 dolar. Medido en los registros del vigia (26-29/11): cuanto tarda
# el precio en recorrer X puntos en el caso RAPIDO (1 de cada 4 veces es asi o mas rapido).
#   NEAR: 10 pts 15 s | 20 pts 30 s | 40 pts 63 s | 80 pts 128 s | 160 pts 247 s
#   BTC:  10 pts  8 s | 20 pts 16 s | 40 pts 43 s | 80 pts 105 s | 160 pts 197 s
# Si ese tiempo es MAYOR que lo que queda de ventana, el lado que va perdiendo ya no alcanza a dar vuelta.
$script:velPts = if ($Moneda -eq "BTC") { @(0, 10, 20, 40, 80, 160) } else { @(0, 10, 20, 40, 80, 160) }
$script:velSeg = if ($Moneda -eq "BTC") { @(0, 8, 16, 43, 105, 197) } else { @(0, 15, 30, 63, 128, 247) }
$script:unidadPts = if ($Moneda -eq "BTC") { 1.0 } else { 0.0001 }
function Seg-Al-Objetivo([double]$pts) {
    $P = $script:velPts; $S = $script:velSeg
    if ($pts -ge $P[-1]) { return $S[-1] * [Math]::Pow($pts / $P[-1], 1.5) }
    for ($i = 1; $i -lt $P.Count; $i++) { if ($pts -le $P[$i]) { return $S[$i - 1] + ($S[$i] - $S[$i - 1]) * ($pts - $P[$i - 1]) / ($P[$i] - $P[$i - 1]) } }
    $S[-1]
}

# CHANCE DE VOLTEAR (30/11, despues de que NEAR remonto 76 pts en ~100 s y el vigia habia dicho "no alcanza"):
# en vez de la tabla fija, se usa la velocidad ACTUAL: sigma = la mayor entre la volatilidad de los ultimos 15 y 60 min.
#   chance de llegar al objetivo = 2 * (1 - Phi( distancia / (sigma * raiz(segundos que quedan)) ))
# Medido en 60 dias (minutos 8-14 de cada ventana): con chance < 2% se dio vuelta 0.2% (NEAR) / 0.2% (BTC);
# la tabla vieja decia "no alcanza" y se daba vuelta 2.7% en NEAR (1 de cada 37).
$script:sigmaS = 0
function Phi([double]$x) { $t = 1 / (1 + 0.2316419 * [Math]::Abs($x)); $d = 0.3989423 * [Math]::Exp(-$x * $x / 2); $p = $d * $t * (0.3193815 + $t * (-0.3565638 + $t * (1.781478 + $t * (-1.821256 + $t * 1.330274)))); if ($x -ge 0) { 1 - $p } else { $p } }
function Chance-Voltear([double]$pK, [double]$obj, [double]$segRest) {
    # devuelve % (0-100); -1 si todavia no hay volatilidad medida
    if ($script:sigmaS -le 0 -or $obj -le 0) { return -1 }
    if ($segRest -le 1) { return 0 }
    $d = [Math]::Abs($pK - $obj) / $obj * 100
    [Math]::Min(100, 200 * (1 - (Phi ($d / ($script:sigmaS * [Math]::Sqrt($segRest))))))
}

function Get-Precio([string]$sym) {
    $t = Invoke-RestMethod "https://api.exchange.coinbase.com/products/$sym-USD/ticker" -Headers $h
    [double]::Parse($t.price, $inv)
}

# BOT DE PRACTICA (1/12): anota 1 contrato de mentira por ventana, regla y lado, al precio de compra real.
$script:practicaHecha = @{}
function Anotar-Practica([string]$tk, [string]$regla, [string]$ladoP, [double]$precio, [double]$minRest) {
    $sMn = $script:sombraMin; $sMx = $script:sombraMax; $script:sombraMin = $null; $script:sombraMax = $null   # SOMBRA LIBRO: limites de esta regla
    try {
        $clave = "$tk|$regla|$ladoP"
        # Solo precios que se pueden comprar de verdad (1c a 99c); 0c / 100c = lado ya muerto, no es una apuesta
        if ($script:practicaHecha.ContainsKey($clave) -or $precio -lt 1 -or $precio -gt 99) { return }
        # CONFIANZA (6/12, OK de Zalo): cuantas OTRAS reglas ya compraron el mismo lado en esta ventana + 1 si cuesta <=60c
        # (tope 2). Se anota aparte en practica_confianza.csv; kalshi_practica compara «siempre 1 contrato» con 1/2/3.
        $otras = @($script:practicaHecha.Keys | Where-Object { $_ -like "$tk|*|$ladoP" }).Count
        $pts = [Math]::Min(2, $otras + $(if ($precio -le 60) { 1 } else { 0 }))
        $script:practicaHecha[$clave] = 1
        $fCf = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_confianza.csv"
        if (-not (Test-Path $fCf)) { Add-Content $fCf "hora,moneda,ticker,regla,lado,puntos" -Encoding UTF8 }
        Add-Content $fCf ("{0},{1},{2},{3},{4},{5}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $Moneda, $tk, $regla, $ladoP, $pts) -Encoding UTF8
        $fP = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_compras.csv"
        if (-not (Test-Path $fP)) { Add-Content $fP "hora,moneda,ticker,regla,lado,precio_c,min_rest" -Encoding UTF8 }
        Add-Content $fP ("{0},{1},{2},{3},{4},{5},{6}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $Moneda, $tk, $regla, $ladoP, (F $precio '0.0'), (F $minRest '0.0')) -Encoding UTF8
    } catch { return }
    Realista-Comprar $tk $regla $ladoP $precio $minRest
    Sombra-Libro $tk $regla $ladoP $precio $sMn $sMx
}

# SOMBRA LIBRO (6/12, OK de Zalo: «Yes, test it»; plata de mentira). El ask de /markets llega viejo; aca se mide que
# pasaria decidiendo con el libro FRESCO (/orderbook), SIN cambiar compras, banca, avisos ni la decision en vivo.
# Para cada senal de BTC (PROBADA + ADELANTO 0.08/0.12, las mismas de Zeta REALISTA) y de ADELANTO NEAR 0.05 anota el
# precio real del libro, si la regla seguiria disparando con ese precio (rango de precio de la regla y su ventaja:
# $script:sombraMin/Max los deja cada regla antes de anotar) y, al cierre, el resultado (lo calcula kalshi_realista.ps1).
# Solo pide el libro cuando hay senal; en BTC reusa el que acaba de leer Zeta REALISTA (no cambia su atraso).
$script:sombraMin = $null; $script:sombraMax = $null; $script:ultLibro = $null
function Sombra-Libro([string]$tk, [string]$regla, [string]$lado, [double]$askSenal, $mn, $mx) {
    if ($Moneda -eq 'BTC') {
        $e = $script:stats["BTC|$regla"]
        if (-not (($e -and $e.estado -eq 'PROBADA') -or $regla -in 'ADELANTO 0.08', 'ADELANTO 0.12')) { return }
    } elseif ($regla -ne 'ADELANTO NEAR 0.05') { return }
    try {
        $tS = if ($script:tMercado) { $script:tMercado } else { Get-Date }
        $u = $script:ultLibro
        if ($u -and $u.Tk -eq $tk -and ((Get-Date) - $u.T).TotalSeconds -le 2) { $ob = $u.Ob; $tL = $u.T }
        else { $t0 = Get-Date; $ob = (Invoke-RestMethod "$kalshi/markets/$tk/orderbook?depth=10" -Headers $h -TimeoutSec 4).orderbook_fp; $tL = $t0.AddSeconds(((Get-Date) - $t0).TotalSeconds / 2) }
        $mejor = { param($l) $v = @(@($l) | Where-Object { $_ } | ForEach-Object { [double]::Parse($_[0], $inv) * 100 }); if ($v.Count) { ($v | Measure-Object -Maximum).Maximum } else { -1 } }
        $bidY = & $mejor $ob.yes_dollars; $bidN = & $mejor $ob.no_dollars
        # ask de un lado = 100 - mejor bid del otro lado; bid de un lado = su mejor bid
        $askL = if ($lado -eq 'Up') { if ($bidN -ge 0) { 100 - $bidN } else { -1 } } else { if ($bidY -ge 0) { 100 - $bidY } else { -1 } }
        $bidL = if ($lado -eq 'Up') { $bidY } else { $bidN }
        if ($null -eq $mn) { $mn = 1 }; if ($null -eq $mx) { $mx = 99 }
        $sigue = if ($askL -ge $mn -and $askL -le $mx -and $askL -gt 0) { 'si' } else { 'no' }
        $fSo = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\sombra_libro.csv"
        if (-not (Test-Path $fSo)) { Add-Content $fSo "hora,moneda,ticker,regla,lado,ask_senal_c,ask_libro_c,bid_libro_c,min_c,max_c,sigue,seg_libro" -Encoding UTF8 }
        Add-Content $fSo ((@($tS.ToString('yyyy-MM-dd HH:mm:ss', $inv), $Moneda, $tk, $regla, $lado, (F $askSenal '0.0'), (F $askL '0.0'), (F $bidL '0.0'), (F $mn '0.0'), (F $mx '0.0'), $sigue, (F ($tL - $tS).TotalSeconds '0.00'))) -join ',') -Encoding UTF8
        Write-Output "  [sombra] $regla $lado`: senal $(F $askSenal '0')c, libro $(F $askL '0')c -> $(if ($sigue -eq 'si') { 'seguiria' } else { 'NO seguiria' }) (limite $(F $mn '0')-$(F $mx '0')c)"
    } catch { Write-Output "  [sombra] error: $($_.Exception.Message)" }
}

# MODO REALISTA (6/12, OK de Zalo; plata de MENTIRA, NUNCA manda una orden ni toca una cuenta). Solo BTC, solo las reglas
# PROBADAS (practica_stats.csv) + ADELANTO 0.08/0.12. Simula una orden real en una banca aparte de $40:
#  1) ATRASO: la compra se hace con el libro de ordenes leido DESPUES de decidir (lectura del mercado + decision + envio).
#     atraso = mitad del pedido del libro - mitad del pedido del mercado que dio la senal (medido en cada compra).
#  2) PROFUNDIDAD: compra al ask solo lo que hay a ese precio; lo que falta va al nivel siguiente, hasta el TOPE
#     (ask de la senal + 2c, como una orden limite). Pasado el tope no se llena.
#  3) COMISION real de Kalshi por orden: 7% x C x P x (1-P), para arriba al centavo (con 1 contrato = Comision de practica).
#  4) TAMANO: 1 contrato paga $1. Hasta $3 por compra (con comision) y nunca mas que la banca libre.
#  Se aguanta al cierre (paga $1 por contrato si gana; al cierre no hay comision). Registro: practica_realista.csv.
#  Resumen: tools\kalshi_realista.ps1.
$script:realBancaIni = 40.0; $script:realTope = 3.0; $script:realTol = 2.0
$script:realRes = @{}; $script:realResT = @{}; $script:tMercado = $null
function Comision-Orden([double]$pc, [int]$cant) { if ($pc -le 0 -or $pc -ge 100 -or $cant -le 0) { return 0 }; $q = $pc / 100; [Math]::Ceiling(7 * $cant * $q * (1 - $q) - 1e-9) / 100 }
function Resultado-Real([string]$tk) {
    if ($script:realRes.ContainsKey($tk)) { return $script:realRes[$tk] }
    $fR = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_resultados.csv"
    if (Test-Path $fR) { foreach ($r in (Import-Csv $fR)) { if ($r.result -in 'yes', 'no') { $script:realRes[$r.ticker] = $r.result } } }
    if ($script:realRes.ContainsKey($tk)) { return $script:realRes[$tk] }
    if ($script:realResT.ContainsKey($tk) -and ((Get-Date) - $script:realResT[$tk]).TotalSeconds -lt 60) { return $null }
    $script:realResT[$tk] = Get-Date
    try { $mk = (Invoke-RestMethod "$kalshi/markets/$tk" -Headers $h -TimeoutSec 4).market; if ($mk.result -in 'yes', 'no') { $script:realRes[$tk] = $mk.result; return $mk.result } } catch { }
    $null
}
function Banca-Realista {
    # banca libre = $40 - lo pagado (compra + comision) + $1 por contrato de las que ya ganaron. Las abiertas quedan pagadas.
    $b = $script:realBancaIni
    $fRe = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_realista.csv"
    if (Test-Path $fRe) {
        foreach ($r in (Import-Csv $fRe)) {
            $c = [int]$r.contratos; if ($c -le 0) { continue }
            $b -= [double]::Parse($r.costo_usd, $inv) + [double]::Parse($r.comision_usd, $inv)
            $rs = Resultado-Real $r.ticker
            if ($rs -and (($rs -eq 'yes') -eq ($r.lado -eq 'Up'))) { $b += $c }
        }
    }
    $b
}
# AVISOS DE ZETA REALISTA AL CELULAR (6/12, pedido explicito de Zalo; el bot se llama «Zeta»): NADA al comprar; solo al
# cerrar la ventana: gano/perdio $ y la banca despues, 1 aviso por ventana con el total. Van aparte de «solo reglas PROBADAS» y de registros\.silencio.
# Las «no llenadas» no avisan. Los cierres ya avisados quedan en practica_realista_cierres.csv (asi no se repiten entre corridas).
function Celular-Realista([string]$texto) {
    Write-Output "  [realista] celular: $texto"
    try {
        $tf = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\.ntfy_topic"
        if (-not (Test-Path $tf)) { return }
        $topic = (Get-Content $tf -Raw).Trim()
        Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic" -Body ([System.Text.Encoding]::UTF8.GetBytes($texto)) -TimeoutSec 5 -Headers @{ "Title" = "Zeta REALISTA (BTC)"; "Priority" = "default"; "Tags" = "moneybag" } | Out-Null
    } catch { }
}
$script:realAbiertas = New-Object System.Collections.Generic.List[object]; $script:realRevT = [datetime]::MinValue
function Cargar-Realista {
    # al arrancar: compras realistas de las ultimas 48 h que todavia no avisaron su cierre
    if ($Moneda -ne 'BTC') { return }
    try {
        $regD = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
        $fRe = Join-Path $regD "practica_realista.csv"; $fCi = Join-Path $regD "practica_realista_cierres.csv"
        if (-not (Test-Path $fRe)) { return }
        $hechas = @{}; if (Test-Path $fCi) { foreach ($r in (Import-Csv $fCi)) { $hechas[$r.clave] = 1 } }
        foreach ($r in (Import-Csv $fRe)) {
            $c = [int]$r.contratos; $cl = "$($r.hora_senal)|$($r.ticker)|$($r.regla)|$($r.lado)"
            if ($c -le 0 -or $hechas.ContainsKey($cl)) { continue }
            if (((Get-Date) - [datetime]::ParseExact($r.hora_senal, 'yyyy-MM-dd HH:mm:ss', $inv)).TotalHours -gt 48) { continue }
            $script:realAbiertas.Add([pscustomobject]@{ Clave = $cl; Ticker = $r.ticker; Regla = $r.regla; Lado = $r.lado; Cant = $c
                Pagado = [double]::Parse($r.costo_usd, $inv) + [double]::Parse($r.comision_usd, $inv) })
        }
    } catch { }
}
function Revisar-Realista([string]$tkActual) {
    # cada 30 s: si cerro la ventana de compras abiertas y ya hay resultado oficial, 1 aviso POR VENTANA (total y banca)
    if ($script:realAbiertas.Count -eq 0 -or ((Get-Date) - $script:realRevT).TotalSeconds -lt 30) { return }
    $script:realRevT = Get-Date
    foreach ($g in @($script:realAbiertas | Where-Object { $_.Ticker -ne $tkActual } | Group-Object Ticker)) {
        try {
            $rs = Resultado-Real $g.Name
            if (-not $rs) { continue }
            # banca despues = $40 + lo ganado/perdido de todas las compras ya resueltas (las abiertas no cuentan todavia)
            $bt = $script:realBancaIni
            foreach ($r in (Import-Csv (Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_realista.csv"))) {
                $c = [int]$r.contratos; if ($c -le 0) { continue }
                $rr = Resultado-Real $r.ticker; if (-not $rr) { continue }
                $bt += $(if (($rr -eq 'yes') -eq ($r.lado -eq 'Up')) { $c } else { 0 }) - [double]::Parse($r.costo_usd, $inv) - [double]::Parse($r.comision_usd, $inv)
            }
            $fCi = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_realista_cierres.csv"
            if (-not (Test-Path $fCi)) { Add-Content $fCi "clave,resultado,neto_usd,banca_usd" -Encoding UTF8 }
            $tot = 0.0; $partes = @()
            foreach ($a in $g.Group) {
                $neto = $(if (($rs -eq 'yes') -eq ($a.Lado -eq 'Up')) { $a.Cant } else { 0 }) - $a.Pagado
                $tot += $neto; $partes += "$($a.Regla) $($a.Lado.ToUpper())"
                Add-Content $fCi ("{0},{1},{2},{3}" -f $a.Clave, $rs, (F $neto '0.00'), (F $bt '0.00')) -Encoding UTF8
                $script:realAbiertas.Remove($a) | Out-Null
            }
            $pt = " $([char]0x00B7) "
            $ic = if ($tot -ge 0) { [char]::ConvertFromUtf32(0x2705) } else { [char]::ConvertFromUtf32(0x274C) }
            $que = if ($g.Count -eq 1) { $partes[0] -replace ' (UP|DOWN)$', "$pt`$1" } else { "$($g.Count) compras ($($partes -join ', '))" }
            Celular-Realista ("{0} Zeta{1}{2}{1}{3}{4}{1}banca `${5}" -f $ic, $pt, $que, $(if ($tot -ge 0) { '+$' } else { '-$' }), (F ([Math]::Abs($tot)) '0.00'), (F $bt '0.00'))
        } catch { }
    }
}
function Realista-Comprar([string]$tk, [string]$regla, [string]$lado, [double]$askSenal, [double]$minRest) {
    return   # 7/12: Zeta REALISTA quedo en $0 y la reemplaza la Zeta definitiva (tools\zeta.ps1, $50 de mentira). SOMBRA LIBRO sigue.
    if ($Moneda -ne 'BTC') { return }
    $e = $script:stats["BTC|$regla"]
    if (-not (($e -and $e.estado -eq 'PROBADA') -or $regla -in 'ADELANTO 0.08', 'ADELANTO 0.12')) { return }
    try {
        $tDec = Get-Date
        $tSen = if ($script:tMercado) { $script:tMercado } else { $tDec }
        $t0 = Get-Date
        $ob = (Invoke-RestMethod "$kalshi/markets/$tk/orderbook?depth=10" -Headers $h -TimeoutSec 4).orderbook_fp
        $rtt = ((Get-Date) - $t0).TotalSeconds
        $tLib = $t0.AddSeconds($rtt / 2)
        $script:ultLibro = [pscustomobject]@{ Tk = $tk; T = $tLib; Ob = $ob }   # SOMBRA LIBRO lo reusa
        # Comprar Up = tomar a los que compran Down (precio Up = 100 - bid del Down); comprar Down, al reves
        $contra = if ($lado -eq 'Up') { $ob.no_dollars } else { $ob.yes_dollars }
        $niv = @(@($contra) | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ P = [Math]::Round(100 - [double]::Parse($_[0], $inv) * 100, 1); Q = [Math]::Floor([double]::Parse($_[1], $inv)) } } | Where-Object { $_.Q -ge 1 } | Sort-Object P)
        $tope = [Math]::Min(98, $askSenal + $script:realTol)
        $askD = if ($niv.Count) { $niv[0].P } else { -1 }
        $banca = Banca-Realista
        $presup = [Math]::Min($script:realTope, $banca)
        $cant = 0; $costo = 0.0; $com = 0.0
        foreach ($nv in $niv) {
            if ($nv.P -gt $tope) { break }
            $k = 0
            while ($k -lt $nv.Q) {
                $k1 = $k + 1
                if ($costo + $com + $k1 * $nv.P / 100 + (Comision-Orden $nv.P $k1) -gt $presup + 1e-9) { break }
                $k = $k1
            }
            if ($k -gt 0) { $cant += $k; $costo += $k * $nv.P / 100; $com += Comision-Orden $nv.P $k }
            if ($k -lt $nv.Q) { break }   # se acabo la plata de esta compra
        }
        # cuantos habria comprado si el libro tuviera todo al mejor ask (para saber si fue parcial por profundidad)
        $quiere = 0
        if ($askD -gt 0 -and $askD -le $tope) { while ((($quiere + 1) * $askD / 100 + (Comision-Orden $askD ($quiere + 1))) -le $presup + 1e-9) { $quiere++ } }
        $estado = 'llenada'; $motivo = ''
        if ($cant -eq 0) {
            $estado = 'no llenada'
            $motivo = if ($askD -lt 0) { 'libro vacio de ese lado' }
                elseif ($askD -gt $tope) { "en el atraso el precio paso el tope: ask $(F $askD '0')c > tope $(F $tope '0')c" }
                else { "banca sin plata: `$$(F $banca '0.00')" }
        } elseif ($cant -lt $quiere) { $estado = 'parcial'; $motivo = "solo habia $cant contratos hasta el tope ($(F $tope '0')c)" }
        $fRe = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_realista.csv"
        if (-not (Test-Path $fRe)) { Add-Content $fRe "hora_senal,hora_orden,ticker,regla,lado,ask_senal_c,ask_despues_c,tope_c,contratos,precio_prom_c,costo_usd,comision_usd,atraso_s,lectura_s,envio_s,banca_antes,estado,motivo,min_rest" -Encoding UTF8 }
        $pp = if ($cant) { $costo * 100 / $cant } else { 0 }
        Add-Content $fRe ((@($tSen.ToString('yyyy-MM-dd HH:mm:ss', $inv), $tLib.ToString('yyyy-MM-dd HH:mm:ss', $inv), $tk, $regla, $lado, (F $askSenal '0.0'), (F $askD '0.0'), (F $tope '0.0'), $cant, (F $pp '0.00'),
                (F $costo '0.00'), (F $com '0.00'), (F ($tLib - $tSen).TotalSeconds '0.00'), (F ($tDec - $tSen).TotalSeconds '0.00'), (F ($rtt / 2) '0.00'), (F $banca '0.00'), $estado, "`"$motivo`"", (F $minRest '0.0'))) -join ',') -Encoding UTF8
        Write-Output "  [realista] $regla $lado`: senal $(F $askSenal '0')c -> $estado $cant x $(F $pp '0.0')c (atraso $(F ($tLib - $tSen).TotalSeconds '0.0') s, banca `$$(F $banca '0.00'))$(if ($motivo) { " - $motivo" })"
        if ($cant -gt 0) {
            $script:realAbiertas.Add([pscustomobject]@{ Clave = "$($tSen.ToString('yyyy-MM-dd HH:mm:ss', $inv))|$tk|$regla|$lado"; Ticker = $tk; Regla = $regla; Lado = $lado; Cant = $cant; Pagado = $costo + $com })
        }
    } catch { Write-Output "  [realista] error: $($_.Exception.Message)" }
}

# % MEDIDO EN CADA AVISO (2/12, pedido de Zalo): tools\kalshi_practica.ps1 guarda registros\practica_stats.csv
# (por moneda y regla: veces, gano, precio promedio, neto CON comision). El vigia lo lee y lo suma al aviso.
# Cada minuto mira si el archivo cambio; si tiene mas de 15 min, lanza el resumen escondido para actualizarlo
# (con un candado de 5 min para que los dos vigias no lo lancen a la vez).
$script:stats = @{}; $script:statsMod = [datetime]::MinValue; $script:statsRev = [datetime]::MinValue
function Revisar-Stats {
    if (((Get-Date) - $script:statsRev).TotalSeconds -lt 60) { return }
    $script:statsRev = Get-Date
    try {
        $regD = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
        $fSt = Join-Path $regD "practica_stats.csv"
        $mod = if (Test-Path $fSt) { (Get-Item $fSt).LastWriteTime } else { [datetime]::MinValue }
        if ($mod -ne $script:statsMod -and (Test-Path $fSt)) {
            $nuevo = @{}
            foreach ($r in (Import-Csv $fSt)) { $nuevo["$($r.moneda)|$($r.regla)"] = $r }
            $script:stats = $nuevo; $script:statsMod = $mod
        }
        $lock = Join-Path $regD ".stats_lock"
        $lockViejo = -not (Test-Path $lock) -or ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -gt 5
        if (((Get-Date) - $mod).TotalMinutes -gt 15 -and $lockViejo) {
            Set-Content $lock (Get-Date).ToString('s') -Encoding ASCII
            Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'kalshi_practica.ps1')`"" | Out-Null
        }
    } catch { }
}
function Texto-Stats([string]$regla) {
    $r = $script:stats["$Moneda|$regla"]
    if (-not $r) { return "$([char]::ConvertFromUtf32(0x1F4CA)) $regla`: todavia sin datos medidos" }
    $n = [int]$r.n; $neto = [double]::Parse($r.neto_c, $inv)
    $plataS = "{0}`${1}" -f $(if ($neto -ge 0) { '+' } else { '-' }), [Math]::Abs($neto).ToString('0.00', $inv)
    $pocos = if ($r.estado -eq 'PROBADA') { " - PROBADA" } elseif ($n -lt 100) { " (pocos datos: $n de 100)" } else { "" }
    if ($regla -like 'CASH OUT*') {
        return "$([char]::ConvertFromUtf32(0x1F4CA)) $regla`: $n veces, vender salvo plata $($r.gano) de $n ($plataS)$pocos"
    }
    $pct = [math]::Round([int]$r.gano / [math]::Max(1, $n) * 100)
    "$([char]::ConvertFromUtf32(0x1F4CA)) $regla`: $n veces, gano $pct% pagando ~$([math]::Round([double]::Parse($r.precio_prom, $inv)))c, $plataS con comision$pocos"
}

# SCALPING DE PRACTICA (pedido de Zalo, 1/12, plata de MENTIRA): con una senal de movimiento compra el lado al precio
# de compra real (ask) y lo "vende" al precio de venta real (bid) cuando: +5c (gana), -5c (corta), pasan 3 min, o
# faltan 30 s para el cierre. Anota en practica_scalp.csv.
# 1/12 (2da version): una vuelta abierta POR ESTRATEGIA a la vez, asi cada una se mide sola sin taparse con las otras.
$script:scalps = @{}
$script:scalpHecho = @{}
$reglasScalp = 'TREN', 'TREN FUERTE', 'REACCIONO A BTC', 'BUENA OPORTUNIDAD', 'CAMBIO DE LADO', 'NEAR ATRASADO', 'SOBRERREACCION', 'LIBRO', 'ADELANTO 0.08', 'ADELANTO 0.12', 'ADELANTO NEAR 0.05'
# 3/12 VERSIONES A/B DE SALIDA (pedido de Zalo): la misma senal abre 3 vueltas en paralelo, cada una con su salida:
#   base  = +5c / -5c / 3 min (la de siempre, anotada con el nombre de la regla)
#   +10c  = vende a +10c o -10c, sin limite de minutos (hasta 30 s del cierre) -> "<regla> +10c"
#   +15c  = vende a +15c o -15c, igual                                       -> "<regla> +15c"
$script:versScalp = @(@{ Suf = ''; Gana = 5; Corta = 5; MaxSeg = 180 }, @{ Suf = ' +10c'; Gana = 10; Corta = 10; MaxSeg = 100000 }, @{ Suf = ' +15c'; Gana = 15; Corta = 15; MaxSeg = 100000 })
function Abrir-Scalp([string]$tk, [string]$regla, [string]$ladoS, [double]$precio, [double]$minRest) {
    try {
        if ($regla -notin $reglasScalp) { return }
        # 6/12 (OK de Zalo): los scalps de NEAR perdian en todos los horarios (-2.0c en 4,025): NEAR solo con ADELANTO NEAR
        if ($Moneda -eq 'NEAR' -and $regla -notlike 'ADELANTO*') { return }
        if ($minRest -lt 2 -or $precio -lt 10 -or $precio -gt 90) { return }
        $abiertas = 0
        # ADELANTO (5/12): una sola version, vende a los 60 s (asi salio en el estudio de BTC)
        $versiones = if ($regla -like 'ADELANTO*') { @(@{ Suf = ' 60s'; Gana = 1000; Corta = 1000; MaxSeg = 60 }) } else { $script:versScalp }
        foreach ($vs in $versiones) {
            $nom = "$regla$($vs.Suf)"
            if ($script:scalps.ContainsKey($nom) -or $script:scalpHecho.ContainsKey("$tk|$nom")) { continue }
            $abiertas++
            $script:scalpHecho["$tk|$nom"] = 1
            $script:scalps[$nom] = [pscustomobject]@{ T = Get-Date; Ticker = $tk; Regla = $nom; Lado = $ladoS; Entrada = [Math]::Round($precio, 1)
                Gana = $vs.Gana; Corta = $vs.Corta; MaxSeg = $vs.MaxSeg }
        }
        if ($abiertas) { Write-Output "  [practica] SCALP abierto: $regla -> $ladoS a $(F $precio '0')c ($abiertas versiones)" }
    } catch { }
}
function Cerrar-Scalp([string]$regla, [string]$salida, [string]$motivoS) {
    $s = $script:scalps[$regla]; $script:scalps.Remove($regla)
    try {
        $fS = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_scalp.csv"
        if (-not (Test-Path $fS)) { Add-Content $fS "hora_entrada,moneda,ticker,senal,lado,entrada_c,hora_salida,salida_c,motivo_salida,segundos" -Encoding UTF8 }
        Add-Content $fS ("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f $s.T.ToString('yyyy-MM-dd HH:mm:ss', $inv), $Moneda, $s.Ticker, $s.Regla, $s.Lado, (F $s.Entrada '0.0'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $salida, $motivoS, [math]::Round(((Get-Date) - $s.T).TotalSeconds)) -Encoding UTF8
        Write-Output "  [practica] SCALP cerrado: $($s.Regla) $($s.Lado) $(F $s.Entrada '0')c -> $($salida)c ($motivoS)"
    } catch { }
}
function Revisar-Scalp($m) {
    foreach ($rg in @($script:scalps.Keys)) {
        $s = $script:scalps[$rg]
        try {
            if ($m.ticker -ne $s.Ticker) { Cerrar-Scalp $rg "" "cierre de ventana (resultado oficial)"; continue }
            # redondeado: 0.55 * 100 da 55.0000001 y no cortaba justo en -5c
            $bid = [Math]::Round($(if ($s.Lado -eq 'Up') { [double]::Parse($m.yes_bid_dollars, $inv) } else { [double]::Parse($m.no_bid_dollars, $inv) }) * 100, 1)
            $segR = (([datetime]$m.close_time).ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalSeconds
            $seg = ((Get-Date) - $s.T).TotalSeconds
            if ($bid -ge $s.Entrada + $s.Gana) { Cerrar-Scalp $rg (F $bid '0.0') "+$($s.Gana)c" }
            elseif ($bid -le $s.Entrada - $s.Corta) { Cerrar-Scalp $rg (F $bid '0.0') "-$($s.Corta)c (corta)" }
            elseif ($seg -ge $s.MaxSeg) { Cerrar-Scalp $rg (F $bid '0.0') $(if ($s.MaxSeg -eq 180) { "3 min" } else { "$($s.MaxSeg) s" }) }
            elseif ($segR -le 30) { Cerrar-Scalp $rg (F $bid '0.0') "30 s al cierre" }
        } catch { }
    }
}

function Fin([string]$motivo, $m, [double]$pK, [double]$obj, [double]$colchon, [double]$btcMin) {
    $min = (([datetime]$m.close_time).ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalMinutes
    $up = [double]::Parse($m.yes_ask_dollars, $inv) * 100
    $dn = [double]::Parse($m.no_ask_dollars, $inv) * 100
    $lado = if ($pK -ge $obj) { "Up" } else { "Down" }
    # En modo continuo, el mismo tipo de alerta no se repite antes de 45 s
    # Si el vigia es de otra moneda (ej. BTC), los textos dicen esa moneda en vez de NEAR
    if ($Moneda -ne "NEAR") { $motivo = $motivo -replace 'NEAR', $Moneda }
    # BOT DE PRACTICA (pedido de Zalo, 1/12): por cada regla que salta, una "compra" de 1 contrato con plata de MENTIRA
    # al precio de compra real de ese segundo. 1 por ventana, regla y lado. Nunca compra de verdad: solo anota.
    # El resumen lo arma tools\kalshi_practica.ps1 con el resultado oficial.
    $regP = $null; $tipoCO = $null
    try {
        $ladoP = $null
        if ($motivo -match 'BUENA OPORTUNIDAD en \w+: (Up|Down)') { $regP = 'BUENA OPORTUNIDAD'; $ladoP = $matches[1] }
        elseif ($motivo -match 'SUBETE AL TREN DE \w+: (Up|Down)') { $ladoP = $matches[1]; $regP = if ($motivo -match 'TREN FUERTE') { 'TREN FUERTE' } else { 'TREN' } }
        elseif ($motivo -match 'ALTA PROBABILIDAD: (Up|Down)') { $regP = 'ALTA PROBABILIDAD'; $ladoP = $matches[1] }
        elseif ($motivo -match 'CAMBIO DE LADO:.*ahora gana el (Up|Down)') { $regP = 'CAMBIO DE LADO'; $ladoP = $matches[1] }
        elseif ($motivo -match 'ESTO ESTA DECIDIDO: gana el (Up|Down)') { $regP = 'DECIDIDO'; $ladoP = $matches[1] }
        elseif ($motivo -match 'REACCIONO.*\b(SUBE|BAJA) \(') { $regP = 'REACCIONO A BTC'; $ladoP = if ($matches[1] -eq 'SUBE') { 'Up' } else { 'Down' } }
        if ($regP) {
            $precioP = if ($ladoP -eq 'Up') { $up } else { $dn }
            Anotar-Practica $m.ticker $regP $ladoP $precioP $min
            Abrir-Scalp $m.ticker $regP $ladoP $precioP $min
        }
        # CASH OUT MEDIDO (1/12, "mejora todo"): anota cada aviso de CASH OUT con el precio de venta real (bid) de ese
        # segundo. El resumen de «practica» compara contra el resultado oficial: ¿vender fue mejor que aguantar?
        $ladoCO = $null
        if ($motivo -match 'PELIGRO PARA EL (Up|Down)') { $ladoCO = $matches[1]; $tipoCO = 'PELIGRO' }
        elseif ($motivo -match 'CASH OUT.*EN CONTRA DEL TREN \((Up|Down)\)') { $ladoCO = $matches[1]; $tipoCO = 'TREN' }
        if ($ladoCO) {
            $bidCO = [Math]::Round($(if ($ladoCO -eq 'Up') { [double]::Parse($m.yes_bid_dollars, $inv) } else { [double]::Parse($m.no_bid_dollars, $inv) }) * 100, 1)
            $fCO = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\practica_cashout.csv"
            if (-not (Test-Path $fCO)) { Add-Content $fCO "hora,moneda,ticker,tipo,lado,venta_c,min_rest" -Encoding UTF8 }
            Add-Content $fCO ("{0},{1},{2},{3},{4},{5},{6}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv), $Moneda, $m.ticker, $tipoCO, $ladoCO, (F $bidCO '0.0'), (F $min '0.0')) -Encoding UTF8
        }
    } catch { }
    # Tipo de alerta sin numeros, para que el "no repetir en 45 s" funcione aunque cambien los montos
    $tipo = (($motivo -split ':')[0] -replace '[0-9\.\+\-\$%,]', '').Trim()
    if ($motivo -match 'TREN DE (NEAR|BTC)') { $tipo = "TREN-$($matches[1])" }
    if ($motivo -match 'TREN FUERTE') { $tipo = "TRENF" }   # aparte, para que un tren comun no lo frene 45 s
    if ($motivo -match 'SEGUIMIENTO TREN #(\d)') { $tipo = "SEG-$($matches[1])" }
    if ($script:Continuo -and $script:ultAviso.ContainsKey($tipo) -and ((Get-Date) - $script:ultAviso[$tipo]).TotalSeconds -lt 45) { return }   # en espera: seguir con las demas alertas
    $script:ultAviso[$tipo] = Get-Date
    # Que notificar (29/11, pedido de Zalo): los movimientos de BTC solo si son TREN; con -SoloTren, solo TREN
    $notificar = $motivo -match '^!!!|cruzo|NUEVA|SE ACERCA|REBOTE'
    if ($Moneda -ne 'BTC' -and $motivo -match 'BTC (BAJADA|SUBIDA) SOSTENIDA|BTC EN (BAJADA|SUBIDA) CONTINUA|NEAR todavia no reacciona') { $notificar = $false }   # los de BTC los avisa el vigia de BTC
    # 30/11 (pedido de Zalo, enfocado en NEAR): el vigia de BTC solo avisa BTC DRASTICO y ESTO ESTA DECIDIDO.
    # (Lo de NEAR, incluido "NEAR reacciono a BTC", lo avisa el vigia de NEAR.) Lo demas queda en el registro.
    if ($script:SoloTren) { $notificar = $motivo -match 'BTC DRASTICO|ESTA DECIDIDO' }
    if ($false) { $notificar = $motivo -match 'ESTA DECIDIDO|cruzo el objetivo|ALTA PROBABILIDAD|TREN DE|SEGUIMIENTO TREN|CASH OUT|BUENA OPORTUNIDAD|MOVIMIENTO REPENTINO|SOSTENIDA|LLEVA' }
    # TIEMPO HASTA EL OBJETIVO (29/11): cuantos segundos le tomaria al precio llegar a la linea (caso rapido)
    # vs los segundos que quedan. Si NO ALCANZA, el resultado esta practicamente decidido:
    #  - NEAR REACCIONO ya no cambia nada -> no se avisa
    #  - CASH OUT de un tren que va GANANDO y no lo pueden alcanzar -> no se avisa (no hay nada que salvar)
    # 30/11: ahora con CHANCE DE VOLTEAR segun la velocidad actual (ver Chance-Voltear). "YA NO ALCANZA" = menos de 2%.
    $pts = [Math]::Abs($pK - $obj) / $script:unidadPts
    $segRest = [Math]::Max(0, $min * 60)
    $cv = Chance-Voltear $pK $obj $segRest
    $alcanza = ($cv -lt 0) -or ($cv -ge 2)
    $txtCv = if ($cv -lt 0) { "?" } elseif ($cv -lt 1) { "<1%" } else { "$([math]::Round($cv))%" }
    $txtT = "$([char]::ConvertFromUtf32(0x23F1)) objetivo a $([math]::Round($pts)) pts, quedan $([math]::Round($segRest)) s, chance de que toque el objetivo: $txtCv$(if (-not $alcanza) { ' (YA NO ALCANZA)' })"
    if (-not $alcanza -and $motivo -match 'NEAR REACCIONO|AL CONTRARIO') { $notificar = $false }
    if (-not $alcanza -and $motivo -match 'CONTRA DEL TREN \((Up|Down)\)' -and $matches[1] -eq $lado) { $notificar = $false }
    # % MEDIDO (2/12): la regla de este aviso, con lo que dio en el bot de practica hasta ahora
    $txtSt = if ($tipoCO) { Texto-Stats "CASH OUT $tipoCO" } elseif ($regP) { Texto-Stats $regP } else { $null }
    $script:reglaAviso = if ($tipoCO) { "CASH OUT $tipoCO" } elseif ($regP) { $regP } else { $null }
    if ($notificar) { Show-Aviso "$motivo | Up $(F $up '0')c  Down $(F $dn '0')c | quedan $(F $min '0.0') min | $txtT$(if ($txtSt) { " | $txtSt" })" }
    Write-Output "  $txtT"
    if ($txtSt) { Write-Output "  $txtSt" }
    Write-Output "ALERTA $(Hora): $motivo"
    Write-Output "  $Moneda estimado en Kalshi: $(F $pK '0.0000')  ($(Pct (($pK - $obj) / $obj * 100)) vs objetivo $(F $obj '0.0000'))"
    Write-Output "  Colchon real: $(F $colchon '0.00') a favor del $lado  |  Up $(F $up '0.0')c  Down $(F $dn '0.0')c  |  quedan $(F $min '0.0') min"
    Write-Output "  BTC ultimo minuto: $(Pct $btcMin)"
    if ($script:Continuo) { throw "SIGUE" }   # modo continuo: no se apaga, sigue vigilando
    exit 0
}

# JAR FLIP y JAR LOCK EN SOMBRA (7/12, OK de Zalo «Metelo de una»; plata de MENTIRA, solo anota, no compra ni avisa).
# Zonas de soporte/resistencia = puntos de giro de las velas de 15 min y 1 h de BTC (Coinbase; un maximo o minimo
# que supera a las 2 velas de cada lado), a menos de 1.5% del precio. Cada 5 min se recalculan.
# Toque = el spot llega a 0.03% de una zona; rebote = dentro de 60 s vuelve a alejarse 0.04%+ hacia el lado de donde vino.
#   Rebote en un soporte (venia de arriba) favorece al Up; en una resistencia (venia de abajo) favorece al Down.
# FLIP = el rebote favorece al lado que va PERDIENDO y ese lado cuesta 35-45c en el libro -> "compra" ese lado; salidas
#        medidas: vender al bid a 85c, a 90c, o aguantar al cierre. LOCK = el rebote favorece al que va GANANDO y cuesta
#        50-62c en el libro -> "compra" y aguanta. 2+ min al cierre, 1 por ventana y regla. Registro: sombra_jar.csv y
#        sombra_jar_salidas.csv; resumen en tools\kalshi_realista.ps1.
$script:jarZonas = @(); $script:jarZonasT = [datetime]::MinValue; $script:jarToque = $null; $script:jarHecho = @{}
$script:jarAbiertas = New-Object System.Collections.Generic.List[object]; $script:libroV = $null
function Jar-Zonas {
    if (((Get-Date) - $script:jarZonasT).TotalMinutes -lt 5) { return }
    $script:jarZonasT = Get-Date
    try {
        $niv = @()
        foreach ($g in 900, 3600) {
            $raw = Invoke-RestMethod (Url-Velas 'BTC-USD' $g) -Headers $h -TimeoutSec 5
            $v = @($raw | ForEach-Object { ,$_ } | Sort-Object { [long]$_[0] })   # viejas primero; [t, low, high, open, close, vol]
            for ($i = 2; $i -lt $v.Count - 2; $i++) {
                $hi = [double]$v[$i][2]; $lo = [double]$v[$i][1]; $esH = $true; $esL = $true
                foreach ($j in ($i - 2), ($i - 1), ($i + 1), ($i + 2)) { if ([double]$v[$j][2] -ge $hi) { $esH = $false }; if ([double]$v[$j][1] -le $lo) { $esL = $false } }
                if ($esH) { $niv += $hi }; if ($esL) { $niv += $lo }
            }
        }
        $ref = [double]$v[-1][4]
        $z = @(); foreach ($n in ($niv | Where-Object { [Math]::Abs($_ - $ref) / $ref -le 0.015 } | Sort-Object)) { if (-not $z.Count -or ($n - $z[-1]) / $n -gt 0.0005) { $z += $n } }
        $script:jarZonas = $z
    } catch { }
}
function Jar-Revisar($m, [double]$btc, [double]$pK, [double]$obj, [datetime]$ahora) {
    if ($Moneda -ne 'BTC') { return }
    $lv = $script:libroV; if (-not $lv -or $lv.Tk -ne $m.ticker) { return }
    $regD = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
    # salidas de las FLIP abiertas (bid real del libro)
    foreach ($a in $script:jarAbiertas.ToArray()) {
        if ($a.Tk -ne $m.ticker) { $script:jarAbiertas.Remove($a) | Out-Null; continue }
        $bid = if ($a.Lado -eq 'Up') { $lv.UpBid } else { $lv.DnBid }
        foreach ($obj2 in 85, 90) {
            if ($bid -ge $obj2 -and -not $a.Hechas.ContainsKey($obj2)) {
                $a.Hechas[$obj2] = 1
                $fS = Join-Path $regD "sombra_jar_salidas.csv"
                if (-not (Test-Path $fS)) { Add-Content $fS "clave,salida,hora,bid_c" -Encoding UTF8 }
                Add-Content $fS ("{0},{1},{2},{3}" -f $a.Clave, $obj2, $ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv), (F $bid '0.0')) -Encoding UTF8
            }
        }
    }
    Jar-Zonas
    if (-not $script:jarZonas.Count -or $obj -le 0) { return }
    $t = $script:jarToque
    if ($t -and (($ahora - $t.T).TotalSeconds -gt 60 -or $t.Tk -ne $m.ticker)) { $t = $null; $script:jarToque = $null }
    if (-not $t) {
        foreach ($z in $script:jarZonas) {
            if ([Math]::Abs($btc - $z) / $z -le 0.0003) {
                # de donde venia: el precio de hace ~20 s
                $prev = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -ge 15 } | Select-Object -Last 1
                if ($prev -and [Math]::Abs($prev.P - $z) / $z -gt 0.0003) { $script:jarToque = [pscustomobject]@{ T = $ahora; Z = $z; Arriba = ($prev.P -gt $z); Tk = $m.ticker } }
                break
            }
        }
        return
    }
    # rebote: vuelve a alejarse 0.04% hacia el lado de donde vino
    $reb = if ($t.Arriba) { ($btc - $t.Z) / $t.Z -ge 0.0004 } else { ($t.Z - $btc) / $t.Z -ge 0.0004 }
    if (-not $reb) { return }
    $script:jarToque = $null
    $segR = (([datetime]$m.close_time).ToUniversalTime() - $ahora.ToUniversalTime()).TotalSeconds
    if ($segR -lt 120) { return }
    $fav = if ($t.Arriba) { 'Up' } else { 'Down' }
    $lider = if ($pK -ge $obj) { 'Up' } else { 'Down' }
    $ask = if ($fav -eq 'Up') { $lv.UpAsk } else { $lv.DnAsk }
    $regla = $null
    if ($fav -ne $lider -and $ask -ge 35 -and $ask -le 45) { $regla = 'JAR FLIP' }
    elseif ($fav -eq $lider -and $ask -ge 50 -and $ask -le 62) { $regla = 'JAR LOCK' }
    if (-not $regla -or $script:jarHecho.ContainsKey("$($m.ticker)|$regla")) { return }
    $script:jarHecho["$($m.ticker)|$regla"] = 1
    $clave = "$($ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv))|$($m.ticker)|$regla|$fav"
    $fJ = Join-Path $regD "sombra_jar.csv"
    if (-not (Test-Path $fJ)) { Add-Content $fJ "clave,hora,ticker,regla,lado,ask_libro_c,zona,tipo_zona,btc,min_rest" -Encoding UTF8 }
    Add-Content $fJ ((@($clave, $ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv), $m.ticker, $regla, $fav, (F $ask '0.0'), (F $t.Z '0.00'), $(if ($t.Arriba) { 'soporte' } else { 'resistencia' }), (F $btc '0.00'), (F ($segR / 60) '0.0'))) -join ',') -Encoding UTF8
    if ($regla -eq 'JAR FLIP') { $script:jarAbiertas.Add([pscustomobject]@{ Clave = $clave; Tk = $m.ticker; Lado = $fav; Hechas = @{} }) }
    Write-Output "  [sombra jar] $regla $fav a $(F $ask '0.0')c (rebote en $(if ($t.Arriba) { 'soporte' } else { 'resistencia' }) $(F $t.Z '0'))"
}

# JAK 45->75, JAK 45->80 y JAR SCALP 20->62 EN SOMBRA (7/12, pedido de Z cerebro; plata de MENTIRA, solo anota).
# Con el libro real de cada vuelta: la primera vez en la ventana que un lado cuesta 40-50c (JAK) o 18-25c (SCALP) en el
# ask, con 1+ min al cierre -> "compra" ese lado; "vende" cuando su bid llega a 75/80/62c, si no aguanta al cierre.
# Tamano en el resumen: 1/4 de una banca de mentira de $40. Registro: sombra_jak.csv y sombra_jak_salidas.csv.
$script:jakReglas = @(@{ N = 'JAK 45-75'; Lo = 40; Hi = 50; T = 75 }, @{ N = 'JAK 45-80'; Lo = 40; Hi = 50; T = 80 }, @{ N = 'JAR SCALP 20-62'; Lo = 18; Hi = 25; T = 62 })
$script:jakHecho = @{}; $script:jakAbiertas = New-Object System.Collections.Generic.List[object]
function Jak-Revisar($m, [datetime]$ahora) {
    if ($Moneda -ne 'BTC') { return }
    $lv = $script:libroV; if (-not $lv -or $lv.Tk -ne $m.ticker) { return }
    $regD = Join-Path (Split-Path $PSScriptRoot -Parent) "registros"
    foreach ($a in $script:jakAbiertas.ToArray()) {
        if ($a.Tk -ne $m.ticker) { $script:jakAbiertas.Remove($a) | Out-Null; continue }
        $bid = if ($a.Lado -eq 'Up') { $lv.UpBid } else { $lv.DnBid }
        if ($bid -ge $a.T) {
            $fS = Join-Path $regD "sombra_jak_salidas.csv"
            if (-not (Test-Path $fS)) { Add-Content $fS "clave,hora,bid_c" -Encoding UTF8 }
            Add-Content $fS ("{0},{1},{2}" -f $a.Clave, $ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv), (F $bid '0.0')) -Encoding UTF8
            $script:jakAbiertas.Remove($a) | Out-Null
        }
    }
    $segR = (([datetime]$m.close_time).ToUniversalTime() - $ahora.ToUniversalTime()).TotalSeconds
    if ($segR -lt 60) { return }
    foreach ($lado in 'Up', 'Down') {
        $ask = if ($lado -eq 'Up') { $lv.UpAsk } else { $lv.DnAsk }
        if ($ask -lt 1) { continue }
        foreach ($g in $script:jakReglas) {
            $k = "$($m.ticker)|$($g.N)|$lado"
            if ($script:jakHecho.ContainsKey($k) -or $ask -lt $g.Lo -or $ask -gt $g.Hi) { continue }
            $script:jakHecho[$k] = 1
            $clave = "$($ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv))|$k"
            $fJ = Join-Path $regD "sombra_jak.csv"
            if (-not (Test-Path $fJ)) { Add-Content $fJ "clave,hora,ticker,regla,lado,ask_libro_c,venta_c,min_rest" -Encoding UTF8 }
            Add-Content $fJ ((@($clave, $ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv), $m.ticker, $g.N, $lado, (F $ask '0.0'), $g.T, (F ($segR / 60) '0.0'))) -join ',') -Encoding UTF8
            $script:jakAbiertas.Add([pscustomobject]@{ Clave = $clave; Tk = $m.ticker; Lado = $lado; T = $g.T })
        }
    }
}

$m = Get-Mercado
Cargar-Realista   # REALISTA: compras abiertas de corridas anteriores (para avisar su cierre)
# DESFASE CORREGIDO (pedido de Zalo, 29/11): el objetivo de Kalshi es el promedio del indice CF en el minuto antes
# de abrir; el precio del vigia (mediana de exchanges) no es exactamente ese indice. En cada ventana nueva se mide:
# desfase = (promedio de NUESTRO precio en ese mismo minuto - objetivo) / objetivo. Se suaviza entre ventanas (50/50).
# Desde ahi el vigia usa $obj = objetivo de Kalshi llevado a la escala de nuestro precio. $objK = el de Kalshi tal cual.
# Arranque sin medicion: NEAR -0.05% (medido en 13 ventanas), BTC 0.
$script:desfV = if ($Moneda -eq "BTC") { 0.0 } else { -0.05 }
$objK = [double]$m.floor_strike
$obj = $objK * (1 + $script:desfV / 100)
$desf = Get-Desfase
$ticker = $m.ticker
$cierre = ([datetime]$m.close_time).ToUniversalTime()
$limite = (Get-Date).AddMinutes($MaxMinutos)

$ladoPrev = $null; $zonaPrev = $null; $zonaPend = $null; $velaInicio = $null; $cercaPrev = $null
$btcHist = New-Object System.Collections.Generic.List[object]
$nearHist = New-Object System.Collections.Generic.List[object]
# Arranque con memoria (29/11): se cargan los ultimos 5 min de BTC desde las velas, asi un reinicio no deja ciego al vigia
try {
    $velasB = Invoke-RestMethod (Url-Velas 'BTC-USD' 60) -Headers $h -TimeoutSec 5
    foreach ($vb in ($velasB[5..1])) {
        $btcHist.Add([pscustomobject]@{ T = [DateTimeOffset]::FromUnixTimeSeconds([long]$vb[0] + 60).LocalDateTime; P = [double]$vb[4] })
    }
} catch { }
$favHist = New-Object System.Collections.Generic.List[object]
$mktHist = New-Object System.Collections.Generic.List[object]
Write-Output "Vigilando $ticker desde $(Hora). Objetivo $(F $obj '0.0000'), desfase $(Pct ($desf * 100))."

while ((Get-Date) -lt $limite) {
    try {
        Revisar-Stats
        $tM0 = Get-Date; $m = Get-Mercado; $script:tMercado = $tM0.AddSeconds(((Get-Date) - $tM0).TotalSeconds / 2)   # REALISTA: cuando se leyo el mercado
        # LIBRO CADA VUELTA (7/12, para estudiar todo a precio REAL: /markets llega viejo). Solo lee y anota: mejor bid/ask
        # de Up y Down y cuanto hay en el mejor bid. Registro registros\libro_<moneda>_log.csv (a registros\logs al terminar).
        try {
            $tB0 = Get-Date
            $obV = (Invoke-RestMethod "$kalshi/markets/$($m.ticker)/orderbook?depth=5" -Headers $h -TimeoutSec 3).orderbook_fp
            $tBv = $tB0.AddSeconds(((Get-Date) - $tB0).TotalSeconds / 2)
            $topV = { param($l) $b = $null; foreach ($x in @(@($l) | Where-Object { $_ })) { $pp = [double]::Parse($x[0], $inv) * 100; if (-not $b -or $pp -gt $b[0]) { $b = @($pp, [double]::Parse($x[1], $inv)) } }; if ($b) { $b } else { @(-1, 0) } }
            $bY = & $topV $obV.yes_dollars; $bN = & $topV $obV.no_dollars
            $script:libroV = [pscustomobject]@{ Tk = $m.ticker; UpBid = $bY[0]; DnBid = $bN[0]; UpAsk = $(if ($bN[0] -ge 0) { 100 - $bN[0] } else { -1 }); DnAsk = $(if ($bY[0] -ge 0) { 100 - $bY[0] } else { -1 }) }   # JAR en sombra
            $fLb = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\libro_$($Moneda.ToLower())_log.csv"
            if (-not (Test-Path $fLb)) { Add-Content $fLb "hora,ticker,up_bid,up_ask,down_bid,down_ask,up_bid_q,down_bid_q,markets_up_ask" -Encoding UTF8 }
            Add-Content $fLb ((@($tBv.ToString('yyyy-MM-dd HH:mm:ss.f', $inv), $m.ticker, (F $bY[0] '0.0'), (F $(if ($bN[0] -ge 0) { 100 - $bN[0] } else { -1 }) '0.0'), (F $bN[0] '0.0'), (F $(if ($bY[0] -ge 0) { 100 - $bY[0] } else { -1 }) '0.0'), (F $bY[1] '0'), (F $bN[1] '0'), (F ([double]::Parse($m.yes_ask_dollars, $inv) * 100) '0.0'))) -join ',') -Encoding UTF8
        } catch { }
        if ($m.ticker -ne $ticker) {
            Write-Output "La ventana cerro y abrio otra ($($m.ticker)) a las $(Hora)."
            if (-not $Continuo) { exit 0 }
            # Modo continuo: se reinicia todo para la ventana nueva
            $ticker = $m.ticker; $obj = 0; $cierre = ([datetime]$m.close_time).ToUniversalTime()
            $ladoPrev = $null; $zonaPrev = $null; $zonaPend = $null; $velaInicio = $null; $cercaPrev = $null
            $avisadaNueva = $false; $script:oportAvisada = $false; $favHist.Clear(); $mktHist.Clear(); $script:pendBTC = $null; $script:avisado2min = $false
            $script:tren = $null
        }
        if ($obj -eq 0) {
            $objK = [double]$m.floor_strike; if ($objK -eq 0) { Start-Sleep $Segundos; continue }
            # Medir el desfase con nuestro precio del minuto antes de abrir (nearHist guarda ~3 min de $p)
            $abre = $cierre.AddMinutes(-15)
            $previos = @($nearHist | Where-Object { $tu = $_.T.ToUniversalTime(); $tu -ge $abre.AddSeconds(-60) -and $tu -lt $abre })
            if ($previos.Count -ge 10) {
                $prom = ($previos | Measure-Object P -Average).Average
                $nuevo = ($prom - $objK) / $objK * 100
                if ([Math]::Abs($nuevo) -lt 0.5) { $script:desfV = 0.5 * $script:desfV + 0.5 * $nuevo }
                Write-Output "Desfase medido en $($ticker): $(Pct $nuevo) ($($previos.Count) datos) -> uso $(Pct $script:desfV)"
            }
            $obj = $objK * (1 + $script:desfV / 100)
        }
        if ($Continuo -and -not $avisadaNueva) {
            $avisadaNueva = $true
            $upN = [double]::Parse($m.yes_ask_dollars, $inv) * 100; $dnN = [double]::Parse($m.no_ask_dollars, $inv) * 100
            $txt = "NUEVA VENTANA: objetivo $(F $obj '0.0000') | Up $(F $upN '0')c Down $(F $dnN '0')c"
            Show-Aviso $txt; Write-Output "ALERTA $(Hora): $txt"
        }
        Revisar-Scalp $m
        if ($Moneda -eq 'BTC') { Revisar-Realista $m.ticker }
        # PRACTICA "LADO BARATO" (el "flip" del bot del chat): la primera vez en la ventana que un lado cuesta 20c o menos
        try {
            $upB = [double]::Parse($m.yes_ask_dollars, $inv) * 100; $dnB = [double]::Parse($m.no_ask_dollars, $inv) * 100
            $minB = (([datetime]$m.close_time).ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalMinutes
            $yaB = $script:practicaHecha.ContainsKey("$($m.ticker)|LADO BARATO|Up") -or $script:practicaHecha.ContainsKey("$($m.ticker)|LADO BARATO|Down")
            if ($minB -ge 1 -and -not $yaB) {
                # 3c a 20c: lo que compraria el "flip" (a 0-2c el lado ya esta muerto)
                if ($upB -ge 3 -and $upB -le 20) { Anotar-Practica $m.ticker 'LADO BARATO' 'Up' $upB $minB }
                elseif ($dnB -ge 3 -and $dnB -le 20) { Anotar-Practica $m.ticker 'LADO BARATO' 'Down' $dnB $minB }
            }
        } catch { }

        $p = Get-PrecioMulti $Moneda
        # Distancias con el INDICE DE KALSHI (el mismo con el que resuelve) y el objetivo de Kalshi tal cual.
        # Si el archivo de Kalshi falla, se vuelve a nuestro precio + desfase medido. $p (mediana) se sigue usando
        # para los movimientos (repentino, sostenida, reacciona...).
        $ik = Get-IndiceKalshi $Moneda
        if ($ik) { $pK = $ik; $obj = $objK; $script:fuenteK = "indice Kalshi" }
        else { $pK = $p; $obj = $objK * (1 + $script:desfV / 100); $script:fuenteK = "mediana + desfase" }
        $btc = Get-Precio "BTC"
        $ahora = Get-Date
        $btcHist.Add([pscustomobject]@{ T = $ahora; P = $btc })
        # Se guardan ~3 minutos de BTC: 1 min para los empujones, 3 min para la tendencia
        while ($btcHist.Count -gt 0 -and ($ahora - $btcHist[0].T).TotalSeconds -gt 320) { $btcHist.RemoveAt(0) }
        $ref1 = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 65 } | Select-Object -First 1
        $btcMin = ($btc - $ref1.P) / $ref1.P * 100
        $ref3 = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 190 } | Select-Object -First 1
        $btc3 = ($btc - $ref3.P) / $ref3.P * 100
        $btcSeg = ($ahora - $ref3.T).TotalSeconds
        # BTC SOSTENIDO 5 MIN (29/11): bajadas o subidas de a poco que no saltan en 30 s ni en 2 min
        $btc5 = ($btc - $btcHist[0].P) / $btcHist[0].P * 100
        if (($ahora - $btcHist[0].T).TotalSeconds -ge 240 -and [Math]::Abs($btc5) -ge 0.12) {
            $dol5 = $btc - $btcHist[0].P
            $t5 = if ($btc5 -gt 0) { "SUBIDA" } else { "BAJADA" }
            Fin "!!! BTC $t5 SOSTENIDA: $(if ($dol5 -ge 0) { '+' } else { '-' })`$$([math]::Round([Math]::Abs($dol5))) ($(Pct $btc5)) en $([math]::Round(($ahora - $btcHist[0].T).TotalSeconds / 60, 1)) min" $m $pK $obj $colchon $btcMin
        }
        # NEAR en tiempo real (ultimos ~35 s) para detectar movimientos repentinos y compararlo con BTC
        $nearHist.Add([pscustomobject]@{ T = $ahora; P = $p })
        while ($nearHist.Count -gt 0 -and ($ahora - $nearHist[0].T).TotalSeconds -gt 190) { $nearHist.RemoveAt(0) }
        $refN30 = $nearHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 35 } | Select-Object -First 1
        $near30 = ($p - $refN30.P) / $refN30.P * 100
        $near3 = ($p - $nearHist[0].P) / $nearHist[0].P * 100      # ~3 min (para BUENA OPORTUNIDAD)
        $segN3 = ($ahora - $nearHist[0].T).TotalSeconds
        $refB30 = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 35 } | Select-Object -First 1
        $btc30 = ($btc - $refB30.P) / $refB30.P * 100
        $seg30 = ($ahora - $refN30.T).TotalSeconds
        # ESTRATEGIAS NUEVAS DE PRACTICA (1/12, plata de mentira; van antes de las alertas porque estas cortan la vuelta)
        try {
            $upE = [Math]::Round([double]::Parse($m.yes_ask_dollars, $inv) * 100, 1); $dnE = [Math]::Round([double]::Parse($m.no_ask_dollars, $inv) * 100, 1)
            $segRE = (([datetime]$m.close_time).ToUniversalTime() - $ahora.ToUniversalTime()).TotalSeconds; $minRE = $segRE / 60
            # 1) NEAR ATRASADO: BTC se movio 0.08%+ en ~30 s y NEAR todavia no (<0.02%): scalp hacia donde va BTC
            if ($Moneda -eq 'NEAR' -and $seg30 -ge 20 -and [Math]::Abs($btc30) -ge 0.08 -and [Math]::Abs($near30) -lt 0.02) {
                if ($btc30 -gt 0) { Abrir-Scalp $m.ticker 'NEAR ATRASADO' 'Up' $upE $minRE } else { Abrir-Scalp $m.ticker 'NEAR ATRASADO' 'Down' $dnE $minRE }
            }
            # 3) SOBRERREACCION: el precio de Kalshi salto 15c+ en ~30 s pero el indice casi no se movio (<0.03%):
            #    scalp al lado que se abarato, esperando que vuelva
            if (-not $script:upHist -or $script:upHistTk -ne $m.ticker) { $script:upHist = New-Object System.Collections.Generic.List[object]; $script:upHistTk = $m.ticker }
            $script:upHist.Add([pscustomobject]@{ T = $ahora; Up = $upE; PK = $pK })
            while ($script:upHist.Count -gt 0 -and ($ahora - $script:upHist[0].T).TotalSeconds -gt 32) { $script:upHist.RemoveAt(0) }
            $rU = $script:upHist[0]
            if (($ahora - $rU.T).TotalSeconds -ge 18 -and $rU.PK -gt 0) {
                $dUp = $upE - $rU.Up; $dPK = ($pK - $rU.PK) / $rU.PK * 100
                if ([Math]::Abs($dUp) -ge 15 -and [Math]::Abs($dPK) -lt 0.03) {
                    if ($dUp -lt 0) { Abrir-Scalp $m.ticker 'SOBRERREACCION' 'Up' $upE $minRE } else { Abrir-Scalp $m.ticker 'SOBRERREACCION' 'Down' $dnE $minRE }
                }
            }
            # 4) LIBRO DE ORDENES: cada 15 s; si 75%+ de lo que espera comprar (a 5c del mejor precio, 300+ contratos)
            #    esta de un lado y el Up esta entre 15 y 85c: scalp hacia ese lado
            if ((-not $script:libroT -or ($ahora - $script:libroT).TotalSeconds -ge 15) -and $upE -ge 15 -and $upE -le 85) {
                $script:libroT = $ahora
                $ob = (Invoke-RestMethod "$kalshi/markets/$($m.ticker)/orderbook?depth=10" -Headers $h -TimeoutSec 4).orderbook_fp
                $sumaL = { param($lista) $l = @($lista); if (-not $l.Count) { return 0 }
                    $mj = ($l | ForEach-Object { [double]::Parse($_[0], $inv) } | Measure-Object -Maximum).Maximum
                    ($l | Where-Object { [double]::Parse($_[0], $inv) -ge $mj - 0.05 } | ForEach-Object { [double]::Parse($_[1], $inv) } | Measure-Object -Sum).Sum }
                $qU = & $sumaL $ob.yes_dollars; $qD = & $sumaL $ob.no_dollars
                if (($qU + $qD) -ge 300) {
                    $pctU = 100 * $qU / ($qU + $qD)
                    if ($pctU -ge 75) { Abrir-Scalp $m.ticker 'LIBRO' 'Up' $upE $minRE } elseif ($pctU -le 25) { Abrir-Scalp $m.ticker 'LIBRO' 'Down' $dnE $minRE }
                }
            }
            # 8) ADELANTO (5/12, OK de Zalo; solo BTC, plata de mentira): el spot de BTC se movio X% en ~10 s y el Up de
            #    Kalshi todavia no se movio 2c: comprar ese lado (2+ min, 10-90c). Kalshi tarda 10-60 s en mostrarlo.
            #    A/B: X = 0.08% y X = 0.12%. Cada una se anota 2 veces: aguantar al cierre ("ADELANTO 0.08") y scalp que
            #    vende a los 60 s ("ADELANTO 0.08 60s" en practica_scalp.csv).
            if ($Moneda -eq 'BTC' -and $segRE -ge 120) {
                $refA = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -ge 10 } | Select-Object -Last 1
                $refU = $script:upHist | Where-Object { ($ahora - $_.T).TotalSeconds -ge 10 } | Select-Object -Last 1
                if ($refA -and $refU -and ($ahora - $refA.T).TotalSeconds -le 20) {
                    $mvA = ($btc - $refA.P) / $refA.P * 100; $sgA = [Math]::Sign($mvA)
                    if ($sgA -ne 0 -and $sgA * ($upE - $refU.Up) -lt 2) {
                        $ladoA = if ($sgA -gt 0) { 'Up' } else { 'Down' }; $askA = if ($sgA -gt 0) { $upE } else { $dnE }
                        foreach ($xA in 0.08, 0.12) {
                            if ([Math]::Abs($mvA) -ge $xA -and $askA -ge 10 -and $askA -le 90) {
                                $rA = 'ADELANTO ' + $xA.ToString('0.00', $inv)
                                $script:sombraMin = 10; $script:sombraMax = [Math]::Min(90, $askA + 2 - $sgA * ($upE - $refU.Up) - 0.01)   # SOMBRA: sin moverse 2c
                                Anotar-Practica $m.ticker $rA $ladoA $askA $minRE
                                Abrir-Scalp $m.ticker $rA $ladoA $askA $minRE
                            }
                        }
                    }
                }
            }
            # 9) ADELANTO NEAR (6/12, OK de Zalo; plata de mentira): igual que ADELANTO pero el disparador es el INDICE de
            #    Kalshi de NEAR (no hay spot de NEAR en el log): se movio 0.05%+ en ~10 s y el Up de Kalshi todavia no se
            #    movio 2c -> ese lado (2+ min, 10-90c). Estudio 5/12: vender a los 60 s +3.4c en 957 vueltas.
            #    Se anota aguantando ("ADELANTO NEAR 0.05") y como scalp que vende a los 60 s ("ADELANTO NEAR 0.05 60s").
            if ($Moneda -eq 'NEAR' -and $ik) {
                if (-not $script:ixHist -or $script:ixHistTk -ne $m.ticker) { $script:ixHist = New-Object System.Collections.Generic.List[object]; $script:ixHistTk = $m.ticker }
                $script:ixHist.Add([pscustomobject]@{ T = $ahora; P = $ik })
                while ($script:ixHist.Count -gt 0 -and ($ahora - $script:ixHist[0].T).TotalSeconds -gt 40) { $script:ixHist.RemoveAt(0) }
                if ($segRE -ge 120) {
                    $refN = $script:ixHist | Where-Object { ($ahora - $_.T).TotalSeconds -ge 10 } | Select-Object -Last 1
                    $refUN = $script:upHist | Where-Object { ($ahora - $_.T).TotalSeconds -ge 10 } | Select-Object -Last 1
                    if ($refN -and $refUN -and ($ahora - $refN.T).TotalSeconds -le 20) {
                        $mvN = ($ik - $refN.P) / $refN.P * 100; $sgN = [Math]::Sign($mvN)
                        if ([Math]::Abs($mvN) -ge 0.05 -and $sgN * ($upE - $refUN.Up) -lt 2) {
                            $ladoN = if ($sgN -gt 0) { 'Up' } else { 'Down' }; $askN = if ($sgN -gt 0) { $upE } else { $dnE }
                            if ($askN -ge 10 -and $askN -le 90) {
                                $script:sombraMin = 10; $script:sombraMax = [Math]::Min(90, $askN + 2 - $sgN * ($upE - $refUN.Up) - 0.01)   # SOMBRA
                                Anotar-Practica $m.ticker 'ADELANTO NEAR 0.05' $ladoN $askN $minRE
                                Abrir-Scalp $m.ticker 'ADELANTO NEAR 0.05' $ladoN $askN $minRE
                            }
                        }
                    }
                }
            }
            # 5) VALOR JUSTO: chance del lado con la velocidad actual = Phi(distancia / (sigma * raiz(seg))).
            #    Si Kalshi lo vende 10c+ mas barato que eso (2+ min, 5-95c): compra y aguanta al cierre
            if ($script:sigmaS -gt 0 -and $segRE -ge 120 -and $obj -gt 0) {
                $justoUp = 100 * (Phi ((($pK - $obj) / $obj * 100) / ($script:sigmaS * [Math]::Sqrt($segRE))))
                if ($upE -ge 5 -and $upE -le 95 -and ($justoUp - $upE) -ge 10) { $script:sombraMin = 5; $script:sombraMax = [Math]::Min(95, $justoUp - 10); Anotar-Practica $m.ticker 'VALOR JUSTO' 'Up' $upE $minRE }
                elseif ($dnE -ge 5 -and $dnE -le 95 -and ((100 - $justoUp) - $dnE) -ge 10) { $script:sombraMin = 5; $script:sombraMax = [Math]::Min(95, 90 - $justoUp); Anotar-Practica $m.ticker 'VALOR JUSTO' 'Down' $dnE $minRE }
            }
        } catch { }
        # 7) POLY DIFERENTE (3/12, idea de Zalo al ver RamStocked; solo BTC, plata de mentira): Polymarket tiene el mismo
        #    mercado de BTC de 15 min (mismas ventanas, resuelve con Chainlink). Cada 10 s se lee su precio del Up (punto
        #    medio del libro, API publica y gratis). Si Polymarket le da a un lado 10c+ mas que lo que cobra Kalshi (2+ min,
        #    10-90c), compra ese lado en Kalshi y aguanta al cierre. Todo queda en registros\poly_btc_log.csv para medir otros cortes.
        if ($Moneda -eq 'BTC') {
            try {
                if (-not $script:polyT -or ($ahora - $script:polyT).TotalSeconds -ge 10) {
                    $script:polyT = $ahora
                    if ($script:polyTk -ne $m.ticker) {
                        $script:polyTk = $m.ticker; $script:polyTok = $null
                        $tsP = ([DateTimeOffset]([datetime]$m.close_time).ToUniversalTime()).ToUnixTimeSeconds() - 900
                        $evP = Invoke-RestMethod "https://gamma-api.polymarket.com/events?slug=btc-updown-15m-$tsP" -Headers $h -TimeoutSec 5
                        if ($evP) { $script:polyTok = ($evP[0].markets[0].clobTokenIds | ConvertFrom-Json)[0] }
                    }
                    if ($script:polyTok) {
                        $polyUp = [Math]::Round([double]::Parse((Invoke-RestMethod "https://clob.polymarket.com/midpoint?token_id=$($script:polyTok)" -Headers $h -TimeoutSec 4).mid, $inv) * 100, 1)
                        $upP = [Math]::Round([double]::Parse($m.yes_ask_dollars, $inv) * 100, 1); $dnP = [Math]::Round([double]::Parse($m.no_ask_dollars, $inv) * 100, 1)
                        $minP = (([datetime]$m.close_time).ToUniversalTime() - $ahora.ToUniversalTime()).TotalMinutes
                        $fPo = Join-Path (Split-Path $PSScriptRoot -Parent) "registros\poly_btc_log.csv"
                        if (-not (Test-Path $fPo)) { Add-Content $fPo "hora,ticker,kalshi_up_ask,kalshi_down_ask,poly_up_mid,min_rest" -Encoding UTF8 }
                        Add-Content $fPo ("{0},{1},{2},{3},{4},{5}" -f $ahora.ToString('yyyy-MM-dd HH:mm:ss', $inv), $m.ticker, (F $upP '0.0'), (F $dnP '0.0'), (F $polyUp '0.0'), (F $minP '0.0')) -Encoding UTF8
                        if ($minP -ge 2 -and $polyUp -gt 0 -and $polyUp -lt 100) {
                            if ($upP -ge 10 -and $upP -le 90 -and ($polyUp - $upP) -ge 10) { $script:sombraMin = 10; $script:sombraMax = [Math]::Min(90, $polyUp - 10); Anotar-Practica $m.ticker 'POLY DIFERENTE' 'Up' $upP $minP }
                            elseif ($dnP -ge 10 -and $dnP -le 90 -and ((100 - $polyUp) - $dnP) -ge 10) { $script:sombraMin = 10; $script:sombraMax = [Math]::Min(90, 90 - $polyUp); Anotar-Practica $m.ticker 'POLY DIFERENTE' 'Down' $dnP $minP }
                        }
                    }
                }
            } catch { }
        }
        try { Jar-Revisar $m $btc $pK $obj $ahora } catch { }; try { Jak-Revisar $m $ahora } catch { }   # JAR FLIP / LOCK en sombra (7/12)
        # NEAR BAJADA/SUBIDA SOSTENIDA (29/11): NEAR se movio 0.15%+ en ~2.5-3 min (en el vigia de BTC lo hace la regla de BTC)
        if ($Moneda -ne "BTC" -and $segN3 -ge 150 -and [Math]::Abs($near3) -ge 0.15) {
            $dolN = $p - $nearHist[0].P
            $tN = if ($near3 -gt 0) { "SUBIDA" } else { "BAJADA" }
            $conBtc = if ([Math]::Sign($btc3) -eq [Math]::Sign($near3) -and [Math]::Abs($btc3) -ge 0.05) { "con BTC acompanando" } else { "sin BTC (menos confiable)" }
            Fin "!!! NEAR $tN SOSTENIDA: $(if ($dolN -ge 0) { '+' } else { '-' })`$$(F ([Math]::Abs($dolN)) '0.0000') ($(Pct $near3)) en $([math]::Round($segN3 / 60, 1)) min, $conBtc" $m $pK $obj 0 0
        }

        # Velas cada 15 s (cambian por minuto): asi cada vuelta es mas rapida (29/11)
        if (-not $script:velasT -or ($ahora - $script:velasT).TotalSeconds -ge 15) {
            $script:velas = Invoke-RestMethod (Url-Velas "$Moneda-USD" 60) -Headers $h -TimeoutSec 5
            $script:velasT = $ahora
            # Velocidad actual para CHANCE DE VOLTEAR: desvio de retornos de 1 min (ultimos 15 y 60), la mayor, por raiz(seg)
            try {
                $rS = for ($jj = 1; $jj -le 60; $jj++) { ([double]$script:velas[$jj][4] - [double]$script:velas[$jj + 1][4]) / [double]$script:velas[$jj + 1][4] * 100 }
                $sdV = { param($a) $mm = ($a | Measure-Object -Average).Average; [Math]::Sqrt((($a | ForEach-Object { ($_ - $mm) * ($_ - $mm) }) | Measure-Object -Average).Average) }
                $script:sigmaS = [Math]::Max((& $sdV $rS[0..14]), (& $sdV $rS)) / [Math]::Sqrt(60)
            } catch { }
        }
        $v = $script:velas
        $ult15 = $v[0..14]
        $max = ($ult15 | ForEach-Object { [double]$_[2] } | Measure-Object -Maximum).Maximum
        $min = ($ult15 | ForEach-Object { [double]$_[1] } | Measure-Object -Minimum).Minimum
        $rango = ($max - $min) / $p * 100
        $colchon = if ($rango -gt 0) { [Math]::Abs(($pK - $obj) / $obj * 100) / $rango } else { 0 }
        # LLEVA UN RATO SUBIENDO/BAJANDO (29/11): en las ultimas 5-10 velas de 1 min, al menos 70% cerraron
        # para el mismo lado y el movimiento total es 0.15%+. Avisa como mucho cada 4 min por moneda.
        $umbralT = if ($Moneda -eq "BTC") { 0.07 } else { 0.10 }   # 29/11: BTC se mueve menos que NEAR
        foreach ($nv in 8, 6, 4) {
            $tramoV = $v[0..($nv - 1)]
            $cierres = $tramoV | ForEach-Object { [double]$_[4] }
            $aperturas = $tramoV | ForEach-Object { [double]$_[3] }
            $movV = ($p - $aperturas[$nv - 1]) / $aperturas[$nv - 1] * 100   # hasta el precio en vivo (las velas llegan con atraso)
            $mismos = 0
            for ($i = 0; $i -lt $nv; $i++) { if ([Math]::Sign($cierres[$i] - $aperturas[$i]) -eq [Math]::Sign($movV)) { $mismos++ } }
            # Que sea de a poco, no de golpe: ningun minuto solo puede explicar mas de la mitad del movimiento
            $mayorVela = ($tramoV | ForEach-Object { [Math]::Abs(([double]$_[4] - [double]$_[3]) / [double]$_[3] * 100) } | Measure-Object -Maximum).Maximum
            $deAPoco = $mayorVela -le [Math]::Abs($movV) * 0.6
            if ($deAPoco -and [Math]::Abs($movV) -ge $umbralT -and ($mismos / $nv) -ge 0.65 -and (-not $script:tendT -or ($ahora - $script:tendT).TotalMinutes -ge 4)) {
                $script:tendT = $ahora
                $tV = if ($movV -gt 0) { "SUBIENDO $([char]::ConvertFromUtf32(0x1F4C8))" } else { "BAJANDO $([char]::ConvertFromUtf32(0x1F4C9))" }
                $upT = [double]::Parse($m.yes_ask_dollars, $inv) * 100
                Fin "!!! $Moneda LLEVA $nv MIN $($tV): $(Pct $movV), $mismos de $nv minutos para ese lado | Up $(F $upT '0')c / Down $(F (100 - $upT) '0')c" $m $pK $obj 0 0
            }
        }
        $vols = $v[1..30] | ForEach-Object { [double]$_[5] } | Sort-Object
        $mediana = $vols[[int]($vols.Count / 2)]
        $volAhora = [double]$v[0][5]

        # Dentro de +-0.05% del objetivo es empate tecnico (el ajuste a Kalshi tiene ese margen de error):
        # se mantiene el lado anterior para no avisar cruces falsos
        $distPct = ($pK - $obj) / $obj * 100
        $lado = if ([Math]::Abs($distPct) -lt 0.05 -and $ladoPrev) { $ladoPrev } elseif ($pK -ge $obj) { "Up" } else { "Down" }
        # Registro continuo: cada lectura queda en .tmp para ver la pelicula completa de la ventana
        $upA = [double]::Parse($m.yes_ask_dollars, $inv) * 100
        # Probabilidad medida del lado que va ganando (0 = sin dato). Misma cuenta que kalshi_probabilidad.ps1.
        $probUp = -1; $probN = 0
        try {
            $faltaP = [int][Math]::Round(($cierre - $ahora.ToUniversalTime()).TotalMinutes)
            if ($script:tablaProb.Count -gt 0 -and $faltaP -ge 2 -and $faltaP -le 14 -and $distPct -ne 0) {
                $retP = for ($j = 1; $j -le 60; $j++) { ([double]$v[$j][4] - [double]$v[$j + 1][4]) / [double]$v[$j + 1][4] * 100 }
                $mP = ($retP | Measure-Object -Average).Average
                $sdP = [Math]::Sqrt((($retP | ForEach-Object { ($_ - $mP) * ($_ - $mP) }) | Measure-Object -Average).Average)
                if ($sdP -gt 0) {
                    $zP = [Math]::Abs($distPct) / ($sdP * [Math]::Sqrt($faltaP))
                    $zb = if ($zP -lt 0.3) { 0 } elseif ($zP -lt 0.6) { 1 } elseif ($zP -lt 1) { 2 } elseif ($zP -lt 1.5) { 3 } elseif ($zP -lt 2) { 4 } elseif ($zP -lt 3) { 5 } else { 6 }
                    $tb = if ($faltaP -ge 12) { 0 } elseif ($faltaP -ge 9) { 1 } elseif ($faltaP -ge 6) { 2 } elseif ($faltaP -ge 4) { 3 } else { 4 }
                    $celda = $script:tablaProb["$zb,$tb"]
                    if ($celda) { $probN = $celda[1]; $probUp = if ($distPct -gt 0) { $celda[0] * 100 } else { 100 - $celda[0] * 100 } }
                }
            }
        } catch { $probUp = -1 }
        $cvLog = Chance-Voltear $pK $obj (($cierre - $ahora.ToUniversalTime()).TotalSeconds)
        $linea = "{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f (Hora), $ticker, (F $pK '0.0000'), (F (($pK - $obj) / $obj * 100) '0.000'), (F $colchon '0.00'), (F $upA '0.0'), (F $btc '0.00'), [math]::Round($volAhora), (F $probUp '0.0'), (F $cvLog '0.0')
        if (-not (Test-Path $log)) { "hora,ventana,precio_kalshi,dist_pct,colchon,up_c,btc,vol_min,prob_up,chance_voltear" | Out-File $log -Encoding utf8 }
        $linea | Out-File $log -Append -Encoding utf8
        # Margen alrededor de 0.5 para no avisar por saltos de 0.49 a 0.50
        $zona = if ($colchon -ge 0.55) { "alta" } elseif ($colchon -lt 0.45) { "baja" } elseif ($zonaPrev) { $zonaPrev } else { "baja" }
        $minRest = ($cierre - $ahora.ToUniversalTime()).TotalMinutes

        # NEAR REACCIONO A BTC (pedido de Zalo, 29/11, 2da version): despues de que BTC se mueve y NEAR todavia no
        # lo sigue (BTC continua o movimiento repentino de BTC solo), avisar AL INSTANTE (va primero en la vuelta,
        # a PC y celular) cuando NEAR se mueve 0.08%+ en cualquier direccion, hasta 3 min despues:
        # para el mismo lado que BTC = "lo sigue"; para el otro lado = "al reves de BTC".
        if ($script:pendBTC -and $Moneda -ne "BTC") {
            $edad = ($ahora - $script:pendBTC.T).TotalSeconds
            $movN = ($p - $script:pendBTC.NearRef) / $script:pendBTC.NearRef * 100
            if ($edad -gt 180) { $script:pendBTC = $null }
            elseif ([Math]::Abs($movN) -ge 0.08) {
                $dirN = if ($movN -gt 0) { "SUBE" } else { "BAJA" }
                $dirBt = if ($script:pendBTC.Dir -gt 0) { "subio" } else { "bajo" }
                $script:pendBTC = $null
                $rayo = [char]::ConvertFromUtf32(0x26A1)
                $comoN = if ($dirN -eq $(if ($dirBt -eq "subio") { "SUBE" } else { "BAJA" })) { "NEAR REACCIONO A BTC: lo sigue, NEAR tambien $dirN" } else { "NEAR REACCIONO AL REVES DE BTC: BTC $dirBt pero NEAR $dirN" }
                Fin "!!! $rayo $($comoN) ($(Pct $movN) en $([math]::Round($edad)) s) | NEAR $(Pct $distPct) vs objetivo | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
            }
        }

        # ESTO ESTA DECIDIDO (pedido de Zalo, 30/11): el precio esta tan lejos del objetivo que, aun en el caso rapido,
        # necesitaria el DOBLE (o mas) del tiempo que queda para llegar. Un aviso por ventana; desde 30 s antes del cierre no.
        # 30/11 (2da version): DECIDIDO = chance de que se de vuelta MENOR A 1% con la velocidad actual
        # (medido en 60 dias: con <1% se dio vuelta 0.1% NEAR / 0.2% BTC). Antes era la tabla fija y fallo.
        $ptsD = [Math]::Abs($pK - $obj) / $script:unidadPts
        $restD = $minRest * 60
        $cvD = Chance-Voltear $pK $obj $restD
        $script:cvAhora = $cvD
        if ($script:decididoV -ne $ticker -and $restD -ge 30 -and $ptsD -ge 10 -and $cvD -ge 0 -and $cvD -lt 1) {
            $script:decididoV = $ticker
            $ganaD = if ($pK -ge $obj) { "Up" } else { "Down" }
            $precioG = if ($ganaD -eq "Up") { $upA } else { [double]::Parse($m.no_ask_dollars, $inv) * 100 }
            Fin "!!! $([char]::ConvertFromUtf32(0x1F512)) ESTO ESTA DECIDIDO: gana el $ganaD - $Moneda a $([math]::Round($ptsD)) pts del objetivo, chance de que toque el objetivo menos de 1% (con la velocidad de ahora) | Kalshi $ganaD $(F $precioG '0')c" $m $pK $obj $colchon $btcMin
        }

        # CASH OUT DEL LADO QUE VA GANANDO (pedido de Zalo, 30/11: "iba ganando Down y a ultimo momento se volteo").
        # El vigia no sabe que lado compraste: protege al lado que va ganando, solo si ESTUVO SEGURO en esta ventana
        # (chance de voltear < 10% en algun momento). Avisa cuando:
        #  a) movimiento RARO hacia el objetivo: NEAR (o BTC en su vigia) 0.10%+ en ~30 s en contra del lado que gana
        #  b) se ACERCA MUCHO al objetivo: la chance de voltear paso a 25%+ (estando antes por debajo de 10%)
        # Hasta 3 avisos por ventana, 1 cada 30 s como mucho, y no en los ultimos 10 s.
        $ladoG = if ($pK -ge $obj) { "Up" } else { "Down" }
        if ($script:seguroV -ne "$ticker-$ladoG" -and $cvD -ge 0 -and $cvD -lt 10) { $script:seguroV = "$ticker-$ladoG"; $script:coV = 0 }
        if ($script:seguroV -eq "$ticker-$ladoG" -and $restD -ge 10 -and $script:coV -lt 3 -and (-not $script:coT -or ($ahora - $script:coT).TotalSeconds -ge 30)) {
            $dirG = if ($ladoG -eq "Up") { 1 } else { -1 }
            $contraRaro = ($seg30 -ge 15) -and ($near30 * -$dirG -ge 0.10)
            $cerca = $cvD -ge 25
            if ($contraRaro -or $cerca) {
                $script:coV++; $script:coT = $ahora
                $porque = @(); if ($contraRaro) { $porque += "$Moneda se movio $(Pct $near30) en $([math]::Round($seg30)) s hacia el objetivo" }; if ($cerca) { $porque += "se acerca al objetivo: chance de que lo toque $([math]::Round($cvD))%" }
                $precioL = if ($ladoG -eq "Up") { try { [double]::Parse($m.yes_bid_dollars, $inv) * 100 } catch { $upA } } else { try { [double]::Parse($m.no_bid_dollars, $inv) * 100 } catch { 100 - $upA } }
                Fin "!!! $([char]::ConvertFromUtf32(0x26A0)) CASH OUT? PELIGRO PARA EL $($ladoG): $($porque -join ' + ') | si vendes el $ladoG hoy te dan ~$(F $precioL '0')c | $Moneda a $([math]::Round($ptsD)) pts del objetivo" $m $pK $obj $colchon $btcMin
            }
        }

        # NEAR Y BTC AL CONTRARIO (pedido de Zalo, 29/11): en el ultimo ~1 min NEAR se movio 0.08%+ para un lado
        # y BTC 0.05%+ para el otro. Como mucho un aviso cada 2 min. Si ya no alcanza el tiempo, no llega (como NEAR REACCIONO).
        if ($Moneda -ne "BTC") {
            $refN60 = $nearHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 65 } | Select-Object -First 1
            $refB60 = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 65 } | Select-Object -First 1
            if ($refN60 -and $refB60 -and ($ahora - $refN60.T).TotalSeconds -ge 40) {
                $n60 = ($p - $refN60.P) / $refN60.P * 100; $b60 = ($btc - $refB60.P) / $refB60.P * 100
                if ([Math]::Abs($n60) -ge 0.08 -and [Math]::Abs($b60) -ge 0.05 -and [Math]::Sign($n60) -ne [Math]::Sign($b60) -and (-not $script:divT -or ($ahora - $script:divT).TotalSeconds -ge 120)) {
                    $script:divT = $ahora
                    $txN = if ($n60 -gt 0) { "SUBE" } else { "BAJA" }; $txB = if ($b60 -gt 0) { "SUBE" } else { "BAJA" }
                    Fin "!!! $([char]::ConvertFromUtf32(0x2194)) NEAR Y BTC AL CONTRARIO: NEAR $txN $(Pct $n60) y BTC $txB $(Pct $b60) en $([math]::Round(($ahora - $refN60.T).TotalSeconds)) s | NEAR $(Pct $distPct) vs objetivo | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
                }
            }
        }

        # ALTA PROBABILIDAD (pedido de Zalo, 29/11): la chance MEDIDA de un lado es 80%+ (con 100+ casos parecidos)
        # Y Kalshi lo vende 5c+ mas barato que esa chance. Si Kalshi ya lo cobra, no avisa (medido: con 80%+ Kalshi
        # ya cobraba ~92c en NEAR y ~87c en BTC, casi sin ganancia). Un aviso por ventana y por lado.
        if ($probUp -ge 0 -and $probN -ge 100) {
            $ladoP = if ($probUp -ge 50) { "Up" } else { "Down" }
            $pLado = if ($ladoP -eq "Up") { $probUp } else { 100 - $probUp }
            $precioLado = if ($ladoP -eq "Up") { $upA } else { [double]::Parse($m.no_ask_dollars, $inv) * 100 }
            $claveP = "$ticker-$ladoP"
            if ($pLado -ge 80 -and $precioLado -le $pLado - 5 -and $precioLado -gt 0 -and $script:probAvisada -ne $claveP) {
                $script:probAvisada = $claveP
                $script:sombraMin = 1; $script:sombraMax = $pLado - 5   # SOMBRA: Kalshi 5c+ mas barato que la chance
                Fin "!!! $([char]::ConvertFromUtf32(0x1F3AF)) ALTA PROBABILIDAD: $ladoP $(F $pLado '0')% (medido en $probN casos parecidos) y Kalshi lo vende a $(F $precioLado '0')c = $(F ($pLado - $precioLado) '0')c mas barato | $Moneda $(Pct $distPct) vs objetivo | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
            }
        }

        # CASH OUT DESPUES DEL TREN (pedido de Zalo, 29/11): desde que avisa el tren hasta que cierra la ventana,
        # en CADA vuelta (2-3 s) se mira si hay un cambio feo en contra del lado del tren. Va primero porque es lo mas urgente.
        # Cambio feo = cualquiera de estos (recien a partir de 15 s despues del tren, para no saltar por ruido):
        #  a) BTC va en contra 0.07%+ en ~30 s
        #  b) BTC devolvio 0.10%+ desde su mejor punto despues del tren
        #  c) el lado del tren vale (lo que te pagan si vendes) 15c+ menos que cuando aviso el tren
        #  d) el precio cruzo el objetivo hacia el otro lado (fuera del empate de +-0.05%)
        # Maximo 2 avisos por tren: el segundo solo si el lado cayo otros 10c despues del primero.
        if ($script:tren) {
            $tr = $script:tren
            $bidUp = try { [double]::Parse($m.yes_bid_dollars, $inv) * 100 } catch { $upA }
            $bidDn = try { [double]::Parse($m.no_bid_dollars, $inv) * 100 } catch { 100 - $upA }
            $valor = if ($tr.Lado -eq "Up") { $bidUp } else { $bidDn }
            if ($tr.Dir -gt 0) { if ($btc -gt $tr.Mejor) { $tr.Mejor = $btc } } else { if ($btc -lt $tr.Mejor) { $tr.Mejor = $btc } }
            $devuelto = ($btc - $tr.Mejor) / $tr.Mejor * 100 * -$tr.Dir      # positivo = BTC devolvio en contra del tren
            $contra30 = $btc30 * -$tr.Dir
            $edadT = ($ahora - $tr.T).TotalSeconds
            $cruzo = ($tr.Lado -eq "Up" -and $distPct -le -0.05) -or ($tr.Lado -eq "Down" -and $distPct -ge 0.05)
            $motivos = @()
            # 29/11 (pedido de Zalo): mas duro, saltaba despues de casi cada tren por rebotes normales.
            # Antes: 0.07% en 30 s / 0.10% devuelto / 15c. Ahora: 0.12% en 30 s / 0.15% devuelto / 20c, y espera 30 s.
            if ($seg30 -ge 15 -and $contra30 -ge 0.12) { $motivos += "BTC va en contra $(Pct $btc30) en $([math]::Round($seg30)) s" }
            if ($devuelto -ge 0.15) { $motivos += "BTC devolvio $(Pct ($devuelto * -$tr.Dir)) desde su mejor punto" }
            if ($valor -le $tr.Entrada - 20) { $motivos += "el $($tr.Lado) bajo de ~$(F $tr.Entrada '0')c a ~$(F $valor '0')c" }
            if ($cruzo) { $motivos += "$Moneda cruzo el objetivo al otro lado ($(Pct $distPct))" }
            $toca = ($tr.Avisos -eq 0) -or ($tr.Avisos -eq 1 -and $valor -le $tr.ValorAviso - 10)
            if ($edadT -ge 30 -and $motivos.Count -gt 0 -and $toca) {
                $tr.Avisos++; $tr.ValorAviso = $valor
                if ($tr.Avisos -ge 2) { $script:tren = $null }
                $extra = if ($tr.Avisos -ge 2) { " (2do aviso: SIGUE EMPEORANDO)" } else { "" }
                Fin "!!! $([char]::ConvertFromUtf32(0x26A0)) CASH OUT$($extra): CAMBIO FEO EN CONTRA DEL TREN ($($tr.Lado)) - $($motivos -join ' + ') | vender hoy te da ~$(F $valor '0')c (el tren aviso a ~$(F $tr.Entrada '0')c) | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
            }
        }

        # PRIORIDAD: movimiento repentino (pedido de Zalo, 28/11). NEAR se mueve mas de 0.15% en ~30 s,
        # o BTC mas de 0.10% en ~30 s. Se avisa enseguida con la comparacion NEAR vs BTC.
        # 29/11: en el vigia de BTC no hay NEAR para comparar (antes decia "BTC (BTC todavia no reacciona)"): ahi solo se dice cuanto se movio BTC.
        # Y en el ultimo medio minuto de la ventana no se avisa (el mercado ya esta definido, ej. Up 100c).
        if ($Moneda -eq "BTC" -and $seg30 -ge 15 -and $minRest -ge 0.5 -and [Math]::Abs($btc30) -gt 0.07) {
            $dirR = if ($btc30 -gt 0) { "SUBE" } else { "BAJA" }
            # 30/11 (pedido de Zalo, enfocado en NEAR): 0.10%+ en ~30 s = BTC DRASTICO, el unico movimiento de BTC que se notifica
            $dra = if ([Math]::Abs($btc30) -ge 0.10) { "$(if ($btc30 -gt 0) { [char]::ConvertFromUtf32(0x1F680) } else { [char]::ConvertFromUtf32(0x1F6A8) }) BTC DRASTICO - " } else { "" }
            Fin "!!! $($dra)MOVIMIENTO REPENTINO: BTC $dirR $(Pct $btc30) en $([math]::Round($seg30)) s (mira si NEAR lo sigue)" $m $pK $obj $colchon $btcMin
        }
        if ($Moneda -ne "BTC" -and $seg30 -ge 15 -and $minRest -ge 0.5 -and ([Math]::Abs($near30) -gt 0.10 -or [Math]::Abs($btc30) -gt 0.07)) {
            $quien = if ([Math]::Abs($near30) -gt 0.10 -and [Math]::Abs($btc30) -gt 0.05 -and [Math]::Sign($near30) -eq [Math]::Sign($btc30)) { "NEAR y BTC JUNTOS" }
                     elseif ([Math]::Abs($near30) -gt 0.10) { "NEAR SOLO (BTC no acompana)" } else { "BTC (NEAR todavia no reacciona)" }
            $dir = if (($near30 + $btc30) -gt 0) { "SUBE" } else { "BAJA" }
            # BTC salto y NEAR todavia no: queda pendiente para avisar en cuanto NEAR reaccione (29/11)
            if ($quien -match 'todavia no reacciona' -and -not $script:pendBTC) { $script:pendBTC = [pscustomobject]@{ Dir = [Math]::Sign($btc30); T = $ahora; NearRef = $p; Tipo = "REPENTINO" } }
            Fin "!!! MOVIMIENTO REPENTINO: $dir - $quien. NEAR $(Pct $near30) y BTC $(Pct $btc30) en $([math]::Round($seg30)) s" $m $pK $obj $colchon $btcMin
        }
        # BUENA OPORTUNIDAD (pedido de Zalo, 29/11) = las reglas v2 que se pueden medir solas, todas juntas:
        #  1) temprano: minuto 1 a 5 de la ventana   2) el lado cuesta 40-65c
        #  3) NEAR y BTC se movieron juntos >0.05% en ~2-3 min (en el vigia de BTC: BTC >0.07%)
        #  4) el precio ya esta de ese lado del objetivo   5) sin volumen raro en el ultimo minuto
        # Una sola vez por ventana. OJO medido: la senal "juntos" acierta ~76% pero el precio suele cobrarlo.
        $minDesde = 15 - $minRest
        if (-not $script:oportAvisada -and $minDesde -ge 1 -and $minDesde -le 5 -and $segN3 -ge 90) {
            $ladoO = if ($near3 -gt 0) { "Up" } else { "Down" }
            $precioO = if ($ladoO -eq "Up") { $upA } else { 100 - $upA }
            $juntosO = if ($Moneda -eq "BTC") { [Math]::Abs($btc3) -gt 0.07 } else { [Math]::Abs($near3) -gt 0.05 -and [Math]::Abs($btc3) -gt 0.05 -and [Math]::Sign($near3) -eq [Math]::Sign($btc3) }
            $ladoOK = ($ladoO -eq "Up" -and $distPct -ge 0.03) -or ($ladoO -eq "Down" -and $distPct -le -0.03)
            $volOK = -not ($mediana -gt 0 -and $volAhora -gt 10 * $mediana -and $volAhora -gt 5000)
            if ($juntosO -and $precioO -ge 40 -and $precioO -le 65 -and $ladoOK -and $volOK) {
                $script:oportAvisada = $true
                $quienO = if ($Moneda -eq "BTC") { "BTC $(Pct $btc3) en ~3 min" } else { "NEAR $(Pct $near3) y BTC $(Pct $btc3) juntos en ~3 min" }
                Fin "!!! $([char]::ConvertFromUtf32(0x2705)) BUENA OPORTUNIDAD en $($Moneda): $ladoO a ~$(F $precioO '0')c | minuto $(F $minDesde '0.0') | $quienO | ya $(Pct $distPct) del lado $ladoO | reglas 1-5 OK, define tu salida (regla 6)" $m $pK $obj $colchon $btcMin
            }
        }
        # SEGUIMIENTO DESPUES DEL TREN: hasta 3 avisos en 3 min, cada vez que BTC se mueve 0.05%+ desde el ultimo punto.
        # Dice si REBOTA (contra el tren) o SIGUE (a favor del tren).
        if ($script:seguir) {
            $edadS = ($ahora - $script:seguir.T).TotalSeconds
            $movS = ($btc - $script:seguir.Ref) / $script:seguir.Ref * 100
            if ($edadS -gt 180 -or $script:seguir.N -ge 3) { $script:seguir = $null }
            elseif ([Math]::Abs($movS) -ge 0.05) {
                $dolS = $btc - $script:seguir.Ref
                $dolSTxt = "$(if ($dolS -ge 0) { '+' } else { '-' })`$$([math]::Round([Math]::Abs($dolS)))"
                $que = if ([Math]::Sign($movS) -eq $script:seguir.Dir) { if ($script:seguir.Dir -lt 0) { "SIGUE CAYENDO" } else { "SIGUE SUBIENDO" } } else { "REBOTA (va en contra del tren)" }
                $script:seguir.Ref = $btc; $script:seguir.N++
                $precioUpS = "Up $(F $upA '0')c / Down $(F (100 - $upA) '0')c"
                Fin "!!! SEGUIMIENTO TREN #$($script:seguir.N): BTC $que $dolSTxt ($(Pct $movS)) | $Moneda $precioUpS | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
            }
        }
        # OPORTUNIDAD DE SUBIRSE AL TREN (pedido de Zalo, 29/11): BTC se mueve FEO (0.10%+ en ~30 s, o 0.12%+ en ~2 min)
        # y el lado de NEAR que iria con BTC TODAVIA esta barato (65c o menos), con 4+ minutos por delante.
        $refT = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 125 } | Select-Object -First 1
        $btcT = if ($refT) { ($btc - $refT.P) / $refT.P * 100 } else { 0 }
        $fuerte = ([Math]::Abs($btc30) -ge 0.07) -or ([Math]::Abs($btcT) -ge 0.10)   # 29/11: mas sensible (antes 0.10 / 0.12)
        if ($fuerte -and $minRest -ge 4) {
            $dirB = if ([Math]::Abs($btc30) -ge 0.07) { [Math]::Sign($btc30) } else { [Math]::Sign($btcT) }
            $ladoTren = if ($dirB -gt 0) { "Up" } else { "Down" }
            $precioTren = if ($ladoTren -eq "Up") { $upA } else { 100 - $upA }
            if ($precioTren -le 65 -and $precioTren -ge 15) {
                $script:sombraMin = 15; $script:sombraMax = 65   # SOMBRA: rango del tren
                if ([Math]::Abs($btc30) -ge 0.07) { $dol = $btc - $refB30.P; $mov = "$(Pct $btc30) en 30 s" } else { $dol = $btc - $refT.P; $mov = "$(Pct $btcT) en 2 min" }
                $dolTxt = "$(if ($dol -ge 0) { '+' } else { '-' })`$$([math]::Round([Math]::Abs($dol)))"
                $titulo = if ($dirB -gt 0) { "$([char]::ConvertFromUtf32(0x1F680))$([char]::ConvertFromUtf32(0x1F4C8)) BTC SE DISPARO $dolTxt ($mov)" } else { "$([char]::ConvertFromUtf32(0x1F6A8))$([char]::ConvertFromUtf32(0x1F4C9)) BTC SE DESPLOMO $dolTxt ($mov)" }
                # Despues del tren, seguir el SIGUIENTE movimiento de BTC por 3 min (pedido de Zalo, 29/11)
                if (-not $script:seguir) { $script:seguir = [pscustomobject]@{ Dir = $dirB; T = $ahora; Ref = $btc; N = 0 } }
                # TREN FUERTE (pedido de Zalo, 29/11: al celular y a la PC solo lo de maxima importancia). Todo junto:
                #  a) BTC se movio MAS: 0.10%+ en ~30 s o 0.15%+ en ~2 min
                #  b) el precio YA esta del lado del tren (0.03%+ pasado el objetivo hacia ese lado)
                #  c) en el vigia de NEAR: NEAR acompana (0.05%+ en 30 s o 0.10%+ en ~3 min, para el mismo lado)
                # Los trenes comunes siguen quedando en el registro, pero ya no avisan.
                $acompana = ($Moneda -eq "BTC") -or (([Math]::Sign($near30) -eq $dirB -and [Math]::Abs($near30) -ge 0.05) -or ([Math]::Sign($near3) -eq $dirB -and [Math]::Abs($near3) -ge 0.10))
                $esFuerte = (([Math]::Abs($btc30) -ge 0.10 -and [Math]::Sign($btc30) -eq $dirB) -or ([Math]::Abs($btcT) -ge 0.15 -and [Math]::Sign($btcT) -eq $dirB)) -and ($distPct * $dirB -ge 0.03) -and $acompana
                $marca = if ($esFuerte) { "$([char]::ConvertFromUtf32(0x1F525)) TREN FUERTE - " } else { "" }
                # Queda anotado el tren para vigilar el CASH OUT hasta el cierre, solo si fue FUERTE (el que te llega)
                if ($esFuerte -and (-not $script:tren -or $script:tren.Lado -ne $ladoTren)) { $script:tren = [pscustomobject]@{ Lado = $ladoTren; Dir = $dirB; T = $ahora; Entrada = $precioTren; Mejor = $btc; Avisos = 0; ValorAviso = 0 } }
                Fin "!!! $marca$titulo - SUBETE AL TREN DE NEAR: $ladoTren todavia a ~$(F $precioTren '0')c | NEAR $(Pct $distPct) vs objetivo | quedan $(F $minRest '0.0') min" $m $pK $obj $colchon $btcMin
            }
        }
        # LO MISMO PERO PARA EL MERCADO DE BTC 15 MIN (pedido de Zalo, 29/11): BTC se mueve feo y en Kalshi
        # el lado de BTC que iria con ese movimiento todavia esta barato (15-65c), con 4+ min por delante.
        # (Si el vigia ya es de BTC, el tren de arriba ya es el de BTC: no se duplica.)
        if ($false -and $fuerte -and $Moneda -ne "BTC") {   # 29/11: apagado, el tren de BTC lo avisa el vigia de BTC (evita duplicados)
            try {
                $mB = (Invoke-RestMethod "$kalshi/markets?series_ticker=KXBTC15M&status=open&limit=5" -Headers $h -TimeoutSec 4).markets | Sort-Object { [datetime]$_.close_time } | Select-Object -First 1
                $minB = (([datetime]$mB.close_time).ToUniversalTime() - $ahora.ToUniversalTime()).TotalMinutes
                $objB = [double]$mB.floor_strike
                if ($objB -gt 0 -and $minB -ge 4) {
                    $dirB2 = if ([Math]::Abs($btc30) -ge 0.07) { [Math]::Sign($btc30) } else { [Math]::Sign($btcT) }
                    $ladoB = if ($dirB2 -gt 0) { "Up" } else { "Down" }
                    $upB = [double]::Parse($mB.yes_ask_dollars, $inv) * 100
                    $precioB = if ($ladoB -eq "Up") { $upB } else { [double]::Parse($mB.no_ask_dollars, $inv) * 100 }
                    if ($precioB -le 65 -and $precioB -ge 15) {
                        $script:sombraMin = 15; $script:sombraMax = 65   # SOMBRA: rango del tren
                        if ([Math]::Abs($btc30) -ge 0.07) { $dolB = $btc - $refB30.P; $movB = "$(Pct $btc30) en 30 s" } else { $dolB = $btc - $refT.P; $movB = "$(Pct $btcT) en 2 min" }
                        $dolBTxt = "$(if ($dolB -ge 0) { '+' } else { '-' })`$$([math]::Round([Math]::Abs($dolB)))"
                        $tituloB = if ($dirB2 -gt 0) { "$([char]::ConvertFromUtf32(0x1F680))$([char]::ConvertFromUtf32(0x1F4C8)) BTC SE DISPARO $dolBTxt ($movB)" } else { "$([char]::ConvertFromUtf32(0x1F6A8))$([char]::ConvertFromUtf32(0x1F4C9)) BTC SE DESPLOMO $dolBTxt ($movB)" }
                        $distB = ($btc - $objB) / $objB * 100
                        Fin "!!! $tituloB - SUBETE AL TREN DE BTC: $ladoB de BTC todavia a ~$(F $precioB '0')c | BTC $(Pct $distB) vs su objetivo ($(F $objB '0')) | quedan $(F $minB '0.0') min" $m $pK $obj $colchon $btcMin
                    }
                }
            } catch { if ($_.Exception.Message -eq 'SIGUE') { throw } }
        }
        # BTC en BAJADA o SUBIDA CONTINUA (pedido de Zalo, 29/11): en ~2 min BTC se movio 0.10% o mas
        # y al menos 70% de los pasos de 5 s fueron para ese mismo lado (no un solo empujon)
        $ref2 = $btcHist | Where-Object { ($ahora - $_.T).TotalSeconds -le 125 } | Select-Object -First 1
        if ($Moneda -ne "BTC" -and $ref2 -and ($ahora - $ref2.T).TotalSeconds -ge 60) {
            $btc2 = ($btc - $ref2.P) / $ref2.P * 100
            $tramo = @($btcHist | Where-Object { $_.T -ge $ref2.T })
            $pasos = 0; $aFavor = 0
            for ($i = 1; $i -lt $tramo.Count; $i++) {
                $d = $tramo[$i].P - $tramo[$i - 1].P
                if ($d -ne 0) { $pasos++; if ([Math]::Sign($d) -eq [Math]::Sign($btc2)) { $aFavor++ } }
            }
            if ([Math]::Abs($btc2) -ge 0.08 -and $pasos -ge 5 -and ($aFavor / $pasos) -ge 0.6) {
                $tipoB = if ($btc2 -gt 0) { "SUBIDA" } else { "BAJADA" }
                $sigue = if ([Math]::Sign($near30) -eq [Math]::Sign($btc2)) { "NEAR lo esta siguiendo" } else { "NEAR todavia no lo sigue" }
                # Si NEAR todavia no reacciona, queda pendiente: se avisa cuando NEAR empiece a seguir a BTC (29/11)
                if ($sigue -match "todavia" -and -not $script:pendBTC) { $script:pendBTC = [pscustomobject]@{ Dir = [Math]::Sign($btc2); T = $ahora; NearRef = $p; Tipo = $tipoB } }
                Fin "!!! BTC EN $tipoB CONTINUA: $(Pct $btc2) en $([math]::Round(($ahora - $ref2.T).TotalSeconds)) s, $aFavor de $pasos pasos para ese lado. $sigue" $m $pK $obj $colchon $btcMin
            }
        }
        # El MERCADO de Kalshi se mueve fuerte (el Up cambia 15c o mas en ~30 s), aunque NEAR casi no se mueva
        $mktHist.Add([pscustomobject]@{ T = $ahora; P = $upA })
        while ($mktHist.Count -gt 0 -and ($ahora - $mktHist[0].T).TotalSeconds -gt 35) { $mktHist.RemoveAt(0) }
        $dMkt = $upA - $mktHist[0].P
        if (($ahora - $mktHist[0].T).TotalSeconds -ge 15 -and [Math]::Abs($dMkt) -ge 15) {
            $hacia = if ($dMkt -gt 0) { "Up" } else { "Down" }
            Fin "!!! EL MERCADO SE MOVIO FUERTE hacia el $($hacia): el Up paso de $(F $mktHist[0].P '0')c a $(F $upA '0')c en 30 s" $m $pK $obj $colchon $btcMin
        }
        # Estrategia de Zalo (28/11): REBOTE A FAVOR DE LA TENDENCIA. Si un lado viene ganando claro (colchon >= 0.5)
        # y su precio en Kalshi cae 10c o mas desde su maximo de los ultimos 2 min, pero NEAR sigue del mismo lado
        # del objetivo y BTC no se dio vuelta, avisar: ese lado esta "en oferta" por un rato.
        $precioFav = if ($lado -eq "Up") { $upA } else { 100 - $upA }
        $favHist.Add([pscustomobject]@{ T = $ahora; Lado = $lado; P = $precioFav; C = $colchon })
        while ($favHist.Count -gt 0 -and ($ahora - $favHist[0].T).TotalSeconds -gt 120) { $favHist.RemoveAt(0) }
        $previos = @($favHist | Where-Object { $_.Lado -eq $lado -and $_.C -ge 0.5 })
        if ($previos.Count -ge 3 -and $minRest -gt 3) {
            $maxFav = ($previos | Measure-Object P -Maximum).Maximum
            $btcContra = ($lado -eq "Up" -and $btcMin -lt -0.05) -or ($lado -eq "Down" -and $btcMin -gt 0.05)
            if ($maxFav - $precioFav -ge 10 -and [Math]::Abs($distPct) -gt 0.08 -and -not $btcContra) {
                Fin "REBOTE A FAVOR DE TENDENCIA: el $lado bajo de $(F $maxFav '0')c a $(F $precioFav '0')c pero NEAR sigue del lado $lado ($(Pct $distPct)) y BTC no se dio vuelta" $m $pK $obj $colchon $btcMin
            }
        }
        # Estrategia de Zalo: avisar cuando el precio se ACERCA al objetivo (+-0.15%) con tiempo por delante,
        # porque ahi los dos lados cuestan ~50c y BTC dice hacia donde se puede inclinar
        # Para no avisar por idas y vueltas en el borde: tiene que venir de lejos (>0.20%), entrar a <0.15%,
        # y se avisa una sola vez por ventana (se guarda en registros\.cerca_avisada)
        $cerca = [Math]::Abs($distPct) -lt 0.15
        $lejos = [Math]::Abs($distPct) -gt 0.20
        $marca = Join-Path (Split-Path $log) ".cerca_avisada"
        $yaAvisada = (Test-Path $marca) -and ((Get-Content $marca -Raw).Trim() -eq $ticker)
        if ($cercaPrev -eq $false -and $cerca -and -not $yaAvisada -and $minRest -gt 5) {
            $ticker | Out-File $marca -Encoding utf8
            $dir = if ($btc3 -gt 0.05) { "BTC SUBE en los ultimos $([math]::Round($btcSeg / 60, 1)) min ($(Pct $btc3)): se inclinaria al Up" } elseif ($btc3 -lt -0.05) { "BTC BAJA en los ultimos $([math]::Round($btcSeg / 60, 1)) min ($(Pct $btc3)): se inclinaria al Down" } else { "BTC plano en los ultimos $([math]::Round($btcSeg / 60, 1)) min ($(Pct $btc3)): sin direccion clara" }
            Fin "NEAR SE ACERCA AL OBJETIVO ($(Pct $distPct)). $dir" $m $pK $obj $colchon $btcMin
        }
        if ($lejos) { $cercaPrev = $false } elseif ($cerca) { $cercaPrev = $true }
        if ($ladoPrev -and $lado -ne $ladoPrev) { Fin "!!! $([char]::ConvertFromUtf32(0x1F504)) CAMBIO DE LADO: el precio cruzo el objetivo, ahora gana el $lado ($Moneda $(Pct $distPct) vs objetivo)" $m $pK $obj $colchon $btcMin }
        # Solo se avisa el cambio de zona si el lado tambien se sostiene (evita el ida y vuelta de BTC):
        # se exige que el colchon cruce y se mantenga en dos lecturas seguidas
        if ($zonaPrev -and $zona -ne $zonaPrev -and $zona -eq $zonaPend) {
            $txt = if ($zona -eq "alta") { "el colchon real paso de 0.5 (ventaja clara para el $lado)" } else { "el colchon real bajo de 0.5 (vuelve a ser moneda al aire)" }
            Fin $txt $m $pK $obj $colchon $btcMin
        }
        # La vela que ya estaba al arrancar no se avisa (evita repetir la alerta al relanzar)
        if ($null -eq $velaInicio) { $velaInicio = $v[0][0] }
        # Una sola alerta de volumen por vela (antes se repetia la misma vela cada 45 s)
        if ($v[0][0] -ne $velaInicio -and $v[0][0] -ne $script:velaVolAvisada -and $mediana -gt 0 -and $volAhora -gt 10 * $mediana -and $volAhora -gt 5000) {
            $script:velaVolAvisada = $v[0][0]; Fin "volumen anormal en el ultimo minuto ($([math]::Round($volAhora)) vs ~$([math]::Round($mediana)) normal): compra o venta gigante" $m $pK $obj $colchon $btcMin }
        if ([Math]::Abs($btcMin) -gt 0.2) { Fin "BTC se movio $(Pct $btcMin) en un minuto" $m $pK $obj $colchon $btcMin }
        if ($minRest -le 2 -and -not $script:avisado2min) { $script:avisado2min = $true; Fin "quedan 2 minutos: resumen final" $m $pK $obj $colchon $btcMin }

        if ($zonaPrev -and $zona -ne $zonaPrev) { $zonaPend = $zona } else { $zonaPend = $null; $zonaPrev = $zona }
        $ladoPrev = $lado
    } catch {
        # Modo continuo: despues de avisar se guarda el estado nuevo para no repetir la misma alerta
        if ($_.Exception.Message -eq 'SIGUE') {
            if ($lado) { $ladoPrev = $lado }
            if ($zona) { $zonaPrev = $zona; $zonaPend = $null }
            if ($lejos) { $cercaPrev = $false } elseif ($cerca) { $cercaPrev = $true }
        }
    }
    Start-Sleep $Segundos
}
Write-Output "Sin novedades importantes hasta las $(Hora)."










