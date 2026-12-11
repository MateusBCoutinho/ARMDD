-- Fornecedores e familias vendidas
SELECT s.[ZoneName] AS [Supplier_ZoneName],
 s.[SupplierName] AS [Supplier_SupplierName],
 p.[FamilyName] AS [Product_FamilyName],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY s.[ZoneName],s.[SupplierName],p.[FamilyName]
ORDER BY 1,2,3;
