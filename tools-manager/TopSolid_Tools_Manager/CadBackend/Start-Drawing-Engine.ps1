$ErrorActionPreference='Stop'
try {
    $health=Invoke-RestMethod -Uri 'http://127.0.0.1:8766/health' -TimeoutSec 1
    if($health.engine -eq 'tsm-drawing/2'){exit 0}
    if($health.engine -eq 'tsm-drawing/1'){
        $listener=Get-NetTCPConnection -LocalPort 8766 -State Listen -ErrorAction Stop|Select-Object -First 1
        $owner=Get-CimInstance Win32_Process -Filter ('ProcessId='+$listener.OwningProcess)
        $expected=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'drawing_server.py'))).Replace('/','\')
        if($owner.CommandLine -and $owner.CommandLine.Replace('/','\').IndexOf($expected,[StringComparison]::OrdinalIgnoreCase) -ge 0){
            Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
        }else{throw 'Port 8766 is occupied by a different service.'}
    }else{throw 'Port 8766 is occupied by a different service.'}
} catch {
    if($_.Exception.Message -like '*different service*'){throw}
}
$python=Join-Path $PSScriptRoot 'runtime\pythonw.exe'
if(-not(Test-Path -LiteralPath $python)){throw 'Portable drawing runtime missing in CadBackend/runtime.'}
$worker=Join-Path $PSScriptRoot 'drawing_server.py'
Start-Process -FilePath $python -ArgumentList ('"'+$worker+'"') -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
