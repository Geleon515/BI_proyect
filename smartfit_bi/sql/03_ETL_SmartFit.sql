/* =====================================================================
   03_ETL_SmartFit.sql
   ETL de referencia en T-SQL: SmartFit_OLTP  →  DM_SmartFit
   Cada bloque equivale a una tarea del paquete SSIS:
     - "Execute SQL Task" para limpiar / truncar
     - "Data Flow Task" (OLE DB Source → transformaciones → OLE DB Destination)
   Úselo para validar resultados o como guía para armar el paquete en
   Visual Studio. Estrategia: carga completa (full load) del extracto
   2024-2025; la Dim_Socio se reconstruye con historial SCD Tipo 2.

   Limpiezas aplicadas (ver log_errores_sembrados.txt):
     T1 socios duplicados por DNI          T5 pagos duplicados
     T2 sexo con formatos distintos        T6 doble lectura de torniquete
     T3 distritos mal escritos             T7 salida nula o < ingreso
     T4 fechas de nacimiento inválidas
   ===================================================================== */
USE DM_SmartFit;
GO
SET NOCOUNT ON;
SET DATEFIRST 1;

DECLARE @ini DATE = '2024-01-01', @fin DATE = '2025-12-31', @leidas INT, @cargadas INT;

/* ------------------------------------------------------------------
   PASO 0. Limpiar el Data Mart (orden: hechos → dimensiones)
   ------------------------------------------------------------------ */
TRUNCATE TABLE dbo.Fact_SnapshotSocios;
TRUNCATE TABLE dbo.Fact_MovMembresia;
TRUNCATE TABLE dbo.Fact_Pagos;
TRUNCATE TABLE dbo.Fact_Asistencia;
-- (si la tabla ya tuvo filas se reinicia el IDENTITY para que las SK vuelvan a empezar en 1)
IF EXISTS (SELECT 1 FROM dbo.Dim_Socio)     BEGIN DELETE FROM dbo.Dim_Socio;     DBCC CHECKIDENT ('dbo.Dim_Socio', RESEED, 0) WITH NO_INFOMSGS; END
IF EXISTS (SELECT 1 FROM dbo.Dim_Sede)      BEGIN DELETE FROM dbo.Dim_Sede;      DBCC CHECKIDENT ('dbo.Dim_Sede', RESEED, 0) WITH NO_INFOMSGS; END
IF EXISTS (SELECT 1 FROM dbo.Dim_Plan)      BEGIN DELETE FROM dbo.Dim_Plan;      DBCC CHECKIDENT ('dbo.Dim_Plan', RESEED, 0) WITH NO_INFOMSGS; END
IF EXISTS (SELECT 1 FROM dbo.Dim_Promocion) BEGIN DELETE FROM dbo.Dim_Promocion; DBCC CHECKIDENT ('dbo.Dim_Promocion', RESEED, 0) WITH NO_INFOMSGS; END
DROP TABLE IF EXISTS stg.socio, stg.socio_mapa, stg.distrito, stg.membresia, stg.asistencia, stg.pago;

/* ------------------------------------------------------------------
   PASO 1. Dimensiones simples
   ------------------------------------------------------------------ */
INSERT INTO dbo.Dim_Sede (id_sede, nombre_sede, distrito, ciudad, zona, aforo, fecha_apertura, anio_apertura, tipo_sede)
SELECT id_sede, nombre_sede, distrito, ciudad, zona, aforo, fecha_apertura, YEAR(fecha_apertura),
       CASE WHEN fecha_apertura >= @ini THEN 'Nueva (2024-2025)' ELSE 'Consolidada' END
FROM SmartFit_OLTP.dbo.sedes;
INSERT INTO etl.log_carga (paso, filas_leidas, filas_cargadas, filas_descartadas)
VALUES ('Dim_Sede', @@ROWCOUNT, @@ROWCOUNT, 0);

INSERT INTO dbo.Dim_Plan (id_plan, codigo_plan, nombre_plan, acceso_multisede, clases_grupales, invitados_mes, precio_actual)
SELECT p.id_plan, p.codigo_plan, p.nombre_plan,
       CASE WHEN p.acceso_multisede = 1 THEN 'Sí' ELSE 'No' END,
       CASE WHEN p.clases_grupales  = 1 THEN 'Sí' ELSE 'No' END,
       p.invitados_mes, pr.precio
FROM SmartFit_OLTP.dbo.planes p
JOIN SmartFit_OLTP.dbo.planes_precio pr
  ON pr.id_plan = p.id_plan AND pr.concepto = 'MENSUALIDAD' AND pr.vigente_hasta IS NULL;
INSERT INTO etl.log_carga (paso, filas_cargadas) VALUES ('Dim_Plan', @@ROWCOUNT);

INSERT INTO dbo.Dim_Promocion (id_promocion, codigo_promocion, nombre_promocion, tipo_promocion,
                               dto_inscripcion_pct, dto_primer_mes_pct)
SELECT id_promocion, codigo_promocion, nombre_promocion,
       CASE WHEN codigo_promocion = 'SIN_PROMO' THEN 'Ninguna'
            WHEN codigo_promocion = 'INAUGURACION' THEN 'Inauguración'
            ELSE 'Estacional' END,
       dto_inscripcion_pct, dto_primer_mes_pct
FROM SmartFit_OLTP.dbo.promociones;
INSERT INTO etl.log_carga (paso, filas_cargadas) VALUES ('Dim_Promocion', @@ROWCOUNT);

/* ------------------------------------------------------------------
   PASO 2. Staging de socios (T1, T2, T3, T4)
   ------------------------------------------------------------------ */
-- Catálogo de distritos válidos (lookup para estandarizar)
CREATE TABLE stg.distrito (distrito VARCHAR(50) NOT NULL);
INSERT INTO stg.distrito (distrito)
SELECT DISTINCT distrito FROM SmartFit_OLTP.dbo.sedes
UNION
SELECT v FROM (VALUES ('Barranco'),('Magdalena del Mar'),('Breña'),('Lima Cercado'),('Rímac'),
     ('Comas'),('Carabayllo'),('Puente Piedra'),('Santa Anita'),('El Agustino'),('Villa El Salvador'),
     ('Villa María del Triunfo'),('Surquillo'),('La Victoria'),('Bellavista'),('Ventanilla')) AS x(v);

-- T1: el registro "bueno" de cada DNI es el más antiguo (es el que tiene membresías)
SELECT s.id_socio, s.dni,
       ROW_NUMBER() OVER (PARTITION BY s.dni ORDER BY s.fecha_registro, s.id_socio) AS rn,
       FIRST_VALUE(s.id_socio) OVER (PARTITION BY s.dni ORDER BY s.fecha_registro, s.id_socio) AS id_socio_canonico
INTO stg.socio_mapa
FROM SmartFit_OLTP.dbo.socios s;

SELECT  s.id_socio,
        s.dni,
        LTRIM(RTRIM(s.nombres)) + ' ' + LTRIM(RTRIM(s.apellido_paterno)) + ' ' + LTRIM(RTRIM(s.apellido_materno)) AS nombre_completo,
        -- T2: estandarizar sexo
        CASE WHEN UPPER(LTRIM(RTRIM(s.sexo))) IN ('M', 'MASC', 'MASCULINO') THEN 'Masculino'
             WHEN UPPER(LTRIM(RTRIM(s.sexo))) IN ('F', 'FEM', 'FEMENINO')  THEN 'Femenino'
             ELSE 'No especificado' END AS sexo,
        -- T4: fecha de nacimiento inválida → NULL (menor de 16 años o antes de 1930)
        CASE WHEN s.fecha_nacimiento < '1930-01-01'
               OR s.fecha_nacimiento > DATEADD(YEAR, -16, s.fecha_registro) THEN NULL
             ELSE s.fecha_nacimiento END AS fecha_nacimiento,
        -- T3: distrito estandarizado (comparación sin mayúsculas ni tildes)
        ISNULL(d.distrito, 'No especificado') AS distrito_residencia,
        s.canal_registro, s.fecha_registro, s.id_sede_base
INTO stg.socio
FROM SmartFit_OLTP.dbo.socios s
JOIN stg.socio_mapa m ON m.id_socio = s.id_socio AND m.rn = 1
LEFT JOIN stg.distrito d
       ON LTRIM(RTRIM(s.distrito_residencia)) COLLATE Latin1_General_CI_AI
        = d.distrito COLLATE Latin1_General_CI_AI;

SELECT @leidas = COUNT(*) FROM SmartFit_OLTP.dbo.socios;
SELECT @cargadas = COUNT(*) FROM stg.socio;
INSERT INTO etl.log_carga (paso, filas_leidas, filas_cargadas, filas_descartadas, observacion)
VALUES ('stg.socio (T1-T4)', @leidas, @cargadas, @leidas - @cargadas, 'Descartados = registros duplicados por DNI');

/* ------------------------------------------------------------------
   PASO 3. Dim_Socio con historial SCD Tipo 2
   Cada membresía (alta, cambio de plan, reactivación) genera una versión.
   ------------------------------------------------------------------ */
SELECT  mb.*,
        m.id_socio_canonico,
        ROW_NUMBER() OVER (PARTITION BY m.id_socio_canonico ORDER BY mb.fecha_inicio) AS nro_membresia,
        LEAD(mb.fecha_inicio) OVER (PARTITION BY m.id_socio_canonico ORDER BY mb.fecha_inicio) AS inicio_siguiente
INTO stg.membresia
FROM SmartFit_OLTP.dbo.membresias mb
JOIN stg.socio_mapa m ON m.id_socio = mb.id_socio;

INSERT INTO dbo.Dim_Socio (id_socio, dni, nombre_completo, sexo, fecha_nacimiento, edad, rango_edad,
        distrito_residencia, vive_cerca_sede, canal_registro, fecha_registro,
        plan_vigente, nro_membresia, fecha_inicio_vig, fecha_fin_vig, es_actual)
SELECT  s.id_socio, s.dni, s.nombre_completo, s.sexo, s.fecha_nacimiento,
        e.edad,
        CASE WHEN e.edad IS NULL THEN 'Sin dato'
             WHEN e.edad < 25 THEN '18-24' WHEN e.edad < 35 THEN '25-34'
             WHEN e.edad < 45 THEN '35-44' WHEN e.edad < 60 THEN '45-59'
             ELSE '60+' END,
        s.distrito_residencia,
        CASE WHEN s.distrito_residencia = sd.distrito THEN 'Sí' ELSE 'No' END,
        s.canal_registro, s.fecha_registro,
        p.codigo_plan,
        mb.nro_membresia,
        CASE WHEN mb.nro_membresia = 1 THEN s.fecha_registro ELSE mb.fecha_inicio END,
        ISNULL(DATEADD(DAY, -1, mb.inicio_siguiente), '9999-12-31'),
        CASE WHEN mb.inicio_siguiente IS NULL THEN 1 ELSE 0 END
FROM stg.membresia mb
JOIN stg.socio s                    ON s.id_socio = mb.id_socio_canonico
JOIN SmartFit_OLTP.dbo.sedes sd     ON sd.id_sede = s.id_sede_base
JOIN SmartFit_OLTP.dbo.planes p     ON p.id_plan = mb.id_plan
CROSS APPLY (SELECT CAST(DATEDIFF(DAY, s.fecha_nacimiento, @fin) / 365.25 AS TINYINT) AS edad) e;
INSERT INTO etl.log_carga (paso, filas_cargadas, observacion)
VALUES ('Dim_Socio (SCD2)', @@ROWCOUNT, 'Una versión por membresía del socio');

/* ------------------------------------------------------------------
   PASO 4. Fact_Asistencia (T6, T7)
   ------------------------------------------------------------------ */
SELECT  a.id_asistencia, m.id_socio_canonico AS id_socio, a.id_sede,
        a.fecha_hora_ingreso, a.fecha_hora_salida,
        DATEDIFF(SECOND,
                 LAG(a.fecha_hora_ingreso) OVER (PARTITION BY m.id_socio_canonico, a.id_sede
                                                 ORDER BY a.fecha_hora_ingreso, a.id_asistencia),
                 a.fecha_hora_ingreso) AS seg_desde_anterior
INTO stg.asistencia
FROM SmartFit_OLTP.dbo.asistencias a
JOIN stg.socio_mapa m ON m.id_socio = a.id_socio
WHERE a.fecha_hora_ingreso >= @ini AND a.fecha_hora_ingreso < DATEADD(DAY, 1, @fin);
SET @leidas = @@ROWCOUNT;

INSERT INTO dbo.Fact_Asistencia (sk_tiempo, sk_hora, sk_socio, sk_sede, sk_plan, id_asistencia,
                                 cantidad_visitas, minutos_permanencia, es_otra_sede)
SELECT  CONVERT(INT, CONVERT(CHAR(8), a.fecha_hora_ingreso, 112)),
        DATEPART(HOUR, a.fecha_hora_ingreso),
        ds.sk_socio,
        dse.sk_sede,
        dp.sk_plan,
        a.id_asistencia,
        1,
        -- T7: salida nula o menor que el ingreso → minutos desconocidos (NULL)
        CASE WHEN a.fecha_hora_salida IS NULL OR a.fecha_hora_salida <= a.fecha_hora_ingreso THEN NULL
             ELSE DATEDIFF(MINUTE, a.fecha_hora_ingreso, a.fecha_hora_salida) END,
        CASE WHEN a.id_sede <> mb.id_sede_base THEN 1 ELSE 0 END
FROM stg.asistencia a
JOIN stg.membresia mb
  ON mb.id_socio_canonico = a.id_socio
 AND CAST(a.fecha_hora_ingreso AS DATE) >= mb.fecha_inicio
 AND (mb.fecha_fin IS NULL OR CAST(a.fecha_hora_ingreso AS DATE) < mb.fecha_fin)
JOIN dbo.Dim_Socio ds
  ON ds.id_socio = a.id_socio
 AND CAST(a.fecha_hora_ingreso AS DATE) BETWEEN ds.fecha_inicio_vig AND ds.fecha_fin_vig
JOIN dbo.Dim_Sede dse ON dse.id_sede = a.id_sede
JOIN dbo.Dim_Plan dp  ON dp.id_plan = mb.id_plan
WHERE a.seg_desde_anterior IS NULL OR a.seg_desde_anterior > 120;   -- T6: doble lectura < 2 min
SET @cargadas = @@ROWCOUNT;
INSERT INTO etl.log_carga (paso, filas_leidas, filas_cargadas, filas_descartadas, observacion)
VALUES ('Fact_Asistencia (T6-T7)', @leidas, @cargadas, @leidas - @cargadas,
        'Descartadas = dobles lecturas de torniquete');

/* ------------------------------------------------------------------
   PASO 5. Fact_Pagos (T5)
   ------------------------------------------------------------------ */
SELECT  p.*, m.id_socio_canonico,
        ROW_NUMBER() OVER (PARTITION BY p.id_membresia, p.fecha_pago, p.concepto, p.monto,
                                        p.nro_intento, p.estado
                           ORDER BY p.id_pago) AS rn
INTO stg.pago
FROM SmartFit_OLTP.dbo.pagos p
JOIN stg.socio_mapa m ON m.id_socio = p.id_socio
WHERE p.fecha_pago BETWEEN @ini AND @fin;
SET @leidas = @@ROWCOUNT;

INSERT INTO dbo.Fact_Pagos (sk_tiempo, sk_socio, sk_sede, sk_plan, sk_concepto, sk_metodo, sk_promocion,
        id_pago, id_membresia, nro_intento, monto_intentado, monto_cobrado, es_rechazado, cantidad_pagos)
SELECT  CONVERT(INT, CONVERT(CHAR(8), p.fecha_pago, 112)),
        ds.sk_socio, dse.sk_sede, dp.sk_plan, dc.sk_concepto, dm.sk_metodo, dpr.sk_promocion,
        p.id_pago, p.id_membresia, p.nro_intento,
        p.monto,
        CASE WHEN p.estado = 'APROBADO' THEN p.monto ELSE 0 END,
        CASE WHEN p.estado = 'RECHAZADO' THEN 1 ELSE 0 END,
        1
FROM stg.pago p
JOIN stg.membresia mb        ON mb.id_membresia = p.id_membresia
JOIN dbo.Dim_Socio ds        ON ds.id_socio = p.id_socio_canonico
                            AND ds.nro_membresia = mb.nro_membresia   -- versión del socio de esa membresía
JOIN dbo.Dim_Sede dse        ON dse.id_sede = mb.id_sede_base
JOIN dbo.Dim_Plan dp         ON dp.id_plan = mb.id_plan
JOIN dbo.Dim_ConceptoPago dc ON dc.codigo_concepto = p.concepto
JOIN dbo.Dim_MetodoPago dm   ON dm.codigo_metodo = p.metodo_pago
JOIN dbo.Dim_Promocion dpr   ON dpr.id_promocion = p.id_promocion
WHERE p.rn = 1;                                                      -- T5: sin duplicados
SET @cargadas = @@ROWCOUNT;
INSERT INTO etl.log_carga (paso, filas_leidas, filas_cargadas, filas_descartadas, observacion)
VALUES ('Fact_Pagos (T5)', @leidas, @cargadas, @leidas - @cargadas, 'Descartados = pagos duplicados');

/* ------------------------------------------------------------------
   PASO 6. Fact_MovMembresia (eventos de inicio y de fin)
   ------------------------------------------------------------------ */
-- 6a. Inicios: ALTA, REACTIVACION, UPGRADE, DOWNGRADE
INSERT INTO dbo.Fact_MovMembresia (sk_tiempo, sk_socio, sk_sede, sk_plan, sk_tipo_mov, sk_canal,
        sk_promocion, id_membresia, cantidad_mov, variacion_socios, dias_permanencia)
SELECT  CONVERT(INT, CONVERT(CHAR(8), mb.fecha_inicio, 112)),
        ds.sk_socio, dse.sk_sede, dp.sk_plan, tm.sk_tipo_mov,
        CASE WHEN mb.tipo_inicio = 'ALTA' THEN dc.sk_canal ELSE dcn.sk_canal END,
        dpr.sk_promocion, mb.id_membresia, 1, tm.efecto_socios, NULL
FROM stg.membresia mb
JOIN stg.socio s               ON s.id_socio = mb.id_socio_canonico
JOIN dbo.Dim_Socio ds          ON ds.id_socio = mb.id_socio_canonico AND ds.nro_membresia = mb.nro_membresia
JOIN dbo.Dim_Sede dse          ON dse.id_sede = mb.id_sede_base
JOIN dbo.Dim_Plan dp           ON dp.id_plan = mb.id_plan
JOIN dbo.Dim_TipoMovimiento tm ON tm.codigo_mov = mb.tipo_inicio
JOIN dbo.Dim_Canal dc          ON dc.codigo_canal = s.canal_registro
JOIN dbo.Dim_Canal dcn         ON dcn.codigo_canal = 'N/A'
JOIN dbo.Dim_Promocion dpr     ON dpr.id_promocion = mb.id_promocion
WHERE mb.fecha_inicio BETWEEN @ini AND @fin;
INSERT INTO etl.log_carga (paso, filas_cargadas) VALUES ('Fact_MovMembresia - inicios', @@ROWCOUNT);

-- 6b. Fines: bajas (los CAMBIO_PLAN no son baja: ya se registran como UPGRADE/DOWNGRADE)
INSERT INTO dbo.Fact_MovMembresia (sk_tiempo, sk_socio, sk_sede, sk_plan, sk_tipo_mov, sk_canal,
        sk_promocion, id_membresia, cantidad_mov, variacion_socios, dias_permanencia)
SELECT  CONVERT(INT, CONVERT(CHAR(8), mb.fecha_fin, 112)),
        ds.sk_socio, dse.sk_sede, dp.sk_plan, tm.sk_tipo_mov, dcn.sk_canal,
        dpr.sk_promocion, mb.id_membresia, 1, tm.efecto_socios,
        DATEDIFF(DAY, mb.fecha_inicio, mb.fecha_fin)
FROM stg.membresia mb
JOIN dbo.Dim_Socio ds          ON ds.id_socio = mb.id_socio_canonico AND ds.nro_membresia = mb.nro_membresia
JOIN dbo.Dim_Sede dse          ON dse.id_sede = mb.id_sede_base
JOIN dbo.Dim_Plan dp           ON dp.id_plan = mb.id_plan
JOIN dbo.Dim_TipoMovimiento tm ON tm.codigo_mov = mb.motivo_fin
JOIN dbo.Dim_Canal dcn         ON dcn.codigo_canal = 'N/A'
JOIN dbo.Dim_Promocion dpr     ON dpr.codigo_promocion = 'SIN_PROMO'
WHERE mb.motivo_fin IN ('BAJA_VOLUNTARIA', 'BAJA_MOROSIDAD', 'PAGO_INICIAL_RECHAZADO')
  AND mb.fecha_fin BETWEEN @ini AND @fin;
INSERT INTO etl.log_carga (paso, filas_cargadas) VALUES ('Fact_MovMembresia - bajas', @@ROWCOUNT);

/* ------------------------------------------------------------------
   PASO 7. Fact_SnapshotSocios (snapshot periódico diario)
   Socio activo en la fecha F: fecha_inicio <= F < fecha_fin (o sin fecha_fin)
   ------------------------------------------------------------------ */
INSERT INTO dbo.Fact_SnapshotSocios (sk_tiempo, sk_sede, sk_plan, socios_activos)
SELECT  t.sk_tiempo, dse.sk_sede, dp.sk_plan, COUNT(*)
FROM dbo.Dim_Tiempo t
JOIN stg.membresia mb
  ON mb.fecha_inicio <= t.fecha
 AND (mb.fecha_fin IS NULL OR mb.fecha_fin > t.fecha)
 AND ISNULL(mb.motivo_fin, '') <> 'PAGO_INICIAL_RECHAZADO'
JOIN dbo.Dim_Sede dse ON dse.id_sede = mb.id_sede_base
JOIN dbo.Dim_Plan dp  ON dp.id_plan = mb.id_plan
WHERE t.fecha BETWEEN @ini AND @fin
GROUP BY t.sk_tiempo, dse.sk_sede, dp.sk_plan;
INSERT INTO etl.log_carga (paso, filas_cargadas) VALUES ('Fact_SnapshotSocios', @@ROWCOUNT);

/* ------------------------------------------------------------------
   PASO 8. Reporte de auditoría (rúbrica Semana 4)
   ------------------------------------------------------------------ */
SELECT paso, filas_leidas, filas_cargadas, filas_descartadas, observacion, fecha_ejecucion
FROM etl.log_carga
WHERE fecha_ejecucion >= DATEADD(MINUTE, -30, SYSDATETIME())
ORDER BY id_log;

-- Calidad: % de visitas sin minutos (salida faltante) y socios sin distrito válido
SELECT 'Visitas sin minutos (%)' AS indicador,
       CAST(100.0 * SUM(CASE WHEN minutos_permanencia IS NULL THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS valor
FROM dbo.Fact_Asistencia
UNION ALL
SELECT 'Socios sin distrito válido (%)',
       CAST(100.0 * SUM(CASE WHEN distrito_residencia = 'No especificado' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2))
FROM dbo.Dim_Socio WHERE es_actual = 1;
GO
