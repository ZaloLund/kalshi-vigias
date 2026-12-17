# btc_segundo.ps1 - VELAS AL SEGUNDO para Zeta (9/12, pedido de Zalo: «la idea es que los vea al segundo»). Plata de MENTIRA.
# Escucha el canal publico «matches» de Coinbase (WebSocket, sin clave): cada operacion real de BTC-USD con su precio, tamano
# y hora. Arma las velas de 1 min (apertura, maximo, minimo, cierre y VOLUMEN real) y cada segundo deja las ultimas 30 en
# registros/.btc_ws_velas.csv, que Zeta usa en vez de /candles para los minutos recientes (la vela que cierra se ve al segundo).
# Ademas, cada ~1 s lee el ultimo precio de Kraken y Bitstamp y deja un INDICE PROXY (promedio Coinbase + Kraken + Bitstamp,
# como CF Benchmarks, con el que liquida Kalshi) en registros/.btc_ws_estado.csv, junto con la demora medida del feed.
# Uso: btc_segundo.ps1 [-Minutos 60] [-Dir registros]
param([int]$Minutos = 60, [string]$Dir = '')
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not $Dir) { $Dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
$fV = Join-Path $Dir '.btc_ws_velas.csv'; $fE = Join-Path $Dir '.btc_ws_estado.csv'
$h = @{ 'User-Agent' = 'vigia-script' }
$fin = (Get-Date).AddMinutes($Minutos)
$velas = New-Object 'System.Collections.Generic.SortedDictionary[long,double[]]'   # minuto unix -> o,h,l,c,v
$script:ini = 0; $demoras = New-Object System.Collections.Generic.List[double]; $ultP = 0.0; $ultT = [DateTimeOffset]::MinValue
$kr = 0.0; $bs = 0.0; $tExt = [datetime]::MinValue; $tEsc = [datetime]::MinValue; $nMsg = 0

# 16/12: si justo lo esta leyendo otro (Zeta o zeta_promedio) reintenta; antes el choque cortaba la conexion y se perdia un minuto de velas. Si no puede, queda para el segundo siguiente.
function Guardar-Atomico([string]$f, [string]$txt) { $t = "$f.tmp"; for ($i = 0; $i -lt 8; $i++) { try { [IO.File]::WriteAllText($t, $txt); Move-Item $t $f -Force; return } catch { Start-Sleep -Milliseconds 15 } } }

function Conectar {
    $ws = New-Object System.Net.WebSockets.ClientWebSocket
    $ws.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20)
    $ws.ConnectAsync([Uri]'wss://ws-feed.exchange.coinbase.com', [Threading.CancellationToken]::None).Wait(10000) | Out-Null
    $sub = [Text.Encoding]::UTF8.GetBytes('{"type":"subscribe","product_ids":["BTC-USD"],"channels":["matches"]}')
    $ws.SendAsync((New-Object ArraySegment[byte] (, $sub)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait(5000) | Out-Null
    # el primer minuto queda a medias: solo se usan los minutos que empiezan despues de conectar
    $script:ini = [long]([Math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 60) * 60)
    [Console]::Out.WriteLine("btc_segundo: conectado a las $(Get-Date -Format HH:mm:ss)")
    $ws
}

$ws = $null; $buf = New-Object byte[] 65536; $sb = New-Object Text.StringBuilder; $tarea = $null
while ((Get-Date) -lt $fin) {
    try {
        if (-not $ws -or $ws.State -ne 'Open') { if ($ws) { $ws.Dispose() }; $ws = Conectar; $tarea = $null }
        if (-not $tarea) { $tarea = $ws.ReceiveAsync((New-Object ArraySegment[byte] (, $buf)), [Threading.CancellationToken]::None) }
        if ($tarea.Wait(200)) {
            $r = $tarea.Result; $tarea = $null
            [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Count))
            if ($r.EndOfMessage) {
                $m = $sb.ToString(); [void]$sb.Clear()
                if ($m -match '"type":"(last_)?match"' -and $m -match '"price":"([0-9.]+)"' ) {
                    $p = [double]::Parse($Matches[1], $inv)
                    $s = if ($m -match '"size":"([0-9.]+)"') { [double]::Parse($Matches[1], $inv) } else { 0 }
                    $t = if ($m -match '"time":"([^"]+)"') { [DateTimeOffset]::Parse($Matches[1], $inv) } else { [DateTimeOffset]::UtcNow }
                    $nMsg++; $ultP = $p; $ultT = $t
                    $demoras.Add(([DateTimeOffset]::UtcNow - $t).TotalSeconds); if ($demoras.Count -gt 300) { $demoras.RemoveAt(0) }
                    $mn = [long]([Math]::Floor($t.ToUnixTimeSeconds() / 60) * 60)
                    if ($mn -gt $script:ini) {
                        if ($velas.ContainsKey($mn)) { $v = $velas[$mn]; if ($p -gt $v[1]) { $v[1] = $p }; if ($p -lt $v[2]) { $v[2] = $p }; $v[3] = $p; $v[4] += $s }
                        else { $velas[$mn] = [double[]]@($p, $p, $p, $p, $s) }
                        while ($velas.Count -gt 40) { $k = @($velas.Keys)[0]; [void]$velas.Remove($k) }
                    }
                }
            }
        }
        # indice proxy: Kraken y Bitstamp cada ~1 s
        if (((Get-Date) - $tExt).TotalMilliseconds -ge 1000) {
            $tExt = Get-Date
            try { $k = Invoke-RestMethod 'https://api.kraken.com/0/public/Ticker?pair=XBTUSD' -Headers $h -TimeoutSec 2; $kr = [double]::Parse($k.result.XXBTZUSD.c[0], $inv) } catch { $kr = 0 }
            try { $b = Invoke-RestMethod 'https://www.bitstamp.net/api/v2/ticker/btcusd/' -Headers $h -TimeoutSec 2; $bs = [double]::Parse($b.last, $inv) } catch { $bs = 0 }
        }
        if (((Get-Date) - $tEsc).TotalMilliseconds -ge 1000 -and $ultP -gt 0) {
            $tEsc = Get-Date
            $l = New-Object Text.StringBuilder; [void]$l.AppendLine('t,low,high,open,close,vol')
            foreach ($kv in $velas.GetEnumerator()) { $v = $kv.Value; [void]$l.AppendLine(('{0},{1},{2},{3},{4},{5}' -f $kv.Key, $v[2], $v[1], $v[0], $v[3], $v[4])) }
            Guardar-Atomico $fV $l.ToString()
            $ps = @($ultP) + @(@($kr, $bs) | Where-Object { $_ -gt 0 -and [Math]::Abs($_ / $ultP - 1) -lt 0.02 })
            $idx = ($ps | Measure-Object -Average).Average
            $dm = @($demoras | Sort-Object); $med = if ($dm.Count) { $dm[[int]($dm.Count / 2)] } else { -1 }
            Guardar-Atomico $fE ("hora_utc,coinbase,kraken,bitstamp,indice,fuentes,ult_operacion_utc,demora_mediana_s,mensajes`r`n{0},{1},{2},{3},{4},{5},{6},{7},{8}" -f [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fZ', $inv), $ultP, $kr, $bs, ([Math]::Round($idx, 2)), $ps.Count, $ultT.ToString('yyyy-MM-ddTHH:mm:ss.fZ', $inv), ([Math]::Round($med, 3)), $nMsg)
        }
    } catch { Write-Output "btc_segundo error: $($_.Exception.Message)"; if ($ws) { try { $ws.Dispose() } catch { } }; $ws = $null; $tarea = $null; Start-Sleep -Seconds 2 }
}
if ($ws) { try { $ws.Dispose() } catch { } }
Write-Output "btc_segundo: apagado a las $(Get-Date -Format 'HH:mm:ss'), $nMsg operaciones"
