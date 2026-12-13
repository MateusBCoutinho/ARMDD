USE [$(StageDB)];
GO
CREATE OR ALTER PROCEDURE etl.Publish AS
BEGIN
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem);
IF EXISTS(SELECT 1 FROM work.SalesReady s WHERE (SELECT COUNT(*) FROM work.SalesDelta d WHERE d.BatchId=@b AND d.SourceSystem=s.SourceSystem AND d.InvoiceLineId=s.InvoiceLineId)<>1)
 THROW 51025,'Decisao SSIS em falta ou repetida no delta de factos.',1;
BEGIN TRAN;
DELETE f FROM [$(MartDB)].dbo.FactSales f JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.SourceSystem=f.SourceSystem AND a.InvoiceId=f.InvoiceId WHERE NOT EXISTS(SELECT 1 FROM work.SalesReady s WHERE s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId);
UPDATE f SET [InvoiceId]=s.[InvoiceId],[InvoiceDateKey]=s.[InvoiceDateKey],[PaymentDateKey]=s.[PaymentDateKey],[CustomerKey]=s.[CustomerKey],[ProductKey]=s.[ProductKey],[SupplierKey]=s.[SupplierKey],[EmployeeKey]=s.[EmployeeKey],[CurrencyKey]=s.[CurrencyKey],[BranchKey]=s.[BranchKey],[FxRateDateKey]=s.[FxRateDateKey],[FxRateId]=s.[FxRateId],[EURPerUnit]=s.[EURPerUnit],[Quantity]=s.[Quantity],[UnitPriceOriginal]=s.[UnitPriceOriginal],[UnitPriceEUR]=s.[UnitPriceEUR],[NetAmountOriginal]=s.[NetAmountOriginal],[VatAmountOriginal]=s.[VatAmountOriginal],[ShippingAmountOriginal]=s.[ShippingAmountOriginal],[NetAmountEUR]=s.[NetAmountEUR],[VatAmountEUR]=s.[VatAmountEUR],[ShippingAmountEUR]=s.[ShippingAmountEUR],[SourceUpdatedAt]=s.[SourceUpdatedAt],[LoadBatchId]=s.[LoadBatchId],[RecordHash]=s.[RecordHash],[GrossAmountOriginal]=s.[GrossAmountOriginal],[AmountBeforeVatOriginal]=s.[AmountBeforeVatOriginal],[TotalAmountOriginal]=s.[TotalAmountOriginal],[GrossAmountEUR]=s.[GrossAmountEUR],[AmountBeforeVatEUR]=s.[AmountBeforeVatEUR],[TotalAmountEUR]=s.[TotalAmountEUR] FROM [$(MartDB)].dbo.FactSales f JOIN work.SalesReady s ON s.SourceSystem=f.SourceSystem AND s.InvoiceLineId=f.InvoiceLineId JOIN work.SalesUpdate u ON u.BatchId=@b AND u.SourceSystem=s.SourceSystem AND u.InvoiceLineId=s.InvoiceLineId;
DECLARE @updated bigint=@@ROWCOUNT;
INSERT [$(MartDB)].dbo.FactSales ([SourceSystem],[InvoiceLineId],[InvoiceId],[InvoiceDateKey],[PaymentDateKey],[CustomerKey],[ProductKey],[SupplierKey],[EmployeeKey],[CurrencyKey],[BranchKey],[FxRateDateKey],[FxRateId],[EURPerUnit],[Quantity],[UnitPriceOriginal],[UnitPriceEUR],[NetAmountOriginal],[VatAmountOriginal],[ShippingAmountOriginal],[NetAmountEUR],[VatAmountEUR],[ShippingAmountEUR],[SourceUpdatedAt],[LoadBatchId],[RecordHash],[GrossAmountOriginal],[AmountBeforeVatOriginal],[TotalAmountOriginal],[GrossAmountEUR],[AmountBeforeVatEUR],[TotalAmountEUR]) SELECT s.[SourceSystem],s.[InvoiceLineId],s.[InvoiceId],s.[InvoiceDateKey],s.[PaymentDateKey],s.[CustomerKey],s.[ProductKey],s.[SupplierKey],s.[EmployeeKey],s.[CurrencyKey],s.[BranchKey],s.[FxRateDateKey],s.[FxRateId],s.[EURPerUnit],s.[Quantity],s.[UnitPriceOriginal],s.[UnitPriceEUR],s.[NetAmountOriginal],s.[VatAmountOriginal],s.[ShippingAmountOriginal],s.[NetAmountEUR],s.[VatAmountEUR],s.[ShippingAmountEUR],s.[SourceUpdatedAt],s.[LoadBatchId],s.[RecordHash],s.[GrossAmountOriginal],s.[AmountBeforeVatOriginal],s.[TotalAmountOriginal],s.[GrossAmountEUR],s.[AmountBeforeVatEUR],s.[TotalAmountEUR] FROM work.SalesReady s JOIN work.SalesInsert u ON u.BatchId=@b AND u.SourceSystem=s.SourceSystem AND u.InvoiceLineId=s.InvoiceLineId;
DECLARE @inserted bigint=@@ROWCOUNT;
-- Reconcile only the affected invoices. Keep unchanged aggregates untouched.
SELECT SourceSystem,InvoiceId,
 SUM(NetAmountOriginal) AS NetAmountOriginal,
 SUM(VatAmountOriginal) AS VatAmountOriginal,
 SUM(ShippingAmountOriginal) AS ShippingAmountOriginal,
 SUM(NetAmountEUR) AS NetAmountEUR,
 SUM(VatAmountEUR) AS VatAmountEUR,
 SUM(ShippingAmountEUR) AS ShippingAmountEUR,
 SUM(GrossAmountOriginal) AS GrossAmountOriginal,
 SUM(AmountBeforeVatOriginal) AS AmountBeforeVatOriginal,
 SUM(TotalAmountOriginal) AS TotalAmountOriginal,
 SUM(GrossAmountEUR) AS GrossAmountEUR,
 SUM(AmountBeforeVatEUR) AS AmountBeforeVatEUR,
 SUM(TotalAmountEUR) AS TotalAmountEUR
INTO #Totals FROM work.SalesReady GROUP BY SourceSystem,InvoiceId;
DELETE h FROM [$(MartDB)].dbo.FactInvoiceTotals h JOIN work.AffectedInvoice a
 ON a.BatchId=@b AND a.SourceSystem=h.SourceSystem AND a.InvoiceId=h.InvoiceId
 WHERE NOT EXISTS(SELECT 1 FROM #Totals t WHERE t.SourceSystem=h.SourceSystem AND t.InvoiceId=h.InvoiceId);
UPDATE h SET NetAmountOriginal=t.NetAmountOriginal,
 VatAmountOriginal=t.VatAmountOriginal,
 ShippingAmountOriginal=t.ShippingAmountOriginal,
 NetAmountEUR=t.NetAmountEUR,
 VatAmountEUR=t.VatAmountEUR,
 ShippingAmountEUR=t.ShippingAmountEUR,
 GrossAmountOriginal=t.GrossAmountOriginal,
 AmountBeforeVatOriginal=t.AmountBeforeVatOriginal,
 TotalAmountOriginal=t.TotalAmountOriginal,
 GrossAmountEUR=t.GrossAmountEUR,
 AmountBeforeVatEUR=t.AmountBeforeVatEUR,
 TotalAmountEUR=t.TotalAmountEUR
 FROM [$(MartDB)].dbo.FactInvoiceTotals h JOIN #Totals t ON t.SourceSystem=h.SourceSystem AND t.InvoiceId=h.InvoiceId
 WHERE h.NetAmountOriginal<>t.NetAmountOriginal OR
 h.VatAmountOriginal<>t.VatAmountOriginal OR
 h.ShippingAmountOriginal<>t.ShippingAmountOriginal OR
 h.NetAmountEUR<>t.NetAmountEUR OR
 h.VatAmountEUR<>t.VatAmountEUR OR
 h.ShippingAmountEUR<>t.ShippingAmountEUR OR
 h.GrossAmountOriginal<>t.GrossAmountOriginal OR
 h.AmountBeforeVatOriginal<>t.AmountBeforeVatOriginal OR
 h.TotalAmountOriginal<>t.TotalAmountOriginal OR
 h.GrossAmountEUR<>t.GrossAmountEUR OR
 h.AmountBeforeVatEUR<>t.AmountBeforeVatEUR OR
 h.TotalAmountEUR<>t.TotalAmountEUR;
INSERT [$(MartDB)].dbo.FactInvoiceTotals (SourceSystem,InvoiceId,NetAmountOriginal,VatAmountOriginal,ShippingAmountOriginal,NetAmountEUR,VatAmountEUR,ShippingAmountEUR,GrossAmountOriginal,AmountBeforeVatOriginal,TotalAmountOriginal,GrossAmountEUR,AmountBeforeVatEUR,TotalAmountEUR)
 SELECT t.* FROM #Totals t WHERE NOT EXISTS(SELECT 1 FROM [$(MartDB)].dbo.FactInvoiceTotals h WHERE t.SourceSystem=h.SourceSystem AND t.InvoiceId=h.InvoiceId);
IF EXISTS (SELECT * FROM #Totals EXCEPT SELECT * FROM [$(MartDB)].dbo.FactInvoiceTotals)
 THROW 51026,'Totais por fatura divergentes.',1;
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
