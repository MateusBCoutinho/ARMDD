USE [$(StageDB)];
GO
/* Saídas do Data Flow. A chave é a observação da linha dentro do lote de validação. */
IF OBJECT_ID(N'work.SalesLineIssue',N'U') IS NULL
CREATE TABLE work.SalesLineIssue (
    BatchId bigint NOT NULL,
    RawRowId bigint NOT NULL,
    LineIssue nvarchar(30) NOT NULL,
    PRIMARY KEY (BatchId, RawRowId),
    CHECK (LineIssue IN (N'LINE_DOMAIN', N'LINE_ARITHMETIC'))
);
IF OBJECT_ID(N'work.SalesLineDate',N'U') IS NULL
CREATE TABLE work.SalesLineDate (
    BatchId bigint NOT NULL,
    RawRowId bigint NOT NULL,
    InvoiceDateKey int NOT NULL,
    PRIMARY KEY (BatchId, RawRowId)
);
IF OBJECT_ID(N'work.SalesLineMissingDate',N'U') IS NULL
CREATE TABLE work.SalesLineMissingDate (
    BatchId bigint NOT NULL,
    RawRowId bigint NOT NULL,
    PRIMARY KEY (BatchId, RawRowId)
);
GO
CREATE OR ALTER VIEW work.SalesValidationInput AS
SELECT a.BatchId, l.RawRowId, i.invoice_date AS InvoiceDate,
       l.quantity AS Quantity, l.unit_price AS UnitPrice,
       l.line_total AS LineNet, l.line_vat AS LineVat,
       CONVERT(decimal(28,6),l.quantity*l.unit_price) AS ExpectedNet,
       CONVERT(decimal(28,6),CONVERT(float,JSON_VALUE(s.Config,'$.AmountTolerance'))) AS AmountTolerance
FROM work.AffectedInvoice a
JOIN raw.CurrentInvoice i ON i.SourceSystem=a.SourceSystem AND i.invoice_stamp_id=a.InvoiceId
JOIN raw.CurrentInvoiceLine l ON l.SourceSystem=i.SourceSystem AND l.invoice_stamp_id=i.invoice_stamp_id
JOIN etl.Settings s ON s.Id=1
WHERE a.BatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.SalesValidationCalendar AS
SELECT FullDate, DateKey
FROM [$(MartDB)].dbo.DimDate
WHERE FullDate IS NOT NULL;
GO
CREATE OR ALTER VIEW work.SalesValidationResult AS
SELECT BatchId, RawRowId, LineIssue, CONVERT(int,NULL) AS InvoiceDateKey
FROM work.SalesLineIssue
UNION ALL
SELECT BatchId, RawRowId, CONVERT(nvarchar(30),NULL), InvoiceDateKey
FROM work.SalesLineDate
UNION ALL
SELECT BatchId, RawRowId, CONVERT(nvarchar(30),NULL), CONVERT(int,NULL)
FROM work.SalesLineMissingDate;
GO

-- O SSIS decide se o cliente entra pela primeira vez ou precisa de uma nova versão.
IF OBJECT_ID(N'work.CustomerNew', N'U') IS NULL
CREATE TABLE work.CustomerNew (BatchId bigint NOT NULL, CustomerId bigint NOT NULL, PRIMARY KEY (BatchId, CustomerId));
IF OBJECT_ID(N'work.CustomerVersion', N'U') IS NULL
CREATE TABLE work.CustomerVersion (BatchId bigint NOT NULL, CustomerId bigint NOT NULL, PRIMARY KEY (BatchId, CustomerId));
IF OBJECT_ID(N'work.CustomerSameVersion', N'U') IS NULL
CREATE TABLE work.CustomerSameVersion (BatchId bigint NOT NULL, CustomerId bigint NOT NULL, PRIMARY KEY (BatchId, CustomerId));
GO
CREATE OR ALTER VIEW work.CustomerScdInput AS
SELECT LoadBatchId AS BatchId, CustomerId, CONVERT(nvarchar(64), Type2Hash, 2) AS IncomingHash
FROM clean.Customer WHERE LoadBatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.CustomerScdCurrent AS
SELECT CustomerId, CONVERT(nvarchar(64), Type2Hash, 2) AS CurrentHash
FROM [$(MartDB)].dbo.DimCustomer WHERE IsCurrent=1;
GO
CREATE OR ALTER VIEW work.CustomerScdDecision AS
SELECT BatchId, CustomerId, 'NEW' AS Decision FROM work.CustomerNew
UNION ALL SELECT BatchId, CustomerId, 'VERSION' FROM work.CustomerVersion
UNION ALL SELECT BatchId, CustomerId, 'KEEP' FROM work.CustomerSameVersion;
GO

IF OBJECT_ID('work.SupplierNew','U') IS NULL CREATE TABLE work.SupplierNew(BatchId bigint NOT NULL,SupplierId bigint NOT NULL, PRIMARY KEY(BatchId,SupplierId));
GO

IF OBJECT_ID('work.SupplierVersion','U') IS NULL CREATE TABLE work.SupplierVersion(BatchId bigint NOT NULL,SupplierId bigint NOT NULL, PRIMARY KEY(BatchId,SupplierId));
GO

IF OBJECT_ID('work.SupplierSameVersion','U') IS NULL CREATE TABLE work.SupplierSameVersion(BatchId bigint NOT NULL,SupplierId bigint NOT NULL, PRIMARY KEY(BatchId,SupplierId));
GO
CREATE OR ALTER VIEW work.SupplierScdInput AS
SELECT LoadBatchId AS BatchId,SupplierId,CONVERT(nvarchar(64),Type2Hash,2) AS IncomingHash FROM clean.Supplier WHERE LoadBatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.SupplierScdCurrent AS
SELECT SupplierId,CONVERT(nvarchar(64),Type2Hash,2) AS CurrentHash FROM [$(MartDB)].dbo.DimSupplier WHERE IsCurrent=1;
GO
CREATE OR ALTER VIEW work.SupplierScdDecision AS
SELECT BatchId,SupplierId,'NEW' Decision FROM work.SupplierNew
UNION ALL SELECT BatchId,SupplierId,'VERSION' FROM work.SupplierVersion
UNION ALL SELECT BatchId,SupplierId,'KEEP' FROM work.SupplierSameVersion;
GO

IF OBJECT_ID('work.EmployeeNew','U') IS NULL CREATE TABLE work.EmployeeNew(BatchId bigint NOT NULL,SourceSystem smallint,EmployeeNumber int NOT NULL, PRIMARY KEY(BatchId,SourceSystem,EmployeeNumber));
GO

IF OBJECT_ID('work.EmployeeVersion','U') IS NULL CREATE TABLE work.EmployeeVersion(BatchId bigint NOT NULL,SourceSystem smallint,EmployeeNumber int NOT NULL, PRIMARY KEY(BatchId,SourceSystem,EmployeeNumber));
GO

IF OBJECT_ID('work.EmployeeSameVersion','U') IS NULL CREATE TABLE work.EmployeeSameVersion(BatchId bigint NOT NULL,SourceSystem smallint,EmployeeNumber int NOT NULL, PRIMARY KEY(BatchId,SourceSystem,EmployeeNumber));
GO
CREATE OR ALTER VIEW work.EmployeeScdInput AS
SELECT LoadBatchId AS BatchId,SourceSystem,EmployeeNumber,CONVERT(nvarchar(64),Type2Hash,2) AS IncomingHash FROM clean.Employee WHERE LoadBatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.EmployeeScdCurrent AS
SELECT SourceSystem,EmployeeNumber,CONVERT(nvarchar(64),Type2Hash,2) AS CurrentHash FROM [$(MartDB)].dbo.DimEmployee WHERE IsCurrent=1;
GO
CREATE OR ALTER VIEW work.EmployeeScdDecision AS
SELECT BatchId,SourceSystem,EmployeeNumber,'NEW' Decision FROM work.EmployeeNew
UNION ALL SELECT BatchId,SourceSystem,EmployeeNumber,'VERSION' FROM work.EmployeeVersion
UNION ALL SELECT BatchId,SourceSystem,EmployeeNumber,'KEEP' FROM work.EmployeeSameVersion;
GO

IF OBJECT_ID('work.ProductNew','U') IS NULL CREATE TABLE work.ProductNew(BatchId bigint NOT NULL,SourceSystem smallint,ProductReference nvarchar(18) NOT NULL, PRIMARY KEY(BatchId,SourceSystem,ProductReference));
GO

IF OBJECT_ID('work.ProductVersion','U') IS NULL CREATE TABLE work.ProductVersion(BatchId bigint NOT NULL,SourceSystem smallint,ProductReference nvarchar(18) NOT NULL, PRIMARY KEY(BatchId,SourceSystem,ProductReference));
GO

IF OBJECT_ID('work.ProductSameVersion','U') IS NULL CREATE TABLE work.ProductSameVersion(BatchId bigint NOT NULL,SourceSystem smallint,ProductReference nvarchar(18) NOT NULL, PRIMARY KEY(BatchId,SourceSystem,ProductReference));
GO
CREATE OR ALTER VIEW work.ProductScdInput AS
SELECT LoadBatchId AS BatchId,SourceSystem,ProductReference,CONVERT(nvarchar(64),Type2Hash,2) AS IncomingHash FROM clean.Product WHERE LoadBatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.ProductScdCurrent AS
SELECT SourceSystem,ProductReference,CONVERT(nvarchar(64),Type2Hash,2) AS CurrentHash FROM [$(MartDB)].dbo.DimProduct WHERE IsCurrent=1;
GO
CREATE OR ALTER VIEW work.ProductScdDecision AS
SELECT BatchId,SourceSystem,ProductReference,'NEW' Decision FROM work.ProductNew
UNION ALL SELECT BatchId,SourceSystem,ProductReference,'VERSION' FROM work.ProductVersion
UNION ALL SELECT BatchId,SourceSystem,ProductReference,'KEEP' FROM work.ProductSameVersion;
GO

IF OBJECT_ID('work.BranchNew','U') IS NULL CREATE TABLE work.BranchNew(BatchId bigint NOT NULL,BranchCode nvarchar(20) NOT NULL, PRIMARY KEY(BatchId,BranchCode));
GO

IF OBJECT_ID('work.BranchVersion','U') IS NULL CREATE TABLE work.BranchVersion(BatchId bigint NOT NULL,BranchCode nvarchar(20) NOT NULL, PRIMARY KEY(BatchId,BranchCode));
GO

IF OBJECT_ID('work.BranchSameVersion','U') IS NULL CREATE TABLE work.BranchSameVersion(BatchId bigint NOT NULL,BranchCode nvarchar(20) NOT NULL, PRIMARY KEY(BatchId,BranchCode));
GO
CREATE OR ALTER VIEW work.BranchScdInput AS
SELECT LoadBatchId AS BatchId,BranchCode,CONVERT(nvarchar(64),Type2Hash,2) AS IncomingHash FROM clean.Branch WHERE LoadBatchId=etl.ActiveBatch();
GO
CREATE OR ALTER VIEW work.BranchScdCurrent AS
SELECT BranchCode,CONVERT(nvarchar(64),Type2Hash,2) AS CurrentHash FROM [$(MartDB)].dbo.DimBranch WHERE IsCurrent=1;
GO
CREATE OR ALTER VIEW work.BranchScdDecision AS
SELECT BatchId,BranchCode,'NEW' Decision FROM work.BranchNew
UNION ALL SELECT BatchId,BranchCode,'VERSION' FROM work.BranchVersion
UNION ALL SELECT BatchId,BranchCode,'KEEP' FROM work.BranchSameVersion;
GO

-- O CSV é lido pelo Flat File Source e separado no fluxo de câmbio.
IF OBJECT_ID('work.FxInput','U') IS NULL CREATE TABLE work.FxInput(
 RateDate nvarchar(40),CurrencyCode nvarchar(20),EURPerUnit nvarchar(50),Provider nvarchar(100),RateVersion nvarchar(40));
IF OBJECT_ID('work.FxInvalid','U') IS NULL CREATE TABLE work.FxInvalid(
 RateDate nvarchar(40),CurrencyCode nvarchar(20),EURPerUnit nvarchar(50),Provider nvarchar(100),RateVersion nvarchar(40));
GO
CREATE OR ALTER PROCEDURE etl.ImportFx AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF EXISTS(SELECT 1 FROM work.FxInvalid) THROW 51041,'Campos em falta ou codigo de moeda invalido no CSV.',1;
 SELECT TRY_CONVERT(date,RateDate,23) d,CurrencyCode c,TRY_CONVERT(decimal(19,10),EURPerUnit) r,Provider p,RateVersion v INTO #Rates FROM work.FxInput;
 IF EXISTS(SELECT 1 FROM #Rates WHERE d IS NULL OR r IS NULL OR r<=0 OR LEN(p)>60 OR LEN(v)>20 OR c='EUR' OR c COLLATE Latin1_General_BIN2 LIKE '%[^A-Z]%' OR NOT EXISTS(SELECT 1 FROM ref.CurrencyAlias WHERE CurrencyCode=c))
 THROW 51042,'Taxa invalida ou moeda externa desconhecida.',1;
 IF EXISTS(SELECT 1 FROM #Rates GROUP BY d,c,v HAVING COUNT(*)>1) THROW 51043,'Taxa repetida no ficheiro.',1;
 BEGIN TRAN;
 IF EXISTS(SELECT 1 FROM #Rates x JOIN ref.ExchangeRate f ON f.RateDate=x.d AND f.CurrencyCode=x.c AND f.RateVersion=x.v WHERE f.EURPerUnit<>x.r OR f.Provider<>x.p)
 THROW 51040,'Taxa imutavel: usar nova RateVersion.',1;
 INSERT ref.ExchangeRate SELECT d,c,'EUR',r,p,v,SYSUTCDATETIME() FROM #Rates x
 WHERE NOT EXISTS(SELECT 1 FROM ref.ExchangeRate f WHERE f.RateDate=x.d AND f.CurrencyCode=x.c AND f.RateVersion=x.v);
 COMMIT;
END;
GO
IF OBJECT_ID('work.KeyInput','U') IS NULL CREATE TABLE work.KeyInput(
 BatchId bigint NOT NULL,RawRowId bigint NOT NULL,SourceSystem smallint,InvoiceDate date,PaymentDate date,CustomerId bigint,ProductReference nvarchar(18),SupplierId bigint,
 EmployeeNumber int,BranchCode nvarchar(20),CurrencyCode nvarchar(3),RateDate date,RateId bigint,EURPerUnit decimal(19,10),PRIMARY KEY(BatchId,RawRowId));
GO
CREATE OR ALTER PROCEDURE etl.PrepareKeys AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @b bigint=etl.ActiveBatch(),@age int=(SELECT JSON_VALUE(Config,'$.MaxFxAgeDays') FROM etl.Settings),
 @version varchar(20)=(SELECT JSON_VALUE(Config,'$.FxRateVersion') FROM etl.Settings);
 SELECT a.SourceSystem,i.invoice_stamp_id,i.invoice_date,i.payment_date,cc.CustomerId,ce.EmployeeNumber,bm.BranchCode,
 CONVERT(nvarchar(3),ca.CurrencyCode) CurrencyCode,fx.RateId,fx.RateDate,fx.EURPerUnit
 INTO #Headers
 FROM work.AffectedInvoice a JOIN raw.CurrentInvoice i ON a.InvoiceId=i.invoice_stamp_id AND i.SourceSystem=a.SourceSystem
 LEFT JOIN match.PartyMap cm ON cm.SourceSystem=i.SourceSystem AND cm.PartyType='C' AND cm.SourceNumber=i.customer
 LEFT JOIN clean.Customer cc ON cc.CustomerId=cm.PartyId
 LEFT JOIN clean.Employee ce ON ce.SourceSystem=i.SourceSystem AND ce.EmployeeNumber=i.employee
 LEFT JOIN ref.SourceBranchMap bm ON bm.SourceSystem=i.SourceSystem AND bm.SourceBranchCode='DEFAULT'
 LEFT JOIN ref.CurrencyAlias ca ON ca.SourceValue=etl.Clean(i.currency)
 OUTER APPLY(SELECT TOP(1) r.* FROM ref.ExchangeRate r WHERE r.CurrencyCode=ca.CurrencyCode AND r.TargetCurrency='EUR'
 AND r.RateVersion=@version AND r.RateDate<=i.invoice_date AND DATEDIFF(day,r.RateDate,i.invoice_date)<=@age AND r.EURPerUnit>0 ORDER BY r.RateDate DESC,r.RateId DESC) fx
 WHERE a.BatchId=@b;
 TRUNCATE TABLE work.KeyInput;
 INSERT work.KeyInput
 SELECT @b,l.RawRowId,h.SourceSystem,h.invoice_date,h.payment_date,h.CustomerId,cp.ProductReference,cs.SupplierId,h.EmployeeNumber,h.BranchCode,h.CurrencyCode,h.RateDate,h.RateId,h.EURPerUnit
 FROM #Headers h JOIN raw.CurrentInvoiceLine l ON l.invoice_stamp_id=h.invoice_stamp_id AND l.SourceSystem=h.SourceSystem
 JOIN work.SalesLineDate ok ON ok.BatchId=@b AND ok.RawRowId=l.RawRowId
 LEFT JOIN clean.Product cp ON cp.SourceSystem=h.SourceSystem AND cp.ProductReference=RTRIM(l.product)
 LEFT JOIN clean.ProductSupplierHistory ph ON ph.SourceSystem=h.SourceSystem AND ph.ProductReference=cp.ProductReference AND h.invoice_date>=ph.ValidFrom AND h.invoice_date<ph.ValidTo
 LEFT JOIN clean.Supplier cs ON cs.SupplierId=ph.SupplierId;
END;
GO
CREATE OR ALTER VIEW work.RefCustomer AS
SELECT DISTINCT i.InvoiceDate,i.CustomerId,d.CustomerKey
FROM work.KeyInput i JOIN [$(MartDB)].dbo.DimCustomer d ON i.CustomerId=d.CustomerId
 AND i.InvoiceDate>=d.ValidFrom AND i.InvoiceDate<d.ValidTo;
GO
CREATE OR ALTER VIEW work.RefSupplier AS
SELECT DISTINCT i.InvoiceDate,i.SupplierId,d.SupplierKey
FROM work.KeyInput i JOIN [$(MartDB)].dbo.DimSupplier d ON i.SupplierId=d.SupplierId
 AND i.InvoiceDate>=d.ValidFrom AND i.InvoiceDate<d.ValidTo;
GO
CREATE OR ALTER VIEW work.RefEmployee AS
SELECT DISTINCT i.InvoiceDate,i.SourceSystem,i.EmployeeNumber,d.EmployeeKey
FROM work.KeyInput i JOIN [$(MartDB)].dbo.DimEmployee d ON i.SourceSystem=d.SourceSystem AND i.EmployeeNumber=d.EmployeeNumber
 AND i.InvoiceDate>=d.ValidFrom AND i.InvoiceDate<d.ValidTo;
GO
CREATE OR ALTER VIEW work.RefProduct AS
SELECT DISTINCT i.InvoiceDate,i.SourceSystem,i.ProductReference,d.ProductKey
FROM work.KeyInput i JOIN [$(MartDB)].dbo.DimProduct d ON i.SourceSystem=d.SourceSystem AND i.ProductReference=d.ProductReference
 AND i.InvoiceDate>=d.ValidFrom AND i.InvoiceDate<d.ValidTo;
GO
CREATE OR ALTER VIEW work.RefBranch AS
SELECT DISTINCT i.InvoiceDate,i.BranchCode,d.BranchKey
FROM work.KeyInput i JOIN [$(MartDB)].dbo.DimBranch d ON i.BranchCode=d.BranchCode
 AND i.InvoiceDate>=d.ValidFrom AND i.InvoiceDate<d.ValidTo;
GO
CREATE OR ALTER VIEW work.RefCurrency AS SELECT CONVERT(nvarchar(3),CurrencyCode) CurrencyCode,CurrencyKey FROM [$(MartDB)].dbo.DimCurrency;
GO
IF OBJECT_ID('work.ResolvedKeys','U') IS NULL CREATE TABLE work.ResolvedKeys(
 BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PaymentDateKey int NOT NULL,CurrencyKey smallint NOT NULL,FxRateDateKey int NOT NULL,
 CustomerKey int NOT NULL,ProductKey int NOT NULL,SupplierKey int NOT NULL,EmployeeKey int NOT NULL,BranchKey int NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingPaymentDate','U') IS NULL CREATE TABLE work.MissingPaymentDate(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingCurrency','U') IS NULL CREATE TABLE work.MissingCurrency(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingFxRateDate','U') IS NULL CREATE TABLE work.MissingFxRateDate(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingCustomer','U') IS NULL CREATE TABLE work.MissingCustomer(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingProduct','U') IS NULL CREATE TABLE work.MissingProduct(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingSupplier','U') IS NULL CREATE TABLE work.MissingSupplier(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingEmployee','U') IS NULL CREATE TABLE work.MissingEmployee(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
IF OBJECT_ID('work.MissingBranch','U') IS NULL CREATE TABLE work.MissingBranch(BatchId bigint NOT NULL,RawRowId bigint NOT NULL,PRIMARY KEY(BatchId,RawRowId));
GO
CREATE OR ALTER VIEW work.KeyOutcome AS SELECT BatchId,RawRowId,CAST(NULL AS varchar(32)) Issue FROM work.ResolvedKeys
UNION ALL SELECT BatchId,RawRowId,'DATE_NOT_FOUND' FROM work.MissingPaymentDate
UNION ALL SELECT BatchId,RawRowId,'CURRENCY_NOT_FOUND' FROM work.MissingCurrency
UNION ALL SELECT BatchId,RawRowId,'FX_NOT_FOUND' FROM work.MissingFxRateDate
UNION ALL SELECT BatchId,RawRowId,'CUSTOMER_NOT_VALID' FROM work.MissingCustomer
UNION ALL SELECT BatchId,RawRowId,'PRODUCT_NOT_VALID' FROM work.MissingProduct
UNION ALL SELECT BatchId,RawRowId,'SUPPLIER_NOT_VALID' FROM work.MissingSupplier
UNION ALL SELECT BatchId,RawRowId,'EMPLOYEE_NOT_VALID' FROM work.MissingEmployee
UNION ALL SELECT BatchId,RawRowId,'BRANCH_NOT_FOUND' FROM work.MissingBranch
GO
IF OBJECT_ID('work.SalesInsert','U') IS NULL CREATE TABLE work.SalesInsert(BatchId bigint NOT NULL,SourceSystem smallint NOT NULL,InvoiceLineId varchar(25) NOT NULL,PRIMARY KEY(BatchId,SourceSystem,InvoiceLineId));
GO
IF OBJECT_ID('work.SalesUpdate','U') IS NULL CREATE TABLE work.SalesUpdate(BatchId bigint NOT NULL,SourceSystem smallint NOT NULL,InvoiceLineId varchar(25) NOT NULL,PRIMARY KEY(BatchId,SourceSystem,InvoiceLineId));
GO
IF OBJECT_ID('work.SalesKeep','U') IS NULL CREATE TABLE work.SalesKeep(BatchId bigint NOT NULL,SourceSystem smallint NOT NULL,InvoiceLineId varchar(25) NOT NULL,PRIMARY KEY(BatchId,SourceSystem,InvoiceLineId));
GO
CREATE OR ALTER VIEW work.SalesDelta AS
SELECT BatchId,SourceSystem,InvoiceLineId,'INSERT' Decision FROM work.SalesInsert
UNION ALL SELECT BatchId,SourceSystem,InvoiceLineId,'UPDATE' FROM work.SalesUpdate
UNION ALL SELECT BatchId,SourceSystem,InvoiceLineId,'KEEP' FROM work.SalesKeep;
GO
CREATE OR ALTER VIEW work.SalesCurrent AS SELECT f.SourceSystem,f.InvoiceLineId,CONVERT(nvarchar(64),f.RecordHash,2) CurrentHash
FROM [$(MartDB)].dbo.FactSales f JOIN work.SalesReady r ON f.SourceSystem=r.SourceSystem AND f.InvoiceLineId=r.InvoiceLineId;
GO
