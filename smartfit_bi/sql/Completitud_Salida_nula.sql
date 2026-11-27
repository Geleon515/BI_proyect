-- 5.1 COMPLETITUD: salida nula
SELECT COUNT(*) AS salida_nula
FROM dbo.asistencias
WHERE fecha_hora_salida IS NULL;