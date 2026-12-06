"""Render a compact monochrome report figure from the full physical model."""
from io import BytesIO
from pathlib import Path
import re

from pypdf import PdfReader
from reportlab.lib.colors import black, white
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.pdfgen.canvas import Canvas

ROOT = Path(__file__).resolve().parents[2]
WIDTH, HEIGHT = 461, 313
LEFT = ('DimDate', 'DimCustomer', 'DimProduct')
RIGHT = ('DimSupplier', 'DimEmployee', 'DimCurrency', 'DimBranch')
FIELDS = {
    'DimDate': ('DateKey', 'FullDate', 'CalendarYear', 'MonthNumber', 'ISOYearWeek', 'Season'),
    'DimCustomer': ('CustomerKey', 'CustomerName', 'CustomerType', 'ZoneName', 'City', 'CountryCode'),
    'DimProduct': ('ProductKey', 'ProductReference', 'ProductName', 'FamilyName', 'CategoryName'),
    'DimSupplier': ('SupplierKey', 'SupplierName', 'ZoneName', 'CountryCode'),
    'DimEmployee': ('EmployeeKey', 'EmployeeName', 'EmployeeGroup', 'Department', 'ChiefNumber', 'ChiefEmployeeKey'),
    'DimCurrency': ('CurrencyKey', 'CurrencyCode', 'MinorUnits'),
    'DimBranch': ('BranchKey', 'BranchCode', 'BranchName', 'City', 'CountryCode'),
    'FactSales': (
        'SourceSystem', 'InvoiceLineId', 'InvoiceId',
        'InvoiceDateKey', 'PaymentDateKey', 'FxRateDateKey',
        'CustomerKey', 'ProductKey', 'SupplierKey', 'EmployeeKey', 'CurrencyKey', 'BranchKey',
        'Quantity', 'EURPerUnit', 'NetAmountEUR', 'VatAmountEUR', 'ShippingAmountEUR',
        'GrossAmountEUR', 'AmountBeforeVatEUR', 'TotalAmountEUR',
    ),
    'FactInvoiceTotals': ('SourceSystem', 'InvoiceId', 'NetAmountEUR', 'VatAmountEUR', 'ShippingAmountEUR', 'TotalAmountEUR'),
}
ROW, HEADER = 9.6, 17
BODY_FONT, TYPE_FONT = 8.3, 8.0


def read_model():
    model = (ROOT / 'parte2/docs/diagramas/modelo.puml').read_text(encoding='utf-8')
    tables = {}
    for table, block in re.findall(r'entity (\w+) \{\n(.*?)\n\}', model, re.S):
        rows = {
            col: (datatype, next((tag for tag in tags.split(', ') if tag in {'PK', 'FK'}), ''))
            for col, datatype, tags in re.findall(r'^\s*\*?\s*(\w+) : ([^ \n]+) \[([^\n]+)\]$', block, re.M)
        }
        tables[table] = {field: rows[field] for field in FIELDS[table]}
    if set(tables) != set(FIELDS):
        raise ValueError('A figura deve incluir as nove tabelas físicas.')
    return tables


def box_height(rows):
    return HEADER + ROW * len(rows) + 3


def stack(names, tables, x, width, top, gap):
    boxes = {}
    for name in names:
        boxes[name] = (x, top, width)
        top -= box_height(tables[name]) + gap
    if top + gap < 1:
        raise ValueError('O diagrama excede a altura da figura.')
    return boxes


def box(canvas, name, rows, x, top, width):
    height = box_height(rows)
    canvas.setLineWidth(0.55)
    canvas.setFillColor(white)
    canvas.rect(x, top - height, width, height, fill=1, stroke=1)
    canvas.line(x, top - HEADER, x + width, top - HEADER)
    canvas.setFillColor(black)
    canvas.setFont('Times-Bold', 10)
    canvas.drawString(x + 5, top - 11.5, name)

    labels = {field: f'{key} {field}' if key else field for field, (_, key) in rows.items()}
    names_width = max(stringWidth(labels[field], 'Times-Bold' if key else 'Times-Roman', BODY_FONT)
                      for field, (_, key) in rows.items())
    type_x = x + 5 + names_width + 8
    if type_x + max(stringWidth(datatype, 'Times-Roman', TYPE_FONT) for datatype, _ in rows.values()) > x + width - 4:
        raise ValueError(f'Os campos excedem a largura de {name}.')
    for idx, (field, (datatype, key)) in enumerate(rows.items()):
        baseline = top - HEADER - (idx + 0.81) * ROW
        canvas.setFont('Times-Bold' if key else 'Times-Roman', BODY_FONT)
        canvas.drawString(x + 5, baseline, labels[field])
        canvas.setFont('Times-Roman', TYPE_FONT)
        canvas.drawString(type_x, baseline, datatype)


def connect(canvas, dimension_x, dimension_y, fact_x, fact_y):
    direction = 1 if dimension_x < fact_x else -1
    canvas.setLineWidth(0.55)
    path = canvas.beginPath()
    path.moveTo(dimension_x, dimension_y)
    span = abs(fact_x - dimension_x) * 0.5 * direction
    path.curveTo(dimension_x + span, dimension_y, fact_x - span, fact_y, fact_x, fact_y)
    canvas.drawPath(path)
    canvas.setFont('Times-Roman', 7)
    canvas.drawCentredString(dimension_x + 4 * direction, dimension_y + 6, '1')
    canvas.drawCentredString(fact_x - 4.5 * direction, fact_y + 3, 'N')


def diagram(tables):
    buffer = BytesIO()
    canvas = Canvas(buffer, pagesize=(WIDTH, HEIGHT))
    left_x, middle_x, right_x = 1, 147, 318
    left_width, middle_width, right_width = 126, 150, 142
    fact_top = HEIGHT - 2
    totals_top = fact_top - box_height(tables['FactSales']) - 11
    boxes = stack(LEFT, tables, left_x, left_width, HEIGHT - 3, 15)
    boxes.update(stack(RIGHT, tables, right_x, right_width, HEIGHT - 3, 12))
    boxes['FactSales'] = middle_x, fact_top, middle_width
    boxes['FactInvoiceTotals'] = middle_x, totals_top, middle_width

    for names, fact_x, first_y, gap in ((LEFT, middle_x, fact_top - 35, 61),
                                         (RIGHT, middle_x + middle_width, fact_top - 35, 45)):
        for idx, name in enumerate(names):
            x, top, width = boxes[name]
            dimension_x = x + width if x < fact_x else x
            connect(canvas, dimension_x, top - box_height(tables[name]) / 2, fact_x, first_y - idx * gap)
    for name, (x, top, width) in boxes.items():
        box(canvas, name, tables[name], x, top, width)
    canvas.showPage()
    canvas.save()
    buffer.seek(0)
    return buffer


def render(output):
    tables = read_model()
    pdf = diagram(tables)
    text = PdfReader(pdf).pages[0].extract_text()
    if any(name not in text or any(field not in text for field in rows) for name, rows in tables.items()):
        raise ValueError('A figura apresenta uma tabela ou um atributo em falta.')
    output.write_bytes(pdf.getvalue())
