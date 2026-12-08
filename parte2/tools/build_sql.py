"""Generate deployment SQL from the same attribute dictionary as the first report.

SQLCMD variables are supplied by Run.ps1, never baked-in machine paths.
"""
from pathlib import Path
import sys,json
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'parte1/tools'))
from design_v2 import MODEL,STAGING,IN_SCOPE,NATURAL_KEYS,FACT_KEY,INVOICE_MODEL,INVOICE_AMOUNTS
from build_academic import sqltype
OUT=ROOT/'parte2/sql'
CAT=json.loads((ROOT/'parte1/evidence/source_catalog.json').read_text(encoding='utf-8'))
RAW={'customers':'Customer','products':'Product','suplliers':'Supplier','employees':'Employee','families':'Family','categories':'Category','zones':'Zone','invoices':'Invoice','invoices_lines':'InvoiceLine'}
KEY={'customers':'number','products':'reference','suplliers':'number','employees':'number','families':'reference','categories':'Code','zones':'code','invoices':'invoice_stamp_id','invoices_lines':'invoice_line_stamp_id'}
def q(s):return '['+s.replace(']',']]')+']'
def write(name,txt):(OUT/name).write_text(txt.replace('dq.Rule','dq.[Rule]'),encoding='utf-8-sig')
def create(name,cols,extra=''):
    columns=',\n'.join(' '+q(a)+' '+t.replace('IDENTITY','IDENTITY(1,1)')+(' NULL' if nu=='S' else ' NOT NULL') for a,t,nu,*_ in cols)
    return f"IF OBJECT_ID(N'{name}',N'U') IS NULL CREATE TABLE {name}(\n{columns}{extra}\n);\nGO\n"
def stamp(alias,prefix='last_update'):
    return f"TRY_CONVERT(datetime2(7),CONCAT(CONVERT(char(10),{alias}.[{prefix}_date],126),'T',CONVERT(varchar(30),{alias}.[{prefix}_time])))"
def hash_expr(alias,cols):
    return "HASHBYTES('SHA2_256',(SELECT "+','.join(f'{alias}.{q(c)} AS {q(c)}' for c in cols)+" FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES))"

def main():
    OUT.mkdir(exist_ok=True)
    db="""USE master;
GO
IF DB_ID(N'$(StageDB)') IS NULL CREATE DATABASE [$(StageDB)];
IF DB_ID(N'$(MartDB)') IS NULL CREATE DATABASE [$(MartDB)];
GO
USE [$(StageDB)];
GO
"""
    for s in ['raw','clean','work','dq','match','ref','etl']:
        db+=f"IF SCHEMA_ID('{s}') IS NULL EXEC('CREATE SCHEMA {s}');\nGO\n"
    keys={'etl.Batch':'BatchId','etl.Watermark':'SourceSystem,EntityName','etl.EntityResult':'BatchId,EntityName','dq.Rule':'RuleCode','dq.Reject':'RejectId','dq.InvoiceDecision':'BatchId,SourceSystem,InvoiceId','dq.AllocationLedger':'BatchId,SourceSystem,InvoiceLineId','match.PartyEntity':'PartyId','match.PartyMap':'SourceSystem,PartyType,SourceNumber','match.Candidate':'BatchId,PartyType,LeftNumber,RightNumber','clean.ProductSupplierHistory':'SourceSystem,ProductReference,ValidFrom','work.AffectedInvoice':'BatchId,SourceSystem,InvoiceId','ref.CurrencyAlias':'SourceValue','ref.ExchangeRate':'RateId','ref.Country':'CountryCode','ref.PartyCountry':'SourceSystem,PartyType,SourceNumber','ref.SourceBranchMap':'SourceSystem,SourceBranchCode','ref.SpecialParty':'SourceSystem,PartyType,SourceNumber','ref.RuleConfig':'RuleCode,ConfigVersion'}
    keys['dq.Warning']='WarningId'
    for n,cols in STAGING.items():db+=create(n,cols,',\n PRIMARY KEY ('+keys[n]+')')
    db+="IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RateDateCurrency') CREATE UNIQUE INDEX UX_RateDateCurrency ON ref.ExchangeRate(CurrencyCode,RateVersion,RateDate,TargetCurrency);\nGO\n"
    db+="""IF OBJECT_ID('etl.Settings','U') IS NULL CREATE TABLE etl.Settings(Id int PRIMARY KEY CHECK(Id=1),Config nvarchar(max) NOT NULL CHECK(ISJSON(Config)=1));
IF OBJECT_ID('etl.Profile','U') IS NULL CREATE TABLE etl.Profile(BatchId bigint NOT NULL,EntityName sysname NOT NULL,[RowCount] bigint NOT NULL,RejectedRows bigint NOT NULL,PRIMARY KEY(BatchId,EntityName));
GO
IF OBJECT_ID('etl.ActiveBatch') IS NULL EXEC('CREATE FUNCTION etl.ActiveBatch() RETURNS bigint AS BEGIN RETURN (SELECT MAX(BatchId) FROM etl.Batch WHERE Status=''RUNNING''); END;');
GO
"""
    for t,n in RAW.items():
        cs=[c for c in CAT['columns'] if c['table_name']==t]
        db+=create('raw.'+n,[('RawRowId','bigint IDENTITY','N'),('BatchId','bigint','N'),('SourceSystem','smallint','N'),('ExtractedAt','datetime2(7)','N'),('SourceHash','binary(32)','S')]+[(c['column_name'],sqltype(c),'S') for c in cs],',\n PRIMARY KEY(RawRowId)')
        db+=f"IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_{n}_Batch') ALTER TABLE raw.{n} ADD CONSTRAINT DF_raw_{n}_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;\n"
        db+=f"IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_{n}_System') ALTER TABLE raw.{n} ADD CONSTRAINT DF_raw_{n}_System DEFAULT($(SourceSystem)) FOR SourceSystem;\n"
        db+=f"IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_{n}_Time') ALTER TABLE raw.{n} ADD CONSTRAINT DF_raw_{n}_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;\nGO\n"
        db+=f"IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_{n}_Key') CREATE INDEX IX_raw_{n}_Key ON raw.{n}(SourceSystem,{q(KEY[t])},BatchId DESC,RawRowId DESC);\nGO\n"
        db+=f"CREATE OR ALTER VIEW raw.Current{n} AS SELECT "+','.join(q(c) for c in ['RawRowId','BatchId','SourceSystem','ExtractedAt','SourceHash']+[c['column_name'] for c in cs])+f" FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,{q(KEY[t])} ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.{n}) r WHERE rn=1;\nGO\n"
    for n in ['Customer','Supplier','Employee','Product','Branch']:
        cols=[(a,t,'S') for a,t,nu,sc,m in MODEL['Dim'+n] if a not in (n+'Key','ChiefEmployeeKey')]
        db+=create('clean.'+n,[('RawRowId','bigint','S')]+cols)
    db+=create('work.SalesReady',MODEL['FactSales'],',\n PRIMARY KEY(SourceSystem,InvoiceLineId)')
    db+="USE [$(MartDB)];\nGO\n"
    for n,cols in {**MODEL,**INVOICE_MODEL}.items():
        pk=FACT_KEY if n=='FactSales' else ('SourceSystem','InvoiceId') if n=='FactInvoiceTotals' else (cols[0][0],)
        db+=create('dbo.'+n,cols,',\n PRIMARY KEY('+','.join(map(q,pk))+')')
        if any(c[3]=='T2' for c in cols):
            nk=NATURAL_KEYS[n]
            db+=f"IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_{n}_Current') CREATE UNIQUE INDEX UX_{n}_Current ON dbo.{n}({nk}) WHERE IsCurrent=1;\n"
            db+=f"IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_{n}_Version') CREATE UNIQUE INDEX UX_{n}_Version ON dbo.{n}({nk},ValidFrom);\n"
        elif n=='DimCurrency':db+="IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_Currency') CREATE UNIQUE INDEX UX_Currency ON dbo.DimCurrency(CurrencyCode);\n"
        elif n=='DimDate':db+="IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_FullDate') CREATE UNIQUE INDEX UX_FullDate ON dbo.DimDate(FullDate) WHERE FullDate IS NOT NULL;\n"
        db+='GO\n'
    db+="IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Employee_Chief') ALTER TABLE dbo.DimEmployee ADD CONSTRAINT FK_Employee_Chief FOREIGN KEY(ChiefEmployeeKey) REFERENCES dbo.DimEmployee(EmployeeKey);\nGO\n"
    fks={'InvoiceDateKey':'DimDate.DateKey','PaymentDateKey':'DimDate.DateKey','FxRateDateKey':'DimDate.DateKey',**{x+'Key':'Dim'+x+'.'+x+'Key' for x in ['Customer','Product','Supplier','Employee','Currency','Branch']}}
    for a,v in fks.items():
        tn,cn=v.split('.')
        db+=f"IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_{a}') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_{a} FOREIGN KEY({a}) REFERENCES dbo.{tn}({cn});\n"
    db+="GO\nIF SCHEMA_ID('bi') IS NULL EXEC('CREATE SCHEMA bi');\nGO\n"
    for n in {**MODEL,**INVOICE_MODEL}:db+=f"CREATE OR ALTER VIEW bi.{n} AS SELECT * FROM dbo.{n};\nGO\n"
    write('00_schema.sql',db)
    manifest={'raw':RAW,'keys':KEY,'tables':{t:[c['column_name'] for c in CAT['columns'] if c['table_name']==t] for t in IN_SCOPE}}
    (ROOT/'parte2/config/source_tables.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')

if __name__=='__main__':main()
