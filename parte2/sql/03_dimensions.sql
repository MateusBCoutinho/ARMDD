USE [$(StageDB)];
GO
CREATE OR ALTER PROCEDURE etl.LoadDimensions AS
BEGIN
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem);
BEGIN TRAN;
-- A decisão SCD2 é do Data Flow. Exigir uma saída por cliente antes de escrever.
IF EXISTS (
 SELECT 1 FROM clean.Customer s
 OUTER APPLY (SELECT COUNT(*) AS RouteCount FROM work.CustomerScdDecision r WHERE r.BatchId=@b AND r.CustomerId=s.CustomerId) r
 WHERE r.RouteCount<>1
) THROW 51022,'O Data Flow deve classificar cada cliente exatamente uma vez.',1;
UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.Customer s JOIN [$(MartDB)].dbo.DimCustomer d ON d.[CustomerId]=s.[CustomerId] AND d.IsCurrent=1 JOIN work.CustomerVersion v ON v.CustomerId=s.CustomerId AND v.BatchId=@b;
IF EXISTS(SELECT 1 FROM clean.Customer s JOIN [$(MartDB)].dbo.DimCustomer d ON d.[CustomerId]=s.[CustomerId] AND d.IsCurrent=1 JOIN work.CustomerVersion v ON v.CustomerId=s.CustomerId AND v.BatchId=@b WHERE s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;
UPDATE d SET [CanonicalCustomerNumber]=s.[CanonicalCustomerNumber],[CustomerName]=s.[CustomerName],[TaxNumber]=s.[TaxNumber],[Phone]=s.[Phone],[Mobile]=s.[Mobile],[Contact]=s.[Contact],[Email]=s.[Email],Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.DimCustomer d JOIN clean.Customer s ON d.[CustomerId]=s.[CustomerId] WHERE d.Type1Hash<>s.Type1Hash;
UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.DimCustomer d JOIN clean.Customer s ON d.[CustomerId]=s.[CustomerId] JOIN work.CustomerVersion v ON v.CustomerId=s.CustomerId AND v.BatchId=@b WHERE d.IsCurrent=1;
INSERT [$(MartDB)].dbo.DimCustomer ([CustomerId],[SourceSystem],[CanonicalCustomerNumber],[CustomerName],[TaxNumber],[CustomerType],[Segment],[Address],[City],[PostalCode],[ZoneCode],[ZoneName],[CountryCode],[CountryName],[SellerCode],[PaymentTermDays],[Phone],[Mobile],[Contact],[Email],[ValidFrom],[ValidTo],[IsCurrent],[HistoryBasis],[SourceUpdatedAt],[Type1Hash],[Type2Hash],[LoadBatchId]) SELECT s.[CustomerId],s.[SourceSystem],s.[CanonicalCustomerNumber],s.[CustomerName],s.[TaxNumber],s.[CustomerType],s.[Segment],s.[Address],s.[City],s.[PostalCode],s.[ZoneCode],s.[ZoneName],s.[CountryCode],s.[CountryName],s.[SellerCode],s.[PaymentTermDays],s.[Phone],s.[Mobile],s.[Contact],s.[Email],s.[ValidFrom],s.[ValidTo],s.[IsCurrent],s.[HistoryBasis],s.[SourceUpdatedAt],s.[Type1Hash],s.[Type2Hash],s.[LoadBatchId] FROM clean.Customer s JOIN work.CustomerScdDecision route ON route.CustomerId=s.CustomerId AND route.BatchId=@b AND route.Decision IN ('NEW','VERSION');
IF EXISTS(SELECT 1 FROM clean.Supplier s WHERE (SELECT COUNT(*) FROM work.SupplierScdDecision v WHERE v.BatchId=@b AND v.SupplierId=s.SupplierId)<>1)
 THROW 51022,'Decisao SSIS ausente ou repetida em Supplier.',1;
UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.Supplier s JOIN [$(MartDB)].dbo.DimSupplier d ON d.[SupplierId]=s.[SupplierId] AND d.IsCurrent=1 JOIN work.SupplierVersion v ON v.BatchId=@b AND v.SupplierId=s.SupplierId;
IF EXISTS(SELECT 1 FROM clean.Supplier s JOIN [$(MartDB)].dbo.DimSupplier d ON d.[SupplierId]=s.[SupplierId] AND d.IsCurrent=1 JOIN work.SupplierVersion v ON v.BatchId=@b AND v.SupplierId=s.SupplierId WHERE s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;
UPDATE d SET [CanonicalSupplierNumber]=s.[CanonicalSupplierNumber],[SupplierName]=s.[SupplierName],[TaxNumber]=s.[TaxNumber],[Phone]=s.[Phone],[Mobile]=s.[Mobile],[Contact]=s.[Contact],[ContactPosition]=s.[ContactPosition],[Email]=s.[Email],Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.DimSupplier d JOIN clean.Supplier s ON d.[SupplierId]=s.[SupplierId] WHERE d.Type1Hash<>s.Type1Hash;
UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.DimSupplier d JOIN clean.Supplier s ON d.[SupplierId]=s.[SupplierId] JOIN work.SupplierVersion v ON v.BatchId=@b AND v.SupplierId=s.SupplierId WHERE d.IsCurrent=1;
INSERT [$(MartDB)].dbo.DimSupplier ([SupplierId],[SourceSystem],[CanonicalSupplierNumber],[SupplierName],[TaxNumber],[SupplierType],[Address],[City],[PostalCode],[ZoneCode],[ZoneName],[CountryCode],[CountryName],[Nationality],[PaymentTermDays],[Phone],[Mobile],[Contact],[ContactPosition],[Email],[ValidFrom],[ValidTo],[IsCurrent],[HistoryBasis],[SourceUpdatedAt],[Type1Hash],[Type2Hash],[LoadBatchId]) SELECT s.[SupplierId],s.[SourceSystem],s.[CanonicalSupplierNumber],s.[SupplierName],s.[TaxNumber],s.[SupplierType],s.[Address],s.[City],s.[PostalCode],s.[ZoneCode],s.[ZoneName],s.[CountryCode],s.[CountryName],s.[Nationality],s.[PaymentTermDays],s.[Phone],s.[Mobile],s.[Contact],s.[ContactPosition],s.[Email],s.[ValidFrom],s.[ValidTo],s.[IsCurrent],s.[HistoryBasis],s.[SourceUpdatedAt],s.[Type1Hash],s.[Type2Hash],s.[LoadBatchId] FROM clean.Supplier s JOIN work.SupplierScdDecision v ON v.BatchId=@b AND v.SupplierId=s.SupplierId AND v.Decision IN ('NEW','VERSION');
IF EXISTS(SELECT 1 FROM clean.Employee s WHERE (SELECT COUNT(*) FROM work.EmployeeScdDecision v WHERE v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.EmployeeNumber=s.EmployeeNumber)<>1)
 THROW 51022,'Decisao SSIS ausente ou repetida em Employee.',1;
UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.Employee s JOIN [$(MartDB)].dbo.DimEmployee d ON d.[SourceSystem]=s.[SourceSystem] AND d.[EmployeeNumber]=s.[EmployeeNumber] AND d.IsCurrent=1 JOIN work.EmployeeVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.EmployeeNumber=s.EmployeeNumber;
IF EXISTS(SELECT 1 FROM clean.Employee s JOIN [$(MartDB)].dbo.DimEmployee d ON d.[SourceSystem]=s.[SourceSystem] AND d.[EmployeeNumber]=s.[EmployeeNumber] AND d.IsCurrent=1 JOIN work.EmployeeVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.EmployeeNumber=s.EmployeeNumber WHERE s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;
UPDATE d SET [EmployeeCode]=s.[EmployeeCode],[EmployeeName]=s.[EmployeeName],[Email]=s.[Email],Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.DimEmployee d JOIN clean.Employee s ON d.[SourceSystem]=s.[SourceSystem] AND d.[EmployeeNumber]=s.[EmployeeNumber] WHERE d.Type1Hash<>s.Type1Hash;
UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.DimEmployee d JOIN clean.Employee s ON d.[SourceSystem]=s.[SourceSystem] AND d.[EmployeeNumber]=s.[EmployeeNumber] JOIN work.EmployeeVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.EmployeeNumber=s.EmployeeNumber WHERE d.IsCurrent=1;
INSERT [$(MartDB)].dbo.DimEmployee ([SourceSystem],[EmployeeNumber],[EmployeeCode],[EmployeeName],[EmployeeGroup],[Department],[Email],[ChiefNumber],[ValidFrom],[ValidTo],[IsCurrent],[HistoryBasis],[SourceUpdatedAt],[Type1Hash],[Type2Hash],[LoadBatchId]) SELECT s.[SourceSystem],s.[EmployeeNumber],s.[EmployeeCode],s.[EmployeeName],s.[EmployeeGroup],s.[Department],s.[Email],s.[ChiefNumber],s.[ValidFrom],s.[ValidTo],s.[IsCurrent],s.[HistoryBasis],s.[SourceUpdatedAt],s.[Type1Hash],s.[Type2Hash],s.[LoadBatchId] FROM clean.Employee s JOIN work.EmployeeScdDecision v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.EmployeeNumber=s.EmployeeNumber AND v.Decision IN ('NEW','VERSION');
IF EXISTS(SELECT 1 FROM clean.Product s WHERE (SELECT COUNT(*) FROM work.ProductScdDecision v WHERE v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.ProductReference=s.ProductReference)<>1)
 THROW 51022,'Decisao SSIS ausente ou repetida em Product.',1;
UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.Product s JOIN [$(MartDB)].dbo.DimProduct d ON d.[SourceSystem]=s.[SourceSystem] AND d.[ProductReference]=s.[ProductReference] AND d.IsCurrent=1 JOIN work.ProductVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.ProductReference=s.ProductReference;
IF EXISTS(SELECT 1 FROM clean.Product s JOIN [$(MartDB)].dbo.DimProduct d ON d.[SourceSystem]=s.[SourceSystem] AND d.[ProductReference]=s.[ProductReference] AND d.IsCurrent=1 JOIN work.ProductVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.ProductReference=s.ProductReference WHERE s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;
UPDATE d SET [ProductName]=s.[ProductName],Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.DimProduct d JOIN clean.Product s ON d.[SourceSystem]=s.[SourceSystem] AND d.[ProductReference]=s.[ProductReference] WHERE d.Type1Hash<>s.Type1Hash;
UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.DimProduct d JOIN clean.Product s ON d.[SourceSystem]=s.[SourceSystem] AND d.[ProductReference]=s.[ProductReference] JOIN work.ProductVersion v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.ProductReference=s.ProductReference WHERE d.IsCurrent=1;
INSERT [$(MartDB)].dbo.DimProduct ([SourceSystem],[ProductReference],[ProductName],[FamilyReference],[FamilyName],[FamilyClassification],[CategoryCode],[CategoryName],[ProductClassification],[CurrentVatRate],[ValidFrom],[ValidTo],[IsCurrent],[HistoryBasis],[SourceUpdatedAt],[Type1Hash],[Type2Hash],[LoadBatchId]) SELECT s.[SourceSystem],s.[ProductReference],s.[ProductName],s.[FamilyReference],s.[FamilyName],s.[FamilyClassification],s.[CategoryCode],s.[CategoryName],s.[ProductClassification],s.[CurrentVatRate],s.[ValidFrom],s.[ValidTo],s.[IsCurrent],s.[HistoryBasis],s.[SourceUpdatedAt],s.[Type1Hash],s.[Type2Hash],s.[LoadBatchId] FROM clean.Product s JOIN work.ProductScdDecision v ON v.BatchId=@b AND v.SourceSystem=s.SourceSystem AND v.ProductReference=s.ProductReference AND v.Decision IN ('NEW','VERSION');
IF EXISTS(SELECT 1 FROM clean.Branch s WHERE (SELECT COUNT(*) FROM work.BranchScdDecision v WHERE v.BatchId=@b AND v.BranchCode=s.BranchCode)<>1)
 THROW 51022,'Decisao SSIS ausente ou repetida em Branch.',1;
UPDATE s SET ValidFrom=CASE WHEN s.SourceUpdatedAt>d.SourceUpdatedAt THEN s.SourceUpdatedAt ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END,HistoryBasis='OBSERVED' FROM clean.Branch s JOIN [$(MartDB)].dbo.DimBranch d ON d.[BranchCode]=s.[BranchCode] AND d.IsCurrent=1 JOIN work.BranchVersion v ON v.BatchId=@b AND v.BranchCode=s.BranchCode;
IF EXISTS(SELECT 1 FROM clean.Branch s JOIN [$(MartDB)].dbo.DimBranch d ON d.[BranchCode]=s.[BranchCode] AND d.IsCurrent=1 JOIN work.BranchVersion v ON v.BatchId=@b AND v.BranchCode=s.BranchCode WHERE s.ValidFrom<=d.ValidFrom) THROW 51010,'Alteracao SCD retroativa ou intervalo invalido.',1;
UPDATE d SET [BranchName]=s.[BranchName],Type1Hash=s.Type1Hash,LoadBatchId=@b FROM [$(MartDB)].dbo.DimBranch d JOIN clean.Branch s ON d.[BranchCode]=s.[BranchCode] WHERE d.Type1Hash<>s.Type1Hash;
UPDATE d SET ValidTo=s.ValidFrom,IsCurrent=0,LoadBatchId=@b FROM [$(MartDB)].dbo.DimBranch d JOIN clean.Branch s ON d.[BranchCode]=s.[BranchCode] JOIN work.BranchVersion v ON v.BatchId=@b AND v.BranchCode=s.BranchCode WHERE d.IsCurrent=1;
INSERT [$(MartDB)].dbo.DimBranch ([BranchCode],[BranchName],[City],[CountryCode],[CountryName],[ValidFrom],[ValidTo],[IsCurrent],[HistoryBasis],[SourceUpdatedAt],[Type1Hash],[Type2Hash],[LoadBatchId]) SELECT s.[BranchCode],s.[BranchName],s.[City],s.[CountryCode],s.[CountryName],s.[ValidFrom],s.[ValidTo],s.[IsCurrent],s.[HistoryBasis],s.[SourceUpdatedAt],s.[Type1Hash],s.[Type2Hash],s.[LoadBatchId] FROM clean.Branch s JOIN work.BranchScdDecision v ON v.BatchId=@b AND v.BranchCode=s.BranchCode AND v.Decision IN ('NEW','VERSION');

-- Link the version of the chief known at the beginning of the employee version.
UPDATE e SET ChiefEmployeeKey=c.EmployeeKey
FROM [$(MartDB)].dbo.DimEmployee e
JOIN [$(MartDB)].dbo.DimEmployee c ON c.SourceSystem=e.SourceSystem AND c.EmployeeNumber=e.ChiefNumber
 AND e.ValidFrom>=c.ValidFrom AND e.ValidFrom<c.ValidTo AND e.EmployeeKey<>c.EmployeeKey
WHERE e.ChiefEmployeeKey IS NULL;
UPDATE h SET ValidTo=CASE WHEN p.last_update_date>CONVERT(date,h.ValidFrom) THEN CONVERT(datetime2(7),p.last_update_date) ELSE (SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b) END FROM clean.ProductSupplierHistory h JOIN raw.CurrentProduct p ON RTRIM(p.reference)=h.ProductReference JOIN match.PartyMap m ON m.SourceSystem=@ss AND m.PartyType='S' AND m.SourceNumber=p.supplyer WHERE h.ValidTo='99991231' AND h.SupplierId<>m.PartyId;
INSERT clean.ProductSupplierHistory SELECT @ss,RTRIM(p.reference),CASE WHEN EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) THEN (SELECT MAX(ValidTo) FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) ELSE CONVERT(datetime2(7),'19000101') END,'99991231',m.PartyId,CASE WHEN EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference)) THEN 'OBSERVED' ELSE 'INITIAL_SNAPSHOT' END,@b
FROM raw.CurrentProduct p JOIN clean.Product cp ON cp.SourceSystem=@ss AND cp.ProductReference=RTRIM(p.reference) JOIN match.PartyMap m ON m.SourceSystem=@ss AND m.PartyType='S' AND m.SourceNumber=p.supplyer JOIN clean.Supplier s ON s.SupplierId=m.PartyId WHERE NOT EXISTS(SELECT 1 FROM clean.ProductSupplierHistory h WHERE h.SourceSystem=@ss AND h.ProductReference=RTRIM(p.reference) AND h.ValidTo='99991231');
COMMIT;
END;
GO

CREATE OR ALTER PROCEDURE etl.CalendarCurrency AS
BEGIN
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @b bigint=etl.ActiveBatch();
BEGIN TRAN;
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
COMMIT;
END;
GO
