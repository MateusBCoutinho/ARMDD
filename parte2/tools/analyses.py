"""Twenty analytical requirements: one definition drives SQL, DAX and report pages."""
BASE={
 'Vendas sem IVA EUR':'SUM(FactSales[NetAmountEUR])',
 'IVA EUR':'SUM(FactSales[VatAmountEUR])',
 'IVA pago EUR':'CALCULATE([IVA EUR], USERELATIONSHIP(FactSales[PaymentDateKey], DimDate[DateKey]))',
 'IVA faturado EUR':'[IVA EUR]',
 'Vendas produtos com IVA EUR':'SUM(FactSales[GrossAmountEUR])',
 'Frete EUR':'SUM(FactSales[ShippingAmountEUR])',
 'Total faturado EUR':'SUM(FactSales[TotalAmountEUR])',
 'Quantidade':'SUM(FactSales[Quantity])',
 'Faturas':'COUNTROWS(SUMMARIZE(FactSales, FactSales[SourceSystem], FactSales[InvoiceId]))',
 'Ticket medio EUR':'DIVIDE([Total faturado EUR], [Faturas])',
 'Preco medio ponderado EUR':'DIVIDE([Vendas sem IVA EUR], [Quantidade])',
 'Peso frete':'DIVIDE([Frete EUR], [Vendas sem IVA EUR])',
 'IVA efetivo':'DIVIDE([IVA EUR], [Vendas sem IVA EUR])',
 'Quota categoria':'DIVIDE([Vendas sem IVA EUR], CALCULATE([Vendas sem IVA EUR], ALL(DimProduct[CategoryName])))'
}
SQL_MEASURE={
 'Vendas sem IVA EUR':'SUM(f.NetAmountEUR)','IVA EUR':'SUM(f.VatAmountEUR)',
 'Vendas produtos com IVA EUR':'SUM(f.GrossAmountEUR)',
 'Frete EUR':'SUM(f.ShippingAmountEUR)','Total faturado EUR':'SUM(f.TotalAmountEUR)',
 'Quantidade':'SUM(f.Quantity)','Faturas':'COUNT(DISTINCT f.InvoiceId)',
 'Ticket medio EUR':'SUM(f.TotalAmountEUR)/NULLIF(COUNT(DISTINCT f.InvoiceId),0)',
 'Preco medio ponderado EUR':'SUM(f.NetAmountEUR)/NULLIF(SUM(f.Quantity),0)',
 'Peso frete':'SUM(f.ShippingAmountEUR)/NULLIF(SUM(f.NetAmountEUR),0)',
 'IVA efetivo':'SUM(f.VatAmountEUR)/NULLIF(SUM(f.NetAmountEUR),0)',
 'Quota categoria':'SUM(f.NetAmountEUR)/NULLIF(SUM(SUM(f.NetAmountEUR)) OVER(),0)'
}
ALIASES={'DimDate':'d','DimCustomer':'c','DimProduct':'p','DimSupplier':'s','DimEmployee':'e','DimCurrency':'m','DimBranch':'b'}
JOIN='''FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey'''
def field(t,c):return (t,c)
def A(i,title,rows,cols,measures,filters=None,note='',optional=False):
 return dict(id=i,title=title,rows=rows,cols=cols,measures=measures,filters=filters or [('DimDate','CalendarYear',[2025])],note=note,optional=optional)
ANALYSES=[
A(1,'Vendas por zona e categoria',[field('DimCustomer','ZoneName')],[field('DimProduct','CategoryName')],['Vendas produtos com IVA EUR'],[('DimDate','CalendarYear',[2025]),('DimDate','HalfYear',[1])]),
A(2,'Frete por cidade e família',[field('DimCustomer','City')],[field('DimProduct','FamilyName')],['Frete EUR'],[('DimDate','YearMonth',[202502])],note='Frete imputado à linha; parcelas rejeitadas conservadas no ledger.'),
A(3,'Quantidades por fornecedor e funcionário',[field('DimSupplier','SupplierName')],[field('DimEmployee','EmployeeName')],['Quantidade'],[('DimDate','YearQuarter',[20251])]),
A(4,'Vendas e IVA por cliente e funcionário',[field('DimCustomer','CustomerName')],[field('DimEmployee','EmployeeName')],['Vendas sem IVA EUR','IVA pago EUR','IVA faturado EUR'],note='Vendas e IVA faturado pela data da fatura. IVA pago pela data de pagamento registada, sem inferir a entrega do imposto ao Estado.'),
A(5,'Vendas no último dia de cada mês',[field('DimProduct','CategoryName'),field('DimProduct','ProductName')],[field('DimDate','YearMonth')],['Vendas produtos com IVA EUR'],[('DimDate','CalendarYear',[2025]),('DimDate','IsMonthEnd',[True])],note='Cada coluna representa um mês de 2025 com vendas publicadas no último dia. Expandir a categoria para ver os produtos.'),
A(6,'Norte na semana ISO 14',[field('DimProduct','FamilyName'),field('DimProduct','ProductName')],[],['Vendas produtos com IVA EUR'],[('DimDate','ISOYearWeek',[202514]),('DimCustomer','ZoneName',['Norte'])],note='Semana ISO 14 de 2025; expandir Família → Produto.'),
A(7,'Quantidades no primeiro quadrimestre',[field('DimCustomer','CustomerType'),field('DimCustomer','CustomerName')],[field('DimProduct','ProductName')],['Quantidade'],[('DimDate','CalendarYear',[2025]),('DimDate','FourMonthPeriod',[1])],note='Recolher Cliente → Tipo; a matriz não inclui níveis superiores a Tipo.'),
A(8,'IVA na primavera',[field('DimCustomer','City')],[field('DimProduct','FamilyName')],['IVA EUR'],[('DimDate','CalendarYear',[2025]),('DimDate','Season',['Primavera'])],note='Convenção meteorológica: 1 de março a 31 de maio.'),
A(9,'Líquido por cliente e período',[field('DimCustomer','ZoneName'),field('DimCustomer','CustomerName')],[field('DimDate','YearQuarter'),field('DimDate','YearMonth')],['Vendas sem IVA EUR'],[('DimDate','CalendarYear',[2025]),('DimProduct','CategoryName',['Ar','Cordas','Membranas'])],note='Roll-up limitado a Zona e Trimestre; sem frete nem IVA.'),
A(10,'Vendas em dias úteis no segundo trimestre',[field('DimSupplier','ZoneName'),field('DimSupplier','SupplierName')],[field('DimCustomer','ZoneName'),field('DimCustomer','CustomerName')],['Vendas produtos com IVA EUR','Quantidade'],[('DimDate','YearQuarter',[20252]),('DimDate','IsWeekend',[False]),('DimProduct','FamilyName',['Acessórios','Artigos de Pilhas'])],note='Segunda a sexta-feira. Expandir as zonas até ao fornecedor ou cliente.'),
A(11,'Evolução mensal das vendas',[field('DimDate','CalendarYear'),field('DimDate','YearQuarter'),field('DimDate','YearMonth')],[],['Vendas produtos com IVA EUR','Frete EUR'],optional=True),
A(12,'Produtos e volume de vendas',[field('DimProduct','CategoryName'),field('DimProduct','ProductName')],[],['Vendas sem IVA EUR','Quantidade'],optional=True,note='Comparação de valor e volume em níveis de categoria e produto.'),
A(13,'Valor médio por tipo de cliente',[field('DimCustomer','CustomerType'),field('DimCustomer','CustomerName')],[],['Ticket medio EUR','Faturas'],optional=True,note='Total faturado / faturas distintas; não usar a média dos valores das linhas.'),
A(14,'Peso do frete por zona',[field('DimCustomer','ZoneName'),field('DimCustomer','City')],[],['Peso frete','Frete EUR'],optional=True),
A(15,'Preço médio ponderado por família',[field('DimProduct','FamilyName'),field('DimProduct','ProductName')],[],['Preco medio ponderado EUR','Quantidade'],optional=True),
A(16,'Desempenho mensal por funcionário',[field('DimEmployee','Department'),field('DimEmployee','EmployeeName')],[field('DimDate','YearMonth')],['Vendas sem IVA EUR','Faturas'],optional=True),
A(17,'Fornecedores e famílias vendidas',[field('DimSupplier','ZoneName'),field('DimSupplier','SupplierName')],[field('DimProduct','FamilyName')],['Quantidade'],optional=True,note='Fornecedor principal conhecido do produto; não o fornecedor de um lote de compra.'),
A(18,'IVA efetivo por categoria e trimestre',[field('DimProduct','CategoryName'),field('DimProduct','ProductName')],[field('DimDate','YearQuarter')],['IVA efetivo','IVA EUR'],optional=True,note='A taxa efetiva divide o IVA total pelo valor líquido total de cada grupo. Expandir a categoria para ver a taxa por produto.'),
A(19,'Contributo de cada categoria',[field('DimProduct','CategoryName')],[],['Quota categoria','Vendas sem IVA EUR'],optional=True,note='Percentagem do líquido publicado em 2025; respeita restantes filtros.'),
A(20,'Faturação mensal por documento',[field('DimDate','YearQuarter'),field('DimDate','YearMonth')],[],['Faturas','Total faturado EUR','Ticket medio EUR'],optional=True,note='Apenas documentos completos publicados. Documentos rejeitados constam da auditoria ETL.')
]
def dax_literal(v):
 if isinstance(v,bool):return 'TRUE()' if v else 'FALSE()'
 return '"'+v.replace('"','""')+'"' if isinstance(v,str) else str(v)
def filtered_measure(a,m):
 filters=[f"KEEPFILTERS({t}[{c}] IN {{ {', '.join(dax_literal(v) for v in vs)} }})" for t,c,vs in a['filters']]
 return 'CALCULATE(['+m+'], '+', '.join(filters)+')'
def sql_query(a):
 fields=list(dict.fromkeys(a['rows']+a['cols']))
 groups=[ALIASES[t]+'.['+c+']' for t,c in fields]
 sel=[expr+' AS ['+t[3:]+'_'+c+']' for (t,c),expr in zip(fields,groups)]
 if a['id']==4:
  sel += ['SUM(CASE WHEN d.CalendarYear=2025 THEN f.NetAmountEUR END) AS [Vendas sem IVA EUR]',
          'SUM(CASE WHEN pd.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA pago EUR]',
          'SUM(CASE WHEN d.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA faturado EUR]']
  return 'SELECT '+',\n '.join(sel)+'\n'+JOIN+'\nJOIN dbo.DimDate pd ON pd.DateKey=f.PaymentDateKey\nWHERE d.CalendarYear=2025 OR pd.CalendarYear=2025\nGROUP BY '+','.join(groups)+'\nORDER BY 1,2;'
 sel += [SQL_MEASURE[m]+' AS ['+m+']' for m in a['measures']]
 def lit(v):return "N'"+v.replace("'","''")+"'" if isinstance(v,str) else str(int(v))
 where=' AND '.join(ALIASES[t]+'.['+c+'] IN ('+','.join(lit(v) for v in vals)+')' for t,c,vals in a['filters'])
 return 'SELECT '+',\n '.join(sel)+'\n'+JOIN+'\nWHERE '+where+'\nGROUP BY '+','.join(groups)+'\nORDER BY '+','.join(str(i+1) for i in range(len(groups)))+';'
