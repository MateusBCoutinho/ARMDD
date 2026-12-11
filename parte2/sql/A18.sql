-- IVA efetivo por categoria e trimestre
SELECT p.[CategoryName] AS [Product_CategoryName],
 p.[ProductName] AS [Product_ProductName],
 d.[YearQuarter] AS [Date_YearQuarter],
 SUM(f.VatAmountEUR)/NULLIF(SUM(f.NetAmountEUR),0) AS [IVA efetivo],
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
GROUP BY p.[CategoryName],p.[ProductName],d.[YearQuarter]
ORDER BY 1,2,3;
