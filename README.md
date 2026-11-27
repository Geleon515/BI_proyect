# SmartFit BI

Proyecto académico de Inteligencia de Negocios de la UNMSM. Usa datos simulados de 2024 y 2025 para analizar la cobranza, la evolución de las membresías y el uso de las sedes de una cadena de gimnasios en Lima.

## Estructura del proyecto

| Carpeta | Qué contiene |
|---|---|
| [`smartfit_bi/`](smartfit_bi/) | El generador Python, los scripts SQL, el [ETL de SSIS](smartfit_bi/ssis/ETL_SmartFit/ETL_SmartFit.slnx) y el [modelo tabular general](smartfit_bi/ssas/Modelo_SmartFit/Modelo_SmartFit.slnx). |
| [`PowerBI_Data_Storyline/`](PowerBI_Data_Storyline/) | El [proyecto integrado de Power BI](PowerBI_Data_Storyline/SmartFit_Integrado.pbip), con las páginas y su modelo semántico. |
| [`SSAS_Excel/`](SSAS_Excel/) | El [modelo tabular de la demo](SSAS_Excel/Modelo_Tabular_Demo/Modelo_SmartFit.slnx) y el [Excel de socios activos](SSAS_Excel/SmartFit_Socios_Activos_Demo.xlsx). |
| [`SSRS_vs/`](SSRS_vs/) | El [proyecto de Visual Studio](SSRS_vs/Reportes_SmartFit/Reportes_SmartFit.rptproj) y el [reporte paginado de Rechazos de cobro](SSRS_vs/Reportes_SmartFit/RechazosCobro.rdl). |

## Cómo fluye la información

```mermaid
flowchart LR
    PY["Generador Python"] --> CSV["8 archivos CSV"]
    CSV --> OLTP["SQL Server: SmartFit_OLTP"]
    OLTP --> SSIS["SSIS: limpieza y carga"]
    SSIS --> DM["SQL Server: DM_SmartFit"]
    DM --> BASE["SSAS: modelo tabular general"]
    DM --> DEMO["SSAS: modelo tabular de la demo"]
    DEMO --> XLS["Excel: socios activos"]
    DM --> PBI["Power BI: modelo importado"]
    PBI --> PAGES["Páginas del Data Storyline"]
    DM --> SSRS["SSRS: reporte paginado"]
```

`SmartFit_OLTP` guarda las transacciones simuladas. SSIS limpia esos registros, elimina duplicados y los organiza para análisis en `DM_SmartFit`. El Data Mart tiene **14 tablas**. Diez son dimensiones que describen datos como fechas, sedes y planes. Las cuatro tablas de hechos guardan visitas, intentos de cobro, movimientos de membresía y cortes de socios activos.

| Tabla de hechos | Qué representa una fila |
|---|---|
| `Fact_Asistencia` | Una visita válida de un socio a una sede. |
| `Fact_Pagos` | Un intento de cobro depurado. |
| `Fact_MovMembresia` | Un movimiento de membresía, como un alta o una baja. |
| `Fact_SnapshotSocios` | Un conteo de socios activos para una fecha, sede y plan. |

### Los dos modelos de SSAS

- **Modelo general.** Define las 14 tablas, sus 22 relaciones y las medidas reutilizables. El `SmartFit_Final.pbix` antiguo estaba configurado para consultar ese catálogo en vivo y quedó como una plantilla con una página vacía.
- **Modelo de la demo de Excel.** Conserva las tablas y relaciones del general. Agrega la jerarquía **Zona y sede**, la columna DAX **`anio_corte`** y la medida DAX **Variación anual de socios**. Excel consulta esta versión desplegada en SSAS y muestra **Socios Activos** por año. Con ambos planes incluidos, los cortes verificados son **10.054 en 2024** y **11.348 en 2025**.

### Qué comparten las páginas de Power BI

El `.pbip` abre el proyecto. La carpeta `.Report` guarda las páginas y sus visuales. La carpeta `.SemanticModel` define el modelo tabular de Power BI. **Todas las páginas integradas consultan ese único modelo**, que importa las tablas directamente de `DM_SmartFit`. El archivo `.pbix` local incluye los datos importados y puede usarse con SSAS apagado.

El integrado actual contiene **Finanzas y Cobranza**, **Perfil del Socio**, **Operaciones de Sedes** y **Rechazos de cobro**. Quedan por incorporar las pantallas **00 · Portada**, **01 · Resumen Ejecutivo**, **03 · Comercial: Captación y Retención** y **06 · Conclusiones y Decisiones**.

El reporte paginado original de **Rechazos de cobro** consulta `DM_SmartFit` mediante SQL. La pestaña del mismo nombre es una adaptación interactiva y usa el modelo importado de Power BI. La [vista previa del reporte paginado](SSRS_vs/vista_previa_reporte.png) muestra la salida de Reporting Services.

## Abrir las demostraciones

- **Power BI.** Para explorar los datos ya cargados, abre `SmartFit_Integrado.pbix` en Power BI Desktop. La copia local está en `PowerBI_Data_Storyline/` y se puede adjuntar a una release de GitHub. Para cargar datos al abrir el `.pbip` desde un clon, configura la conexión a `DM_SmartFit` en Power Query y actualiza.
- **Excel.** La conexión guardada apunta a `localhost\SQL2025` y al catálogo `Modelo_SmartFit`. En otra PC, cambia el servidor de la conexión a la instancia de Analysis Services donde desplegaste el modelo de la demo y usa **Datos → Actualizar todo**.
- **Reporting Services.** Abre [Reportes_SmartFit.rptproj](SSRS_vs/Reportes_SmartFit/Reportes_SmartFit.rptproj) con la extensión de Reporting Services de Visual Studio y apunta el origen compartido a tu instancia de SQL Server con `DM_SmartFit`. La [guía de la fase 5](SSRS_vs/README_Fase5.md) explica cómo previsualizar el reporte.

## Reconstruir los datos

Para ejecutar toda la cadena en Windows, prepara Python, el motor de SQL Server y SSAS en modo Tabular. Instala Visual Studio con las extensiones de Integration Services, Analysis Services y Reporting Services. El paquete SSIS usa el controlador OLE DB de Microsoft para SQL Server (`MSOLEDBSQL`). Para las demos de escritorio, usa Power BI Desktop y Excel. Puedes previsualizar el reporte paginado en Visual Studio con acceso a los datos. Para publicarlo, configura también un servidor de Reporting Services.

Los CSV de la copia local están en `smartfit_bi/datos/`. En una descarga del repositorio se generan desde la raíz con la semilla y la escala del proyecto.

```powershell
python -m pip install numpy pandas
python smartfit_bi/generar_datos_smartfit.py --escala 1.0 --semilla 2026 --salida smartfit_bi/datos
```

La generación completa se comprobó con Python 3.12.14, NumPy 2.3.5 y pandas 3.0.1. Los ocho CSV generados coincidieron con las copias locales.

1. Ajusta `@ruta` en [01_crear_OLTP_SmartFit.sql](smartfit_bi/sql/01_crear_OLTP_SmartFit.sql) para que SQL Server pueda leer los CSV generados. Ejecuta ese script y luego [02_crear_DataMart_SmartFit.sql](smartfit_bi/sql/02_crear_DataMart_SmartFit.sql). Usa una instancia de desarrollo. Los scripts recrean las bases del caso.
2. Configura las conexiones de SSIS y ejecuta el paquete `SmartFit.dtsx`. Como alternativa, usa el [ETL de referencia en T-SQL](smartfit_bi/sql/03_ETL_SmartFit.sql).
3. Ejecuta las [consultas de validación](smartfit_bi/sql/04_consultas_OLAP_KPIs.sql). Para la demo de Excel, configura el origen SQL del modelo SSAS y la instancia de Analysis Services de destino. Despliega y procesa el modelo y luego conecta Excel al servidor y catálogo resultantes.

Los archivos vienen con conexiones locales de distintas instancias. En tu equipo, apunta SSIS, el origen de SSAS, Power BI y Reporting Services al **motor de SQL Server** donde creaste las bases. El destino de despliegue de SSAS y la conexión de Excel deben apuntar a **Analysis Services**.
