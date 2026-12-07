USE master;
GO
IF DB_ID(N'$(StageDB)') IS NULL CREATE DATABASE [$(StageDB)];
IF DB_ID(N'$(MartDB)') IS NULL CREATE DATABASE [$(MartDB)];
GO
USE [$(StageDB)];
GO
IF SCHEMA_ID('raw') IS NULL EXEC('CREATE SCHEMA raw');
GO
IF SCHEMA_ID('clean') IS NULL EXEC('CREATE SCHEMA clean');
GO
IF SCHEMA_ID('work') IS NULL EXEC('CREATE SCHEMA work');
GO
IF SCHEMA_ID('dq') IS NULL EXEC('CREATE SCHEMA dq');
GO
IF SCHEMA_ID('match') IS NULL EXEC('CREATE SCHEMA match');
GO
IF SCHEMA_ID('ref') IS NULL EXEC('CREATE SCHEMA ref');
GO
IF SCHEMA_ID('etl') IS NULL EXEC('CREATE SCHEMA etl');
GO
IF OBJECT_ID(N'etl.Batch',N'U') IS NULL CREATE TABLE etl.Batch(
 [BatchId] bigint IDENTITY(1,1) NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [StartedAt] datetime2(7) NOT NULL,
 [FinishedAt] datetime2(7) NULL,
 [SourceCutoff] datetime2(7) NOT NULL,
 [Status] varchar(20) NOT NULL,
 [RuleVersion] varchar(20) NOT NULL,
 [ConfigHash] binary(32) NOT NULL,
 [ErrorMessage] nvarchar(2000) NULL,
 PRIMARY KEY (BatchId)
);
GO
IF OBJECT_ID(N'etl.Watermark',N'U') IS NULL CREATE TABLE etl.Watermark(
 [SourceSystem] smallint NOT NULL,
 [EntityName] sysname NOT NULL,
 [LastSuccessTS] datetime2(7) NOT NULL,
 [LastBatchId] bigint NOT NULL,
 PRIMARY KEY (SourceSystem,EntityName)
);
GO
IF OBJECT_ID(N'etl.EntityResult',N'U') IS NULL CREATE TABLE etl.EntityResult(
 [BatchId] bigint NOT NULL,
 [EntityName] sysname NOT NULL,
 [ExtractedCount] bigint NOT NULL,
 [AcceptedCount] bigint NOT NULL,
 [RejectedCount] bigint NOT NULL,
 [InsertedCount] bigint NOT NULL,
 [UpdatedCount] bigint NOT NULL,
 [BusinessTotal] decimal(38,6) NULL,
 PRIMARY KEY (BatchId,EntityName)
);
GO
IF OBJECT_ID(N'dq.[Rule]',N'U') IS NULL CREATE TABLE dq.[Rule](
 [RuleCode] varchar(30) NOT NULL,
 [RuleVersion] varchar(20) NOT NULL,
 [Description] nvarchar(500) NOT NULL,
 [Action] varchar(20) NOT NULL,
 [IsActive] bit NOT NULL,
 PRIMARY KEY (RuleCode)
);
GO
IF OBJECT_ID(N'dq.Reject',N'U') IS NULL CREATE TABLE dq.Reject(
 [RejectId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [EntityName] sysname NOT NULL,
 [SourceKey] nvarchar(100) NOT NULL,
 [RawRowId] bigint NOT NULL,
 [RuleCode] varchar(30) NOT NULL,
 [RuleVersion] varchar(20) NOT NULL,
 [ColumnName] sysname NULL,
 [ObservedValue] nvarchar(2000) NULL,
 [RejectedAt] datetime2(7) NOT NULL,
 PRIMARY KEY (RejectId)
);
GO
IF OBJECT_ID(N'dq.InvoiceDecision',N'U') IS NULL CREATE TABLE dq.InvoiceDecision(
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [Decision] varchar(15) NOT NULL,
 [ReasonCode] varchar(30) NOT NULL,
 [ExpectedLines] int NOT NULL,
 [ValidatedLines] int NOT NULL,
 PRIMARY KEY (BatchId,SourceSystem,InvoiceId)
);
GO
IF OBJECT_ID(N'dq.AllocationLedger',N'U') IS NULL CREATE TABLE dq.AllocationLedger(
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [InvoiceLineId] varchar(25) NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [NetOriginal] decimal(28,6) NOT NULL,
 [VatOriginal] decimal(28,6) NULL,
 [ShippingOriginal] decimal(28,6) NULL,
 [NetEUR] decimal(28,6) NULL,
 [VatEUR] decimal(28,6) NULL,
 [ShippingEUR] decimal(28,6) NULL,
 [Decision] varchar(15) NOT NULL,
 PRIMARY KEY (BatchId,SourceSystem,InvoiceLineId)
);
GO
IF OBJECT_ID(N'match.PartyEntity',N'U') IS NULL CREATE TABLE match.PartyEntity(
 [PartyId] bigint IDENTITY(1,1) NOT NULL,
 [PartyType] char(1) NOT NULL,
 [CanonicalSourceNumber] bigint NOT NULL,
 [CreatedBatchId] bigint NOT NULL,
 PRIMARY KEY (PartyId)
);
GO
IF OBJECT_ID(N'match.PartyMap',N'U') IS NULL CREATE TABLE match.PartyMap(
 [SourceSystem] smallint NOT NULL,
 [PartyType] char(1) NOT NULL,
 [SourceNumber] bigint NOT NULL,
 [PartyId] bigint NOT NULL,
 [MatchRule] varchar(30) NOT NULL,
 [Score] decimal(5,4) NULL,
 [RuleVersion] varchar(20) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY (SourceSystem,PartyType,SourceNumber)
);
GO
IF OBJECT_ID(N'match.Candidate',N'U') IS NULL CREATE TABLE match.Candidate(
 [BatchId] bigint NOT NULL,
 [PartyType] char(1) NOT NULL,
 [LeftNumber] bigint NOT NULL,
 [RightNumber] bigint NOT NULL,
 [NameScore] decimal(5,4) NOT NULL,
 [AddressScore] decimal(5,4) NOT NULL,
 [Evidence] nvarchar(1000) NOT NULL,
 [Decision] varchar(20) NOT NULL,
 PRIMARY KEY (BatchId,PartyType,LeftNumber,RightNumber)
);
GO
IF OBJECT_ID(N'clean.ProductSupplierHistory',N'U') IS NULL CREATE TABLE clean.ProductSupplierHistory(
 [SourceSystem] smallint NOT NULL,
 [ProductReference] nvarchar(18) NOT NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [SupplierId] bigint NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY (SourceSystem,ProductReference,ValidFrom)
);
GO
IF OBJECT_ID(N'work.AffectedInvoice',N'U') IS NULL CREATE TABLE work.AffectedInvoice(
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [Reason] varchar(30) NOT NULL,
 PRIMARY KEY (BatchId,SourceSystem,InvoiceId)
);
GO
IF OBJECT_ID(N'ref.CurrencyAlias',N'U') IS NULL CREATE TABLE ref.CurrencyAlias(
 [SourceValue] nvarchar(20) NOT NULL,
 [CurrencyCode] char(3) NOT NULL,
 [CurrencyName] nvarchar(40) NOT NULL,
 [MinorUnits] tinyint NOT NULL,
 PRIMARY KEY (SourceValue)
);
GO
IF OBJECT_ID(N'ref.ExchangeRate',N'U') IS NULL CREATE TABLE ref.ExchangeRate(
 [RateId] bigint IDENTITY(1,1) NOT NULL,
 [RateDate] date NOT NULL,
 [CurrencyCode] char(3) NOT NULL,
 [TargetCurrency] char(3) NOT NULL,
 [EURPerUnit] decimal(19,10) NOT NULL,
 [Provider] nvarchar(60) NOT NULL,
 [RateVersion] varchar(20) NOT NULL,
 [ImportedAt] datetime2(7) NOT NULL,
 PRIMARY KEY (RateId)
);
GO
IF OBJECT_ID(N'ref.Country',N'U') IS NULL CREATE TABLE ref.Country(
 [CountryCode] char(2) NOT NULL,
 [CountryName] nvarchar(60) NOT NULL,
 PRIMARY KEY (CountryCode)
);
GO
IF OBJECT_ID(N'ref.PartyCountry',N'U') IS NULL CREATE TABLE ref.PartyCountry(
 [SourceSystem] smallint NOT NULL,
 [PartyType] char(1) NOT NULL,
 [SourceNumber] bigint NOT NULL,
 [CountryCode] char(2) NOT NULL,
 [Basis] nvarchar(100) NOT NULL,
 [ConfigVersion] varchar(20) NOT NULL,
 PRIMARY KEY (SourceSystem,PartyType,SourceNumber)
);
GO
IF OBJECT_ID(N'ref.SourceBranchMap',N'U') IS NULL CREATE TABLE ref.SourceBranchMap(
 [SourceSystem] smallint NOT NULL,
 [SourceBranchCode] nvarchar(20) NOT NULL,
 [BranchCode] nvarchar(20) NOT NULL,
 [BranchName] nvarchar(60) NOT NULL,
 [City] nvarchar(43) NOT NULL,
 [CountryCode] char(2) NOT NULL,
 [ConfigUpdatedAt] datetime2(7) NOT NULL,
 PRIMARY KEY (SourceSystem,SourceBranchCode)
);
GO
IF OBJECT_ID(N'ref.SpecialParty',N'U') IS NULL CREATE TABLE ref.SpecialParty(
 [SourceSystem] smallint NOT NULL,
 [PartyType] char(1) NOT NULL,
 [SourceNumber] bigint NOT NULL,
 [Reason] nvarchar(100) NOT NULL,
 [AllowMissingTax] bit NOT NULL,
 [AllowMissingGeography] bit NOT NULL,
 PRIMARY KEY (SourceSystem,PartyType,SourceNumber)
);
GO
IF OBJECT_ID(N'ref.RuleConfig',N'U') IS NULL CREATE TABLE ref.RuleConfig(
 [RuleCode] varchar(30) NOT NULL,
 [ConfigVersion] varchar(20) NOT NULL,
 [ConfigJSON] nvarchar(max) NOT NULL,
 [ConfigUpdatedAt] datetime2(7) NOT NULL,
 PRIMARY KEY (RuleCode,ConfigVersion)
);
GO
IF OBJECT_ID(N'dq.Warning',N'U') IS NULL CREATE TABLE dq.Warning(
 [WarningId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [EntityName] sysname NOT NULL,
 [SourceKey] nvarchar(100) NOT NULL,
 [RawRowId] bigint NOT NULL,
 [RuleCode] varchar(30) NOT NULL,
 [RuleVersion] varchar(20) NOT NULL,
 [ColumnName] sysname NULL,
 [ObservedValue] nvarchar(2000) NULL,
 [RecordedAt] datetime2(7) NOT NULL,
 PRIMARY KEY (WarningId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RateDateCurrency') CREATE UNIQUE INDEX UX_RateDateCurrency ON ref.ExchangeRate(CurrencyCode,RateVersion,RateDate,TargetCurrency);
GO
IF OBJECT_ID('etl.Settings','U') IS NULL CREATE TABLE etl.Settings(Id int PRIMARY KEY CHECK(Id=1),Config nvarchar(max) NOT NULL CHECK(ISJSON(Config)=1));
IF OBJECT_ID('etl.Profile','U') IS NULL CREATE TABLE etl.Profile(BatchId bigint NOT NULL,EntityName sysname NOT NULL,[RowCount] bigint NOT NULL,RejectedRows bigint NOT NULL,PRIMARY KEY(BatchId,EntityName));
GO
IF OBJECT_ID('etl.ActiveBatch') IS NULL EXEC('CREATE FUNCTION etl.ActiveBatch() RETURNS bigint AS BEGIN RETURN (SELECT MAX(BatchId) FROM etl.Batch WHERE Status=''RUNNING''); END;');
GO
IF OBJECT_ID(N'raw.Customer',N'U') IS NULL CREATE TABLE raw.Customer(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [number] numeric(10,0) NULL,
 [name] varchar(55) NULL,
 [taxpayer_number] varchar(20) NULL,
 [phone] varchar(60) NULL,
 [mobile] varchar(45) NULL,
 [contact] varchar(30) NULL,
 [email] varchar(45) NULL,
 [address] varchar(55) NULL,
 [clity] varchar(43) NULL,
 [zip_code] varchar(45) NULL,
 [zone] numeric(5,0) NULL,
 [type] varchar(20) NULL,
 [seller] numeric(4,0) NULL,
 [days_pay_invoices] numeric(3,0) NULL,
 [BBAN] varchar(28) NULL,
 [segment] varchar(25) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Customer_Batch') ALTER TABLE raw.Customer ADD CONSTRAINT DF_raw_Customer_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Customer_System') ALTER TABLE raw.Customer ADD CONSTRAINT DF_raw_Customer_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Customer_Time') ALTER TABLE raw.Customer ADD CONSTRAINT DF_raw_Customer_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Customer_Key') CREATE INDEX IX_raw_Customer_Key ON raw.Customer(SourceSystem,[number],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentCustomer AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[number],[name],[taxpayer_number],[phone],[mobile],[contact],[email],[address],[clity],[zip_code],[zone],[type],[seller],[days_pay_invoices],[BBAN],[segment],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[number] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Customer) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Product',N'U') IS NULL CREATE TABLE raw.Product(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [reference] char(18) NULL,
 [designation] char(60) NULL,
 [family] varchar(18) NULL,
 [stock] numeric(13,3) NULL,
 [current_sell_price] numeric(19,6) NULL,
 [supplyer] numeric(10,0) NULL,
 [minimum_stock] numeric(13,3) NULL,
 [category] int NULL,
 [classification] varchar(20) NULL,
 [last_cost_price] numeric(19,6) NULL,
 [vat_rate] numeric(2,0) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Product_Batch') ALTER TABLE raw.Product ADD CONSTRAINT DF_raw_Product_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Product_System') ALTER TABLE raw.Product ADD CONSTRAINT DF_raw_Product_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Product_Time') ALTER TABLE raw.Product ADD CONSTRAINT DF_raw_Product_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Product_Key') CREATE INDEX IX_raw_Product_Key ON raw.Product(SourceSystem,[reference],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentProduct AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[reference],[designation],[family],[stock],[current_sell_price],[supplyer],[minimum_stock],[category],[classification],[last_cost_price],[vat_rate],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[reference] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Product) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Supplier',N'U') IS NULL CREATE TABLE raw.Supplier(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [number] numeric(10,0) NULL,
 [name] varchar(55) NULL,
 [phone] varchar(60) NULL,
 [contact] varchar(30) NULL,
 [address] varchar(55) NULL,
 [city] varchar(43) NULL,
 [zip_code] varchar(45) NULL,
 [taxpayer_number] varchar(20) NULL,
 [zone] numeric(5,0) NULL,
 [type] varchar(20) NULL,
 [days_pay_invoices] numeric(3,0) NULL,
 [contact_position] varchar(15) NULL,
 [email] varchar(45) NULL,
 [nationality] varchar(20) NULL,
 [mobile] varchar(45) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Supplier_Batch') ALTER TABLE raw.Supplier ADD CONSTRAINT DF_raw_Supplier_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Supplier_System') ALTER TABLE raw.Supplier ADD CONSTRAINT DF_raw_Supplier_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Supplier_Time') ALTER TABLE raw.Supplier ADD CONSTRAINT DF_raw_Supplier_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Supplier_Key') CREATE INDEX IX_raw_Supplier_Key ON raw.Supplier(SourceSystem,[number],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentSupplier AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[number],[name],[phone],[contact],[address],[city],[zip_code],[taxpayer_number],[zone],[type],[days_pay_invoices],[contact_position],[email],[nationality],[mobile],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[number] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Supplier) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Employee',N'U') IS NULL CREATE TABLE raw.Employee(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [number] numeric(6,0) NULL,
 [code] varchar(20) NULL,
 [name] varchar(30) NULL,
 [group] varchar(20) NULL,
 [departament] varchar(20) NULL,
 [email] varchar(100) NULL,
 [chief] numeric(6,0) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Employee_Batch') ALTER TABLE raw.Employee ADD CONSTRAINT DF_raw_Employee_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Employee_System') ALTER TABLE raw.Employee ADD CONSTRAINT DF_raw_Employee_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Employee_Time') ALTER TABLE raw.Employee ADD CONSTRAINT DF_raw_Employee_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Employee_Key') CREATE INDEX IX_raw_Employee_Key ON raw.Employee(SourceSystem,[number],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentEmployee AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[number],[code],[name],[group],[departament],[email],[chief],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[number] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Employee) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Family',N'U') IS NULL CREATE TABLE raw.Family(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [reference] varchar(18) NULL,
 [name] varchar(60) NULL,
 [classification] varchar(20) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Family_Batch') ALTER TABLE raw.Family ADD CONSTRAINT DF_raw_Family_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Family_System') ALTER TABLE raw.Family ADD CONSTRAINT DF_raw_Family_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Family_Time') ALTER TABLE raw.Family ADD CONSTRAINT DF_raw_Family_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Family_Key') CREATE INDEX IX_raw_Family_Key ON raw.Family(SourceSystem,[reference],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentFamily AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[reference],[name],[classification],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[reference] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Family) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Category',N'U') IS NULL CREATE TABLE raw.Category(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [Code] int NULL,
 [Category] varchar(35) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Category_Batch') ALTER TABLE raw.Category ADD CONSTRAINT DF_raw_Category_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Category_System') ALTER TABLE raw.Category ADD CONSTRAINT DF_raw_Category_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Category_Time') ALTER TABLE raw.Category ADD CONSTRAINT DF_raw_Category_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Category_Key') CREATE INDEX IX_raw_Category_Key ON raw.Category(SourceSystem,[Code],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentCategory AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[Code],[Category] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[Code] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Category) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Zone',N'U') IS NULL CREATE TABLE raw.Zone(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [code] numeric(5,0) NULL,
 [zone] varchar(50) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Zone_Batch') ALTER TABLE raw.Zone ADD CONSTRAINT DF_raw_Zone_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Zone_System') ALTER TABLE raw.Zone ADD CONSTRAINT DF_raw_Zone_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Zone_Time') ALTER TABLE raw.Zone ADD CONSTRAINT DF_raw_Zone_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Zone_Key') CREATE INDEX IX_raw_Zone_Key ON raw.Zone(SourceSystem,[code],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentZone AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[code],[zone] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[code] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Zone) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.Invoice',N'U') IS NULL CREATE TABLE raw.Invoice(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [invoice_stamp_id] char(25) NULL,
 [invoice_date] date NULL,
 [customer] numeric(10,0) NULL,
 [employee] numeric(6,0) NULL,
 [payment_date] date NULL,
 [currency] varchar(11) NULL,
 [products_total] numeric(19,6) NULL,
 [shipping_cost] numeric(19,6) NULL,
 [total_for_vat] numeric(19,6) NULL,
 [vat_value] numeric(19,6) NULL,
 [final_total] numeric(19,6) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Invoice_Batch') ALTER TABLE raw.Invoice ADD CONSTRAINT DF_raw_Invoice_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Invoice_System') ALTER TABLE raw.Invoice ADD CONSTRAINT DF_raw_Invoice_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_Invoice_Time') ALTER TABLE raw.Invoice ADD CONSTRAINT DF_raw_Invoice_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_Invoice_Key') CREATE INDEX IX_raw_Invoice_Key ON raw.Invoice(SourceSystem,[invoice_stamp_id],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentInvoice AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[invoice_stamp_id],[invoice_date],[customer],[employee],[payment_date],[currency],[products_total],[shipping_cost],[total_for_vat],[vat_value],[final_total],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[invoice_stamp_id] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.Invoice) r WHERE rn=1;
GO
IF OBJECT_ID(N'raw.InvoiceLine',N'U') IS NULL CREATE TABLE raw.InvoiceLine(
 [RawRowId] bigint IDENTITY(1,1) NOT NULL,
 [BatchId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ExtractedAt] datetime2(7) NOT NULL,
 [SourceHash] binary(32) NULL,
 [invoice_line_stamp_id] char(25) NULL,
 [invoice_stamp_id] char(25) NULL,
 [product] char(18) NULL,
 [quantity] numeric(14,4) NULL,
 [unit_price] numeric(19,6) NULL,
 [line_total] numeric(19,6) NULL,
 [line_vat] numeric(19,6) NULL,
 [create_date] date NULL,
 [create_time] time(7) NULL,
 [last_update_date] date NULL,
 [last_update_time] time(7) NULL,
 PRIMARY KEY(RawRowId)
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_InvoiceLine_Batch') ALTER TABLE raw.InvoiceLine ADD CONSTRAINT DF_raw_InvoiceLine_Batch DEFAULT(etl.ActiveBatch()) FOR BatchId;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_InvoiceLine_System') ALTER TABLE raw.InvoiceLine ADD CONSTRAINT DF_raw_InvoiceLine_System DEFAULT($(SourceSystem)) FOR SourceSystem;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints WHERE name='DF_raw_InvoiceLine_Time') ALTER TABLE raw.InvoiceLine ADD CONSTRAINT DF_raw_InvoiceLine_Time DEFAULT(SYSUTCDATETIME()) FOR ExtractedAt;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_raw_InvoiceLine_Key') CREATE INDEX IX_raw_InvoiceLine_Key ON raw.InvoiceLine(SourceSystem,[invoice_line_stamp_id],BatchId DESC,RawRowId DESC);
GO
CREATE OR ALTER VIEW raw.CurrentInvoiceLine AS SELECT [RawRowId],[BatchId],[SourceSystem],[ExtractedAt],[SourceHash],[invoice_line_stamp_id],[invoice_stamp_id],[product],[quantity],[unit_price],[line_total],[line_vat],[create_date],[create_time],[last_update_date],[last_update_time] FROM (SELECT *,ROW_NUMBER() OVER(PARTITION BY SourceSystem,[invoice_line_stamp_id] ORDER BY BatchId DESC,RawRowId DESC) AS rn FROM raw.InvoiceLine) r WHERE rn=1;
GO
IF OBJECT_ID(N'clean.Customer',N'U') IS NULL CREATE TABLE clean.Customer(
 [RawRowId] bigint NULL,
 [CustomerId] bigint NULL,
 [SourceSystem] smallint NULL,
 [CanonicalCustomerNumber] bigint NULL,
 [CustomerName] nvarchar(55) NULL,
 [TaxNumber] nvarchar(20) NULL,
 [CustomerType] nvarchar(20) NULL,
 [Segment] nvarchar(25) NULL,
 [Address] nvarchar(55) NULL,
 [City] nvarchar(43) NULL,
 [PostalCode] nvarchar(45) NULL,
 [ZoneCode] int NULL,
 [ZoneName] nvarchar(50) NULL,
 [CountryCode] char(2) NULL,
 [CountryName] nvarchar(60) NULL,
 [SellerCode] smallint NULL,
 [PaymentTermDays] smallint NULL,
 [Phone] nvarchar(60) NULL,
 [Mobile] nvarchar(45) NULL,
 [Contact] nvarchar(30) NULL,
 [Email] nvarchar(45) NULL,
 [ValidFrom] datetime2(7) NULL,
 [ValidTo] datetime2(7) NULL,
 [IsCurrent] bit NULL,
 [HistoryBasis] varchar(20) NULL,
 [SourceUpdatedAt] datetime2(7) NULL,
 [Type1Hash] binary(32) NULL,
 [Type2Hash] binary(32) NULL,
 [LoadBatchId] bigint NULL
);
GO
IF OBJECT_ID(N'clean.Supplier',N'U') IS NULL CREATE TABLE clean.Supplier(
 [RawRowId] bigint NULL,
 [SupplierId] bigint NULL,
 [SourceSystem] smallint NULL,
 [CanonicalSupplierNumber] bigint NULL,
 [SupplierName] nvarchar(55) NULL,
 [TaxNumber] nvarchar(20) NULL,
 [SupplierType] nvarchar(20) NULL,
 [Address] nvarchar(55) NULL,
 [City] nvarchar(43) NULL,
 [PostalCode] nvarchar(45) NULL,
 [ZoneCode] int NULL,
 [ZoneName] nvarchar(50) NULL,
 [CountryCode] char(2) NULL,
 [CountryName] nvarchar(60) NULL,
 [Nationality] nvarchar(20) NULL,
 [PaymentTermDays] smallint NULL,
 [Phone] nvarchar(60) NULL,
 [Mobile] nvarchar(45) NULL,
 [Contact] nvarchar(30) NULL,
 [ContactPosition] nvarchar(15) NULL,
 [Email] nvarchar(45) NULL,
 [ValidFrom] datetime2(7) NULL,
 [ValidTo] datetime2(7) NULL,
 [IsCurrent] bit NULL,
 [HistoryBasis] varchar(20) NULL,
 [SourceUpdatedAt] datetime2(7) NULL,
 [Type1Hash] binary(32) NULL,
 [Type2Hash] binary(32) NULL,
 [LoadBatchId] bigint NULL
);
GO
IF OBJECT_ID(N'clean.Employee',N'U') IS NULL CREATE TABLE clean.Employee(
 [RawRowId] bigint NULL,
 [SourceSystem] smallint NULL,
 [EmployeeNumber] int NULL,
 [EmployeeCode] nvarchar(20) NULL,
 [EmployeeName] nvarchar(30) NULL,
 [EmployeeGroup] nvarchar(20) NULL,
 [Department] nvarchar(20) NULL,
 [Email] nvarchar(100) NULL,
 [ChiefNumber] int NULL,
 [ValidFrom] datetime2(7) NULL,
 [ValidTo] datetime2(7) NULL,
 [IsCurrent] bit NULL,
 [HistoryBasis] varchar(20) NULL,
 [SourceUpdatedAt] datetime2(7) NULL,
 [Type1Hash] binary(32) NULL,
 [Type2Hash] binary(32) NULL,
 [LoadBatchId] bigint NULL
);
GO
IF OBJECT_ID(N'clean.Product',N'U') IS NULL CREATE TABLE clean.Product(
 [RawRowId] bigint NULL,
 [SourceSystem] smallint NULL,
 [ProductReference] nvarchar(18) NULL,
 [ProductName] nvarchar(60) NULL,
 [FamilyReference] nvarchar(18) NULL,
 [FamilyName] nvarchar(60) NULL,
 [FamilyClassification] nvarchar(20) NULL,
 [CategoryCode] int NULL,
 [CategoryName] nvarchar(35) NULL,
 [ProductClassification] nvarchar(20) NULL,
 [CurrentVatRate] decimal(5,2) NULL,
 [ValidFrom] datetime2(7) NULL,
 [ValidTo] datetime2(7) NULL,
 [IsCurrent] bit NULL,
 [HistoryBasis] varchar(20) NULL,
 [SourceUpdatedAt] datetime2(7) NULL,
 [Type1Hash] binary(32) NULL,
 [Type2Hash] binary(32) NULL,
 [LoadBatchId] bigint NULL
);
GO
IF OBJECT_ID(N'clean.Branch',N'U') IS NULL CREATE TABLE clean.Branch(
 [RawRowId] bigint NULL,
 [BranchCode] nvarchar(20) NULL,
 [BranchName] nvarchar(60) NULL,
 [City] nvarchar(43) NULL,
 [CountryCode] char(2) NULL,
 [CountryName] nvarchar(60) NULL,
 [ValidFrom] datetime2(7) NULL,
 [ValidTo] datetime2(7) NULL,
 [IsCurrent] bit NULL,
 [HistoryBasis] varchar(20) NULL,
 [SourceUpdatedAt] datetime2(7) NULL,
 [Type1Hash] binary(32) NULL,
 [Type2Hash] binary(32) NULL,
 [LoadBatchId] bigint NULL
);
GO
IF OBJECT_ID(N'work.SalesReady',N'U') IS NULL CREATE TABLE work.SalesReady(
 [SourceSystem] smallint NOT NULL,
 [InvoiceLineId] varchar(25) NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [InvoiceDateKey] int NOT NULL,
 [PaymentDateKey] int NOT NULL,
 [CustomerKey] int NOT NULL,
 [ProductKey] int NOT NULL,
 [SupplierKey] int NOT NULL,
 [EmployeeKey] int NOT NULL,
 [CurrencyKey] smallint NOT NULL,
 [BranchKey] int NOT NULL,
 [FxRateDateKey] int NOT NULL,
 [FxRateId] bigint NOT NULL,
 [EURPerUnit] decimal(19,10) NOT NULL,
 [Quantity] decimal(18,4) NOT NULL,
 [UnitPriceOriginal] decimal(28,6) NOT NULL,
 [UnitPriceEUR] decimal(28,6) NOT NULL,
 [NetAmountOriginal] decimal(28,6) NOT NULL,
 [VatAmountOriginal] decimal(28,6) NOT NULL,
 [ShippingAmountOriginal] decimal(28,6) NOT NULL,
 [NetAmountEUR] decimal(28,6) NOT NULL,
 [VatAmountEUR] decimal(28,6) NOT NULL,
 [ShippingAmountEUR] decimal(28,6) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 [RecordHash] binary(32) NOT NULL,
 [GrossAmountOriginal] decimal(28,6) NOT NULL,
 [AmountBeforeVatOriginal] decimal(28,6) NOT NULL,
 [TotalAmountOriginal] decimal(28,6) NOT NULL,
 [GrossAmountEUR] decimal(28,6) NOT NULL,
 [AmountBeforeVatEUR] decimal(28,6) NOT NULL,
 [TotalAmountEUR] decimal(28,6) NOT NULL,
 PRIMARY KEY(SourceSystem,InvoiceLineId)
);
GO
USE [$(MartDB)];
GO
IF OBJECT_ID(N'dbo.DimCustomer',N'U') IS NULL CREATE TABLE dbo.DimCustomer(
 [CustomerKey] int IDENTITY(1,1) NOT NULL,
 [CustomerId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [CanonicalCustomerNumber] bigint NOT NULL,
 [CustomerName] nvarchar(55) NOT NULL,
 [TaxNumber] nvarchar(20) NULL,
 [CustomerType] nvarchar(20) NOT NULL,
 [Segment] nvarchar(25) NOT NULL,
 [Address] nvarchar(55) NULL,
 [City] nvarchar(43) NULL,
 [PostalCode] nvarchar(45) NULL,
 [ZoneCode] int NULL,
 [ZoneName] nvarchar(50) NULL,
 [CountryCode] char(2) NULL,
 [CountryName] nvarchar(60) NULL,
 [SellerCode] smallint NOT NULL,
 [PaymentTermDays] smallint NOT NULL,
 [Phone] nvarchar(60) NULL,
 [Mobile] nvarchar(45) NULL,
 [Contact] nvarchar(30) NULL,
 [Email] nvarchar(45) NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [IsCurrent] bit NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [Type1Hash] binary(32) NOT NULL,
 [Type2Hash] binary(32) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([CustomerKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimCustomer_Current') CREATE UNIQUE INDEX UX_DimCustomer_Current ON dbo.DimCustomer(CustomerId) WHERE IsCurrent=1;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimCustomer_Version') CREATE UNIQUE INDEX UX_DimCustomer_Version ON dbo.DimCustomer(CustomerId,ValidFrom);
GO
IF OBJECT_ID(N'dbo.DimProduct',N'U') IS NULL CREATE TABLE dbo.DimProduct(
 [ProductKey] int IDENTITY(1,1) NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [ProductReference] nvarchar(18) NOT NULL,
 [ProductName] nvarchar(60) NOT NULL,
 [FamilyReference] nvarchar(18) NOT NULL,
 [FamilyName] nvarchar(60) NOT NULL,
 [FamilyClassification] nvarchar(20) NULL,
 [CategoryCode] int NOT NULL,
 [CategoryName] nvarchar(35) NOT NULL,
 [ProductClassification] nvarchar(20) NOT NULL,
 [CurrentVatRate] decimal(5,2) NOT NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [IsCurrent] bit NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [Type1Hash] binary(32) NOT NULL,
 [Type2Hash] binary(32) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([ProductKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimProduct_Current') CREATE UNIQUE INDEX UX_DimProduct_Current ON dbo.DimProduct(SourceSystem, ProductReference) WHERE IsCurrent=1;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimProduct_Version') CREATE UNIQUE INDEX UX_DimProduct_Version ON dbo.DimProduct(SourceSystem, ProductReference,ValidFrom);
GO
IF OBJECT_ID(N'dbo.DimSupplier',N'U') IS NULL CREATE TABLE dbo.DimSupplier(
 [SupplierKey] int IDENTITY(1,1) NOT NULL,
 [SupplierId] bigint NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [CanonicalSupplierNumber] bigint NOT NULL,
 [SupplierName] nvarchar(55) NOT NULL,
 [TaxNumber] nvarchar(20) NULL,
 [SupplierType] nvarchar(20) NULL,
 [Address] nvarchar(55) NULL,
 [City] nvarchar(43) NULL,
 [PostalCode] nvarchar(45) NULL,
 [ZoneCode] int NULL,
 [ZoneName] nvarchar(50) NULL,
 [CountryCode] char(2) NULL,
 [CountryName] nvarchar(60) NULL,
 [Nationality] nvarchar(20) NULL,
 [PaymentTermDays] smallint NOT NULL,
 [Phone] nvarchar(60) NULL,
 [Mobile] nvarchar(45) NULL,
 [Contact] nvarchar(30) NULL,
 [ContactPosition] nvarchar(15) NULL,
 [Email] nvarchar(45) NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [IsCurrent] bit NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [Type1Hash] binary(32) NOT NULL,
 [Type2Hash] binary(32) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([SupplierKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimSupplier_Current') CREATE UNIQUE INDEX UX_DimSupplier_Current ON dbo.DimSupplier(SupplierId) WHERE IsCurrent=1;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimSupplier_Version') CREATE UNIQUE INDEX UX_DimSupplier_Version ON dbo.DimSupplier(SupplierId,ValidFrom);
GO
IF OBJECT_ID(N'dbo.DimEmployee',N'U') IS NULL CREATE TABLE dbo.DimEmployee(
 [EmployeeKey] int IDENTITY(1,1) NOT NULL,
 [SourceSystem] smallint NOT NULL,
 [EmployeeNumber] int NOT NULL,
 [EmployeeCode] nvarchar(20) NOT NULL,
 [EmployeeName] nvarchar(30) NOT NULL,
 [EmployeeGroup] nvarchar(20) NOT NULL,
 [Department] nvarchar(20) NOT NULL,
 [Email] nvarchar(100) NULL,
 [ChiefNumber] int NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [IsCurrent] bit NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [Type1Hash] binary(32) NOT NULL,
 [Type2Hash] binary(32) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 [ChiefEmployeeKey] int NULL,
 PRIMARY KEY([EmployeeKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimEmployee_Current') CREATE UNIQUE INDEX UX_DimEmployee_Current ON dbo.DimEmployee(SourceSystem, EmployeeNumber) WHERE IsCurrent=1;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimEmployee_Version') CREATE UNIQUE INDEX UX_DimEmployee_Version ON dbo.DimEmployee(SourceSystem, EmployeeNumber,ValidFrom);
GO
IF OBJECT_ID(N'dbo.DimDate',N'U') IS NULL CREATE TABLE dbo.DimDate(
 [DateKey] int NOT NULL,
 [FullDate] date NULL,
 [DayOfMonth] tinyint NULL,
 [DayOfWeekISO] tinyint NULL,
 [DayName] nvarchar(15) NULL,
 [ISOWeek] tinyint NULL,
 [ISOYear] smallint NULL,
 [ISOYearWeek] int NULL,
 [MonthNumber] tinyint NULL,
 [MonthName] nvarchar(15) NULL,
 [YearMonth] int NULL,
 [QuarterNumber] tinyint NULL,
 [YearQuarter] int NULL,
 [FourMonthPeriod] tinyint NULL,
 [HalfYear] tinyint NULL,
 [CalendarYear] smallint NULL,
 [Season] nvarchar(12) NULL,
 [SeasonYear] smallint NULL,
 [IsWeekend] bit NULL,
 [IsMonthEnd] bit NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([DateKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_FullDate') CREATE UNIQUE INDEX UX_FullDate ON dbo.DimDate(FullDate) WHERE FullDate IS NOT NULL;
GO
IF OBJECT_ID(N'dbo.DimCurrency',N'U') IS NULL CREATE TABLE dbo.DimCurrency(
 [CurrencyKey] smallint IDENTITY(1,1) NOT NULL,
 [CurrencyCode] char(3) NOT NULL,
 [CurrencyName] nvarchar(40) NOT NULL,
 [MinorUnits] tinyint NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([CurrencyKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_Currency') CREATE UNIQUE INDEX UX_Currency ON dbo.DimCurrency(CurrencyCode);
GO
IF OBJECT_ID(N'dbo.DimBranch',N'U') IS NULL CREATE TABLE dbo.DimBranch(
 [BranchKey] int IDENTITY(1,1) NOT NULL,
 [BranchCode] nvarchar(20) NOT NULL,
 [BranchName] nvarchar(60) NOT NULL,
 [City] nvarchar(43) NOT NULL,
 [CountryCode] char(2) NOT NULL,
 [CountryName] nvarchar(60) NOT NULL,
 [ValidFrom] datetime2(7) NOT NULL,
 [ValidTo] datetime2(7) NOT NULL,
 [IsCurrent] bit NOT NULL,
 [HistoryBasis] varchar(20) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [Type1Hash] binary(32) NOT NULL,
 [Type2Hash] binary(32) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 PRIMARY KEY([BranchKey])
);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimBranch_Current') CREATE UNIQUE INDEX UX_DimBranch_Current ON dbo.DimBranch(BranchCode) WHERE IsCurrent=1;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_DimBranch_Version') CREATE UNIQUE INDEX UX_DimBranch_Version ON dbo.DimBranch(BranchCode,ValidFrom);
GO
IF OBJECT_ID(N'dbo.FactSales',N'U') IS NULL CREATE TABLE dbo.FactSales(
 [SourceSystem] smallint NOT NULL,
 [InvoiceLineId] varchar(25) NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [InvoiceDateKey] int NOT NULL,
 [PaymentDateKey] int NOT NULL,
 [CustomerKey] int NOT NULL,
 [ProductKey] int NOT NULL,
 [SupplierKey] int NOT NULL,
 [EmployeeKey] int NOT NULL,
 [CurrencyKey] smallint NOT NULL,
 [BranchKey] int NOT NULL,
 [FxRateDateKey] int NOT NULL,
 [FxRateId] bigint NOT NULL,
 [EURPerUnit] decimal(19,10) NOT NULL,
 [Quantity] decimal(18,4) NOT NULL,
 [UnitPriceOriginal] decimal(28,6) NOT NULL,
 [UnitPriceEUR] decimal(28,6) NOT NULL,
 [NetAmountOriginal] decimal(28,6) NOT NULL,
 [VatAmountOriginal] decimal(28,6) NOT NULL,
 [ShippingAmountOriginal] decimal(28,6) NOT NULL,
 [NetAmountEUR] decimal(28,6) NOT NULL,
 [VatAmountEUR] decimal(28,6) NOT NULL,
 [ShippingAmountEUR] decimal(28,6) NOT NULL,
 [SourceUpdatedAt] datetime2(7) NOT NULL,
 [LoadBatchId] bigint NOT NULL,
 [RecordHash] binary(32) NOT NULL,
 [GrossAmountOriginal] decimal(28,6) NOT NULL,
 [AmountBeforeVatOriginal] decimal(28,6) NOT NULL,
 [TotalAmountOriginal] decimal(28,6) NOT NULL,
 [GrossAmountEUR] decimal(28,6) NOT NULL,
 [AmountBeforeVatEUR] decimal(28,6) NOT NULL,
 [TotalAmountEUR] decimal(28,6) NOT NULL,
 PRIMARY KEY([SourceSystem],[InvoiceLineId])
);
GO
GO
IF OBJECT_ID(N'dbo.FactInvoiceTotals',N'U') IS NULL CREATE TABLE dbo.FactInvoiceTotals(
 [SourceSystem] smallint NOT NULL,
 [InvoiceId] varchar(25) NOT NULL,
 [NetAmountOriginal] decimal(28,6) NOT NULL,
 [VatAmountOriginal] decimal(28,6) NOT NULL,
 [ShippingAmountOriginal] decimal(28,6) NOT NULL,
 [NetAmountEUR] decimal(28,6) NOT NULL,
 [VatAmountEUR] decimal(28,6) NOT NULL,
 [ShippingAmountEUR] decimal(28,6) NOT NULL,
 [GrossAmountOriginal] decimal(28,6) NOT NULL,
 [AmountBeforeVatOriginal] decimal(28,6) NOT NULL,
 [TotalAmountOriginal] decimal(28,6) NOT NULL,
 [GrossAmountEUR] decimal(28,6) NOT NULL,
 [AmountBeforeVatEUR] decimal(28,6) NOT NULL,
 [TotalAmountEUR] decimal(28,6) NOT NULL,
 PRIMARY KEY([SourceSystem],[InvoiceId])
);
GO
GO
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Employee_Chief') ALTER TABLE dbo.DimEmployee ADD CONSTRAINT FK_Employee_Chief FOREIGN KEY(ChiefEmployeeKey) REFERENCES dbo.DimEmployee(EmployeeKey);
GO
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_InvoiceDateKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_InvoiceDateKey FOREIGN KEY(InvoiceDateKey) REFERENCES dbo.DimDate(DateKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_PaymentDateKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_PaymentDateKey FOREIGN KEY(PaymentDateKey) REFERENCES dbo.DimDate(DateKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_FxRateDateKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_FxRateDateKey FOREIGN KEY(FxRateDateKey) REFERENCES dbo.DimDate(DateKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_CustomerKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_CustomerKey FOREIGN KEY(CustomerKey) REFERENCES dbo.DimCustomer(CustomerKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_ProductKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_ProductKey FOREIGN KEY(ProductKey) REFERENCES dbo.DimProduct(ProductKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_SupplierKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_SupplierKey FOREIGN KEY(SupplierKey) REFERENCES dbo.DimSupplier(SupplierKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_EmployeeKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_EmployeeKey FOREIGN KEY(EmployeeKey) REFERENCES dbo.DimEmployee(EmployeeKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_CurrencyKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_CurrencyKey FOREIGN KEY(CurrencyKey) REFERENCES dbo.DimCurrency(CurrencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name='FK_Sales_BranchKey') ALTER TABLE dbo.FactSales ADD CONSTRAINT FK_Sales_BranchKey FOREIGN KEY(BranchKey) REFERENCES dbo.DimBranch(BranchKey);
GO
IF SCHEMA_ID('bi') IS NULL EXEC('CREATE SCHEMA bi');
GO
CREATE OR ALTER VIEW bi.DimCustomer AS SELECT * FROM dbo.DimCustomer;
GO
CREATE OR ALTER VIEW bi.DimProduct AS SELECT * FROM dbo.DimProduct;
GO
CREATE OR ALTER VIEW bi.DimSupplier AS SELECT * FROM dbo.DimSupplier;
GO
CREATE OR ALTER VIEW bi.DimEmployee AS SELECT * FROM dbo.DimEmployee;
GO
CREATE OR ALTER VIEW bi.DimDate AS SELECT * FROM dbo.DimDate;
GO
CREATE OR ALTER VIEW bi.DimCurrency AS SELECT * FROM dbo.DimCurrency;
GO
CREATE OR ALTER VIEW bi.DimBranch AS SELECT * FROM dbo.DimBranch;
GO
CREATE OR ALTER VIEW bi.FactSales AS SELECT * FROM dbo.FactSales;
GO
CREATE OR ALTER VIEW bi.FactInvoiceTotals AS SELECT * FROM dbo.FactInvoiceTotals;
GO
