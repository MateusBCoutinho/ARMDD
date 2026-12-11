-- Vendas e IVA por cliente e funcionário
SELECT c.[CustomerName] AS [Customer_CustomerName],
 e.[EmployeeName] AS [Employee_EmployeeName],
 SUM(f.NetAmountEUR) AS [Vendas sem IVA EUR],
 SUM(f.VatAmountEUR) AS [IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY c.[CustomerName],e.[EmployeeName]
ORDER BY 1,2;
