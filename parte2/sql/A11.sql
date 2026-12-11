-- Evolucao mensal das vendas
SELECT d.[CalendarYear] AS [Date_CalendarYear],
 d.[YearQuarter] AS [Date_YearQuarter],
 d.[YearMonth] AS [Date_YearMonth],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR],
 SUM(f.ShippingAmountEUR) AS [Frete EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY d.[CalendarYear],d.[YearQuarter],d.[YearMonth]
ORDER BY 1,2,3;
