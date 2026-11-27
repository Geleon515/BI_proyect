# Fase 5 — Reporting Services · Rechazos de cobro

> **Si lo abres en otra máquina, lee esto primero.** El `.rdl` trae la cadena
> `Data Source=localhost\SQLEXPRESS`, que es la instancia donde está montado el
> datamart en la máquina donde se construyó. Si en la tuya `DM_SmartFit` vive en la
> instancia por defecto (como en el paquete SSIS y en el modelo de Power BI, que usan
> `localhost` / `.`), cambia el Data Source antes de la vista previa. Es lo único que
> hay que tocar.

Entregable del punto 5 del reparto: *"Crea en Visual Studio un `.rdl` de rechazos de
cobro, con filtro por mes y desglose por sede y método de pago. Incluye intentos,
rechazos y tasa de rechazo."*

## Qué hay en esta carpeta

| Archivo | Para qué |
|---|---|
| `Reportes_SmartFit/RechazosCobro.rdl` | El informe. Validado contra el esquema oficial RDL 2010 (compatible SSRS 2012–2022 y Report Builder). |
| `Reportes_SmartFit/Reportes_SmartFit.rptproj` | Proyecto de Visual Studio (Report Server Project). |
| `Reportes_SmartFit/DM_SmartFit.rds` | Origen de datos compartido del proyecto. |
| `ds_RechazosCobro.sql` | Las 5 consultas del informe, para probarlas en SSMS antes de abrir el `.rdl`. |

## Estado del entorno en esta máquina

Ya está todo montado y probado:

- **Base de datos**: `SmartFit_OLTP` y `DM_SmartFit` fueron creadas y cargadas en la
  instancia **`localhost\SQLEXPRESS`** (SQL Server 2022) ejecutando los scripts
  `01`, `02` y `03` del proyecto. Se hizo así porque la instancia por defecto
  `MSSQLSERVER` está detenida y arrancarla exige permisos de administrador.
  Los CSV de origen quedaron en `C:\smartfit_bi\datos\` y los logs del ETL en
  `C:\smartfit_bi\log_0*.txt`.
- **Cadena de conexión del informe**: `Data Source=localhost\SQLEXPRESS`.
  Si lo abres en otra máquina del equipo, cámbiala a `localhost` o `.` (que es lo
  que usan el paquete SSIS y el modelo tabular).
- **Extensión de Visual Studio**: el VSIX quedó descargado en
  `..\herramientas\MicrosoftReportProjectsForVisualStudio2022-4.0.0.vsix`.

## Cómo abrirlo

1. Abrir `Reportes_SmartFit.rptproj` en Visual Studio. Si el proyecto no carga, falta
   la extensión: instalar el VSIX de `..\herramientas\` (doble clic, con VS cerrado) o
   buscarla en *Extensiones → Administrar extensiones* como
   **"Microsoft Reporting Services Projects"**.
   Alternativa sin VS: abrir el `.rdl` directamente con **Report Builder**.
2. Vista previa (F5). El informe trae el último mes con datos preseleccionado.

## Qué muestra

- **4 tarjetas**: intentos de cobro, cobros rechazados, tasa de rechazo y monto no cobrado.
- **Gráfico de columnas**: tasa de rechazo por sede, con una serie por método de pago,
  ordenado de peor a mejor (la sede problemática queda a la izquierda).
- **Matriz**: filas `zona → sede`, columnas por **método de pago**, con *Intentos /
  Rechazos / % Rechazo* por método, más un bloque **Total general** que añade
  *S/ no cobrado*. Subtotal por zona y total general.
- **Semáforo** en la columna % Rechazo: verde `< 6.5 %`, ámbar `6.5 – 8 %`, rojo `≥ 8 %`.
  Los umbrales están en la función `ColorTasa` del bloque `Code` del `.rdl`.

Los colores (`#0F2A44`, `#FF6B35`, `#E63946`…) y la tipografía Segoe UI son los mismos
del tema `SmartFit_Junta_tema.json`, para que el `.rdl` no desentone con el Power BI.

### Parámetros

| Parámetro | Tipo | Comportamiento |
|---|---|---|
| `Mes` (`@AnioMes`) | lista | Solo meses con pagos. Por defecto, el último (`2025-12`). |
| `Sede` (`@Sede`) | lista multivalor | Incluye la opción `(Todas las sedes)` = `-1`. |

## Detalle técnico que conviene saber defender

- El hecho `dbo.Fact_Pagos` tiene granularidad **1 fila = 1 intento de cobro**, con
  `es_rechazado`, `nro_intento`, `monto_intentado` y `monto_cobrado`. Por eso el
  informe puede hablar de intentos y de rechazos sin recalcular nada.
- La **tasa de rechazo no viene del SQL**: se calcula en el informe como
  `Sum(rechazos) / Sum(intentos)` dentro de cada ámbito. Así el subtotal de zona y el
  total general son tasas reales y no un promedio de promedios. Si alguien pregunta
  por qué no se trajo `tasa_rechazo` como columna, esa es la respuesta.
- El parámetro multivalor se resuelve con `s.sk_sede IN (@Sede) OR -1 IN (@Sede)`:
  SSRS expande `@Sede` a una lista de literales, y el `-1` actúa como comodín.

## Cifras de referencia (diciembre 2025)

Consultadas contra `DM_SmartFit` ya cargado, así que es exactamente lo que verás en
pantalla. El parámetro `Mes` ofrece **24 meses** (ene-2024 a dic-2025) y hay **20 sedes**.

- Intentos: **13,507** · Rechazos: **782** · Tasa: **5.79 %** · No cobrado: **S/ 83,863**
  · Socios afectados: **657**
- Peores casos: *Los Olivos Plaza Norte* **10.11 %** y *Los Olivos Naranjal* **9.88 %**,
  ambos en **tarjeta de débito**.
- Patrón claro: **débito 7.16 %** vs. **crédito 4.91 %**, y el débito rechaza más que
  el crédito en **16 de las 20 sedes**.

## Guion de los 2 minutos

> «¿Dónde debería intervenir el equipo de cobranza?»

1. Abro en diciembre 2025: 785 cobros rechazados, 5.8 % de los intentos, unos
   S/ 84 mil que no entraron.
2. En el gráfico, **Lima Norte** se despega: Plaza Norte al 10 % y Naranjal al 9.8 %.
3. En la matriz se ve el porqué: el rojo está casi todo en la columna de **débito**;
   crédito se mantiene en torno al promedio.
4. Cambio el mes para mostrar que no es un hecho aislado.
5. Cierre: la acción es recontactar a los socios de débito de Lima Norte antes del
   siguiente ciclo de cobro, no subir precios.
