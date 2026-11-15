/* =====================================================================
   01_criar_staging_area.sql
   Cria a base de dados da Staging Area (MoreRhythm_STG).
   Executar no SSMS, no servidor que alberga a STG e o DW.

   Esquemas:
     stg  -> tabelas de extração (espelho do sistema operacional). TRUNCATE a cada execução.
     rej  -> registos rejeitados por problemas de qualidade (persistentes).
     map  -> tabelas de mapeamento (deduplicação de clientes, moedas). Persistentes.
     etl  -> controlo do carregamento incremental (watermarks).
   ===================================================================== */
IF DB_ID(N'MoreRhythm_STG') IS NULL
    CREATE DATABASE MoreRhythm_STG;
GO
USE MoreRhythm_STG;
GO
IF SCHEMA_ID(N'stg') IS NULL EXEC(N'CREATE SCHEMA stg');
IF SCHEMA_ID(N'rej') IS NULL EXEC(N'CREATE SCHEMA rej');
IF SCHEMA_ID(N'map') IS NULL EXEC(N'CREATE SCHEMA map');
IF SCHEMA_ID(N'etl') IS NULL EXEC(N'CREATE SCHEMA etl');
GO

/* ---------------------------------------------------------------------
   1) TABELAS DE EXTRAÇÃO (stg)
   Nomes de colunas normalizados (a origem tem erros: suplliers, clity,
   departament, supplyer). create_dt / last_update_dt = data + hora juntas.
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS stg.invoice_lines, stg.invoices, stg.products, stg.customers,
                     stg.employees, stg.suppliers, stg.families, stg.categories,
                     stg.zones, stg.exchange_rates, stg.sales_prepared;

CREATE TABLE stg.zones (
    zone_code        smallint     NOT NULL,
    zone_name        varchar(50)  NOT NULL
);

CREATE TABLE stg.categories (
    category_code    int          NOT NULL,
    category_name    varchar(35)  NOT NULL
);

CREATE TABLE stg.families (
    family_reference varchar(18)  NOT NULL,
    family_name      varchar(60)  NOT NULL,
    classification   varchar(20)  NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
);

CREATE TABLE stg.suppliers (
    supplier_number  int          NOT NULL,
    name             varchar(55)  NULL,
    phone            varchar(60)  NULL,
    mobile           varchar(45)  NULL,
    contact          varchar(30)  NULL,
    contact_position varchar(15)  NULL,
    email            varchar(45)  NULL,
    address          varchar(55)  NULL,
    city             varchar(43)  NULL,
    zip_code         varchar(45)  NULL,
    taxpayer_number  varchar(20)  NULL,
    zone_code        smallint     NULL,
    supplier_type    varchar(20)  NULL,
    nationality      varchar(20)  NULL,
    days_pay_invoices smallint    NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
);

CREATE TABLE stg.employees (
    employee_number  smallint     NOT NULL,
    code             varchar(20)  NULL,
    name             varchar(30)  NULL,
    role_group       varchar(20)  NULL,   -- origem: [group]
    department       varchar(20)  NULL,   -- origem: departament
    email            varchar(100) NULL,
    chief_number     smallint     NULL,   -- auto-relacionamento (chefia)
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
);

CREATE TABLE stg.customers (
    customer_number  int          NOT NULL,
    name             varchar(55)  NULL,
    taxpayer_number  varchar(20)  NULL,
    phone            varchar(60)  NULL,
    mobile           varchar(45)  NULL,
    contact          varchar(30)  NULL,
    email            varchar(45)  NULL,
    address          varchar(55)  NULL,
    city             varchar(43)  NULL,   -- origem: clity
    zip_code         varchar(45)  NULL,
    zone_code        smallint     NULL,
    customer_type    varchar(20)  NULL,
    segment          varchar(25)  NULL,
    days_pay_invoices smallint    NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
    -- BBAN e seller não são extraídos (dados pessoais/financeiros sem uso analítico)
);

CREATE TABLE stg.products (
    product_reference varchar(18) NOT NULL,
    designation      varchar(60)  NULL,
    family_reference varchar(18)  NULL,
    category_code    int          NULL,
    supplier_number  int          NULL,   -- origem: supplyer
    classification   varchar(20)  NULL,
    vat_rate         decimal(5,2) NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
    -- stock, minimum_stock, current_sell_price, last_cost_price NÃO são extraídos
);

CREATE TABLE stg.invoices (
    invoice_id       char(25)     NOT NULL,
    invoice_date     date         NULL,
    customer_number  int          NULL,
    employee_number  smallint     NULL,
    payment_date     date         NULL,
    currency         varchar(11)  NULL,
    products_total   decimal(19,6) NULL,
    shipping_cost    decimal(19,6) NULL,
    total_for_vat    decimal(19,6) NULL,
    vat_value        decimal(19,6) NULL,
    final_total      decimal(19,6) NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
);

CREATE TABLE stg.invoice_lines (
    invoice_line_id  char(25)     NOT NULL,
    invoice_id       char(25)     NULL,
    product_reference varchar(18) NULL,
    quantity         decimal(14,4) NULL,
    unit_price       decimal(19,6) NULL,
    line_total       decimal(19,6) NULL,   -- valor sem IVA e sem frete
    line_vat         decimal(19,6) NULL,
    create_dt        datetime2(0) NULL,
    last_update_dt   datetime2(0) NULL
);

/* Ficheiro externo: taxas de câmbio diárias para EUR (ex.: BCE) -> ExchangeRates.csv */
CREATE TABLE stg.exchange_rates (
    rate_date        date          NOT NULL,
    currency_code    char(3)       NOT NULL,
    rate_to_eur      decimal(18,8) NOT NULL   -- 1 unidade da moeda = rate_to_eur EUR
);

/* Linhas de venda já validadas, com frete rateado e valores em EUR.
   Preparada por SQL set-based antes do carregamento da tabela de factos. */
CREATE TABLE stg.sales_prepared (
    invoice_line_id    char(25)      NOT NULL,
    invoice_id         char(25)      NOT NULL,
    invoice_date       date          NOT NULL,
    payment_date       date          NULL,
    customer_number    int           NOT NULL,   -- já canónico (pós-deduplicação)
    employee_number    smallint      NOT NULL,
    product_reference  varchar(18)   NOT NULL,
    supplier_number    int           NULL,
    currency_code      char(3)       NOT NULL,
    exchange_rate_to_eur decimal(18,8) NOT NULL,
    quantity           decimal(14,4) NOT NULL,
    unit_price_orig    decimal(19,6) NOT NULL,
    net_amount_orig    decimal(19,6) NOT NULL,
    vat_amount_orig    decimal(19,6) NOT NULL,
    shipping_amount_orig decimal(19,6) NOT NULL,
    source_last_update_dt datetime2(0) NULL
);
GO

/* ---------------------------------------------------------------------
   2) TABELAS DE REJEITADOS (rej): mesma estrutura + motivo
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS rej.customers, rej.suppliers, rej.employees, rej.products, rej.invoices, rej.invoice_lines;

SELECT * INTO rej.customers     FROM stg.customers     WHERE 1 = 0;
SELECT * INTO rej.suppliers     FROM stg.suppliers     WHERE 1 = 0;
SELECT * INTO rej.employees     FROM stg.employees     WHERE 1 = 0;
SELECT * INTO rej.products      FROM stg.products      WHERE 1 = 0;
SELECT * INTO rej.invoices      FROM stg.invoices      WHERE 1 = 0;
SELECT * INTO rej.invoice_lines FROM stg.invoice_lines WHERE 1 = 0;

ALTER TABLE rej.customers     ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
ALTER TABLE rej.suppliers     ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
ALTER TABLE rej.employees     ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
ALTER TABLE rej.products      ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
ALTER TABLE rej.invoices      ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
ALTER TABLE rej.invoice_lines ADD reject_reason varchar(250) NOT NULL DEFAULT '', reject_dt datetime2(0) NOT NULL DEFAULT SYSDATETIME();
GO

/* ---------------------------------------------------------------------
   3) MAPEAMENTOS PERSISTENTES (map)
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS map.customer_dedup, map.currency;

/* Cada número de cliente de origem aponta para o número canónico (sobrevivente).
   Clientes únicos apontam para si próprios. Alimentada pelo Fuzzy Grouping. */
CREATE TABLE map.customer_dedup (
    source_customer_number    int          NOT NULL PRIMARY KEY,
    canonical_customer_number int          NOT NULL,
    match_method              varchar(30)  NOT NULL,   -- 'UNIQUE' | 'EXACT_NIF' | 'FUZZY'
    match_score               decimal(5,4) NULL,       -- similaridade (Fuzzy Grouping)
    created_dt                datetime2(0) NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE map.currency (
    source_currency  varchar(11)  NOT NULL PRIMARY KEY,
    currency_code    char(3)      NOT NULL
);
INSERT INTO map.currency (source_currency, currency_code) VALUES
    ('EURO','EUR'), ('EUR','EUR'), ('€','EUR'),
    ('LIBRA','GBP'), ('GBP','GBP'), ('£','GBP');
GO

/* ---------------------------------------------------------------------
   4) CONTROLO INCREMENTAL (etl)
   last_extract_dt = maior data/hora de alteração já processada por tabela.
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS etl.control;
CREATE TABLE etl.control (
    table_name       varchar(50)  NOT NULL PRIMARY KEY,
    last_extract_dt  datetime2(0) NOT NULL DEFAULT '1900-01-01',
    last_run_dt      datetime2(0) NULL,
    rows_extracted   int          NULL,
    rows_rejected    int          NULL
);
INSERT INTO etl.control (table_name) VALUES
    ('customers'), ('suppliers'), ('employees'), ('products'), ('families'),
    ('invoices'), ('invoice_lines');
GO
