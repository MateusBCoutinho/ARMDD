-- Peso do frete por zona
SELECT c.[ZoneName] AS [Customer_ZoneName],
 c.[City] AS [Customer_City],
 SUM(f.ShippingAmountEUR)/NULLIF(SUM(f.NetAmountEUR),0) AS [Peso frete],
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
GROUP BY c.[ZoneName],c.[City]
ORDER BY 1,2;
