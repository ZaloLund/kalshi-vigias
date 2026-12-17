# zeta_pendientes.ps1 - que un corte de la nube no borre ventas (16/12; el 9/12 un corte se comio 2 cierres). Plata de MENTIRA. Lo carga zeta.ps1.
# La fila de zeta_cierres.csv se escribe recien al terminar la ventana (la sombra sigue midiendo). Mientras tanto la venta queda en
# registros/zeta_pendientes.csv: al arrancar, zeta.ps1 la retoma. Antes de retomar mira que no este ya en zeta_cierres.csv (no se duplica).
# CANDADO: zeta escribe banca + operaciones + abierta + pendientes todo junto, y nube_correr.ps1 no saca la foto (git add) en el medio.
# .zeta_subir: despues de cada compra o venta se toca este archivo y nube_correr.ps1 sube enseguida los registros de Zeta.
$fPen = Join-Path $reg 'zeta_pendientes.csv'; $fSubir = Join-Path $reg '.zeta_subir'
$script:candado = New-Object Threading.Mutex($false, 'zeta_registros')
function Bloquear { try { [void]$script:candado.WaitOne(15000) } catch { } }   # si el otro proceso murio con el candado, queda nuestro
function Soltar { try { $script:candado.ReleaseMutex() } catch { } }
function Pedir-Subida { try { [IO.File]::WriteAllText($fSubir, (Ahora)) } catch { } }
function Guardar-Pendientes {
    $L = @('clave,ticker,regla,lado,entrada_c,contratos,comision_usd,salida_c,neto_usd,banca_usd,motivo,b70,b75,b80')
    foreach ($p in $script:somb.ToArray()) {
        $L += (@($p.Clave, $p.Tk, $p.Regla, $p.Lado, (F $p.P '0.00'), $p.N, (F $p.Com), (F $p.Salida '0.0'), (F $p.Neto '0.0000'), (F $p.BancaD), $p.Motivo, (F $p.B70 '0.0'), (F $p.B75 '0.0'), (F $p.B80 '0.0')) | ForEach-Object { "$_" -replace ',', ';' }) -join ','
    }
    [IO.File]::WriteAllLines($fPen, [string[]]$L)
}
function Leer-Pendientes {
    if (-not (Test-Path $fPen)) { return }
    $ya = @{}; if (Test-Path $fCie) { foreach ($c in (Import-Csv $fCie)) { $ya[$c.clave] = 1 } }
    $n9 = { param($s) [double]::Parse($s, $inv) }
    foreach ($a in (Import-Csv $fPen)) {
        if (-not $a.clave -or $ya.ContainsKey($a.clave)) { continue }; $ya[$a.clave] = 1
        $script:somb.Add([pscustomobject]@{ Clave = $a.clave; Tk = $a.ticker; Regla = $a.regla; Lado = $a.lado; P = (& $n9 $a.entrada_c); N = [int]$a.contratos; Com = (& $n9 $a.comision_usd); Salida = (& $n9 $a.salida_c)
            Neto = (& $n9 $a.neto_usd); BancaD = (& $n9 $a.banca_usd); Motivo = $a.motivo; B70 = (& $n9 $a.b70); B75 = (& $n9 $a.b75); B80 = (& $n9 $a.b80) })
    }
    if ($script:somb.Count) { Write-Output "  [zeta] retomo $($script:somb.Count) cierre(s) que un corte habia dejado pendiente" | Out-Host }
    Guardar-Pendientes   # saca del archivo las que ya estaban anotadas
}
# la compra abierta ya figura vendida en operaciones (foto vieja de zeta_abierta.csv): no se vende dos veces
function Abierta-YaCerrada($p) {
    if (-not (Test-Path $fOps)) { return $false }
    $h0 = $p.Clave.Split('|')[0]
    [bool](Import-Csv $fOps | Where-Object { $_.accion -in 'venta', 'cierre' -and $_.ticker -eq $p.Tk -and $_.regla -eq $p.Regla -and $_.lado -eq $p.Lado -and $_.hora -ge $h0 } | Select-Object -First 1)
}
