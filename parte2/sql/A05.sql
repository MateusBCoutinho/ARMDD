-- Vendas no último dia de cada mês
SELECT p.[CategoryName] AS [Product_CategoryName],
 p.[ProductName] AS [Product_ProductName],
 d.[YearMonth] AS [Date_YearMonth],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[IsMonthEnd] IN (1)
GROUP BY p.[CategoryName],p.[ProductName],d.[YearMonth]
ORDER BY 1,2,3;
