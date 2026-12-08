-- Executar na base de staging, depois do carregamento SSIS.
-- Estado mais recente de cada documento publicado ou rejeitado.
WITH UltimaDecisao AS (
    SELECT d.*, ROW_NUMBER() OVER (
        PARTITION BY d.SourceSystem, d.InvoiceId ORDER BY d.BatchId DESC
    ) AS Ordem
    FROM dq.InvoiceDecision AS d
    JOIN etl.Batch AS b ON b.BatchId = d.BatchId AND b.Status = 'SUCCESS'
)
SELECT Decision AS Decisao, ReasonCode AS Motivo,
       COUNT(*) AS Faturas,
       SUM(ExpectedLines) AS LinhasOrigem,
       SUM(ValidatedLines) AS LinhasPublicadas
FROM UltimaDecisao
WHERE Ordem = 1
GROUP BY Decision, ReasonCode
ORDER BY Decisao, Motivo;

-- Avisos da carga inicial, separados das rejeições de faturas.
SELECT EntityName AS Entidade, RuleCode AS Aviso, COUNT(DISTINCT SourceKey) AS Registos
FROM dq.Warning
WHERE BatchId = (SELECT MIN(BatchId) FROM etl.Batch WHERE Status = 'SUCCESS')
GROUP BY EntityName, RuleCode
ORDER BY Entidade, Aviso;
