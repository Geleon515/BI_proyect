-- 5.2 VALIDEZ: salida menor o igual al ingreso
SELECT COUNT(*) AS salida_antes_de_ingreso
FROM dbo.asistencias
WHERE fecha_hora_salida <= fecha_hora_ingreso;