$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Modules/Workshop-Documentation.ps1"
$latest=[pscustomobject]@{PdmDocumentId='P_1_1';IsEmpty=$false};$exact=[pscustomobject]@{PdmDocumentId='P_0_8';IsEmpty=$false}
$ref=[pscustomobject]@{pdm_id='P';revision='P_0_8';document=$exact}
$r=Resolve-TsmWorkshopCamSource -DefaultDocument $latest -PdmId 'P' -References @($ref)
if($r.evidence.geometry_document_id -cne 'P_0_8' -or $r.evidence.status -cne 'cam_reference_unique'){throw 'Exact CAM revision lost to library revision'}
$r=Resolve-TsmWorkshopCamSource -DefaultDocument $latest -PdmId 'P' -References @($ref,$ref)
if($r.evidence.status -cne 'cam_reference_unique'){throw 'Duplicate handles should retain one exact revision'}
$other=[pscustomobject]@{pdm_id='P';revision='P_0_9';document=[pscustomobject]@{PdmDocumentId='P_0_9';IsEmpty=$false}}
$r=Resolve-TsmWorkshopCamSource -DefaultDocument $latest -PdmId 'P' -References @($ref,$other)
if($r.evidence.status -cne 'cam_reference_ambiguous' -or $r.evidence.geometry_document_id -cne 'P_1_1'){throw 'Ambiguous CAM revisions cannot be called verified'}
$r=Resolve-TsmWorkshopCamSource -DefaultDocument $latest -PdmId 'FOREIGN' -References @($ref)
if($r.evidence.status -cne 'library_source_unverified'){throw 'Foreign PDM source accepted'}
Write-Host 'PASS exact CAM source revision, duplicate handles, revision ambiguity and foreign PDM scope'
