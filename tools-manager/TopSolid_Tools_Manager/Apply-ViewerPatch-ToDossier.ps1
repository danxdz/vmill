param([Parameter(Mandatory=$true)][string]$InputFile,[string]$OutputFile)
$ErrorActionPreference='Stop'
$source=(Resolve-Path -LiteralPath $InputFile).Path
if([IO.Path]::GetExtension($source) -ne '.html'){throw 'Expected a generated HTML dossier.'}
if(-not $OutputFile){$OutputFile=Join-Path ([IO.Path]::GetDirectoryName($source)) ([IO.Path]::GetFileNameWithoutExtension($source)+'.patched.html')}
$target=[IO.Path]::GetFullPath($OutputFile)
if(Test-Path -LiteralPath $target){throw ('Output already exists; no files changed: '+$target)}
$text=[IO.File]::ReadAllText($source)
$edits=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'ViewerPatch.json') -Raw -Encoding UTF8|ConvertFrom-Json
foreach($edit in @($edits)){
    $before=[string]$edit.old;$after=[string]$edit.new
    $i=$text.IndexOf($before,[StringComparison]::Ordinal)
    if($i -lt 0){$before=$before.Replace("`n","`r`n");$after=$after.Replace("`n","`r`n");$i=$text.IndexOf($before,[StringComparison]::Ordinal)}
    if($i -lt 0 -or $text.IndexOf($before,$i+$before.Length,[StringComparison]::Ordinal) -ge 0){throw 'HTML does not match the reviewed Claude baseline; regenerate using the updated templates. No files written.'}
    $text=$text.Substring(0,$i)+$after+$text.Substring($i+$before.Length)
}
[IO.File]::WriteAllText($target,$text,(New-Object Text.UTF8Encoding($false)))
Write-Host ('Created: '+$target)
Write-Host 'Original HTML unchanged. Native geometry not re-exported.'
