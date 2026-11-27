-- 5.5 Perfil general: permanencia (minutos) en registros válidos
SELECT MIN(DATEDIFF(MINUTE, fecha_hora_ingreso, fecha_hora_salida)) AS min_minutos,
       AVG(DATEDIFF(MINUTE, fecha_hora_ingreso, fecha_hora_salida)) AS prom_minutos,
       MAX(DATEDIFF(MINUTE, fecha_hora_ingreso, fecha_hora_salida)) AS max_minutos
FROM dbo.asistencias
WHERE fecha_hora_salida > fecha_hora_ingreso;