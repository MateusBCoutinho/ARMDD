-- Norte na semana ISO 14
SELECT p.[FamilyName] AS [Product_FamilyName],
 p.[ProductName] AS [Product_ProductName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[ISOYearWeek] IN (202514) AND c.[ZoneName] IN (N'Norte')
GROUP BY p.[FamilyName],p.[ProductName]
ORDER BY 1,2;
