# Regenerate the standalone ZIP loader from the sole viewer source.
$ErrorActionPreference='Stop'
$doc=Join-Path $PSScriptRoot 'Documentation'
$templateText=[IO.File]::ReadAllText((Join-Path $doc 'Dossier.template.html'))
$templateText=$templateText.Replace('__TSM_MOUNT_ENGINE__',[IO.File]::ReadAllText((Join-Path $doc 'MountingEngine.js')))
$templateText=$templateText.Replace('__TSM_CUTTING_ROLES__',[IO.File]::ReadAllText((Join-Path $doc 'CuttingRoles.js')))
$assets=@(@('pv-three-b64','three.module.min.js'),@('pv-room-b64','RoomEnvironment.js'),@('pv-occ-b64','occt-import-js.js'),@('pv-wasm-b64','occt-import-js.wasm'))
$tags=foreach($pair in $assets){'<script type="application/octet-stream" id="'+$pair[0]+'">'+[Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path (Join-Path $doc 'RenderVendor') $pair[1])))+'</script>'}
$templateText=$templateText.Replace('__TSM_RENDER_ASSETS__',($tags -join "`n"))
$template=[Text.Encoding]::UTF8.GetBytes($templateText)
$loader=[IO.File]::ReadAllText((Join-Path $doc 'Workshop-Import.template.html'))
[IO.File]::WriteAllText((Join-Path $doc 'VMILL-ZIP-Inspector.html'),$loader.Replace('__TSM_WORKSHOP_TEMPLATE_B64__',[Convert]::ToBase64String($template)),(New-Object Text.UTF8Encoding($false)))
