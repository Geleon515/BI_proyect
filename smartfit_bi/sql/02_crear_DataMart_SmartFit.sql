/* =====================================================================
   02_crear_DataMart_SmartFit.sql
   Data Mart analítico DM_SmartFit — esquema de CONSTELACIÓN de hechos
   (4 tablas de hechos que comparten dimensiones conformadas).

   Metodología Kimball (4 pasos):
     1) Procesos de negocio: asistencia, cobranza, ciclo de vida de la
        membresía y base de socios activos.
     2) Granularidad:
        Fact_Asistencia      = 1 ingreso válido de un socio a una sede
        Fact_Pagos           = 1 intento de cobro
        Fact_MovMembresia    = 1 evento de membresía (alta, reactivación,
                               cambio de plan o baja)
        Fact_SnapshotSocios  = sede x plan x día (snapshot periódico)
     3) Dimensiones: Tiempo, Hora, Socio (SCD2), Sede, Plan, Promoción,
        Canal, ConceptoPago, MetodoPago, TipoMovimiento
     4) Medidas: visitas, minutos, montos, rechazos, socios activos (semi-aditiva)
   ===================================================================== */
USE master;
GO
IF DB_ID('DM_SmartFit') IS NOT NULL
BEGIN
    ALTER DATABASE DM_SmartFit SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DM_SmartFit;
END
GO
CREATE DATABASE DM_SmartFit;
GO
USE DM_SmartFit;
GO
CREATE SCHEMA stg;   -- staging (zona Silver: datos limpios intermedios)
GO
CREATE SCHEMA etl;   -- auditoría del proceso ETL
GO

/* ============================ DIMENSIONES ============================ */
CREATE TABLE dbo.Dim_Tiempo (
    sk_tiempo        INT          NOT NULL PRIMARY KEY,   -- yyyymmdd
    fecha            DATE         NOT NULL,
    anio             SMALLINT     NOT NULL,
    semestre         TINYINT      NOT NULL,
    trimestre        TINYINT      NOT NULL,
    nombre_trimestre CHAR(2)      NOT NULL,                -- T1..T4
    mes              TINYINT      NOT NULL,
    nombre_mes       VARCHAR(12)  NOT NULL,
    anio_mes         CHAR(7)      NOT NULL,                -- 2025-03
    semana_iso       TINYINT      NOT NULL,
    dia              TINYINT      NOT NULL,
    dia_semana       TINYINT      NOT NULL,                -- 1 = lunes
    nombre_dia       VARCHAR(10)  NOT NULL,
    es_fin_semana    BIT          NOT NULL,
    es_feriado       BIT          NOT NULL DEFAULT 0,
    nombre_feriado   VARCHAR(60)  NULL,
    temporada        VARCHAR(20)  NOT NULL                 -- Verano / Otoño / Invierno / Primavera (hemisferio sur)
);

CREATE TABLE dbo.Dim_Hora (
    sk_hora         TINYINT      NOT NULL PRIMARY KEY,     -- 0..23
    hora_texto      CHAR(5)      NOT NULL,                 -- 06:00
    franja_horaria  VARCHAR(20)  NOT NULL,
    orden_franja    TINYINT      NOT NULL,
    es_hora_pico    BIT          NOT NULL
);

CREATE TABLE dbo.Dim_Sede (
    sk_sede         INT IDENTITY(1,1) PRIMARY KEY,
    id_sede         INT          NOT NULL,
    nombre_sede     VARCHAR(60)  NOT NULL,
    distrito        VARCHAR(40)  NOT NULL,
    ciudad          VARCHAR(30)  NOT NULL,
    zona            VARCHAR(20)  NOT NULL,
    pais            VARCHAR(20)  NOT NULL DEFAULT 'Perú',
    aforo           INT          NOT NULL,
    fecha_apertura  DATE         NOT NULL,
    anio_apertura   SMALLINT     NOT NULL,
    tipo_sede       VARCHAR(20)  NOT NULL                  -- 'Consolidada' / 'Nueva (2024-2025)'
);

CREATE TABLE dbo.Dim_Plan (
    sk_plan           INT IDENTITY(1,1) PRIMARY KEY,
    id_plan           INT           NOT NULL,
    codigo_plan       VARCHAR(10)   NOT NULL,
    nombre_plan       VARCHAR(30)   NOT NULL,
    acceso_multisede  VARCHAR(2)    NOT NULL,
    clases_grupales   VARCHAR(2)    NOT NULL,
    invitados_mes     INT           NOT NULL,
    precio_actual     DECIMAL(10,2) NOT NULL
);

CREATE TABLE dbo.Dim_Socio (                      -- SCD Tipo 2
    sk_socio             INT IDENTITY(1,1) PRIMARY KEY,
    id_socio             INT          NOT NULL,   -- clave natural
    dni                  CHAR(8)      NOT NULL,
    nombre_completo      VARCHAR(160) NOT NULL,
    sexo                 VARCHAR(15)  NOT NULL,
    fecha_nacimiento     DATE         NULL,
    edad                 TINYINT      NULL,
    rango_edad           VARCHAR(10)  NOT NULL,
    distrito_residencia  VARCHAR(50)  NOT NULL,
    vive_cerca_sede      VARCHAR(2)   NOT NULL,
    canal_registro       VARCHAR(10)  NOT NULL,
    fecha_registro       DATE         NOT NULL,
    -- atributos que cambian (historial SCD2)
    plan_vigente         VARCHAR(10)  NOT NULL,
    nro_membresia        SMALLINT     NOT NULL,   -- 1 = primera, 2+ = cambio de plan / reactivación
    fecha_inicio_vig     DATE         NOT NULL,
    fecha_fin_vig        DATE         NOT NULL,   -- 9999-12-31 = versión actual
    es_actual            BIT          NOT NULL
);
CREATE INDEX ix_dimsocio_nk ON dbo.Dim_Socio (id_socio, fecha_inicio_vig, fecha_fin_vig);

CREATE TABLE dbo.Dim_Promocion (
    sk_promocion         INT IDENTITY(1,1) PRIMARY KEY,
    id_promocion         INT          NOT NULL,
    codigo_promocion     VARCHAR(30)  NOT NULL,
    nombre_promocion     VARCHAR(60)  NOT NULL,
    tipo_promocion       VARCHAR(20)  NOT NULL,   -- Estacional / Inauguración / Ninguna
    dto_inscripcion_pct  INT          NOT NULL,
    dto_primer_mes_pct   INT          NOT NULL
);

CREATE TABLE dbo.Dim_Canal (
    sk_canal      INT IDENTITY(1,1) PRIMARY KEY,
    codigo_canal  VARCHAR(10)  NOT NULL,
    nombre_canal  VARCHAR(30)  NOT NULL,
    tipo_canal    VARCHAR(15)  NOT NULL           -- Digital / Presencial
);

CREATE TABLE dbo.Dim_ConceptoPago (
    sk_concepto      INT IDENTITY(1,1) PRIMARY KEY,
    codigo_concepto  VARCHAR(15)  NOT NULL,
    nombre_concepto  VARCHAR(30)  NOT NULL,
    periodicidad     VARCHAR(15)  NOT NULL        -- Única / Mensual / Anual
);

CREATE TABLE dbo.Dim_MetodoPago (
    sk_metodo      INT IDENTITY(1,1) PRIMARY KEY,
    codigo_metodo  VARCHAR(20)  NOT NULL,
    nombre_metodo  VARCHAR(30)  NOT NULL
);

CREATE TABLE dbo.Dim_TipoMovimiento (
    sk_tipo_mov     INT IDENTITY(1,1) PRIMARY KEY,
    codigo_mov      VARCHAR(25)  NOT NULL,
    nombre_mov      VARCHAR(40)  NOT NULL,
    categoria_mov   VARCHAR(15)  NOT NULL,        -- Captación / Cambio / Pérdida
    efecto_socios   SMALLINT     NOT NULL         -- +1, 0, -1
);
GO

/* ========================= TABLAS DE HECHOS ========================= */
CREATE TABLE dbo.Fact_Asistencia (
    sk_tiempo            INT      NOT NULL REFERENCES dbo.Dim_Tiempo(sk_tiempo),
    sk_hora              TINYINT  NOT NULL REFERENCES dbo.Dim_Hora(sk_hora),
    sk_socio             INT      NOT NULL REFERENCES dbo.Dim_Socio(sk_socio),
    sk_sede              INT      NOT NULL REFERENCES dbo.Dim_Sede(sk_sede),      -- sede visitada
    sk_plan              INT      NOT NULL REFERENCES dbo.Dim_Plan(sk_plan),
    id_asistencia        INT      NOT NULL,      -- dimensión degenerada
    cantidad_visitas     TINYINT  NOT NULL DEFAULT 1,      -- aditiva
    minutos_permanencia  SMALLINT NULL,                    -- aditiva (promediar con AVG)
    es_otra_sede         BIT      NOT NULL                 -- visita fuera de su sede base (Black)
);

CREATE TABLE dbo.Fact_Pagos (
    sk_tiempo        INT           NOT NULL REFERENCES dbo.Dim_Tiempo(sk_tiempo),
    sk_socio         INT           NOT NULL REFERENCES dbo.Dim_Socio(sk_socio),
    sk_sede          INT           NOT NULL REFERENCES dbo.Dim_Sede(sk_sede),     -- sede base
    sk_plan          INT           NOT NULL REFERENCES dbo.Dim_Plan(sk_plan),
    sk_concepto      INT           NOT NULL REFERENCES dbo.Dim_ConceptoPago(sk_concepto),
    sk_metodo        INT           NOT NULL REFERENCES dbo.Dim_MetodoPago(sk_metodo),
    sk_promocion     INT           NOT NULL REFERENCES dbo.Dim_Promocion(sk_promocion),
    id_pago          INT           NOT NULL,     -- dimensión degenerada
    id_membresia     INT           NOT NULL,     -- dimensión degenerada
    nro_intento      TINYINT       NOT NULL,
    monto_intentado  DECIMAL(10,2) NOT NULL,     -- aditiva
    monto_cobrado    DECIMAL(10,2) NOT NULL,     -- aditiva (0 si fue rechazado)
    es_rechazado     BIT           NOT NULL,
    cantidad_pagos   TINYINT       NOT NULL DEFAULT 1
);

CREATE TABLE dbo.Fact_MovMembresia (
    sk_tiempo          INT       NOT NULL REFERENCES dbo.Dim_Tiempo(sk_tiempo),
    sk_socio           INT       NOT NULL REFERENCES dbo.Dim_Socio(sk_socio),
    sk_sede            INT       NOT NULL REFERENCES dbo.Dim_Sede(sk_sede),
    sk_plan            INT       NOT NULL REFERENCES dbo.Dim_Plan(sk_plan),
    sk_tipo_mov        INT       NOT NULL REFERENCES dbo.Dim_TipoMovimiento(sk_tipo_mov),
    sk_canal           INT       NOT NULL REFERENCES dbo.Dim_Canal(sk_canal),
    sk_promocion       INT       NOT NULL REFERENCES dbo.Dim_Promocion(sk_promocion),
    id_membresia       INT       NOT NULL,       -- dimensión degenerada
    cantidad_mov       TINYINT   NOT NULL DEFAULT 1,
    variacion_socios   SMALLINT  NOT NULL,       -- +1 captación, -1 pérdida, 0 cambio de plan
    dias_permanencia   INT       NULL            -- solo en bajas: días desde el inicio de la membresía
);

CREATE TABLE dbo.Fact_SnapshotSocios (
    sk_tiempo        INT  NOT NULL REFERENCES dbo.Dim_Tiempo(sk_tiempo),
    sk_sede          INT  NOT NULL REFERENCES dbo.Dim_Sede(sk_sede),
    sk_plan          INT  NOT NULL REFERENCES dbo.Dim_Plan(sk_plan),
    socios_activos   INT  NOT NULL,              -- SEMI-ADITIVA: no se suma en el tiempo
    CONSTRAINT pk_snapshot PRIMARY KEY (sk_tiempo, sk_sede, sk_plan)
);
GO

/* Índices en claves foráneas de los hechos (optimización, semana "Diseño de DM") */
CREATE INDEX ix_fa_tiempo ON dbo.Fact_Asistencia (sk_tiempo) INCLUDE (sk_sede, sk_hora, cantidad_visitas);
CREATE INDEX ix_fa_sede   ON dbo.Fact_Asistencia (sk_sede);
CREATE INDEX ix_fa_socio  ON dbo.Fact_Asistencia (sk_socio);
CREATE INDEX ix_fp_tiempo ON dbo.Fact_Pagos (sk_tiempo) INCLUDE (sk_sede, monto_cobrado);
CREATE INDEX ix_fp_socio  ON dbo.Fact_Pagos (sk_socio);
CREATE INDEX ix_fm_tiempo ON dbo.Fact_MovMembresia (sk_tiempo);
GO

/* ===================== AUDITORÍA DEL ETL ===================== */
CREATE TABLE etl.log_carga (
    id_log            INT IDENTITY(1,1) PRIMARY KEY,
    fecha_ejecucion   DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    paso              VARCHAR(60)   NOT NULL,
    filas_leidas      INT           NULL,
    filas_cargadas    INT           NULL,
    filas_descartadas INT           NULL,
    observacion       VARCHAR(250)  NULL
);
GO

/* ===================== CARGA DE DIMENSIONES ESTÁTICAS ===================== */
SET DATEFIRST 1;   -- lunes = 1
GO
;WITH fechas AS (
    SELECT CAST('2020-01-01' AS DATE) AS f
    UNION ALL
    SELECT DATEADD(DAY, 1, f) FROM fechas WHERE f < '2026-12-31'
)
INSERT INTO dbo.Dim_Tiempo (sk_tiempo, fecha, anio, semestre, trimestre, nombre_trimestre, mes,
        nombre_mes, anio_mes, semana_iso, dia, dia_semana, nombre_dia, es_fin_semana, temporada)
SELECT  CONVERT(INT, FORMAT(f, 'yyyyMMdd')),
        f,
        YEAR(f),
        CASE WHEN MONTH(f) <= 6 THEN 1 ELSE 2 END,
        DATEPART(QUARTER, f),
        'T' + CAST(DATEPART(QUARTER, f) AS CHAR(1)),
        MONTH(f),
        CHOOSE(MONTH(f), 'Enero','Febrero','Marzo','Abril','Mayo','Junio','Julio',
               'Agosto','Septiembre','Octubre','Noviembre','Diciembre'),
        FORMAT(f, 'yyyy-MM'),
        DATEPART(ISO_WEEK, f),
        DAY(f),
        DATEPART(WEEKDAY, f),
        CHOOSE(DATEPART(WEEKDAY, f), 'Lunes','Martes','Miércoles','Jueves','Viernes','Sábado','Domingo'),
        CASE WHEN DATEPART(WEEKDAY, f) IN (6, 7) THEN 1 ELSE 0 END,
        CASE WHEN MONTH(f) IN (1, 2, 3) THEN 'Verano'
             WHEN MONTH(f) IN (4, 5, 6) THEN 'Otoño'
             WHEN MONTH(f) IN (7, 8, 9) THEN 'Invierno'
             ELSE 'Primavera' END
FROM fechas
OPTION (MAXRECURSION 0);

/* Feriados nacionales del Perú (fijos) + Semana Santa 2024-2026 */
UPDATE t SET es_feriado = 1, nombre_feriado = x.nombre
FROM dbo.Dim_Tiempo t
JOIN (VALUES (1,1,'Año Nuevo'), (5,1,'Día del Trabajo'), (6,7,'Batalla de Arica y Día de la Bandera'),
             (6,29,'San Pedro y San Pablo'), (7,23,'Día de la Fuerza Aérea'), (7,28,'Fiestas Patrias'),
             (7,29,'Fiestas Patrias'), (8,6,'Batalla de Junín'), (8,30,'Santa Rosa de Lima'),
             (10,8,'Combate de Angamos'), (11,1,'Todos los Santos'), (12,8,'Inmaculada Concepción'),
             (12,9,'Batalla de Ayacucho'), (12,25,'Navidad')) AS x(mes, dia, nombre)
  ON t.mes = x.mes AND t.dia = x.dia;

UPDATE dbo.Dim_Tiempo SET es_feriado = 1, nombre_feriado = 'Semana Santa'
WHERE fecha IN ('2024-03-28','2024-03-29','2025-04-17','2025-04-18','2026-04-02','2026-04-03');
GO

INSERT INTO dbo.Dim_Hora (sk_hora, hora_texto, franja_horaria, orden_franja, es_hora_pico)
SELECT h,
       RIGHT('0' + CAST(h AS VARCHAR(2)), 2) + ':00',
       CASE WHEN h < 5  THEN 'Cerrado'
            WHEN h < 9  THEN 'Mañana temprano'
            WHEN h < 12 THEN 'Media mañana'
            WHEN h < 15 THEN 'Mediodía'
            WHEN h < 18 THEN 'Tarde'
            WHEN h < 21 THEN 'Noche (pico)'
            ELSE 'Noche tardía' END,
       CASE WHEN h < 5 THEN 0 WHEN h < 9 THEN 1 WHEN h < 12 THEN 2 WHEN h < 15 THEN 3
            WHEN h < 18 THEN 4 WHEN h < 21 THEN 5 ELSE 6 END,
       CASE WHEN h IN (6, 7, 18, 19, 20) THEN 1 ELSE 0 END
FROM (SELECT TOP (24) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS h FROM sys.objects) AS n;
GO

INSERT INTO dbo.Dim_Canal (codigo_canal, nombre_canal, tipo_canal) VALUES
 ('WEB',  'Página web',        'Digital'),
 ('APP',  'Aplicación móvil',  'Digital'),
 ('SEDE', 'Counter en sede',   'Presencial'),
 ('N/A',  'No aplica',         'No aplica');     -- cambios de plan y bajas

INSERT INTO dbo.Dim_ConceptoPago (codigo_concepto, nombre_concepto, periodicidad) VALUES
 ('INSCRIPCION', 'Inscripción',             'Única'),
 ('MENSUALIDAD', 'Mensualidad',             'Mensual'),
 ('ANUALIDAD',   'Anualidad / mantenimiento','Anual');

INSERT INTO dbo.Dim_MetodoPago (codigo_metodo, nombre_metodo) VALUES
 ('TARJETA_CREDITO', 'Tarjeta de crédito'),
 ('TARJETA_DEBITO',  'Tarjeta de débito');

INSERT INTO dbo.Dim_TipoMovimiento (codigo_mov, nombre_mov, categoria_mov, efecto_socios) VALUES
 ('ALTA',                   'Alta de socio nuevo',            'Captación',  1),
 ('REACTIVACION',           'Reactivación de ex socio',       'Captación',  1),
 ('UPGRADE',                'Cambio Smart → Black',           'Cambio',     0),
 ('DOWNGRADE',              'Cambio Black → Smart',           'Cambio',     0),
 ('BAJA_VOLUNTARIA',        'Baja voluntaria',                'Pérdida',   -1),
 ('BAJA_MOROSIDAD',         'Baja por morosidad',             'Pérdida',   -1),
 ('PAGO_INICIAL_RECHAZADO', 'Alta anulada (pago rechazado)',  'Pérdida',   -1);
GO
PRINT 'DM_SmartFit creado. Ejecute 03_ETL_SmartFit.sql (o su paquete SSIS equivalente).';
