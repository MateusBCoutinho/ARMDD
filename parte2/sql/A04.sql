-- Vendas e IVA por cliente e funcionário
SELECT c.[CustomerName] AS [Customer_CustomerName],
 e.[EmployeeName] AS [Employee_EmployeeName],
 SUM(CASE WHEN d.CalendarYear=2025 THEN f.NetAmountEUR END) AS [Vendas sem IVA EUR],
 SUM(CASE WHEN pd.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA pago EUR],
 SUM(CASE WHEN d.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA faturado EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
JOIN dbo.DimDate pd ON pd.DateKey=f.PaymentDateKey
WHERE d.CalendarYear=2025 OR pd.CalendarYear=2025
GROUP BY c.[CustomerName],e.[EmployeeName]
ORDER BY 1,2;
