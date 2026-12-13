param([Parameter(Mandatory=$true)][int]$Port,[string]$OutputPath)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
if(!$OutputPath){$OutputPath=Join-Path $root 'evidence/powerbi_dax_results.json'}
[void][Reflection.Assembly]::LoadFrom('C:/Program Files/Microsoft Power BI Desktop/bin/Microsoft.PowerBI.AdomdClient.dll')
$conn=New-Object Microsoft.AnalysisServices.AdomdClient.AdomdConnection("Data Source=localhost:$Port")
$conn.Open()
$catalog=Get-Content (Join-Path $root 'docs/analyses_catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$scriptText=Get-Content (Join-Path $root 'powerbi/Consultas.dax') -Raw -Encoding UTF8
$queries=@([regex]::Split($scriptText.Trim(), '(?m)(?=^-- A\d{2} )') | Where-Object {$_.Trim()})
if($queries.Count -ne $catalog.Count){throw 'O ficheiro DAX e o catálogo têm números de análises diferentes.'}
$results=@()
try {
 foreach($a in $catalog){
  $fields=@($a.rows)+@($a.cols)
  $dax=$queries[$results.Count].Trim()
  if(!$dax.StartsWith(('-- A{0:00} ' -f $a.id))){throw 'Ordem das consultas DAX diferente do catálogo.'}
  $cmd=$conn.CreateCommand();$cmd.CommandText=$dax;$reader=$cmd.ExecuteReader()
  $rows=@()
  while($reader.Read()){
   $row=[ordered]@{}
   for($i=0;$i -lt $fields.Count;$i++){$f=$fields[$i];$name=$f[0].Substring(3)+'_'+$f[1];$v=$reader.GetValue($i);$row[$name]=if($v -is [DBNull]){$null}else{$v}}
   for($i=0;$i -lt $a.measures.Count;$i++){$v=$reader.GetValue($fields.Count+$i);$row[$a.measures[$i]]=if($v -is [DBNull]){$null}else{$v}}
   $rows+=([pscustomobject]$row)
  }
  $reader.Close()
  $results+=([pscustomobject]@{id=$a.id;dax=$dax;row_count=$rows.Count;rows=$rows})
 }
 $results | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
}finally{$conn.Close()}
Write-Output '20 DAX queries executed against the actual Power BI Desktop model.'
