param([switch]$CheckOnly,[string]$TopSolidBin)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$log = $null
try {
    $base = $env:LOCALAPPDATA
    if ([string]::IsNullOrWhiteSpace($base)) { $base = [IO.Path]::GetTempPath() }
    $logDir = Join-Path $base 'TopSolidToolsManager\logs'
    [void][IO.Directory]::CreateDirectory($logDir)
    $log = Join-Path $logDir ('startup-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'.log')
} catch { Write-Warning ('Cannot create startup log: '+$_.Exception.Message) }
function Write-StartupLine([string]$Message) {
    Write-Host $Message
    if ($log) { try { [IO.File]::AppendAllText($log,((Get-Date -Format 'HH:mm:ss')+' '+$Message+[Environment]::NewLine),[Text.Encoding]::UTF8) } catch { Write-Warning $_.Exception.Message } }
}
try {
    Write-StartupLine 'TopSolid Tools Manager 9.19.100 - preflight'
    $required = @('TopSolid-Tools-Manager.ps1','Read-DraftingDimensions.ps1','Modules\Drafting-Control-UI.ps1','Modules\Drafting-Dimensions.ps1','Build-DraftingControl.py','Export-DraftingSelection.py','SPC_Cap_Engine.py','CadBackend\runtime\python.exe','CadBackend\runtime\pythonw.exe','CadBackend\Start-Drawing-Engine.ps1','CadBackend\drawing_server.py')
    foreach ($rel in $required) { if (-not (Test-Path -LiteralPath (Join-Path $root $rel) -PathType Leaf)) { throw ('Missing package file: '+$rel) } }
    $sources = @((Join-Path $root 'TopSolid-Tools-Manager.ps1'),(Join-Path $root 'Read-DraftingDimensions.ps1'),(Join-Path $root 'CadBackend\Start-Drawing-Engine.ps1'))
    $sources += @(Get-ChildItem -LiteralPath (Join-Path $root 'Modules') -Filter '*.ps1' -File | ForEach-Object {$_.FullName})
    foreach ($source in $sources) {
        $tokens = $null; $issues = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$issues)
        if ($issues.Count -gt 0) {
            foreach ($issue in $issues) { Write-StartupLine ('{0}:{1}:{2}: {3}' -f $source,$issue.Extent.StartLineNumber,$issue.Extent.StartColumnNumber,$issue.Message) }
            throw ('PowerShell parser failed: '+$source)
        }
        if ([regex]::IsMatch([IO.File]::ReadAllText($source),'[\u2018\u2019\u201c\u201d]')) { throw ('Typographic quote in source: '+$source) }
    }
    Write-StartupLine ('PASS - '+$sources.Count+' PowerShell sources parsed.')
    $python = Join-Path $root 'CadBackend\runtime\python.exe'
    & $python -I -c "import sys,decimal,json,csv,hashlib,importlib.util; print(sys.version)"
    if ($LASTEXITCODE -ne 0) { throw 'Portable Python failed to start.' }
    Write-StartupLine 'PASS - portable Python started.'
    if ($CheckOnly) { Write-StartupLine 'Preflight complete. No TopSolid connection attempted.'; exit 0 }
    # Preserve the existing optional drawing-engine launch. A failed engine must
    # not conceal the main application's startup or its error message.
    $hostExe = Join-Path $PSHOME 'powershell.exe'
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'CadBackend\Start-Drawing-Engine.ps1')
    if ($LASTEXITCODE -ne 0) { Write-StartupLine ('WARNING - drawing engine startup returned '+$LASTEXITCODE) }
    Write-StartupLine 'Starting application. Open TopSolid before using native features.'
    $main = Join-Path $root 'TopSolid-Tools-Manager.ps1'
    if ($TopSolidBin) { & $main -TopSolidBin $TopSolidBin } else { & $main }
    exit 0
} catch {
    Write-StartupLine ('STARTUP FAILED: '+$_.Exception.Message)
    Write-StartupLine ([string]$_.InvocationInfo.PositionMessage)
    Write-StartupLine ([string]$_.ScriptStackTrace)
    if ($log) { Write-Host ('Startup log: '+$log) -ForegroundColor Yellow }
    Write-Host 'Check that TopSolid is open and that this ZIP was extracted completely.' -ForegroundColor Yellow
    exit 1
}
