"""Real SSIS integration tests against isolated copies, never mutate supplied data."""
from pathlib import Path
import sys,json,subprocess,datetime,time
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'parte1/tools'))
from inspect_source import query
CFG=json.loads((ROOT/'parte2/config/projeto.json').read_text(encoding='utf-8'))
SERVER=CFG['TargetServer'];SUFFIX=datetime.datetime.now().strftime('%H%M%S');SOURCE='ARMDD_2627_TestSource_'+SUFFIX;STAGE='ARMDD_2627_TestStage_'+SUFFIX;MART='ARMDD_2627_TestMart_'+SUFFIX
TMP=ROOT/'tmp/integration'/SUFFIX;TMP.mkdir(parents=True,exist_ok=True)
RESULT=[]
def sql(s,db='master'):
    p=TMP/'command.sql';p.write_text('SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON;\nGO\n'+s,encoding='utf-8-sig')
    r=subprocess.run(['sqlcmd','-S',SERVER,'-d',db,'-E','-C','-I','-b','-f','65001','-i',str(p)],capture_output=True)
    if r.returncode:raise RuntimeError(r.stdout.decode(errors='replace')+r.stderr.decode(errors='replace'))
def rows(s,db=STAGE):return query(s+' FOR JSON PATH,INCLUDE_NULL_VALUES',SERVER,db)
def value(s,db=STAGE):return rows('SELECT '+s+' AS v',db)[0]['v']
def run(expect_fail=False,install=False):
    args=['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',str(ROOT/'parte2/tools/Run.ps1'),'-Config',str(TMP/'test.json')]
    if install:args+=['-Install']
    r=subprocess.run(args,capture_output=True)
    (TMP/'last_run.log').write_bytes(r.stdout+r.stderr)
    if (r.returncode!=0)!=expect_fail:raise RuntimeError((r.stdout+r.stderr).decode(errors='replace'))
def record(name,condition,details):
    if not condition:raise AssertionError(name+': '+str(details))
    RESULT.append({'test':name,'status':'PASS','evidence':details});print('PASS',name,flush=True)
    (TMP/'test_progress.json').write_text(json.dumps(RESULT,indent=2),encoding='utf-8')
def touch(table,where,assign):
    sql(f"UPDATE {table} SET {assign},last_update_date=CONVERT(date,SYSDATETIME()),last_update_time=CONVERT(time(7),SYSDATETIME()) WHERE {where};",SOURCE)
def main():
    if value(f"CASE WHEN DB_ID('{SOURCE}') IS NULL THEN 0 ELSE 1 END",'master'):raise RuntimeError('Test databases already exist; choose a fresh test suffix before rerunning the suite.')
    for name in (SOURCE,STAGE,MART):
        sql(f'CREATE DATABASE [{name}];')
        sql(f"ALTER DATABASE [{name}] SET RECOVERY SIMPLE; ALTER DATABASE [{name}] MODIFY FILE(NAME=[{name}],FILEGROWTH=4MB); ALTER DATABASE [{name}] MODIFY FILE(NAME=[{name}_log],FILEGROWTH=4MB);")
    manifest=json.loads((ROOT/'parte2/config/source_tables.json').read_text())
    for t in manifest['tables']:sql(f'SELECT * INTO [{SOURCE}].dbo.[{t}] FROM [{CFG["SourceDatabase"]}].dbo.[{t}];')
    touch('dbo.employees','number=3','chief=6')
    c={**CFG,'SourceDatabase':SOURCE,'StagingDatabase':STAGE,'DataMartDatabase':MART,'ProjectRoot':str(ROOT/'parte2'),'RatesFile':str(TMP/'rates.csv'),'LogDirectory':str(TMP/'logs')}
    (TMP/'rates.csv').write_text('RateDate,CurrencyCode,EURPerUnit,Provider,RateVersion\n',encoding='utf-8')
    (TMP/'test.json').write_text(json.dumps(c),encoding='utf-8')
    run(install=True)
    base=value('(SELECT COUNT(*) FROM dbo.FactSales)',MART)
    expected=value("(SELECT COALESCE(SUM(ValidatedLines),0) FROM dq.InvoiceDecision WHERE Decision='ACCEPT')")
    initial_routes=rows("SELECT Decision, COUNT(*) n FROM work.CustomerScdDecision WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch WHERE Status='SUCCESS') GROUP BY Decision")
    assert initial_routes==[{'Decision':'NEW','n':19}],initial_routes
    record('Initial load matches document decisions',base==expected,{'facts':base,'approved_lines':expected})
    counts={n:value(f"(SELECT COUNT(*) FROM work.{n}ScdDecision WHERE Decision='NEW')") for n in ('Customer','Employee','Supplier','Product','Branch')}
    record('All business dimensions classified by SSIS',all(counts[n]==value(f'(SELECT COUNT(*) FROM dbo.Dim{n})',MART)>0 for n in counts),counts)
    routes=rows('SELECT Issue,COUNT(*) n FROM work.KeyOutcome GROUP BY Issue')
    record('Exactly one result per sales key lookup chain',sum(x['n'] for x in routes)==value('(SELECT COUNT(*) FROM work.KeyInput)') and value('(SELECT COUNT(*) FROM work.SalesInsert)')==base, routes)
    warnings=value("(SELECT COUNT(*) FROM dq.Warning WHERE EntityName='suplliers' AND RuleCode='AUDIT_TIMESTAMP_WARNING')")
    recovered=value("(SELECT COUNT(*) FROM dbo.DimSupplier WHERE CanonicalSupplierNumber=8)",MART)
    clean_email=value("(SELECT COUNT(*) FROM dbo.DimEmployee WHERE EmployeeNumber=5 AND Email IS NULL)",MART)
    record('Supplier audit and employee email are nonblocking',base>0 and warnings>0 and recovered==1 and clean_email==1,
           {'warning_rows':warnings,'supplier_8':recovered,'employee_5_without_email':clean_email})
    chief=rows('SELECT c.EmployeeNumber AS Chief FROM dbo.DimEmployee e JOIN dbo.DimEmployee c ON c.EmployeeKey=e.ChiefEmployeeKey WHERE e.EmployeeNumber=3',MART)
    record('Employee hierarchy links to the chief dimension version',chief==[{'Chief':6}],{'links':chief})
    run();r=rows('SELECT TOP(1) InsertedCount,UpdatedCount FROM etl.EntityResult ORDER BY BatchId DESC')[0]
    retry_routes=rows("SELECT Decision, COUNT(*) n FROM work.CustomerScdDecision WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch WHERE Status='SUCCESS') GROUP BY Decision")
    assert retry_routes==[{'Decision':'KEEP','n':19}],retry_routes
    record('Idempotent unchanged load',r['InsertedCount']==r['UpdatedCount']==0,r)
    sql("""INSERT dbo.invoices(invoice_stamp_id,invoice_date,customer,employee,payment_date,currency,products_total,shipping_cost,total_for_vat,vat_value,final_total,create_date,create_time,last_update_date,last_update_time)
VALUES('TEST_INV_A','20250215',1,3,'20250216','EURO',100,10,110,23,133,CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME()),CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME()));
INSERT dbo.invoices_lines(invoice_line_stamp_id,invoice_stamp_id,product,quantity,unit_price,line_total,line_vat,create_date,create_time,last_update_date,last_update_time)
VALUES('TEST_LINE_A','TEST_INV_A','CASE001',1,30,30,6.9,CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME()),CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME())),
('TEST_LINE_B','TEST_INV_A','CASE001',1,70,70,16.1,CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME()),CONVERT(date,SYSDATETIME()),CONVERT(time,SYSDATETIME()));""",SOURCE)
    run();r=rows("SELECT COUNT(*) n,SUM(ShippingAmountOriginal) shipping FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A'",MART)[0]
    total=rows("SELECT NetAmountEUR net,GrossAmountEUR gross,AmountBeforeVatEUR before_vat,TotalAmountEUR total FROM dbo.FactInvoiceTotals WHERE InvoiceId='TEST_INV_A'",MART)[0]
    record('Incremental insert and repeated product lines',r['n']==2 and r['shipping']==10 and total=={'net':100,'gross':123,'before_vat':110,'total':133}, {'lines':r,'invoice_totals':total})
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'",'shipping_cost=20,total_for_vat=120,final_total=143');run()
    r=rows("SELECT COUNT(*) n,SUM(ShippingAmountOriginal) shipping FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A'",MART)[0]
    record('Header-only change reloads whole invoice',r['n']==2 and r['shipping']==20,r)
    delta=value("(SELECT COUNT(*) FROM work.SalesUpdate WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch) AND InvoiceLineId LIKE 'TEST_LINE_%')")
    record('Fact split detects both changed freight shares',delta==2,{'updates':delta})
    oldkey=value("(SELECT CustomerKey FROM dbo.FactSales WHERE InvoiceLineId='TEST_LINE_A')",MART)
    touch('dbo.customers','number=1',"clity='Cidade de teste SCD'");run()
    decision=rows("SELECT r.Decision FROM work.CustomerScdDecision r JOIN clean.Customer c ON c.CustomerId=r.CustomerId WHERE r.BatchId=(SELECT MAX(BatchId) FROM etl.Batch WHERE Status='SUCCESS') AND c.CanonicalCustomerNumber=1")
    assert decision==[{'Decision':'VERSION'}],decision
    r=rows('SELECT COUNT(*) versions,SUM(CONVERT(int,IsCurrent)) current_versions FROM dbo.DimCustomer WHERE CanonicalCustomerNumber=1',MART)[0]
    record('SCD2 preserves old sales context',r['versions']==2 and r['current_versions']==1 and oldkey==value("(SELECT CustomerKey FROM dbo.FactSales WHERE InvoiceLineId='TEST_LINE_A')",MART),r)
    touch('dbo.customers','number=1',"name='Nome de teste T1'");run()
    decision=rows("SELECT r.Decision FROM work.CustomerScdDecision r JOIN clean.Customer c ON c.CustomerId=r.CustomerId WHERE r.BatchId=(SELECT MAX(BatchId) FROM etl.Batch WHERE Status='SUCCESS') AND c.CanonicalCustomerNumber=1")
    assert decision==[{'Decision':'KEEP'}],decision
    r=value("(SELECT COUNT(*) FROM dbo.DimCustomer WHERE CanonicalCustomerNumber=1 AND CustomerName='Nome de teste T1')",MART)
    record('SCD1 updates presentation in all versions',r==2,{'updated_versions':r})
    # Test currency rates are clearly synthetic, isolated from real deliverables.
    (TMP/'rates.csv').write_text('RateDate,CurrencyCode,EURPerUnit,Provider,RateVersion\n2025-02-15,GBP,1.25,SYNTHETIC_TEST_ONLY,v1\n',encoding='utf-8')
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","currency='GBP'");run()
    r=rows("SELECT SUM(NetAmountEUR) net,SUM(VatAmountEUR) vat,SUM(ShippingAmountEUR) shipping FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A'",MART)[0]
    record('GBP conversion reconciles each component',r=={'net':125.0,'vat':28.75,'shipping':25.0},r)
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","currency='ZZZ'");run()
    record('Unknown currency is rejected',value("(SELECT COUNT(*) FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A')",MART)==0,{'facts':0})
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","currency='EURO'");run()
    touch('dbo.invoices_lines',"invoice_line_stamp_id='TEST_LINE_A'",'quantity=0');run()
    r=value("(SELECT COUNT(*) FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A')",MART)
    totals=value("(SELECT COUNT(*) FROM dbo.FactInvoiceTotals WHERE InvoiceId='TEST_INV_A')",MART)
    decision=rows("SELECT Decision,ExpectedLines,ValidatedLines FROM dq.InvoiceDecision WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch WHERE Status='SUCCESS') AND InvoiceId='TEST_INV_A'")[0]
    record('One invalid line removes the complete invoice',r==totals==0 and decision=={'Decision':'REJECT','ExpectedLines':2,'ValidatedLines':0},{'published_lines':r,'invoice_totals':totals,'decision':decision})
    raw_id=value("(SELECT RawRowId FROM raw.CurrentInvoiceLine WHERE invoice_line_stamp_id='TEST_LINE_A')")
    issue=value(f"(SELECT LineIssue FROM work.SalesLineIssue WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch) AND RawRowId={raw_id})")
    assert issue=='LINE_DOMAIN',issue
    watermark=value('(SELECT MAX(LastBatchId) FROM etl.Watermark)')
    sql("CREATE OR ALTER PROCEDURE etl.LoadSales AS THROW 51999,'INJECTED_TEST_FAILURE',1;",STAGE)
    run(expect_fail=True)
    record('Technical failure does not advance watermark',watermark==value('(SELECT MAX(LastBatchId) FROM etl.Watermark)'),{'watermark_batch':watermark})
    touch('dbo.invoices_lines',"invoice_line_stamp_id='TEST_LINE_A'",'quantity=1')
    run(install=True)
    restored=value("(SELECT COUNT(*) FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A')",MART)
    record('Retry restores both invoice lines after correction',restored==2,{'restored_lines':restored})
    touch('dbo.invoices_lines',"invoice_line_stamp_id='TEST_LINE_A'",'quantity=2');run()
    raw_id=value("(SELECT RawRowId FROM raw.CurrentInvoiceLine WHERE invoice_line_stamp_id='TEST_LINE_A')")
    issue=value(f"(SELECT LineIssue FROM work.SalesLineIssue WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch) AND RawRowId={raw_id})")
    published=value("(SELECT COUNT(*) FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A')",MART)
    record('Visual split detects inconsistent arithmetic and blocks the invoice',issue=='LINE_ARITHMETIC' and published==0,{'issue':issue,'published_lines':published})
    touch('dbo.invoices_lines',"invoice_line_stamp_id='TEST_LINE_A'",'quantity=1')
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","invoice_date='20310101'");run()
    missing=rows("SELECT COUNT(*) AS n FROM work.SalesLineMissingDate r JOIN raw.InvoiceLine l ON l.RawRowId=r.RawRowId WHERE r.BatchId=(SELECT MAX(BatchId) FROM etl.Batch) AND l.invoice_stamp_id='TEST_INV_A'")[0]['n']
    rejected=rows("SELECT DISTINCT RuleCode FROM dq.Reject r JOIN raw.InvoiceLine l ON l.RawRowId=r.RawRowId WHERE r.BatchId=(SELECT MAX(BatchId) FROM etl.Batch) AND r.EntityName='invoices_lines' AND l.invoice_stamp_id='TEST_INV_A'")
    record('Visual date lookup routes missing dates and blocks the invoice',missing==2 and rejected==[{'RuleCode':'DATE_NOT_FOUND'}],{'missing_dates':missing,'rejections':rejected})
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","invoice_date='20250215',payment_date='20250216'")
    run()
    mark=value('(SELECT MAX(LastBatchId) FROM etl.Watermark)')
    sql("CREATE TRIGGER FailTotals ON dbo.FactInvoiceTotals AFTER INSERT, UPDATE AS THROW 51998,'SIMULATED_TOTALS_FAILURE',1;",MART)
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'",'shipping_cost=30,total_for_vat=130,final_total=153')
    try:
        run(expect_fail=True)
        assert b'SIMULATED_TOTALS_FAILURE' in (TMP/'last_run.log').read_bytes()
        totals=rows("SELECT SUM(f.TotalAmountEUR) lines, MAX(h.TotalAmountEUR) total FROM dbo.FactSales f JOIN dbo.FactInvoiceTotals h ON h.InvoiceId=f.InvoiceId AND h.SourceSystem=f.SourceSystem WHERE f.InvoiceId='TEST_INV_A'",MART)[0]
        record('Atomic rollback when invoice totals fail',totals=={'lines':143,'total':143} and value('(SELECT MAX(LastBatchId) FROM etl.Watermark)')==mark,totals)
    finally:
        sql("DROP TRIGGER dbo.FailTotals;",MART)
    run()
    record('Retry commits both fact grains',value("(SELECT TotalAmountEUR FROM dbo.FactInvoiceTotals WHERE InvoiceId='TEST_INV_A')",MART)==153,{'total':153})
    touch('dbo.invoices',"invoice_stamp_id='TEST_INV_A'","currency='GBP',invoice_date='20250311',payment_date='20250312'")
    run()
    record('Stale rate rejected by FX lookup',value("(SELECT COUNT(*) FROM work.MissingFxRateDate WHERE BatchId=(SELECT MAX(BatchId) FROM etl.Batch))")>=2 and value("(SELECT COUNT(*) FROM dbo.FactSales WHERE InvoiceId='TEST_INV_A')",MART)==0,{'rate':'2025-02-15','invoice':'2025-03-11'})
    with (TMP/'rates.csv').open('a',encoding='utf-8',newline='') as f:f.write('2025-03-10,gbp,1.20,SYNTHETIC_TEST_ONLY,v1\r\n')
    run()
    record('CSV alone triggers reevaluation and restores sales',value("(SELECT TotalAmountEUR FROM dbo.FactInvoiceTotals WHERE InvoiceId='TEST_INV_A')",MART)==183.6,{'total':183.6})
    overlaps=0
    for n,key in [('DimCustomer','CustomerId'),('DimProduct','ProductReference'),('DimSupplier','SupplierId'),('DimEmployee','EmployeeNumber'),('DimBranch','BranchCode')]:
        sk=n[3:]+'Key';overlaps+=value(f'(SELECT COUNT(*) FROM dbo.{n} a JOIN dbo.{n} b ON a.{key}=b.{key} AND a.{sk}<b.{sk} AND a.ValidFrom<b.ValidTo AND b.ValidFrom<a.ValidTo)',MART)
    record('SCD intervals never overlap',overlaps==0,{'overlaps':overlaps})
    out=ROOT/'parte2/evidence';out.mkdir(exist_ok=True)
    (out/'integration_tests.json').write_text(json.dumps({'executed_at':datetime.datetime.now().isoformat(),'source':SOURCE,'stage':STAGE,'mart':MART,'tests':RESULT},ensure_ascii=False,indent=2),encoding='utf-8')
if __name__=='__main__':main()

