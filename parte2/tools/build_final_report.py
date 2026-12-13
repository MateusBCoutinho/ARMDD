from pathlib import Path
import csv,json,subprocess,shutil,sys,tempfile
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'parte1/tools'))
from build_academic import build_text,render_tex,table,esc,LATEX,MIKTEX,sqltype
from analyses import ANALYSES,BASE,filtered_measure
from design_v2 import MODEL,INVOICE_MODEL,FACT_KEY,NATURAL_KEYS
def read(p):return json.loads((ROOT/p).read_text(encoding='utf-8-sig'))
authors=read('parte2/config/autores.json')['autores']
cat=read('parte1/evidence/source_catalog.json');profile=read('parte1/evidence/profile.json')
model={**MODEL,**INVOICE_MODEL}
keys={'FactSales':', '.join(FACT_KEY),'FactInvoiceTotals':'SourceSystem, InvoiceId'}
text,_=build_text(cat,profile,model=model,natural_keys={**NATURAL_KEYS,**keys},primary_keys=keys)
body=text.split('## 8. Conclusão')[0]
refs='## Referências'+text.split('## Referências',1)[1].split('{{APPENDIX}}')[0]
annex=('{{APPENDIX}}'+text.split('{{APPENDIX}}',1)[1]).replace('ACCEPT/PARTIAL/REJECT','ACCEPT/REJECT')

def replace_paragraph(prefix, replacement):
    global body
    paragraphs=body.split('\n\n')
    matches=[i for i,p in enumerate(paragraphs) if p.startswith(prefix)]
    if len(matches)!=1:
        raise ValueError(f'Expected one paragraph starting with {prefix!r}')
    paragraphs[matches[0]]=replacement
    body='\n\n'.join(paragraphs)

replace_paragraph('Este trabalho propõe','Este trabalho implementa o Data Mart de vendas da More Rhythm, SA. O relatório documenta a arquitetura final, a preparação de dados, o modelo dimensional, o carregamento incremental em SQL Server Integration Services (SSIS) e as análises Power BI.')
replace_paragraph('Seguindo Kimball','O desenho segue as quatro decisões de Kimball [R8]. Selecionou-se a faturação de vendas como processo. Fixou-se o grão em uma linha original de fatura, identificada pela PK composta (SourceSystem, InvoiceLineId). Identificaram-se sete dimensões de contexto analítico. Selecionaram-se quantidade e montantes como factos mensuráveis. Duas linhas da mesma fatura podem ter o mesmo produto e as mesmas FKs dimensionais; o identificador original preserva a identidade de cada linha.')
replace_paragraph('As medidas aditivas','As medidas aditivas ao nível da linha incluem quantidade, líquido, IVA e frete imputado. O carregamento calcula também GrossAmount (produtos com IVA e sem frete), AmountBeforeVat (líquido com frete e sem IVA) e TotalAmount (com IVA e frete), em moeda original e EUR. O Power BI agrega estes montantes já calculados. Preço unitário e taxa de câmbio são valores não aditivos. O preço médio ponderado divide o líquido agregado pela quantidade agregada.')
replace_paragraph('O número de faturas','O número de faturas nos cruzamentos por produto é a contagem distinta do par SourceSystem/InvoiceId. FactInvoiceTotals tem grão próprio de uma linha por documento aprovado e PK (SourceSystem, InvoiceId). O ETL grava os totais do documento numa tabela separada para os consultar sem repetir valores pelas linhas. Os montantes originais só são agregáveis em contexto de moeda homogénea.')
replace_paragraph('dq.Reject liga','dq.Reject regista a causa observada e a proveniência. dq.InvoiceDecision reúne a decisão por fatura. Quando uma linha, uma referência obrigatória, o cabeçalho ou a taxa cambial falham, rejeita-se o documento inteiro. As linhas conservam-se em staging para auditoria. Caso a fatura já conste do Data Mart, são retiradas todas as linhas e o total correspondente na transação de publicação.')
replace_paragraph('Por exemplo, bases','Por exemplo, bases 680, 56 e 1 322 somam 2 058. O frete de 51,45 é repartido em 17,00, 1,40 e 33,05. A distribuição conserva o total da fatura. O ledger distingue o valor apurado em staging do conjunto efetivamente publicado, sempre por documento completo.')
replace_paragraph('Para outras moedas','A conversão é uma etapa explícita do ETL, conforme o desenho de múltiplas moedas de Kimball [R9]. Para cada fatura seleciona-se a última taxa positiva até à data da venda, na versão configurada, com idade máxima de sete dias. A ausência de taxa elegível rejeita a fatura. Data, valor e identificador da taxa ficam auditáveis. O ETL ajusta o resíduo a seis casas para reconciliar líquido, IVA e frete também em EUR.')
body=body.replace('DimBranch identifica a unidade que vende:', '{{FX_SCHEMA}}\n\nDimBranch identifica a unidade que vende:')
replace_paragraph('O quadro seguinte liga','O quadro cruza as dez análises obrigatórias com as dimensões e medidas do modelo. As vinte consultas completas e as medidas DAX estão no Anexo C. As dez análises adicionais cobrem evolução, preços ponderados, repartição de frete, contribuição por categoria e indicadores por fatura.')
replace_paragraph('A implementação será aceite','')
body=body.replace('## 6. Preparação da implementação SSIS','## 6. Cargas e configuração SSIS').replace('Operação prevista','Operação').replace('falha rejeita a linha.','falha rejeita a fatura.').replace('Rejeição por linha; não aplicar ABS como correção.','Diagnosticar a linha e rejeitar a fatura.').replace('Só as linhas que passam as regras e têm chaves válidas chegam a work.SalesReady.', 'Só chegam a work.SalesReady as linhas das faturas aprovadas na íntegra.')
body=body.replace('ISOWeek=6, Norte','ISOWeek=14, Norte').replace('2.º trimestre 2025 e fim de semana','2.º trimestre 2025 e dias úteis')
body=body.replace('Acessórios/Amplificadores/Teclados','Acessórios/Artigos de Pilhas')
body=body.replace('2025 e IsMonthEnd=1; com IVA | Categoria -> Produto.', '2025 e IsMonthEnd=1; com IVA | Categoria -> Produto, por mês.')
body=body.replace("2025; líquido e IVA","2025, líquido, IVA pago e faturado").replace("A organização prevista é","O projeto inclui").replace("A materialização deve obter","A materialização usa")
replace_paragraph('As 37 faturas usam','As 37 faturas foram emitidas em euros entre 31 de janeiro e 1 de maio de 2025. Não existem vendas ao fim de semana na amostra. Os resultados do primeiro semestre cobrem apenas as datas disponíveis. A semana ISO 14 tem vendas válidas na zona Norte e a análise A06 permite detalhá-las por família e produto.')
replace_paragraph('| Etapa SSIS |',table(['Alteração observada','Efeito na carga seguinte'],[
 ['Cabeçalho ou linha','01 Extracao relê todas as linhas da fatura.'],
 ['Atributo histórico','03 Dimensoes distingue membros novos, versões a abrir e versões a manter.'],
 ['Taxas ou configuração','04 Vendas reavalia as chaves e os montantes de todas as faturas.'],
 ['Linha já publicada','05 Publicacao compara o conteúdo com a versão persistida e só grava alterações.']]))
body=body.replace("Para a primavera propõe-se","Para a primavera aplica-se").replace("Os lookups são indexados por chave e validade.","Os Lookups usam cache completa e referências filtradas por validade quando há histórico.")
impl=(ROOT/'parte2/docs/implementacao.md').read_text(encoding='utf-8')
prod=read('parte2/evidence/production.json');results=read('parte2/evidence/analyses_results.json');validation=read('parte2/evidence/powerbi_validation.json')
facts=prod['facts'][0]
visual=prod['visual_validation'][0]
impl=impl.replace('{{LOAD_RESULTS}}', f"A carga publicou {facts['Invoices']} faturas completas e {facts['Lines']} linhas, no total de {format(facts['TotalEUR'], ',.3f').replace(',', ' ').replace('.', ',')} EUR.\n\n"+
    f"O fluxo de validação SSIS tratou {visual['CheckedLines']} linhas, identificou {visual['LineIssues']} problemas de linha, resolveu {visual['DatesResolved']} datas e sinalizou {visual['DatesMissing']} datas ausentes do calendário. As decisões por fatura incluem também as restantes verificações do SQL.\n\n"+
    table(['Entidade','Aviso','Registos'],[(r['EntityName'],r['RuleCode'],r['Records']) for r in prod['warnings']]))
body=body.replace('Email preenchido malformado: rejeitar; não apagar o campo para o tornar facultativo.', 'Email malformado: aviso e NULL no destino, preservando o valor original em raw.')
body=body.replace('Par data/hora incompleto ou atualização anterior à criação: rejeitar; preservar os valores raw.', 'Auditoria irregular: aviso em fornecedores e produtos. Nas restantes entidades aplica-se validação bloqueante.')
body=body.replace('um valor preenchido mas incorreto não é apagado para contornar a validação.', 'um contacto inválido gera aviso e fica nulo na dimensão, conservando-se em raw.')
body=body.replace('categories e zones não têm auditoria na base real: são extraídas integralmente, comparadas por chave/hash e propagadas aos produtos, clientes e fornecedores afetados.', 'Categorias, zonas, produtos e fornecedores são extraídos integralmente e comparados por chave e hash. Produtos e fornecedores têm datas de auditoria que podem ser incoerentes.')
assert len(validation)==len(results)==20
assert '00_Master' not in body and '06_Publish' not in body
assert all(v['status']=='PASS' and v['analysis']==r['id'] and v['dax_rows']==v['sql_rows']==r['row_count']
           for v,r in zip(validation,results))
impl=impl.replace('Os scripts 00_schema.sql a 06_visual_validation.sql instalam o esquema, preparam os dados, carregam as dimensões e calculam e publicam os factos. As consultas A01.sql a A20.sql verificam as análises.',table(['Ficheiro','Responsabilidade'],[
 ['00_schema.sql','Bases, esquemas, tabelas, índices, vistas e nove FKs factuais.'],['01_functions.sql','Normalização, similaridade e início de lote.'],['02_prepare.sql','Qualidade, identidades e preparação de dimensões.'],['03_dimensions.sql','Calendário, moeda, SCD1/SCD2 e associação produto-fornecedor.'],['04_sales.sql','Reconciliação, frete, câmbio, ledger e chaves factuais.'],['05_publish.sql','Publicação, auditoria e confirmação de watermarks.'],['06_visual_validation.sql','Vistas, tabelas de decisão, importação cambial e preparação das chaves.'],['A01.sql-A20.sql','Consultas de controlo das vinte análises.']]))
refs+='\n\n[R8] Kimball Group. Four-Step Dimensional Design Process. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/four-4-step-design-process/\n\n[R9] Kimball Group. Multiple Currency Facts. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/multiple-currencies/\n'
full=body+'\n'+impl+'\n'+refs+'\n'+annex

def uml_figure(name, width, caption):
    return (
        r'\par\medskip\noindent\begin{minipage}{\linewidth}\centering'+'\n'
        +r'\includegraphics[width='+width+r'\linewidth]{images/'+name+r'.pdf}'+'\n'
        +r'\makeatletter\def\@captype{figure}\makeatother'+'\n'
        +r'\caption{'+caption+r'}\label{fig:'+name+r'}\end{minipage}\par\medskip'+'\n'
    )

architecture=uml_figure('arquitetura','0.88','Arquitetura da solução em UML. Os componentes indicam quem extrai, transforma e publica os dados. As setas indicam o percurso dos registos e das taxas de câmbio.')
star=uml_figure('modelo_dimensional','1','Modelo em estrela com os principais atributos e tipos SQL, em UML. Cada linha de venda referencia um membro de cada dimensão. A dimensão Data desempenha três papéis. FactInvoiceTotals agrega os valores por documento. O Anexo A contém o dicionário completo.')
fx_schema=uml_figure('cambio','0.90','Internacionalização e câmbio. O diagrama de sequência UML acompanha uma fatura desde a identificação da unidade vendedora até à publicação em EUR ou à rejeição em staging.')
tex=render_tex(full,{'{{ARCHITECTURE}}':architecture,'{{STAR}}':star,'{{FX_SCHEMA}}':fx_schema})
tex+=r'\clearpage\section{Análises multidimensionais e consultas}'+'\n'
editable_analyses=['## Anexo C. Análises multidimensionais e consultas']
tex+=render_tex('As consultas são executadas no Data Mart. Os resultados referem-se às linhas publicadas. Os nomes SQL preservam os identificadores do projeto; os valores exibidos têm arredondamento de apresentação. Os filtros são também aplicados nas medidas DAX de cada página. As consultas contam faturas por InvoiceId porque esta execução tem uma única origem, SourceSystem=1; a medida DAX suporta o par origem/fatura.\n\n'+table(['Análise','Grupos SQL','Grupos DAX'],[(f'A{x["analysis"]:02d}',x['sql_rows'],x['dax_rows']) for x in validation]))
def sql_listing(sql):
    # Expand clauses for readable print without changing SQL semantics.
    sql=sql.replace(',SUM(', ',\n SUM(').replace(',COUNT(', ',\n COUNT(')
    return '\n'.join(sql.splitlines()[1:]) if sql.startswith('--') else sql
for a,r in zip(ANALYSES,results):
    pid=f'A{a["id"]:02d}'
    tex+=r'\par\medskip\noindent\begin{minipage}{\linewidth}\subsection{'+esc(pid+' - '+a['title'])+'}\n'
    filters='; '.join(c+' = '+', '.join(str(x) for x in v) for t,c,v in a['filters'])
    levels=' / '.join(' → '.join(c for t,c in axis) for axis in [a['rows'],a['cols']] if axis)
    desc=('Análise adicional' if a['optional'] else 'Análise requerida')+'. Filtros: '+filters+'. Navegação: '+levels+'. '+a['note']
    tex+=render_tex(desc+'\n\n'+('Sem grupos no subconjunto publicado. Os filtros aplicados não abrangem linhas publicadas.' if not r['rows'] else f'Resultado: {r["row_count"]} grupos no nível mais detalhado.'))
    # SQL aliases are ASCII except measure captions; escaping UTF8 via listings map below.
    sql=(ROOT/'parte2/sql'/f'{pid}.sql').read_text(encoding='utf-8-sig')
    editable_analyses.extend([f'### {pid} - {a["title"]}',desc,'```sql\n'+sql+'```','```text\n'+'\n'.join(pid+' '+m+' = '+filtered_measure(a,m) for m in a['measures'])+'\n```'])
    tex+='\n\\begin{lstlisting}[language=SQL]\n'+sql_listing(sql)+'\n\\end{lstlisting}\n'
    tex+=render_tex('Medidas DAX da página:')
    for m in a['measures']:
        tex+='\n\\begin{lstlisting}\n'+pid+' '+m+' = '+filtered_measure(a,m)+'\n\\end{lstlisting}\n'
    if r['rows']:
        # A compact sample is readable; full result is in the evidence JSON.
        samples=[]
        for row in r['rows'][:3]:samples.append(['; '.join(str(v) for k,v in row.items() if k not in a['measures']),'; '.join(m+': '+str(row[m]) for m in a['measures'])])
        tex+=render_tex(table(['Exemplo de grupo','Valores'],samples))
    tex+=r'\end{minipage}\par'+'\n'
tex+=r'\clearpage\section{Medidas de base DAX}'+'\n'
for name,expr in BASE.items():tex+='\n\\begin{lstlisting}\n'+name+' = '+expr+'\n\\end{lstlisting}\n'
(LATEX/'conteudo_final.tex').write_text(tex,encoding='utf-8')
template=(LATEX/'main.tex').read_text(encoding='utf-8').replace('primeira parte','relatorio final').replace('Conceção de um Data Mart de vendas','Implementação de um Data Mart de vendas').replace('Trabalho Prático - 1.ª parte','Trabalho Prático - Relatório final').replace('conteudo.tex','conteudo_final.tex')
author_lines=r'\\[1mm]'.join(esc(f"{a['nome']} ({a['numero']})") for a in authors)
original_author=authors[0]['nome']+' ('+authors[0]['numero']+')'
assert original_author in template
template=template.replace(original_author,author_lines)
metadata_author=' / '.join(f"{a['nome']} - {a['numero']}" for a in authors)
template=template.replace('/Author (Pedro Sousa - 1201428)',f'/Author ({metadata_author})').replace('Outubro de 2026','Dezembro de 2026')
# Use LaTeX accent macros for pdfLaTeX font encoding.
acc={'á':r"\'a",'à':r'\`a','â':r'\^a','ã':r'\~a','é':r"\'e",'ê':r'\^e','í':r"\'i",'ó':r"\'o",'ô':r'\^o','õ':r'\~o','ú':r"\'u",'ç':r'\c{c}'}
literate=' '.join('{'+k+'}{{'+v+'}}1' for k,v in acc.items())
template=template.replace(r'\begin{document}',r'\usepackage{listings}'+'\n'+r'\lstset{basicstyle=\ttfamily\fontsize{8}{9.5}\selectfont,breaklines=true,columns=fullflexible,keepspaces=true,showstringspaces=false,frame=single,rulecolor=\color{black},literate='+literate+'}\n'+r'\begin{document}')
(LATEX/'final.tex').write_text(template,encoding='utf-8')
out=ROOT/'output/pdf/1201428_Relatorio_Final.pdf'
with tempfile.TemporaryDirectory(prefix='armdd_latex_') as work:
    build=Path(work)
    for name in ('final.tex', 'conteudo_final.tex'):
        shutil.copy2(LATEX/name, build/name)
    shutil.copytree(LATEX/'images', build/'images')
    for _ in range(2):
        cp=subprocess.run([str(MIKTEX/'pdflatex.exe'),'-interaction=nonstopmode','-halt-on-error','-no-shell-escape','final.tex'],cwd=build,capture_output=True)
        if cp.returncode:print(cp.stdout.decode(errors='replace')[-4500:]);raise SystemExit(cp.returncode)
    shutil.copy2(build/'final.log', LATEX/'final.log')
    out.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(build/'final.pdf', out)
edit=full.replace('{{ARCHITECTURE}}','![Arquitetura da solução em UML](diagramas/arquitetura.svg)')
edit=edit.replace('{{STAR}}','![Modelo dimensional em UML](diagramas/modelo_dimensional.svg)')
edit=edit.replace('{{FX_SCHEMA}}','![Internacionalização e câmbio em UML](diagramas/cambio.svg)')
edit=edit.replace('{{FREIGHT}}','Frete da linha = arredondar(frete da fatura × líquido da linha ÷ líquido total da fatura, 6).').replace('{{APPENDIX}}','').replace('{{NEWPAGE}}','')
(ROOT/'parte2/docs/relatorio_final_editavel.md').write_text('# More Rhythm | Relatório final\n\n'+' / '.join(f"{a['nome']} ({a['numero']})" for a in authors)+'\n\n'+edit+'\n\n'+'\n\n'.join(editable_analyses)+'\n',encoding='utf-8')
dictionary=ROOT/'parte2/docs/dicionarios'
dictionary.mkdir(exist_ok=True)
def write_dictionary(name,header,rows):
    with (dictionary/name).open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f,delimiter=';')
        writer.writerow(header)
        writer.writerows(rows)
write_dictionary('mapeamento_destino.csv',['Tabela','Atributo','Tipo SQL','NULL','SCD','Origem e transformação'],((n,*c) for n,cols in model.items() for c in cols))
raw_names=read('parte2/config/source_tables.json')['raw']
write_dictionary('mapeamento_origem_raw.csv',['Tabela fonte','Coluna fonte','Tabela staging','Coluna staging','Tipo SQL'],(
    ('dbo.'+c['table_name'],c['column_name'],'raw.'+raw_names[c['table_name']],c['column_name'],sqltype(c))
    for c in cat['columns'] if c['table_name'] in raw_names))
write_dictionary('dicionario_staging.csv',['Esquema','Tabela','Atributo','Tipo SQL','NULL'],(
    (c['schema_name'],c['table_name'],c['column_name'],sqltype(c)+(' IDENTITY' if c['is_identity'] else ''),'S' if c['is_nullable'] else 'N')
    for c in prod['stage_catalog']))
print(str(out))
