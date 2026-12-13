# More Rhythm | Relatório final

Pedro Sousa (1201428) / Mateus Coutinho (1230567)

## 1. Introdução

Este trabalho implementa o Data Mart de vendas da More Rhythm, SA. O relatório documenta a arquitetura final, a preparação de dados, o modelo dimensional, o carregamento incremental em SQL Server Integration Services (SSIS) e as análises Power BI.

O processo escolhido é a faturação de vendas a clientes. O grão corresponde a uma linha de produto de uma fatura, o nível mais elementar registado na origem. Conservam-se as quantidades, os montantes dos produtos, o IVA e a parcela de frete atribuída a cada linha. Compras e movimentos de stock ficam fora do processo factual: não existe uma ligação entre o lote comprado e a linha vendida que permita atribuir custos históricos ou o fornecedor efetivo desse lote.

O documento foi construído a partir do enunciado e da inspeção da base MoreRhythm fornecida. As decisões são apresentadas uma única vez: o texto explica o modelo e as regras, o Anexo A reúne atributos, tipos e mapeamentos de destino, e o Anexo B especifica a Staging Area e a cópia das fontes. O PDF contém a informação exigida sem depender dos ficheiros auxiliares para definir as tabelas.

## 2. Sistema fonte e análise dos dados

A análise foi efetuada numa cópia da base, preservando os ficheiros distribuídos. O quadro seguinte identifica as nove tabelas que alimentam o Data Mart e as respetivas contagens. Compras, linhas de compras e movimentos de stock existem na origem, mas não são extraídos para este processo. As grafias efetivas dbo.suplliers, products.supplyer, customers.clity e employees.departament são mantidas nas ligações à fonte.

| Origem | Registos | Origem | Registos |
| --- | --- | --- | --- |
| customers | 26 | products | 67 |
| suplliers | 14 | employees | 6 |
| families | 17 | categories | 11 |
| zones | 5 | invoices | 37 |
| invoices_lines | 93 |  |  |

Foram verificadas as 16 relações declaradas na base, sem órfãos observados. Isso não garante qualidade semântica: existem NULL permitidos e relações que não estão declaradas. Em particular, customers.seller não é uma foreign key para employees; o funcionário responsável pela venda é obtido de invoices.employee.

| Problema observado | Resultado | Consequência para o desenho |
| --- | --- | --- |
| Duplicados de clientes | 10/18 exatos; 5/26 e 8/22 aproximados com NIF discordante | Identidade durável, aliases e quarentena de ambiguidades. |
| Produto incompleto/sem fornecedor | 2 sem designação/família/categoria; 12 sem fornecedor, incluindo os 2 | Validar atributos e rejeitar dependências não resolvidas. |
| Cronologia | 8 produtos e 8 fornecedores com atualização anterior à criação | Não inventar timestamps corretos. |
| Sinais e aritmética | 2 quantidades <=0 e 2 preços <0; quatro linhas inconsistentes | Diagnosticar a linha e rejeitar a fatura. |
| Líquido por fatura | 145 vs 140 e 234 vs 239 | Reconciliar por documento; desvios globais anulam-se. |
| Produtos + frete vs base declarada | 2 faturas com desvios 2,50 e 5,00 | Rejeição documental, sem eleger arbitrariamente um total. |
| Contactos/geografia | Email: cliente 5 e funcionários 2/5; cidade em falta no cliente 21 | Distinguir erros de ausências facultativas e entidades genéricas. |

Os dois desvios de líquido por documento, +5 e -5, anulam-se no total: tanto os cabeçalhos como as linhas somam 39 315,800000. Por isso, a reconciliação tem de ser feita primeiro por fatura. Nas duas inconsistências entre produtos, frete e total intermédio não existe evidência para decidir qual campo corrigir. Os documentos são rejeitados, preservando os valores e os motivos em staging.

As 37 faturas foram emitidas em euros entre 31 de janeiro e 1 de maio de 2025. Não existem vendas ao fim de semana na amostra. Os resultados do primeiro semestre cobrem apenas as datas disponíveis. A semana ISO 14 tem vendas válidas na zona Norte e a análise A06 permite detalhá-las por família e produto.

## 3. Arquitetura da solução

A arquitetura separa a preparação dos dados da sua exploração analítica. O SSIS extrai as fontes SQL Server, aplica as regras de integração e carrega o Data Mart. A Staging Area e o Data Mart são bases diferentes no mesmo servidor de destino. O Power BI acede ao modelo dimensional através de vistas de negócio.

![Arquitetura da solução em UML](diagramas/arquitetura.svg)

A Staging Area organiza-se por função: raw conserva os valores extraídos e a sua proveniência; clean guarda dados normalizados elegíveis; work prepara o conjunto de faturas afetadas e as linhas a publicar; dq conserva rejeições e reconciliações; match mantém identidades consolidadas e aliases; ref reúne referências e parametrizações; etl controla execuções e janelas. Os esquemas tornam explícito onde um registo é recebido, validado, rejeitado ou preparado para carregamento, sem criar cópias redundantes no Data Mart.

A extração raw preserva todas as colunas das nove tabelas selecionadas. Os campos excluídos da análise permanecem nesta camada: BBAN não é necessário à análise de vendas; stock, minimum_stock, current_sell_price e last_cost_price não representam medidas históricas da venda. O preço e o IVA históricos provêm das linhas faturadas, não do estado atual do catálogo.

## 4. Modelo dimensional

### 4.1. Processo, granularidade e dimensões

O desenho segue as quatro decisões de Kimball [R8]. Selecionou-se a faturação de vendas como processo. Fixou-se o grão em uma linha original de fatura, identificada pela PK composta (SourceSystem, InvoiceLineId). Identificaram-se sete dimensões de contexto analítico. Selecionaram-se quantidade e montantes como factos mensuráveis. Duas linhas da mesma fatura podem ter o mesmo produto e as mesmas FKs dimensionais; o identificador original preserva a identidade de cada linha.

![Modelo dimensional em UML](diagramas/modelo_dimensional.svg)

O modelo tem sete dimensões: Cliente, Produto, Fornecedor, Funcionário, Data, Moeda e Unidade Vendedora. InvoiceId é uma dimensão degenerada para identificar a fatura. Data desempenha três papéis: faturação, pagamento e referência cambial. No Power BI, a relação ativa por omissão é a data de faturação; os outros papéis são tratados por relações específicas ou medidas que ativem a relação adequada.

As descrições de família e categoria são integradas em DimProduct; a zona integra DimCustomer e DimSupplier. Esta desnormalização simplifica os joins e a navegação. O fornecedor associado ao facto é o fornecedor principal do produto segundo o contexto conhecido, não o fornecedor demonstrado do lote vendido. A associação é conservada em clean.ProductSupplierHistory para não aplicar indiscriminadamente o fornecedor atual às vendas anteriores.

### 4.2. Hierarquias e medidas

| Eixo | Hierarquia / navegação |
| --- | --- |
| Calendário | Ano -> Semestre -> Trimestre -> Mês -> Dia; alternativa Ano -> Quadrimestre -> Mês -> Dia. |
| Semana / estação | Ano ISO -> Semana ISO -> Dia; Ano da estação -> Estação -> Dia. |
| Produto | Categoria -> Produto e Família -> Produto, independentes. |
| Cliente | País -> Zona -> Cidade -> Cliente; alternativa Tipo -> Cliente. |
| Fornecedor | Zona -> Fornecedor; a zona é comercial, não um país. |
| Funcionário / unidade | Departamento -> Funcionário e Grupo -> Funcionário; País da unidade -> Unidade. |

Categoria e família são eixos independentes: a família Acessórios abrange quatro categorias e Rádios abrange duas. Assim, não se define Categoria -> Família -> Produto. Também não se encadeiam semanas dentro de meses ou quadrimestres dentro de trimestres, pois essas relações não são estritas.

As medidas aditivas ao nível da linha incluem quantidade, líquido, IVA e frete imputado. O carregamento calcula também GrossAmount (produtos com IVA e sem frete), AmountBeforeVat (líquido com frete e sem IVA) e TotalAmount (com IVA e frete), em moeda original e EUR. O Power BI agrega estes montantes já calculados. Preço unitário e taxa de câmbio são valores não aditivos. O preço médio ponderado divide o líquido agregado pela quantidade agregada.

O número de faturas nos cruzamentos por produto é a contagem distinta do par SourceSystem/InvoiceId. FactInvoiceTotals tem grão próprio de uma linha por documento aprovado e PK (SourceSystem, InvoiceId). O ETL grava os totais do documento numa tabela separada para os consultar sem repetir valores pelas linhas. Os montantes originais só são agregáveis em contexto de moeda homogénea.

### 4.3. História dimensional e integridade

O Anexo A atribui a cada atributo uma política explícita. T0 conserva identificadores; T1 corrige apresentação ou contacto; T2 preserva contexto analítico, como tipo, segmento, localização, classificação do produto, departamento e chefia [R3]. A opção de tratar nomes como T1 significa que o nome atual é apresentado também nos períodos anteriores; o histórico que se pretende estudar concentra-se nos eixos analíticos identificados.

Uma mudança apenas T1 atualiza esses atributos em todas as versões da entidade. Uma mudança T2 encerra a versão corrente e cria outra com nova surrogate key. Os intervalos são [ValidFrom, ValidTo), com fim aberto em 9999-12-31. Existe unicidade por chave durável e ValidFrom, um índice único filtrado para IsCurrent=1 e validação de intervalos sem sobreposição. Os hashes SHA2_256 dos atributos T1/T2, serializados com nomes e NULL explícitos, identificam alterações. A probabilidade residual de colisão é aceite nesta implementação; não se afirma existir uma segunda comparação coluna a coluna.

Na primeira carga, a origem não fornece os estados anteriores. O primeiro estado válido conhecido é marcado INITIAL_SNAPSHOT e recebe 1900-01-01 como limite convencional, sem afirmar existência histórica desde essa data. Alterações posteriores observadas usam OBSERVED. Quando a atualização da fonte avança, usa-se esse instante; quando o contexto muda sem avanço desse timestamp, usa-se o instante de observação. Um início que não seja posterior ao início da versão corrente faz falhar a carga, sem avançar a watermark. Esta política não reconstrói alterações retroativas nem estados intermédios não observados.

Como invoice_date só tem precisão diária, a versão é resolvida às 00:00 dessa data, segundo a convenção de contexto no início do dia. A hora de inserção não é a hora da venda. Uma maior precisão histórica exige dados de negócio adicionais. Os estados intermédios nunca observados também não podem ser reconstruídos a partir do último timestamp.

As foreign keys dos factos são obrigatórias e devem resolver exatamente uma versão dimensional. Membros desconhecidos não substituem referências incorretas. As chaves -1 e -2 de DimDate reservam ausências legítimas desconhecida/não aplicável; não autorizam transformar uma data errada numa ausência. A data de pagamento é conservada sem inferir estado pago/por pagar, cuja semântica não foi demonstrada.

## 5. Mapeamento, qualidade e transformações

### 5.1. Percurso dos dados e rejeições

O mapeamento fonte -> raw é uma cópia integral por coluna e tipo, especificada no Anexo B. Cada linha recebe identificador raw, lote, origem, instante de extração e hash. Não se aplica DISTINCT nem um INNER JOIN que esconda erros antes de os registar. Os pares de data/hora da auditoria são combinados em datetime2(7), preservando as frações e sem depender do formato regional.

O mapeamento raw -> clean -> Data Mart encontra-se no Anexo A. As descrições de família, categoria e zona são integradas por joins SQL em staging; as identidades de cliente/fornecedor são resolvidas através de match.PartyMap. Só chegam a work.SalesReady as linhas das faturas aprovadas na íntegra. Campos facultativos brancos podem ser normalizados para NULL; um contacto inválido gera aviso e fica nulo na dimensão, conservando-se em raw.

| Regra | Validação e tratamento |
| --- | --- |
| DQ01-DQ03: obrigatório/domínio/referência | Chave, nome ou referência obrigatória em falta, domínio inválido ou membro rejeitado: rejeitar registo/dependência. Exceções só em ref.SpecialParty. |
| DQ04: auditoria | Auditoria irregular: aviso em fornecedores e produtos. Nas restantes entidades aplica-se validação bloqueante. |
| DQ05-DQ07: quantidade/preço/líquido | quantity>0, unit_price>=0 e ABS(quantity*unit_price-line_total)<=0,000001; falha rejeita a fatura. |
| DQ08-DQ09: IVA/documento | IVA não NULL e >=0; somas das linhas conciliadas com o cabeçalho; produtos+frete=base declarada e base+IVA=total final. Falha documental rejeita a fatura. |
| DQ10-DQ11: identidade/contacto | Candidatos contraditórios: rejeitar grupo ambíguo. Email malformado: aviso e NULL no destino, preservando o valor original em raw. |
| DQ12-DQ14: câmbio/frete/SCD | Taxa admissível e positiva; frete não negativo e imputação reconciliada; exatamente uma versão dimensional elegível, sem intervalos inválidos. |
| DQ15-DQ17: normalização/ausências/chefia | TRIM e espaços; EURO->EUR; branco facultativo->NULL; validar chefia sem ciclos, permitindo NULL no topo. |

ref.SpecialParty identifica explicitamente os clientes 2/20 e fornecedores 3/13 como entidades genéricas da amostra. A ausência de NIF/localização nestes registos não é tratada como o mesmo erro num cliente empresarial comum. Uma cidade em falta no cliente 21, por exemplo, não é inventada a partir da morada. Domínios e exceções são versionados, em vez de ficarem dispersos pelas tarefas.

dq.Reject regista a causa observada e a proveniência. dq.InvoiceDecision reúne a decisão por fatura. Quando uma linha, uma referência obrigatória, o cabeçalho ou a taxa cambial falham, rejeita-se o documento inteiro. As linhas conservam-se em staging para auditoria. Caso a fatura já conste do Data Mart, são retiradas todas as linhas e o total correspondente na transação de publicação.

### 5.2. Deduplicação de entidades

A comparação usa chaves de nome e morada sem diferenças de caixa, acentos e pontuação não significativa, preservando a grafia de apresentação. Branco, número fiscal genérico e contacto ausente não constituem evidência de igualdade. A primeira passagem trata correspondências exatas; a segunda usa similaridade normalizada de Levenshtein, calculada em SQL, com blocos por identificador fiscal ou prefixos de nome/morada. Fuzzy Grouping constitui uma alternativa disponibilizada pelo SSIS [R5]; a opção por SQL torna a regra explícita e reproduzível.

Os clientes 10/18 têm atributos de negócio iguais e podem ser consolidados automaticamente numa identidade durável. Os números operacionais permanecem como aliases em match.PartyMap. O menor número operacional do grupo aceite é o representante. A identidade durável persistida não muda entre execuções; a associação de dois grupos já existentes e incompatíveis é rejeitada.

Os pares 5/26 e 8/22 têm nomes/moradas semelhantes, mas números fiscais diferentes. São candidatos ambíguos: não se decide por adivinhação qual NIF corrigir, nem se carregam ambos como entidades distintas. Os membros e as linhas dependentes são rejeitados até resolução autorizada. Uma fusão aproximada automática exige identificador fiscal informativo concordante, sem contradições. Os limiares iniciais são 0,90 no nome e 0,85 na morada; admite-se também nome >=0,80 quando a morada normalizada é exatamente igual. Esta segunda regra permite sinalizar o par 5/26, cuja similaridade de nome é 0,8333. Os limiares principais são configuráveis; a exceção é versionada no SQL. As correspondências comparam novos/alterados com o universo persistente, não apenas registos do mesmo lote.

### 5.3. Frete e reconciliação documental

O frete do cabeçalho é distribuído proporcionalmente ao valor líquido de todas as linhas originais de uma fatura consistente. Repetir shipping_cost em cada linha provocaria dupla contagem. A imputação é uma regra analítica, não uma medida observada de peso ou volume transportado [R4].

Frete da linha = arredondar(frete da fatura × líquido da linha ÷ líquido total da fatura, 6).

A diferença de arredondamento é atribuída à linha de maior valor líquido, com desempate por InvoiceLineId em ordenação binária estável. Usa-se cálculo decimal com seis casas no resultado. Com base zero e frete zero, todas as parcelas são zero; base zero com frete positivo origina rejeição, sem mudar arbitrariamente o denominador.

Por exemplo, bases 680, 56 e 1 322 somam 2 058. O frete de 51,45 é repartido em 17,00, 1,40 e 33,05. A distribuição conserva o total da fatura. O ledger distingue o valor apurado em staging do conjunto efetivamente publicado, sempre por documento completo.

O IVA histórico é o valor faturado em invoices_lines.line_vat. A taxa atual do produto serve apenas para diagnóstico. Na amostra, a soma do IVA das linhas coincide com o cabeçalho e não há evidência de IVA adicional sobre o frete. Não se introduz uma regra fiscal externa a partir do nome total_for_vat. Uma futura componente de IVA do frete terá de ser identificada na fonte e modelada explicitamente.

### 5.4. Internacionalização e câmbio

DimCurrency identifica a moeda real da fatura; o alias EURO é normalizado para EUR. Cada montante conserva o valor original e o equivalente EUR. EURPerUnit significa euros por unidade da moeda original, logo montante_EUR = montante_original * EURPerUnit. Para EUR, a taxa é 1, com registo técnico auditável. Não existem transações GBP nem taxas GBP fornecidas nesta amostra.

A conversão é uma etapa explícita do ETL, conforme o desenho de múltiplas moedas de Kimball [R9]. Para cada fatura seleciona-se a última taxa positiva até à data da venda, na versão configurada, com idade máxima de sete dias. A ausência de taxa elegível rejeita a fatura. Data, valor e identificador da taxa ficam auditáveis. O ETL ajusta o resíduo a seis casas para reconciliar líquido, IVA e frete também em EUR.

![Internacionalização e câmbio em UML](diagramas/cambio.svg)

DimBranch identifica a unidade que vende: SEDE_PORTO é uma referência inicial sustentada pela descrição do negócio; uma futura unidade no Reino Unido terá código e país próprios. Moeda, país do cliente e país da unidade são independentes. As zonas 1-4 dos clientes são mapeadas para PT e a zona 5 para ES por referência explícita desta amostra. Para fornecedores, zona comercial e nacionalidade não demonstram país de estabelecimento; esse atributo mantém-se NULL sem informação adicional. O Reino Unido usa GB, sem ser classificado como país da União Europeia.

## 6. Cargas e configuração SSIS

### 6.1. Cargas incrementais e dependências

A carga inicial lê todas as entidades em âmbito. Nas seguintes, as tabelas com auditoria usam uma janela de timestamps combinados, com limite superior fixo por execução e sobreposição inferior parametrizada. A unicidade de negócio e o hash tornam a reexecução idempotente. Categorias, zonas, produtos e fornecedores são extraídos integralmente e comparados por chave e hash. Produtos e fornecedores têm datas de auditoria que podem ser incoerentes.

Uma alteração de cabeçalho ou linha coloca a fatura em work.AffectedInvoice e obriga a reler todas as suas linhas, mesmo que só o cabeçalho tenha novo timestamp. Reconciliam-se novamente os totais e as parcelas de frete. Mudanças de referências/configuração e taxas corrigidas entram no mesmo mecanismo de dependências. Factos históricos mantêm versões dimensionais anteriores, salvo correção temporal expressamente identificada.

A materialização usa uma leitura consistente entre tabelas. Adota-se uma transação de leitura SERIALIZABLE na mesma ligação OLE DB, com RetainSameConnection=True. Pode bloquear escritas concorrentes durante a extração; SNAPSHOT é uma melhoria possível quando a configuração da origem o permitir. Não se usa NOLOCK. A auditoria depende de timestamps corretamente mantidos: escritas com timestamps antigos ou eliminações físicas exigem uma verificação periódica de chaves/hashes. Uma sobreposição de dois segundos, por si só, não garante capturar transações longas ou alterações retrodatadas.

Carregam-se as dimensões antes dos factos. Uma transação de publicação insere/atualiza apenas linhas novas ou alteradas e retira da publicação corrente linhas anteriormente aceites que agora falhem a validação. O snapshot anterior permanece em staging. A watermark só avança após sucesso da extração, das rejeições persistidas e da publicação; uma falha técnica permite repetir o lote sem duplicações. Rejeições de qualidade auditadas não equivalem a falha técnica.

| Alteração observada | Efeito na carga seguinte |
| --- | --- |
| Cabeçalho ou linha | 01 Extracao relê todas as linhas da fatura. |
| Atributo histórico | 03 Dimensoes distingue membros novos, versões a abrir e versões a manter. |
| Taxas ou configuração | 04 Vendas reavalia as chaves e os montantes de todas as faturas. |
| Linha já publicada | 05 Publicacao compara o conteúdo com a versão persistida e só grava alterações. |

Os destinos usam Fast Load e lotes configuráveis; UPDATE/INSERT em conjunto evitam OLE DB Command por registo. Os Lookups usam cache completa e referências filtradas por validade quando há histórico. O perfil é obtido com consultas SQL e cálculos decimais, com resultados agregados em JSON e em etl.Profile. Data Profiling Task é uma alternativa [R6], não um componente declarado como executado nesta solução. Índices adicionais, columnstore e particionamento só serão escolhidos após medir o volume e os tempos reais.

### 6.2. Configuração, referências e repositório

O projeto recebe um ficheiro externo config/projeto.json. Um launcher lê-o, valida os valores e atribui os parâmetros de execução SSIS; Connection Managers e ligações a ficheiros usam expressões, sem caminhos pessoais embutidos nos componentes [R7]. São obrigatórios SourceServer, SourceDatabase, TargetServer, StagingDatabase, DataMartDatabase e ProjectRoot. Staging e Data Mart partilham TargetServer, mas têm nomes de base distintos.

O mesmo ficheiro define as pastas de SQL, SSIS e logs, o ficheiro de taxas, limites do calendário, modo de leitura SERIALIZABLE, sobreposição, lote e versão das regras. Define ainda a versão cambial, MaxFxAgeDays e limiares de correspondência. Paths adicionais são relativos a ProjectRoot ou explicitamente configurados; o caminho do próprio ficheiro é um argumento externo. Moedas, países, entidades especiais, unidades e domínios são referências iniciais versionadas no SQL. Não se elimina automaticamente o histórico raw/dq nesta versão. O ficheiro de taxas contém data, moeda, EURPerUnit, fornecedor e versão, sem cotações inventadas.

As credenciais não são guardadas no repositório. O projeto inclui docs/, ssis/, sql/, config/, powerbi/ e tests/, com os artefactos e decisões acompanhados por commits identificáveis e acesso do docente, segundo a convenção do enunciado. A fonte operacional é apenas lida. Identificadores de lote/taxa entre bases são validados pelo ETL, porque SQL Server não admite foreign keys declarativas entre bases; as relações dimensionais dentro do Data Mart usam foreign keys efetivas.

## 7. Cobertura analítica e validação

O quadro cruza as dez análises obrigatórias com as dimensões e medidas do modelo. As vinte consultas completas e as medidas DAX estão no Anexo C. As dez análises adicionais cobrem evolução, preços ponderados, repartição de frete, contribuição por categoria e indicadores por fatura.

| Nº | Filtro e medida | Detalhe / navegação |
| --- | --- | --- |
| 1 | 1.º semestre 2025; produtos com IVA | Zona do cliente x Categoria. |
| 2 | Fevereiro 2025; frete imputado | Cidade do cliente x Família. |
| 3 | 1.º trimestre 2025; quantidade | Fornecedor x Funcionário. |
| 4 | 2025, líquido, IVA pago e faturado | Cliente x Funcionário. |
| 5 | 2025 e IsMonthEnd=1; com IVA | Categoria -> Produto, por mês. |
| 6 | ISOYear=2025, ISOWeek=14, Norte; com IVA | Família -> Produto. |
| 7 | 1.º quadrimestre 2025; quantidade | Cliente x Produto; roll up só até Tipo no visual. |
| 8 | Primavera 2025; IVA | Cidade do cliente x Família. |
| 9 | 2025; líquido; Ar/Cordas/Membranas | Cliente -> Zona; Mês -> Trimestre no visual. |
| 10 | 2.º trimestre 2025 e dias úteis; com IVA e quantidade; Acessórios/Artigos de Pilhas | Zona fornecedor -> Fornecedor; Zona cliente -> Cliente. |

Adota-se semana ISO, identificada por ISOYear/ISOWeek. Para a primavera aplica-se a convenção meteorológica do hemisfério norte, de 1 de março a 31 de maio; esta fronteira não está definida no enunciado e constitui uma convenção explícita do projeto. O calendário inclui ano civil, semestre, trimestre, quadrimestre, semana ISO, estação, fim de semana e último dia do mês. Na análise de estações, SeasonYear identifica o ano em que a estação começa, permitindo representar o inverno que atravessa anos.




## 8. Implementação e execução

### 8.1. Organização do projeto

A solução MoreRhythm.sln tem um pacote de arranque, Main.dtsx. Cinco Sequence Containers agrupam as etapas do Control Flow. Cada etapa exige o sucesso da anterior. Há 18 Data Flows. O projeto foi compilado no Visual Studio 2022 para SQL Server 2022. As 34 tarefas e os cinco contentores do Control Flow, bem como a tarefa de OnError, têm DelayValidation=True.

| Etapa | Operação observável no SSIS | Resultado |
| --- | --- | --- |
| 01 Extracao | Nove leituras OLE DB e destinos Fast Load | Dados raw e preparação da área clean. |
| 02 CalendarioCambio | Flat File Source, Derived Column e Conditional Split | Calendário, moedas e taxas externas validadas. |
| 03 Dimensoes | Cinco fluxos SCD com Lookup e Conditional Split | Decisões por membro e atualização do histórico. |
| 04 Vendas | Validação de linha, nove Lookups e Row Count | Chaves, erros de referência e faturas reconciliadas. |
| 05 Publicacao | Lookup e comparação do conteúdo da linha | Inserção, atualização ou manutenção do facto. |

Extrair o ZIP e editar parte2/config/projeto.json com os servidores e os nomes das bases. A origem MoreRhythm deve estar disponível. Escolher duas bases de destino novas para a primeira carga. Abrir parte2/ssis/MoreRhythm.sln por duplo clique. No Visual Studio 2022 com a extensão SSIS, abrir Main.dtsx e premir F5.

A primeira tarefa localiza a solução aberta e chama Run.ps1 pelo Windows PowerShell. Este lê o JSON, cria os destinos e as estruturas SQL em falta na instalação inicial e prepara a janela incremental. Main confirma o lote e partilha a ligação de staging entre as cinco etapas. Cada uma lê BatchSize em etl.Settings para os 41 destinos OLE DB. O tratamento OnError assinala a falha do lote sem avançar a marca de sucesso.

### 8.2. Extração, transformação e publicação

O limite superior da extração é fixado antes da leitura. O hash da configuração inclui o conteúdo do ficheiro de taxas, pelo que a chegada de uma cotação também desencadeia a reavaliação das faturas. Clientes, funcionários, famílias, faturas e linhas usam a janela temporal. Categorias, zonas, produtos e fornecedores são lidos integralmente. Um cabeçalho ou uma linha alterados levam à releitura de todas as linhas do documento. A ligação OLE DB é retida durante a transação SERIALIZABLE. A extração é sequencial para manter uma única leitura coerente.

etl.Prepare normaliza espaços, valida auditoria e referências, regista motivos de rejeição e consolida identidades. Os joins são realizados em SQL, evitando comandos individuais por linha. A correspondência aproximada usa Levenshtein normalizada: 1 - distância/comprimento máximo. São comparados apenas candidatos com NIF igual, prefixo de nome igual ou prefixo de morada igual. A decisão exige os limiares documentados e um NIF informativo concordante. Uma coincidência aproximada com NIF contraditório é rejeitada. A origem preserva sempre a sua grafia; os tokens servem para comparação.

A segunda etapa cria as datas e moedas em falta. A taxa do euro é 1. Para moedas externas, Flat File Source lê o CSV em UTF-8. Derived Column remove espaços e normaliza o código em maiúsculas. Conditional Split separa campos em falta e formatos inválidos. A rotina etl.ImportFx valida as datas, o domínio monetário, a positividade e a unicidade. Uma taxa inválida bloqueia o lote. Uma fatura sem taxa elegível é rejeitada individualmente.

Em 03 Dimensoes os cinco fluxos independentes podem executar até três de cada vez. Um Lookup procura a versão corrente pela chave durável. A saída sem correspondência identifica novos membros. Para os restantes, Conditional Split compara os hashes dos atributos T2. Por exemplo, uma alteração da cidade cria uma nova versão do cliente. Uma correção apenas do nome mantém a versão e atualiza o atributo T1 em todo o histórico.

Cada fluxo alimenta as tabelas New, Version e SameVersion da respetiva entidade no esquema work. A rotina etl.LoadDimensions exige uma única decisão por membro. Numa transação aplica T1, fecha as versões alteradas e insere os membros novos e as versões T2. A primeira versão começa convencionalmente em 1900. O histórico observado não permite reconstituir estados anteriores à primeira carga. A chefia é resolvida no início da versão do funcionário.

O primeiro fluxo de 04 Vendas usa Derived Column para verificar o domínio e a aritmética. Conditional Split separa as linhas com erro e Lookup procura a data de faturação. As três saídas gravam o motivo da linha, a chave da data ou a falta de correspondência no calendário.

A rotina etl.PrepareKeys identifica os candidatos e seleciona a taxa por fatura. O segundo fluxo procura as datas de pagamento e de câmbio, a moeda, o cliente, o produto, o fornecedor, o funcionário e a unidade. As vistas de referência expõem o par chave de negócio e data de venda apenas para versões vigentes nessa data. Assim, uma venda antiga mantém o contexto histórico. Cada Lookup tem uma saída para a primeira referência em falta. Row Count conta as linhas que chegam com as nove chaves a work.ResolvedKeys.

A rotina etl.LoadSales exige uma saída por linha em cada fase. Distribui o frete, converte os montantes e verifica o documento completo. Um erro de referência, de linha ou de cabeçalho bloqueia toda a fatura. O ledger conserva a decisão e os valores apurados. Uma linha com nove chaves ainda pode pertencer a uma fatura rejeitada.

Em 05 Publicacao o Lookup pesquisa o par SourceSystem e InvoiceLineId. Uma linha nova segue para SalesInsert. Nas restantes, Conditional Split compara o hash dos atributos do facto e separa SalesUpdate de SalesKeep. A rotina etl.Publish consome essas decisões por conjunto, retira faturas inválidas e atualiza os totais por documento. A verificação das linhas, dos totais e o avanço das marcas de sucesso pertencem à mesma transação. As chaves estrangeiras permanecem ativas. As dimensões têm uma transação anterior própria.

### 8.3. Scripts entregues

| Ficheiro | Responsabilidade |
| --- | --- |
| 00_schema.sql | Bases, esquemas, tabelas, índices, vistas e nove FKs factuais. |
| 01_functions.sql | Normalização, similaridade e início de lote. |
| 02_prepare.sql | Qualidade, identidades e preparação de dimensões. |
| 03_dimensions.sql | Calendário, moeda, SCD1/SCD2 e associação produto-fornecedor. |
| 04_sales.sql | Reconciliação, frete, câmbio, ledger e chaves factuais. |
| 05_publish.sql | Publicação, auditoria e confirmação de watermarks. |
| 06_visual_validation.sql | Vistas, tabelas de decisão, importação cambial e preparação das chaves. |
| A01.sql-A20.sql | Consultas de controlo das vinte análises. |

A base de staging e o Data Mart são distintos e partilham o servidor de destino. As ligações usam autenticação integrada; não existem palavras-passe no projeto. Todos os caminhos do processo são derivados do ficheiro de configuração. As taxas externas são imutáveis por moeda/data/versão; uma correção requer uma versão nova. O CSV distribuído não contém cotações GBP fictícias.

## 9. Resultados e controlo de qualidade

### 9.1. Cobertura da carga inicial

A carga foi executada sobre a amostra MoreRhythm, com 37 faturas e 93 linhas de origem.

A carga publicou 23 faturas completas e 65 linhas, no total de 30 279,134 EUR.

O fluxo de validação SSIS tratou 93 linhas, identificou 4 problemas de linha, resolveu 89 datas e sinalizou 0 datas ausentes do calendário. As decisões por fatura incluem também as restantes verificações do SQL.

| Entidade | Aviso | Registos |
| --- | --- | --- |
| customers | EMAIL_INVALID | 1 |
| employees | EMAIL_INVALID | 2 |
| products | AUDIT_TIMESTAMP_WARNING | 10 |
| suplliers | AUDIT_TIMESTAMP_WARNING | 8 |

Das 89 linhas com data resolvida, 17 ficaram sem referência válida de cliente e 72 obtiveram as nove chaves. A validação documental excluiu mais sete linhas. As 65 linhas publicadas correspondem a 24 126,800 EUR de produtos, 5 549,164 EUR de IVA e 603,170 EUR de frete. As decisões por fatura ficam em dq.InvoiceDecision, os erros bloqueantes em dq.Reject e os avisos em dq.Warning.

O calendário tem 5 113 datas e dois membros técnicos. A chefia usa uma referência opcional à versão disponível do superior.

Datas de auditoria inválidas de fornecedores e produtos são avisos. Usa-se o instante em que o registo foi observado e comparam-se snapshots completos dessas origens. Emails inválidos e zonas inválidas de fornecedores geram avisos e ficam nulos na dimensão. A área raw conserva os valores de origem. Identidade, referências necessárias e montantes continuam a ser validados.

A consolidação mantém os clientes 10/18 sob uma identidade. Os pares 5/26 e 8/22 permanecem rejeitados por ambiguidade.

Os códigos de qualidade conceptual DQ01-DQ17 da especificação correspondem a famílias de regras. A implementação usa códigos descritivos, como AUDIT_INVALID, DUPLICATE_AMBIGUOUS e SUPPLIER_NOT_VALID, persistidos em dq.Rule/dq.Reject. Vários motivos podem afetar a mesma entidade. Nas linhas factuais é registado o primeiro motivo impeditivo, segundo a ordem de validação, sem afirmar que é o único defeito existente.

### 9.2. Comparação de critérios de qualidade

A comparação usou a mesma origem e bases de destino independentes. A política alternativa publicou 30 faturas e 82 linhas, no valor de 44 351,449 EUR. As 23 faturas da entrega estão nesse conjunto. As sete faturas adicionais tinham 17 linhas e totalizavam 14 072,315 EUR. As duas políticas excluíram as mesmas sete faturas restantes, incluindo as que falharam a reconciliação.

| Causa nas sete faturas adicionais | Faturas | Linhas |
| --- | ---: | ---: |
| Identidade ambígua nos pares 5/26 e 8/22 | 5 | 12 |
| Cliente 21 sem cidade | 2 | 5 |

A solução alternativa permite consolidar clientes com base em nome, código postal e contacto mesmo quando os identificadores fiscais divergem. Para a entrega, mantém-se a quarentena quando a evidência de identidade é contraditória. A cidade é obrigatória na política adotada para a hierarquia geográfica de cliente. O ficheiro evidence/comparacao_faturas.csv regista a contagem e a decisão por documento e permite reproduzir a diferença entre os resultados publicados.

## 10. Modelo Power BI e análises

O projeto Power BI usa modo Import. A estrela tem sete dimensões e FactSales, com nove relações muitos-para-um. InvoiceDateKey é a relação ativa com DimDate. PaymentDateKey e FxRateDateKey são inativas por omissão. Na A04, USERELATIONSHIP aplica o ano de 2025 à data de pagamento para medir o IVA pago. O líquido e o IVA faturado usam a data de emissão. A data de pagamento registada é a referência disponível, sem informação sobre a entrega do imposto ao Estado. FactInvoiceTotals é importada separadamente para consulta por documento. Os campos técnicos são ocultados e as medidas ficam organizadas em pastas. As hierarquias de família e categoria são independentes.

Cada página A01-A20 tem medidas específicas que aplicam os filtros da análise e uma matriz com os níveis de navegação permitidos. Os cartões apresentam o agregado do contexto da página. Nas dez análises adicionais há também gráficos. O Power BI agrega montantes já calculados no ETL e calcula rácios sobre os agregados filtrados. O número de faturas é distinto por SourceSystem/InvoiceId.

O modelo inclui um snapshot portátil exportado das vistas bi do Data Mart. UseSql=false permite abrir e atualizar esse snapshot sem SQL Server. Na cópia completa, o arranque sincroniza ServerName e DatabaseName com projeto.json. Para consultar a nova carga, definir UseSql=true e atualizar o modelo. A autenticação local é efetuada no Power BI. As duas opções usam o mesmo esquema e as mesmas medidas. Os montantes permanecem decimal(28,6) no SQL; a importação Power BI usa número decimal de vírgula flutuante, para não truncar as seis casas para as quatro do tipo Currency. A reconciliação financeira usa aritmética decimal no SQL. O relatório Power BI apresenta os montantes com duas casas decimais.

As consultas A01.sql-A20.sql verificam o modelo. Consultas.dax reúne as vinte consultas executáveis no Power BI Desktop. A A05 apresenta as vendas do último dia de cada mês por categoria e produto. Na A18, a taxa efetiva de IVA de cada categoria, produto ou trimestre é o quociente entre o IVA e o líquido agregados. Assim, um produto com poucas vendas não tem o mesmo peso que um produto com uma base tributável elevada. O Anexo C indica os grupos publicados por análise, com um total de 422 grupos nas vinte consultas.

Na amostra publicada, todos os grupos da A18 apresentam uma taxa efetiva de 23%. A diferença entre grupos está no montante de IVA em euros. As comparações de SQL e DAX da amostra constam de evidence/powerbi_validation.json.

## 11. Decisões, limites e melhorias

Os Lookups em cache e os fluxos de classificação tornam visíveis as decisões por registo. O tratamento por conjunto em SQL mantém juntas as operações que exigem consistência entre várias linhas. Com volumes maiores seria necessário medir a memória das caches e comparar com a leitura parcial das referências.

A extração é incremental, mas a preparação das dimensões reavalia o universo corrente e alterações dimensionais/configuração podem reavaliar todas as faturas. Este comportamento conservador protege a correção na amostra, mas é o principal limite de eficiência em volume elevado. Uma evolução deve construir filas de dependências apenas para entidades/faturas afetadas, materializar índices sobre o estado corrente e medir planos, I/O, duração e bloqueios. Levenshtein em UDF SQL também deve ser medida e substituída por um mecanismo de correspondência em lote se o volume o justificar.

As eliminações físicas e alterações com timestamp antigo não são capturadas de forma garantida. FullScan relê a origem, mas não remove automaticamente chaves desaparecidas do estado raw.Current. CDC ou Change Tracking, tombstones e comparação explícita de conjuntos são melhorias necessárias para esse cenário. O lote fixa o limite superior antes da transação de extração; a sobreposição de dois segundos não substitui controlo de transações longas. Uma fonte com timestamp de commit fiável ou CDC melhora essa garantia.

A regra de país de cliente é uma referência inicial da amostra e não uma inferência universal. Fornecedor principal não prova o fornecedor do lote vendido; não se apuram margens a partir do último custo do produto. O início histórico convencional não prova existência real em 1900. As mudanças retroativas requerem uma política explícita de retificação de intervalos. A data técnica SourceUpdatedAt do facto conserva nesta versão a maior data do cabeçalho/linha, sem precisão horária; raw preserva a auditoria completa. Esta limitação não altera a janela incremental, calculada diretamente dos timestamps da origem.

A guarda de evidências por lote permite repetir a avaliação sobre a mesma origem e comparar versões das regras.

## 12. Conclusão

A solução entrega uma estrela de vendas ao nível da linha, processos SSIS executáveis, scripts de instalação, resultados do carregamento e vinte análises com consultas de controlo. A publicação reduz-se ao subconjunto comprovadamente válido da amostra e mantém a explicação das exclusões. A principal melhoria futura é reduzir a reavaliação global de dependências e reforçar a captura de alterações para volumes elevados e histórico retroativo.

## Referências

[R1] ISEP. Armazéns de Dados: Trabalho Prático, 2026-2027. Enunciado e base MoreRhythm fornecidos.

[R2] Kimball Group. Grain. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/grain/

[R3] Kimball Group. Type 2: Add New Row. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/

[R4] Kimball Group. Fistful of Flaws: Mixed-Grain or Textual Facts? https://www.kimballgroup.com/2003/10/fistful-of-flaws/

[R5] Microsoft Learn. Fuzzy Grouping Transformation. https://learn.microsoft.com/en-us/sql/integration-services/data-flow/transformations/fuzzy-grouping-transformation

[R6] Microsoft Learn. Setup of the Data Profiling Task. https://learn.microsoft.com/en-us/sql/integration-services/control-flow/setup-of-the-data-profiling-task

[R7] Microsoft Learn. Integration Services Package and Project Parameters. https://learn.microsoft.com/en-us/sql/integration-services/integration-services-ssis-package-and-project-parameters

Fontes técnicas consultadas em 19-10-2026. Perfil obtido por leitura da amostra; consultas e resultados agregados preservados nos ficheiros de apoio.



[R8] Kimball Group. Four-Step Dimensional Design Process. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/four-4-step-design-process/

[R9] Kimball Group. Multiple Currency Facts. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/multiple-currencies/



## Anexo A. Dicionário e mapeamento dimensional

Nulo: S permite NULL; N exige valor. T0/T1/T2 são as políticas SCD; Tec. indica controlo técnico e -- identifica factos, aos quais SCD não se aplica. As receitas abaixo são executadas em staging: cada atributo de clean tem o nome de destino; a coluna Origem indica a derivação anterior, incluindo joins e referências.

Abreviaturas de origem: C=raw.Customer (customers), P=raw.Product (products), S=raw.Supplier (suplliers), E=raw.Employee (employees), I=raw.Invoice (invoices), L=raw.InvoiceLine (invoices_lines), F=raw.Family (families), K=raw.Category (categories) e Z=raw.Zone (zones). Os campos raw mantêm os nomes da fonte.

### A.1. Campos técnicos comuns às dimensões SCD2

DimCustomer, DimProduct, DimSupplier, DimEmployee e DimBranch incluem todos os oito atributos seguintes, definidos aqui uma única vez. Os intervalos e a resolução temporal seguem a secção 4.3.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| ValidFrom | datetime2(7) | N | Tec. | Início inclusivo da versão; na carga inicial, 1900-01-01 como limite convencional, sem afirmar existência histórica. |
| ValidTo | datetime2(7) | N | Tec. | Fim exclusivo; 9999-12-31 para a versão corrente. |
| IsCurrent | bit | N | Tec. | 1 só na versão corrente; índice único filtrado pela chave durável. |
| HistoryBasis | varchar(20) | N | Tec. | INITIAL_SNAPSHOT ou OBSERVED; identifica a origem do contexto histórico. |
| SourceUpdatedAt | datetime2(7) | N | Tec. | Data/hora de atualização da origem consolidada; deteta alterações, não prova validade de negócio. |
| Type1Hash | binary(32) | N | Tec. | SHA2_256 da serialização canónica dos atributos T1. |
| Type2Hash | binary(32) | N | Tec. | SHA2_256 dos atributos T2 serializados com nomes e NULL explícitos. |
| LoadBatchId | bigint | N | Tec. | Identificador da carga que criou/alterou a versão; rastreável a etl.Batch. |

### A.2. DimCustomer

PK: CustomerKey. Chave durável/de negócio: CustomerId. Inclui os campos comuns de A.1; uma versão corrente por chave durável.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| CustomerKey | int IDENTITY | N | Tec. | PK da versão, gerada no Data Mart. |
| CustomerId | bigint | N | T0 | match.PartyEntity.PartyId, com PartyType=C; identidade estável após deduplicação. |
| SourceSystem | smallint | N | T0 | Parâmetro SourceSystemId. |
| CanonicalCustomerNumber | bigint | N | T1 | customers.number do representante canónico; os restantes números ficam em match.PartyMap. |
| CustomerName | nvarchar(55) | N | T1 | customers.name: TRIM, espaços repetidos; preservar grafia de apresentação. |
| TaxNumber | nvarchar(20) | S | T1 | customers.taxpayer_number: normalizar só para comparação; valores genéricos/ausentes tornam-se NULL em clientes especiais. |
| CustomerType | nvarchar(20) | N | T2 | customers.type: dicionário Cliente Final/Revendedor/Funcionário/Interno, extensível por alteração versionada do SQL. |
| Segment | nvarchar(25) | N | T2 | customers.segment: Alto/Médio/Baixo; domínio versionado no SQL. |
| Address | nvarchar(55) | S | T2 | customers.address: normalização de espaços; NULL apenas em clientes especiais previstos. |
| City | nvarchar(43) | S | T2 | customers.clity, grafia real da coluna; obrigatória em clientes comuns, NULL em clientes especiais. |
| PostalCode | nvarchar(45) | S | T2 | customers.zip_code; manter texto original normalizado, sem impor formato português a outros países. |
| ZoneCode | int | S | T2 | customers.zone; validar contra zones.code; NULL apenas nas exceções de cliente especial. |
| ZoneName | nvarchar(50) | S | T2 | zones.zone, pelo código; alteração da zona propaga-se às entidades afetadas. |
| CountryCode | char(2) | S | T2 | ref.PartyCountry; inicialmente mapa de zona para cliente: 1-4=PT, 5=ES, por regra explícita da amostra. |
| CountryName | nvarchar(60) | S | T2 | ref.Country por CountryCode; ausência legítima no cliente genérico. |
| SellerCode | smallint | N | T2 | customers.seller, código descritivo; não é FK declarada para employees e não substitui invoices.employee. |
| PaymentTermDays | smallint | N | T2 | customers.days_pay_invoices >= 0. |
| Phone | nvarchar(60) | S | T1 | customers.phone: espaços exteriores removidos; ausência opcional. |
| Mobile | nvarchar(45) | S | T1 | customers.mobile: sem inventar indicativo internacional. |
| Contact | nvarchar(30) | S | T1 | customers.contact: TRIM; vazio opcional para NULL. |
| Email | nvarchar(45) | S | T1 | customers.email: TRIM; validação sintática se preenchido; vazio para NULL. |

### A.3. DimProduct

PK: ProductKey. Chave durável/de negócio: SourceSystem, ProductReference. Inclui os campos comuns de A.1; uma versão corrente por chave durável.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| ProductKey | int IDENTITY | N | Tec. | PK da versão. |
| SourceSystem | smallint | N | T0 | Parâmetro SourceSystemId. |
| ProductReference | nvarchar(18) | N | T0 | products.reference: retirar padding CHAR; manter distinção da chave original. |
| ProductName | nvarchar(60) | N | T1 | products.designation: retirar padding; NULL/vazio não é automatizavelmente recuperável. |
| FamilyReference | nvarchar(18) | N | T2 | products.family -> families.reference; correspondência exata após TRIM. |
| FamilyName | nvarchar(60) | N | T2 | families.name; hierarquia independente da categoria. |
| FamilyClassification | nvarchar(20) | S | T2 | families.classification: branco permitido para NULL; não é um nível obrigatório. |
| CategoryCode | int | N | T2 | products.category -> categories.Code. |
| CategoryName | nvarchar(35) | N | T2 | categories.Category; obrigatório para análises por categoria. |
| ProductClassification | nvarchar(20) | N | T2 | products.classification: Instrumentos/Peças/Acessórios/Aparelhos/Pilhas, domínio extensível. |
| CurrentVatRate | decimal(5,2) | N | T2 | products.vat_rate: taxa atual em percentagem; só diagnóstico, nunca recalcular automaticamente IVA histórico. |

### A.4. DimSupplier

PK: SupplierKey. Chave durável/de negócio: SupplierId. Inclui os campos comuns de A.1; uma versão corrente por chave durável.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| SupplierKey | int IDENTITY | N | Tec. | PK da versão. |
| SupplierId | bigint | N | T0 | match.PartyEntity.PartyId, com PartyType=S. |
| SourceSystem | smallint | N | T0 | Parâmetro SourceSystemId. |
| CanonicalSupplierNumber | bigint | N | T1 | suplliers.number do representante; nome real da tabela contém esta grafia. |
| SupplierName | nvarchar(55) | N | T1 | suplliers.name: TRIM e espaços. |
| TaxNumber | nvarchar(20) | S | T1 | suplliers.taxpayer_number, normalização sem inventar correções fiscais. |
| SupplierType | nvarchar(20) | S | T2 | suplliers.type: Material/Serviços; vazio só nas exceções genéricas configuradas. |
| Address | nvarchar(55) | S | T2 | suplliers.address, TRIM; vazio só se facultativo ou entidade especial. |
| City | nvarchar(43) | S | T2 | suplliers.city: TRIM; cidade facultativa na dimensão de fornecedor. |
| PostalCode | nvarchar(45) | S | T2 | suplliers.zip_code: texto internacional, sem geocodificação inventada. |
| ZoneCode | int | S | T2 | suplliers.zone -> zones.code; zona inválida fica NULL e gera aviso. |
| ZoneName | nvarchar(50) | S | T2 | zones.zone; zona comercial, não prova país de residência. |
| CountryCode | char(2) | S | T2 | ref.PartyCountry explicitamente preenchida; não inferir da nacionalidade nem da zona do fornecedor. |
| CountryName | nvarchar(60) | S | T2 | ref.Country; NULL se o país de estabelecimento não for conhecido. |
| Nationality | nvarchar(20) | S | T2 | suplliers.nationality: descritivo independente do país de residência. |
| PaymentTermDays | smallint | N | T2 | suplliers.days_pay_invoices >= 0. |
| Phone | nvarchar(60) | S | T1 | suplliers.phone, TRIM; facultativo. |
| Mobile | nvarchar(45) | S | T1 | suplliers.mobile, TRIM; facultativo. |
| Contact | nvarchar(30) | S | T1 | suplliers.contact, TRIM; facultativo. |
| ContactPosition | nvarchar(15) | S | T1 | suplliers.contact_position; facultativo. |
| Email | nvarchar(45) | S | T1 | suplliers.email: validar se preenchido; vazio para NULL. |

### A.5. DimEmployee

PK: EmployeeKey. Chave durável/de negócio: SourceSystem, EmployeeNumber. Inclui os campos comuns de A.1; uma versão corrente por chave durável.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| EmployeeKey | int IDENTITY | N | Tec. | PK da versão. |
| SourceSystem | smallint | N | T0 | Parâmetro SourceSystemId. |
| EmployeeNumber | int | N | T0 | employees.number; cabe em int, origem numeric(6,0). |
| EmployeeCode | nvarchar(20) | N | T1 | employees.code: código descritivo. |
| EmployeeName | nvarchar(30) | N | T1 | employees.name: TRIM. |
| EmployeeGroup | nvarchar(20) | N | T2 | employees.[group]: grupo funcional. |
| Department | nvarchar(20) | N | T2 | employees.departament: grafia real da coluna. |
| Email | nvarchar(100) | S | T1 | employees.email: TRIM e validação sintática. |
| ChiefNumber | int | S | T2 | employees.chief: validar autorreferência e ciclos; NULL representa topo da hierarquia. |
| ChiefEmployeeKey | int | S | Tec. | FK para DimEmployee.EmployeeKey na data de início da versão do subordinado. |

### A.6. DimDate

PK: DateKey. Chave durável/de negócio: FullDate.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| DateKey | int | N | T0 | PK determinística AAAAMMDD; reservam-se -1 (desconhecida) e -2 (não aplicável). |
| FullDate | date | S | T0 | Data de calendário gerada; NULL apenas nas duas linhas técnicas. |
| DayOfMonth | tinyint | S | T0 | DAY(FullDate). |
| DayOfWeekISO | tinyint | S | T0 | Segunda=1 ... domingo=7, independente de SET DATEFIRST. |
| DayName | nvarchar(15) | S | T0 | Designação portuguesa por dicionário de calendário. |
| ISOWeek | tinyint | S | T0 | Semana ISO 8601, associada sempre a ISOYear. |
| ISOYear | smallint | S | T0 | Ano ISO; pode diferir de CalendarYear nas fronteiras anuais. |
| ISOYearWeek | int | S | T0 | ISOYear*100+ISOWeek; elimina ambiguidade entre anos. |
| MonthNumber | tinyint | S | T0 | 1 a 12. |
| MonthName | nvarchar(15) | S | T0 | Nome português do mês. |
| YearMonth | int | S | T0 | CalendarYear*100+MonthNumber. |
| QuarterNumber | tinyint | S | T0 | 1 + FLOOR((MonthNumber-1)/3). |
| YearQuarter | int | S | T0 | CalendarYear*10+QuarterNumber. |
| FourMonthPeriod | tinyint | S | T0 | 1 + FLOOR((MonthNumber-1)/4), janeiro-abril=1. |
| HalfYear | tinyint | S | T0 | 1 + FLOOR((MonthNumber-1)/6). |
| CalendarYear | smallint | S | T0 | Ano civil. |
| Season | nvarchar(12) | S | T0 | Estação meteorológica do hemisfério norte: primavera=março-maio, verão=junho-agosto, outono=setembro-novembro. |
| SeasonYear | smallint | S | T0 | Ano de início da estação; janeiro/fevereiro pertencem ao inverno iniciado em dezembro anterior. |
| IsWeekend | bit | S | T0 | DayOfWeekISO IN (6,7). |
| IsMonthEnd | bit | S | T0 | FullDate=EOMONTH(FullDate). |
| LoadBatchId | bigint | N | Tec. | Carga de geração do calendário. |

### A.7. DimCurrency

PK: CurrencyKey. Chave durável/de negócio: CurrencyCode.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| CurrencyKey | smallint IDENTITY | N | Tec. | PK da moeda. |
| CurrencyCode | char(3) | N | T0 | Código ISO: EUR/GBP; unique. |
| CurrencyName | nvarchar(40) | N | T1 | Nome a partir de ref.CurrencyAlias; EURO -> EUR. |
| MinorUnits | tinyint | N | T0 | Precisão de apresentação; EUR e GBP=2. O armazenamento continua a seis casas decimais. |
| LoadBatchId | bigint | N | Tec. | Carga de inserção/atualização. |

### A.8. DimBranch

PK: BranchKey. Chave durável/de negócio: BranchCode. Inclui os campos comuns de A.1; uma versão corrente por chave durável.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| BranchKey | int IDENTITY | N | Tec. | PK da versão da unidade vendedora. |
| BranchCode | nvarchar(20) | N | T0 | ref.SourceBranchMap; valor inicial SEDE_PORTO para o sistema atual. |
| BranchName | nvarchar(60) | N | T1 | Configuração: More Rhythm - Sede Porto. |
| City | nvarchar(43) | N | T2 | Configuração explícita: Porto na origem atual. |
| CountryCode | char(2) | N | T2 | Configuração: PT; futura sucursal no Reino Unido terá GB. |
| CountryName | nvarchar(60) | N | T2 | ref.Country: Portugal ou Reino Unido, conforme a unidade. |

### A.9. FactSales

PK: SourceSystem, InvoiceLineId. Chave durável/de negócio: SourceSystem, InvoiceLineId.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| SourceSystem | smallint | N | - | Primeira coluna da chave primária composta. |
| InvoiceLineId | varchar(25) | N | - | Identificador original da linha. Segunda coluna da chave primária. |
| InvoiceId | varchar(25) | N | - | invoices.invoice_stamp_id com TRIM; dimensão degenerada, sem duplicar cabeçalhos. |
| InvoiceDateKey | int | N | - | FK DimDate por invoices.invoice_date. |
| PaymentDateKey | int | N | - | FK DimDate, segundo papel, por invoices.payment_date; 1900-01-01 só vira -2 se confirmado como sentinela. |
| CustomerKey | int | N | - | invoices.customer -> match.PartyMap (C) -> CustomerId -> versão DimCustomer válida na data da fatura. |
| ProductKey | int | N | - | invoices_lines.product -> versão DimProduct válida na data da fatura. |
| SupplierKey | int | N | - | clean.ProductSupplierHistory -> SupplierId -> versão DimSupplier válida; fornecedor principal conhecido, não fornecedor do lote vendido. |
| EmployeeKey | int | N | - | invoices.employee -> versão DimEmployee válida; não customers.seller. |
| CurrencyKey | smallint | N | - | invoices.currency -> ref.CurrencyAlias -> DimCurrency.CurrencyCode. |
| BranchKey | int | N | - | ref.SourceBranchMap; unidade que vende, independente do país do cliente. |
| FxRateDateKey | int | N | - | FK DimDate; data efetiva da taxa selecionada. |
| FxRateId | bigint | N | - | ref.ExchangeRate.RateId para auditoria; referência lógica entre bases, sem FK SQL entre bases. |
| EURPerUnit | decimal(19,10) | N | - | Número de euros por unidade da moeda original; EUR=1. |
| Quantity | decimal(18,4) | N | - | invoices_lines.quantity > 0; não transformar sinais negativos em positivos. |
| UnitPriceOriginal | decimal(28,6) | N | - | invoices_lines.unit_price >= 0; não aditiva. |
| UnitPriceEUR | decimal(28,6) | N | - | ROUND(UnitPriceOriginal * EURPerUnit,6); não aditiva. |
| NetAmountOriginal | decimal(28,6) | N | - | invoices_lines.line_total; valor sem IVA e sem frete, após validação. |
| VatAmountOriginal | decimal(28,6) | N | - | invoices_lines.line_vat; IVA observado, sem recomputação pela taxa atual. |
| ShippingAmountOriginal | decimal(28,6) | N | - | invoices.shipping_cost imputado proporcionalmente ao valor das linhas; resíduo determinístico. |
| NetAmountEUR | decimal(28,6) | N | - | Conversão do valor líquido com reconciliação por fatura/componente. |
| VatAmountEUR | decimal(28,6) | N | - | Conversão do IVA com reconciliação por fatura/componente. |
| ShippingAmountEUR | decimal(28,6) | N | - | Conversão do frete imputado com reconciliação por fatura/componente. |
| SourceUpdatedAt | datetime2(7) | N | - | Maior data de atualização de cabeçalho/linha; detalhe horário preservado em raw. |
| LoadBatchId | bigint | N | - | Carga que publicou a versão atual do facto. |
| RecordHash | binary(32) | N | - | Hash dos dados de negócio e das FKs. |
| GrossAmountOriginal | decimal(28,6) | N | - | Líquido + IVA, sem frete. Calculado no ETL. |
| AmountBeforeVatOriginal | decimal(28,6) | N | - | Líquido + frete, sem IVA. Calculado no ETL. |
| TotalAmountOriginal | decimal(28,6) | N | - | Líquido + IVA + frete. Calculado no ETL. |
| GrossAmountEUR | decimal(28,6) | N | - | Líquido + IVA, sem frete. Calculado no ETL. |
| AmountBeforeVatEUR | decimal(28,6) | N | - | Líquido + frete, sem IVA. Calculado no ETL. |
| TotalAmountEUR | decimal(28,6) | N | - | Líquido + IVA + frete. Calculado no ETL. |

### A.10. FactInvoiceTotals

PK: SourceSystem, InvoiceId. Chave durável/de negócio: SourceSystem, InvoiceId.

| Atributo | Tipo SQL | Nulo | SCD | Origem / regra |
| --- | --- | --- | --- | --- |
| SourceSystem | smallint | N | - | Primeira coluna da chave primária composta. |
| InvoiceId | varchar(25) | N | - | invoices.invoice_stamp_id com TRIM; dimensão degenerada, sem duplicar cabeçalhos. |
| NetAmountOriginal | decimal(28,6) | N | - | invoices_lines.line_total; valor sem IVA e sem frete, após validação. |
| VatAmountOriginal | decimal(28,6) | N | - | invoices_lines.line_vat; IVA observado, sem recomputação pela taxa atual. |
| ShippingAmountOriginal | decimal(28,6) | N | - | invoices.shipping_cost imputado proporcionalmente ao valor das linhas; resíduo determinístico. |
| NetAmountEUR | decimal(28,6) | N | - | Conversão do valor líquido com reconciliação por fatura/componente. |
| VatAmountEUR | decimal(28,6) | N | - | Conversão do IVA com reconciliação por fatura/componente. |
| ShippingAmountEUR | decimal(28,6) | N | - | Conversão do frete imputado com reconciliação por fatura/componente. |
| GrossAmountOriginal | decimal(28,6) | N | - | Líquido + IVA, sem frete. Calculado no ETL. |
| AmountBeforeVatOriginal | decimal(28,6) | N | - | Líquido + frete, sem IVA. Calculado no ETL. |
| TotalAmountOriginal | decimal(28,6) | N | - | Líquido + IVA + frete. Calculado no ETL. |
| GrossAmountEUR | decimal(28,6) | N | - | Líquido + IVA, sem frete. Calculado no ETL. |
| AmountBeforeVatEUR | decimal(28,6) | N | - | Líquido + frete, sem IVA. Calculado no ETL. |
| TotalAmountEUR | decimal(28,6) | N | - | Líquido + IVA + frete. Calculado no ETL. |



## Anexo B. Staging Area e mapeamento das fontes

### B.1. Cópia integral das tabelas fonte para raw

Cada coluna da fonte é copiada, sem transformação de negócio, para a coluna homónima de raw com o mesmo tipo SQL. IDENTITY da fonte é copiado como valor. As colunas de negócio em raw aceitam NULL para conservar erros; não se impõem foreign keys de negócio antes da validação. As colunas abaixo, incluindo o grupo A quando indicado, enumeram as 102 colunas das nove tabelas em âmbito.

Cada tabela raw acrescenta RawRowId bigint IDENTITY (PK), BatchId bigint (referência lógica a etl.Batch), SourceSystem smallint, ExtractedAt datetime2(7) e SourceHash binary(32) nullable até ao cálculo; os restantes são NOT NULL. O hash exclui estes campos adicionados. Um índice por lote/chave fonte permite processar snapshots sem ocultar duplicados.

Grupo A de auditoria da fonte: create_date date, create_time time(7), last_update_date date e last_update_time time(7). Na preparação, os pares são combinados para validar a cronologia; clean conserva SourceUpdatedAt datetime2(7). categories e zones não incluem A e usam observação da carga para detetar mudanças.

**dbo.customers -> raw.Customer**. PK da fonte: number. Inclui grupo A. number numeric(10,0); name varchar(55); taxpayer_number varchar(20); phone varchar(60); mobile varchar(45); contact varchar(30); email varchar(45); address varchar(55); clity varchar(43); zip_code varchar(45); zone numeric(5,0); type varchar(20); seller numeric(4,0); days_pay_invoices numeric(3,0); BBAN varchar(28); segment varchar(25).

**dbo.products -> raw.Product**. PK da fonte: reference. Inclui grupo A. reference char(18); designation char(60); family varchar(18); stock numeric(13,3); current_sell_price numeric(19,6); supplyer numeric(10,0); minimum_stock numeric(13,3); category int; classification varchar(20); last_cost_price numeric(19,6); vat_rate numeric(2,0).

**dbo.suplliers -> raw.Supplier**. PK da fonte: number. Inclui grupo A. number numeric(10,0); name varchar(55); phone varchar(60); contact varchar(30); address varchar(55); city varchar(43); zip_code varchar(45); taxpayer_number varchar(20); zone numeric(5,0); type varchar(20); days_pay_invoices numeric(3,0); contact_position varchar(15); email varchar(45); nationality varchar(20); mobile varchar(45).

**dbo.employees -> raw.Employee**. PK da fonte: number. Inclui grupo A. number numeric(6,0); code varchar(20); name varchar(30); group varchar(20); departament varchar(20); email varchar(100); chief numeric(6,0).

**dbo.families -> raw.Family**. PK da fonte: reference. Inclui grupo A. reference varchar(18); name varchar(60); classification varchar(20).

**dbo.categories -> raw.Category**. PK da fonte: Code. Sem auditoria na fonte. Code int; Category varchar(35).

**dbo.zones -> raw.Zone**. PK da fonte: code. Sem auditoria na fonte. code numeric(5,0); zone varchar(50).

**dbo.invoices -> raw.Invoice**. PK da fonte: invoice_stamp_id. Inclui grupo A. invoice_stamp_id char(25); invoice_date date; customer numeric(10,0); employee numeric(6,0); payment_date date; currency varchar(11); products_total numeric(19,6); shipping_cost numeric(19,6); total_for_vat numeric(19,6); vat_value numeric(19,6); final_total numeric(19,6).

**dbo.invoices_lines -> raw.InvoiceLine**. PK da fonte: invoice_line_stamp_id. Inclui grupo A. invoice_line_stamp_id char(25); invoice_stamp_id char(25); product char(18); quantity numeric(14,4); unit_price numeric(19,6); line_total numeric(19,6); line_vat numeric(19,6).

### B.2. Estruturas de preparação, controlo e referência

O catálogo seguinte enumera todas as colunas não raw. ? indica NULL permitido. As tabelas clean são áreas de trabalho substituídas por lote: reproduzem os atributos dimensionais sem a chave da versão e acrescentam RawRowId. Aceitam NULL durante a preparação; as restrições finais são aplicadas no Data Mart. work.SalesReady tem PK (SourceSystem, InvoiceLineId). Faturas e linhas são preparadas em tabelas temporárias internas a etl.LoadSales, a partir das vistas raw.CurrentInvoice e raw.CurrentInvoiceLine, sem tabelas clean.Invoice persistentes.

As PK compostas principais são etl.Watermark(SourceSystem, EntityName), etl.EntityResult/etl.Profile(BatchId, EntityName), match.PartyMap(SourceSystem, PartyType, SourceNumber), match.Candidate(BatchId, PartyType, LeftNumber, RightNumber), dq.InvoiceDecision(BatchId, SourceSystem, InvoiceId), dq.AllocationLedger(BatchId, SourceSystem, InvoiceLineId) e clean.ProductSupplierHistory(SourceSystem, ProductReference, ValidFrom). IDs de lote e ligações raw são referências lógicas verificadas pelo processo. As nove foreign keys dos factos são declarativas dentro do Data Mart.

| Tabela | Atributos e tipos SQL |
| --- | --- |
| clean.Branch | RawRowId bigint?; BranchCode nvarchar(20)?; BranchName nvarchar(60)?; City nvarchar(43)?; CountryCode char(2)?; CountryName nvarchar(60)?; ValidFrom datetime2(7)?; ValidTo datetime2(7)?; IsCurrent bit?; HistoryBasis varchar(20)?; SourceUpdatedAt datetime2(7)?; Type1Hash binary?; Type2Hash binary?; LoadBatchId bigint?. |
| clean.Customer | RawRowId bigint?; CustomerId bigint?; SourceSystem smallint?; CanonicalCustomerNumber bigint?; CustomerName nvarchar(55)?; TaxNumber nvarchar(20)?; CustomerType nvarchar(20)?; Segment nvarchar(25)?; Address nvarchar(55)?; City nvarchar(43)?; PostalCode nvarchar(45)?; ZoneCode int?; ZoneName nvarchar(50)?; CountryCode char(2)?; CountryName nvarchar(60)?; SellerCode smallint?; PaymentTermDays smallint?; Phone nvarchar(60)?; Mobile nvarchar(45)?; Contact nvarchar(30)?; Email nvarchar(45)?; ValidFrom datetime2(7)?; ValidTo datetime2(7)?; IsCurrent bit?; HistoryBasis varchar(20)?; SourceUpdatedAt datetime2(7)?; Type1Hash binary?; Type2Hash binary?; LoadBatchId bigint?. |
| clean.Employee | RawRowId bigint?; SourceSystem smallint?; EmployeeNumber int?; EmployeeCode nvarchar(20)?; EmployeeName nvarchar(30)?; EmployeeGroup nvarchar(20)?; Department nvarchar(20)?; Email nvarchar(100)?; ChiefNumber int?; ValidFrom datetime2(7)?; ValidTo datetime2(7)?; IsCurrent bit?; HistoryBasis varchar(20)?; SourceUpdatedAt datetime2(7)?; Type1Hash binary?; Type2Hash binary?; LoadBatchId bigint?. |
| clean.Product | RawRowId bigint?; SourceSystem smallint?; ProductReference nvarchar(18)?; ProductName nvarchar(60)?; FamilyReference nvarchar(18)?; FamilyName nvarchar(60)?; FamilyClassification nvarchar(20)?; CategoryCode int?; CategoryName nvarchar(35)?; ProductClassification nvarchar(20)?; CurrentVatRate decimal(5,2)?; ValidFrom datetime2(7)?; ValidTo datetime2(7)?; IsCurrent bit?; HistoryBasis varchar(20)?; SourceUpdatedAt datetime2(7)?; Type1Hash binary?; Type2Hash binary?; LoadBatchId bigint?. |
| clean.ProductSupplierHistory | SourceSystem smallint; ProductReference nvarchar(18); ValidFrom datetime2(7); ValidTo datetime2(7); SupplierId bigint; HistoryBasis varchar(20); LoadBatchId bigint. |
| clean.Supplier | RawRowId bigint?; SupplierId bigint?; SourceSystem smallint?; CanonicalSupplierNumber bigint?; SupplierName nvarchar(55)?; TaxNumber nvarchar(20)?; SupplierType nvarchar(20)?; Address nvarchar(55)?; City nvarchar(43)?; PostalCode nvarchar(45)?; ZoneCode int?; ZoneName nvarchar(50)?; CountryCode char(2)?; CountryName nvarchar(60)?; Nationality nvarchar(20)?; PaymentTermDays smallint?; Phone nvarchar(60)?; Mobile nvarchar(45)?; Contact nvarchar(30)?; ContactPosition nvarchar(15)?; Email nvarchar(45)?; ValidFrom datetime2(7)?; ValidTo datetime2(7)?; IsCurrent bit?; HistoryBasis varchar(20)?; SourceUpdatedAt datetime2(7)?; Type1Hash binary?; Type2Hash binary?; LoadBatchId bigint?. |
| dq.AllocationLedger | BatchId bigint; SourceSystem smallint; InvoiceLineId varchar(25); InvoiceId varchar(25); NetOriginal decimal(28,6); VatOriginal decimal(28,6)?; ShippingOriginal decimal(28,6)?; NetEUR decimal(28,6)?; VatEUR decimal(28,6)?; ShippingEUR decimal(28,6)?; Decision varchar(15). |
| dq.InvoiceDecision | BatchId bigint; SourceSystem smallint; InvoiceId varchar(25); Decision varchar(15); ReasonCode varchar(30); ExpectedLines int; ValidatedLines int. |
| dq.Reject | RejectId bigint IDENTITY; BatchId bigint; EntityName sysname; SourceKey nvarchar(100); RawRowId bigint; RuleCode varchar(30); RuleVersion varchar(20); ColumnName sysname?; ObservedValue nvarchar(2000)?; RejectedAt datetime2(7). |
| dq.Rule | RuleCode varchar(30); RuleVersion varchar(20); Description nvarchar(500); Action varchar(20); IsActive bit. |
| dq.Warning | WarningId bigint IDENTITY; BatchId bigint; EntityName sysname; SourceKey nvarchar(100); RawRowId bigint; RuleCode varchar(30); RuleVersion varchar(20); ColumnName sysname?; ObservedValue nvarchar(2000)?; RecordedAt datetime2(7). |
| etl.Batch | BatchId bigint IDENTITY; SourceSystem smallint; StartedAt datetime2(7); FinishedAt datetime2(7)?; SourceCutoff datetime2(7); Status varchar(20); RuleVersion varchar(20); ConfigHash binary; ErrorMessage nvarchar(2000)?. |
| etl.EntityResult | BatchId bigint; EntityName sysname; ExtractedCount bigint; AcceptedCount bigint; RejectedCount bigint; InsertedCount bigint; UpdatedCount bigint; BusinessTotal decimal(38,6)?. |
| etl.Profile | BatchId bigint; EntityName sysname; RowCount bigint; RejectedRows bigint. |
| etl.Settings | Id int; Config nvarchar(max). |
| etl.Watermark | SourceSystem smallint; EntityName sysname; LastSuccessTS datetime2(7); LastBatchId bigint. |
| match.Candidate | BatchId bigint; PartyType char(1); LeftNumber bigint; RightNumber bigint; NameScore decimal(5,4); AddressScore decimal(5,4); Evidence nvarchar(1000); Decision varchar(20). |
| match.PartyEntity | PartyId bigint IDENTITY; PartyType char(1); CanonicalSourceNumber bigint; CreatedBatchId bigint. |
| match.PartyMap | SourceSystem smallint; PartyType char(1); SourceNumber bigint; PartyId bigint; MatchRule varchar(30); Score decimal(5,4)?; RuleVersion varchar(20); LoadBatchId bigint. |
| ref.Country | CountryCode char(2); CountryName nvarchar(60). |
| ref.CurrencyAlias | SourceValue nvarchar(20); CurrencyCode char(3); CurrencyName nvarchar(40); MinorUnits tinyint. |
| ref.ExchangeRate | RateId bigint IDENTITY; RateDate date; CurrencyCode char(3); TargetCurrency char(3); EURPerUnit decimal(19,10); Provider nvarchar(60); RateVersion varchar(20); ImportedAt datetime2(7). |
| ref.PartyCountry | SourceSystem smallint; PartyType char(1); SourceNumber bigint; CountryCode char(2); Basis nvarchar(100); ConfigVersion varchar(20). |
| ref.RuleConfig | RuleCode varchar(30); ConfigVersion varchar(20); ConfigJSON nvarchar(max); ConfigUpdatedAt datetime2(7). |
| ref.SourceBranchMap | SourceSystem smallint; SourceBranchCode nvarchar(20); BranchCode nvarchar(20); BranchName nvarchar(60); City nvarchar(43); CountryCode char(2); ConfigUpdatedAt datetime2(7). |
| ref.SpecialParty | SourceSystem smallint; PartyType char(1); SourceNumber bigint; Reason nvarchar(100); AllowMissingTax bit; AllowMissingGeography bit. |
| work.AffectedInvoice | BatchId bigint; SourceSystem smallint; InvoiceId varchar(25); Reason varchar(30). |
| work.BranchNew | BatchId bigint; BranchCode nvarchar(20). |
| work.BranchSameVersion | BatchId bigint; BranchCode nvarchar(20). |
| work.BranchVersion | BatchId bigint; BranchCode nvarchar(20). |
| work.CustomerNew | BatchId bigint; CustomerId bigint. |
| work.CustomerSameVersion | BatchId bigint; CustomerId bigint. |
| work.CustomerVersion | BatchId bigint; CustomerId bigint. |
| work.EmployeeNew | BatchId bigint; SourceSystem smallint; EmployeeNumber int. |
| work.EmployeeSameVersion | BatchId bigint; SourceSystem smallint; EmployeeNumber int. |
| work.EmployeeVersion | BatchId bigint; SourceSystem smallint; EmployeeNumber int. |
| work.FxInput | RateDate nvarchar(40)?; CurrencyCode nvarchar(20)?; EURPerUnit nvarchar(50)?; Provider nvarchar(100)?; RateVersion nvarchar(40)?. |
| work.FxInvalid | RateDate nvarchar(40)?; CurrencyCode nvarchar(20)?; EURPerUnit nvarchar(50)?; Provider nvarchar(100)?; RateVersion nvarchar(40)?. |
| work.KeyInput | BatchId bigint; RawRowId bigint; SourceSystem smallint?; InvoiceDate date?; PaymentDate date?; CustomerId bigint?; ProductReference nvarchar(18)?; SupplierId bigint?; EmployeeNumber int?; BranchCode nvarchar(20)?; CurrencyCode nvarchar(3)?; RateDate date?; RateId bigint?; EURPerUnit decimal(19,10)?. |
| work.MissingBranch | BatchId bigint; RawRowId bigint. |
| work.MissingCurrency | BatchId bigint; RawRowId bigint. |
| work.MissingCustomer | BatchId bigint; RawRowId bigint. |
| work.MissingEmployee | BatchId bigint; RawRowId bigint. |
| work.MissingFxRateDate | BatchId bigint; RawRowId bigint. |
| work.MissingPaymentDate | BatchId bigint; RawRowId bigint. |
| work.MissingProduct | BatchId bigint; RawRowId bigint. |
| work.MissingSupplier | BatchId bigint; RawRowId bigint. |
| work.ProductNew | BatchId bigint; SourceSystem smallint; ProductReference nvarchar(18). |
| work.ProductSameVersion | BatchId bigint; SourceSystem smallint; ProductReference nvarchar(18). |
| work.ProductVersion | BatchId bigint; SourceSystem smallint; ProductReference nvarchar(18). |
| work.ResolvedKeys | BatchId bigint; RawRowId bigint; PaymentDateKey int; CurrencyKey smallint; FxRateDateKey int; CustomerKey int; ProductKey int; SupplierKey int; EmployeeKey int; BranchKey int. |
| work.SalesInsert | BatchId bigint; SourceSystem smallint; InvoiceLineId varchar(25). |
| work.SalesKeep | BatchId bigint; SourceSystem smallint; InvoiceLineId varchar(25). |
| work.SalesLineDate | BatchId bigint; RawRowId bigint; InvoiceDateKey int. |
| work.SalesLineIssue | BatchId bigint; RawRowId bigint; LineIssue nvarchar(30). |
| work.SalesLineMissingDate | BatchId bigint; RawRowId bigint. |
| work.SalesReady | SourceSystem smallint; InvoiceLineId varchar(25); InvoiceId varchar(25); InvoiceDateKey int; PaymentDateKey int; CustomerKey int; ProductKey int; SupplierKey int; EmployeeKey int; CurrencyKey smallint; BranchKey int; FxRateDateKey int; FxRateId bigint; EURPerUnit decimal(19,10); Quantity decimal(18,4); UnitPriceOriginal decimal(28,6); UnitPriceEUR decimal(28,6); NetAmountOriginal decimal(28,6); VatAmountOriginal decimal(28,6); ShippingAmountOriginal decimal(28,6); NetAmountEUR decimal(28,6); VatAmountEUR decimal(28,6); ShippingAmountEUR decimal(28,6); SourceUpdatedAt datetime2(7); LoadBatchId bigint; RecordHash binary; GrossAmountOriginal decimal(28,6); AmountBeforeVatOriginal decimal(28,6); TotalAmountOriginal decimal(28,6); GrossAmountEUR decimal(28,6); AmountBeforeVatEUR decimal(28,6); TotalAmountEUR decimal(28,6). |
| work.SalesUpdate | BatchId bigint; SourceSystem smallint; InvoiceLineId varchar(25). |
| work.SupplierNew | BatchId bigint; SupplierId bigint. |
| work.SupplierSameVersion | BatchId bigint; SupplierId bigint. |
| work.SupplierVersion | BatchId bigint; SupplierId bigint. |

etl.Settings conserva o JSON efetivo e etl.Batch o seu hash. ref.RuleConfig reserva uma estrutura de extensão: os domínios desta versão estão definidos no SQL. A chave única de ref.ExchangeRate é (CurrencyCode, RateVersion, RateDate, TargetCurrency); o fornecedor da taxa fica registado em Provider. Estados de lote: RUNNING/SUCCESS/FAILED. Decisões de documento: ACCEPT/REJECT; decisões de linha: ACCEPT/REJECT. raw/dq são conservados durante a avaliação; nenhuma rotina de retenção elimina evidência.


## Anexo C. Análises multidimensionais e consultas

### A01 - Vendas por zona e categoria

Análise requerida. Filtros: CalendarYear = 2025; HalfYear = 1. Navegação: ZoneName / CategoryName. 

```sql
-- Vendas por zona e categoria
SELECT c.[ZoneName] AS [Customer_ZoneName],
 p.[CategoryName] AS [Product_CategoryName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[HalfYear] IN (1)
GROUP BY c.[ZoneName],p.[CategoryName]
ORDER BY 1,2;
```

```text
A01 Vendas produtos com IVA EUR = CALCULATE([Vendas produtos com IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }), KEEPFILTERS(DimDate[HalfYear] IN { 1 }))
```

### A02 - Frete por cidade e família

Análise requerida. Filtros: YearMonth = 202502. Navegação: City / FamilyName. Frete imputado à linha; parcelas rejeitadas conservadas no ledger.

```sql
-- Frete por cidade e família
SELECT c.[City] AS [Customer_City],
 p.[FamilyName] AS [Product_FamilyName],
 SUM(f.ShippingAmountEUR) AS [Frete EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[YearMonth] IN (202502)
GROUP BY c.[City],p.[FamilyName]
ORDER BY 1,2;
```

```text
A02 Frete EUR = CALCULATE([Frete EUR], KEEPFILTERS(DimDate[YearMonth] IN { 202502 }))
```

### A03 - Quantidades por fornecedor e funcionário

Análise requerida. Filtros: YearQuarter = 20251. Navegação: SupplierName / EmployeeName. 

```sql
-- Quantidades por fornecedor e funcionário
SELECT s.[SupplierName] AS [Supplier_SupplierName],
 e.[EmployeeName] AS [Employee_EmployeeName],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[YearQuarter] IN (20251)
GROUP BY s.[SupplierName],e.[EmployeeName]
ORDER BY 1,2;
```

```text
A03 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[YearQuarter] IN { 20251 }))
```

### A04 - Vendas e IVA por cliente e funcionário

Análise requerida. Filtros: CalendarYear = 2025. Navegação: CustomerName / EmployeeName. Vendas e IVA faturado pela data da fatura. IVA pago pela data de pagamento registada, sem inferir a entrega do imposto ao Estado.

```sql
-- Vendas e IVA por cliente e funcionário
SELECT c.[CustomerName] AS [Customer_CustomerName],
 e.[EmployeeName] AS [Employee_EmployeeName],
 SUM(CASE WHEN d.CalendarYear=2025 THEN f.NetAmountEUR END) AS [Vendas sem IVA EUR],
 SUM(CASE WHEN pd.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA pago EUR],
 SUM(CASE WHEN d.CalendarYear=2025 THEN f.VatAmountEUR END) AS [IVA faturado EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
JOIN dbo.DimDate pd ON pd.DateKey=f.PaymentDateKey
WHERE d.CalendarYear=2025 OR pd.CalendarYear=2025
GROUP BY c.[CustomerName],e.[EmployeeName]
ORDER BY 1,2;
```

```text
A04 Vendas sem IVA EUR = CALCULATE([Vendas sem IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A04 IVA pago EUR = CALCULATE([IVA pago EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A04 IVA faturado EUR = CALCULATE([IVA faturado EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A05 - Vendas no último dia de cada mês

Análise requerida. Filtros: CalendarYear = 2025; IsMonthEnd = True. Navegação: CategoryName → ProductName / YearMonth. Cada coluna representa um mês de 2025 com vendas publicadas no último dia. Expandir a categoria para ver os produtos.

```sql
-- Vendas no último dia de cada mês
SELECT p.[CategoryName] AS [Product_CategoryName],
 p.[ProductName] AS [Product_ProductName],
 d.[YearMonth] AS [Date_YearMonth],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[IsMonthEnd] IN (1)
GROUP BY p.[CategoryName],p.[ProductName],d.[YearMonth]
ORDER BY 1,2,3;
```

```text
A05 Vendas produtos com IVA EUR = CALCULATE([Vendas produtos com IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }), KEEPFILTERS(DimDate[IsMonthEnd] IN { TRUE() }))
```

### A06 - Norte na semana ISO 14

Análise requerida. Filtros: ISOYearWeek = 202514; ZoneName = Norte. Navegação: FamilyName → ProductName. Semana ISO 14 de 2025; expandir Família → Produto.

```sql
-- Norte na semana ISO 14
SELECT p.[FamilyName] AS [Product_FamilyName],
 p.[ProductName] AS [Product_ProductName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[ISOYearWeek] IN (202514) AND c.[ZoneName] IN (N'Norte')
GROUP BY p.[FamilyName],p.[ProductName]
ORDER BY 1,2;
```

```text
A06 Vendas produtos com IVA EUR = CALCULATE([Vendas produtos com IVA EUR], KEEPFILTERS(DimDate[ISOYearWeek] IN { 202514 }), KEEPFILTERS(DimCustomer[ZoneName] IN { "Norte" }))
```

### A07 - Quantidades no primeiro quadrimestre

Análise requerida. Filtros: CalendarYear = 2025; FourMonthPeriod = 1. Navegação: CustomerType → CustomerName / ProductName. Recolher Cliente → Tipo; a matriz não inclui níveis superiores a Tipo.

```sql
-- Quantidades no primeiro quadrimestre
SELECT c.[CustomerType] AS [Customer_CustomerType],
 c.[CustomerName] AS [Customer_CustomerName],
 p.[ProductName] AS [Product_ProductName],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[FourMonthPeriod] IN (1)
GROUP BY c.[CustomerType],c.[CustomerName],p.[ProductName]
ORDER BY 1,2,3;
```

```text
A07 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }), KEEPFILTERS(DimDate[FourMonthPeriod] IN { 1 }))
```

### A08 - IVA na primavera

Análise requerida. Filtros: CalendarYear = 2025; Season = Primavera. Navegação: City / FamilyName. Convenção meteorológica: 1 de março a 31 de maio.

```sql
-- IVA na primavera
SELECT c.[City] AS [Customer_City],
 p.[FamilyName] AS [Product_FamilyName],
 SUM(f.VatAmountEUR) AS [IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND d.[Season] IN (N'Primavera')
GROUP BY c.[City],p.[FamilyName]
ORDER BY 1,2;
```

```text
A08 IVA EUR = CALCULATE([IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }), KEEPFILTERS(DimDate[Season] IN { "Primavera" }))
```

### A09 - Líquido por cliente e período

Análise requerida. Filtros: CalendarYear = 2025; CategoryName = Ar, Cordas, Membranas. Navegação: ZoneName → CustomerName / YearQuarter → YearMonth. Roll-up limitado a Zona e Trimestre; sem frete nem IVA.

```sql
-- Líquido por cliente e período
SELECT c.[ZoneName] AS [Customer_ZoneName],
 c.[CustomerName] AS [Customer_CustomerName],
 d.[YearQuarter] AS [Date_YearQuarter],
 d.[YearMonth] AS [Date_YearMonth],
 SUM(f.NetAmountEUR) AS [Vendas sem IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025) AND p.[CategoryName] IN (N'Ar',N'Cordas',N'Membranas')
GROUP BY c.[ZoneName],c.[CustomerName],d.[YearQuarter],d.[YearMonth]
ORDER BY 1,2,3,4;
```

```text
A09 Vendas sem IVA EUR = CALCULATE([Vendas sem IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }), KEEPFILTERS(DimProduct[CategoryName] IN { "Ar", "Cordas", "Membranas" }))
```

### A10 - Vendas em dias úteis no segundo trimestre

Análise requerida. Filtros: YearQuarter = 20252; IsWeekend = False; FamilyName = Acessórios, Artigos de Pilhas. Navegação: ZoneName → SupplierName / ZoneName → CustomerName. Segunda a sexta-feira. Expandir as zonas até ao fornecedor ou cliente.

```sql
-- Vendas em dias úteis no segundo trimestre
SELECT s.[ZoneName] AS [Supplier_ZoneName],
 s.[SupplierName] AS [Supplier_SupplierName],
 c.[ZoneName] AS [Customer_ZoneName],
 c.[CustomerName] AS [Customer_CustomerName],
 SUM(f.GrossAmountEUR) AS [Vendas produtos com IVA EUR],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[YearQuarter] IN (20252) AND d.[IsWeekend] IN (0) AND p.[FamilyName] IN (N'Acessórios',N'Artigos de Pilhas')
GROUP BY s.[ZoneName],s.[SupplierName],c.[ZoneName],c.[CustomerName]
ORDER BY 1,2,3,4;
```

```text
A10 Vendas produtos com IVA EUR = CALCULATE([Vendas produtos com IVA EUR], KEEPFILTERS(DimDate[YearQuarter] IN { 20252 }), KEEPFILTERS(DimDate[IsWeekend] IN { FALSE() }), KEEPFILTERS(DimProduct[FamilyName] IN { "Acessórios", "Artigos de Pilhas" }))
A10 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[YearQuarter] IN { 20252 }), KEEPFILTERS(DimDate[IsWeekend] IN { FALSE() }), KEEPFILTERS(DimProduct[FamilyName] IN { "Acessórios", "Artigos de Pilhas" }))
```

### A11 - Evolução mensal das vendas

Análise adicional. Filtros: CalendarYear = 2025. Navegação: CalendarYear → YearQuarter → YearMonth. 

```sql
-- Evolução mensal das vendas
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
```

```text
A11 Vendas produtos com IVA EUR = CALCULATE([Vendas produtos com IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A11 Frete EUR = CALCULATE([Frete EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A12 - Produtos e volume de vendas

Análise adicional. Filtros: CalendarYear = 2025. Navegação: CategoryName → ProductName. Comparação de valor e volume em níveis de categoria e produto.

```sql
-- Produtos e volume de vendas
SELECT p.[CategoryName] AS [Product_CategoryName],
 p.[ProductName] AS [Product_ProductName],
 SUM(f.NetAmountEUR) AS [Vendas sem IVA EUR],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY p.[CategoryName],p.[ProductName]
ORDER BY 1,2;
```

```text
A12 Vendas sem IVA EUR = CALCULATE([Vendas sem IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A12 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A13 - Valor médio por tipo de cliente

Análise adicional. Filtros: CalendarYear = 2025. Navegação: CustomerType → CustomerName. Total faturado / faturas distintas; não usar a média dos valores das linhas.

```sql
-- Valor médio por tipo de cliente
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
```

```text
A13 Ticket medio EUR = CALCULATE([Ticket medio EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A13 Faturas = CALCULATE([Faturas], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A14 - Peso do frete por zona

Análise adicional. Filtros: CalendarYear = 2025. Navegação: ZoneName → City. 

```sql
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
```

```text
A14 Peso frete = CALCULATE([Peso frete], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A14 Frete EUR = CALCULATE([Frete EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A15 - Preço médio ponderado por família

Análise adicional. Filtros: CalendarYear = 2025. Navegação: FamilyName → ProductName. 

```sql
-- Preço médio ponderado por família
SELECT p.[FamilyName] AS [Product_FamilyName],
 p.[ProductName] AS [Product_ProductName],
 SUM(f.NetAmountEUR)/NULLIF(SUM(f.Quantity),0) AS [Preco medio ponderado EUR],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY p.[FamilyName],p.[ProductName]
ORDER BY 1,2;
```

```text
A15 Preco medio ponderado EUR = CALCULATE([Preco medio ponderado EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A15 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A16 - Desempenho mensal por funcionário

Análise adicional. Filtros: CalendarYear = 2025. Navegação: Department → EmployeeName / YearMonth. 

```sql
-- Desempenho mensal por funcionário
SELECT e.[Department] AS [Employee_Department],
 e.[EmployeeName] AS [Employee_EmployeeName],
 d.[YearMonth] AS [Date_YearMonth],
 SUM(f.NetAmountEUR) AS [Vendas sem IVA EUR],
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
GROUP BY e.[Department],e.[EmployeeName],d.[YearMonth]
ORDER BY 1,2,3;
```

```text
A16 Vendas sem IVA EUR = CALCULATE([Vendas sem IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A16 Faturas = CALCULATE([Faturas], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A17 - Fornecedores e famílias vendidas

Análise adicional. Filtros: CalendarYear = 2025. Navegação: ZoneName → SupplierName / FamilyName. Fornecedor principal conhecido do produto; não o fornecedor de um lote de compra.

```sql
-- Fornecedores e famílias vendidas
SELECT s.[ZoneName] AS [Supplier_ZoneName],
 s.[SupplierName] AS [Supplier_SupplierName],
 p.[FamilyName] AS [Product_FamilyName],
 SUM(f.Quantity) AS [Quantidade]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY s.[ZoneName],s.[SupplierName],p.[FamilyName]
ORDER BY 1,2,3;
```

```text
A17 Quantidade = CALCULATE([Quantidade], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A18 - IVA efetivo por categoria e trimestre

Análise adicional. Filtros: CalendarYear = 2025. Navegação: CategoryName → ProductName / YearQuarter. A taxa efetiva divide o IVA total pelo valor líquido total de cada grupo. Expandir a categoria para ver a taxa por produto.

```sql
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
```

```text
A18 IVA efetivo = CALCULATE([IVA efetivo], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A18 IVA EUR = CALCULATE([IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A19 - Contributo de cada categoria

Análise adicional. Filtros: CalendarYear = 2025. Navegação: CategoryName. Percentagem do líquido publicado em 2025; respeita restantes filtros.

```sql
-- Contributo de cada categoria
SELECT p.[CategoryName] AS [Product_CategoryName],
 SUM(f.NetAmountEUR)/NULLIF(SUM(SUM(f.NetAmountEUR)) OVER(),0) AS [Quota categoria],
 SUM(f.NetAmountEUR) AS [Vendas sem IVA EUR]
FROM dbo.FactSales f
JOIN dbo.DimDate d ON d.DateKey=f.InvoiceDateKey
JOIN dbo.DimCustomer c ON c.CustomerKey=f.CustomerKey
JOIN dbo.DimProduct p ON p.ProductKey=f.ProductKey
JOIN dbo.DimSupplier s ON s.SupplierKey=f.SupplierKey
JOIN dbo.DimEmployee e ON e.EmployeeKey=f.EmployeeKey
JOIN dbo.DimCurrency m ON m.CurrencyKey=f.CurrencyKey
JOIN dbo.DimBranch b ON b.BranchKey=f.BranchKey
WHERE d.[CalendarYear] IN (2025)
GROUP BY p.[CategoryName]
ORDER BY 1;
```

```text
A19 Quota categoria = CALCULATE([Quota categoria], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A19 Vendas sem IVA EUR = CALCULATE([Vendas sem IVA EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```

### A20 - Faturação mensal por documento

Análise adicional. Filtros: CalendarYear = 2025. Navegação: YearQuarter → YearMonth. Apenas documentos completos publicados. Documentos rejeitados constam da auditoria ETL.

```sql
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
```

```text
A20 Faturas = CALCULATE([Faturas], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A20 Total faturado EUR = CALCULATE([Total faturado EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
A20 Ticket medio EUR = CALCULATE([Ticket medio EUR], KEEPFILTERS(DimDate[CalendarYear] IN { 2025 }))
```
