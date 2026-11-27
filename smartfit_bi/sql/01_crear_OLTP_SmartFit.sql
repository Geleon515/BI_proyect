/* =====================================================================
   01_crear_OLTP_SmartFit.sql
   Base de datos FUENTE (sistema transaccional simulado) del gimnasio.
   Caso académico inspirado en el modelo de negocio de Smart Fit Perú.
   Datos SIMULADOS con generar_datos_smartfit.py

   Requisitos: SQL Server 2017 o superior (BULK INSERT con FORMAT='CSV').
   Antes de ejecutar: cambie @ruta a la carpeta donde están los CSV.
   La cuenta del servicio de SQL Server debe tener permiso de lectura
   sobre esa carpeta (si falla, copie los CSV a C:\SmartFitBI\datos\).
   ===================================================================== */
USE master;
GO
IF DB_ID('SmartFit_OLTP') IS NOT NULL
BEGIN
    ALTER DATABASE SmartFit_OLTP SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE SmartFit_OLTP;
END
GO
CREATE DATABASE SmartFit_OLTP;
GO
USE SmartFit_OLTP;
GO

/* ---------------------------- Catálogos ---------------------------- */
CREATE TABLE dbo.sedes (
    id_sede          INT           NOT NULL PRIMARY KEY,
    nombre_sede      VARCHAR(60)   NOT NULL,
    distrito         VARCHAR(40)   NOT NULL,
    ciudad           VARCHAR(30)   NOT NULL,
    zona             VARCHAR(20)   NOT NULL,
    aforo            INT           NOT NULL,
    fecha_apertura   DATE          NOT NULL,
    horario_lun_vie  VARCHAR(15)   NULL,
    horario_sab_dom  VARCHAR(15)   NULL
);

CREATE TABLE dbo.planes (
    id_plan           INT          NOT NULL PRIMARY KEY,
    codigo_plan       VARCHAR(10)  NOT NULL,
    nombre_plan       VARCHAR(30)  NOT NULL,
    acceso_multisede  BIT          NOT NULL,
    clases_grupales   BIT          NOT NULL,
    invitados_mes     INT          NOT NULL
);

CREATE TABLE dbo.planes_precio (
    id_precio      INT            NOT NULL PRIMARY KEY,
    id_plan        INT            NOT NULL REFERENCES dbo.planes(id_plan),
    concepto       VARCHAR(15)    NOT NULL,
    precio         DECIMAL(10,2)  NOT NULL,
    vigente_desde  DATE           NOT NULL,
    vigente_hasta  DATE           NULL
);

CREATE TABLE dbo.promociones (
    id_promocion         INT          NOT NULL PRIMARY KEY,
    codigo_promocion     VARCHAR(30)  NOT NULL,
    nombre_promocion     VARCHAR(60)  NOT NULL,
    fecha_inicio         DATE         NULL,
    fecha_fin            DATE         NULL,
    dto_inscripcion_pct  INT          NOT NULL,
    dto_primer_mes_pct   INT          NOT NULL
);

/* ---------------------------- Operación ---------------------------- */
CREATE TABLE dbo.socios (
    id_socio             INT           NOT NULL PRIMARY KEY,
    dni                  CHAR(8)       NOT NULL,      -- sin UNIQUE: el sistema permite duplicados (error real)
    nombres              VARCHAR(50)   NOT NULL,
    apellido_paterno     VARCHAR(50)   NOT NULL,
    apellido_materno     VARCHAR(50)   NOT NULL,
    sexo                 VARCHAR(15)   NULL,
    fecha_nacimiento     DATE          NULL,
    distrito_residencia  VARCHAR(50)   NULL,
    email                VARCHAR(80)   NULL,
    telefono             VARCHAR(20)   NULL,
    fecha_registro       DATE          NOT NULL,
    id_sede_base         INT           NOT NULL REFERENCES dbo.sedes(id_sede),
    canal_registro       VARCHAR(10)   NOT NULL
);

CREATE TABLE dbo.membresias (
    id_membresia   INT          NOT NULL PRIMARY KEY,
    id_socio       INT          NOT NULL REFERENCES dbo.socios(id_socio),
    id_plan        INT          NOT NULL REFERENCES dbo.planes(id_plan),
    id_sede_base   INT          NOT NULL REFERENCES dbo.sedes(id_sede),
    fecha_inicio   DATE         NOT NULL,
    fecha_fin      DATE         NULL,         -- NULL = vigente al cierre del extracto
    tipo_inicio    VARCHAR(15)  NOT NULL,     -- ALTA, REACTIVACION, UPGRADE, DOWNGRADE
    motivo_fin     VARCHAR(25)  NULL,         -- BAJA_VOLUNTARIA, BAJA_MOROSIDAD, CAMBIO_PLAN, PAGO_INICIAL_RECHAZADO
    id_promocion   INT          NOT NULL REFERENCES dbo.promociones(id_promocion)
);

CREATE TABLE dbo.pagos (
    id_pago        INT            NOT NULL PRIMARY KEY,
    id_membresia   INT            NOT NULL REFERENCES dbo.membresias(id_membresia),
    id_socio       INT            NOT NULL REFERENCES dbo.socios(id_socio),
    fecha_pago     DATE           NOT NULL,
    concepto       VARCHAR(15)    NOT NULL,   -- INSCRIPCION, MENSUALIDAD, ANUALIDAD
    monto          DECIMAL(10,2)  NOT NULL,
    metodo_pago    VARCHAR(20)    NOT NULL,
    nro_intento    TINYINT        NOT NULL,
    estado         VARCHAR(10)    NOT NULL,   -- APROBADO / RECHAZADO
    id_promocion   INT            NOT NULL REFERENCES dbo.promociones(id_promocion)
);

CREATE TABLE dbo.asistencias (                 -- lecturas del torniquete
    id_asistencia       INT           NOT NULL PRIMARY KEY,
    id_socio            INT           NOT NULL REFERENCES dbo.socios(id_socio),
    id_sede             INT           NOT NULL REFERENCES dbo.sedes(id_sede),
    fecha_hora_ingreso  DATETIME2(0)  NOT NULL,
    fecha_hora_salida   DATETIME2(0)  NULL
);
GO

/* ------------------------- Carga de los CSV ------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_cargar_csv
    @tabla   SYSNAME,
    @archivo NVARCHAR(400)
AS
BEGIN
    DECLARE @sql NVARCHAR(MAX) =
        N'BULK INSERT dbo.' + QUOTENAME(@tabla) + N' FROM ''' + @archivo + N''' WITH ('
      + N'FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', '
      + N'FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0d0a'', '
      + N'KEEPNULLS, TABLOCK, CHECK_CONSTRAINTS);';
    EXEC sys.sp_executesql @sql;
END
GO

DECLARE @ruta NVARCHAR(300) = N'C:\smartfit_bi\datos\';   -- <<< CAMBIAR AQUÍ
DECLARE @f NVARCHAR(400);

SET @f = @ruta + N'sedes.csv';         EXEC dbo.usp_cargar_csv 'sedes', @f;
SET @f = @ruta + N'planes.csv';        EXEC dbo.usp_cargar_csv 'planes', @f;
SET @f = @ruta + N'planes_precio.csv'; EXEC dbo.usp_cargar_csv 'planes_precio', @f;
SET @f = @ruta + N'promociones.csv';   EXEC dbo.usp_cargar_csv 'promociones', @f;
SET @f = @ruta + N'socios.csv';        EXEC dbo.usp_cargar_csv 'socios', @f;
SET @f = @ruta + N'membresias.csv';    EXEC dbo.usp_cargar_csv 'membresias', @f;
SET @f = @ruta + N'pagos.csv';         EXEC dbo.usp_cargar_csv 'pagos', @f;
SET @f = @ruta + N'asistencias.csv';   EXEC dbo.usp_cargar_csv 'asistencias', @f;
GO

/* Índices de apoyo para el ETL */
CREATE INDEX ix_memb_socio   ON dbo.membresias (id_socio, fecha_inicio) INCLUDE (fecha_fin, id_plan, id_sede_base);
CREATE INDEX ix_pagos_memb   ON dbo.pagos (id_membresia, fecha_pago);
CREATE INDEX ix_asis_socio   ON dbo.asistencias (id_socio, fecha_hora_ingreso);
GO

/* Verificación rápida (debe coincidir con el generador) */
SELECT 'sedes' AS tabla, COUNT(*) AS filas FROM dbo.sedes UNION ALL
SELECT 'planes', COUNT(*) FROM dbo.planes UNION ALL
SELECT 'planes_precio', COUNT(*) FROM dbo.planes_precio UNION ALL
SELECT 'promociones', COUNT(*) FROM dbo.promociones UNION ALL
SELECT 'socios', COUNT(*) FROM dbo.socios UNION ALL
SELECT 'membresias', COUNT(*) FROM dbo.membresias UNION ALL
SELECT 'pagos', COUNT(*) FROM dbo.pagos UNION ALL
SELECT 'asistencias', COUNT(*) FROM dbo.asistencias;
GO
