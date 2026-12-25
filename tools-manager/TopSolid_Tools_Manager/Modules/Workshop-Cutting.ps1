# Read-only native tool function publications. No geometry creation or CAD modification.
# Shape bounds/volume are evidence for a display match, not a certified stock-removal solid.
function Get-TsmWorkshopCuttingRole {
    param([string]$Names)
    if($Names -match '(?i)CollisionAnalysisRevolutionShape|\bCARS\b|profil de r.vol(ution)? pour l.analysis|profil de r.vol(ution)? pour l.analyse'){return 'collision_profile'}
    if($Names -match '(?i)CollisionAnalysisShape|forme pour l.analyse de collision'){return 'collision_shape'}
    if($Names -match '(?i)CuttingRevolutionShape|\bCRS\b|profil de r.vol(ution)? pour mise . jour du brut'){return 'cutting_profile'}
    if($Names -match '(?i)CuttingShape|forme pour mise . jour du brut'){return 'cutting_shape'}
    if($Names -match '(?i)ToolingShank|\bCTS\b|attachement cylindrique outil|queue d.outil'){return 'shank'}
    if($Names -match '(?i)ToolingHolder|ClampingBody|porte.outil'){return 'holder'}
    if($Names -match '(?i)ToolOffset|\bTO_A\b|compensation outil'){return 'offset'}
    if($Names -match '(?i)\bCutter(?:_\d+)?\b'){return 'cutter_parameters'}
    return ''
}
function Get-TsmWorkshopNativeShapeEvidence {
    # Cutter definitions stay small. Callers that measure a whole workpiece must raise
    # MaxFaces: a machined part easily has more than 200 faces.
    param($Shape,[string]$Revision,[int]$MaxFaces=200)
    $key=Get-TsmWorkshopNativeKey $Shape
    if(-not $key -or -not $key.StartsWith($Revision+'#')){return $null}
    # Face enclosing coordinates are in the document absolute frame (SI metres).
    $faces=@($script:Shapes.GetFaces($Shape));if($faces.Count -lt 1 -or $faces.Count -gt $MaxFaces){return $null}
    $lo=@([double]::PositiveInfinity,[double]::PositiveInfinity,[double]::PositiveInfinity)
    $hi=@([double]::NegativeInfinity,[double]::NegativeInfinity,[double]::NegativeInfinity)
    foreach($face in $faces){
        [double]$xmin=0;[double]$xmax=0;[double]$ymin=0;[double]$ymax=0;[double]$zmin=0;[double]$zmax=0
        [void]$script:Shapes.GetFaceEnclosingCoordinates($face,[ref]$xmin,[ref]$xmax,[ref]$ymin,[ref]$ymax,[ref]$zmin,[ref]$zmax)
        $a=@($xmin,$ymin,$zmin);$b=@($xmax,$ymax,$zmax)
        for($i=0;$i -lt 3;$i++){
            if([double]::IsNaN($a[$i]) -or [double]::IsInfinity($a[$i]) -or [double]::IsNaN($b[$i]) -or [double]::IsInfinity($b[$i]) -or $a[$i] -gt $b[$i]){return $null}
            $lo[$i]=[math]::Min($lo[$i],1000*$a[$i]);$hi[$i]=[math]::Max($hi[$i],1000*$b[$i])
        }
    }
    $volume=[math]::Abs([double]$script:Shapes.GetShapeVolume($Shape))*1e9
    if([double]::IsNaN($volume) -or [double]::IsInfinity($volume) -or $volume -le 0){return $null}
    return [ordered]@{native_key=$key;bounds_mm=@($lo,$hi);volume_mm3=$volume;face_count=$faces.Count;scope='source_document_mm'}
}
# Dispatch by the actual publication name, never by the containing function alone.
function Get-TsmWorkshopPublicationMethod {
    param([string]$Role,[string]$Name,[string]$Friendly)
    if($Name -match '^Function Use$' -or $Friendly -eq 'Fonction'){return ''}
    if($Role -in @('cutting_shape','collision_shape','holder') -and ($Name -eq 'Shape' -or $Friendly -eq 'Forme')){return 'shape'}
    if($Role -in @('cutting_profile','collision_profile') -and ($Name -match '^(Revolution Section|Revolute Section|Section)$' -or $Friendly -match '^(Profil|Section) de r.vol(ution)?$')){return 'section'}
    if(($Role -eq 'shank' -and $Name -match 'Frame') -or ($Role -eq 'cutter_parameters' -and $Name -eq 'CuttingEdgeOrigin')){return 'frame'}
    if($Role -eq 'offset' -and $Name -eq 'PointCompensation'){return 'point'}
    return ''
}
function Get-TsmWorkshopSmartTarget {
    param($Value)
    if($null -eq $Value){return $null}
    # Use the same direct ElementId access as the established tool builder, including CLR fields.
    # Do not require a PSObject property descriptor: these API identifiers may be public fields.
    foreach($member in @('ElementId','ElementItemId','ItemId','SectionId','ProfileId','ShapeId','SketchId')){
        try{
            $x=$Value.$member
            if($null -eq $x -or $x.IsEmpty){continue}
            # Item identifiers must be unwrapped to their owning element first.
            $e=$null;try{$e=$x.ElementId}catch{}
            if($null -ne $e -and -not $e.IsEmpty -and (Get-TsmWorkshopNativeKey $e)){return $e}
            if(Get-TsmWorkshopNativeKey $x){return $x}
        }catch{}
    }
    return $null
}
function Get-TsmWorkshopSmartDescription {
    param($Value)
    if($null -eq $Value){return [ordered]@{returned_type='null'}}
    $d=[ordered]@{returned_type=$Value.GetType().FullName;members=@();values=[ordered]@{}}
    $flags=[Reflection.BindingFlags]'Public,Instance'
    $d.members=@($Value.GetType().GetFields($flags)|ForEach-Object {$_.Name})+@($Value.GetType().GetProperties($flags)|ForEach-Object {$_.Name})
    foreach($n in @('Type','ElementId','ElementItemId','ItemId','SectionId','ProfileId','ShapeId','SketchId','ItemLabel','PlaneItemLabel','IsReversed','Geometry','Section')){
        try{
            $v=$Value.$n
            if($null -eq $v){continue}
            $text=[string]$v
            if($text.Length -gt 300){$text=$text.Substring(0,300)}
            $item=[ordered]@{type=$v.GetType().FullName;value=$text}
            try{$item.is_empty=[bool]$v.IsEmpty}catch{}
            try{$id=Get-TsmWorkshopNativeKey $v;if($id){$item.native_key=$id}}catch{}
            try{$id=Get-TsmWorkshopNativeKey $v.ElementId;if($id){$item.owner_key=$id}}catch{}
            $d['values'][$n]=$item
        }catch{}
    }
    return $d
}
function Get-TsmWorkshopGeometryDefinition {
    param($Publication,[string]$Method)
    switch($Method){
        'shape'{return $script:Shapes.GetShapePublishingDefinition($Publication)}
        'section'{return $script:Geo.GetSectionPublishingDefinition($Publication)}
        'frame'{return $script:Geo.GetFramePublishingDefinition($Publication)}
        'point'{return $script:Geo.GetPointPublishingDefinition($Publication)}
        default{throw 'Unsupported publication method'}
    }
}
function Convert-TsmWorkshopBasicPoint {
    param($Point)
    if($null -eq $Point -or $null -eq $Point.X -or $null -eq $Point.Y -or $null -eq $Point.Z){throw 'Point coordinates absent'}
    $xyz=@(1000*[double]$Point.X;1000*[double]$Point.Y;1000*[double]$Point.Z)
    if(@($xyz|Where-Object {[double]::IsNaN($_) -or [double]::IsInfinity($_)}).Count -ne 0){throw 'Non-finite point'}
    return ,$xyz
}
# Only follow explicit native occurrence links, not same-name functions or library proximity.
function Resolve-TsmWorkshopGeometryPublication {
    param($Publication,[string]$Method)
    $queue=New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue([pscustomobject]@{id=$Publication;via='direct';depth=0})
    $seen=@{};$attempts=@()
    while($queue.Count -gt 0 -and $seen.Count -lt 8){
        $node=$queue.Dequeue();$id=$node.id;$key=Get-TsmWorkshopNativeKey $id
        if(-not $key -or $seen.ContainsKey($key)){continue};$seen[$key]=$true
        $attempt=[ordered]@{publication_key=$key;via=$node.via;method=$Method;status='unresolved';detail=''}
        try{
            $smart=Get-TsmWorkshopGeometryDefinition $id $Method
            $attempt.smart=Get-TsmWorkshopSmartDescription $smart
            $target=Get-TsmWorkshopSmartTarget $smart
            if($null -ne $target){
                $attempt.status='reference_resolved';$attempt.target_key=Get-TsmWorkshopNativeKey $target;$attempts+=@($attempt)
                return [pscustomobject]@{target=$target;smart=$smart;via=$node.via;attempts=$attempts}
            }
            # Basic points are literal native geometry, not element references. Only
            # direct results may enter preview; never apply an inherited definition frame.
            if($Method -eq 'point' -and $node.via -eq 'direct' -and [string]$smart.Type -eq 'Basic'){
                try{
                    $xyz=Convert-TsmWorkshopBasicPoint $smart.Geometry
                    $attempt.status='basic_geometry_read';$attempts+=@($attempt)
                    return [pscustomobject]@{target=$null;smart=$smart;via=$node.via;attempts=$attempts;basic_point_mm=$xyz;publication_key=$key}
                }catch{$attempt.detail='Basic point rejected: '+$_.Exception.Message}
            }
            if(-not $attempt.detail){$attempt.detail='Getter returned no usable native element reference.'}
        }catch{$attempt.detail=($_.Exception.Message -replace '[\r\n]+',' ')}
        $attempts+=@($attempt)
        if($node.depth -ge 3){continue}
        # Prefer the source chain; definition is considered only when it is the same explicit link
        # or the source is unavailable. Never choose between competing definition branches.
        try{
            $src=$script:Entities.GetOccurrenceSource($id)
            if($null -ne $src -and -not $src.IsEmpty -and (Get-TsmWorkshopNativeKey $src)){
                $queue.Enqueue([pscustomobject]@{id=$src;via='occurrence_source';depth=($node.depth+1)});continue
            }
        }catch{$attempt.source_error=$_.Exception.Message}
        try{
            $def=$script:Entities.GetOccurrenceDefinition($id)
            if($null -ne $def -and -not $def.IsEmpty -and (Get-TsmWorkshopNativeKey $def)){
                $queue.Enqueue([pscustomobject]@{id=$def;via='occurrence_definition';depth=($node.depth+1)})
            }
        }catch{$attempt.definition_error=$_.Exception.Message}
    }
    return [pscustomobject]@{target=$null;smart=$null;via='';attempts=$attempts}
}
# A cross-document definition can be brought into the exported frame only by an exact,
# unique native occurrence in that document. No name or nearest-shape inference.
function Find-TsmWorkshopLocalOccurrence {
    param($Target,$Document,[string]$Method,[string]$Revision)
    $wanted=Get-TsmWorkshopNativeKey $Target
    if(-not $wanted){return [pscustomobject]@{target=$null;status='missing_target_key';matches=@()}}
    if($wanted.StartsWith($Revision+'#')){return [pscustomobject]@{target=$Target;status='same_document';matches=@($wanted)}}
    # Bound scan of the actual shapes/sketches only; avoid re-walking all CAM nodes.
    $inventory=if($Method -eq 'shape'){@($script:Shapes.GetShapes($Document))}elseif($Method -eq 'section'){@($script:Sketches2D.GetSketches($Document))}else{@()}
    if(@($inventory).Count -gt 500){return [pscustomobject]@{target=$null;status='inventory_limit';matches=@()}}
    $matches=@{};$errors=0
    foreach($candidate in @($inventory)){
        $ck=Get-TsmWorkshopNativeKey $candidate
        if(-not $ck -or -not $ck.StartsWith($Revision+'#')){continue}
        try{
            if(-not $script:Entities.IsOccurrence($candidate)){continue}
            $a=Get-TsmWorkshopNativeKey ($script:Entities.GetOccurrenceSource($candidate))
            $b=Get-TsmWorkshopNativeKey ($script:Entities.GetOccurrenceDefinition($candidate))
            if($wanted -eq $a -or $wanted -eq $b){$matches[$ck]=$candidate}
        }catch{$errors++}
    }
    if($errors -eq 0 -and $matches.Count -eq 1){return [pscustomobject]@{target=@($matches.Values)[0];status='unique_native_occurrence';matches=@($matches.Keys)}}
    return [pscustomobject]@{target=$null;status=if($errors){'incomplete_occurrence_inventory'}elseif($matches.Count -gt 1){'ambiguous_occurrence'}else{'no_local_occurrence'};matches=@($matches.Keys);errors=$errors}
}
# Extract the original 2D sketch, not a 3D profile cast. Samples are for inspection,
# not a certified curve or a stock-removal solid; the revolution axis remains unverified.
function Get-TsmWorkshopSketchEvidence {
    param($Target,[string]$Revision)
    $key=Get-TsmWorkshopNativeKey $Target
    if(-not $key -or -not $key.StartsWith($Revision+'#')){return $null}
    $sketches=$script:Sketches2D
    if($null -eq $sketches -or -not $sketches.IsSketch($Target)){return $null}
    $vertices=@($sketches.GetVertices($Target));if($vertices.Count -gt 300){throw 'Sketch vertex limit (300) exceeded'}
    $points=@(foreach($v in $vertices){$p=$sketches.GetVertexPoint($v);[ordered]@{vertex=[string]$v;xy_mm=@((1000*[double]$p.X),(1000*[double]$p.Y))}})
    $profiles=@($sketches.GetProfiles($Target));$sections=@($sketches.GetSections($Target));$segments=@($sketches.GetSegments($Target))
    $result=[ordered]@{native_key=$key;coordinate_scope='sketch_local_2d_mm';vertices=$points;profiles=@($profiles|ForEach-Object {[string]$_});sections=@($sections|ForEach-Object {[string]$_});profile_segments=@();section_profiles=@();sampled_segments=@();warnings=@();revolution_axis_verified=$false}
    try{
        $plane=$sketches.GetPlane($Target)
        $frame=$plane.Frame
        if($null -ne $frame -and $null -ne $frame.Origin -and $null -ne $frame.XDirection -and $null -ne $frame.YDirection -and $null -ne $frame.ZDirection){$result.plane_matrix_mm=Convert-TsmWorkshopFrame $frame}
        else{$result.plane_description=[string]$plane;$result.warnings+=@('Sketch plane frame not exposed as Frame; no frame inferred.')}
    }catch{$result.warnings+=@('Sketch plane: '+$_.Exception.Message)}
    foreach($pr in @($profiles|Select-Object -First 80)){
        try{$result.profile_segments+=@([ordered]@{id=[string]$pr;closed=[bool]$sketches.IsProfileClosed($pr);segments=@($sketches.GetProfileSegments($pr)|ForEach-Object {[string]$_})})}catch{$result.warnings+=@('Profile: '+$_.Exception.Message)}
    }
    foreach($se in @($sections|Select-Object -First 80)){
        try{$result.section_profiles+=@([ordered]@{id=[string]$se;profiles=@($sketches.GetSectionProfiles($se)|ForEach-Object {[string]$_})})}catch{$result.warnings+=@('Section: '+$_.Exception.Message)}
    }
    if($segments.Count -gt 160){$result.warnings+=@('Segment inventory exceeds 160; samples omitted.');return $result}
    foreach($seg in $segments){
        try{
            if($sketches.IsSegmentConstruction($seg)){continue}
            [double]$lo=0;[double]$hi=0;$sketches.GetSegmentRange($seg,[ref]$lo,[ref]$hi)
            if([double]::IsNaN($lo) -or [double]::IsInfinity($lo) -or [double]::IsNaN($hi) -or [double]::IsInfinity($hi)){throw 'Non-finite range'}
            $kind=[string]$sketches.GetSegmentCurveType($seg);$samples=if($kind -eq 'Line'){1}else{16}
            $xy=@(for($i=0;$i -le $samples;$i++){$pt=$sketches.GetSegmentPoint($seg,($lo+($hi-$lo)*$i/$samples));[ordered]@{x_mm=1000*[double]$pt.X;y_mm=1000*[double]$pt.Y}})
            $result.sampled_segments+=@([ordered]@{id=[string]$seg;curve_type=$kind;reversed=[bool]$sketches.IsSegmentReversed($seg);range=@($lo,$hi);samples=$xy})
        }catch{$result.warnings+=@('Segment '+[string]$seg+': '+$_.Exception.Message)}
    }
    return $result
}
function Get-TsmWorkshopCuttingEvidence {
    param($Document)
    $revision=Get-TsmWorkshopRevision $Document
    $out=[ordered]@{schema='tsm-native-cutting/1';source_document_id=$revision;units='mm';functions=@();shape_candidates=@();warnings=@();collision_ready=$false}
    if(-not $revision){$out.warnings+=@('Missing source revision');return $out}
    # Only the exported source document is queried. Inherited publications are resolved by the host;
    # never use bounds from a different document as if they were in the exported coordinate frame.
    $shapeCache=@{};$functions=@($script:Entities.GetFunctions($Document));if($functions.Count -gt 80){$out.warnings+=@('Function inventory capped at 80')}
    foreach($fn in @($functions|Select-Object -First 80)){
        $name=Safe-FriendlyName $fn;$occ='';$def=''
        try{$occ=[string]$script:Entities.GetFunctionOccurrenceName($fn)}catch{}
        try{$def=Safe-DocumentName ($script:Entities.GetFunctionDefinition($fn))}catch{}
        $role=Get-TsmWorkshopCuttingRole ($occ+' '+$name+' '+$def+' '+(Safe-ElementName $fn))
        if(-not $role){continue}
        $row=[ordered]@{native_key=(Get-TsmWorkshopNativeKey $fn);name=$name;occurrence=$occ;definition=$def;role=$role;publications=@()}
        try{$pubs=@($script:Entities.GetFunctionPublishings($fn))}catch{$out.warnings+=@('Function publications '+$occ+': '+$_.Exception.Message);continue}
        foreach($p in @($pubs|Select-Object -First 40)){
            $pn=Safe-ElementName $p;$pf=Safe-FriendlyName $p
            $r=[ordered]@{native_key=(Get-TsmWorkshopNativeKey $p);name=$pn;friendly=$pf;target_key='';target_name='';kind='unresolved';api='';status='unresolved';detail=''}
            $method=Get-TsmWorkshopPublicationMethod $role $pn $pf
            if($method){
                $r.api=$method
                try{
                    $resolved=Resolve-TsmWorkshopGeometryPublication $p $method
                    $r.attempts=@($resolved.attempts)
                    $target=$resolved.target
                    if($null -eq $target -and $method -eq 'point' -and $resolved.via -eq 'direct' -and $null -ne $resolved.basic_point_mm -and $r.native_key -and $r.native_key.StartsWith($revision+'#') -and $resolved.publication_key -eq $r.native_key){
                        $r.kind='point';$r.status='basic_geometry_read';$r.reference_path='direct';$r.published_point_mm=$resolved.basic_point_mm;$r.point_scope='publication_returned_geometry_unverified';$r.detail='Native Basic coordinates; alignment with exported source geometry must be verified.'
                    }elseif($null -eq $target){$r.detail='No usable reference. See attempts for native return type, fields and errors.'}
                    else{
                        $key=Get-TsmWorkshopNativeKey $target
                        $r.target_key=$key;$r.target_name=Safe-ElementName $target;$r.kind=$method;$r.status='reference_resolved';$r.reference_path=$resolved.via
                        if($method -eq 'frame'){
                            try{
                                $frame=$resolved.smart.Geometry
                                if($null -ne $frame -and $null -ne $frame.Origin){$r.published_frame_mm=Convert-TsmWorkshopFrame $frame;$r.frame_scope='publication_returned_geometry_unverified'}
                            }catch{$r.frame_error=$_.Exception.Message}
                        }
                        if($method -eq 'point'){
                            # Only a point element in the exact exported source document is trusted.
                            if($key.StartsWith($revision+'#')){
                                try{
                                    $pt=$script:Geo.GetPointGeometry($target)
                                    if($null -eq $pt -or $null -eq $pt.X -or $null -eq $pt.Y -or $null -eq $pt.Z){throw 'Point coordinates absent'}
                                    $xyz=@(1000*[double]$pt.X;1000*[double]$pt.Y;1000*[double]$pt.Z)
                                    if(@($xyz|Where-Object {[double]::IsNaN($_) -or [double]::IsInfinity($_)}).Count -ne 0){throw 'Non-finite point'}
                                    $r.published_point_mm=$xyz;$r.point_scope='source_document_mm'
                                }catch{$r.point_error=$_.Exception.Message}
                            }else{$r.detail='Point target belongs to another document; no source coordinates inferred.'}
                        }
                        if($method -in @('shape','section')){
                            $local=Find-TsmWorkshopLocalOccurrence $target $Document $method $revision
                            $r.local_status=$local.status;$r.local_matches=@($local.matches)
                            if($null -eq $local.target){
                                $r.detail='Reference found but no unique occurrence in exported document.'
                                # Retain geometry in its true definition frame for subsequent analysis,
                                # without passing it to the exported source-mesh color matcher.
                                $definitionRevision=Get-TsmWorkshopRevision $target.DocumentId
                                if($definitionRevision -and $definitionRevision -ne $revision){
                                    try{
                                        if($method -eq 'section'){$sk=Get-TsmWorkshopSketchEvidence $target $definitionRevision;if($sk){$r.definition_sketch=$sk;$r.definition_coordinate_scope='definition_document_only'}}
                                        elseif($method -eq 'shape'){$sig=Get-TsmWorkshopNativeShapeEvidence $target $definitionRevision;if($sig){$r.definition_shape=$sig;$r.definition_coordinate_scope='definition_document_only'}}
                                    }catch{$r.definition_geometry_error=$_.Exception.Message}
                                }
                            }
                            else{
                                $localKey=Get-TsmWorkshopNativeKey $local.target;$r.local_target_key=$localKey
                                if($method -eq 'shape' -and $role -in @('cutting_shape','holder')){
                                    if(-not $shapeCache.ContainsKey($localKey)){$shapeCache[$localKey]=Get-TsmWorkshopNativeShapeEvidence $local.target $revision}
                                    if($null -ne $shapeCache[$localKey]){
                                        $sig=$shapeCache[$localKey]
                                        $out.shape_candidates+=@([ordered]@{native_key=$sig.native_key;publication_key=$r.native_key;role=$role;bounds_mm=$sig.bounds_mm;volume_mm3=$sig.volume_mm3;face_count=$sig.face_count;scope=$sig.scope});$r.status='shape_signature_resolved'
                                    }else{$r.detail='Native shape identified but bounds/volume unavailable or invalid.'}
                                }
                                if($method -eq 'section'){
                                    $sk=Get-TsmWorkshopSketchEvidence $local.target $revision
                                    if($sk){$r.sketch=$sk;$r.status='sketch_read'}else{$r.detail='Native section target is not a readable 2D sketch in the exported document.'}
                                }
                            }
                        }
                    }
                }catch{$r.detail=($_.Exception.Message -replace '[\r\n]+',' ')}
            }elseif($pn -eq 'Function Use' -or $pf -eq 'Fonction'){$r.status='not_geometry_publication'}
            if($role -eq 'offset' -and $pn -eq 'OffsetDescription'){try{$r.text_value=[string]$script:Parameters.GetTextValue($p);$r.status='source_text_read'}catch{$r.text_error=$_.Exception.Message}}
            # Keep initial/min/max and cutting parameters as source evidence only, not mounted stickout.
            if(-not $method -and $pn -ne 'OffsetDescription' -and $role -in @('shank','offset','cutter_parameters') -and ($pn+' '+$pf) -match '(?i)distance|diam.t|longueur|length|angle|rayon|radius|offset|correction'){
                # Typed dispatch: GetRealValue on a geometric publication (plane, frame...) throws inside TopSolid and floods TopSolid.log.
                $pubType='';try{$pubType=[string]$script:Elements.GetTypeFullName($p)}catch{}
                if($pubType -match '\.Parameters\.'){try{$v=[double]$script:Parameters.GetRealValue($p);if(-not [double]::IsNaN($v) -and -not [double]::IsInfinity($v)){$r.raw_si=$v;$r.status='source_parameter_read'}}catch{}}else{$r.parameter_skip='not a parameter publication: '+$pubType}
            }
            $row.publications+=@($r)
        }
        $out.functions+=@($row)
    }
    $all=@($out.functions|ForEach-Object {$_.publications})
    $out.read_summary=[ordered]@{publication_count=$all.Count;geometry_requested=@($all|Where-Object {$_.api}).Count;reference_resolved=@($all|Where-Object {$_.target_key}).Count;sketches_read=@($all|Where-Object {$_.status -eq 'sketch_read'}).Count;shape_signatures=$out.shape_candidates.Count;compensation_publications=@($all|Where-Object {$_.name -eq 'PointCompensation'}).Count;compensation_points_read=@($all|Where-Object {$_.name -eq 'PointCompensation' -and $_.point_scope -eq 'source_document_mm'}).Count;compensation_basic_preview_read=@($all|Where-Object {$_.name -eq 'PointCompensation' -and $_.status -eq 'basic_geometry_read'}).Count;compensation_descriptions_read=@($all|Where-Object {$_.name -eq 'OffsetDescription' -and $_.status -eq 'source_text_read' -and $_.text_value}).Count}
    return $out
}
