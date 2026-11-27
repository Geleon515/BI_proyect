/* =====================================================================
   04_consultas_OLAP_KPIs.sql
   Consultas de validación y ejemplos de operaciones OLAP (Semana 5)
   sobre DM_SmartFit. Sirven para comprobar los números del dashboard.
   ===================================================================== */
USE DM_SmartFit;
GO

/* 1. ROLL-UP: ingresos cobrados por año → trimestre (con subtotales) */
SELECT t.anio, t.nombre_trimestre, SUM(f.monto_cobrado) AS ingresos_soles
FROM dbo.Fact_Pagos f JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
GROUP BY ROLLUP (t.anio, t.nombre_trimestre)
ORDER BY t.anio, t.nombre_trimestre;

/* 2. DRILL-DOWN: visitas por zona → distrito → sede (2025) */
SELECT s.zona, s.distrito, s.nombre_sede, SUM(f.cantidad_visitas) AS visitas
FROM dbo.Fact_Asistencia f
JOIN dbo.Dim_Sede s   ON s.sk_sede = f.sk_sede
JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
WHERE t.anio = 2025
GROUP BY s.zona, s.distrito, s.nombre_sede
ORDER BY s.zona, visitas DESC;

/* 3. SLICE: solo enero 2025 — altas por canal */
SELECT c.nombre_canal, SUM(f.cantidad_mov) AS altas
FROM dbo.Fact_MovMembresia f
JOIN dbo.Dim_TipoMovimiento m ON m.sk_tipo_mov = f.sk_tipo_mov
JOIN dbo.Dim_Canal c          ON c.sk_canal = f.sk_canal
JOIN dbo.Dim_Tiempo t         ON t.sk_tiempo = f.sk_tiempo
WHERE m.codigo_mov = 'ALTA' AND t.anio_mes = '2025-01'
GROUP BY c.nombre_canal;

/* 4. DICE: Plan Black + Lima Moderna + hora pico + días laborables */
SELECT h.hora_texto, SUM(f.cantidad_visitas) AS visitas
FROM dbo.Fact_Asistencia f
JOIN dbo.Dim_Plan p   ON p.sk_plan = f.sk_plan
JOIN dbo.Dim_Sede s   ON s.sk_sede = f.sk_sede
JOIN dbo.Dim_Hora h   ON h.sk_hora = f.sk_hora
JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
WHERE p.codigo_plan = 'BLACK' AND s.zona = 'Lima Moderna' AND h.es_hora_pico = 1 AND t.es_fin_semana = 0
GROUP BY h.hora_texto ORDER BY h.hora_texto;

/* 5. PIVOT: visitas por día de la semana (filas) y franja horaria (columnas) */
SELECT nombre_dia, [Mañana temprano], [Media mañana], [Mediodía], [Tarde], [Noche (pico)], [Noche tardía]
FROM (SELECT t.dia_semana, t.nombre_dia, h.franja_horaria, f.cantidad_visitas
      FROM dbo.Fact_Asistencia f
      JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
      JOIN dbo.Dim_Hora h   ON h.sk_hora = f.sk_hora) src
PIVOT (SUM(cantidad_visitas) FOR franja_horaria IN
      ([Mañana temprano], [Media mañana], [Mediodía], [Tarde], [Noche (pico)], [Noche tardía])) pv
ORDER BY dia_semana;

/* 6. DRILL-ACROSS: ingresos vs. visitas por sede (dos hechos, dimensión conformada Sede) */
WITH ing AS (SELECT sk_sede, SUM(monto_cobrado) AS ingresos FROM dbo.Fact_Pagos GROUP BY sk_sede),
     vis AS (SELECT sk_sede, SUM(cantidad_visitas) AS visitas FROM dbo.Fact_Asistencia GROUP BY sk_sede)
SELECT s.nombre_sede, ing.ingresos, vis.visitas,
       CAST(ing.ingresos / NULLIF(vis.visitas, 0) AS DECIMAL(10,2)) AS ingreso_por_visita
FROM dbo.Dim_Sede s
LEFT JOIN ing ON ing.sk_sede = s.sk_sede
LEFT JOIN vis ON vis.sk_sede = s.sk_sede
ORDER BY ing.ingresos DESC;

/* 7. SEMI-ADITIVA: socios activos al cierre de cada mes (NO se suma en el tiempo) */
SELECT t.anio_mes, SUM(f.socios_activos) AS socios_activos_cierre
FROM dbo.Fact_SnapshotSocios f
JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
WHERE t.fecha = EOMONTH(t.fecha)          -- último día del mes
GROUP BY t.anio_mes ORDER BY t.anio_mes;

/* 8. KPI: tasa de churn mensual = bajas del mes / socios activos al inicio del mes */
WITH bajas AS (
    SELECT t.anio_mes, SUM(f.cantidad_mov) AS bajas
    FROM dbo.Fact_MovMembresia f
    JOIN dbo.Dim_TipoMovimiento m ON m.sk_tipo_mov = f.sk_tipo_mov
    JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
    WHERE m.categoria_mov = 'Pérdida'
    GROUP BY t.anio_mes),
activos_ini AS (
    SELECT t.anio_mes, SUM(f.socios_activos) AS activos
    FROM dbo.Fact_SnapshotSocios f
    JOIN dbo.Dim_Tiempo t ON t.sk_tiempo = f.sk_tiempo
    WHERE t.dia = 1
    GROUP BY t.anio_mes)
SELECT a.anio_mes, a.activos, b.bajas,
       CAST(100.0 * b.bajas / a.activos AS DECIMAL(5,2)) AS churn_pct
FROM activos_ini a JOIN bajas b ON b.anio_mes = a.anio_mes
ORDER BY a.anio_mes;

/* 9. KPI: ocupación en hora pico vs. aforo (visitas promedio por hora pico / aforo) */
SELECT s.nombre_sede, s.aforo,
       CAST(AVG(1.0 * x.visitas) AS DECIMAL(8,1)) AS visitas_prom_hora_pico,
       CAST(100.0 * AVG(1.0 * x.visitas) / s.aforo AS DECIMAL(5,2)) AS pct_ocupacion_ingresos
FROM (SELECT f.sk_sede, f.sk_tiempo, f.sk_hora, SUM(f.cantidad_visitas) AS visitas
      FROM dbo.Fact_Asistencia f JOIN dbo.Dim_Hora h ON h.sk_hora = f.sk_hora
      WHERE h.es_hora_pico = 1
      GROUP BY f.sk_sede, f.sk_tiempo, f.sk_hora) x
JOIN dbo.Dim_Sede s ON s.sk_sede = x.sk_sede
GROUP BY s.nombre_sede, s.aforo ORDER BY pct_ocupacion_ingresos DESC;

/* 10. KPI: tasa de rechazo de cobros por método de pago */
SELECT m.nombre_metodo,
       SUM(f.cantidad_pagos) AS intentos,
       SUM(CAST(f.es_rechazado AS INT)) AS rechazados,
       CAST(100.0 * SUM(CAST(f.es_rechazado AS INT)) / SUM(f.cantidad_pagos) AS DECIMAL(5,2)) AS pct_rechazo
FROM dbo.Fact_Pagos f JOIN dbo.Dim_MetodoPago m ON m.sk_metodo = f.sk_metodo
GROUP BY m.nombre_metodo;

/* 11. SCD2 en acción: socios con más de una versión (cambio de plan o reactivación) */
SELECT TOP (10) id_socio, nombre_completo, nro_membresia, plan_vigente, fecha_inicio_vig, fecha_fin_vig, es_actual
FROM dbo.Dim_Socio
WHERE id_socio IN (SELECT id_socio FROM dbo.Dim_Socio GROUP BY id_socio HAVING COUNT(*) > 1)
ORDER BY id_socio, nro_membresia;
GO
