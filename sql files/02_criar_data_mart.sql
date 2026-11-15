/* =====================================================================
   02_criar_data_mart.sql
   Cria o Data Mart de Vendas (MoreRhythm_DW) - esquema em estrela.

   Facto : fact_sales  (grão = 1 linha de fatura)
   Dims  : dim_date, dim_customer, dim_product, dim_supplier,
           dim_employee, dim_currency  (+ fact_exchange_rate de apoio)

   SCD   : dim_customer, dim_product, dim_supplier, dim_employee -> Tipo 2 (histórico)
           nos atributos analíticos e Tipo 1 (sobrescrita) nos restantes.
   ATENÇÃO: este script recria as tabelas (DROP). Usar só na instalação.
   ===================================================================== */
IF DB_ID(N'MoreRhythm_DW') IS NULL
    CREATE DATABASE MoreRhythm_DW;
GO
USE MoreRhythm_DW;
GO

DROP TABLE IF EXISTS dbo.fact_sales, dbo.fact_exchange_rate,
                     dbo.dim_customer, dbo.dim_product, dbo.dim_supplier,
                     dbo.dim_employee, dbo.dim_currency, dbo.dim_date;
GO

/* ------------------------------ DIM_DATE ------------------------------ */
CREATE TABLE dbo.dim_date (
    date_key              int           NOT NULL PRIMARY KEY,   -- AAAAMMDD ; -1 = desconhecida
    full_date             date          NOT NULL,
    day_of_month          tinyint       NOT NULL,
    day_of_year           smallint      NOT NULL,
    day_of_week_number    tinyint       NOT NULL,               -- 1 = segunda ... 7 = domingo
    day_of_week_name      varchar(15)   NOT NULL,
    is_weekend            bit           NOT NULL,
    is_last_day_of_month  bit           NOT NULL,
    iso_week_number       tinyint       NOT NULL,
    iso_year              smallint      NOT NULL,
    month_number          tinyint       NOT NULL,
    month_name            varchar(15)   NOT NULL,
    year_month            char(7)       NOT NULL,               -- 'AAAA-MM'
    quarter_number        tinyint       NOT NULL,
    quarter_name          char(2)       NOT NULL,               -- 'T1'..'T4'
    four_month_number     tinyint       NOT NULL,               -- quadrimestre 1..3
    four_month_name       varchar(20)   NOT NULL,
    semester_number       tinyint       NOT NULL,
    semester_name         varchar(15)   NOT NULL,
    season_name           varchar(10)   NOT NULL,               -- estação (hemisfério norte)
    year_number           smallint      NOT NULL
);

/* ----------------------------- DIM_CURRENCY --------------------------- */
CREATE TABLE dbo.dim_currency (
    currency_key          int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    currency_code         char(3)       NOT NULL,               -- ISO 4217
    currency_name         varchar(40)   NOT NULL,
    currency_symbol       nvarchar(3)   NULL,
    is_reporting_currency bit           NOT NULL DEFAULT 0,     -- EUR = 1
    CONSTRAINT uq_dim_currency_code UNIQUE (currency_code)
);

/* ----------------------------- DIM_CUSTOMER --------------------------- */
CREATE TABLE dbo.dim_customer (
    customer_key      int IDENTITY(1,1) NOT NULL PRIMARY KEY,   -- chave substituta
    customer_number   int           NOT NULL,                   -- chave de negócio CANÓNICA (pós-deduplicação)
    customer_name     varchar(55)   NOT NULL,                   -- T1
    taxpayer_number   varchar(20)   NULL,                       -- T1
    contact           varchar(30)   NULL,                       -- T1
    email             varchar(45)   NULL,                       -- T1
    phone             varchar(60)   NULL,                       -- T1
    mobile            varchar(45)   NULL,                       -- T1
    address           varchar(55)   NULL,                       -- T1
    payment_days      smallint      NULL,                       -- T1
    zip_code          varchar(45)   NULL,                       -- T2
    city              varchar(43)   NOT NULL,                   -- T2  ('Desconhecida' se vazio)
    zone_code         smallint      NOT NULL,                   -- T2
    zone_name         varchar(50)   NOT NULL,                   -- T2
    country           varchar(30)   NOT NULL,                   -- T2  (derivado: Portugal/Espanha)
    customer_type     varchar(20)   NOT NULL,                   -- T2  (Cliente Final, Revendedor, ...)
    segment           varchar(25)   NOT NULL,                   -- T2  (Baixo, Médio, Alto)
    -- controlo SCD / auditoria
    valid_from        datetime2(0)  NOT NULL,
    valid_to          datetime2(0)  NOT NULL DEFAULT '9999-12-31',
    is_current        bit           NOT NULL DEFAULT 1,
    etl_insert_dt     datetime2(0)  NOT NULL DEFAULT SYSDATETIME(),
    etl_update_dt     datetime2(0)  NULL
);
CREATE UNIQUE INDEX ux_dim_customer_current ON dbo.dim_customer (customer_number) WHERE is_current = 1;

/* ----------------------------- DIM_PRODUCT ---------------------------- */
CREATE TABLE dbo.dim_product (
    product_key       int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    product_reference varchar(18)   NOT NULL,                   -- chave de negócio
    designation       varchar(60)   NOT NULL,                   -- T1
    family_reference  varchar(18)   NOT NULL,                   -- T2
    family_name       varchar(60)   NOT NULL,                   -- T2
    category_code     int           NOT NULL,                   -- T2
    category_name     varchar(35)   NOT NULL,                   -- T2
    classification    varchar(20)   NULL,                       -- T2  (Instrumentos, Peças, Acessórios, ...)
    vat_rate          decimal(5,2)  NOT NULL,                   -- T2
    valid_from        datetime2(0)  NOT NULL,
    valid_to          datetime2(0)  NOT NULL DEFAULT '9999-12-31',
    is_current        bit           NOT NULL DEFAULT 1,
    etl_insert_dt     datetime2(0)  NOT NULL DEFAULT SYSDATETIME(),
    etl_update_dt     datetime2(0)  NULL
);
CREATE UNIQUE INDEX ux_dim_product_current ON dbo.dim_product (product_reference) WHERE is_current = 1;

/* ----------------------------- DIM_SUPPLIER --------------------------- */
CREATE TABLE dbo.dim_supplier (
    supplier_key      int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    supplier_number   int           NOT NULL,                   -- chave de negócio
    supplier_name     varchar(55)   NOT NULL,                   -- T1
    taxpayer_number   varchar(20)   NULL,                       -- T1
    contact           varchar(30)   NULL,                       -- T1
    contact_position  varchar(15)   NULL,                       -- T1
    email             varchar(45)   NULL,                       -- T1
    phone             varchar(60)   NULL,                       -- T1
    mobile            varchar(45)   NULL,                       -- T1
    address           varchar(55)   NULL,                       -- T1
    payment_days      smallint      NULL,                       -- T1
    nationality       varchar(20)   NULL,                       -- T1
    zip_code          varchar(45)   NULL,                       -- T2
    city              varchar(43)   NOT NULL,                   -- T2
    zone_code         smallint      NOT NULL,                   -- T2
    zone_name         varchar(50)   NOT NULL,                   -- T2
    supplier_type     varchar(20)   NOT NULL,                   -- T2  (Material, Serviços)
    valid_from        datetime2(0)  NOT NULL,
    valid_to          datetime2(0)  NOT NULL DEFAULT '9999-12-31',
    is_current        bit           NOT NULL DEFAULT 1,
    etl_insert_dt     datetime2(0)  NOT NULL DEFAULT SYSDATETIME(),
    etl_update_dt     datetime2(0)  NULL
);
CREATE UNIQUE INDEX ux_dim_supplier_current ON dbo.dim_supplier (supplier_number) WHERE is_current = 1;

/* ----------------------------- DIM_EMPLOYEE --------------------------- */
CREATE TABLE dbo.dim_employee (
    employee_key      int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    employee_number   smallint      NOT NULL,                   -- chave de negócio
    employee_code     varchar(20)   NULL,                       -- T1
    employee_name     varchar(30)   NOT NULL,                   -- T1
    email             varchar(100)  NULL,                       -- T1
    role_group        varchar(20)   NOT NULL,                   -- T2  (Vendedor, Administrativo, Administrador)
    department        varchar(20)   NOT NULL,                   -- T2
    chief_number      smallint      NULL,                       -- T2  (NULL = sem chefia)
    chief_name        varchar(30)   NULL,                       -- T2  (desnormalizado)
    valid_from        datetime2(0)  NOT NULL,
    valid_to          datetime2(0)  NOT NULL DEFAULT '9999-12-31',
    is_current        bit           NOT NULL DEFAULT 1,
    etl_insert_dt     datetime2(0)  NOT NULL DEFAULT SYSDATETIME(),
    etl_update_dt     datetime2(0)  NULL
);
CREATE UNIQUE INDEX ux_dim_employee_current ON dbo.dim_employee (employee_number) WHERE is_current = 1;

/* ------------------------- FACT_EXCHANGE_RATE ------------------------- */
CREATE TABLE dbo.fact_exchange_rate (
    date_key          int           NOT NULL REFERENCES dbo.dim_date (date_key),
    currency_key      int           NOT NULL REFERENCES dbo.dim_currency (currency_key),
    rate_to_eur       decimal(18,8) NOT NULL,
    CONSTRAINT pk_fact_exchange_rate PRIMARY KEY (date_key, currency_key)
);

/* ------------------------------ FACT_SALES ---------------------------- */
CREATE TABLE dbo.fact_sales (
    sales_key             bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
    -- dimensões
    date_key              int NOT NULL REFERENCES dbo.dim_date (date_key),          -- data da fatura
    payment_date_key      int NOT NULL REFERENCES dbo.dim_date (date_key),          -- role-playing (-1 se vazio)
    customer_key          int NOT NULL REFERENCES dbo.dim_customer (customer_key),
    product_key           int NOT NULL REFERENCES dbo.dim_product (product_key),
    supplier_key          int NOT NULL REFERENCES dbo.dim_supplier (supplier_key),  -- fornecedor do produto à data da venda
    employee_key          int NOT NULL REFERENCES dbo.dim_employee (employee_key),
    currency_key          int NOT NULL REFERENCES dbo.dim_currency (currency_key),  -- moeda do documento
    -- dimensões degeneradas
    invoice_id            char(25)      NOT NULL,
    invoice_line_id       char(25)      NOT NULL,
    -- medidas aditivas
    quantity              decimal(14,4) NOT NULL,
    -- moeda do documento
    unit_price_orig       decimal(19,6) NOT NULL,          -- não aditiva
    net_amount_orig       decimal(19,6) NOT NULL,          -- sem IVA, sem frete
    vat_amount_orig       decimal(19,6) NOT NULL,
    shipping_amount_orig  decimal(19,6) NOT NULL,          -- frete da fatura rateado pela linha
    exchange_rate_to_eur  decimal(18,8) NOT NULL,          -- taxa usada (não aditiva)
    -- moeda de uniformização (EUR)
    net_amount_eur        decimal(19,6) NOT NULL,
    vat_amount_eur        decimal(19,6) NOT NULL,
    shipping_amount_eur   decimal(19,6) NOT NULL,
    amount_inc_vat_eur    decimal(19,6) NOT NULL,          -- net + vat (sem frete)
    -- auditoria
    source_last_update_dt datetime2(0)  NULL,
    etl_insert_dt         datetime2(0)  NOT NULL DEFAULT SYSDATETIME(),
    etl_update_dt         datetime2(0)  NULL,
    CONSTRAINT uq_fact_sales_line UNIQUE (invoice_line_id)
);
CREATE INDEX ix_fact_sales_date     ON dbo.fact_sales (date_key);
CREATE INDEX ix_fact_sales_customer ON dbo.fact_sales (customer_key);
CREATE INDEX ix_fact_sales_product  ON dbo.fact_sales (product_key);
CREATE INDEX ix_fact_sales_supplier ON dbo.fact_sales (supplier_key);
CREATE INDEX ix_fact_sales_employee ON dbo.fact_sales (employee_key);
GO

/* ------------------- MEMBROS "DESCONHECIDO" (chave -1) ----------------- */
SET IDENTITY_INSERT dbo.dim_customer ON;
INSERT INTO dbo.dim_customer (customer_key, customer_number, customer_name, city, zone_code, zone_name,
                              country, customer_type, segment, valid_from)
VALUES (-1, -1, 'Desconhecido', 'Desconhecida', -1, 'Desconhecida', 'Desconhecido', 'Desconhecido', 'Desconhecido', '1900-01-01');
SET IDENTITY_INSERT dbo.dim_customer OFF;

SET IDENTITY_INSERT dbo.dim_product ON;
INSERT INTO dbo.dim_product (product_key, product_reference, designation, family_reference, family_name,
                             category_code, category_name, vat_rate, valid_from)
VALUES (-1, '-1', 'Desconhecido', '-1', 'Desconhecida', -1, 'Desconhecida', 0, '1900-01-01');
SET IDENTITY_INSERT dbo.dim_product OFF;

SET IDENTITY_INSERT dbo.dim_supplier ON;
INSERT INTO dbo.dim_supplier (supplier_key, supplier_number, supplier_name, city, zone_code, zone_name,
                              supplier_type, valid_from)
VALUES (-1, -1, 'Desconhecido', 'Desconhecida', -1, 'Desconhecida', 'Desconhecido', '1900-01-01');
SET IDENTITY_INSERT dbo.dim_supplier OFF;

SET IDENTITY_INSERT dbo.dim_employee ON;
INSERT INTO dbo.dim_employee (employee_key, employee_number, employee_name, role_group, department, valid_from)
VALUES (-1, -1, 'Desconhecido', 'Desconhecido', 'Desconhecido', '1900-01-01');
SET IDENTITY_INSERT dbo.dim_employee OFF;

INSERT INTO dbo.dim_currency (currency_code, currency_name, currency_symbol, is_reporting_currency) VALUES
    ('EUR', 'Euro',            N'€', 1),
    ('GBP', 'Libra esterlina', N'£', 0);   -- já preparada para a futura sucursal no Reino Unido
GO
