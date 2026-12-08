USE [$(StageDB)];
GO
CREATE OR ALTER PROCEDURE etl.Publish AS
BEGIN
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem);
UPDATE s SET RecordHash=HASHBYTES('SHA2_256',(SELECT s.[SourceSystem] AS [SourceSystem],s.[InvoiceLineId] AS [InvoiceLineId],s.[InvoiceId] AS [InvoiceId],s.[InvoiceDateKey] AS [InvoiceDateKey],s.[PaymentDateKey] AS [PaymentDateKey],s.[CustomerKey] AS [CustomerKey],s.[ProductKey] AS [ProductKey],s.[SupplierKey] AS [SupplierKey],s.[EmployeeKey] AS [EmployeeKey],s.[CurrencyKey] AS [CurrencyKey],s.[BranchKey] AS [BranchKey],s.[FxRateDateKey] AS [FxRateDateKey],s.[FxRateId] AS [FxRateId],s.[EURPerUnit] AS [EURPerUnit],s.[Quantity] AS [Quantity],s.[UnitPriceOriginal] AS [UnitPriceOriginal],s.[UnitPriceEUR] AS [UnitPriceEUR],s.[NetAmountOriginal] AS [NetAmountOriginal],s.[VatAmountOriginal] AS [VatAmountOriginal],s.[ShippingAmountOriginal] AS [ShippingAmountOriginal],s.[NetAmountEUR] AS [NetAmountEUR],s.[VatAmountEUR] AS [VatAmountEUR],s.[ShippingAmountEUR] AS [ShippingAmountEUR],s.[GrossAmountOriginal] AS [GrossAmountOriginal],s.[AmountBeforeVatOriginal] AS [AmountBeforeVatOriginal],s.[TotalAmountOriginal] AS [TotalAmountOriginal],s.[GrossAmountEUR] AS [GrossAmountEUR],s.[AmountBeforeVatEUR] AS [AmountBeforeVatEUR],s.[TotalAmountEUR] AS [TotalAmountEUR] FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES)) FROM work.SalesReady s;
BEGIN TRAN;
DELETE f FROM [$(MartDB)].dbo.FactSales f JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.SourceSystem=f.SourceSystem AND a.InvoiceId=f.InvoiceId WHERE NOT EXISTS(SELECT 1 FROM work.SalesReady s WHERE s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId);
UPDATE f SET [InvoiceId]=s.[InvoiceId],[InvoiceDateKey]=s.[InvoiceDateKey],[PaymentDateKey]=s.[PaymentDateKey],[CustomerKey]=s.[CustomerKey],[ProductKey]=s.[ProductKey],[SupplierKey]=s.[SupplierKey],[EmployeeKey]=s.[EmployeeKey],[CurrencyKey]=s.[CurrencyKey],[BranchKey]=s.[BranchKey],[FxRateDateKey]=s.[FxRateDateKey],[FxRateId]=s.[FxRateId],[EURPerUnit]=s.[EURPerUnit],[Quantity]=s.[Quantity],[UnitPriceOriginal]=s.[UnitPriceOriginal],[UnitPriceEUR]=s.[UnitPriceEUR],[NetAmountOriginal]=s.[NetAmountOriginal],[VatAmountOriginal]=s.[VatAmountOriginal],[ShippingAmountOriginal]=s.[ShippingAmountOriginal],[NetAmountEUR]=s.[NetAmountEUR],[VatAmountEUR]=s.[VatAmountEUR],[ShippingAmountEUR]=s.[ShippingAmountEUR],[SourceUpdatedAt]=s.[SourceUpdatedAt],[LoadBatchId]=s.[LoadBatchId],[RecordHash]=s.[RecordHash],[GrossAmountOriginal]=s.[GrossAmountOriginal],[AmountBeforeVatOriginal]=s.[AmountBeforeVatOriginal],[TotalAmountOriginal]=s.[TotalAmountOriginal],[GrossAmountEUR]=s.[GrossAmountEUR],[AmountBeforeVatEUR]=s.[AmountBeforeVatEUR],[TotalAmountEUR]=s.[TotalAmountEUR] FROM [$(MartDB)].dbo.FactSales f JOIN work.SalesReady s ON s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId WHERE f.RecordHash<>s.RecordHash;
DECLARE @updated bigint=@@ROWCOUNT;
INSERT [$(MartDB)].dbo.FactSales ([SourceSystem],[InvoiceLineId],[InvoiceId],[InvoiceDateKey],[PaymentDateKey],[CustomerKey],[ProductKey],[SupplierKey],[EmployeeKey],[CurrencyKey],[BranchKey],[FxRateDateKey],[FxRateId],[EURPerUnit],[Quantity],[UnitPriceOriginal],[UnitPriceEUR],[NetAmountOriginal],[VatAmountOriginal],[ShippingAmountOriginal],[NetAmountEUR],[VatAmountEUR],[ShippingAmountEUR],[SourceUpdatedAt],[LoadBatchId],[RecordHash],[GrossAmountOriginal],[AmountBeforeVatOriginal],[TotalAmountOriginal],[GrossAmountEUR],[AmountBeforeVatEUR],[TotalAmountEUR]) SELECT s.[SourceSystem],s.[InvoiceLineId],s.[InvoiceId],s.[InvoiceDateKey],s.[PaymentDateKey],s.[CustomerKey],s.[ProductKey],s.[SupplierKey],s.[EmployeeKey],s.[CurrencyKey],s.[BranchKey],s.[FxRateDateKey],s.[FxRateId],s.[EURPerUnit],s.[Quantity],s.[UnitPriceOriginal],s.[UnitPriceEUR],s.[NetAmountOriginal],s.[VatAmountOriginal],s.[ShippingAmountOriginal],s.[NetAmountEUR],s.[VatAmountEUR],s.[ShippingAmountEUR],s.[SourceUpdatedAt],s.[LoadBatchId],s.[RecordHash],s.[GrossAmountOriginal],s.[AmountBeforeVatOriginal],s.[TotalAmountOriginal],s.[GrossAmountEUR],s.[AmountBeforeVatEUR],s.[TotalAmountEUR] FROM work.SalesReady s WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.FactSales f WHERE f.SourceSystem=s.SourceSystem AND f.InvoiceLineId=s.InvoiceLineId);
DECLARE @inserted bigint=@@ROWCOUNT;
DELETE h FROM [$(MartDB)].dbo.FactInvoiceTotals h JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.SourceSystem=h.SourceSystem AND a.InvoiceId=h.InvoiceId;
INSERT [$(MartDB)].dbo.FactInvoiceTotals (SourceSystem,InvoiceId,[NetAmountOriginal],[VatAmountOriginal],[ShippingAmountOriginal],[NetAmountEUR],[VatAmountEUR],[ShippingAmountEUR],[GrossAmountOriginal],[AmountBeforeVatOriginal],[TotalAmountOriginal],[GrossAmountEUR],[AmountBeforeVatEUR],[TotalAmountEUR]) SELECT SourceSystem,InvoiceId,SUM([NetAmountOriginal]),SUM([VatAmountOriginal]),SUM([ShippingAmountOriginal]),SUM([NetAmountEUR]),SUM([VatAmountEUR]),SUM([ShippingAmountEUR]),SUM([GrossAmountOriginal]),SUM([AmountBeforeVatOriginal]),SUM([TotalAmountOriginal]),SUM([GrossAmountEUR]),SUM([AmountBeforeVatEUR]),SUM([TotalAmountEUR]) FROM work.SalesReady GROUP BY SourceSystem,InvoiceId;

IF EXISTS(SELECT 1 FROM dq.AllocationLedger a LEFT JOIN [$(MartDB)].dbo.FactSales f ON f.SourceSystem=a.SourceSystem AND f.InvoiceLineId=a.InvoiceLineId WHERE a.BatchId=@b AND a.Decision='ACCEPT' AND (f.InvoiceLineId IS NULL OR f.NetAmountOriginal<>a.NetOriginal OR f.VatAmountOriginal<>a.VatOriginal OR f.ShippingAmountOriginal<>a.ShippingOriginal)) THROW 51020,'Reconciliacao da publicacao falhou.',1;
IF EXISTS(
 SELECT 1 FROM dq.InvoiceDecision d
 OUTER APPLY(SELECT COUNT(*) PublishedLines FROM [$(MartDB)].dbo.FactSales f WHERE f.SourceSystem=d.SourceSystem AND f.InvoiceId=d.InvoiceId) p
 WHERE d.BatchId=@b AND p.PublishedLines<>CASE WHEN d.Decision='ACCEPT' THEN d.ExpectedLines ELSE 0 END
) THROW 51021,'A publicacao tem uma fatura parcial.',1;
INSERT etl.EntityResult VALUES(@b,'FactSales',(SELECT COUNT(*) FROM work.SalesReady),(SELECT COUNT(*) FROM work.SalesReady),(SELECT COUNT(*) FROM dq.AllocationLedger WHERE BatchId=@b AND Decision='REJECT'),@inserted,@updated,(SELECT SUM(NetAmountEUR) FROM [$(MartDB)].dbo.FactSales));
INSERT etl.Profile SELECT @b,'customers',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='customers') FROM raw.CurrentCustomer;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='customers';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'customers',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'products',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='products') FROM raw.CurrentProduct;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='products';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'products',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'suplliers',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='suplliers') FROM raw.CurrentSupplier;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='suplliers';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'suplliers',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'employees',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='employees') FROM raw.CurrentEmployee;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='employees';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'employees',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'families',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='families') FROM raw.CurrentFamily;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='families';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'families',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'categories',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='categories') FROM raw.CurrentCategory;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='categories';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'categories',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'zones',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='zones') FROM raw.CurrentZone;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='zones';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'zones',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'invoices',COUNT(*),(SELECT COUNT(DISTINCT SourceKey) FROM dq.Reject WHERE BatchId=@b AND EntityName='invoices') FROM raw.CurrentInvoice;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='invoices';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'invoices',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
INSERT etl.Profile SELECT @b,'invoices_lines',COUNT(*),(SELECT COUNT(*) FROM dq.AllocationLedger WHERE BatchId=@b AND Decision='REJECT') FROM raw.CurrentInvoiceLine;
UPDATE etl.Watermark SET LastSuccessTS=(SELECT SourceCutoff FROM etl.Batch WHERE BatchId=@b),LastBatchId=@b WHERE SourceSystem=@ss AND EntityName='invoices_lines';
IF @@ROWCOUNT=0 INSERT etl.Watermark SELECT @ss,'invoices_lines',SourceCutoff,@b FROM etl.Batch WHERE BatchId=@b;
UPDATE etl.Batch SET Status='SUCCESS',FinishedAt=SYSUTCDATETIME() WHERE BatchId=@b;
COMMIT;
END;
GO
