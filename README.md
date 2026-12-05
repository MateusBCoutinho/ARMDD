# More Rhythm - ARMDD 2026-2027

Pedro Sousa (1201428) e Mateus Coutinho (1230567).

A Parte 2 implementa o Data Mart dimensional, a carga incremental em SSIS e as análises Power BI. O relatório final `1201428_1230567.pdf` está na raiz do pacote. A secção 4.1 contém o modelo físico detalhado. A revisão após a defesa está descrita em [parte2/docs/revisao_defesa.md](parte2/docs/revisao_defesa.md).

## Entregas

- O ZIP `1201428_1230567.zip` contém o relatório final, o projeto SSIS, o projeto Power BI, os scripts, os mapeamentos e as evidências.
- O enunciado indica 13/12/2026 às 23h59 como prazo da Parte 2 e a presença dos dois alunos na discussão.

## Arranque rápido

- `Abrir-PowerBI.cmd` abre o projeto Power BI com as 20 análises e o snapshot incluído.
- `Executar.cmd -Install` instala e executa a carga após configurar as bases no JSON. Use `Executar.cmd` nas cargas seguintes.
- Os três diagramas UML do relatório estão em `parte2/docs/diagramas`. Os ficheiros `arquitetura.puml`, `modelo_dimensional.puml` e `cambio.puml` são editáveis em PlantUML. Para exportar, executar `java -jar plantuml.jar -charset UTF-8 -tsvg nome.puml`. O ZIP inclui os SVG e as versões vetoriais em PDF usadas na composição do relatório, em `parte1/latex/images`. A comparação das 37 faturas está em `parte2/evidence/comparacao_faturas.csv`.

## Abrir as análises

Abrir `parte2/powerbi/MoreRhythm.pbip` no Power BI Desktop para explorar as 20 páginas e o modelo semântico com o snapshot importado. Manter as pastas do relatório e do modelo semântico junto do ficheiro PBIP. Na primeira abertura, selecionar **Base > Atualizar** para carregar o snapshot incorporado.

O parâmetro Power Query `UseSql=false` usa o snapshot incorporado, exportado do Data Mart real. Para atualizar de SQL Server, mudar `UseSql=true`, ajustar `ServerName` e `DatabaseName` em Transformar dados > Gerir parâmetros e atualizar. A ligação usa as credenciais Windows do utilizador. Não é necessário iniciar sessão no serviço Power BI para a avaliação local.

As contagens da carga revista encontram-se no relatório e em `parte2/evidence/production.json`. Os avisos são registados em `dq.Warning`. A auditoria de faturas está em `parte2/sql/auditoria_publicacao.sql`.

Para reproduzir uma análise na Vista de Consulta DAX do Power BI Desktop, copiar o respetivo bloco de `parte2/powerbi/Consultas.dax` e executá-lo. A A05 discrimina o último dia de cada mês e a A18 compara a taxa efetiva de IVA por categoria, produto e trimestre.

## Reproduzir SSIS

Requisitos usados: Windows, motor SQL Server, runtime completo Integration Services de 64 bits (Standard, Developer ou superior), fornecedor OLE DB `MSOLEDBSQL`, `sqlcmd` e Windows PowerShell 5.1. Para editar e compilar, usar Visual Studio 2022 com a extensão SQL Server Integration Services Projects. O lançador está configurado para o runtime 17 de SQL Server 2025. O parâmetro `SsisRuntimeVersion` permite selecionar o runtime completo 16 quando instalado.

1. Disponibilizar uma cópia da base MoreRhythm fornecida pelo docente numa instância SQL Server. A base original e os MDF/LDF não estão incluídos neste ZIP.
2. Editar `parte2/config/projeto.json`: servidores e nomes das bases. Staging e mart têm de ser distintos da origem e entre si. Usar bases de destino novas para reproduzir a carga inicial; não apontar para outras bases de trabalho. A conta integrada precisa de ler a origem e criar/carregar os destinos.
3. A partir da pasta extraída, executar:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\parte2\tools\Run.ps1 -Install
```

4. Para a carga incremental seguinte:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\parte2\tools\Run.ps1
```

5. Abrir `parte2/ssis/MoreRhythm.sln` para inspecionar o projeto SSIS. No Data Flow `05b Validar linhas e resolver data` são visíveis o Derived Column, o Conditional Split e o Lookup de data. Para atualizar uma instalação anterior, executar `-Install -Build`. O pacote inclui as ligações de desenho da configuração do projeto. Noutro ambiente, ajustar o JSON, instalar as bases e reconstruir o pacote com `-Build -ValidateOnly` para atualizar as ligações no designer. A execução usa o launcher, que prepara as variáveis e a janela incremental. O `.ispac` compilado também está incluído.

Os caminhos são resolvidos relativamente a `ProjectRoot`, que por omissão é a pasta `parte2`. O CSV de taxas contém apenas o cabeçalho, pois não foram fornecidas cotações GBP. EUR usa taxa 1. Para novas moedas, adicionar taxas verificadas com a versão configurada; o ficheiro de teste GBP não é usado na produção.

## Evidências e testes

- `parte2/evidence/integration_tests.json`: resultados dos testes de integração SSIS.
- `parte2/evidence/visual_studio_build.log`: compilação do projeto sem erros.
- `parte2/evidence/production.json`: catálogo real e resultados da carga inicial final.
- `parte2/evidence/analyses_results.json`: resultados atualizados das 20 consultas SQL.
- `parte2/evidence/powerbi_validation.json` e `powerbi_dax_results.json`: as 20 consultas DAX do projeto revisto foram executadas no Power BI Desktop e foram comparadas com os resultados SQL da amostra.

As bases de teste são cópias isoladas, com nomes `ARMDD_2627_Test*`. A suite `parte2/tests/integration.py` cria novas bases de teste e requer Python 3 e acesso SQL; não modifica a base fonte fornecida. Os testes não demonstram desempenho industrial. A preparação reavalia o universo corrente e não captura eliminações físicas: estes limites e melhorias estão documentados no relatório.

## Fontes editáveis e repositório

O dicionário está em `parte2/tools/design_v2.py` e os catálogos CSV finais em `parte2/docs/dicionarios`. A fonte editável do relatório está em `parte2/docs/relatorio_final_editavel.md` e a fonte LaTeX em `parte1/latex/final.tex` e `conteudo_final.tex`. As consultas completas estão em `parte2/sql/A01.sql` a `A20.sql`.

O enunciado pede o repositório `ARMDD_26-27_1201428_1230567`, com os contributos identificados de ambos os autores e acesso para o docente. Os ficheiros do pacote destinam-se à avaliação académica. A configuração e os scripts permitem reproduzir a execução sobre a cópia de MoreRhythm fornecida pelo docente.

