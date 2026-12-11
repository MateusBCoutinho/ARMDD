-- Ticket medio por tipo de cliente
SELECT c.[CustomerType] AS [Customer_CustomerType],
 c.[CustomerName] AS [Customer_CustomerName],
 SUM(f.TotalAmountEUR)/NULLIF(COUNT(DISTINCT f.InvoiceId),0) AS [Ticket medio EUR],
 COUNT(DISTINCT f.InvoiceId) AS [Faturas]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY c.[CustomerType],c.[CustomerName]
ORDER BY 1,2;
