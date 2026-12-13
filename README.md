# More Rhythm - ARMDD 2026-2027

Pedro Sousa (1201428) e Mateus Coutinho (1230567).

A Parte 2 implementa o Data Mart dimensional, a carga incremental em SSIS e as análises Power BI. O relatório final `1201428_1230567.pdf` está na raiz do pacote. A secção 4.1 contém o modelo físico detalhado. A revisão após a defesa está descrita em [parte2/docs/revisao_defesa.md](parte2/docs/revisao_defesa.md).

## Entregas

- Para o Moodle, usar apenas `1201428_1230567.zip`, que contém o PDF e o projeto SSIS com as dependências de execução. Esta versão completa é para trabalho em grupo e inclui também Power BI, enunciado, origem, mapeamentos e evidências.
- O enunciado indica 13/12/2026 às 23h59 como prazo da Parte 2 e a presença dos dois alunos na discussão.

## Arranque rápido

- `Abrir-PowerBI.cmd` abre o projeto Power BI com as 20 análises e o snapshot incluído.
- Editar `parte2/config/projeto.json`, abrir `parte2/ssis/MoreRhythm.sln` por duplo clique, abrir `Main.dtsx` em SSIS Packages e premir F5. Consultar `LEIA-ME.txt`.
- Os três diagramas UML do relatório estão em `parte2/docs/diagramas`. Os ficheiros `arquitetura.puml`, `modelo_dimensional.puml` e `cambio.puml` são editáveis em PlantUML. Para exportar, executar `java -jar plantuml.jar -charset UTF-8 -tsvg nome.puml`. A cópia completa inclui os SVG e as versões vetoriais em PDF usadas na composição do relatório, em `parte1/latex/images`. A comparação das 37 faturas está em `parte2/evidence/comparacao_faturas.csv`.

## Abrir as análises

Abrir `parte2/powerbi/MoreRhythm.pbip` no Power BI Desktop para explorar as 20 páginas e o modelo semântico com o snapshot importado. Manter as pastas do relatório e do modelo semântico junto do ficheiro PBIP. Na primeira abertura, selecionar **Base > Atualizar** para carregar o snapshot incorporado.

O parâmetro Power Query `UseSql=false` usa o snapshot incorporado, exportado do Data Mart real. Para atualizar de SQL Server, mudar `UseSql=true`, confirmar `ServerName` e `DatabaseName` em Transformar dados > Gerir parâmetros e atualizar. A ligação usa as credenciais Windows do utilizador. Não é necessário iniciar sessão no serviço Power BI para a avaliação local.

As contagens da carga revista encontram-se no relatório e em `parte2/evidence/production.json`. Os avisos são registados em `dq.Warning`. A auditoria de faturas está em `parte2/sql/auditoria_publicacao.sql`.

Para reproduzir uma análise na Vista de Consulta DAX do Power BI Desktop, copiar o respetivo bloco de `parte2/powerbi/Consultas.dax` e executá-lo. A A05 discrimina o último dia de cada mês e a A18 compara a taxa efetiva de IVA por categoria, produto e trimestre.

## Reproduzir SSIS

Consultar os requisitos e o procedimento em `parte2/ssis/EXECUCAO.txt`. A primeira execução por F5 usa a localização da solução aberta e cria os destinos SQL. Manter `MoreRhythm.dtproj.user` junto do projeto. Este ficheiro define apenas o pacote de arranque. O PowerShell sincroniza os parâmetros do modelo Power BI quando este existe. O valor de `BatchSize` é relido em cada execução. A execução da solução pelo Visual Studio dispensa instalação prévia dos scripts SQL.

### Percurso para a demonstração

- Em Main.dtsx seguir os cinco Sequence Containers. As 34 tarefas e os cinco contentores do Control Flow e a tarefa de tratamento de erros têm DelayValidation=True.
- Em 01 Extracao verificar a ligação retida e os nove fluxos que escrevem em raw.
- Em 02 CalendarioCambio abrir a origem de ficheiro e as expressões de limpeza e separação. O ficheiro fornecido só contém o cabeçalho.
- Em 03 Dimensoes abrir SCD2 DimCustomer. A ausência de correspondência cria um novo membro. Um hash T2 diferente pede nova versão. A rotina SQL aplica as cinco decisões em lote e trata as correções T1.
- Em 04 Vendas seguir a validação de domínio, a resolução das nove chaves e as saídas sem correspondência. A publicação requer uma fatura completa.
- Em 05 Publicacao observar a separação de inserções, alterações e linhas inalteradas. O SQL confirma os dois grãos factuais e a marca de sucesso na mesma transação.
- No Power BI, comparar faturação e pagamento em A04. Usar A05 para navegar de categoria até produto e A18 para explicar a taxa efetiva.

Os caminhos são resolvidos relativamente a `ProjectRoot`, que por omissão é a pasta `parte2`. O CSV de taxas contém apenas o cabeçalho, pois não foram fornecidas cotações GBP. EUR usa taxa 1. Para novas moedas, adicionar taxas verificadas com a versão configurada; o ficheiro de teste GBP não é usado na produção.

## Evidências e testes

A validação desta entrega está em `parte2/evidence/validacao_final.json`. A bateria de integração e o perfil de produção documentam execuções anteriores à consolidação do pacote.

- `parte2/evidence/integration_tests.json`: resultados dos testes de integração SSIS.
- `parte2/evidence/visual_studio_build.log`: compilação do projeto sem erros.
- `parte2/evidence/production.json`: catálogo real e resultados da carga inicial final.
- `parte2/evidence/analyses_results.json`: resultados atualizados das 20 consultas SQL.
- `parte2/evidence/powerbi_validation.json` e `powerbi_dax_results.json`: as 20 consultas DAX do projeto revisto foram executadas no Power BI Desktop e foram comparadas com os resultados SQL da amostra.

As bases de teste são cópias isoladas, com nomes `ARMDD_2627_Test*`. A suite `parte2/tests/integration.py` cria novas bases de teste e requer Python 3 e acesso SQL; não modifica a base fonte fornecida. Os testes não demonstram desempenho industrial. A preparação reavalia o universo corrente e não captura eliminações físicas: estes limites e melhorias estão documentados no relatório.

## Fontes editáveis e repositório

O dicionário está em `parte2/tools/design_v2.py` e os catálogos CSV finais em `parte2/docs/dicionarios`. A fonte editável do relatório está em `parte2/docs/relatorio_final_editavel.md` e a fonte LaTeX em `parte1/latex/final.tex` e `conteudo_final.tex`. As consultas completas estão em `parte2/sql/A01.sql` a `A20.sql`.

O enunciado pede o repositório `ARMDD_26-27_1201428_1230567`, com os contributos identificados de ambos os autores e acesso para o docente. Os ficheiros do pacote destinam-se à avaliação académica. A configuração e os scripts permitem reproduzir a execução sobre a cópia de MoreRhythm fornecida pelo docente.

