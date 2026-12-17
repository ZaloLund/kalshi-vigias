# zeta_auto.ps1 - INTERRUPTOR, la parte en vivo (16/12, pedido de Zalo: que opere sola; plata de MENTIRA). Lo carga zeta.ps1.
# zeta_interruptor.ps1 prende (ENTRA) una pareja senal + salida solo si pasa TODO el filtro; aca se compra, se vende y se APAGA sola.
#   Compra: cuando la sombra anota la 1.a de esa senal en la ventana, al mismo ask, a 1/16 de la banca (sin recargas). Una a la vez.
#   Vende : con la salida que se midio (las mismas reglas de zeta_salidas.ps1). Se apaga (SALE) si despues de 30 compras esta en negativo,
#           o antes si perdio 20% de la banca con la que entro. Vuelve a sombra y necesita casos nuevos. Sin archivo o con error: no compra.
$fInt = Join-Path $reg 'zeta_interruptor.csv'; $script:autoVivas = @{}; $script:autoT = [datetime]::MinValue; $script:autoVisto = @{}; $script:autoVela = 0
function Auto-Leer([switch]$Ya) {
    if (-not $Ya -and ((Get-Date) - $script:autoT).TotalSeconds -lt 60) { return }
    $script:autoT = Get-Date; $viv = @{}
    try {
        if (Test-Path $fInt) {
            foreach ($e in (Import-Csv $fInt)) {
                if ($e.evento -eq 'ENTRA') { $viv[$e.senal] = [pscustomobject]@{ Senal = $e.senal; Salida = $e.salida; Regla = "AUTO $($e.senal) [$($e.salida)]"; Desde = $e.hora; Banca = [double]::Parse($e.banca_usd, $inv) } }
                elseif ($e.evento -eq 'SALE') { $viv[$e.senal] = $null }
            }
        }
    } catch { $viv = @{}; Write-Output "  [zeta] interruptor: no se pudo leer, no compra ($($_.Exception.Message))" | Out-Host }
    $script:autoVivas = $viv
}
# que hacer con la compra abierta: devuelve el motivo para vender, o nada. El pico del bid va en Zona (queda guardado si se corta la corrida).
function Auto-Salida($p, [double]$bid, [double]$segR) {
    $sal = if ($p.Regla -match '\[([^\]]+)\]$') { $Matches[1] } else { 'aguanta' }
    if ($bid -lt 1) { return }
    $mot = $null; $v = $script:velas1
    if ($sal -eq '+20c' -and $p.P + 20 -le 99 -and $bid -ge $p.P + 20) { $mot = 'auto: llego a +20c' }
    if ($sal -in 'mitad', 'vela', 'final' -and $v.Count -ge 62) {
        $cv = [long]$v[-2][0]; $te = ([DateTimeOffset][datetime]::ParseExact($p.Clave.Split('|')[0], 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds()
        if ($cv -gt $script:autoVela -and $cv -ge $te - $te % 60) {   # una vez por vela cerrada despues de entrar
            $script:autoVela = $cv
            if ($sal -eq 'mitad' -and $p.Zona -ge $p.P + 20 -and $bid -le $p.P + ($p.Zona - $p.P) / 2) { $mot = 'auto: devolvio la mitad' }
            if ($sal -eq 'final' -and $segR -le 245 -and $bid -ge $p.P + 10 -and $bid -lt 80) { $mot = 'auto: final indeciso' }
            if ($sal -eq 'vela' -and $bid -ge $p.P + 10) {
                $w = [double[]]@(for ($j = $v.Count - 62; $j -lt $v.Count - 2; $j++) { [double]$v[$j][2] - [double]$v[$j][1] }); [array]::Sort($w)
                $cu = ([double]$v[-2][4] - [double]$v[-2][3]) * $(if ($p.Lado -eq 'Up') { 1 } else { -1 })
                if ($cu -lt 0 -and -$cu -ge 0.5 * $w[30]) { $mot = 'auto: vela en contra' }
            }
        }
    }
    if ($bid -gt $p.Zona) { $p.Zona = $bid }
    $mot
}
# la 1.a de cada senal en la ventana, apenas la sombra la anota; $puede = libro fresco, 3+ min, banca, sin noticia
function Auto-Entrar([datetime]$desde, [bool]$puede, [double]$fUp) {
    foreach ($e in $script:sv.ToArray()) {
        if ($e.T -lt $desde -or $e.Tk -ne $script:libro.Tk) { continue }
        $k = "$($e.Tk)|$($e.S)"; if ($script:autoVisto.ContainsKey($k)) { continue }; $script:autoVisto[$k] = 1
        $r = $script:autoVivas[$e.S]; if (-not $r -or -not $puede -or $script:pos) { continue }
        $script:fairLado = if ($e.Lado -eq 'Up') { $fUp } else { 100 - $fUp }; $script:autoVela = 0
        Comprar $r.Regla $e.Lado $e.Det 0 $false $false
    }
}
# despues de cada cierre: se apaga o sigue. Cuenta desde zeta_operaciones.csv, asi no depende de la memoria de la corrida.
function Auto-Revisar([string]$regla) {
    Auto-Leer -Ya; $r = $script:autoVivas.Values | Where-Object { $_ -and $_.Regla -eq $regla } | Select-Object -First 1; if (-not $r) { return }
    $n = 0; $neto = 0.0
    foreach ($o in (Import-Csv $fOps)) {
        if ($o.regla -ne $regla -or $o.hora -lt $r.Desde) { continue }
        $pl = [int]$o.contratos * [double]::Parse($o.precio_c, $inv) / 100; $cm = [double]::Parse($o.comision_usd, $inv)
        if ($o.accion -eq 'compra') { $neto -= $pl + $cm } else { $neto += $pl - $cm; $n++ }
    }
    $mot = if ($neto -le -0.2 * $r.Banca) { 'perdio 20% de la banca con la que entro' } elseif ($n -ge 30 -and $neto -lt 0) { "en negativo despues de $n compras" } else { '' }
    if (-not $mot) { return }
    Anotar $fInt 'hora,evento,senal,salida,banca_usd,motivo' @((Ahora), 'SALE', $r.Senal, $r.Salida, (F $script:banca), "$mot (neto $(F $neto) usd en $n)")
    $script:autoVivas[$r.Senal] = $null
    Celular "Zeta apago una regla (practica, plata de mentira): $($r.Senal), salida $($r.Salida): $mot"
}
