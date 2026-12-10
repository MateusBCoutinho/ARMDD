using System;
using System.IO;
using System.Collections.Generic;
using Microsoft.SqlServer.Dts.Runtime;
using Microsoft.SqlServer.Dts.Pipeline.Wrapper;
using Microsoft.SqlServer.Dts.Tasks.ExecuteSQLTask;
using PipelineType = Microsoft.SqlServer.Dts.Runtime.Wrapper.DataType;

public class RhythmPackageBuilder {
 public static void Build(string destination,string sourceConnection,string stageConnection,string[] tables,string[] targets,string[] queries) {
  var p=new Package();p.Name="MoreRhythm_ETL";p.Description="Carga incremental More Rhythm: extracao consistente, qualidade, SCD, reconciliacao e publicacao.";
  p.ProtectionLevel=DTSProtectionLevel.DontSaveSensitive;p.MaxConcurrentExecutables=1;p.DelayValidation=true;
  p.Variables.Add("SourceConnection",false,"User",sourceConnection);
  p.Variables.Add("StageConnection",false,"User",stageConnection);
  var src=p.Connections.Add("OLEDB");src.Name="Source";src.ConnectionString=sourceConnection;src.SetExpression("ConnectionString","@[User::SourceConnection]");src.Properties["RetainSameConnection"].SetValue(src,true);
  var dst=p.Connections.Add("OLEDB");dst.Name="Staging";dst.ConnectionString=stageConnection;dst.SetExpression("ConnectionString","@[User::StageConnection]");
  Executable previous=null;
  previous=Sql(p,previous,dst,"00 Iniciar lote","THROW 51080, 'Execute o pacote com tools/Run.ps1 para configurar a janela incremental.', 1;");
  previous=Sql(p,previous,src,"01 Abrir leitura consistente","SET TRANSACTION ISOLATION LEVEL SERIALIZABLE; BEGIN TRAN;");
  for(int i=0;i<tables.Length;i++) { Console.WriteLine("Build flow: "+tables[i]);
   p.Variables.Add("Query_"+tables[i],false,"User",queries[i]);
   var task=(TaskHost)p.Executables.Add("STOCK:PipelineTask");task.Name="02 Extrair "+tables[i];task.DelayValidation=true;task.FailPackageOnFailure=true;
   var pipe=(MainPipe)task.InnerObject;
   var s=pipe.ComponentMetaDataCollection.New();s.Name="Origem delta "+tables[i];s.ComponentClassID="Microsoft.OLEDBSource";
   var sw=s.Instantiate();sw.ProvideComponentProperties();
   s.RuntimeConnectionCollection[0].ConnectionManager=DtsConvert.GetExtendedInterface(src);s.RuntimeConnectionCollection[0].ConnectionManagerID=src.ID;
   sw.SetComponentProperty("AccessMode",2);sw.SetComponentProperty("SqlCommand",queries[i]);
   sw.AcquireConnections(null);sw.ReinitializeMetaData();sw.ReleaseConnections();
   sw.SetComponentProperty("AccessMode",3);sw.SetComponentProperty("SqlCommandVariable","User::Query_"+tables[i]);
   var d=pipe.ComponentMetaDataCollection.New();d.Name="Raw Fast Load "+targets[i];d.ComponentClassID="Microsoft.OLEDBDestination";
   var dw=d.Instantiate();dw.ProvideComponentProperties();
   d.RuntimeConnectionCollection[0].ConnectionManager=DtsConvert.GetExtendedInterface(dst);d.RuntimeConnectionCollection[0].ConnectionManagerID=dst.ID;
   dw.SetComponentProperty("AccessMode",3);dw.SetComponentProperty("OpenRowset","[raw].["+targets[i]+"]");
   dw.SetComponentProperty("FastLoadOptions","TABLOCK,CHECK_CONSTRAINTS");dw.SetComponentProperty("FastLoadMaxInsertCommitSize",10000);dw.SetComponentProperty("FastLoadKeepNulls",false);
   dw.AcquireConnections(null);dw.ReinitializeMetaData();dw.ReleaseConnections();
   pipe.PathCollection.New().AttachPathAndPropagateNotifications(s.OutputCollection[0],d.InputCollection[0]);
   var input=d.InputCollection[0];var vi=input.GetVirtualInput();
   foreach(IDTSVirtualInputColumn100 vc in vi.VirtualInputColumnCollection) {
    var ic=dw.SetUsageType(input.ID,vi,vc.LineageID,DTSUsageType.UT_READONLY);
    foreach(IDTSExternalMetadataColumn100 ec in input.ExternalMetadataColumnCollection) if(ec.Name==ic.Name) {dw.MapInputColumn(input.ID,ic.ID,ec.ID);break;}
   }
   p.PrecedenceConstraints.Add(previous,task);previous=task;
  }
  previous=Sql(p,previous,src,"03 Fechar leitura consistente","COMMIT;");
  previous=Sql(p,previous,dst,"04 Normalizar validar consolidar","EXEC etl.Prepare;");
  previous=Sql(p,previous,dst,"05 Carregar dimensoes SCD","EXEC etl.LoadDimensions;");
  try { previous=AddSalesValidation(p,previous,dst); } catch(Exception error) { throw new InvalidOperationException(error.ToString(),error); }
  previous=Sql(p,previous,dst,"06 Preparar factos e frete","EXEC etl.LoadSales;");
  previous=Sql(p,previous,dst,"07 Publicar e confirmar watermark","EXEC etl.Publish;");
  // Keep the configured design-time connections. The launcher supplies the
  // destination and the extraction window again for each execution.
  new Application().SaveToXml(destination,p,null);
 }

 // Components are native SSIS transformations. The generator preserves them
 // when -Build recreates the package using another environment's connections.
 static Executable AddSalesValidation(Package package, Executable previous, ConnectionManager staging) {
  var task=(TaskHost)package.Executables.Add("STOCK:PipelineTask");
  task.Name="05b Validar linhas e resolver data";
  task.DelayValidation=true;
  task.FailPackageOnFailure=true;
  package.PrecedenceConstraints.Add(previous,task);
  var pipeline=(MainPipe)task.InnerObject;

  CManagedComponentWrapper sourceEditor;
  var source=AddComponent(pipeline,"Microsoft.OLEDBSource","Linhas das faturas afetadas",out sourceEditor);
  AttachConnection(source,staging,0);
  sourceEditor.SetComponentProperty("AccessMode",2);
  sourceEditor.SetComponentProperty("SqlCommand","SELECT BatchId,RawRowId,InvoiceDate,Quantity,UnitPrice,LineNet,LineVat,ExpectedNet,AmountTolerance FROM work.SalesValidationInput;");
  ReadMetadata(sourceEditor);

  CManagedComponentWrapper checkEditor;
  var check=AddComponent(pipeline,"Microsoft.DerivedColumn","Identificar problema da linha",out checkEditor);
  Link(pipeline,source.OutputCollection[0],check);
  var checkInput=check.InputCollection[0];
  var used=new Dictionary<string,string>();
  foreach(var name in new[]{"Quantity","UnitPrice","LineNet","LineVat","ExpectedNet","AmountTolerance"}){
   var column=UseColumn(checkEditor,checkInput,name);
   used.Add(name,"#"+column.LineageID);
  }
  // SQL's nullable comparisons are false for classification unless a rule
  // explicitly marks NULL as an error. The source supplies SQL's rounded net.
  var domain="((ISNULL(Quantity) ? FALSE : Quantity <= 0) || "+
             "(ISNULL(UnitPrice) ? FALSE : UnitPrice < 0) || "+
             "(ISNULL(LineNet) ? FALSE : LineNet < 0) || "+
             "(ISNULL(LineVat) ? TRUE : LineVat < 0))";
  var arithmetic="((ISNULL(ExpectedNet) || ISNULL(LineNet) || ISNULL(AmountTolerance)) ? FALSE : "+
                 "ABS(ExpectedNet - LineNet) > AmountTolerance)";
  var expression="(DT_WSTR,30)("+domain+" ? \"LINE_DOMAIN\" : ("+arithmetic+" ? \"LINE_ARITHMETIC\" : \"OK\"))";
  var internalExpression=expression;
  foreach(var item in used)
   internalExpression=System.Text.RegularExpressions.Regex.Replace(internalExpression,@"\b"+item.Key+@"\b",item.Value);
  var checkOutput=check.OutputCollection[0];
  var issue=checkEditor.InsertOutputColumnAt(checkOutput.ID,0,"LineIssue","Motivo obtido pelas regras da linha");
  issue.SetDataTypeProperties(PipelineType.DT_WSTR,30,0,0,0);
  issue.CustomPropertyCollection["Expression"].Value=internalExpression;
  issue.CustomPropertyCollection["FriendlyExpression"].Value=expression;
  issue.ErrorRowDisposition=DTSRowDisposition.RD_FailComponent;
  issue.TruncationRowDisposition=DTSRowDisposition.RD_FailComponent;

  CManagedComponentWrapper splitEditor;
  var split=AddComponent(pipeline,"Microsoft.ConditionalSplit","Separar linhas com problemas",out splitEditor);
  Link(pipeline,checkOutput,split);
  var splitInput=split.InputCollection[0];
  var issueInput=UseColumn(splitEditor,splitInput,"LineIssue");
  var accepted=split.OutputCollection[0];
  accepted.Name="Validas no dominio e aritmetica";
  var rejected=splitEditor.InsertOutput(DTSInsertPlacement.IP_BEFORE,accepted.ID);
  rejected.Name="Problemas da linha";
  rejected.SynchronousInputID=splitInput.ID;
  rejected.ExclusionGroup=1;
  rejected.ErrorRowDisposition=DTSRowDisposition.RD_FailComponent;
  rejected.TruncationRowDisposition=DTSRowDisposition.RD_FailComponent;
  rejected.CustomPropertyCollection["Expression"].Value="#"+issueInput.LineageID+" != \"OK\"";
  rejected.CustomPropertyCollection["FriendlyExpression"].Value="LineIssue != \"OK\"";
  rejected.CustomPropertyCollection["EvaluationOrder"].Value=0;
  AddValidationDestination(pipeline,staging,rejected,"Registar motivo da linha","SalesLineIssue");

  CManagedComponentWrapper lookupEditor;
  var lookup=AddComponent(pipeline,"Microsoft.Lookup","Resolver chave DimDate",out lookupEditor);
  Link(pipeline,accepted,lookup);
  var lookupConnection=lookup.RuntimeConnectionCollection["OleDbConnection"];
  lookupConnection.ConnectionManager=DtsConvert.GetExtendedInterface(staging);
  lookupConnection.ConnectionManagerID=staging.ID;
  lookupEditor.SetComponentProperty("SqlCommand","SELECT FullDate, DateKey FROM work.SalesValidationCalendar;");
  lookupEditor.SetComponentProperty("CacheType",0);
  lookupEditor.SetComponentProperty("NoMatchBehavior",1);
  ReadMetadata(lookupEditor);
  var lookupInput=lookup.InputCollection[0];
  var dateInput=UseColumn(lookupEditor,lookupInput,"InvoiceDate");
  lookupEditor.SetInputColumnProperty(lookupInput.ID,dateInput.ID,"JoinToReferenceColumn","FullDate");
  var match=lookup.OutputCollection["Lookup Match Output"];
  var dateKey=lookupEditor.InsertOutputColumnAt(match.ID,0,"InvoiceDateKey","Chave da data da fatura");
  dateKey.SetDataTypeProperties(PipelineType.DT_I4,0,0,0,0);
  dateKey.CustomPropertyCollection["CopyFromReferenceColumn"].Value="DateKey";
  AddValidationDestination(pipeline,staging,match,"Guardar data resolvida","SalesLineDate");
  AddValidationDestination(pipeline,staging,lookup.OutputCollection["Lookup No Match Output"],
                           "Registar data fora do calendario","SalesLineMissingDate");
  return task;
 }

 static IDTSComponentMetaData100 AddComponent(MainPipe pipe,string componentClass,string name,
                                              out CManagedComponentWrapper editor) {
  var component=pipe.ComponentMetaDataCollection.New();
  component.ComponentClassID=componentClass;
  editor=component.Instantiate();
  editor.ProvideComponentProperties();
  component.Name=name;
  return component;
 }

 static void AttachConnection(IDTSComponentMetaData100 component,ConnectionManager manager,int index) {
  var connection=component.RuntimeConnectionCollection[index];
  connection.ConnectionManager=DtsConvert.GetExtendedInterface(manager);
  connection.ConnectionManagerID=manager.ID;
 }

 static void ReadMetadata(CManagedComponentWrapper editor) {
  editor.AcquireConnections(null);
  try { editor.ReinitializeMetaData(); }
  finally { editor.ReleaseConnections(); }
 }

 static void Link(MainPipe pipe,IDTSOutput100 output,IDTSComponentMetaData100 destination) {
  pipe.PathCollection.New().AttachPathAndPropagateNotifications(output,destination.InputCollection[0]);
 }

 static IDTSInputColumn100 UseColumn(CManagedComponentWrapper editor,IDTSInput100 input,string name) {
  var virtualInput=input.GetVirtualInput();
  foreach(IDTSVirtualInputColumn100 column in virtualInput.VirtualInputColumnCollection)
   if(column.Name==name)return editor.SetUsageType(input.ID,virtualInput,column.LineageID,DTSUsageType.UT_READONLY);
  throw new InvalidOperationException("Coluna ausente no fluxo visual: "+name);
 }

 static void AddValidationDestination(MainPipe pipe,ConnectionManager staging,IDTSOutput100 output,
                                      string name,string table) {
  CManagedComponentWrapper editor;
  var destination=AddComponent(pipe,"Microsoft.OLEDBDestination",name,out editor);
  AttachConnection(destination,staging,0);
  editor.SetComponentProperty("AccessMode",3);
  editor.SetComponentProperty("OpenRowset","[work].["+table+"]");
  editor.SetComponentProperty("FastLoadOptions","TABLOCK,CHECK_CONSTRAINTS");
  editor.SetComponentProperty("FastLoadMaxInsertCommitSize",10000);
  ReadMetadata(editor);
  Link(pipe,output,destination);
  var input=destination.InputCollection[0];
  foreach(IDTSExternalMetadataColumn100 target in input.ExternalMetadataColumnCollection) {
   var column=UseColumn(editor,input,target.Name);
   editor.MapInputColumn(input.ID,column.ID,target.ID);
  }
 }

 static TaskHost Sql(Package p,Executable previous,ConnectionManager cm,string name,string statement) {
  var t=(TaskHost)p.Executables.Add("STOCK:SQLTask");t.Name=name;t.DelayValidation=true;t.FailPackageOnFailure=true;
  var s=(ExecuteSQLTask)t.InnerObject;s.Connection=cm.ID;s.SqlStatementSource=statement;s.BypassPrepare=true;s.TimeOut=0;
  if(previous!=null)p.PrecedenceConstraints.Add(previous,t);return t;
 }
}
public class RhythmEvents:DefaultEvents {
 public List<string> Messages=new List<string>();
 public override bool OnError(DtsObject source,int code,string sub,string desc,string help,int context,string id) {Messages.Add("ERROR "+sub+": "+desc);return false;}
 public override void OnWarning(DtsObject source,int code,string sub,string desc,string help,int context,string id) {Messages.Add("WARNING "+sub+": "+desc);}
 public override void OnInformation(DtsObject source,int code,string sub,string desc,string help,int context,string id,ref bool again) {Messages.Add(sub+": "+desc);}
}
