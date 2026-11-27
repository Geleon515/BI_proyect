--4.2 VALIDEZ: montos en 0 
SELECT concepto, id_promocion, COUNT(*) AS cantidad
FROM dbo.pagos
WHERE monto <= 0
GROUP BY concepto, id_promocion
ORDER BY cantidad DESC;