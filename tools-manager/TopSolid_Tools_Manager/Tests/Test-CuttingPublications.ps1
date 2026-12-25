# Windows PowerShell 5.1 offline fixture tests. No TopSolid session or modifications.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Modules\Workshop-Mounting.ps1')
. (Join-Path $root 'Modules\Workshop-Cutting.ps1')
function Assert-Read {param([bool]$Condition,[string]$Message) if(-not $Condition){throw $Message};Write-Host ('PASS '+$Message)}
function New-Id {param([string]$Revision,[int]$Id) [pscustomobject]@{Id=$Id;IsEmpty=$false;DocumentId=[pscustomobject]@{Id=1;PdmDocumentId=$Revision;IsEmpty=$false}}}
$script:fixtureLocal=New-Id 'source' 10;$script:other=New-Id 'library' 12;$script:pub=New-Id 'source' 3;$script:inherited=New-Id 'library' 4;$script:empty=[pscustomobject]@{IsEmpty=$true}
Assert-Read ((Get-TsmWorkshopPublicationMethod 'cutting_shape' 'Shape' 'Forme') -eq 'shape') 'turning solid routed to shape getter'
Assert-Read ((Get-TsmWorkshopPublicationMethod 'cutting_profile' 'Revolution Section' 'Profil de révolution') -eq 'section') 'revolution routed to older section getter'
Assert-Read ((Get-TsmWorkshopPublicationMethod 'collision_profile' 'Revolute Section' 'Section de révolution') -eq 'section') 'collision section routed to older section getter'
Assert-Read (-not (Get-TsmWorkshopPublicationMethod 'cutting_shape' 'Function Use' 'Fonction')) 'enumeration not cast as shape'
Assert-Read (-not (Get-TsmWorkshopPublicationMethod 'cutting_profile' 'Function Use' 'Fonction')) 'enumeration not cast as section'
Assert-Read ((Get-TsmWorkshopNativeKey (Get-TsmWorkshopSmartTarget ([pscustomobject]@{ElementId=$script:fixtureLocal}))) -eq 'source#10') 'direct element ID'
Assert-Read ((Get-TsmWorkshopNativeKey (Get-TsmWorkshopSmartTarget ([pscustomobject]@{ElementItemId=[pscustomobject]@{ElementId=$script:fixtureLocal;IsEmpty=$false}}))) -eq 'source#10') 'nested item owner identity'
Assert-Read ($null -eq (Get-TsmWorkshopSmartTarget ([pscustomobject]@{ElementId=$script:empty}))) 'empty element rejected'
Assert-Read ((Get-TsmWorkshopPublicationMethod 'offset' 'PointCompensation' 'Point pilote') -eq 'point') 'native compensation point routed to point getter'
Assert-Read (-not (Get-TsmWorkshopPublicationMethod 'offset' 'OffsetDescription' 'Description')) 'text is not a geometry point'
$script:Geo=[pscustomobject]@{}
$script:Geo|Add-Member ScriptMethod GetSectionPublishingDefinition {param($p) if($p.Id -eq 3){[pscustomobject]@{Type='Element';ElementId=$script:fixtureLocal}}else{throw 'Wrong publishing'}}
$script:Shapes=[pscustomobject]@{}
$script:Shapes|Add-Member ScriptMethod GetShapePublishingDefinition {param($p) if($p.Id -eq 4){[pscustomobject]@{Type='Element';ElementId=$script:other}}else{[pscustomobject]@{Type='Basic';ElementId=$script:empty}}}
$script:Shapes|Add-Member ScriptMethod GetShapes {param($d) $script:inventory}
$script:Entities=[pscustomobject]@{}
$script:Entities|Add-Member ScriptMethod GetOccurrenceSource {param($p) if($p.Id -eq 3){$script:inherited}elseif($p.Id -in @(10,11)){$script:other}else{$script:empty}}
$script:Entities|Add-Member ScriptMethod GetOccurrenceDefinition {param($p) $script:empty}
$script:Entities|Add-Member ScriptMethod IsOccurrence {param($p) ($p.Id -in @(10,11))}
$r=Resolve-TsmWorkshopGeometryPublication $script:pub 'section'
Assert-Read ((Get-TsmWorkshopNativeKey $r.target) -eq 'source#10' -and $r.via -eq 'direct' -and @($r.attempts).Count -eq 1) 'direct section success'
$r=Resolve-TsmWorkshopGeometryPublication $script:pub 'shape'
Assert-Read ((Get-TsmWorkshopNativeKey $r.target) -eq 'library#12' -and $r.via -eq 'occurrence_source' -and @($r.attempts).Count -eq 2) 'explicit inherited publication success'
Assert-Read ($r.attempts[0].detail -match 'no usable native element' -and $r.attempts[0].smart['values']['Type']['value'] -eq 'Basic') 'empty result retains native type and error'
$script:inventory=@($script:fixtureLocal)
$local=Find-TsmWorkshopLocalOccurrence $script:other $script:fixtureLocal.DocumentId 'shape' 'source'
Assert-Read ($local.status -eq 'unique_native_occurrence' -and (Get-TsmWorkshopNativeKey $local.target) -eq 'source#10') 'unique local occurrence found'
$script:inventory=@($script:fixtureLocal,(New-Id 'source' 11))
$local=Find-TsmWorkshopLocalOccurrence $script:other $script:fixtureLocal.DocumentId 'shape' 'source'
Assert-Read ($local.status -eq 'ambiguous_occurrence' -and $null -eq $local.target) 'ambiguous occurrences rejected'
$script:inventory=@()
$local=Find-TsmWorkshopLocalOccurrence $script:other $script:fixtureLocal.DocumentId 'shape' 'source'
Assert-Read ($local.status -eq 'no_local_occurrence' -and $null -eq $local.target) 'unmatched foreign shape not colored'
Write-Host 'Native cutting publication fixture tests PASS.' -ForegroundColor Green

# Basic native geometry is not an ElementId. Keep the literal native SI coordinates,
# including zero, and distinguish them from source-document verified references.
$script:Geo|Add-Member ScriptMethod GetPointPublishingDefinition {param($p) [pscustomobject]@{Type='Basic';ElementId=$script:empty;Geometry=[pscustomobject]@{X=0.012;Y=0;Z=-0.003}}}
$r=Resolve-TsmWorkshopGeometryPublication $script:pub 'point'
Assert-Read ($null -eq $r.target -and $r.via -eq 'direct' -and $r.publication_key -eq 'source#3' -and $r.attempts[0].status -eq 'basic_geometry_read') 'direct Basic point retained without fabricating reference'
Assert-Read ($r.basic_point_mm.Count -eq 3 -and $r.basic_point_mm[0] -eq 12 -and $r.basic_point_mm[1] -eq 0 -and $r.basic_point_mm[2] -eq -3) 'native metres converted exactly once to millimetres'
foreach($bad in @([pscustomobject]@{X=1;Y=2},[pscustomobject]@{X=[double]::NaN;Y=0;Z=0})){
    $rejected=$false;try{$null=Convert-TsmWorkshopBasicPoint $bad}catch{$rejected=$true};Assert-Read $rejected 'invalid Basic coordinates rejected'
}
# A whole workpiece has far more faces than a cutter definition.
$script:Shapes=[pscustomobject]@{}
$script:Shapes|Add-Member ScriptMethod GetFaces {param($s) 1..266}
$script:Shapes|Add-Member ScriptMethod GetShapeVolume {param($s) 0.00002325}
$script:Shapes|Add-Member ScriptMethod GetFaceEnclosingCoordinates {param($f,$x0,$x1,$y0,$y1,$z0,$z1) $x0.Value=0;$x1.Value=0.001*$f;$y0.Value=0;$y1.Value=0.01;$z0.Value=0;$z1.Value=0.029;$true}
Assert-Read ($null -eq (Get-TsmWorkshopNativeShapeEvidence $script:fixtureLocal 'source')) 'cutter definitions keep the 200 face limit'
$part=Get-TsmWorkshopNativeShapeEvidence $script:fixtureLocal 'source' -MaxFaces 5000
Assert-Read ($part.face_count -eq 266 -and [math]::Abs($part.bounds_mm[1][0]-266) -lt 1e-9 -and [math]::Abs($part.volume_mm3-23250) -lt 1e-6) 'a 266-face workpiece is measured'
foreach($file in @('VMill-CamAssembly.ps1','Workshop-FinishedPart.ps1')){
    Assert-Read ([IO.File]::ReadAllText((Join-Path $root ('Modules/'+$file))) -match 'Get-TsmWorkshopNativeShapeEvidence -Shape \$shape -Revision [^\r\n]*-MaxFaces 5000') ($file+' measures whole workpieces')
}
