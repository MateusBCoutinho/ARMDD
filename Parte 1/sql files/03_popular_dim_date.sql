/* =====================================================================
   03_popular_dim_date.sql
   Popula dbo.dim_date de 2017-01-01 a 2035-12-31 (+ membro -1 "Desconhecida").
   Independente do idioma/DATEFIRST do servidor (nomes em PT escritos à mão;
   dia da semana calculado a partir de 1900-01-01, que foi uma segunda-feira).
   Estações do ano (hemisfério norte, datas aproximadas fixas):
     Primavera 20/03-20/06 | Verão 21/06-21/09 | Outono 22/09-20/12 | Inverno 21/12-19/03
   ===================================================================== */
USE MoreRhythm_DW;
GO
SET NOCOUNT ON;
DELETE FROM dbo.fact_sales;          -- só para permitir re-execução em ambiente de desenvolvimento
DELETE FROM dbo.fact_exchange_rate;
DELETE FROM dbo.dim_date;

-- Membro desconhecido
INSERT INTO dbo.dim_date VALUES
    (-1, '1900-01-01', 1, 1, 1, 'Desconhecido', 0, 0, 1, 1900, 1, 'Desconhecido', '1900-01', 1, 'T1', 1,
     'Desconhecido', 1, 'Desconhecido', 'Desconhecida', 1900);

;WITH d AS (
    SELECT CAST('2017-01-01' AS date) AS dt
    UNION ALL
    SELECT DATEADD(DAY, 1, dt) FROM d WHERE dt < '2035-12-31'
),
x AS (
    SELECT dt,
           DATEDIFF(DAY, '19000101', dt) % 7 AS dow0,   -- 0 = segunda ... 6 = domingo
           MONTH(dt) AS m, DAY(dt) AS dd, YEAR(dt) AS y
    FROM d
)
INSERT INTO dbo.dim_date
SELECT
    y * 10000 + m * 100 + dd                                   AS date_key,
    dt                                                         AS full_date,
    dd                                                         AS day_of_month,
    DATEPART(DAYOFYEAR, dt)                                    AS day_of_year,
    dow0 + 1                                                   AS day_of_week_number,
    CHOOSE(dow0 + 1, 'Segunda-feira','Terça-feira','Quarta-feira','Quinta-feira',
                     'Sexta-feira','Sábado','Domingo')         AS day_of_week_name,
    CASE WHEN dow0 >= 5 THEN 1 ELSE 0 END                      AS is_weekend,
    CASE WHEN dt = EOMONTH(dt) THEN 1 ELSE 0 END               AS is_last_day_of_month,
    DATEPART(ISO_WEEK, dt)                                     AS iso_week_number,
    YEAR(DATEADD(DAY, 3 - dow0, dt))                           AS iso_year,          -- ano da quinta-feira dessa semana
    m                                                          AS month_number,
    CHOOSE(m, 'Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho',
              'Agosto','Setembro','Outubro','Novembro','Dezembro') AS month_name,
    CONVERT(char(7), dt, 126)                                  AS year_month,
    (m - 1) / 3 + 1                                            AS quarter_number,
    'T' + CAST((m - 1) / 3 + 1 AS char(1))                     AS quarter_name,
    (m - 1) / 4 + 1                                            AS four_month_number,
    CAST((m - 1) / 4 + 1 AS varchar(1)) + 'º Quadrimestre'     AS four_month_name,
    (m - 1) / 6 + 1                                            AS semester_number,
    CAST((m - 1) / 6 + 1 AS varchar(1)) + 'º Semestre'         AS semester_name,
    CASE
        WHEN (m = 3 AND dd >= 20) OR m IN (4, 5) OR (m = 6 AND dd <= 20)  THEN 'Primavera'
        WHEN (m = 6 AND dd >= 21) OR m IN (7, 8) OR (m = 9 AND dd <= 21)  THEN 'Verão'
        WHEN (m = 9 AND dd >= 22) OR m IN (10, 11) OR (m = 12 AND dd <= 20) THEN 'Outono'
        ELSE 'Inverno'
    END                                                        AS season_name,
    y                                                          AS year_number
FROM x
OPTION (MAXRECURSION 0);

SELECT COUNT(*) AS linhas_dim_date, MIN(full_date) AS inicio, MAX(full_date) AS fim FROM dbo.dim_date WHERE date_key > 0;
GO
