[CmdletBinding()]
param([string]$TopSolidBin,[string]$OutputDirectory,[string]$TopSolidLog,[switch]$ReflectionOnly,[switch]$SelectDrawing,[switch]$DeepScan,[switch]$NativeCatalog,[switch]$SavePdf)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot 'Modules\Drafting-Dimensions.ps1')
. (Join-Path $PSScriptRoot 'Modules\Drafting-RenderedText.ps1')
# Typed annotation readers (geometric tolerances, surface finish) live in the deep-scan module; always load its functions.
. (Join-Path $PSScriptRoot 'Modules\Drafting-DeepScan.ps1')
if($NativeCatalog){. (Join-Path $PSScriptRoot 'Modules\Drafting-TypeCatalog.ps1')}
if($SavePdf -and ($NativeCatalog -or $DeepScan -or $ReflectionOnly)){throw 'PDF export is available only in normal drafting mode.'}
if($NativeCatalog -and $DeepScan){throw 'Choose NativeCatalog or DeepScan, not both.'}
# Resolve the installed drafting API without starting TopSolid or loading the Manager UI.
function Test-TsmDraftBin([string]$Directory) {
    if ([string]::IsNullOrWhiteSpace($Directory)) { return $false }
    return ((Test-Path -LiteralPath (Join-Path $Directory 'TopSolid.Kernel.Automating.dll') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $Directory 'TopSolid.Cad.Drafting.Automating.dll') -PathType Leaf))
}
function Find-TsmDraftBin([string]$ExplicitBin) {
    if (-not $ExplicitBin) { $ExplicitBin=$env:TOPSOLID_BIN }
    if ($ExplicitBin) {
        if (-not (Test-TsmDraftBin $ExplicitBin)) { throw "Both Automation DLLs are required in '$ExplicitBin'." }
        return (Resolve-Path -LiteralPath $ExplicitBin).Path
    }
    $running=@()
    foreach ($process in @(Get-Process -Name TopSolid -ErrorAction SilentlyContinue)) {
        try {
            $exe=$process.MainModule.FileName
            if ($exe) {
                $directory=Split-Path -Parent $exe
                if (Test-TsmDraftBin $directory) { $running+=@((Resolve-Path -LiteralPath $directory).Path) }
            }
        } catch { Write-Verbose ('Running TopSolid path unavailable: '+$_.Exception.Message) }
    }
    $running=@($running | Sort-Object -Unique)
    if ($running.Count -eq 1) { return $running[0] }
    if ($running.Count -gt 1) { throw ('Multiple running TopSolid installations: '+($running -join '; ')+' . Specify -TopSolidBin explicitly.') }
    $roots=@()
    foreach ($parent in @($env:ProgramW6432,$env:ProgramFiles,${env:ProgramFiles(x86)})) {
        if (-not $parent) { continue }
        foreach ($vendor in @('TOPSOLID','Missler Software')) {
            $root=Join-Path $parent $vendor
            if (Test-Path -LiteralPath $root -PathType Container) { $roots+=@($root) }
        }
    }
    $candidates=@()
    foreach ($root in @($roots | Sort-Object -Unique)) {
        foreach ($dll in @(Get-ChildItem -LiteralPath $root -Filter 'TopSolid.Kernel.Automating.dll' -File -Recurse -ErrorAction SilentlyContinue)) {
            if ($dll.FullName -match '[\\/]TopSolid (?:Update|Diagnostics[^\\/]*)[\\/]') { continue }
            if (Test-TsmDraftBin $dll.DirectoryName) { $candidates+=@((Resolve-Path -LiteralPath $dll.DirectoryName).Path) }
        }
    }
    $candidates=@($candidates | Sort-Object -Unique)
    if ($candidates.Count -eq 1) { return $candidates[0] }
    if ($candidates.Count -gt 1) { throw ('Multiple compatible installations found: '+($candidates -join '; ')+'. Specify -TopSolidBin explicitly.') }
    throw 'No installation containing both Automation DLLs found. Open TopSolid first, or specify -TopSolidBin with its installed bin directory.'
}
if(-not $OutputDirectory){$OutputDirectory=Join-Path $PSScriptRoot ('Drafting-audit-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))}
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
$path=Join-Path $OutputDirectory $(if($NativeCatalog){'Native-Type-Catalog.json'}else{'Drafting-dimensions.json'})
if(Test-Path -LiteralPath $path){throw 'Evidence already exists; choose a different output directory.'}
$report=[ordered]@{schema='tsm-drafting-dimensions-audit/1';read_only=$true;generated_utc=[DateTime]::UtcNow.ToString('o');status='reflection';assemblies=@();signatures=@();documents=@();warnings=@();log_check=$null}
if($NativeCatalog){$report.schema='spc-atelier-native-type-catalog/1';$report['reader_version']='11.2.3-native-catalog-1'}
$startLog=$null
try{
    $TopSolidBin=Find-TsmDraftBin $TopSolidBin
    $report['topsolid_bin']=$TopSolidBin
    Write-Host "TopSolid Automation: $TopSolidBin"
    if($TopSolidLog){$startLog=Get-Item -LiteralPath $TopSolidLog; $startLog=[pscustomobject]@{length=$startLog.Length;created=$startLog.CreationTimeUtc}}
    $kernel=Join-Path $TopSolidBin 'TopSolid.Kernel.Automating.dll';$draft=Join-Path $TopSolidBin 'TopSolid.Cad.Drafting.Automating.dll'
    foreach($dll in @($kernel,$draft)){
        if(-not (Test-Path -LiteralPath $dll)){throw "Missing $dll"}
        $a=[Reflection.Assembly]::LoadFrom($dll)
        $report.assemblies+=@([ordered]@{name=$a.FullName;file_version=[Diagnostics.FileVersionInfo]::GetVersionInfo($dll).FileVersion;sha256=(Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash})
    }
    $ka=[Reflection.Assembly]::LoadFrom($kernel);$da=[Reflection.Assembly]::LoadFrom($draft)
    $script:DAType=@{}
    $interfaces=@('IDimensions','IAnnotations','IDraftings','ITables','IDocuments','IElements','IApplication','TopSolidHost','TopSolidDraftingHost')
    if($DeepScan){$interfaces+=@('IParameters','IEntities','IGeometries2D','IOperations','IStyles','ISketches2D')}
    foreach($a in @($ka,$da)){
        foreach($t in $a.GetExportedTypes() | Where-Object {$_.Name -in $interfaces}){
            $script:DAType[$t.FullName]=$t
            $report.signatures+=@([ordered]@{type=$t.FullName;methods=@($t.GetMethods()|Where-Object {$_.Name -match '^(Get|Is|ExportDraftTableCellValue|Connect|Disconnect|get_)'}|ForEach-Object {[ordered]@{name=$_.Name;returns=$_.ReturnType.ToString();parameters=@($_.GetParameters()|ForEach-Object {[ordered]@{name=$_.Name;type=$_.ParameterType.ToString();out=$_.IsOut}})}})})
        }
    }
    if($NativeCatalog){
        Write-Host 'Catalogue des types publics des API Kernel et Drafting'
        $report['api_catalog']=Get-TsmNativeApiCatalog @($ka,$da)
        if($ReflectionOnly){$report.status=if($report.api_catalog.status -eq 'complete'){'catalog-reflection-complete'}else{'catalog-partial'}}
    }
    if(-not $ReflectionOnly){
        if(-not (Get-Process -Name TopSolid -ErrorAction SilentlyContinue)){throw 'Open the drawing in TopSolid first.'}
        $report.status='reading'
        $script:DADrawingTextDirectory=$OutputDirectory
        Invoke-TsmDraftingAudit -Report $report -SelectDrawing:$SelectDrawing -DeepScan:$DeepScan -NativeCatalog:$NativeCatalog -SavePdf:$SavePdf -OutputDirectory $OutputDirectory
        if($report.status -ne 'cancelled'){
            if($NativeCatalog){$report.status=if($report.api_catalog.status -eq 'complete' -and $report.documents[0].native_catalog.status -eq 'complete'){'catalog-complete'}else{'catalog-partial'}}else{$report.status='read-completed-review-required'}
        }
    }
}catch{
    $report.status='blocked-or-partial';$report.warnings+=@($_.Exception.Message)
    $report['failure']=[ordered]@{message=$_.Exception.Message;error_id=$_.FullyQualifiedErrorId;line=$_.InvocationInfo.ScriptLineNumber;position=$_.InvocationInfo.PositionMessage;stack=$_.ScriptStackTrace}
    Write-Warning $_.Exception.Message
}
finally{
    Disconnect-TsmDraftHost
    if($startLog){
        try{
            $end=Get-Item -LiteralPath $TopSolidLog
            if($end.CreationTimeUtc -ne $startLog.created -or $end.Length -lt $startLog.length){throw 'Log rotated/truncated; comparison unavailable.'}
            $stream=[IO.File]::Open($end.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
            try{[void]$stream.Seek($startLog.length,[IO.SeekOrigin]::Begin);$reader=New-Object IO.StreamReader($stream);$added=$reader.ReadToEnd()}finally{$stream.Dispose()}
            $report.log_check=[ordered]@{status='appended-window';invalid_cast_count=[regex]::Matches($added,'System\.InvalidCastException').Count;argument_exception_count=[regex]::Matches($added,'System\.ArgumentException').Count;note='All processes/commands in this log window; counts do not prove attribution.'}
        }catch{$report.log_check=[ordered]@{status='unverified';reason=$_.Exception.Message}}
    }
    [void][IO.Directory]::CreateDirectory($OutputDirectory)
    $json=ConvertTo-Json -InputObject $report -Depth 35
    $fs=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$bytes=[Text.Encoding]::UTF8.GetBytes($json);$fs.Write($bytes,0,$bytes.Length)}finally{$fs.Dispose()}
    Write-Host "Evidence: $path"
}
if($report.status -eq 'blocked-or-partial' -or $report.status -eq 'catalog-partial'){exit 1}
if($report.status -eq 'cancelled'){exit 2}
