$ErrorActionPreference='Stop'
$root=(Split-Path -Parent $PSScriptRoot)
. "$root/Modules/Workshop-Documentation.ps1"
function Get-TsmWorkshopRevision {param($Document) [string]$Document.Revision}
$script:reads=0;$script:testStatus='read'
function Get-TsmWorkshopAppearanceCore {param($Document,$ReadBudget,$Depth) $script:reads++;[pscustomobject]@{status=$script:testStatus;warnings=@();source_document_id=$Document.Revision}}
$script:TsmExportAppearanceCache=@{}
$a=[pscustomobject]@{Revision='exact-revision-A'};$b=[pscustomobject]@{Revision='exact-revision-B'}
$x=Get-TsmWorkshopAppearance $a;$y=Get-TsmWorkshopAppearance $a
if($script:reads -ne 1 -or -not [object]::ReferenceEquals($x,$y)){throw 'Complete same-revision evidence not reused'}
$null=Get-TsmWorkshopAppearance $b
if($script:reads -ne 2){throw 'Different revisions collided'}
$script:TsmExportAppearanceCache=@{};$script:testStatus='partial'
$null=Get-TsmWorkshopAppearance $a;$null=Get-TsmWorkshopAppearance $a
if($script:reads -ne 4){throw 'Partial evidence was cached'}
$script:TsmExportAppearanceCache=@{};$script:testStatus='read';$null=Get-TsmWorkshopAppearance $a
if($script:reads -ne 5){throw 'New export reused old evidence'}
. "$root/Modules/Busy-Indicator.ps1"
$script:messages=New-Object 'System.Collections.Generic.List[string]'
function Write-Log {param($Message,$Level) $script:messages.Add($Message)}
$script:UiBusyActive=$false;$form=$null
Start-UiBusy 'metadata';Set-UiBusyMessage 'colors';Set-UiBusyMessage 'colors';Stop-UiBusy
if(@($script:messages|Where-Object {$_ -like 'Stage started:*'}).Count -ne 2){throw 'Stage starts missing or duplicated'}
if(@($script:messages|Where-Object {$_ -like 'Stage finished*'}).Count -ne 2 -or $script:TsmBusyStageName){throw 'Stage timing did not finish'}
foreach($file in @('TopSolid-Tools-Manager.ps1','Modules/Busy-Indicator.ps1','Modules/Workshop-Documentation.ps1')){
 $tokens=$null;$errs=$null;$null=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root $file),[ref]$tokens,[ref]$errs)
 if($errs.Count){throw "$file parse failure: $errs"}
}
'PASS complete-only revision cache, cross-revision isolation, per-export reset, partial rereads, stage timing lifecycle and PowerShell parsing'
