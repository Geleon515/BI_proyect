-- 4.3 Perfil general: estados y conceptos
SELECT concepto, estado, COUNT(*) AS cantidad, SUM(monto) AS monto_total
FROM dbo.pagos
GROUP BY concepto, estado
ORDER BY concepto, estado;