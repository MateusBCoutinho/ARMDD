param([string]$Config=(Join-Path $PSScriptRoot '..\config\projeto.json'),[switch]$Install,[switch]$Build,[switch]$ValidateOnly)
$ErrorActionPreference='Stop'
$configPath=(Resolve-Path -LiteralPath $Config).Path
$cfg=Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$runtimeMajor=if($cfg.PSObject.Properties['SsisRuntimeVersion']){[int]$cfg.SsisRuntimeVersion}else{17}
if($runtimeMajor -notin @(16,17)){throw 'SsisRuntimeVersion deve ser 16 ou 17. Use o runtime SSIS completo de 64 bits.'}
if($cfg.SourceReadMode -ne 'SERIALIZABLE'){throw 'Esta versao suporta apenas SourceReadMode=SERIALIZABLE.'}
if([int]$cfg.BatchSize -lt 1){throw 'BatchSize deve ser positivo.'}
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
if($Install){
 Get-ChildItem -LiteralPath (Join-Path $root $cfg.SqlDirectory) -Filter '*.sql' | Where-Object Name -Match '^0[0-6]_' | Sort-Object Name | ForEach-Object {
  & sqlcmd -S $cfg.TargetServer -E -C -I -b -f 65001 -i $_.FullName -v "StageDB=$($cfg.StagingDatabase)" "MartDB=$($cfg.DataMartDatabase)" "SourceSystem=$($cfg.SourceSystemId)"
  if($LASTEXITCODE -ne 0){throw "Falhou $($_.Name)"}
 }
}
$conn=Connect-Sql $cfg.TargetServer $cfg.StagingDatabase
$src=Connect-Sql $cfg.SourceServer $cfg.SourceDatabase
$lock=Scalar $conn "DECLARE @r int; EXEC @r=sys.sp_getapplock @Resource='MoreRhythm_ETL',@LockMode='Exclusive',@LockOwner='Session',@LockTimeout=0; SELECT @r;"
if($lock -lt 0){throw 'Outra execucao esta ativa.'}
try {
 $cutoff=[DateTime](Scalar $src 'SELECT SYSDATETIME()')
 $lower=Scalar $conn 'SELECT MIN(LastSuccessTS) FROM etl.Watermark'
 if($lower -is [DBNull] -or $null -eq $lower -or $cfg.FullScan){$lower=[datetime]'1900-01-01'}else{$lower=([datetime]$lower).AddSeconds(-[int]$cfg.OverlapSeconds)}
 $configJson=$cfg | ConvertTo-Json -Depth 10 -Compress
 $sha=[Security.Cryptography.SHA256]::Create();$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($configJson)))).Replace('-','');$sha.Dispose()
 $cfg | Add-Member RuntimeCutoff $cutoff.ToString('yyyy-MM-ddTHH:mm:ss.fffffff') -Force
 $cfg | Add-Member RuntimeConfigHash $hash -Force
 $cmd=$conn.CreateCommand();$cmd.CommandText='UPDATE etl.Settings SET Config=@j WHERE Id=1; IF @@ROWCOUNT=0 INSERT etl.Settings VALUES(1,@j);';[void]$cmd.Parameters.Add('@j',[Data.SqlDbType]::NVarChar,-1);$cmd.Parameters['@j'].Value=($cfg|ConvertTo-Json -Depth 10 -Compress);[void]$cmd.ExecuteNonQuery()
 $rates=Project-Path $cfg.RatesFile
 foreach($r in @(Import-Csv -LiteralPath $rates)) {
  if([decimal]$r.EURPerUnit -le 0){throw 'Taxa de cambio nao positiva.'}
  $cmd=$conn.CreateCommand();$cmd.CommandText="IF NOT EXISTS(SELECT 1 FROM ref.ExchangeRate WHERE RateDate=@d AND CurrencyCode=@c AND RateVersion=@v) INSERT ref.ExchangeRate VALUES(@d,@c,'EUR',@r,@p,@v,SYSUTCDATETIME()); ELSE IF EXISTS(SELECT 1 FROM ref.ExchangeRate WHERE RateDate=@d AND CurrencyCode=@c AND RateVersion=@v AND EURPerUnit<>@r) THROW 51040,'Taxa imutavel: usar nova RateVersion.',1;"
  [void]$cmd.Parameters.AddWithValue('@d',[datetime]$r.RateDate);[void]$cmd.Parameters.AddWithValue('@c',$r.CurrencyCode);[void]$cmd.Parameters.AddWithValue('@r',[decimal]::Parse($r.EURPerUnit,[Globalization.CultureInfo]::InvariantCulture));[void]$cmd.Parameters.AddWithValue('@p',$r.Provider);[void]$cmd.Parameters.AddWithValue('@v',$r.RateVersion);[void]$cmd.ExecuteNonQuery()
 }
 $dllRoot=Join-Path $env:windir 'Microsoft.NET\assembly'
 $refs=@('Microsoft.SqlServer.ManagedDTS','Microsoft.SqlServer.DTSPipelineWrap','Microsoft.SqlServer.DTSRuntimeWrap','Microsoft.SqlServer.SQLTask') | ForEach-Object {
  $name=$_
  $paths=@('GAC_MSIL','GAC_64') | ForEach-Object {Join-Path $dllRoot "$_\$name"} | Where-Object {Test-Path -LiteralPath $_}
  $file=if($paths){Get-ChildItem -LiteralPath $paths -Filter "$name.dll" -File -Recurse | Where-Object {$_.Directory.Name -like "v4.0_${runtimeMajor}.0.0.0__*"} | Select-Object -First 1}
  if(!$file){throw "Instalar o runtime completo SSIS $runtimeMajor de 64 bits: falta $name."}
  $file.FullName
 }
 foreach($ref in $refs){[void][Reflection.Assembly]::LoadFrom($ref)}
 if(-not ('RhythmPackageBuilder' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'BuildPackage.cs') -ReferencedAssemblies ($refs+@('System.dll','System.Core.dll'))}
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
 $packagePath=Join-Path (Project-Path $cfg.SsisDirectory) 'MoreRhythm_ETL.dtsx'
 if($Build -or !(Test-Path $packagePath)){[RhythmPackageBuilder]::Build($packagePath,$sourceConnection,$stageConnection,[string[]]$tables,[string[]]$targets,[string[]]$designQueries)}
 $app=New-Object Microsoft.SqlServer.Dts.Runtime.Application
 $events=New-Object RhythmEvents
 $package=$app.LoadPackage($packagePath,$events)
 if(-not ($package.Executables | Where-Object Name -eq '05b Validar linhas e resolver data')){
  throw 'O pacote tem uma versão anterior. Execute novamente com -Install -Build.'
 }
 $package.Variables['User::SourceConnection'].Value=$sourceConnection;$package.Variables['User::StageConnection'].Value=$stageConnection
 $beginTask=$package.Executables | Where-Object Name -eq '00 Iniciar lote' | Select-Object -First 1
 if(!$beginTask){throw 'O pacote nao contem a tarefa de inicio esperada.'}
 $beginTask.InnerObject.SqlStatementSource='EXEC etl.BeginBatch;'
 for($i=0;$i -lt $tables.Count;$i++){$package.Variables['User::Query_'+$tables[$i]].Value=$queries[$i]}
 foreach($task in $package.Executables){
  if($task -is [Microsoft.SqlServer.Dts.Runtime.TaskHost] -and ($task.Name -like '02 Extrair *' -or $task.Name -eq '05b Validar linhas e resolver data')){
   foreach($component in $task.InnerObject.ComponentMetaDataCollection){
    if($component.Name -like 'Raw Fast Load *' -or $component.Name -in @('Registar motivo da linha','Guardar data resolvida','Registar data fora do calendario')){$component.CustomPropertyCollection['FastLoadMaxInsertCommitSize'].Value=[int]$cfg.BatchSize}
   }
  }
 }
 if($ValidateOnly){$result=$package.Validate($package.Connections,$package.Variables,$events,$null)}else{$result=$package.Execute($package.Connections,$package.Variables,$events,$null,$null)}
 $logs=Project-Path $cfg.LogDirectory;New-Item -ItemType Directory -Force -Path $logs | Out-Null
 $events.Messages | Set-Content -LiteralPath (Join-Path $logs ('ssis-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.log')) -Encoding UTF8
 if($result.ToString() -ne 'Success'){$events.Messages | Where-Object {$_ -like 'ERROR*'} | Write-Output;throw "SSIS: $result"}
 Write-Output "SSIS $result; Source=$($cfg.SourceDatabase); Staging=$($cfg.StagingDatabase); Mart=$($cfg.DataMartDatabase)"
} catch {
 $message=$_.Exception.Message
 $cmd=$conn.CreateCommand();$cmd.CommandText="UPDATE etl.Batch SET Status='FAILED',FinishedAt=SYSUTCDATETIME(),ErrorMessage=@m WHERE Status='RUNNING';";[void]$cmd.Parameters.AddWithValue('@m',$message);[void]$cmd.ExecuteNonQuery()
 throw
} finally {$conn.Dispose();$src.Dispose()}
