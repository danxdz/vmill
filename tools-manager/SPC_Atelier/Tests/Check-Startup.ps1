$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$failures=0
foreach($file in @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File -Recurse)){
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if($errors.Count -gt 0){
        $failures+=$errors.Count
        foreach($e in $errors){Write-Host ($file.Name+' : '+$e.Extent.StartLineNumber+' : '+$e.Message) -ForegroundColor Red}
    }else{Write-Host ('OK : '+$file.Name)}
}
if($failures -gt 0){exit 1}
exit 0
