# zeta_fvg.ps1 - FVG (HUECO), 18/12, pedido de Zalo. Lo carga zeta.ps1. Va en SOMBRA como las demas; compra solo si pasa el interruptor.
# Regla fija (notas\estudio-btc-adelanto.md, 18/12; no se ajusta), velas de 1 min ya cerradas:
#   hueco alcista en la vela i: su minimo > el maximo de i-2, de 0.25 x ATR(14) o mas, y su maximo pasa el de las 20 velas anteriores al hueco (i-22 a i-3). Bajista: al reves.
#   entrada: la primera vela de las 30 siguientes que vuelve al borde (alcista: el minimo de i), al cerrar esa vela. Alcista = Up, bajista = Down.
#   se anula si una vela (tambien esa) cierra del otro lado del hueco. Si vuelven dos huecos juntos vale el mas nuevo. 3+ min y sin filtro de precio.
# Mira siempre las velas de nuevo, sin memoria: un corte de la nube no le hace perder un hueco.
$script:fvgVista = 0
function Fvg-Revisar {
    $v = $script:velas1; if ($v.Count -lt 60) { return @() }
    $ib = $v.Count - 2; $tv = [long]$v[$ib][0]; if ($tv -le $script:fvgVista) { return @() }; $script:fvgVista = $tv
    for ($i = $ib - 1; $i -ge $ib - 30 -and $i -ge 22; $i--) {
        $lo = [double]$v[$i][1]; $hi = [double]$v[$i][2]; $lo2 = [double]$v[$i - 2][1]; $hi2 = [double]$v[$i - 2][2]
        if ($lo -gt $hi2) { $sg = 1; $borde = $lo; $otro = $hi2 } elseif ($hi -lt $lo2) { $sg = -1; $borde = $hi; $otro = $lo2 } else { continue }
        # vuelve justo ahora? (primero, que es lo mas barato) y no antes; sin cierres del otro lado
        $vale = $false
        for ($j = $i + 1; $j -le $ib; $j++) {
            if ($sg * ([double]$v[$j][4] - $otro) -lt 0) { break }
            if ($(if ($sg -eq 1) { [double]$v[$j][1] -le $borde } else { [double]$v[$j][2] -ge $borde })) { $vale = $j -eq $ib; break }
        }
        if (-not $vale) { continue }
        $at = 0.0; for ($j = $i - 13; $j -le $i; $j++) { $at += [double]$v[$j][2] - [double]$v[$j][1] }; $at /= 14
        if ([Math]::Abs($borde - $otro) -lt 0.25 * $at) { continue }
        $rompe = $true; for ($j = $i - 22; $j -le $i - 3; $j++) { if ($(if ($sg -eq 1) { [double]$v[$j][2] -ge $hi } else { [double]$v[$j][1] -le $lo })) { $rompe = $false; break } }
        if (-not $rompe) { continue }
        return [pscustomobject]@{ S = 'FVG (hueco)'; Lado = $(if ($sg -eq 1) { 'Up' } else { 'Down' }); Min = 1; Max = 99; SinContra = $true; Det = "volvio al borde {0} del hueco de `${1} (hace {2} velas)" -f (F $borde '0'), (F ([Math]::Abs($borde - $otro)) '0'), ($ib - $i) }
    }
    @()
}
