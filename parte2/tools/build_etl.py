"""Generate set-based SSIS task procedures and traceable cleaning projections."""
from build_sql import *

def proj(n,expressions,source):
    cols=[c[0] for c in MODEL['Dim'+n] if c[0] not in (n+'Key','ChiefEmployeeKey')]
    vals={**expressions,'ValidFrom':"CONVERT(datetime2(7),'19000101')",'ValidTo':"CONVERT(datetime2(7),'99991231')",'IsCurrent':'1','HistoryBasis':"'INITIAL_SNAPSHOT'",'Type1Hash':'0x','Type2Hash':'0x','LoadBatchId':'@b'}
    return 'INSERT clean.'+n+' (RawRowId,'+','.join(q(c) for c in cols)+') SELECT '+expressions.get('_raw','s.RawRowId')+','+','.join(vals[c] for c in cols)+' FROM '+source+';\n'

def main():
    sql="USE [$(StageDB)];\nGO\nCREATE OR ALTER PROCEDURE etl.Prepare AS\nBEGIN\nSET NOCOUNT ON; SET XACT_ABORT ON;\nDECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem),@rv varchar(20)=(SELECT RuleVersion FROM etl.Batch WHERE BatchId=etl.ActiveBatch());\nIF @b IS NULL THROW 51002,'Sem lote ativo.',1;\n"
    for t,n in RAW.items():
        cs=[c['column_name'] for c in CAT['columns'] if c['table_name']==t]
        sql+=f"UPDATE r SET SourceHash={hash_expr('r',cs)} FROM raw.{n} r WHERE BatchId=@b;\n"
    sql+="""
DELETE work.SalesReady;
DECLARE @dependency bit=0;
"""
    for t,n in RAW.items():
        if t in ['invoices','invoices_lines']:continue
        sql+=f"IF EXISTS(SELECT 1 FROM raw.{n} r OUTER APPLY(SELECT TOP(1) p.SourceHash FROM raw.{n} p WHERE p.SourceSystem=r.SourceSystem AND p.{q(KEY[t])}=r.{q(KEY[t])} AND p.BatchId<@b ORDER BY p.BatchId DESC,p.RawRowId DESC) p WHERE r.BatchId=@b AND (p.SourceHash IS NULL OR p.SourceHash<>r.SourceHash)) SET @dependency=1;\n"
    sql+="""
IF NOT EXISTS(SELECT 1 FROM etl.Batch WHERE Status='SUCCESS') OR EXISTS(SELECT 1 FROM etl.Batch b WHERE b.BatchId=@b AND b.ConfigHash<>(SELECT TOP(1) ConfigHash FROM etl.Batch WHERE Status='SUCCESS' ORDER BY BatchId DESC)) SET @dependency=1;
INSERT work.AffectedInvoice SELECT @b,@ss,i.invoice_stamp_id,CASE WHEN @dependency=1 THEN 'DEPENDENCY' ELSE 'HEADER_OR_LINE' END
FROM raw.CurrentInvoice i WHERE @dependency=1 OR i.BatchId=@b OR EXISTS(SELECT 1 FROM raw.CurrentInvoiceLine l WHERE l.invoice_stamp_id=i.invoice_stamp_id AND l.BatchId=@b);
IF NOT EXISTS(SELECT 1 FROM ref.Country) INSERT ref.Country VALUES('PT',N'Portugal'),('ES',N'Espanha'),('GB',N'Reino Unido');
IF NOT EXISTS(SELECT 1 FROM ref.CurrencyAlias) INSERT ref.CurrencyAlias VALUES(N'EURO','EUR',N'Euro',2),(N'EUR','EUR',N'Euro',2),(N'GBP','GBP',N'Libra esterlina',2);
IF NOT EXISTS(SELECT 1 FROM ref.SpecialParty) INSERT ref.SpecialParty VALUES(@ss,'C',2,N'Cliente genérico da amostra',1,1),(@ss,'C',20,N'Cliente genérico da amostra',1,1),(@ss,'S',3,N'Fornecedor genérico da amostra',1,1),(@ss,'S',13,N'Fornecedor genérico da amostra',1,1);
IF NOT EXISTS(SELECT 1 FROM ref.SourceBranchMap) INSERT ref.SourceBranchMap VALUES(@ss,'DEFAULT','SEDE_PORTO',N'More Rhythm - Sede Porto',N'Porto','PT','20260101');
INSERT ref.PartyCountry SELECT @ss,'C',c.number,CASE WHEN c.zone=5 THEN 'ES' ELSE 'PT' END,'ZONE_CUSTOMER_SAMPLE',@rv FROM raw.CurrentCustomer c WHERE c.zone BETWEEN 1 AND 5 AND NOT EXISTS(SELECT 1 FROM ref.PartyCountry p WHERE p.SourceSystem=@ss AND p.PartyType='C' AND p.SourceNumber=c.number);
CREATE TABLE #Issue(EntityName sysname,SourceKey nvarchar(100),RawRowId bigint,RuleCode varchar(30),ColumnName sysname NULL,ObservedValue nvarchar(2000) NULL);
"""
    for t,n in RAW.items():
        k=q(KEY[t]);
        if t not in ['categories','zones']:
            sql+=f"INSERT #Issue SELECT '{t}',CONVERT(nvarchar(100),s.{k}),s.RawRowId,'AUDIT_INVALID','last_update_date','Timestamp ausente ou atualizacao anterior a criacao' FROM raw.Current{n} s WHERE s.create_date IS NULL OR s.create_time IS NULL OR s.last_update_date IS NULL OR s.last_update_time IS NULL OR {stamp('s')}<{stamp('s','create')};\n"
    sql+="""
INSERT #Issue SELECT 'customers',CONVERT(nvarchar(100),s.number),s.RawRowId,'CUSTOMER_REQUIRED','name/type/segment/city','Campo obrigatorio, dominio ou geografia invalida' FROM raw.CurrentCustomer s
LEFT JOIN ref.SpecialParty sp ON sp.SourceSystem=@ss AND sp.PartyType='C' AND sp.SourceNumber=s.number
WHERE etl.Clean(s.name) IS NULL OR s.type NOT IN(N'Cliente Final',N'Revendedor',N'Funcionário',N'Interno') OR s.segment NOT IN(N'Alto',N'Médio',N'Baixo') OR s.days_pay_invoices<0
OR (sp.AllowMissingTax IS NULL AND (etl.Clean(s.taxpayer_number) IS NULL OR etl.Token(s.taxpayer_number) IN('0','999999990')))
OR (sp.AllowMissingGeography IS NULL AND (etl.Clean(s.clity) IS NULL OR etl.Clean(s.address) IS NULL OR etl.Clean(s.zip_code) IS NULL OR NOT EXISTS(SELECT 1 FROM raw.CurrentZone z WHERE z.code=s.zone)));
INSERT #Issue SELECT 'suplliers',CONVERT(nvarchar(100),s.number),s.RawRowId,'SUPPLIER_REQUIRED','name/type/zone','Campo obrigatorio ou dominio invalido' FROM raw.CurrentSupplier s
LEFT JOIN ref.SpecialParty sp ON sp.SourceSystem=@ss AND sp.PartyType='S' AND sp.SourceNumber=s.number
WHERE etl.Clean(s.name) IS NULL OR s.days_pay_invoices IS NULL OR s.days_pay_invoices<0 OR (sp.SourceNumber IS NULL AND (etl.Clean(s.taxpayer_number) IS NULL OR s.type NOT IN(N'Material',N'Serviços') OR etl.Clean(s.type) IS NULL));
INSERT #Issue SELECT 'suplliers',CONVERT(nvarchar(100),s.number),s.RawRowId,'SUPPLIER_ZONE_INVALID','zone',CONVERT(nvarchar(2000),s.zone)
FROM raw.CurrentSupplier s
WHERE NOT EXISTS(SELECT 1 FROM raw.CurrentZone z WHERE z.code=s.zone)
AND (s.zone IS NOT NULL OR NOT EXISTS(SELECT 1 FROM ref.SpecialParty sp WHERE sp.SourceSystem=@ss AND sp.PartyType='S' AND sp.SourceNumber=s.number));
"""
    for t,n in [('customers','Customer'),('suplliers','Supplier'),('employees','Employee')]:
        sql+=f"INSERT #Issue SELECT '{t}',CONVERT(nvarchar(100),s.number),s.RawRowId,'EMAIL_INVALID','email',s.email FROM raw.Current{n} s WHERE etl.Clean(s.email) IS NOT NULL AND (s.email NOT LIKE '%_@_%._%' OR s.email LIKE '% %' OR LEN(s.email)-LEN(REPLACE(s.email,'@',''))<>1);\n"
    sql+="""
-- Remove only nonblocking issues from the eligibility set, preserving raw and provenance.
DELETE #Issue OUTPUT @b,deleted.EntityName,deleted.SourceKey,deleted.RawRowId,
 CASE WHEN deleted.RuleCode='AUDIT_INVALID' THEN 'AUDIT_TIMESTAMP_WARNING' ELSE deleted.RuleCode END,
 @rv,deleted.ColumnName,deleted.ObservedValue,SYSUTCDATETIME()
 INTO dq.Warning(BatchId,EntityName,SourceKey,RawRowId,RuleCode,RuleVersion,ColumnName,ObservedValue,RecordedAt)
WHERE RuleCode IN('EMAIL_INVALID','SUPPLIER_ZONE_INVALID')
   OR (RuleCode='AUDIT_INVALID' AND EntityName IN('products','suplliers'));
INSERT dq.Rule SELECT DISTINCT w.RuleCode,@rv,w.RuleCode,'WARN',1
FROM dq.Warning w WHERE w.BatchId=@b AND NOT EXISTS(SELECT 1 FROM dq.Rule r WHERE r.RuleCode=w.RuleCode);
INSERT #Issue SELECT 'employees',CONVERT(nvarchar(100),s.number),s.RawRowId,'EMPLOYEE_REQUIRED','name/chief','Campo obrigatorio ou chefia invalida' FROM raw.CurrentEmployee s WHERE etl.Clean(s.name) IS NULL OR etl.Clean(s.[group]) IS NULL OR etl.Clean(s.departament) IS NULL OR s.chief=s.number OR (s.chief IS NOT NULL AND NOT EXISTS(SELECT 1 FROM raw.CurrentEmployee e WHERE e.number=s.chief));
;WITH h AS (SELECT number AS root,chief,CAST('/'+CONVERT(varchar(20),number)+'/' AS varchar(max)) path,0 AS cycle FROM raw.CurrentEmployee
UNION ALL SELECT h.root,e.chief,CAST(h.path+CONVERT(varchar(20),e.number)+'/' AS varchar(max)),CASE WHEN CHARINDEX('/'+CONVERT(varchar(20),e.number)+'/',h.path)>0 THEN 1 ELSE 0 END FROM h JOIN raw.CurrentEmployee e ON e.number=h.chief WHERE h.cycle=0)
INSERT #Issue SELECT DISTINCT 'employees',CONVERT(nvarchar(100),s.number),s.RawRowId,'CHIEF_CYCLE','chief','Ciclo na hierarquia' FROM h JOIN raw.CurrentEmployee s ON s.number=h.root WHERE h.cycle=1 OPTION(MAXRECURSION 1000);
INSERT #Issue SELECT 'products',s.reference,s.RawRowId,'PRODUCT_REQUIRED','designation/family/category/supplyer','Produto incompleto ou referencia invalida' FROM raw.CurrentProduct s WHERE etl.Clean(s.designation) IS NULL OR s.vat_rate NOT BETWEEN 0 AND 100 OR etl.Clean(s.classification) IS NULL OR NOT EXISTS(SELECT 1 FROM raw.CurrentFamily f WHERE f.reference=s.family AND etl.Clean(f.name) IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM raw.CurrentCategory c WHERE c.Code=s.category AND etl.Clean(c.Category) IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM raw.CurrentSupplier p WHERE p.number=s.supplyer);
SELECT 'C' AS PartyType,s.number AS SourceNumber,s.RawRowId,etl.Token(s.name) NameToken,etl.Token(s.address) AddressToken,etl.Token(s.taxpayer_number) TaxToken INTO #Party FROM raw.CurrentCustomer s
UNION ALL SELECT 'S',s.number,s.RawRowId,etl.Token(s.name),etl.Token(s.address),etl.Token(s.taxpayer_number) FROM raw.CurrentSupplier s;
DECLARE @nt decimal(5,4)=CONVERT(decimal(5,4),(SELECT JSON_VALUE(Config,'$.NameSimilarityThreshold') FROM etl.Settings)),@at decimal(5,4)=CONVERT(decimal(5,4),(SELECT JSON_VALUE(Config,'$.AddressSimilarityThreshold') FROM etl.Settings));
INSERT match.Candidate
SELECT @b,a.PartyType,a.SourceNumber,b.SourceNumber,x.ns,x.ads,CASE WHEN a.TaxToken=b.TaxToken THEN N'Identificador fiscal concordante' ELSE N'Identificadores fiscais contraditorios ou ausentes' END,
CASE WHEN a.TaxToken=b.TaxToken AND a.TaxToken NOT IN('0','999999990') THEN 'AUTO_MERGE' ELSE 'REJECT_AMBIGUOUS' END
FROM #Party a JOIN #Party b ON a.PartyType=b.PartyType AND a.SourceNumber<b.SourceNumber
AND (a.TaxToken=b.TaxToken OR LEFT(a.NameToken,4)=LEFT(b.NameToken,4) OR (LEFT(a.AddressToken,5)=LEFT(b.AddressToken,5) AND a.AddressToken IS NOT NULL))
CROSS APPLY(SELECT etl.Similarity(a.NameToken,b.NameToken) ns,etl.Similarity(a.AddressToken,b.AddressToken) ads)x
WHERE ((x.ns>=@nt AND x.ads>=@at) OR (x.ads=1 AND x.ns>=0.80))
AND NOT EXISTS(SELECT 1 FROM ref.SpecialParty sp WHERE sp.SourceSystem=@ss AND sp.PartyType=a.PartyType AND sp.SourceNumber IN(a.SourceNumber,b.SourceNumber));
INSERT #Issue SELECT DISTINCT CASE p.PartyType WHEN 'C' THEN 'customers' ELSE 'suplliers' END,CONVERT(nvarchar(100),p.SourceNumber),p.RawRowId,'DUPLICATE_AMBIGUOUS','taxpayer_number','Correspondencia aproximada com identificadores contraditorios' FROM #Party p JOIN match.Candidate c ON c.BatchId=@b AND c.PartyType=p.PartyType AND p.SourceNumber IN(c.LeftNumber,c.RightNumber) WHERE c.Decision='REJECT_AMBIGUOUS';
-- Exact/fuzzy components are anchored to the minimum accepted alias. Existing durable IDs survive re-runs.
SELECT p.*,p.SourceNumber AS CanonicalNumber INTO #Canonical FROM #Party p WHERE NOT EXISTS(SELECT 1 FROM #Issue e WHERE e.EntityName=CASE p.PartyType WHEN 'C' THEN 'customers' ELSE 'suplliers' END AND e.SourceKey=CONVERT(nvarchar(100),p.SourceNumber));
DECLARE @changed int=1;
WHILE @changed>0 BEGIN
 UPDATE p SET CanonicalNumber=x.n FROM #Canonical p CROSS APPLY(SELECT MIN(q.CanonicalNumber) n FROM #Canonical q JOIN match.Candidate c ON c.BatchId=@b AND c.Decision='AUTO_MERGE' AND c.PartyType=p.PartyType AND ((c.LeftNumber=p.SourceNumber AND c.RightNumber=q.SourceNumber) OR (c.RightNumber=p.SourceNumber AND c.LeftNumber=q.SourceNumber)))x WHERE x.n<p.CanonicalNumber;
 SET @changed=@@ROWCOUNT;
END;
INSERT match.PartyEntity SELECT DISTINCT p.PartyType,p.CanonicalNumber,@b FROM #Canonical p WHERE NOT EXISTS(SELECT 1 FROM match.PartyEntity e WHERE e.PartyType=p.PartyType AND e.CanonicalSourceNumber=p.CanonicalNumber);
INSERT match.PartyMap SELECT @ss,p.PartyType,p.SourceNumber,e.PartyId,CASE WHEN p.SourceNumber=p.CanonicalNumber THEN 'NEW_ENTITY' ELSE 'EXACT_OR_FUZZY_TAX' END,NULL,@rv,@b FROM #Canonical p JOIN match.PartyEntity e ON e.PartyType=p.PartyType AND e.CanonicalSourceNumber=p.CanonicalNumber WHERE NOT EXISTS(SELECT 1 FROM match.PartyMap m WHERE m.SourceSystem=@ss AND m.PartyType=p.PartyType AND m.SourceNumber=p.SourceNumber);
-- Preserve durable IDs of accepted aliases. Contradictory future merges require review.
INSERT #Issue SELECT DISTINCT CASE p.PartyType WHEN 'C' THEN 'customers' ELSE 'suplliers' END,CONVERT(nvarchar(100),p.SourceNumber),p.RawRowId,'IDENTITY_CONFLICT','number','Grupo anteriormente publicado tem identidades duraveis distintas' FROM #Canonical p JOIN match.PartyMap m ON m.PartyType=p.PartyType AND m.SourceNumber=p.SourceNumber AND m.SourceSystem=@ss WHERE EXISTS(SELECT 1 FROM #Canonical q JOIN match.PartyMap m2 ON m2.PartyType=q.PartyType AND m2.SourceNumber=q.SourceNumber AND m2.SourceSystem=@ss WHERE q.PartyType=p.PartyType AND q.CanonicalNumber=p.CanonicalNumber AND m2.PartyId<>m.PartyId);
"""
    for n in ['Customer','Supplier','Employee','Product','Branch']:sql+=f'DELETE clean.{n};\n'
    for n,t,pt in [('Customer','customers','C'),('Supplier','suplliers','S')]:
        d={n+'Id':'m.PartyId','SourceSystem':'@ss','Canonical'+n+'Number':'s.number',n+'Name':'etl.Clean(s.name)','TaxNumber':"CASE WHEN sp.AllowMissingTax=1 THEN NULL ELSE etl.Clean(s.taxpayer_number) END",'Address':'etl.Clean(s.address)','City':'etl.Clean(s.'+('clity' if pt=='C' else 'city')+')','PostalCode':'etl.Clean(s.zip_code)','ZoneCode':'s.zone','ZoneName':'etl.Clean(z.zone)','CountryCode':'pc.CountryCode','CountryName':'co.CountryName','PaymentTermDays':'s.days_pay_invoices','Phone':'etl.Clean(s.phone)','Mobile':'etl.Clean(s.mobile)','Contact':'etl.Clean(s.contact)','Email':'etl.Clean(s.email)','SourceUpdatedAt':stamp('s')}
        if pt=='C':d.update(CustomerType='etl.Clean(s.type)',Segment='etl.Clean(s.segment)',SellerCode='s.seller')
        else:d.update(SupplierType='etl.Clean(s.type)',Nationality='etl.Clean(s.nationality)',ContactPosition='etl.Clean(s.contact_position)')
        src=f"raw.Current{n} s JOIN match.PartyMap m ON m.SourceSystem=@ss AND m.PartyType='{pt}' AND m.SourceNumber=s.number JOIN #Canonical cn ON cn.PartyType='{pt}' AND cn.SourceNumber=s.number AND cn.CanonicalNumber=s.number LEFT JOIN raw.CurrentZone z ON z.code=s.zone LEFT JOIN ref.PartyCountry pc ON pc.SourceSystem=@ss AND pc.PartyType='{pt}' AND pc.SourceNumber=s.number LEFT JOIN ref.Country co ON co.CountryCode=pc.CountryCode LEFT JOIN ref.SpecialParty sp ON sp.SourceSystem=@ss AND sp.PartyType='{pt}' AND sp.SourceNumber=s.number WHERE NOT EXISTS(SELECT 1 FROM #Issue e WHERE e.EntityName='{t}' AND e.SourceKey=CONVERT(nvarchar(100),s.number))"
        sql+=proj(n,d,src)
    sql+=proj('Employee',{'SourceSystem':'@ss','EmployeeNumber':'s.number','EmployeeCode':'etl.Clean(s.code)','EmployeeName':'etl.Clean(s.name)','EmployeeGroup':'etl.Clean(s.[group])','Department':'etl.Clean(s.departament)','Email':'etl.Clean(s.email)','ChiefNumber':'s.chief','SourceUpdatedAt':stamp('s')},"raw.CurrentEmployee s WHERE NOT EXISTS(SELECT 1 FROM #Issue e WHERE e.EntityName='employees' AND e.SourceKey=CONVERT(nvarchar(100),s.number))")
    sql+=proj('Product',{'SourceSystem':'@ss','ProductReference':'RTRIM(s.reference)','ProductName':'etl.Clean(s.designation)','FamilyReference':'etl.Clean(s.family)','FamilyName':'etl.Clean(f.name)','FamilyClassification':'etl.Clean(f.classification)','CategoryCode':'s.category','CategoryName':'etl.Clean(c.Category)','ProductClassification':'etl.Clean(s.classification)','CurrentVatRate':'s.vat_rate','SourceUpdatedAt':stamp('s')},"raw.CurrentProduct s JOIN raw.CurrentFamily f ON f.reference=s.family JOIN raw.CurrentCategory c ON c.Code=s.category WHERE NOT EXISTS(SELECT 1 FROM #Issue e WHERE (e.EntityName='products' AND e.SourceKey=RTRIM(s.reference)) OR (e.EntityName='families' AND e.SourceKey=s.family))")
    sql+=proj('Branch',{'_raw':'NULL','BranchCode':'s.BranchCode','BranchName':'s.BranchName','City':'s.City','CountryCode':'s.CountryCode','CountryName':'c.CountryName','SourceUpdatedAt':'s.ConfigUpdatedAt'},'ref.SourceBranchMap s JOIN ref.Country c ON c.CountryCode=s.CountryCode WHERE s.SourceSystem=@ss')
    for table, entity in [('Customer','customers'),('Supplier','suplliers'),('Employee','employees')]:
        sql+=f"UPDATE c SET Email=NULL FROM clean.{table} c WHERE EXISTS(SELECT 1 FROM dq.Warning w WHERE w.BatchId=@b AND w.EntityName='{entity}' AND w.RawRowId=c.RawRowId AND w.RuleCode='EMAIL_INVALID');\n"
    sql+="UPDATE c SET ZoneCode=NULL FROM clean.Supplier c WHERE EXISTS(SELECT 1 FROM dq.Warning w WHERE w.BatchId=@b AND w.EntityName='suplliers' AND w.RawRowId=c.RawRowId AND w.RuleCode='SUPPLIER_ZONE_INVALID');\n"
    for table,entity in [('Supplier','suplliers'),('Product','products')]:
        sql+=f"UPDATE c SET SourceUpdatedAt=b.SourceCutoff FROM clean.{table} c JOIN raw.{table} r ON r.RawRowId=c.RawRowId JOIN etl.Batch b ON b.BatchId=r.BatchId WHERE EXISTS(SELECT 1 FROM dq.Warning w WHERE w.BatchId=@b AND w.EntityName='{entity}' AND w.RawRowId=c.RawRowId AND w.RuleCode='AUDIT_TIMESTAMP_WARNING');\n"
    for n in ['Customer','Supplier','Employee','Product','Branch']:
        for typ in [1,2]:
            cols=[a for a,t,nu,sc,m in MODEL['Dim'+n] if sc=='T'+str(typ)]
            sql+=f'UPDATE s SET Type{typ}Hash={hash_expr("s",cols)} FROM clean.{n} s;\n'
    sql+="""
INSERT dq.Rule SELECT DISTINCT i.RuleCode,@rv,i.RuleCode,'REJECT',1 FROM #Issue i WHERE NOT EXISTS(SELECT 1 FROM dq.Rule r WHERE r.RuleCode=i.RuleCode);
INSERT dq.Reject(BatchId,EntityName,SourceKey,RawRowId,RuleCode,RuleVersion,ColumnName,ObservedValue,RejectedAt) SELECT @b,EntityName,SourceKey,RawRowId,RuleCode,@rv,ColumnName,ObservedValue,SYSUTCDATETIME() FROM #Issue;
END;
GO
"""
    write('02_prepare.sql',sql)
    build_dimensions()

def build_dimensions():
    sql="USE [$(StageDB)];\nGO\nCREATE OR ALTER PROCEDURE etl.LoadDimensions AS\nBEGIN\nSET NOCOUNT ON; SET XACT_ABORT ON;\nDECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem);\n"
    # SCD is a transaction across staging and mart, independent of extraction.
    sql+='BEGIN TRAN;\n'
    for n in ['Customer','Supplier','Employee','Product','Branch']:
        name='Dim'+n; cols=MODEL[name]; nk=[s.strip() for s in NATURAL_KEYS[name].split(',')]; join=' AND '.join('d.'+q(x)+'=s.'+q(x) for x in nk)
        t1=[a for a,t,nu,sc,m in cols if sc=='T1'];allcols=[a for a,t,nu,sc,m in cols if a not in (n+'Key','ChiefEmployeeKey')]
        # Dependent reference changes without own timestamp start when observed.
        sql+=f"UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.{n} s JOIN [$(MartDB)].dbo.{name} d ON {join} AND d.IsCurrent=1 WHERE s.Type2Hash<>d.Type2Hash;\n"
        sql+=f"IF EXISTS(SELECT 1 FROM clean.{n} s JOIN [$(MartDB)].dbo.{name} d ON {join} AND d.IsCurrent=1 WHERE s.Type2Hash<>d.Type2Hash AND s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;\n"
        sql+=f"UPDATE d SET "+','.join(f'{q(a)}=s.{q(a)}' for a in t1)+f",Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.{name} d JOIN clean.{n} s ON {join} WHERE d.Type1Hash<>s.Type1Hash;\n"
        sql+=f"UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.{name} d JOIN clean.{n} s ON {join} WHERE d.IsCurrent=1 AND d.Type2Hash<>s.Type2Hash;\n"
        sql+=f"INSERT [$(MartDB)].dbo.{name} ({','.join(q(a) for a in allcols)}) SELECT {','.join('s.'+q(a) for a in allcols)} FROM clean.{n} s WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.{name} d WHERE {join} AND d.IsCurrent=1);\n"
    sql+="""
-- Link the version of the chief known at the beginning of the employee version.
UPDATE e SET ChiefEmployeeKey=c.EmployeeKey
FROM [$(MartDB)].dbo.DimEmployee e
JOIN [$(MartDB)].dbo.DimEmployee c ON c.SourceSystem=e.SourceSystem AND c.EmployeeNumber=e.ChiefNumber
 AND e.ValidFrom>=c.ValidFrom AND e.ValidFrom<c.ValidTo AND e.EmployeeKey<>c.EmployeeKey
WHERE e.ChiefEmployeeKey IS NULL;
DECLARE @start date=(SELECT JSON_VALUE(Config,'$.DateStart') FROM etl.Settings),@end date=(SELECT JSON_VALUE(Config,'$.DateEnd') FROM etl.Settings);
;WITH dates AS(SELECT @start d UNION ALL SELECT DATEADD(day,1,d) FROM dates WHERE d<@end)
INSERT [$(MartDB)].dbo.DimDate
SELECT CONVERT(int,CONVERT(char(8),d,112)),d,DAY(d),x.w,
CHOOSE(x.w,N'Segunda-feira',N'Terça-feira',N'Quarta-feira',N'Quinta-feira',N'Sexta-feira',N'Sábado',N'Domingo'),
DATEPART(ISO_WEEK,d),YEAR(DATEADD(day,4-x.w,d)),YEAR(DATEADD(day,4-x.w,d))*100+DATEPART(ISO_WEEK,d),MONTH(d),
CHOOSE(MONTH(d),N'Janeiro',N'Fevereiro',N'Março',N'Abril',N'Maio',N'Junho',N'Julho',N'Agosto',N'Setembro',N'Outubro',N'Novembro',N'Dezembro'),
YEAR(d)*100+MONTH(d),(MONTH(d)-1)/3+1,YEAR(d)*10+(MONTH(d)-1)/3+1,(MONTH(d)-1)/4+1,(MONTH(d)-1)/6+1,YEAR(d),
CASE WHEN MONTH(d) BETWEEN 3 AND 5 THEN N'Primavera' WHEN MONTH(d) BETWEEN 6 AND 8 THEN N'Verão' WHEN MONTH(d) BETWEEN 9 AND 11 THEN N'Outono' ELSE N'Inverno' END,
YEAR(d)-CASE WHEN MONTH(d)<=2 THEN 1 ELSE 0 END,CASE WHEN x.w IN(6,7) THEN 1 ELSE 0 END,CASE WHEN d=EOMONTH(d) THEN 1 ELSE 0 END,@b
FROM dates CROSS APPLY(SELECT (DATEDIFF(day,'19000101',d)%7+7)%7+1 w)x WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.DimDate c WHERE c.FullDate=d) OPTION(MAXRECURSION 0);
IF NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.DimDate WHERE DateKey=-1) INSERT [$(MartDB)].dbo.DimDate(DateKey,LoadBatchId) VALUES(-1,@b),(-2,@b);
INSERT [$(MartDB)].dbo.DimCurrency(CurrencyCode,CurrencyName,MinorUnits,LoadBatchId) SELECT DISTINCT c.CurrencyCode,c.CurrencyName,c.MinorUnits,@b FROM ref.CurrencyAlias c WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.DimCurrency d WHERE d.CurrencyCode=c.CurrencyCode);
-- Identity currency has an explicit daily rate; foreign rates only come from the supplied CSV.
DECLARE @rateVersion varchar(20)=(SELECT JSON_VALUE(Config,'$.FxRateVersion') FROM etl.Settings);
INSERT ref.ExchangeRate SELECT d.FullDate,'EUR','EUR',1,'IDENTITY',@rateVersion,SYSUTCDATETIME() FROM [$(MartDB)].dbo.DimDate d WHERE d.FullDate IS NOT NULL AND NOT EXISTS(SELECT 1 FROM ref.ExchangeRate r WHERE r.RateDate=d.FullDate AND r.CurrencyCode='EUR' AND r.TargetCurrency='EUR' AND r.RateVersion=@rateVersion);
UPDATE h SET ValidTo=CASE WHEN p.last_update_date>CONVERT(date,h.ValidFrom) THEN CONVERT(datetime2(7),p.last_update_date) ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END FROM clean.ProductSupplierHistory h JOIN raw.CurrentProduct p ON RTRIM(p.reference)=h.ProductReference JOIN match.PartyMap m ON m.SourceSystem=@ss AND m.PartyType='S' AND m.SourceNumber=p.supplyer WHERE h.ValidTo='99991231' AND h.SupplierId<>m.PartyId;
INSERT clean.ProductSupplierHistory SELECT @ss,RTRIM(p.reference),CASE WHEN EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) THEN (SELECT MAX(ValidTo) FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) ELSE CONVERT(datetime2(7),'19000101') END,'99991231',m.PartyId,CASE WHEN EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) THEN 'OBSERVED' ELSE 'INITIAL_SNAPSHOT' END,@b
FROM raw.CurrentProduct p JOIN clean.Product cp ON cp.SourceSystem=@ss AND cp.ProductReference=RTRIM(p.reference) JOIN match.PartyMap m ON m.SourceSystem=@ss AND m.PartyType='S' AND m.SourceNumber=p.supplyer JOIN clean.Supplier s ON s.SupplierId=m.PartyId WHERE NOT EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference) AND h.ValidTo='99991231');
COMMIT;
END;
GO
"""
    write('03_dimensions.sql',sql)
    build_publish()

def build_publish():
    cols=[a for a,t,nu,sc,m in MODEL['FactSales']]
    business=[a for a in cols if a not in ['SourceUpdatedAt','RecordHash','LoadBatchId']]
    sql="USE [$(StageDB)];\nGO\nCREATE OR ALTER PROCEDURE etl.Publish AS\nBEGIN\nSET NOCOUNT ON; SET XACT_ABORT ON;\nDECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem);\n"
    sql+=f"UPDATE s SET RecordHash={hash_expr('s',business)} FROM work.SalesReady s;\nBEGIN TRAN;\n"
    sql+="DELETE f FROM [$(MartDB)].dbo.FactSales f JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.SourceSystem=f.SourceSystem AND a.InvoiceId=f.InvoiceId WHERE NOT EXISTS(SELECT 1 FROM work.SalesReady s WHERE s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId);\n"
    sql+='UPDATE f SET '+','.join(f'{q(a)}=s.{q(a)}' for a in cols if a not in ['SourceSystem','InvoiceLineId'])+' FROM [$(MartDB)].dbo.FactSales f JOIN work.SalesReady s ON s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId WHERE f.RecordHash<>s.RecordHash;\nDECLARE @updated bigint=@@ROWCOUNT;\n'
    sql+='INSERT [$(MartDB)].dbo.FactSales ('+','.join(q(c) for c in cols)+') SELECT '+','.join('s.'+q(c) for c in cols)+' FROM work.SalesReady s WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.FactSales f WHERE f.SourceSystem=s.SourceSystem AND f.InvoiceLineId=s.InvoiceLineId);\nDECLARE @inserted bigint=@@ROWCOUNT;\n'
    amounts=[q(c[0]) for c in INVOICE_AMOUNTS]
    sql+="DELETE h FROM [$(MartDB)].dbo.FactInvoiceTotals h JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.SourceSystem=h.SourceSystem AND a.InvoiceId=h.InvoiceId;\n"
    sql+="INSERT [$(MartDB)].dbo.FactInvoiceTotals (SourceSystem,InvoiceId,"+','.join(amounts)+") SELECT SourceSystem,InvoiceId,"+','.join('SUM('+a+')' for a in amounts)+" FROM work.SalesReady GROUP BY SourceSystem,InvoiceId;\n"
    sql+="""
IF EXISTS(SELECT 1 FROM dq.AllocationLedger a LEFT JOIN [$(MartDB)].dbo.FactSales f ON f.SourceSystem=a.SourceSystem AND f.InvoiceLineId=a.InvoiceLineId WHERE a.BatchId=@b AND a.Decision='ACCEPT' AND (f.InvoiceLineId IS NULL OR f.NetAmountOriginal<>a.NetOriginal OR f.VatAmountOriginal<>a.VatOriginal OR f.ShippingAmountOriginal<>a.ShippingOriginal)) THROW 51020,'Reconciliacao da publicacao falhou.',1;
IF EXISTS(
 SELECT 1 FROM dq.InvoiceDecision d
 OUTER APPLY(SELECT COUNT(*) PublishedLines FROM [$(MartDB)].dbo.FactSales f WHERE f.SourceSystem=d.SourceSystem AND f.InvoiceId=d.InvoiceId) p
 WHERE d.BatchId=@b AND p.PublishedLines<>CASE WHEN d.Decision='ACCEPT' THEN d.ExpectedLines ELSE 0 END
) THROW 51021,'A publicacao tem uma fatura parcial.',1;
INSERT etl.EntityResult VALUES(@b,'FactSales',(SELECT COUNT(*) FROM work.SalesReady),(SELECT COUNT(*) FROM work.SalesReady),(SELECT COUNT(*) FROM dq.AllocationLedger WHERE BatchId=@b AND Decision='REJECT'),@inserted,@updated,(SELECT SUM(NetAmountEUR) FROM [$(MartDB)].dbo.FactSales));
"""
    for t,n in RAW.items():
        rejects = "(SELECT COUNT(*) FROM dq.AllocationLedger WHERE BatchId=@b AND Decision='REJECT')" if t == 'invoices_lines' else f"(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='{t}')"
        sql+=f"INSERT etl.Profile SELECT @b,'{t}',COUNT(*),{rejects} FROM raw.Current{n};\n"
        sql+=f"UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='{t}';\nIF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'{t}',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;\n"
    sql+="UPDATE etl.Batch SET Status='SUCCESS',FinishedAt=SYSUTCDATETIME() WHERE BatchId=@b;\nCOMMIT;\nEND;\nGO\n"
    write('05_publish.sql',sql)


if __name__=='__main__':main()
