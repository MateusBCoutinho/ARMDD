from pathlib import Path
import hashlib,json,os,shutil
from pypdf import PdfReader
import pdfplumber
from PIL import Image,ImageDraw
ROOT=Path(__file__).resolve().parents[2];out=Path(os.environ['ARMDD_RENDER_DIR']) if 'ARMDD_RENDER_DIR' in os.environ else ROOT/'tmp/pdfs/final'
p=ROOT/'output/pdf/1201428_Relatorio_Final.pdf';reader=PdfReader(p)
text='\n'.join(x.extract_text() or '' for x in reader.pages)
assert '{{' not in text and '\ufffd' not in text
assert all(f'A{i:02d}' in text for i in range(1,21))
bad=[]
with pdfplumber.open(p) as doc:
 for n,page in enumerate(doc.pages,1):
  for c in page.chars:
   if c['x0']<35 or c['x1']>page.width-30 or c['top']<15 or c['bottom']>page.height-15:bad.append((n,c['text']))
assert not bad,bad[:30]
for start in range(0,len(reader.pages),6):
 sheet=Image.new('RGB',(1380,1320),'#ddd');draw=ImageDraw.Draw(sheet)
 for j in range(min(6,len(reader.pages)-start)):
  im=Image.open(out/f'page-{start+j+1:02d}.png').convert('RGB');im.thumbnail((435,620))
  x=10+j%3*460;y=10+j//3*660;draw.text((x,y),str(start+j+1),fill='black');sheet.paste(im,(x,y+20))
 sheet.save(out/f'contact-{start//6+1}.jpg',quality=90)
assert 'Mateus Coutinho' in text and 'FactInvoiceTotals' in text and 'ChiefEmployeeKey' in text
assert 'IsInvoiceComplete' not in text and 'ACCEPT/PARTIAL/REJECT' not in text
pages=[page.extract_text() or '' for page in reader.pages]
model_page=next(i for i,page in enumerate(pages) if 'Modelo em estrela com os principais atributos' in ' '.join(page.split()) and 'ChiefEmployeeKey' in page)
assert all(590 <= float(page.mediabox.width) <= 600 and 835 <= float(page.mediabox.height) <= 845 for page in reader.pages)
assert any('Processo, granularidade e dimensões' in page for page in pages[max(0,model_page-2):model_page+1])
assert any('Hierarquias e medidas' in page for page in pages[model_page:model_page+3])
assert 'Anexo D' not in text
authors=json.loads((ROOT/'parte2/config/autores.json').read_text(encoding='utf-8'))['autores']
filename='_'.join(author['numero'] for author in authors)+'.pdf'
delivery=ROOT/'output/entrega2'/filename
delivery.parent.mkdir(parents=True,exist_ok=True)
shutil.copyfile(p, delivery)
report={'pages':len(reader.pages),'bounds':'PASS','analyses_present':20,'unresolved_placeholders':False,
        'model_page':model_page+1,'sha256':hashlib.sha256(delivery.read_bytes()).hexdigest()}
(ROOT/'parte2/evidence/pdf_qa.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
print(report)
