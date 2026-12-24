# Native DXF is a read-only export fallback for text absent from public dimension getters.
# It is never treated as proof of a dimension-to-marker relationship.
function Export-TsmDraftRenderedText {
    param($Record,$Document,$Docs)
    $ev=[ordered]@{schema='tsm-draft-rendered-text/1';status='not-configured';file='';revision=[string]$Document.PdmDocumentId;sha256='';note='Rendered text candidates only; native dimension/marker binding unavailable.'}
    $Record['rendered_text']=$ev
    $directoryVariable=Get-Variable -Name DADrawingTextDirectory -Scope Script -ErrorAction SilentlyContinue
    if(-not $directoryVariable -or -not $directoryVariable.Value){return}
    try{
        Assert-TsmDraftIdle
        $app=$script:DAApplication;$eligible=@()
        for($index=0;$index -lt $app.ExporterCount;$index++){
            $name='';$extensions=[string[]]@();$app.GetExporterFileType($index,[ref]$name,[ref]$extensions)
            if($extensions -notcontains '.dxf'){continue}
            Assert-TsmDraftIdle
            if($app.IsExporterValid($index) -and $Docs.CanExport($index,$Document)){$eligible+=@($index)}
        }
        if($eligible.Count -ne 1){$ev.status='no-unique-dxf-exporter';return}
        [void][IO.Directory]::CreateDirectory([string]$directoryVariable.Value)
        $target=Join-Path ([string]$directoryVariable.Value) 'Native-drawing.dxf'
        if(Test-Path -LiteralPath $target){throw 'Rendered drawing evidence already exists.'}
        Write-TsmDraftStage 'Lecture du texte rendu du plan (DXF natif, sans PDF)'
        Assert-TsmDraftIdle
        [void]$Docs.Export([int]$eligible[0],$Document,$target)
        Assert-TsmDraftIdle
        if(-not (Test-Path -LiteralPath $target -PathType Leaf)){throw 'Native DXF exporter returned no file.'}
        $ev.file='Native-drawing.dxf';$ev.sha256=(Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant();$ev.status='exported'
    }catch{Assert-TsmDraftIdle;$ev.status='unavailable';$ev['error']=$_.Exception.GetBaseException().Message}
}
