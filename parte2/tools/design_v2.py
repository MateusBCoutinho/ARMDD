"""Part 2 model after the interim defence. Keep the submitted design separate."""
from design import MODEL as INITIAL_MODEL, STAGING as INITIAL_STAGING, IN_SCOPE, NATURAL_KEYS, c

MODEL = {name: list(columns) for name, columns in INITIAL_MODEL.items()}
STAGING = dict(INITIAL_STAGING)
STAGING['dq.Warning'] = [
    ({'RejectId':'WarningId','RejectedAt':'RecordedAt'}.get(name,name),typ,nullable,desc)
    for name,typ,nullable,desc in INITIAL_STAGING['dq.Reject']
]
MODEL['DimSupplier'] = [
    (name,typ,nullable,scd,'suplliers.zone -> zones.code; zona inválida fica NULL e gera aviso.' if name=='ZoneCode' else desc)
    for name,typ,nullable,scd,desc in MODEL['DimSupplier']
]
FACT_KEY = ('SourceSystem', 'InvoiceLineId')
MODEL['DimEmployee'].append(c('ChiefEmployeeKey', 'int', 'S', 'Tec.',
    'FK para DimEmployee.EmployeeKey na data de início da versão do subordinado.'))
MODEL['FactSales'] = [
    column for column in MODEL['FactSales']
    if column[0] not in ('SalesKey', 'IsInvoiceComplete', 'SourceSystem', 'InvoiceLineId', 'RecordHash')
]
MODEL['FactSales'][:0] = [
    c('SourceSystem', 'smallint', 'N', '-', 'Primeira coluna da chave primária composta.'),
    c('InvoiceLineId', 'varchar(25)', 'N', '-', 'Identificador original da linha. Segunda coluna da chave primária.'),
]
MODEL['FactSales'].append(c('RecordHash', 'binary(32)', 'N', '-', 'Hash dos dados de negócio e das FKs.'))
for currency in ('Original', 'EUR'):
    for name, formula in [
        ('GrossAmount', 'Líquido + IVA, sem frete.'),
        ('AmountBeforeVat', 'Líquido + frete, sem IVA.'),
        ('TotalAmount', 'Líquido + IVA + frete.'),
    ]:
        MODEL['FactSales'].append(c(name + currency, 'decimal(28,6)', 'N', '-', formula + ' Calculado no ETL.'))
INVOICE_AMOUNTS = [
    column for column in MODEL['FactSales']
    if column[0].startswith(('NetAmount', 'VatAmount', 'ShippingAmount', 'GrossAmount', 'AmountBeforeVat', 'TotalAmount'))
]
INVOICE_MODEL = {
    'FactInvoiceTotals': [MODEL['FactSales'][0], next(col for col in MODEL['FactSales'] if col[0]=='InvoiceId'), *INVOICE_AMOUNTS],
}
STAGING['dq.InvoiceDecision'] = [
    (name, typ, nullable, {'Decision': 'ACCEPT ou REJECT.', 'ValidatedLines': 'Linhas autorizadas para publicação.'}.get(name, desc))
    for name, typ, nullable, desc in INITIAL_STAGING['dq.InvoiceDecision']
]
