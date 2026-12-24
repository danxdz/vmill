$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\Modules\Drafting-APIProbe.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('SpcProbeTest-'+[guid]::NewGuid().ToString('N'))
try{
    $table=[ordered]@{id='1';rows=2;columns=2;cells=@(
        @{row=0;column=0;text='1'},@{row=0;column=1;text='[0; 0,1]'},
        @{row=1;column=0;text='2'},@{row=1;column=1;text=''}
    )}
    $report=@{documents=@(@{dirty_unchanged=$true;tables=@($table)})}
    Write-TsmProbeTables $report $dir
    $actual=[IO.File]::ReadAllText((Join-Path $dir 'API-Table-1.csv'))
    $expected='"1";"[0; 0,1]"'+"`r`n"+'"2";""'+"`r`n"
    if($actual -cne $expected){throw 'CSV data not preserved'}
    $blocked=$false;try{Write-TsmProbeTables $report $dir}catch{$blocked=$true}
    if(-not $blocked){throw 'Overwrite was not blocked'}
    Write-Host 'Raw API CSV fixture: OK'
}finally{if(Test-Path -LiteralPath $dir){Remove-Item -LiteralPath $dir -Recurse -Force}}
