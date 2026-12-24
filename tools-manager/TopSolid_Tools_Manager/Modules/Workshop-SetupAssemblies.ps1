# Identify actual included setup assemblies by native inclusion/occurrence/source
# links. This establishes identity and membership, not a fixture safety rating.
function Get-TsmSetupAssemblies {
    param($Document,[array]$Assets)
    $docs=[TopSolid.Kernel.Automating.TopSolidHost]::Documents;$els=[TopSolid.Kernel.Automating.TopSolidHost]::Elements;$asm=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies
    $revision=Get-TsmWorkshopRevision $Document
    foreach($e in @($els.GetElements($Document))|Select-Object -First 5000){
        if(-not $asm.IsInclusion($e)){continue}
        $def=$asm.GetInclusionDefinitionDocument($e);$source=Get-TsmWorkshopRevision $def
        $assetsForSource=@($Assets|Where-Object {$_.group -eq 'References' -and $_.source_document_id -ceq $source})
        if($assetsForSource.Count -ne 1){continue}
        $child=$asm.GetInclusionChildOccurrence($e)
        if($child.IsEmpty -or $els.GetTypeFullName($child) -cne 'TopSolid.Cad.Design.DB.AssemblyEntity'){continue}
        $parts=@(foreach($part in @($els.GetConstituents($child))|Select-Object -First 200){
            if(-not ($asm.IsPartOccurrence($part) -or $asm.IsAssemblyOccurrence($part))){continue}
            $partDoc=$asm.GetOccurrenceDefinition($part)
            [ordered]@{native_key=(Get-TsmWorkshopNativeKey $part);source_document_id=(Get-TsmWorkshopRevision $partDoc);pdm_id=[string]$docs.GetPdmObject($partDoc).Id;name=$docs.GetName($partDoc)}
        })
        [pscustomobject]@{cam_document_id=$revision;inclusion_key=(Get-TsmWorkshopNativeKey $e);occurrence_key=(Get-TsmWorkshopNativeKey $child);source_document_id=$source;pdm_id=[string]$docs.GetPdmObject($def).Id;name=$docs.GetName($def);asset=$assetsForSource[0].id;parts=$parts;identity_status='native_inclusion_checked';role='setup_assembly';fixture_assignment='not_exposed'}
    }
}
