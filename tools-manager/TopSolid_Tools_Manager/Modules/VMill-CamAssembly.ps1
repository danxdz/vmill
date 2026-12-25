# Read the assembled CAM graph, including rigid tool and workpiece attachments.
# No parameter probing, modeling commands, simulation, or PDM writes.
function Get-TsmVmillCamAssembly {
 param($Document,$Setup)
 $api=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Mechanisms
 $out=[ordered]@{schema='vmill-cam-assembly/1';cam_document_id=(Get-TsmWorkshopRevision $Document);ground='';groups=@();joints=@();shapes=@();errors=@()}
 if(-not $api.IsMechanism($Document)){return $out}
 $out.ground=Get-TsmWorkshopNativeKey ($api.GetGroundRigidGroup($Document))
 foreach($group in @($api.GetRigidGroups($Document))){
  $row=[ordered]@{key=(Get-TsmWorkshopNativeKey $group);name=[string]$script:Elements.GetName($group);definitions=@();entities=@()}
  foreach($member in @($api.GetRigidGroupConstituents($group))){
   $type=[string]$script:Elements.GetTypeFullName($member)
   $row.entities+=@(Get-TsmWorkshopNativeKey $member)
   if($type -ceq 'TopSolid.Cad.Design.DB.RigidGroups.RigidGroupOccurrenceEntity' -and $script:Entities.IsOccurrence($member)){
    $definition=$script:Entities.GetOccurrenceDefinition($member)
    $row.definitions+=@([ordered]@{occurrence_key=(Get-TsmWorkshopNativeKey $member);definition_key=(Get-TsmWorkshopNativeKey $definition);source_document_id=(Get-TsmWorkshopRevision $definition.DocumentId)})
   }
  }
  $out.groups+=@($row)
 }
 foreach($joint in @($api.GetJoints($Document))){$out.joints+=@(Get-VmillJointDefinition $api $joint)}
 # Measure native CAM shapes, not source-document shapes: the CAM STEP already
 # contains the real part placement. Its solid must match the explicit PartFinish.
 if(@($Setup.parts).Count){
  foreach($part in @($Setup.parts)){
   if([string]$part.finish_shape_key -cnotmatch ('^'+[regex]::Escape($out.cam_document_id)+'#([0-9]+)$')){continue}
   $shape=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$matches[1])
   if(-not $script:Elements.Exists($shape) -or $script:Elements.GetTypeFullName($shape) -cne 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){continue}
   $measured=Get-TsmWorkshopNativeShapeEvidence -Shape $shape -Revision $out.cam_document_id -MaxFaces 5000
   if($measured){$out.shapes+=@($measured)}
  }
 }
 return $out
}
