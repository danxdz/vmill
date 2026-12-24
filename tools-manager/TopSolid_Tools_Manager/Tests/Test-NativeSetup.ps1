$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Modules/Workshop-Setup.ps1"
function Assert-Setup($ok,$message){if(-not $ok){throw $message};Write-Host ('PASS '+$message)}
Assert-Setup ((ConvertFrom-TsmSetupElementReference 'REV::1657' 'REV') -ceq 'REV#1657') 'explicit same-revision element reference retained'
Assert-Setup (-not (ConvertFrom-TsmSetupElementReference 'REV:1671' 'REV')) 'CAM stock owner proxy cannot become a shape reference'
Assert-Setup (-not (ConvertFrom-TsmSetupElementReference 'OLD::1657' 'REV')) 'stale revision cannot bind a shape'
Assert-Setup (-not (ConvertFrom-TsmSetupElementReference 'rev::1657' 'REV')) 'revision matching is exact'
$d=Get-Content "$PSScriptRoot/Fixtures/NativeSetup-live.json" -Raw|ConvertFrom-Json
$p=$d.parts[0]
Assert-Setup ($d.status -eq 'read' -and $d.errors.Count -eq 0) 'live native setup read completed without getter errors'
Assert-Setup ($p.creation_key.EndsWith('#1669') -and $p.native_key.EndsWith('#1671')) 'screenshot creation 1669 owns the actual native CAM part 1671'
Assert-Setup ($p.finish_shape_key.EndsWith('#1657') -and $p.initial_stock_shapes[0].native_key.EndsWith('#1662')) 'initial stock and finish retain separate native shapes'
Assert-Setup ($p.initial_stock_shapes[0].category -eq 'Exact' -and $p.initial_stock_shapes[0].face_count -eq 6) 'stock shape is an exact six-face solid'
Assert-Setup ($d.operations.Count -eq 10 -and @($d.operations|Where-Object {$_.part_key -ne $p.native_key -or -not $_.stock_update_key}).Count -eq 0) 'all ten operations have exact part and stock-update links'
Assert-Setup ($p.result_stock.geometry_status -eq 'not_exposed' -and -not $p.result_stock.shape_key) 'result-stock owner is never substituted for result geometry'
Assert-Setup (@($d.auxiliaries|Where-Object {$_.role -ne 'unclassified'}).Count -eq 0) 'generic auxiliaries do not become fixtures'
