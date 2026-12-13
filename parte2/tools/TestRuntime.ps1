 $dllRoot=Join-Path $env:windir 'Microsoft.NET\assembly'
 $refs=@('Microsoft.SqlServer.ManagedDTS','Microsoft.SqlServer.DTSPipelineWrap','Microsoft.SqlServer.DTSRuntimeWrap','Microsoft.SqlServer.SQLTask','Microsoft.SqlServer.ExecPackageTaskWrap') | ForEach-Object {
  $name=$_
  $paths=@('GAC_MSIL','GAC_64') | ForEach-Object {Join-Path $dllRoot "$_\$name"} | Where-Object {Test-Path -LiteralPath $_}
  $file=if($paths){Get-ChildItem -LiteralPath $paths -Filter "$name.dll" -File -Recurse | Where-Object {$_.Directory.Name -like "v4.0_${runtimeMajor}.0.0.0__*"} | Select-Object -First 1}
  if(!$file){throw "Instalar o runtime completo SSIS $runtimeMajor de 64 bits: falta $name."}
  $file.FullName
 }
 foreach($ref in $refs){[void][Reflection.Assembly]::LoadFrom($ref)}
 $packagePath=Join-Path (Project-Path $cfg.SsisDirectory) 'Main.dtsx'
 $app=New-Object Microsoft.SqlServer.Dts.Runtime.Application
 $events=New-Object Microsoft.SqlServer.Dts.Runtime.DefaultEvents
 $package=$app.LoadPackage($packagePath,$events)
 $package.Variables['User::StageConnection'].Value=$stageConnection
 $package.Executables['00 Preparar configuracao e janela'].Disable=$true
 $beginTask=$package.Executables['00 Confirmar lote']
 $beginTask.SetExpression('SqlStatementSource',$null)
 $beginTask.InnerObject.SqlStatementSource='EXEC etl.BeginBatch;'
 if($ValidateOnly){$result=$package.Validate($package.Connections,$package.Variables,$events,$null)}else{$result=$package.Execute($package.Connections,$package.Variables,$events,$null,$null)}
 if($result.ToString() -ne 'Success'){throw "SSIS: $result"}
 Write-Output "SSIS $result"
