# zeta_niveles.ps1 - SOPORTE Y RESISTENCIA (9/12 noche, practica de Zalo 7:45-9:36 pm; kalshi\notas\practica-zalo.md).
# TODO EN SOMBRA, plata de MENTIRA. Lo cargan zeta.ps1 (en vivo, como sombra) y estudio_niveles.ps1 (repeticion con el libro
# guardado), asi los dos prueban exactamente el mismo codigo. Usa $script:velas1 (velas de 1 min [t, low, high, open, close, vol],
# la ultima en curso) y $script:velas60 (velas de 1 h). Solo mira velas ya cerradas.
# NIVEL: precio donde el spot GIRO 3 o mas veces (minimos locales = piso, maximos locales = techo) en las ultimas ~4.8 h; los
#   redondos de $100 valen con 2. Se cuentan giros y no velas que pasan por ahi, porque si no todo precio del medio seria nivel.
#   Tolerancia: medio rango normal de 1 min, con minimo 0.02% del precio.
# PING-PONG : toca el piso, deja mecha abajo (40%+ de la vela) y cierra arriba del piso -> Up; al reves en el techo -> Down. Solo
#   en el 25% del rango pegado al nivel, con un rango de 3+ velas normales de alto. En el medio, nada.
# RETEST    : nivel roto con 2 cierres seguidos del otro lado (ultimos 30 min, sin volver a cerrar adentro); vuelve a tocarlo y
#   cierra rechazado -> a favor de la ruptura. Se separa con la tendencia de 1 h (EMA 9/21) a favor o no.
# TRAMPA    : una vela cierra apenas afuera del nivel (menos de $15) con volumen < 0.8x el promedio de 20, y en 1 a 3 velas se
#   vuelve a cerrar adentro -> lado contrario a la ruptura. Se separa si la ruptura iba contra la tendencia de 1 h.
$script:nivVista = 0; $script:nivPisos = @(); $script:nivTechos = @()
function Tend-1h([long]$ahoraU) {   # 1 sube, -1 baja, 0 sin tendencia; solo velas de 1 h ya cerradas
    $cl = @($script:velas60 | Where-Object { $_ -and [long]$_[0] + 3600 -le $ahoraU } | ForEach-Object { [double]$_[4] }); if ($cl.Count -lt 25) { return 0 }
    $ea = $cl[0]; $eb = $cl[0]; foreach ($q in $cl) { $ea = $q * 0.2 + $ea * 0.8; $eb = $q * (2 / 22) + $eb * (20 / 22) }
    if ($cl[-1] -gt $ea -and $ea -gt $eb) { 1 } elseif ($cl[-1] -lt $ea -and $ea -lt $eb) { -1 } else { 0 }
}
function Niveles-De([double[]]$piv, [double]$tol) {   # precios con 3+ giros (2+ si es redondo de $100), sin repetir
    $sal = New-Object System.Collections.Generic.List[double]; if (-not $piv -or $piv.Count -lt 2) { return , @() }
    $ord = [double[]]$piv.Clone(); [array]::Sort($ord)
    $cand = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $ord.Count; $i++) {
        $suma = 0.0; $cuantos = 0; for ($j = $i; $j -lt $ord.Count -and $ord[$j] -le $ord[$i] + 2 * $tol; $j++) { $suma += $ord[$j]; $cuantos++ }
        $prom = $suma / $cuantos; $red = [Math]::Round($prom / 100) * 100
        if ([Math]::Abs($prom - $red) -le $tol) { if ($cuantos -ge 2) { $cand.Add(@($red, $cuantos)) } } elseif ($cuantos -ge 3) { $cand.Add(@($prom, $cuantos)) }
    }
    foreach ($x in ($cand | Sort-Object { -$_[1] })) { $lejos = $true; foreach ($y in $sal) { if ([Math]::Abs($y - $x[0]) -le 2 * $tol) { $lejos = $false } }; if ($lejos) { $sal.Add([double]$x[0]) } }
    , @($sal | Sort-Object)
}
function Nivel-Siguiente([string]$lado, [double]$px) {   # el proximo nivel a favor (para la SALIDA EN EL NIVEL); 0 si no hay
    $todos = @($script:nivPisos) + @($script:nivTechos); $lejos = $px * 0.0005
    if ($lado -eq 'Up') { $r = @($todos | Where-Object { $_ -gt $px + $lejos } | Sort-Object)[0] } else { $r = @($todos | Where-Object { $_ -lt $px - $lejos } | Sort-Object -Descending)[0] }
    if ($r) { [double]$r } else { 0.0 }
}
function Soporte-Revisar {
    $v = $script:velas1; if ($v.Count -lt 100) { return @() }
    $ib = $v.Count - 2; $tv = [long]$v[$ib][0]; if ($tv -le $script:nivVista) { return @() }; $script:nivVista = $tv
    $lows = [double[]]@($v | ForEach-Object { $_[1] }); $highs = [double[]]@($v | ForEach-Object { $_[2] }); $opens = [double[]]@($v | ForEach-Object { $_[3] }); $closes = [double[]]@($v | ForEach-Object { $_[4] }); $vols = [double[]]@($v | ForEach-Object { $_[5] })
    $rgs = [double[]]@(for ($j = $ib - 60; $j -lt $ib; $j++) { $highs[$j] - $lows[$j] }); [array]::Sort($rgs); $med = $rgs[30]; if ($med -le 0) { return @() }
    $cie = $closes[$ib]; $tol = [Math]::Max(0.5 * $med, $cie * 0.0002)
    # giros confirmados hasta 4 velas atras: el nivel ya existia antes de lo que se esta mirando (ni la vela actual ni la ruptura cuentan)
    $pL = New-Object System.Collections.Generic.List[double]; $pH = New-Object System.Collections.Generic.List[double]
    for ($j = 2; $j -le $ib - 6; $j++) {
        if ($lows[$j] -lt $lows[$j - 1] -and $lows[$j] -lt $lows[$j - 2] -and $lows[$j] -le $lows[$j + 1] -and $lows[$j] -le $lows[$j + 2]) { $pL.Add($lows[$j]) }
        if ($highs[$j] -gt $highs[$j - 1] -and $highs[$j] -gt $highs[$j - 2] -and $highs[$j] -ge $highs[$j + 1] -and $highs[$j] -ge $highs[$j + 2]) { $pH.Add($highs[$j]) }
    }
    $script:nivPisos = Niveles-De $pL.ToArray() $tol; $script:nivTechos = Niveles-De $pH.ToArray() $tol
    $ten = Tend-1h ($tv + 60); $sale = @()
    $rgo = $highs[$ib] - $lows[$ib]; $mAb = if ($rgo -gt 0) { ([Math]::Min($opens[$ib], $cie) - $lows[$ib]) / $rgo } else { 0 }; $mAr = if ($rgo -gt 0) { ($highs[$ib] - [Math]::Max($opens[$ib], $cie)) / $rgo } else { 0 }
    # 1) PING-PONG
    $piso = @($script:nivPisos | Where-Object { $_ -lt $cie } | Sort-Object -Descending)[0]; $techo = @($script:nivTechos | Where-Object { $_ -gt $cie } | Sort-Object)[0]
    if ($piso -and $techo -and $techo - $piso -ge 3 * $med) {
        $alto = $techo - $piso
        if ($lows[$ib] -le $piso + $tol -and $mAb -ge 0.4 -and $cie -le $piso + 0.25 * $alto) { $sale += [pscustomobject]@{ S = 'PING-PONG'; Lado = 'Up'; Zona = $piso; Det = "rebote en el piso {0} (techo {1})" -f [Math]::Round($piso), [Math]::Round($techo) } }
        elseif ($highs[$ib] -ge $techo - $tol -and $mAr -ge 0.4 -and $cie -ge $techo - 0.25 * $alto) { $sale += [pscustomobject]@{ S = 'PING-PONG'; Lado = 'Down'; Zona = $techo; Det = "rechazo en el techo {0} (piso {1})" -f [Math]::Round($techo), [Math]::Round($piso) } }
    }
    # 2) RETEST y 3) TRAMPA: en pisos rotos para abajo (sg -1) y techos rotos para arriba (sg 1)
    $volM = ($vols[($ib - 24)..($ib - 5)] | Measure-Object -Average).Average; $hayR = $false; $hayT = $false
    foreach ($par in @($script:nivPisos | ForEach-Object { , @($_, -1) }) + @($script:nivTechos | ForEach-Object { , @($_, 1) })) {
        $niv = [double]$par[0]; $sg = [int]$par[1]; if ([Math]::Abs($cie - $niv) -gt 6 * $med) { continue }
        # ultima vez que cerro adentro antes de esta vela
        $ult = -1; for ($j = $ib - 1; $j -ge $ib - 31; $j--) { if ($sg * ($closes[$j] - $niv) -le 0) { $ult = $j; break } }
        $afuera = $sg * ($cie - $niv) -gt 0
        if (-not $hayR -and $afuera -and $ult -ge 0 -and $ib - $ult -ge 4) {   # 2 cierres de ruptura + al menos 1 vela mas antes del retest
            $toca = if ($sg -eq -1) { $highs[$ib] -ge $niv - $tol } else { $lows[$ib] -le $niv + $tol }
            $seFue = $false; for ($j = $ult + 1; $j -lt $ib; $j++) { if ($sg * ($closes[$j] - $niv) -gt $tol) { $seFue = $true } }
            $rech = if ($sg -eq -1) { $mAr -ge 0.2 -or $cie -lt $opens[$ib] } else { $mAb -ge 0.2 -or $cie -gt $opens[$ib] }
            if ($toca -and $seFue -and $rech) { $hayR = $true; $sale += [pscustomobject]@{ S = $(if ($ten -eq $sg) { 'RETEST (1 h a favor)' } else { 'RETEST (1 h no a favor)' }); Lado = $(if ($sg -eq 1) { 'Up' } else { 'Down' }); Zona = $niv; Det = "volvio al nivel roto {0} y cerro rechazado" -f [Math]::Round($niv) } }
        }
        if (-not $hayT -and -not $afuera -and $volM -gt 0) {
            # la ruptura: 1 a 3 velas atras, la primera que cerro afuera viniendo de adentro
            foreach ($k in 1, 2, 3) {
                $jb = $ib - $k; $pasa = $sg * ($closes[$jb] - $niv)
                if ($pasa -le 0) { break }
                if ($sg * ($closes[$jb - 1] - $niv) -gt 0) { continue }
                if ($pasa -lt 15 -and $vols[$jb] -lt 0.8 * $volM) { $hayT = $true; $sale += [pscustomobject]@{ S = $(if ($ten -eq -$sg) { 'TRAMPA (ruptura contra 1 h)' } else { 'TRAMPA (otra)' }); Lado = $(if ($sg -eq 1) { 'Down' } else { 'Up' }); Zona = $(if ($sg -eq 1) { ($highs[$jb..$ib] | Measure-Object -Maximum).Maximum } else { ($lows[$jb..$ib] | Measure-Object -Minimum).Minimum }); Det = "rompio {0} por `${1} con volumen {2}x y volvio adentro" -f [Math]::Round($niv), [Math]::Round($pasa), [Math]::Round($vols[$jb] / $volM, 2) } }
                break
            }
        }
    }
    # 4) DOBLE PISO / DOBLE TECHO (10/12, practica de Zalo 1:01-1:05): minimo local a 0-0.5 velas normales arriba del minimo de los 20 min
    #    previos (3+ min antes), con rebote de 1.5x en el medio, y la vela siguiente a favor. 5) TRAMPA SIGUIENTE (1:35): como TRAMPA pero
    #    con volumen normal o alto y volviendo adentro en la vela siguiente (las de volumen bajo ya las cubre TRAMPA).
    $pp = $ib - 1
    foreach ($sg in 1, -1) {
        $lo = if ($sg -eq 1) { $lows } else { [double[]]@($highs | ForEach-Object { -$_ }) }; $hi = if ($sg -eq 1) { $highs } else { [double[]]@($lows | ForEach-Object { -$_ }) }
        if ($lo[$pp] -ge $lo[$pp - 1] -or $lo[$pp] -gt $lo[$ib] -or $sg * ($cie - $opens[$ib]) -le 0) { continue }
        $iq = -1; $mn = [double]::MaxValue; for ($j = $pp - 20; $j -lt $pp; $j++) { if ($lo[$j] -lt $mn) { $mn = $lo[$j]; $iq = $j } }
        if ($iq -gt $pp - 3 -or $lo[$pp] -lt $mn -or $lo[$pp] - $mn -gt 0.5 * $med) { continue }
        $mx = ($hi[($iq + 1)..($pp - 1)] | Measure-Object -Maximum).Maximum
        if ($mx -ge $mn + 1.5 * $med) { $sale += [pscustomobject]@{ S = $(if ($sg -eq 1) { 'DOBLE PISO' } else { 'DOBLE TECHO' }); Lado = $(if ($sg -eq 1) { 'Up' } else { 'Down' }); Zona = $sg * $mn; Det = "segundo toque en {0} (antes {1})" -f [Math]::Round($sg * $lo[$pp]), [Math]::Round($sg * $mn) } }
    }
    if ($volM -gt 0 -and $vols[$pp] -ge 0.8 * $volM) {
        foreach ($par in @($script:nivPisos | ForEach-Object { , @($_, -1) }) + @($script:nivTechos | ForEach-Object { , @($_, 1) })) {
            $niv = [double]$par[0]; $sg = [int]$par[1]; $pasa = $sg * ($closes[$pp] - $niv)
            if ($pasa -gt 0 -and $pasa -lt 15 -and $sg * ($closes[$pp - 1] - $niv) -le 0 -and $sg * ($cie - $niv) -le 0) { $sale += [pscustomobject]@{ S = 'TRAMPA SIGUIENTE'; Lado = $(if ($sg -eq 1) { 'Down' } else { 'Up' }); Zona = $(if ($sg -eq 1) { [Math]::Max($highs[$pp], $highs[$ib]) } else { [Math]::Min($lows[$pp], $lows[$ib]) }); Det = "cerro afuera de {0} por {1} y la siguiente adentro" -f [Math]::Round($niv), [Math]::Round($pasa) }; break }
        }
    }
    # 6) LINEAS ZALO (11/12, la estrategia que practica Zalo; misma regla que tools\estudio_lineas.ps1): lineas maximo, minimo y medio
    #    de los 60 min anteriores a la vela que cruza (rango de 4+ velas normales). Una vela CIERRA pasando una linea; si la siguiente
    #    vuelve adentro es TRAMPA (al reves), si se sostiene es RUPTURA (a favor). El reporte cuenta solo la 1.a por ventana con 5-13 min.
    $pz = $ib - 1; $zh = ($highs[($pz - 60)..($pz - 1)] | Measure-Object -Maximum).Maximum; $zl = ($lows[($pz - 60)..($pz - 1)] | Measure-Object -Minimum).Minimum
    $zr = [double[]]@(for ($j = $pz - 60; $j -lt $pz; $j++) { $highs[$j] - $lows[$j] }); [array]::Sort($zr)
    if ($zh - $zl -ge 4 * $zr[30]) {
        foreach ($zn in @(@('maximo', $zh), @('minimo', $zl), @('medio', (($zh + $zl) / 2)))) {
            $L = [double]$zn[1]; $sg = if ($closes[$pz - 1] -le $L -and $closes[$pz] -gt $L) { 1 } elseif ($closes[$pz - 1] -ge $L -and $closes[$pz] -lt $L) { -1 } else { 0 }
            if ($sg -eq 0) { continue }
            $sigue = $sg * ($cie - $L) -gt 0; $sl = if ($sigue) { $sg } else { -$sg }
            $sale += [pscustomobject]@{ S = "LINEAS ZALO: $(if ($sigue) { 'RUPTURA' } else { 'TRAMPA' }) en $($zn[0])"; Lado = $(if ($sl -eq 1) { 'Up' } else { 'Down' }); Zona = $L; Det = "cerro pasando la linea $($zn[0]) {0} y la siguiente {1} (rango {2}x; volumen {3}x)" -f [Math]::Round($L), $(if ($sigue) { 'se sostuvo' } else { 'volvio adentro' }), (($zh - $zl) / $zr[30]).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), $(if ($volM -gt 0) { ($vols[$pz] / (($vols[($pz - 20)..($pz - 1)] | Measure-Object -Average).Average)).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture) } else { '0' }) }
            break
        }
    }
    foreach ($x in $sale) { $x | Add-Member SinContra $true }
    $sale
}
