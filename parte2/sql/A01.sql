-- Vendas por zona e categoria
SELECT c.[ZoneName] AS [Customer_ZoneName],
 p.[CategoryName] AS [Product_CategoryName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[HalfYear] IN (1)
GROUP BY c.[ZoneName],p.[CategoryName]
ORDER BY 1,2;
