-- Vendas em dias úteis no segundo trimestre
SELECT s.[ZoneName] AS [Supplier_ZoneName],
 s.[SupplierName] AS [Supplier_SupplierName],
 c.[ZoneName] AS [Customer_ZoneName],
 c.[CustomerName] AS [Customer_CustomerName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[YearQuarter] IN (20252) AND d.[IsWeekend] IN (0) AND p.[FamilyName] IN (N'Acessórios',N'Artigos de Pilhas')
GROUP BY s.[ZoneName],s.[SupplierName],c.[ZoneName],c.[CustomerName]
ORDER BY 1,2,3,4;
