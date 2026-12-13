$ErrorActionPreference='Stop';
$me=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID);
$debug=Get-CimInstance Win32_Process -Filter ('ProcessId='+$me.ParentProcessId);
if($debug.Name -ne 'DtsDebugHost.exe'){throw 'Iniciar Main.dtsx no Visual Studio.'};
$ide=Get-CimInstance Win32_Process -Filter ('ProcessId='+$debug.ParentProcessId);
if($ide.Name -ne 'devenv.exe'){throw 'Abrir MoreRhythm.sln no Visual Studio.'};
$path=$null;
foreach($arg in ($ide.CommandLine -split [char]34)){
$arg=$arg.Trim();
if($arg -match '^[A-Za-z]:[\\/].*[\\/]MoreRhythm[.]sln$' -and (Test-Path -LiteralPath $arg -PathType Leaf)){$path=$arg;break};
if($arg -match '(?:^|\s)([A-Za-z]:[\\/]\S*[\\/]MoreRhythm[.]sln)(?:\s|$)' -and (Test-Path -LiteralPath $Matches[1] -PathType Leaf)){$path=$Matches[1];break};
};
if(!$path){Add-Type -AssemblyName System.Windows.Forms;$dialog=New-Object Windows.Forms.OpenFileDialog;$dialog.Filter='MoreRhythm|MoreRhythm.sln';$dialog.Title='Selecionar a solucao MoreRhythm.sln aberta no Visual Studio';if($dialog.ShowDialog() -ne 'OK'){throw 'Selecionar MoreRhythm.sln'};$path=$dialog.FileName};
$root=Split-Path (Split-Path $path);
$run=Join-Path $root 'tools/Run.ps1';
try{& $run -Config (Join-Path $root 'config/projeto.json') -PrepareOnly -RunId $runId}catch{[IO.File]::WriteAllText((Join-Path $root 'erro-arranque.txt'),$_.Exception.Message);throw};
