param([Parameter(Mandatory=$true)][string]$Destination,[string]$TopSolidBin,[string]$ExpectedCamId)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object Text.UTF8Encoding($false)
$OutputEncoding=[Console]::OutputEncoding
Write-Host 'Preparing shared Tools Manager exporter'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$tokens=$null;$parseErrors=$null
$main=Join-Path $PSScriptRoot 'TopSolid-Tools-Manager.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($main,[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw 'Tools Manager source contains syntax errors.'}
# Reuse the production extraction functions without launching a second Manager UI.
foreach($fn in @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]})){. ([scriptblock]::Create($fn.Extent.Text))}
foreach($module in @('Gamme-Export.ps1','Spreadsheet-Export.ps1','Excel-Template-Export.ps1','Workshop-Documentation.ps1')){. (Join-Path $PSScriptRoot ('Modules\'+$module))}
function Write-Log {param($Message,$Level='INFO') Write-Host ($Level+': '+$Message)}
function Set-UiBusyMessage {param($Message) Write-Host $Message}
function Start-UiBusy {param($Message) Write-Host $Message}
function Stop-UiBusy {}
$script:LogSiteCounts=@{};$script:LogSiteLimit=3;$script:AppVersion='9.19.100';$script:CamStatus=[pscustomobject]@{Text=''}
# Resolve the same installed SDK files used by the Manager UI.
$dll=Find-TopSolidKernelDll -ExplicitBin $TopSolidBin
$TopSolidBin=Split-Path -Parent $dll
$designDll=Find-TopSolidDesignDll $dll
$camDll=Find-TopSolidCamDll $dll
if(-not $designDll -or -not $camDll){throw 'Tools Manager requires Kernel, Design and CAM Automation.'}
foreach($assembly in @($dll,$designDll,$camDll)){Add-Type -Path $assembly}
$script:TopSolidBin=$TopSolidBin
# Read this exporter token, not the executable ACL: a running process retains
# its original integrity after the file label is repaired.
$integrityGroups=& (Join-Path $env:SystemRoot 'System32/whoami.exe') /groups /fo csv /nh
$integrityMatch=[regex]::Match(($integrityGroups -join "`n"),'S-1-16-(\d+)')
$integrityRid=if($integrityMatch.Success){[int]$integrityMatch.Groups[1].Value}else{$null}
$connectionContext=[ordered]@{
 integrity_rid=$integrityRid
 process_id=$PID
 session_id=[Diagnostics.Process]::GetCurrentProcess().SessionId
 x64=[Environment]::Is64BitProcess
 apartment=[Threading.Thread]::CurrentThread.ApartmentState.ToString()
 interactive=[Environment]::UserInteractive
 sdk=[TopSolid.Kernel.Automating.TopSolidHost].Assembly.FullName
 user=[Security.Principal.WindowsIdentity]::GetCurrent().Name
 temp=[IO.Path]::GetTempPath()
 appdata=[Environment]::GetFolderPath('ApplicationData')
 visible_topsolid_pids=@(Get-Process TopSolid -ErrorAction SilentlyContinue|ForEach-Object {$_.Id})
}
if($Destination){
 [void][IO.Directory]::CreateDirectory($Destination)
 [IO.File]::WriteAllText((Join-Path $Destination 'TopSolid-connection-context.json'),(ConvertTo-Json $connectionContext -Depth 4),(New-Object Text.UTF8Encoding($false)))
}
Write-Host ('Connection process: PID '+$PID+'; x64='+$connectionContext.x64+'; apartment='+$connectionContext.apartment+'; session='+$connectionContext.session_id)
if($null -ne $integrityRid -and $integrityRid -lt 8192){
 throw 'VMill exporter is running at Low integrity and cannot attach to normal TopSolid. Close VMill and reopen START-VMILL.cmd from Explorer; the development launcher repairs the rebuilt VMill executable before launch. TopSolid does not need restarting.'
}
Write-Host ('Connecting to TopSolid kernel (attach only, 15 s); SDK: '+$TopSolidBin)
try{
 Connect-TsmKernelAutomation
}catch{
 throw ('TopSolid connection failed before extraction. Start or restart TopSolid, reopen the CAM and finish any active command. '+$_.Exception.Message)
}
Write-Host 'TopSolid kernel connected; connecting Design and CAM services'
[void][TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Connect()
if(-not (Connect-CamAutomation $true)){throw ('Tools Manager CAM connection failed: '+$script:CamLastError)}
foreach($name in @('Documents','Elements','Entities','Shapes','Application','Pdm','Parameters')){Set-Variable -Name $name -Scope Script -Value ([TopSolid.Kernel.Automating.TopSolidHost]::$name)}
$script:Geo=[TopSolid.Kernel.Automating.TopSolidHost]::Geometries3D
$script:Assemblies=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies
$script:DesignConnected=$true;$script:CamConnected=$true
foreach($name in @('Documents','Operations','Tools','Programs','Parameters')){Set-Variable -Name ('Cam'+$name) -Scope Script -Value ([TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::$name)}
if([string]$script:Application.ActiveCommandFullName){throw 'Finish the active TopSolid command before exporting.'}
Write-Host 'Checking the active CAM document'
$doc=$script:Documents.EditedDocument
if($doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc)){throw 'Select the CAM document in TopSolid first.'}
if($ExpectedCamId -and (Get-TsmWorkshopRevision $doc) -cne $ExpectedCamId){throw 'Update cancelled: the selected CAM/revision differs from the saved project. Select the matching CAM or use Open TopSolid CAM.'}
$before=$script:Documents.IsDirty($doc)
$camPdmId=$script:Documents.GetPdmObject($doc)
$row=[pscustomobject]@{Name=[string]$script:Documents.GetName($doc);IdObject=$camPdmId;PdmId=[string]$camPdmId.Id;Extension='.TopCam';Path='';IsCam=$true;Role='CAM'}
$script:CamRows=@($row);$script:CamExportMode='Selected'
$root=Export-TsmWorkshopDocumentation -Destination $Destination -CamRow $row -Headless
if($before -ne $script:Documents.IsDirty($doc)){throw 'CAM modified-state changed during export; review in TopSolid.'}
$package=Join-Path $root 'VMill-CAM.json'
if(-not (Test-Path -LiteralPath $package)){throw 'VMill package was not generated. See dossier warnings.'}
Write-Output ('VMILL_PACKAGE='+$package)
