param([string]$Config=(Join-Path $PSScriptRoot '..\config\projeto.json'),[switch]$Install,[switch]$ValidateOnly,[switch]$PrepareOnly,[guid]$RunId)
$ErrorActionPreference='Stop'
$configPath=(Resolve-Path -LiteralPath $Config).Path
$cfg=Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$runtimeMajor=if($cfg.PSObject.Properties['SsisRuntimeVersion']){[int]$cfg.SsisRuntimeVersion}else{17}
if($runtimeMajor -notin @(16,17)){throw 'SsisRuntimeVersion deve ser 16 ou 17. Use o runtime SSIS completo de 64 bits.'}
if($cfg.SourceReadMode -ne 'SERIALIZABLE'){throw 'Esta versao suporta apenas SourceReadMode=SERIALIZABLE.'}
if([string]$cfg.BatchSize -notmatch '^[1-9][0-9]{0,9}$' -or [long]$cfg.BatchSize -gt 2147483647){throw 'BatchSize deve ser positivo.'}
$root=if([IO.Path]::IsPathRooted($cfg.ProjectRoot)){[IO.Path]::GetFullPath($cfg.ProjectRoot)}else{[IO.Path]::GetFullPath((Join-Path (Split-Path $configPath) $cfg.ProjectRoot))}
function Project-Path([string]$path){if([IO.Path]::IsPathRooted($path)){return $path};return (Join-Path $root $path)}
foreach($name in @('SourceDatabase','StagingDatabase','DataMartDatabase')) {if($cfg.$name -notmatch '^[A-Za-z][A-Za-z0-9_]{0,100}$'){throw "Nome invalido: $name"}}
if($cfg.SourceDatabase -eq $cfg.StagingDatabase -or $cfg.SourceDatabase -eq $cfg.DataMartDatabase -or $cfg.StagingDatabase -eq $cfg.DataMartDatabase){throw 'As bases de origem, staging e mart devem ser distintas.'}
function Connect-Sql([string]$server,[string]$database) {
 $builder=New-Object System.Data.SqlClient.SqlConnectionStringBuilder
 $builder['Data Source']=$server;$builder['Initial Catalog']=$database;$builder['Integrated Security']=$true;$builder['TrustServerCertificate']=$true
 $c=New-Object System.Data.SqlClient.SqlConnection($builder.ConnectionString);$c.Open();return $c
}
function Scalar($conn,[string]$sql) {$cmd=$conn.CreateCommand();$cmd.CommandTimeout=0;$cmd.CommandText=$sql;return $cmd.ExecuteScalar()}
if($cfg.SourceSystemId -notmatch '^[1-9][0-9]{0,4}$' -or [int]$cfg.SourceSystemId -gt 32767){throw 'SourceSystemId invalido.'}
if($PrepareOnly -and (!$RunId -or $RunId -eq [guid]::Empty)){throw 'Identificador de execucao em falta.'}
function Sync-PowerBI {
  # Change only the two Power Query text parameters, preserving the snapshot and UseSql.
  $modelFile=Join-Path $root 'powerbi/MoreRhythm.SemanticModel/model.bim'
  if(Test-Path -LiteralPath $modelFile){
   $original=[IO.File]::ReadAllText($modelFile)
   $modelText=$original
   $parameters=@{ServerName=$cfg.TargetServer;DatabaseName=$cfg.DataMartDatabase}
   foreach($paramName in $parameters.Keys){
    $re=[regex]('("name"\s*:\s*"'+$paramName+'"\s*,\s*"kind"\s*:\s*"m"\s*,\s*"expression"\s*:\s*)("(?:[^"\\]|\\.)*")')
    if($re.Matches($modelText).Count -ne 1){throw "Parametro Power BI nao encontrado: $paramName"}
    $expr='"'+$parameters[$paramName].Replace('"','""')+'" meta [IsParameterQuery=true, Type="Text", IsParameterQueryRequired=true]'
    $encoded=ConvertTo-Json -InputObject $expr -Compress
    $modelText=$re.Replace($modelText,{param($m) $m.Groups[1].Value+$encoded})
   }
   if($modelText -cne $original){[IO.File]::WriteAllText($modelFile,$modelText,(New-Object Text.UTF8Encoding($false)))}
  }
}
# The first F5 also provisions new or empty targets. Repeated loads skip all DDL.
function Initialize-Targets {
 $stage=$cfg.StagingDatabase
 $mart=$cfg.DataMartDatabase
 $admin=Connect-Sql $cfg.TargetServer 'master'
 try {
  $locked=Scalar $admin "DECLARE @r int; EXEC @r=sys.sp_getapplock @Resource='MoreRhythm_setup_$stage',@LockMode='Exclusive',@LockOwner='Session',@LockTimeout=15000; SELECT @r;"
  if($locked -lt 0){throw 'Outra instalacao esta ativa.'}
  $occupied=@()
  foreach($db in @($stage,$mart)){
   if((Scalar $admin "SELECT COUNT(*) FROM sys.databases WHERE name=N'$db'") -gt 0){
    if((Scalar $admin "SELECT COUNT(*) FROM [$db].sys.objects WHERE is_ms_shipped=0 AND type IN ('U','V','P')") -gt 0){$occupied+=$db}
   }
  }
  if($occupied.Count -gt 0 -and !$Install){
   if($occupied.Count -ne 2){throw 'Escolher dois destinos novos ou o par de bases ja instalado.'}
   $ok=Scalar $admin "SELECT CASE WHEN OBJECT_ID(N'[$stage].etl.Settings','U') IS NOT NULL AND OBJECT_ID(N'[$mart].dbo.FactSales','U') IS NOT NULL AND EXISTS (SELECT 1 FROM [$stage].sys.sql_expression_dependencies WHERE referencing_id=OBJECT_ID(N'[$stage].etl.Publish') AND referenced_database_name=N'$mart' AND referenced_entity_name='FactSales') THEN 1 ELSE 0 END"
   if($ok -ne 1){throw 'Os destinos nao correspondem ao mesmo projeto. Escolher duas bases novas.'}
   return
  }
  $scripts=@(Get-ChildItem -LiteralPath (Project-Path $cfg.SqlDirectory) -Filter '*.sql' | Where-Object Name -Match '^0[0-6]_' | Sort-Object {if($_.Name -like '06*'){'02z'}else{$_.Name}})
  if($scripts.Count -ne 7){throw 'Faltam scripts SQL da instalacao.'}
  foreach($script in $scripts){
   $admin.ChangeDatabase('master')
   $text=[IO.File]::ReadAllText($script.FullName).Replace('$(StageDB)',$stage).Replace('$(MartDB)',$mart).Replace('$(SourceSystem)',[string]$cfg.SourceSystemId)
   foreach($batch in [regex]::Split($text,'(?im)^[ \t]*GO[ \t]*\r?$')){
    if(!$batch.Trim()){continue}
    $sqlCmd=$admin.CreateCommand()
    try{$sqlCmd.CommandTimeout=120;$sqlCmd.CommandText=$batch;[void]$sqlCmd.ExecuteNonQuery()}
    catch{throw ($script.Name+' - '+$_.Exception.Message)}
    finally{$sqlCmd.Dispose()}
   }
  }
 }finally{$admin.Dispose()}
}
if($PrepareOnly -or $Install){
 $check=Connect-Sql $cfg.SourceServer $cfg.SourceDatabase
 try{
  $tablesRequired=Get-Content -LiteralPath (Join-Path $root 'config/source_tables.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach($tableName in $tablesRequired.tables.PSObject.Properties.Name){
   if($tableName -notmatch '^[a-zA-Z0-9_]+$' -or (Scalar $check "SELECT COUNT(*) FROM sys.tables WHERE schema_id=SCHEMA_ID('dbo') AND name=N'$tableName'") -ne 1){throw "Tabela em falta na origem: $tableName"}
  }
 }finally{$check.Dispose()}
 if(!(Test-Path -LiteralPath (Project-Path $cfg.RatesFile) -PathType Leaf)){throw 'Ficheiro de taxas nao encontrado.'}
 Initialize-Targets
 if($PrepareOnly){Sync-PowerBI}
}

$conn=Connect-Sql $cfg.TargetServer $cfg.StagingDatabase
$src=Connect-Sql $cfg.SourceServer $cfg.SourceDatabase
$lock=Scalar $conn "DECLARE @r int; EXEC @r=sys.sp_getapplock @Resource='MoreRhythm_ETL',@LockMode='Exclusive',@LockOwner='Session',@LockTimeout=0; SELECT @r;"
if($lock -lt 0){throw 'Outra execucao esta ativa.'}
try {
 if((Scalar $conn "SELECT COUNT(*) FROM etl.Batch WHERE Status='RUNNING'") -gt 0){throw 'Outra carga esta em curso. Verifique etl.Batch.'}
 $lastBatch=Scalar $conn 'SELECT ISNULL(MAX(BatchId),0) FROM etl.Batch'
 $cutoff=[DateTime](Scalar $src 'SELECT SYSDATETIME()')
 $lower=Scalar $conn 'SELECT MIN(LastSuccessTS) FROM etl.Watermark'
 if($lower -is [DBNull] -or $null -eq $lower -or $cfg.FullScan){$lower=[datetime]'1900-01-01'}else{$lower=([datetime]$lower).AddSeconds(-[int]$cfg.OverlapSeconds)}
 $rates=[IO.Path]::GetFullPath((Project-Path $cfg.RatesFile))
 $csvHash=[Security.Cryptography.SHA256]::Create()
 try {$cfg | Add-Member RatesSHA256 ([BitConverter]::ToString($csvHash.ComputeHash([IO.File]::ReadAllBytes($rates)))) -Force} finally {$csvHash.Dispose()}
 $configJson=$cfg | ConvertTo-Json -Depth 10 -Compress
 $sha=[Security.Cryptography.SHA256]::Create();$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($configJson)))).Replace('-','');$sha.Dispose()
 $cfg | Add-Member RuntimeCutoff $cutoff.ToString('yyyy-MM-ddTHH:mm:ss.fffffff') -Force
 $cfg | Add-Member RuntimeConfigHash $hash -Force
 if((Get-Content -LiteralPath $rates -TotalCount 1) -cne "RateDate,CurrencyCode,EURPerUnit,Provider,RateVersion"){throw 'Cabecalho de taxas invalido.'}
 $sourceConnection="Provider=MSOLEDBSQL;Data Source=$($cfg.SourceServer);Initial Catalog=$($cfg.SourceDatabase);Integrated Security=SSPI;Trust Server Certificate=True;"
 $stageConnection="Provider=MSOLEDBSQL;Data Source=$($cfg.TargetServer);Initial Catalog=$($cfg.StagingDatabase);Integrated Security=SSPI;Trust Server Certificate=True;"
 $manifest=Get-Content (Join-Path $root 'config\source_tables.json') -Raw | ConvertFrom-Json
 $tables=@($manifest.tables.PSObject.Properties.Name);$targets=@();$queries=@();$designQueries=@()
 $lo=([datetime]$lower).ToString('yyyy-MM-ddTHH:mm:ss.fffffff');$hi=$cutoff.ToString('yyyy-MM-ddTHH:mm:ss.fffffff')
 function AuditExpr([string]$a) {return "TRY_CONVERT(datetime2(7),CONCAT(CONVERT(char(10),$a.last_update_date,126),'T',CONVERT(varchar(30),$a.last_update_time)))"}
 foreach($t in $tables){
  $targets+=$manifest.raw.$t;$columns=($manifest.tables.$t | ForEach-Object {"s.[$_]"}) -join ','
  $where='1=1'
  # Products and suppliers can have unreliable audit dates. Compare full snapshots.
  if($t -notin @('categories','zones','products','suplliers') -and $lo -notlike '1900*'){
   $audit=AuditExpr 's';$where="($audit >= '$lo' AND $audit <= '$hi')"
   if($t -eq 'invoices_lines'){
    $ha=AuditExpr 'h';$la=AuditExpr 'l';$where="EXISTS(SELECT 1 FROM dbo.invoices h WHERE h.invoice_stamp_id=s.invoice_stamp_id AND (($ha >= '$lo' AND $ha <= '$hi') OR EXISTS(SELECT 1 FROM dbo.invoices_lines l WHERE l.invoice_stamp_id=h.invoice_stamp_id AND $la >= '$lo' AND $la <= '$hi')))"
   }
  }
  $designQueries+="SELECT $columns FROM dbo.[$t] s WHERE 1=0"
  $queries+="SELECT $columns FROM dbo.[$t] s WHERE $where"
 }
 $values=@{SourceConnection=$sourceConnection;RatesFile=$rates}
 for($i=0;$i -lt $tables.Count;$i++){$values['Query_'+$tables[$i]]=$queries[$i]}
 $cfg | Add-Member Runtime $values -Force
 if($PrepareOnly){$cfg | Add-Member VisualRunId ($RunId.ToString('B').ToUpperInvariant()) -Force}
 if(!$ValidateOnly){
 $cmd=$conn.CreateCommand();$cmd.CommandText='UPDATE etl.Settings SET Config=@j WHERE Id=1; IF @@ROWCOUNT=0 INSERT etl.Settings VALUES(1,@j);';[void]$cmd.Parameters.Add('@j',[Data.SqlDbType]::NVarChar,-1);$cmd.Parameters['@j'].Value=($cfg|ConvertTo-Json -Depth 10 -Compress);[void]$cmd.ExecuteNonQuery()
 }
 if($PrepareOnly){
  [void](Scalar $conn 'EXEC etl.BeginBatch;')
  [Console]::Out.Write($stageConnection)
  return
 }
 # Optional console adapter used by the integration tests in the full workspace.
 $adapter=Join-Path $PSScriptRoot 'TestRuntime.ps1'
 if(!(Test-Path -LiteralPath $adapter)){throw 'Abrir Main.dtsx no Visual Studio e premir F5.'}
 . $adapter
} catch {
 $message=$_.Exception.Message
 if($events){$first=$events.Messages | Where-Object {$_ -like 'ERROR*'} | Select-Object -First 1
  if($first){$message=$first.Substring(0,[Math]::Min(1900,$first.Length))}}
 if($null -ne $lastBatch -and !$ValidateOnly){
 $cmd=$conn.CreateCommand();$cmd.CommandText="UPDATE etl.Batch SET Status='FAILED',FinishedAt=SYSUTCDATETIME(),ErrorMessage=@m WHERE Status='RUNNING' AND BatchId>@last;";[void]$cmd.Parameters.AddWithValue('@last',[long]$lastBatch);[void]$cmd.Parameters.AddWithValue('@m',$message);[void]$cmd.ExecuteNonQuery()
 }
 throw
} finally {if($project){$project.Dispose()};$conn.Dispose();$src.Dispose()}



