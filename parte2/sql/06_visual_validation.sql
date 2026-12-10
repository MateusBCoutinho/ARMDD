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
