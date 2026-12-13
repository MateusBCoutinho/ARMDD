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

Os scripts 00_schema.sql a 06_visual_validation.sql instalam o esquema, preparam os dados, carregam as dimensões e calculam e publicam os factos. As consultas A01.sql a A20.sql verificam as análises.

A base de staging e o Data Mart são distintos e partilham o servidor de destino. As ligações usam autenticação integrada; não existem palavras-passe no projeto. Todos os caminhos do processo são derivados do ficheiro de configuração. As taxas externas são imutáveis por moeda/data/versão; uma correção requer uma versão nova. O CSV distribuído não contém cotações GBP fictícias.

## 9. Resultados e controlo de qualidade

### 9.1. Cobertura da carga inicial

A carga foi executada sobre a amostra MoreRhythm, com 37 faturas e 93 linhas de origem.

{{LOAD_RESULTS}}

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
