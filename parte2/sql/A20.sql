-- Faturação mensal por documento
SELECT d.[YearQuarter] AS [Date_YearQuarter],
 d.[YearMonth] AS [Date_YearMonth],
 COUNT(DISTINCT f.InvoiceId) AS [Faturas],
 SUM(f.TotalAmountEUR) AS [Total faturado EUR],
 SUM(f.TotalAmountEUR)/NULLIF(COUNT(DISTINCT f.InvoiceId),0) AS [Ticket medio EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY d.[YearQuarter],d.[YearMonth]
ORDER BY 1,2;
