Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-LFZipEntryBytes($Archive,[string]$Name){
 $entry=$Archive.GetEntry($Name);if(-not $entry){throw "Missing package part: $Name"}
 $stream=$entry.Open();$memory=[IO.MemoryStream]::new()
 try{$stream.CopyTo($memory);$memory.ToArray()}finally{$stream.Dispose();$memory.Dispose()}
}
function Read-LFZipXml($Archive,[string]$Name,[switch]$PreserveWhitespace){
 $entry=$Archive.GetEntry($Name);if(-not $entry){throw "Missing package part: $Name"}
 $xml=[Xml.XmlDocument]::new();$xml.PreserveWhitespace=[bool]$PreserveWhitespace;$xml.XmlResolver=$null
 $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
 $stream=$entry.Open()
 try{$reader=[Xml.XmlReader]::Create($stream,$settings);try{$xml.Load($reader)}finally{$reader.Dispose()}}finally{$stream.Dispose()}
 return ,$xml
}
function Get-LFBytesHash([byte[]]$Bytes){
 $sha=[Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','')}finally{$sha.Dispose()}
}
function Get-LFPartTarget([string]$Part,[string]$Target){
 ([Uri]::new([Uri]('http://package.invalid/'+$Part),$Target)).AbsolutePath.TrimStart('/')
}
function Get-LFNativeParagraphChildren($Paragraph,$Relationships,$Archive,[string]$Part){
 # PowerPoint merges adjacent plain text runs whose formatting is identical.
 $drawing=$Paragraph.NamespaceURI
 $pending=$null;$format=$null;$text=''
 foreach($child in $Paragraph.ChildNodes){
  $parts=@($child.ChildNodes)
  $simple=$child.NamespaceURI -eq $drawing -and $child.LocalName -eq 'r' -and -not $child.Attributes.Count -and
          $parts.Count -eq 2 -and $parts[0].NamespaceURI -eq $drawing -and $parts[0].LocalName -eq 'rPr' -and
          $parts[1].NamespaceURI -eq $drawing -and $parts[1].LocalName -eq 't' -and -not $parts[1].Attributes.Count -and
          @($parts[1].ChildNodes|Where-Object {$_.NodeType -notin 'Text','Whitespace','SignificantWhitespace'}).Count -eq 0
  # A lone empty text run in an otherwise empty text box has no text to render.
  if($simple -and $parts[1].InnerText.Length -eq 0 -and
     $Paragraph.ParentNode.LocalName -eq 'txBody' -and
     $Paragraph.ParentNode.NamespaceURI -eq 'http://schemas.openxmlformats.org/presentationml/2006/main' -and
     @($Paragraph.ParentNode.ChildNodes|Where-Object {$_.LocalName -eq 'p' -and $_.NamespaceURI -eq $drawing}).Count -eq 1 -and
     @($Paragraph.ChildNodes|Where-Object {$_.NodeType -eq 'Element' -and $_.LocalName -ne 'pPr'}).Count -eq 1 -and
     -not $parts[0].SelectSingleNode(".//*[local-name()='hlinkClick' or local-name()='hlinkMouseOver' or local-name()='extLst']")){continue}
  $childFormat=if($simple){ConvertTo-LFNativeXml $parts[0] $Relationships $Archive $Part}
  if($pending -and (!$simple -or $childFormat -cne $format)){
   $pending.LastChild.InnerText=$text
   ConvertTo-LFNativeXml $pending $Relationships $Archive $Part
   $pending=$null
  }
  if($simple){
   if(!$pending){$pending=$child.CloneNode($true);$format=$childFormat;$text=''}
   $text+=$parts[1].InnerText
  }else{ConvertTo-LFNativeXml $child $Relationships $Archive $Part}
 }
 if($pending){
  $pending.LastChild.InnerText=$text
  ConvertTo-LFNativeXml $pending $Relationships $Archive $Part
 }
}
function Test-LFRedundantBlankParagraphFormatting($Node,$Relationships,$Archive,[string]$Part){
 $drawing='http://schemas.openxmlformats.org/drawingml/2006/main'
 $paragraph=$Node.ParentNode
 if($Node.NamespaceURI -ne $drawing -or $paragraph.NamespaceURI -ne $drawing -or $paragraph.LocalName -ne 'p'){return $false}
 if($paragraph.SelectSingleNode("*[namespace-uri() != '$drawing' or (local-name() != 'pPr' and local-name() != 'endParaRPr')]")){return $false}
 $previous=$paragraph.SelectSingleNode('preceding-sibling::*[1]')
 $next=$paragraph.SelectSingleNode('following-sibling::*[1]')
 $properties="*[local-name()='pPr' and namespace-uri()='$drawing']"
 $pPr=$paragraph.SelectSingleNode($properties)
 if(!$pPr){return $false}
 $format=(ConvertTo-LFNativeXml $Node $Relationships $Archive $Part -KeepBlankParagraphFormatting).Replace("{$drawing}endParaRPr","{$drawing}rPr")
 $style=ConvertTo-LFNativeXml $pPr $Relationships $Archive $Part
 foreach($neighbor in @($previous,$next)){
  if(!$neighbor -or $neighbor.LocalName -ne 'p' -or $neighbor.NamespaceURI -ne $drawing){return $false}
  $neighborStyle=$neighbor.SelectSingleNode($properties)
  if(!$neighborStyle -or (ConvertTo-LFNativeXml $neighborStyle $Relationships $Archive $Part) -cne $style){return $false}
  $runs=@($neighbor.SelectNodes("*[local-name()='r' and namespace-uri()='$drawing']"))
  if(!$runs.Count){return $false}
  foreach($run in $runs){
   $runStyle=$run.SelectSingleNode("*[local-name()='rPr' and namespace-uri()='$drawing']")
   if(!$runStyle -or (ConvertTo-LFNativeXml $runStyle $Relationships $Archive $Part) -cne $format){return $false}
  }
 }
 return $true
}
function ConvertTo-LFNativeXml($Node,$Relationships,$Archive,[string]$Part,[switch]$KeepBlankParagraphFormatting){
 if($Node.NodeType -eq [Xml.XmlNodeType]::Text){
  $value=$Node.Value
  if($Node.ParentNode.LocalName -eq 't' -and $Node.ParentNode.NamespaceURI -eq 'http://schemas.openxmlformats.org/drawingml/2006/main'){
   # PowerPoint can save the same line break as an encoded CR followed by LF.
   $value=$value.Replace("`r`n","`n")
  }
  return [Security.SecurityElement]::Escape($value)
 }
 if($Node.NodeType -in 'Whitespace','SignificantWhitespace' -and $Node.ParentNode.LocalName -eq 't' -and
    $Node.ParentNode.NamespaceURI -eq 'http://schemas.openxmlformats.org/drawingml/2006/main'){return [Security.SecurityElement]::Escape($Node.Value)}
 if($Node.NodeType -ne [Xml.XmlNodeType]::Element){return ''}
 # Office may rewrite these non-instructional bookkeeping extensions/flags.
 if($Node.LocalName -eq 'creationId'){return ''}
 # PowerPoint materializes these empty formatting elements on save.
 if($Node.NamespaceURI -eq 'http://schemas.openxmlformats.org/drawingml/2006/main' -and
    -not $Node.HasChildNodes -and -not @($Node.Attributes|Where-Object {$_.Name -ne 'xmlns' -and $_.Prefix -ne 'xmlns'}).Count){
  $parent=$Node.ParentNode
  if(($Node.LocalName -eq 'effectLst' -and $parent.LocalName -eq 'bgPr' -and
      $parent.NamespaceURI -eq 'http://schemas.openxmlformats.org/presentationml/2006/main') -or
     ($Node.LocalName -eq 'endParaRPr' -and $parent.LocalName -eq 'p' -and $parent.NamespaceURI -eq $Node.NamespaceURI) -or
     ($Node.LocalName -eq 'lstStyle' -and $parent.LocalName -eq 'txBody' -and
      $parent.NamespaceURI -eq 'http://schemas.openxmlformats.org/presentationml/2006/main')){return ''}
 }
 if(!$KeepBlankParagraphFormatting -and $Node.LocalName -eq 'endParaRPr' -and (Test-LFRedundantBlankParagraphFormatting $Node $Relationships $Archive $Part)){return ''}
 # Attribute order in XML is insignificant.
 $attributes=[Collections.Generic.SortedDictionary[string,string]]::new([StringComparer]::Ordinal)
 foreach($attribute in $Node.Attributes){
  if($attribute.Prefix -eq 'xmlns' -or $attribute.Name -eq 'xmlns' -or $attribute.LocalName -eq 'dirty'){continue}
  # CT_Placeholder index defaults to zero; PowerPoint omits the explicit default on save.
  if($Node.NamespaceURI -eq 'http://schemas.openxmlformats.org/presentationml/2006/main' -and
     $Node.LocalName -eq 'ph' -and $attribute.NamespaceURI -eq '' -and
     $attribute.LocalName -eq 'idx' -and $attribute.Value -ceq '0'){continue}
  $value=$attribute.Value
  if($attribute.NamespaceURI -eq 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'){
   $relationship=$Relationships[$value]
   if(-not $relationship){$value='relationship:missing'}else{
    $target=$relationship.Target
    if($relationship.TargetMode -eq 'External'){$identity='external:'+([Uri]$target).AbsoluteUri}else{
     $targetPart=Get-LFPartTarget $Part $target;$entry=$Archive.GetEntry($targetPart)
     $identity=if($entry){'sha256:'+ (Get-LFBytesHash (Get-LFZipEntryBytes $Archive $targetPart))}else{'part:'+$targetPart}
    }
    $value='relationship:'+$relationship.Type+'|'+$identity
   }
  }
  $attributes['{'+$attribute.NamespaceURI+'}'+$attribute.LocalName]=$value
 }
 $text='<{'+$Node.NamespaceURI+'}'+$Node.LocalName
 foreach($name in $attributes.Keys){$text+=' '+$name+'="'+[Security.SecurityElement]::Escape($attributes[$name])+'"'}
 $children=@(if($Node.LocalName -eq 'p' -and $Node.NamespaceURI -eq 'http://schemas.openxmlformats.org/drawingml/2006/main'){
  Get-LFNativeParagraphChildren $Node $Relationships $Archive $Part
 }else{$Node.ChildNodes|ForEach-Object {ConvertTo-LFNativeXml $_ $Relationships $Archive $Part}})
 $children=@($children|Where-Object {$_ -ne ''})
 if(-not $children.Count){return $text+'/>'}
 $text+='>'+($children -join '')+'</{'+$Node.NamespaceURI+'}'+$Node.LocalName+'>';$text
}
function Get-LFNativeSlideSnapshot([string]$DeckPath,[int]$SlideNumber,[switch]$ExcludeNarration){
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($DeckPath)
 try{
  $presentation=Read-LFZipXml $archive 'ppt/presentation.xml'
  $presentationRels=Read-LFZipXml $archive 'ppt/_rels/presentation.xml.rels'
  $slideId=@($presentation.presentation.sldIdLst.sldId)[$SlideNumber-1]
  $rid=$slideId.GetAttribute('id','http://schemas.openxmlformats.org/officeDocument/2006/relationships')
  $slideTarget=@($presentationRels.Relationships.Relationship|Where-Object Id -eq $rid)[0].Target
  $part=Get-LFPartTarget 'ppt/presentation.xml' $slideTarget
  $xml=Read-LFZipXml $archive $part -PreserveWhitespace
  $relsPart=([IO.Path]::GetDirectoryName($part).Replace('\','/'))+'/_rels/'+[IO.Path]::GetFileName($part)+'.rels'
  $relsXml=Read-LFZipXml $archive $relsPart
  $rels=@{};foreach($r in $relsXml.Relationships.Relationship){$rels[$r.GetAttribute('Id')]=@{Type=$r.GetAttribute('Type');Target=$r.GetAttribute('Target');TargetMode=$r.GetAttribute('TargetMode')}}
  $ns=[Xml.XmlNamespaceManager]::new($xml.NameTable);$ns.AddNamespace('p','http://schemas.openxmlformats.org/presentationml/2006/main')
  $objects=@()
  foreach($node in @($xml.SelectNodes('/p:sld/p:cSld/p:spTree/*[not(self::p:nvGrpSpPr) and not(self::p:grpSpPr)]',$ns))){
   $property=$node.SelectSingleNode('./p:nvSpPr/p:cNvPr | ./p:nvPicPr/p:cNvPr | ./p:nvGraphicFramePr/p:cNvPr | ./p:nvCxnSpPr/p:cNvPr | ./p:nvGrpSpPr/p:cNvPr',$ns)
   $id=if($property){[string]$property.id}else{'?'};$name=if($property){[string]$property.name}else{''}
   if($name -like 'LectureForge_White_Avatar_Slide*'){continue}
   if($ExcludeNarration -and $name -eq ('LectureForge_Narration_Slide'+$SlideNumber.ToString('00'))){continue}
   $canonical=ConvertTo-LFNativeXml $node $rels $archive $part
   $objects+=@{id=$id;name=$name;kind=$node.LocalName;sha256=Get-LFBytesHash ([Text.Encoding]::UTF8.GetBytes($canonical));canonical=$canonical}
  }
  $properties=@()
  foreach($node in @($xml.SelectNodes('/p:sld/p:cSld/p:bg | /p:sld/p:transition',$ns))){$properties+=ConvertTo-LFNativeXml $node $rels $archive $part}
  # Compare effective color mapping. Missing slide override inherits the layout;
  # missing layout override and an empty masterClrMapping both use the master.
  # An actual layout or slide override is still captured and compared.
  $map=$xml.SelectSingleNode('/p:sld/p:clrMapOvr',$ns)
  $mapPart=$part
  if(!$map){
   $layout=@($rels.Values|Where-Object {$_.Type -eq 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout' -and $_.TargetMode -ne 'External'})
   if($layout.Count -ne 1){throw "Slide $SlideNumber lacks a unique layout relationship."}
   $mapPart=Get-LFPartTarget $part $layout[0].Target
   $layoutXml=Read-LFZipXml $archive $mapPart -PreserveWhitespace
   $layoutNs=[Xml.XmlNamespaceManager]::new($layoutXml.NameTable);$layoutNs.AddNamespace('p','http://schemas.openxmlformats.org/presentationml/2006/main')
   $map=$layoutXml.SelectSingleNode('/p:sldLayout/p:clrMapOvr',$layoutNs)
  }
  if($map){
   $canonicalMap=ConvertTo-LFNativeXml $map @{} $archive $mapPart
   $defaultMap='<{http://schemas.openxmlformats.org/presentationml/2006/main}clrMapOvr><{http://schemas.openxmlformats.org/drawingml/2006/main}masterClrMapping/></{http://schemas.openxmlformats.org/presentationml/2006/main}clrMapOvr>'
   if($canonicalMap -cne $defaultMap){$properties+=$canonicalMap}
  }
  [pscustomobject]@{slide=$SlideNumber;part=$part;objects=@($objects|Sort-Object id,name,kind);properties=@($properties|Sort-Object)}
 }finally{$archive.Dispose()}
}
function Compare-LFNativeSlideSnapshot($Before,$After){
 $changes=@();$beforeMap=@{};$afterMap=@{}
 foreach($o in $Before.objects){$beforeMap[$o.id+'|'+$o.name+'|'+$o.kind]=$o}
 foreach($o in $After.objects){$afterMap[$o.id+'|'+$o.name+'|'+$o.kind]=$o}
 foreach($key in @($beforeMap.Keys+$afterMap.Keys|Sort-Object -Unique)){
  if(-not $afterMap.ContainsKey($key)){$changes+=@{change='deleted';object=$key;before_sha256=$beforeMap[$key].sha256;after_sha256=$null}}
  elseif(-not $beforeMap.ContainsKey($key)){$changes+=@{change='added';object=$key;before_sha256=$null;after_sha256=$afterMap[$key].sha256}}
  elseif($beforeMap[$key].sha256 -ne $afterMap[$key].sha256){$changes+=@{change='modified';object=$key;before_sha256=$beforeMap[$key].sha256;after_sha256=$afterMap[$key].sha256;before_xml=$beforeMap[$key].canonical;after_xml=$afterMap[$key].canonical}}
 }
 if((ConvertTo-Json $Before.properties -Compress) -ne (ConvertTo-Json $After.properties -Compress)){$changes+=@{change='modified';object='slide-properties';before=$Before.properties;after=$After.properties}}
 [pscustomobject]@{unchanged=($changes.Count -eq 0);before_object_count=$Before.objects.Count;after_object_count=$After.objects.Count;changes=$changes}
}
Export-ModuleMember -Function Get-LFNativeSlideSnapshot,Compare-LFNativeSlideSnapshot
