# Native APT is an independent source: never reinterpret empty ToolPath values.
function Read-TsmVmillAptFile {
    param([string]$Path,[string]$OutputRoot)
    $full=[IO.Path]::GetFullPath($Path);$prefix=[IO.Path]::GetFullPath($OutputRoot).TrimEnd('\')+'\'
    if(-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($full) -ine '.apt'){throw 'Unexpected APT output path.'}
    $item=Get-Item -LiteralPath $full -ErrorAction Stop
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'APT output must be a regular file.'}
    if($item.Length -le 0 -or $item.Length -gt 10MB){throw 'APT output size is invalid.'}
    $bytes=[IO.File]::ReadAllBytes($full);$encoding='utf-8'
    try {$text=([Text.UTF8Encoding]::new($false,$true)).GetString($bytes)}catch{$encoding='windows-1252';$text=[Text.Encoding]::GetEncoding(1252).GetString($bytes)}
    $gotoCount=[regex]::Matches($text,'(?im)^\s*GOTO\s*/').Count
    $circleCount=[regex]::Matches($text,'(?i)\(CIRCLE/').Count
    return [ordered]@{path=('NativeAPT/'+$item.Name);bytes=$item.Length;sha256=(Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant();bytes_base64=[Convert]::ToBase64String($bytes);text_encoding=$encoding;text=$text;goto_records=$gotoCount;circle_definitions=$circleCount}
}
function Export-TsmVmillNativeApt {
    param($Document,[string]$Root,[string[]]$OperationKeys)
    $report=[ordered]@{schema='vmill-native-apt/1';status='unavailable';cam_document_id=(Get-TsmWorkshopRevision $Document);files=@();messages=@();native_call_started=$false;source_state_preserved=$false;playback_ready=$false;coordinate_frame='exporter_native_unmapped';units='exporter_defined';operation_keys=@()}
    $started=[Diagnostics.Stopwatch]::StartNew();$before=$null
    try {
        $post=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::NCPostProcessor
        $operations=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Operations
        $application=[TopSolid.Kernel.Automating.TopSolidHost]::Application
        if($application.ActiveCommandFullName){throw 'Finish the active TopSolid command before APT export.'}
        if((Get-TsmWorkshopRevision $script:Documents.EditedDocument) -cne $report.cam_document_id){throw 'Active CAM changed before APT export.'}
        $sdk=Split-Path -Parent ([TopSolid.Kernel.Automating.TopSolidHost].Assembly.Location)
        $config=Join-Path $sdk 'PostProcessors/TopSolid/TopSolid_Apt_IBMmillturn.ini'
        if(-not (Test-Path -LiteralPath $config -PathType Leaf)){throw 'Installed TopSolid IBM mill-turn APT exporter is unavailable.'}
        $directory=Join-Path ([IO.Path]::GetFullPath($Root)) 'NativeAPT'
        if(Test-Path -LiteralPath $directory){throw 'NativeAPT already exists; refusing to overwrite or reuse stale trajectories.'}
        $selection=New-Object 'System.Collections.Generic.List[TopSolid.Cam.NC.Kernel.Automating.ElementExId]'
        foreach($task in $operations.GetOperations($Document)){
            if($OperationKeys -and (Get-TsmWorkshopNativeKey $task) -cnotin $OperationKeys){continue}
            $ex=[TopSolid.Cam.NC.Kernel.Automating.ElementExId]::new($task)
            $nc=$operations.GetNCOperation($ex)
            if($nc.IsEmpty){continue}
            $selection.Add($ex);$report.operation_keys+=@(Get-TsmWorkshopNativeKey $task)
        }
        if(-not $selection.Count){throw 'No native NC operations are available for APT export.'}
        if($OperationKeys -and $selection.Count -ne @($OperationKeys|Select-Object -Unique).Count){throw 'Requested native operation selection is incomplete.'}
        [void][IO.Directory]::CreateDirectory($directory)
        $options=New-Object 'System.Collections.Generic.List[TopSolid.Kernel.Automating.KeyValue]'
        foreach($pair in @(@('BATCH_MODE_DIRECTORY',$directory),@('AUTOMATIC','ON'),@('ISO_VIEW','OFF'))){$options.Add([TopSolid.Kernel.Automating.KeyValue]::new($pair[0],$pair[1]))}
        $before=@{post=[string]$post.GetNCPostProcessorId($Document);dirty=[bool]$script:Documents.IsDirty($Document)}
        $messages=New-Object 'System.Collections.Generic.List[string]'
        try {
            $report.native_call_started=$true
            $returned=@($post.GenerateNCCodesForSelectionWithOptions($Document,$config,$options,$selection,[ref]$messages))
        } finally {
            $report.source_state_preserved=($before.post -ceq [string]$post.GetNCPostProcessorId($Document)) -and ($before.dirty -eq [bool]$script:Documents.IsDirty($Document)) -and ((Get-TsmWorkshopRevision $script:Documents.EditedDocument) -ceq $report.cam_document_id)
        }
        $report.messages=@($messages|ForEach-Object {[string]$_});$report.exporter=$config
        if(-not $report.source_state_preserved){throw 'Native CAM state changed during APT export; output is not validated.'}
        $size=0L
        foreach($file in $returned){$read=Read-TsmVmillAptFile -Path $file -OutputRoot $directory;$size+=$read.bytes;if($size -gt 10MB){throw 'Combined APT output exceeds 10 MB.'};$report.files+=@($read)}
        if(-not $report.files.Count){throw 'The native exporter returned no APT files.'}
        $report.status=if($report.messages.Count){'exported_with_messages'}else{'exported'}
    } catch {$report.error=$_.Exception.Message} finally {$report.seconds=$started.Elapsed.TotalSeconds}
    return $report
}
