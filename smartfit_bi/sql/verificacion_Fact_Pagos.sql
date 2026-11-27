USE DM_SmartFit;
SELECT COUNT(*) AS pagos FROM dbo.Fact_Pagos;                              -- 317,156
SELECT SUM(monto_cobrado) AS ingresos FROM dbo.Fact_Pagos;                 -- 30,028,798.43
SELECT CAST(100.0 * SUM(CAST(es_rechazado AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS pct_rechazo
FROM dbo.Fact_Pagos;                                                       -- 6.18