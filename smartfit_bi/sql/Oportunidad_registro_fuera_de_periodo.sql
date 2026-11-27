-- 5.4 OPORTUNIDAD: registros fuera del periodo del extracto (2024-2025)
SELECT MIN(fecha_hora_ingreso) AS primera, MAX(fecha_hora_ingreso) AS ultima,
       SUM(CASE WHEN fecha_hora_ingreso < '2024-01-01' OR fecha_hora_ingreso >= '2026-01-01'
                THEN 1 ELSE 0 END) AS fuera_de_periodo
FROM dbo.asistencias;