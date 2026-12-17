# zeta_interruptor_ver.ps1 - muestra el INTERRUPTOR de Zeta: que esta prendido y que le falta a la regla mas cercana. Solo lee.
# Lo llama kalshi_zeta.ps1 (-Linea en el resumen). La foto la deja zeta_interruptor.ps1 al empezar cada corrida de la nube.
param([switch]$Linea)
$reg = Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'; $fEv = Join-Path $reg 'zeta_interruptor.csv'; $fEs = Join-Path $reg 'zeta_interruptor_estado.csv'
$ev = @(if (Test-Path $fEv) { Import-Csv $fEv }); $viv = @{}
foreach ($e in $ev) { $viv[$e.senal] = $(if ($e.evento -eq 'ENTRA') { $e } else { $null }) }
$pr = @($viv.Values | Where-Object { $_ })
if (-not (Test-Path $fEs)) { 'INTERRUPTOR: todavia no corrio en la nube (no compra nada).'; return }
$es = @(Import-Csv $fEs); $c = $es[0]
$que = if ($pr.Count) { 'PRENDIDO: ' + (($pr | ForEach-Object { "$($_.senal) con salida $($_.salida)" }) -join ', ') } else { 'ninguna regla pasa, no compra' }
if ($Linea) { "INTERRUPTOR: $que$(if (-not $pr.Count) { " | la mas cercana: $($c.senal) con salida $($c.salida), $($c.pasos) de 5; $($c.falta)" })"; return }
"=== INTERRUPTOR (plata de MENTIRA; revisado $($c.hora)): $que ==="
"Para prenderse: 1) 100+ casos limpios 2) neto en verde en las dos mitades 3) y 4) en verde los dos meses del historial 5) anti-suerte $($c.umbral) por las $($c.parejas) parejas miradas."
foreach ($o in ($es | Select-Object -First 5)) {
    "  {0,-36} {1,-8} {2} de 5 | sombra {3,4} casos a {4,6}c | meses {5,6}c / {6,6}c | {7}" -f $o.senal, $o.salida, $o.pasos, $o.casos, $o.neto_c, $o.mes1_c, $o.mes2_c, $(if ($o.pasa -eq '1') { 'PASA TODO' } else { "falta: $($o.falta)" })
}
if ($ev.Count) { 'Reglas que entraron o salieron:'; foreach ($e in ($ev | Select-Object -Last 6)) { "  $($e.hora) $($e.evento) $($e.senal) [$($e.salida)] banca `$$($e.banca_usd): $($e.motivo)" } }
