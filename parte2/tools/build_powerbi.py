"""Author an editable Power BI project with a star model and 20 PBIR pages."""
from pathlib import Path
import argparse,json,re,sys,uuid,zlib,base64
from analyses import *
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'parte1/tools'))
from design_v2 import MODEL, INVOICE_MODEL
from inspect_source import query
OUT=ROOT/'parte2/powerbi';CFG=json.loads((ROOT/'parte2/config/projeto.json').read_text(encoding='utf-8'))
AUTHORS=json.loads((ROOT/'parte2/config/autores.json').read_text(encoding='utf-8'))['autores']
AUTHOR_LABEL=' / '.join(f"{a['nome']} ({a['numero']})" for a in AUTHORS)
SCHEMA='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/'
def save(p,data):p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
def lit(v):return {'expr':{'Literal':{'Value':str(v).lower() if isinstance(v,bool) else str(v)+'D' if isinstance(v,(int,float)) else "'"+v.replace("'","''")+"'"}}}
def column(t,c):return {'field':{'Column':{'Expression':{'SourceRef':{'Entity':t}},'Property':c}},'queryRef':t+'.'+c,'nativeQueryRef':c}
def measure(m):return {'field':{'Measure':{'Expression':{'SourceRef':{'Entity':'FactSales'}},'Property':m}},'queryRef':'FactSales.'+m,'nativeQueryRef':m}
def visual(name,kind,x,y,w,h,state=None,title=None,objects=None):
 v={'$schema':SCHEMA+'visualContainer/2.1.0/schema.json','name':name,'position':{'x':x,'y':y,'z':0,'height':h,'width':w,'tabOrder':0},'visual':{'visualType':kind,'drillFilterOtherVisuals':True}}
 if state is not None:v['visual']['query']={'queryState':state}
 if title:v['visual']['visualContainerObjects']={'title':[{'properties':{'show':lit(True),'text':lit(title),'fontSize':lit(12)}}]}
 if objects:v['visual']['objects']=objects
 return v
def textbox(name,text,x,y,w,h,size=14,color='#263445',bold=False):
 return visual(name,'textbox',x,y,w,h,objects={'general':[{'properties':{'paragraphs':[{'textRuns':[{'value':text,'textStyle':{'fontFamily':'Segoe UI','fontSize':str(size)+'pt','color':color,'fontWeight':'bold' if bold else 'normal'}}]}]}}]})
def main(demo=False):
 def mtext(value):return '"'+value.replace('"','""')+'"'
 model={'culture':'pt-PT','defaultPowerBIDataSourceVersion':'powerBI_V3','sourceQueryCulture':'en-US','tables':[],'relationships':[],'expressions':[
  {'name':'ServerName','kind':'m','expression':mtext(CFG['TargetServer'])+' meta [IsParameterQuery=true, Type="Text", IsParameterQueryRequired=true]'},
  {'name':'DatabaseName','kind':'m','expression':mtext(CFG['DataMartDatabase'])+' meta [IsParameterQuery=true, Type="Text", IsParameterQueryRequired=true]'},
  {'name':'UseSql','kind':'m','expression':'false meta [IsParameterQuery=true, Type="Logical", IsParameterQueryRequired=true]'}]}
 hidden={'LoadBatchId','SourceUpdatedAt','ValidFrom','ValidTo','HistoryBasis','SourceSystem','FxRateId','InvoiceLineId','CanonicalCustomerNumber','CanonicalSupplierNumber','CustomerId','SupplierId'}
 for tn,cols in {**MODEL,**INVOICE_MODEL}.items():
  table={'name':tn,'columns':[],'partitions':[{'name':tn,'mode':'import','source':{'type':'m','expression':['let','    Source = Sql.Database(ServerName, DatabaseName),',f'    Data = Source{{[Schema="bi", Item="{tn}"]}}[Data]','in','    Data']}}]}
  for name,typ,nullable,scd,mapping in cols:
   if typ.startswith('binary'):continue
   dtype='dateTime' if typ.startswith(('date','datetime')) else 'boolean' if typ=='bit' else 'double' if typ.startswith(('decimal','numeric','money')) else 'int64' if typ.startswith(('int','smallint','bigint','tinyint')) else 'string'
   c={'name':name,'dataType':dtype,'sourceColumn':name,'summarizeBy':'none','isHidden':name.endswith('Key') or name in hidden,'description':mapping}
   if dtype=='double':c['formatString']='#,0.00'
   if dtype=='dateTime':c['formatString']='dd/MM/yyyy'
   if name=='MonthName':c['sortByColumn']='MonthNumber'
   if name=='DayName':c['sortByColumn']='DayOfWeekISO'
   table['columns'].append(c)
  hi={'DimProduct':{'Categoria / Produto':['CategoryName','ProductName'],'Familia / Produto':['FamilyName','ProductName']},'DimCustomer':{'Zona / Cliente':['ZoneName','CustomerName'],'Tipo / Cliente':['CustomerType','CustomerName']},'DimSupplier':{'Zona / Fornecedor':['ZoneName','SupplierName']},'DimEmployee':{'Departamento / Funcionario':['Department','EmployeeName']},'DimDate':{'Calendario':['CalendarYear','HalfYear','QuarterNumber','MonthNumber','FullDate'],'Trimestre / Mes':['YearQuarter','YearMonth'],'Semana ISO':['ISOYear','ISOWeek','FullDate']}}
  if tn in hi:table['hierarchies']=[{'name':name,'levels':[{'name':c,'ordinal':i,'column':c} for i,c in enumerate(cs)]} for name,cs in hi[tn].items()]
  if tn=='FactSales':
   def fmt(m):return '0.0%' if m in ['IVA efetivo','Peso frete','Quota categoria','Cobertura documental'] else '#,0.00' if 'EUR' in m else '#,0.####'
   table['measures']=[{'name':n,'expression':expr,'formatString':fmt(n),'displayFolder':'Indicadores'} for n,expr in BASE.items()]
   for a in ANALYSES:
    for m in a['measures']:table['measures'].append({'name':f'A{a["id"]:02d} {m}','expression':filtered_measure(a,m),'formatString':fmt(m),'displayFolder':f'Analises/A{a["id"]:02d}'})
  # A portable snapshot is exported from the actual BI views, never fabricated.
  names=[c['name'] for c in table['columns']]
  rows=query('SELECT '+','.join('['+n+']' for n in names)+' FROM bi.['+tn+'] FOR JSON PATH, INCLUDE_NULL_VALUES',CFG['TargetServer'],CFG['DataMartDatabase'])
  values=[[row.get(n) for n in names] for row in rows]
  compressor=zlib.compressobj(wbits=-15)
  raw=json.dumps(values,ensure_ascii=False,separators=(',',':')).encode('utf-8')
  packed=base64.b64encode(compressor.compress(raw)+compressor.flush()).decode()
  types={'dateTime':'type datetime','boolean':'type logical','double':'type number','int64':'Int64.Type','string':'type text'}
  typepairs='{'+','.join('{'+mtext(c['name'])+','+types[c['dataType']]+'}' for c in table['columns'])+'}'
  table['partitions'][0]['source']['expression']=['let',
   '    Snapshot = #table({'+','.join(mtext(n) for n in names)+'}, Json.Document(Binary.Decompress(Binary.FromText("'+packed+'", BinaryEncoding.Base64), Compression.Deflate))),',
   '    Typed = Table.TransformColumnTypes(Snapshot, '+typepairs+', "en-US"),',
   f'    Data = if UseSql then Sql.Database(ServerName, DatabaseName){{[Schema="bi", Item="{tn}"]}}[Data] else Typed',
   'in','    Data']
  model['tables'].append(table)
 for c,tn in {'InvoiceDateKey':'DimDate','PaymentDateKey':'DimDate','FxRateDateKey':'DimDate',**{n+'Key':'Dim'+n for n in ['Customer','Product','Supplier','Employee','Currency','Branch']}}.items():
  model['relationships'].append({'name':str(uuid.uuid5(uuid.NAMESPACE_URL,'rhythm/'+c)),'fromTable':'FactSales','fromColumn':c,'toTable':tn,'toColumn':MODEL[tn][0][0],'fromCardinality':'many','toCardinality':'one','crossFilteringBehavior':'oneDirection','isActive':c not in ['PaymentDateKey','FxRateDateKey']})
 save(OUT/'MoreRhythm.SemanticModel/model.bim',{'name':'MoreRhythm','compatibilityLevel':1600,'model':model})
 save(OUT/'MoreRhythm.SemanticModel/definition.pbism',{'version':'1.0','settings':{}})
 save(OUT/'MoreRhythm.pbip',{'version':'1.0','artifacts':[{'report':{'path':'MoreRhythm.Report'}}],'settings':{'enableAutoRecovery':True}})
 report=OUT/'MoreRhythm.Report'
 save(report/'definition.pbir',{'$schema':'https://developer.microsoft.com/json-schemas/fabric/item/report/definitionProperties/2.0.0/schema.json','version':'4.0','datasetReference':{'byPath':{'path':'../MoreRhythm.SemanticModel'}}})
 save(report/'definition/version.json',{'$schema':SCHEMA+'versionMetadata/1.0.0/schema.json','version':'2.0.0'})
 save(report/'definition/report.json',{'$schema':SCHEMA+'report/3.1.0/schema.json','themeCollection':{},'annotations':[{'name':'Author','value':AUTHOR_LABEL},{'name':'DataScope','value':'Apenas vendas publicadas após validação de qualidade; amostra fornecida.'}]})
 pages=[];results=[];dax=[];queries=[]
 for a in ANALYSES:
  pid=f'A{a["id"]:02d}';pages.append(pid);p=report/'definition/pages'/pid
  save(p/'page.json',{'$schema':SCHEMA+'page/2.0.0/schema.json','name':pid,'displayName':pid+' '+a['title'],'displayOption':'FitToPage','width':1280,'height':720})
  subtitle='DEMONSTRAÇÃO SSIS  /  FATURA SINTÉTICA  /  '+pid if demo else f'MORE RHYTHM  /  {pid}  /  '+('Análise complementar' if a['optional'] else 'Requisito do enunciado')
  periods=['1.º semestre de 2025','Fevereiro de 2025','1.º trimestre de 2025','2025  /  Faturação e pagamento','2025  /  Último dia de cada mês','2025  /  Norte  /  Semana ISO 14','Janeiro a abril de 2025','Março a maio de 2025','2025  /  Ar, Cordas e Membranas','2.º trimestre de 2025  /  Dias úteis  /  Acessórios e Artigos de Pilhas']
  subtitle+='  /  '+(periods[a['id']-1] if a['id']<=10 else '2025')
  vs=[textbox('heading' ,a['title'],30,18,1220,56,26,bold=True),textbox('subheading',subtitle,32,72,1200,32,12,'#4A7370')]
  metrics=[f'{pid} {m}' for m in a['measures']]
  for j,m in enumerate(metrics):vs.append(visual('kpi'+str(j),'card',30+j*350,112,330,95,{'Values':{'projections':[measure(m)]}},a['measures'][j]))
  state={'Rows':{'projections':[column(*f) for f in a['rows']]},'Values':{'projections':[measure(m) for m in metrics]}}
  if a['cols']:state['Columns']={'projections':[column(*f) for f in a['cols']]}
  if pid=='A10':
   state['Rows']['projections'][0].update(nativeQueryRef='Zona do fornecedor', displayName='Zona do fornecedor')
   state['Columns']['projections'][0].update(nativeQueryRef='Zona do cliente', displayName='Zona do cliente')
  vs.append(visual('matrix','pivotTable',30,222,760 if a['optional'] else 1220,410,state,'Detalhe e hierarquias',{'rowHeaders':[{'properties':{'stepped':lit(True),'showExpandCollapseButtons':lit(True)}}],'values':[{'properties':{'fontSize':lit(11)}}]}))
  if a['optional']:
   kind='lineChart' if a['id'] in [11,20] else 'clusteredBarChart'
   axis=a['rows'][-1] if a['id'] in [11,20] else a['rows'][0]
   vs.append(visual('chart',kind,815,222,435,410,{'Category':{'projections':[column(*axis)]},'Y':{'projections':[measure(metrics[0])]}},a['measures'][0]))
  footer=a['note'] or 'Valores relativos às linhas válidas publicadas. Expandir/recolher os níveis disponíveis na matriz.'
  vs+=[textbox('note',footer,30,646,1220,38,11),textbox('footer',AUTHOR_LABEL+'  |  Armazéns de Dados 2026–2027  |  EUR',30,690,1220,22,10,'#667788')]
  for v in vs:save(p/'visuals'/v['name']/'visual.json',v)
  q=sql_query(a)
  if not demo:(ROOT/'parte2/sql'/f'{pid}.sql').write_text('-- '+a['title']+'\n'+q+'\n',encoding='utf-8-sig')
  data=query(q.rstrip(';')+' FOR JSON PATH, INCLUDE_NULL_VALUES',CFG['TargetServer'],CFG['DataMartDatabase'])
  if not data and not demo:
   save(p/'visuals'/'note'/'visual.json',textbox('note','Sem vendas válidas na amostra para estes filtros. A matriz apresenta dados após uma atualização com vendas elegíveis.',30,646,1220,38,11))
  results.append({'id':a['id'],'title':a['title'],'row_count':len(data),'rows':data})
  dax.extend(f'{pid} {m} = {filtered_measure(a,m)}' for m in a['measures'])
  fields=[f"    '{t}'[{c}]" for t,c in a['rows']+a['cols']]
  fields.extend(f'    "{m}", [{pid} {m}]' for m in a['measures'])
  queries.append('-- '+pid+' '+a['title']+'\nEVALUATE\nSUMMARIZECOLUMNS(\n'+',\n'.join(fields)+'\n)')
 save(report/'definition/pages/pages.json',{'$schema':SCHEMA+'pagesMetadata/1.0.0/schema.json','pageOrder':pages,'activePageName':'A20' if demo else 'A01'})
 save(OUT/'resultados_demo.json' if demo else ROOT/'parte2/evidence/analyses_results.json',results)
 (OUT/'medidas.dax').write_text('\n\n'.join([n+' = '+e for n,e in BASE.items()]+dax),encoding='utf-8')
 (OUT/'Consultas.dax').write_text('\n\n'.join(queries)+'\n',encoding='utf-8')
 if not demo:save(ROOT/'parte2/docs/analyses_catalog.json',ANALYSES)
 print('20 pages; 20 SQL queries; star model; DAX measures generated and SQL executed.')
if __name__=='__main__':
 parser=argparse.ArgumentParser()
 parser.add_argument('--demonstracao',action='store_true',help='Exportar apenas a carga de teste, numa pasta separada.')
 args=parser.parse_args()
 if args.demonstracao:
  mart=json.loads((ROOT/'parte2/evidence/integration_tests.json').read_text(encoding='utf-8'))['mart']
  if not re.fullmatch(r'ARMDD_2627_TestMart_\d+',mart):
   raise ValueError('A demonstração requer um Data Mart de teste isolado.')
  CFG={**CFG,'DataMartDatabase':mart}
  OUT=ROOT/'output/demonstracao_ssis'
 main(demo=args.demonstracao)
 if args.demonstracao:
  (OUT/'MoreRhythm.pbip').replace(OUT/'MoreRhythm_Demonstracao.pbip')
