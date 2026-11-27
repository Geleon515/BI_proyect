# Proyecto BI: Cadena de gimnasios (caso inspirado en Smart Fit Perú)

Curso de Inteligencia de Negocios, UNMSM FISI. Kit con datos **simulados** para el proyecto general del curso.

> **Aviso:** es un caso académico *inspirado* en el modelo de negocio público de Smart Fit Perú (planes Smart y Black, inscripción + mensualidad + anualidad, cobro automático con tarjeta, red de sedes en Lima). **No son datos reales de la empresa.** Los nombres, DNI y correos son ficticios (en línea con la Ley 29733 de protección de datos personales).

## Contenido

| Archivo | Para qué sirve |
|---|---|
| `generar_datos_smartfit.py` | Simula el sistema transaccional del gimnasio y exporta los CSV. Se puede volver a generar con otra escala o semilla. |
| `datos/*.csv` | Extracto del sistema fuente: **2024-01-01 a 2025-12-31**. |
| `datos/log_errores_sembrados.txt` | Errores de calidad que se metieron a propósito para el ETL. |
| `sql/01_crear_OLTP_SmartFit.sql` | Crea la BD fuente `SmartFit_OLTP` y carga los CSV (BULK INSERT). |
| `sql/02_crear_DataMart_SmartFit.sql` | Crea el Data Mart `DM_SmartFit` (constelación) y carga las dimensiones estáticas (Tiempo, Hora, etc.). |
| `sql/03_ETL_SmartFit.sql` | ETL de referencia en T-SQL (limpieza + SCD2 + carga de hechos + auditoría). Cada paso equivale a una tarea del paquete SSIS. |
| `sql/04_consultas_OLAP_KPIs.sql` | Roll-up, drill-down, slice, dice, pivot, drill-across y KPIs para validar el dashboard. |

## Volumen generado (escala 1.0, semilla 2026)

| Tabla | Filas |
|---|---|
| sedes | 20 |
| socios | 23,800 (incluye 351 duplicados sembrados) |
| membresias | 27,502 |
| pagos | 318,424 |
| asistencias | 2,710,152 |

Para tener menos volumen: `python generar_datos_smartfit.py --escala 0.5 --salida datos`

## Cómo ejecutarlo

1. Copiar la carpeta `datos` a `C:\SmartFitBI\datos\` (o cambiar `@ruta` en el script 01).
2. En SSMS: ejecutar `01_crear_OLTP_SmartFit.sql`. La verificación del final debe mostrar los conteos de arriba.
3. Ejecutar `02_crear_DataMart_SmartFit.sql`.
4. Cargar el Data Mart de una de estas dos formas:
   - **SSIS (Visual Studio):** armar el paquete siguiendo los pasos 0 a 8 de `03_ETL_SmartFit.sql` (Execute SQL Task para limpiar y Data Flow Task con Lookup y Derived Column para cada tabla). Para `Dim_Socio` se puede usar el componente *Slowly Changing Dimension*.
   - **T-SQL directo:** ejecutar `03_ETL_SmartFit.sql` y usarlo como referencia para comparar los resultados del SSIS.
5. Ejecutar `04_consultas_OLAP_KPIs.sql` para validar.
6. En Power BI Desktop, conectarse a `DM_SmartFit` (SQL Server, modo Import) y armar el modelo y los dashboards.

> Los scripts SQL no se ejecutaron en SQL Server desde aquí. Sí se verificó la consistencia de los datos (sin solapamiento de membresías y con cada asistencia dentro de una membresía vigente). Si sale algún error de sintaxis o de ruta, corregirlo en ese punto.

## Reglas de negocio simuladas

**Sedes.** Son 20 sedes en 5 zonas (Lima Moderna, Lima Norte, Lima Este, Lima Sur y Callao). Cuatro abren durante el periodo: SJL (abr-2024), Chorrillos (sep-2024), SJM (mar-2025) y Callao (ago-2025). Eso permite analizar la curva de una sede nueva.

**Planes.**

| Plan | Acceso | Clases grupales | Mensualidad |
|---|---|---|---|
| Smart | Solo su sede base | No | S/ 89.90, sube a S/ 99.90 desde mar-2025 |
| Black | Todas las sedes (~20 % de sus visitas son en otra sede) | Sí | S/ 119.90, sube a S/ 129.90 desde mar-2025 |

**Pagos.** La inscripción es S/ 49.90 (gratis con promoción). La anualidad o mantenimiento es S/ 69.90: se cobra en el mes 2 y luego cada 12 meses (**supuesto**). La mensualidad se cobra en la fecha aniversario, con tarjeta de crédito o débito.

**Cobranza.** Alrededor del 6 % de los intentos se rechazan. Se reintenta cada 3 días, hasta 3 intentos; si fallan los 3, hay baja por morosidad. Un 8 % de los socios tiene una tarjeta problemática.

**Promociones.**

| Promoción | Fechas | Beneficio |
|---|---|---|
| Reto Año Nuevo | 1 ene – 15 feb | Inscripción gratis |
| Cyber Fit | 15 – 31 jul | Inscripción gratis + 50 % el primer mes |
| Black Friday | 24 – 30 nov | Inscripción gratis + 30 % el primer mes |
| Inauguración | Primeros 30 días de cada sede | Inscripción gratis + 50 % el primer mes |

**Estacionalidad.**
- Altas: pico en enero (~2 veces lo normal), mínimo en diciembre, menos los domingos.
- Visitas: picos de 6–8 a.m. y 6–9 p.m., menos los sábados y aún menos los domingos, bajada en diciembre.

**Churn.** Es mayor en los primeros 3 meses, en socios que asisten poco y en los que viven lejos de su sede, y sube en diciembre. **Unas 5 semanas antes de darse de baja, el socio reduce su asistencia al ~40 %.** Esa señal sirve para un modelo predictivo de churn (semana 7, BI + ML).

**Otros movimientos.** Hay cambios de plan (Smart → Black ~1.3 % mensual y Black → Smart ~0.7 %) y reactivaciones: ~14 % de los que se dan de baja vuelven entre 45 y 330 días después.

**Extracto.** Las membresías vigentes en 2024–2025 pueden haber empezado antes, desde 2020. Por eso hay socios cuya inscripción no figura en `pagos`.

## Base fuente `SmartFit_OLTP`

```
sedes(id_sede, nombre_sede, distrito, ciudad, zona, aforo, fecha_apertura, horario_lun_vie, horario_sab_dom)
planes(id_plan, codigo_plan, nombre_plan, acceso_multisede, clases_grupales, invitados_mes)
planes_precio(id_precio, id_plan, concepto, precio, vigente_desde, vigente_hasta)
promociones(id_promocion, codigo_promocion, nombre_promocion, fecha_inicio, fecha_fin, dto_inscripcion_pct, dto_primer_mes_pct)
socios(id_socio, dni, nombres, apellido_paterno, apellido_materno, sexo, fecha_nacimiento,
       distrito_residencia, email, telefono, fecha_registro, id_sede_base, canal_registro)
membresias(id_membresia, id_socio, id_plan, id_sede_base, fecha_inicio, fecha_fin, tipo_inicio, motivo_fin, id_promocion)
pagos(id_pago, id_membresia, id_socio, fecha_pago, concepto, monto, metodo_pago, nro_intento, estado, id_promocion)
asistencias(id_asistencia, id_socio, id_sede, fecha_hora_ingreso, fecha_hora_salida)
```

## Data Mart `DM_SmartFit`: esquema de constelación

Diseñado con los 4 pasos de Kimball.

| Hecho | Granularidad | Medidas | Tipo de medida |
|---|---|---|---|
| `Fact_Asistencia` | 1 ingreso válido de un socio a una sede | cantidad_visitas, minutos_permanencia, es_otra_sede | Aditivas |
| `Fact_Pagos` | 1 intento de cobro | monto_intentado, monto_cobrado, es_rechazado, cantidad_pagos | Aditivas |
| `Fact_MovMembresia` | 1 evento: alta, reactivación, upgrade, downgrade o baja | cantidad_mov, variacion_socios (+1/0/−1), dias_permanencia | Aditivas |
| `Fact_SnapshotSocios` | sede × plan × día (snapshot periódico) | socios_activos | **Semi-aditiva** (no se suma en el tiempo) |

**Dimensiones conformadas:**
- `Dim_Tiempo` (año > semestre > trimestre > mes > día, con feriados del Perú y temporada)
- `Dim_Hora` (franja horaria, hora pico)
- `Dim_Sede` (país > zona > distrito > sede)
- `Dim_Plan`
- `Dim_Socio` (**SCD Tipo 2**: una versión por membresía, con `plan_vigente`, `fecha_inicio_vig`, `fecha_fin_vig` y `es_actual`)
- `Dim_Promocion`, `Dim_Canal`, `Dim_ConceptoPago`, `Dim_MetodoPago` y `Dim_TipoMovimiento`

```mermaid
erDiagram
    Dim_Tiempo ||--o{ Fact_Asistencia : ""
    Dim_Hora   ||--o{ Fact_Asistencia : ""
    Dim_Socio  ||--o{ Fact_Asistencia : ""
    Dim_Sede   ||--o{ Fact_Asistencia : ""
    Dim_Plan   ||--o{ Fact_Asistencia : ""
    Dim_Tiempo ||--o{ Fact_Pagos : ""
    Dim_Socio  ||--o{ Fact_Pagos : ""
    Dim_Sede   ||--o{ Fact_Pagos : ""
    Dim_Plan   ||--o{ Fact_Pagos : ""
    Dim_ConceptoPago ||--o{ Fact_Pagos : ""
    Dim_MetodoPago   ||--o{ Fact_Pagos : ""
    Dim_Promocion    ||--o{ Fact_Pagos : ""
    Dim_Tiempo ||--o{ Fact_MovMembresia : ""
    Dim_Socio  ||--o{ Fact_MovMembresia : ""
    Dim_Sede   ||--o{ Fact_MovMembresia : ""
    Dim_Plan   ||--o{ Fact_MovMembresia : ""
    Dim_TipoMovimiento ||--o{ Fact_MovMembresia : ""
    Dim_Canal  ||--o{ Fact_MovMembresia : ""
    Dim_Promocion ||--o{ Fact_MovMembresia : ""
    Dim_Tiempo ||--o{ Fact_SnapshotSocios : ""
    Dim_Sede   ||--o{ Fact_SnapshotSocios : ""
    Dim_Plan   ||--o{ Fact_SnapshotSocios : ""
```

## Errores sembrados y su transformación en el ETL

| # | Problema en la fuente | Dimensión de calidad | Transformación |
|---|---|---|---|
| T1 | 351 socios duplicados por DNI (registro doble) | Unicidad | Se conserva el registro más antiguo por DNI y se mapea `id_socio` al canónico |
| T2 | Sexo como `M`, `masc`, `Masculino`, `f`, nulo… | Consistencia | Se estandariza a Masculino, Femenino o No especificado |
| T3 | Distritos con mayúsculas, tildes o espacios distintos | Consistencia | Lookup contra un catálogo, comparando con `COLLATE Latin1_General_CI_AI` |
| T4 | Fecha de nacimiento 1900-01-01 o futura | Validez | Se pasa a NULL y el rango de edad queda como "Sin dato" |
| T5 | Pagos duplicados de la pasarela | Unicidad | Se usa `ROW_NUMBER()` sobre la clave de negocio y se conserva la primera fila |
| T6 | Doble lectura del torniquete (menos de 90 s) | Exactitud | Se usa `LAG()` y se descartan las lecturas a menos de 2 min de la anterior |
| T7 | Salida nula o anterior al ingreso | Completitud y validez | `minutos_permanencia` queda en NULL |
| extra | Teléfono `+51 9xx xxx xxx` y email nulo | Consistencia y completitud | No se llevan al DM (no se usan en el análisis) |

Cada paso registra en `etl.log_carga` las filas leídas, cargadas y descartadas. Eso alimenta el reporte de auditoría.

## Medidas DAX sugeridas (Power BI)

```DAX
Ingresos = SUM(Fact_Pagos[monto_cobrado])
Ingresos Año Ant = CALCULATE([Ingresos], SAMEPERIODLASTYEAR(Dim_Tiempo[fecha]))
Crec. YoY % = DIVIDE([Ingresos] - [Ingresos Año Ant], [Ingresos Año Ant])
Ingresos YTD = TOTALYTD([Ingresos], Dim_Tiempo[fecha])

Visitas = SUM(Fact_Asistencia[cantidad_visitas])
Socios que asistieron = DISTINCTCOUNT(Fact_Asistencia[sk_socio])
Permanencia prom (min) = AVERAGE(Fact_Asistencia[minutos_permanencia])
% Visitas otra sede = DIVIDE(CALCULATE([Visitas], Fact_Asistencia[es_otra_sede] = TRUE()), [Visitas])

-- Semi-aditiva: socios activos al ÚLTIMO día del periodo filtrado
Socios Activos =
    CALCULATE(SUM(Fact_SnapshotSocios[socios_activos]), LASTDATE(Dim_Tiempo[fecha]))
Socios Activos Inicio =
    CALCULATE(SUM(Fact_SnapshotSocios[socios_activos]), FIRSTDATE(Dim_Tiempo[fecha]))

Altas = CALCULATE(SUM(Fact_MovMembresia[cantidad_mov]), Dim_TipoMovimiento[codigo_mov] = "ALTA")
Bajas = CALCULATE(SUM(Fact_MovMembresia[cantidad_mov]), Dim_TipoMovimiento[categoria_mov] = "Pérdida")
Churn % = DIVIDE([Bajas], [Socios Activos Inicio])
Crecimiento neto = SUM(Fact_MovMembresia[variacion_socios])

Ingreso prom por socio (ARPU) = DIVIDE([Ingresos], [Socios Activos])
% Rechazo cobros = DIVIDE(CALCULATE(COUNTROWS(Fact_Pagos), Fact_Pagos[es_rechazado] = TRUE()), COUNTROWS(Fact_Pagos))
% Socios Black = DIVIDE(CALCULATE([Socios Activos], Dim_Plan[codigo_plan] = "BLACK"), [Socios Activos])
```

Marcar `Dim_Tiempo` como *tabla de fechas*. Crear las jerarquías Año > Trimestre > Mes > Día y Zona > Distrito > Sede.

## Dashboards propuestos (semana 6)

1. **Estratégico (gerencia):** tarjetas KPI de ingresos, socios activos, churn % y % Black; tendencia mensual de ingresos frente al año anterior; mapa o barras por zona.
2. **Comercial (captación y retención):** altas frente a bajas por mes (efecto de las promociones), altas por canal, churn por antigüedad y por rango de edad, y reactivaciones.
3. **Operacional (sedes):** heatmap día × hora de visitas, ocupación en hora pico frente al aforo con semáforo, y curva de las sedes nuevas frente a las consolidadas.
4. **Cobranza:** % de rechazo por método de pago, bajas por morosidad e ingresos por concepto.

## Hallazgos que deberían aparecer (útiles para el informe)

- Pico de altas en enero y en la campaña Cyber Fit de julio; mínimo en diciembre.
- Horas pico de 6–8 a.m. y 6–9 p.m.; los domingos tienen ~40 % de la asistencia de un lunes.
- Más socios Black en Lima Moderna; los Black visitan otras sedes y se quedan más tiempo.
- Las bajas se concentran en los primeros meses y están precedidas por una caída de la asistencia.
- La tarjeta de débito tiene más rechazos que la de crédito.
- El reajuste de precios de marzo de 2025 se ve en los ingresos por socio.
