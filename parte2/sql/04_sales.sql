USE [$(StageDB)];
GO
CREATE OR ALTER PROCEDURE etl.LoadSales AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 DECLARE @b bigint=etl.ActiveBatch(),@ss smallint=$(SourceSystem),@rv varchar(20)=(SELECT RuleVersion FROM etl.Batch WHERE BatchId=etl.ActiveBatch());
 -- The SSIS data flow must return exactly one outcome for every selected row.
 IF EXISTS (
  SELECT 1 FROM work.SalesValidationInput l
  OUTER APPLY (
   SELECT COUNT(*) AS Outcomes FROM work.SalesValidationResult r
   WHERE r.BatchId=l.BatchId AND r.RawRowId=l.RawRowId
  ) v WHERE v.Outcomes<>1
 ) THROW 51023,'Cobertura incompleta ou duplicada da validacao SSIS.',1;
 DECLARE @tol decimal(28,6)=(SELECT CONVERT(float,JSON_VALUE(Config,'$.AmountTolerance')) FROM etl.Settings);
 SELECT i.*,s.N,s.Net,s.Vat,s.MissingVat,
 CASE WHEN s.N IS NULL OR s.N=0 THEN 'NO_LINES'
 WHEN i.products_total<0 OR i.shipping_cost<0 OR i.vat_value<0 OR i.final_total<0 THEN 'HEADER_NEGATIVE'
 WHEN ABS(i.products_total-s.Net)>@tol THEN 'NET_RECONCILIATION'
 WHEN s.MissingVat>0 OR ABS(i.vat_value-s.Vat)>@tol THEN 'VAT_RECONCILIATION'
 WHEN ABS(i.products_total+i.shipping_cost-i.total_for_vat)>@tol OR ABS(i.total_for_vat+i.vat_value-i.final_total)>@tol THEN 'HEADER_RECONCILIATION'
 WHEN s.Net=0 AND i.shipping_cost<>0 THEN 'ZERO_FREIGHT_BASE'
 WHEN EXISTS(SELECT 1 FROM dq.Reject r WHERE r.BatchId=@b AND r.EntityName='invoices' AND r.SourceKey=i.invoice_stamp_id) THEN 'HEADER_QUALITY'
 ELSE NULL END AS HeaderIssue
 INTO #Invoice FROM raw.CurrentInvoice i JOIN work.AffectedInvoice a ON a.BatchId=@b AND a.InvoiceId=i.invoice_stamp_id AND a.SourceSystem=@ss
 OUTER APPLY(SELECT COUNT(*) N,SUM(line_total) Net,SUM(line_vat) Vat,SUM(CASE WHEN line_vat IS NULL THEN 1 ELSE 0 END) MissingVat FROM raw.CurrentInvoiceLine l WHERE l.invoice_stamp_id=i.invoice_stamp_id)s;
 IF EXISTS(SELECT 1 FROM work.SalesLineDate l WHERE l.BatchId=@b AND (SELECT COUNT(*) FROM work.KeyOutcome k WHERE k.BatchId=@b AND k.RawRowId=l.RawRowId)<>1)
 THROW 51024,'Cobertura invalida dos Lookups de vendas.',1;
 SELECT l.RawRowId,l.invoice_line_stamp_id AS InvoiceLineId,i.invoice_stamp_id AS InvoiceId,i.invoice_date,i.payment_date,l.product,i.customer,i.employee,
 l.quantity AS Quantity,l.unit_price AS UnitPriceOriginal,l.line_total AS NetAmountOriginal,l.line_vat AS VatAmountOriginal,
 CONVERT(decimal(28,6),CASE WHEN i.Net=0 THEN 0 ELSE ROUND((CONVERT(decimal(19,6),l.line_total)/NULLIF(CONVERT(decimal(19,6),i.Net),0))*CONVERT(decimal(19,6),i.shipping_cost),6) END) AS ShippingPre,
 i.shipping_cost AS HeaderShipping,i.products_total AS HeaderNet,i.vat_value AS HeaderVat,i.HeaderIssue,
 ROW_NUMBER() OVER(PARTITION BY i.invoice_stamp_id ORDER BY l.line_total DESC,l.invoice_line_stamp_id COLLATE Latin1_General_100_BIN2) AS AllocationRank,
 v.InvoiceDateKey,k.PaymentDateKey,k.CustomerKey,k.ProductKey,k.SupplierKey,k.EmployeeKey,k.CurrencyKey,k.BranchKey,k.FxRateDateKey,
 fx.RateId,fx.RateDate,fx.EURPerUnit,
 CONVERT(datetime2(7),CASE WHEN i.last_update_date>l.last_update_date THEN i.last_update_date ELSE l.last_update_date END) AS SourceUpdatedAt,
 CASE WHEN i.HeaderIssue IS NOT NULL THEN i.HeaderIssue
 WHEN v.LineIssue IS NOT NULL THEN v.LineIssue
 WHEN v.InvoiceDateKey IS NULL THEN 'DATE_NOT_FOUND'
 WHEN o.Issue IS NOT NULL THEN o.Issue
 WHEN EXISTS(SELECT 1 FROM dq.Reject r WHERE r.BatchId=@b AND r.EntityName='invoices_lines' AND r.SourceKey=l.invoice_line_stamp_id) THEN 'LINE_QUALITY'
 ELSE NULL END AS Issue
 INTO #Line
 FROM #Invoice i JOIN raw.CurrentInvoiceLine l ON l.invoice_stamp_id=i.invoice_stamp_id
 JOIN work.SalesValidationResult v ON v.BatchId=@b AND v.RawRowId=l.RawRowId
 LEFT JOIN work.KeyInput fx ON fx.BatchId=@b AND fx.RawRowId=l.RawRowId
 LEFT JOIN work.KeyOutcome o ON o.BatchId=@b AND o.RawRowId=l.RawRowId
 LEFT JOIN work.ResolvedKeys k ON k.BatchId=@b AND k.RawRowId=l.RawRowId;
 SELECT *,CONVERT(decimal(28,6),ShippingPre+CASE WHEN AllocationRank=1 THEN HeaderShipping-SUM(ShippingPre) OVER(PARTITION BY InvoiceId) ELSE 0 END) AS ShippingAmountOriginal INTO #Allocated FROM #Line;
 SELECT *,CONVERT(decimal(28,6),ROUND(NetAmountOriginal*EURPerUnit,6)) AS NetEURPre,CONVERT(decimal(28,6),ROUND(VatAmountOriginal*EURPerUnit,6)) AS VatEURPre,CONVERT(decimal(28,6),ROUND(ShippingAmountOriginal*EURPerUnit,6)) AS ShipEURPre INTO #Converted FROM #Allocated;
 SELECT *,CONVERT(decimal(28,6),NetEURPre+CASE WHEN AllocationRank=1 THEN ROUND(HeaderNet*EURPerUnit,6)-SUM(NetEURPre) OVER(PARTITION BY InvoiceId) ELSE 0 END) AS NetEUR,
 CONVERT(decimal(28,6),VatEURPre+CASE WHEN AllocationRank=1 THEN ROUND(HeaderVat*EURPerUnit,6)-SUM(VatEURPre) OVER(PARTITION BY InvoiceId) ELSE 0 END) AS VatEUR,
 CONVERT(decimal(28,6),ShipEURPre+CASE WHEN AllocationRank=1 THEN ROUND(HeaderShipping*EURPerUnit,6)-SUM(ShipEURPre) OVER(PARTITION BY InvoiceId) ELSE 0 END) AS ShipEUR
 INTO #Final FROM #Converted;
 INSERT dq.InvoiceDecision
 SELECT @b,@ss,i.invoice_stamp_id,CASE WHEN ok.Accepted=1 THEN 'ACCEPT' ELSE 'REJECT' END,
 COALESCE(i.HeaderIssue,CASE WHEN ok.Accepted=1 THEN 'OK' ELSE 'LINE_QUALITY' END),
 i.N,CASE WHEN ok.Accepted=1 THEN i.N ELSE 0 END
 FROM #Invoice i
 CROSS APPLY(SELECT CASE WHEN i.HeaderIssue IS NULL
  AND (SELECT COUNT(*) FROM #Final f WHERE f.InvoiceId=i.invoice_stamp_id AND f.Issue IS NULL)=i.N THEN 1 ELSE 0 END AS Accepted) ok;
 INSERT dq.AllocationLedger SELECT @b,@ss,f.InvoiceLineId,f.InvoiceId,f.NetAmountOriginal,f.VatAmountOriginal,CASE WHEN f.HeaderIssue IS NULL THEN f.ShippingAmountOriginal END,CASE WHEN f.HeaderIssue IS NULL THEN f.NetEUR END,CASE WHEN f.HeaderIssue IS NULL THEN f.VatEUR END,CASE WHEN f.HeaderIssue IS NULL THEN f.ShipEUR END,d.Decision FROM #Final f JOIN dq.InvoiceDecision d ON d.BatchId=@b AND d.SourceSystem=@ss AND d.InvoiceId=f.InvoiceId;
 INSERT dq.[Rule] SELECT DISTINCT Issue,@rv,Issue,'REJECT',1 FROM #Final f WHERE Issue IS NOT NULL AND NOT EXISTS(SELECT 1 FROM dq.[Rule] r WHERE r.RuleCode=f.Issue);
 INSERT dq.Reject(BatchId,EntityName,SourceKey,RawRowId,RuleCode,RuleVersion,ColumnName,ObservedValue,RejectedAt) SELECT @b,'invoices_lines',InvoiceLineId,RawRowId,Issue,@rv,NULL,CONCAT('Fatura=',RTRIM(InvoiceId),'; produto=',RTRIM(product)),SYSUTCDATETIME() FROM #Final WHERE Issue IS NOT NULL;
 INSERT work.SalesReady(SourceSystem,InvoiceLineId,InvoiceId,InvoiceDateKey,PaymentDateKey,CustomerKey,ProductKey,SupplierKey,EmployeeKey,CurrencyKey,BranchKey,FxRateDateKey,FxRateId,EURPerUnit,Quantity,UnitPriceOriginal,UnitPriceEUR,NetAmountOriginal,VatAmountOriginal,ShippingAmountOriginal,NetAmountEUR,VatAmountEUR,ShippingAmountEUR,SourceUpdatedAt,RecordHash,LoadBatchId,GrossAmountOriginal,AmountBeforeVatOriginal,TotalAmountOriginal,GrossAmountEUR,AmountBeforeVatEUR,TotalAmountEUR)
 SELECT @ss,RTRIM(f.InvoiceLineId),RTRIM(f.InvoiceId),InvoiceDateKey,PaymentDateKey,CustomerKey,ProductKey,SupplierKey,EmployeeKey,CurrencyKey,BranchKey,FxRateDateKey,RateId,EURPerUnit,Quantity,UnitPriceOriginal,ROUND(UnitPriceOriginal*EURPerUnit,6),NetAmountOriginal,VatAmountOriginal,ShippingAmountOriginal,NetEUR,VatEUR,ShipEUR,SourceUpdatedAt,0x,@b,
 NetAmountOriginal+VatAmountOriginal,NetAmountOriginal+ShippingAmountOriginal,NetAmountOriginal+VatAmountOriginal+ShippingAmountOriginal,
 NetEUR+VatEUR,NetEUR+ShipEUR,NetEUR+VatEUR+ShipEUR
 FROM #Final f JOIN dq.InvoiceDecision d ON d.BatchId=@b AND d.SourceSystem=@ss AND d.InvoiceId=f.InvoiceId AND d.Decision='ACCEPT';
UPDATE s SET RecordHash=HASHBYTES('SHA2_256',(SELECT s.[SourceSystem] AS [SourceSystem],s.[InvoiceLineId] AS [InvoiceLineId],s.[InvoiceId] AS [InvoiceId],s.[InvoiceDateKey] AS [InvoiceDateKey],s.[PaymentDateKey] AS [PaymentDateKey],s.[CustomerKey] AS [CustomerKey],s.[ProductKey] AS [ProductKey],s.[SupplierKey] AS [SupplierKey],s.[EmployeeKey] AS [EmployeeKey],s.[CurrencyKey] AS [CurrencyKey],s.[BranchKey] AS [BranchKey],s.[FxRateDateKey] AS [FxRateDateKey],s.[FxRateId] AS [FxRateId],s.[EURPerUnit] AS [EURPerUnit],s.[Quantity] AS [Quantity],s.[UnitPriceOriginal] AS [UnitPriceOriginal],s.[UnitPriceEUR] AS [UnitPriceEUR],s.[NetAmountOriginal] AS [NetAmountOriginal],s.[VatAmountOriginal] AS [VatAmountOriginal],s.[ShippingAmountOriginal] AS [ShippingAmountOriginal],s.[NetAmountEUR] AS [NetAmountEUR],s.[VatAmountEUR] AS [VatAmountEUR],s.[ShippingAmountEUR] AS [ShippingAmountEUR],s.[GrossAmountOriginal] AS [GrossAmountOriginal],s.[AmountBeforeVatOriginal] AS [AmountBeforeVatOriginal],s.[TotalAmountOriginal] AS [TotalAmountOriginal],s.[GrossAmountEUR] AS [GrossAmountEUR],s.[AmountBeforeVatEUR] AS [AmountBeforeVatEUR],s.[TotalAmountEUR] AS [TotalAmountEUR] FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES)) FROM work.SalesReady s;
END;
GO
