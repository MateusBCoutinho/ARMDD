from pathlib import Path
import sys,json,datetime,argparse
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'parte1/tools'))
from inspect_source import query
parser=argparse.ArgumentParser()
parser.add_argument('--config',type=Path,default=ROOT/'parte2/config/projeto.json')
args=parser.parse_args()
cfg=json.loads(args.config.read_text(encoding='utf-8-sig'))
def q(sql,db):return query(sql+' FOR JSON PATH, INCLUDE_NULL_VALUES',cfg['TargetServer'],db)
stage=cfg['StagingDatabase'];mart=cfg['DataMartDatabase']
initial_success="(SELECT MIN(BatchId) FROM etl.Batch WHERE Status='SUCCESS')"
catalog=q("""SELECT s.name AS schema_name,t.name AS table_name,c.column_id,c.name AS column_name,ty.name AS type_name,c.max_length,c.precision,c.scale,c.is_nullable,c.is_identity FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id JOIN sys.types ty ON ty.user_type_id=c.user_type_id ORDER BY s.name,t.name,c.column_id""",stage)
data={'captured_at':datetime.datetime.now().isoformat(),'stage_catalog':catalog,
 'batches':q('SELECT * FROM etl.Batch ORDER BY BatchId',stage),
 'facts':q('SELECT COUNT(*) AS Lines,(SELECT COUNT(*) FROM dbo.FactInvoiceTotals) AS Invoices,SUM(Quantity) AS Quantity,SUM(NetAmountEUR) AS NetEUR,SUM(VatAmountEUR) AS VatEUR,SUM(ShippingAmountEUR) AS ShippingEUR,SUM(TotalAmountEUR) AS TotalEUR FROM dbo.FactSales',mart),
 'quality':q(f"SELECT * FROM etl.Profile WHERE BatchId={initial_success} ORDER BY EntityName",stage),
 'rules':q(f"SELECT RuleCode,COUNT(DISTINCT SourceKey) AS RejectedRecords FROM dq.Reject WHERE BatchId={initial_success} GROUP BY RuleCode ORDER BY RuleCode",stage),
 'visual_validation':q(f"SELECT COUNT(*) AS CheckedLines,SUM(CASE WHEN LineIssue IS NOT NULL THEN 1 ELSE 0 END) AS LineIssues,SUM(CASE WHEN InvoiceDateKey IS NOT NULL THEN 1 ELSE 0 END) AS DatesResolved,SUM(CASE WHEN LineIssue IS NULL AND InvoiceDateKey IS NULL THEN 1 ELSE 0 END) AS DatesMissing FROM work.SalesValidationResult WHERE BatchId={initial_success}",stage),
 'warnings':q(f"SELECT EntityName,RuleCode,COUNT(DISTINCT SourceKey) AS Records FROM dq.Warning WHERE BatchId={initial_success} GROUP BY EntityName,RuleCode ORDER BY EntityName,RuleCode",stage),
 'entity_results':q('SELECT * FROM etl.EntityResult ORDER BY BatchId',stage),
 'decisions':q("WITH r AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,InvoiceId ORDER BY BatchId DESC) rn FROM dq.InvoiceDecision) SELECT Decision,COUNT(*) AS Documents,SUM(ExpectedLines) AS OriginalLines,SUM(ValidatedLines) AS AcceptedLines FROM r WHERE rn=1 GROUP BY Decision",stage),
 'candidates':q('SELECT * FROM match.Candidate WHERE BatchId=(SELECT MAX(BatchId) FROM match.Candidate)',stage),
 'dimensions':q("SELECT t.name AS TableName,SUM(p.rows) AS Rows FROM sys.tables t JOIN sys.partitions p ON t.object_id=p.object_id AND p.index_id IN(0,1) WHERE t.name LIKE 'Dim%' GROUP BY t.name ORDER BY t.name",mart)}
(ROOT/'parte2/evidence/production.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in data.items() if k in ['facts','decisions','dimensions']},ensure_ascii=False,indent=2))
