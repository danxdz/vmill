param([string[]]$InputPaths)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Modules\Spreadsheet-Export.ps1')
$workspace=[IO.Path]::GetFullPath((Join-Path $root '..\..'))
if(-not $InputPaths){
    $InputPaths=@((Join-Path $workspace 'reports\native-tool-metadata-live-page0.json'),(Join-Path $workspace 'reports\native-tool-metadata-live-page2.json'))
}
$tools=0;$parameters=0;$fields=0;$normalized=@()
foreach($path in $InputPaths){
    $reply=Get-Content -LiteralPath $path -Raw -Encoding UTF8|ConvertFrom-Json
    if(-not $reply.ok -or -not $reply.result.read_only -or -not $reply.result.inventory_complete){throw 'Incomplete or failed native snapshot'}
    foreach($t in $reply.result.tools){
        if($t.errors.Count -or -not $t.parameters_complete){throw 'Tool snapshot contains native read failures/truncation'}
        $rows=@(foreach($p in $t.parameters){
            if($p.errors.Count){throw 'Parameter read failed'}
            [pscustomobject]@{Name=$p.name;FullName=$p.full_name;SimpleName=$p.simple_name;DisplayValue=$p.value;InvariantValue=$p.invariant_value}
        })
        $components=@(Get-TsmCamToolComponents '' $rows)
        $props=Get-TsmCamToolDocumentProperties $rows
        foreach($p in $rows){
            if(-not $p.DisplayValue){continue}
            if($p.FullName -match '\.Component([A-Za-z0-9_]+)\.(Manufacturer|ManufacturerPartNumber|PartNumber|ErpPartNumber|Name)$'){
                $component=$matches[1];$field=$matches[2];if($field -eq 'ErpPartNumber'){$field='ComplementaryPartNumber'}
                $actual=@($components|Where-Object Path -eq $component)
                if($actual.Count -ne 1 -or $actual[0].$field -ne $p.DisplayValue){throw ('Lost native component property: '+$p.FullName)}
                $fields++
            }
        }
        foreach($pair in @(@('PartNumber','PartNumber'),@('Manufacturer','Manufacturer'),@('ManufacturerPartNumber','ManufacturerPartNumber'),@('ComplementaryPartNumber','ComplementaryPartNumber'))){
            if($t.pdm.($pair[0]) -and $props.($pair[1]) -ne $t.pdm.($pair[0])){throw ('DefinitionDocument/PDM mismatch: '+$pair[0])}
        }
        $logical=@($rows|Where-Object FullName -eq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.PocketDescription'|ForEach-Object DisplayValue)
        $normalized+=@([pscustomobject]@{element_id=$t.element_id;pdm=$t.pdm;logical_position=$logical;components=$components;cam_properties=$props})
        $tools++;$parameters+=$rows.Count
    }
}
Write-Host ('PASS live snapshot normalization: '+$tools+' tools, '+$parameters+' parameters, '+$fields+' nonempty component identities/references preserved')
$normalized|ConvertTo-Json -Depth 15|Set-Content -LiteralPath (Join-Path $workspace 'reports\native-tool-metadata-live-normalized.json') -Encoding UTF8
