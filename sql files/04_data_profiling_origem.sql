/* =====================================================================
   04_data_profiling_origem.sql
   Data Profiling manual sobre a BD operacional MoreRhythm.
   Executar no SSMS (cada bloco separadamente). Os resultados alimentam
   a secção "problemas de qualidade" do relatório.
   Nota: a origem usa ' ' (espaço) em vez de NULL em muitos campos de texto,
   por isso testamos LTRIM(RTRIM(x)) = ''.
   ===================================================================== */
USE MoreRhythm;
GO

/* 1. Volumetria */
SELECT 'zones' AS tabela, COUNT(*) AS linhas FROM dbo.zones UNION ALL
SELECT 'categories',       COUNT(*) FROM dbo.categories UNION ALL
SELECT 'families',         COUNT(*) FROM dbo.families UNION ALL
SELECT 'suplliers',        COUNT(*) FROM dbo.suplliers UNION ALL
SELECT 'employees',        COUNT(*) FROM dbo.employees UNION ALL
SELECT 'customers',        COUNT(*) FROM dbo.customers UNION ALL
SELECT 'products',         COUNT(*) FROM dbo.products UNION ALL
SELECT 'invoices',         COUNT(*) FROM dbo.invoices UNION ALL
SELECT 'invoices_lines',   COUNT(*) FROM dbo.invoices_lines UNION ALL
SELECT 'stocks_movements', COUNT(*) FROM dbo.stocks_movements UNION ALL
SELECT 'purchases',        COUNT(*) FROM dbo.purchases UNION ALL
SELECT 'purchases_lines',  COUNT(*) FROM dbo.purchases_lines;

/* 2. Estrutura (colunas, tipos, nulos) de todas as tabelas */
SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, DATA_TYPE,
       CHARACTER_MAXIMUM_LENGTH AS tam, NUMERIC_PRECISION AS prec, NUMERIC_SCALE AS escala, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
ORDER BY TABLE_NAME, ORDINAL_POSITION;

/* 3. Valores em falta (NULL ou vazio) - CLIENTES */
SELECT
    SUM(CASE WHEN name            IS NULL OR LTRIM(RTRIM(name))            = '' THEN 1 ELSE 0 END) AS sem_nome,
    SUM(CASE WHEN taxpayer_number IS NULL OR LTRIM(RTRIM(taxpayer_number)) IN ('','0','000000000') THEN 1 ELSE 0 END) AS sem_nif,
    SUM(CASE WHEN clity           IS NULL OR LTRIM(RTRIM(clity))           = '' THEN 1 ELSE 0 END) AS sem_cidade,
    SUM(CASE WHEN zip_code        IS NULL OR LTRIM(RTRIM(zip_code))        = '' THEN 1 ELSE 0 END) AS sem_codpostal,
    SUM(CASE WHEN zone            IS NULL THEN 1 ELSE 0 END)                                       AS sem_zona,
    SUM(CASE WHEN type            IS NULL OR LTRIM(RTRIM(type))            = '' THEN 1 ELSE 0 END) AS sem_tipo,
    SUM(CASE WHEN segment         IS NULL OR LTRIM(RTRIM(segment))         = '' THEN 1 ELSE 0 END) AS sem_segmento
FROM dbo.customers;

/* 4. Domínios (valores distintos) */
SELECT type,    COUNT(*) AS n FROM dbo.customers GROUP BY type    ORDER BY n DESC;
SELECT segment, COUNT(*) AS n FROM dbo.customers GROUP BY segment ORDER BY n DESC;
SELECT zone,    COUNT(*) AS n FROM dbo.customers GROUP BY zone    ORDER BY zone;
SELECT currency, COUNT(*) AS n FROM dbo.invoices GROUP BY currency;
SELECT vat_rate, COUNT(*) AS n FROM dbo.products GROUP BY vat_rate;

/* 5. Clientes com zona inexistente / chave estrangeira partida */
SELECT c.number, c.name, c.zone FROM dbo.customers c
LEFT JOIN dbo.zones z ON z.code = c.zone
WHERE c.zone IS NOT NULL AND z.code IS NULL;

/* 6. Clientes duplicados - (a) mesmo NIF */
SELECT taxpayer_number, COUNT(*) AS n, STRING_AGG(CAST(number AS varchar(10)), ',') AS numeros
FROM dbo.customers
WHERE LTRIM(RTRIM(taxpayer_number)) NOT IN ('','0','000000000')
GROUP BY taxpayer_number HAVING COUNT(*) > 1;

/* 6. Clientes duplicados - (b) nomes parecidos (SOUNDEX) no mesmo código postal.
      O Fuzzy Grouping do SSIS faz isto de forma mais robusta (ver relatório). */
SELECT a.number AS cli_a, b.number AS cli_b, a.name AS nome_a, b.name AS nome_b,
       a.zip_code, a.taxpayer_number AS nif_a, b.taxpayer_number AS nif_b
FROM dbo.customers a
JOIN dbo.customers b ON a.number < b.number AND a.zip_code = b.zip_code
WHERE LTRIM(RTRIM(a.zip_code)) <> '' AND DIFFERENCE(a.name, b.name) >= 3
ORDER BY a.number;

/* 7. Produtos com todos os atributos em falta / sem família / sem categoria / sem fornecedor */
SELECT reference, designation, family, category, supplyer
FROM dbo.products
WHERE designation IS NULL OR LTRIM(RTRIM(designation)) = '' OR family IS NULL OR category IS NULL;

SELECT COUNT(*) AS produtos_sem_fornecedor FROM dbo.products WHERE supplyer IS NULL;

/* 7b. Produtos cuja família/categoria/fornecedor não existe */
SELECT p.reference FROM dbo.products p LEFT JOIN dbo.families   f ON f.reference = p.family   WHERE p.family   IS NOT NULL AND f.reference IS NULL;
SELECT p.reference FROM dbo.products p LEFT JOIN dbo.categories c ON c.Code      = p.category WHERE p.category IS NOT NULL AND c.Code      IS NULL;
SELECT p.reference FROM dbo.products p LEFT JOIN dbo.suplliers  s ON s.number    = p.supplyer WHERE p.supplyer IS NOT NULL AND s.number    IS NULL;

/* 7c. Escala dos preços: preço de catálogo vs. preço praticado nas faturas */
SELECT TOP 20 p.reference, p.current_sell_price AS preco_catalogo,
       AVG(l.unit_price) AS preco_medio_faturado
FROM dbo.products p JOIN dbo.invoices_lines l ON l.product = p.reference
GROUP BY p.reference, p.current_sell_price;

/* 8. Fornecedores: valores em falta e zona */
SELECT number, name, zone, city, nationality FROM dbo.suplliers
WHERE zone IS NULL OR LTRIM(RTRIM(city)) = '' OR city IS NULL;
SELECT taxpayer_number, COUNT(*) AS n FROM dbo.suplliers
WHERE LTRIM(RTRIM(taxpayer_number)) <> '' GROUP BY taxpayer_number HAVING COUNT(*) > 1;

/* 9. Integridade referencial das faturas */
SELECT i.invoice_stamp_id FROM dbo.invoices i LEFT JOIN dbo.customers c ON c.number = i.customer WHERE c.number IS NULL;
SELECT i.invoice_stamp_id FROM dbo.invoices i LEFT JOIN dbo.employees e ON e.number = i.employee WHERE e.number IS NULL;
SELECT l.invoice_line_stamp_id FROM dbo.invoices_lines l LEFT JOIN dbo.invoices i ON i.invoice_stamp_id = l.invoice_stamp_id WHERE i.invoice_stamp_id IS NULL;
SELECT l.invoice_line_stamp_id, l.product FROM dbo.invoices_lines l LEFT JOIN dbo.products p ON p.reference = l.product WHERE p.reference IS NULL;
SELECT i.invoice_stamp_id FROM dbo.invoices i WHERE NOT EXISTS (SELECT 1 FROM dbo.invoices_lines l WHERE l.invoice_stamp_id = i.invoice_stamp_id);

/* 10. Domínio/consistência das linhas de fatura */
SELECT invoice_line_stamp_id, quantity, unit_price, line_total, line_vat
FROM dbo.invoices_lines
WHERE quantity <= 0 OR unit_price < 0 OR line_total < 0
   OR ABS(quantity * unit_price - line_total) > 0.01;

SELECT invoice_line_stamp_id, line_total, line_vat, CAST(line_vat / NULLIF(line_total,0) AS decimal(6,4)) AS taxa_iva
FROM dbo.invoices_lines
WHERE ABS(line_vat - line_total * 0.23) > 0.01;     -- ajustar se existirem outras taxas de IVA

/* 11. Aritmética e coerência do cabeçalho da fatura */
SELECT invoice_stamp_id, products_total, shipping_cost, total_for_vat, vat_value, final_total,
       CAST(shipping_cost / NULLIF(products_total,0) AS decimal(8,4)) AS pct_frete
FROM dbo.invoices
WHERE ABS(products_total + shipping_cost - total_for_vat) > 0.01
   OR ABS(total_for_vat  + vat_value     - final_total)   > 0.01;

SELECT i.invoice_stamp_id, i.products_total, SUM(l.line_total) AS soma_linhas,
       i.vat_value, SUM(l.line_vat) AS iva_linhas
FROM dbo.invoices i JOIN dbo.invoices_lines l ON l.invoice_stamp_id = i.invoice_stamp_id
GROUP BY i.invoice_stamp_id, i.products_total, i.vat_value
HAVING ABS(i.products_total - SUM(l.line_total)) > 0.01 OR ABS(i.vat_value - SUM(l.line_vat)) > 0.01;

/* 12. Datas incoerentes */
SELECT invoice_stamp_id, invoice_date, payment_date, create_date, last_update_date
FROM dbo.invoices
WHERE payment_date < invoice_date OR invoice_date <> create_date OR last_update_date < create_date;

SELECT 'suppliers' AS tabela, number, create_date, last_update_date FROM dbo.suplliers WHERE last_update_date < create_date
UNION ALL
SELECT 'products', NULL, create_date, last_update_date FROM dbo.products WHERE last_update_date < create_date;

SELECT MIN(invoice_date) AS primeira_fatura, MAX(invoice_date) AS ultima_fatura FROM dbo.invoices;

/* 13. Hierarquia de empregados (chefia) */
SELECT e.number, e.name, e.chief, c.name AS nome_chefe
FROM dbo.employees e LEFT JOIN dbo.employees c ON c.number = e.chief;
