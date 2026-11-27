--   7. TABLA RESUMEN DE CALIDAD

DROP TABLE IF EXISTS #catalogo_distritos;
CREATE TABLE #catalogo_distritos (distrito VARCHAR(50) COLLATE Latin1_General_BIN);
INSERT INTO #catalogo_distritos VALUES
 ('Miraflores'),('San Isidro'),('Santiago de Surco'),('San Borja'),('Jesús María'),('Lince'),
 ('San Miguel'),('Pueblo Libre'),('Los Olivos'),('Independencia'),('San Martín de Porres'),
 ('Ate'),('San Juan de Lurigancho'),('La Molina'),('Chorrillos'),('San Juan de Miraflores'),
 ('Callao'),('Barranco'),('Magdalena del Mar'),('Breña'),('Lima Cercado'),('Rímac'),('Comas'),
 ('Carabayllo'),('Puente Piedra'),('Santa Anita'),('El Agustino'),('Villa El Salvador'),
 ('Villa María del Triunfo'),('Surquillo'),('La Victoria'),('Bellavista'),('Ventanilla');

SELECT dimension, tabla, problema, filas,
       CAST(100.0 * filas / total AS DECIMAL(5,2)) AS pct, regla
FROM (
  SELECT 'Unicidad' AS dimension, 'socios' AS tabla, 'DNI duplicado (doble registro)' AS problema,
         (SELECT COUNT(*) FROM dbo.socios) - (SELECT COUNT(DISTINCT dni) FROM dbo.socios) AS filas,
         (SELECT COUNT(*) FROM dbo.socios) AS total, 'T1: conservar el registro más antiguo' AS regla
  UNION ALL
  SELECT 'Validez', 'socios', 'sexo no estándar o NULL',
         (SELECT COUNT(*) FROM dbo.socios WHERE sexo IS NULL OR sexo COLLATE Latin1_General_CS_AS NOT IN ('M','F')),
         (SELECT COUNT(*) FROM dbo.socios), 'T2: Masculino / Femenino / No especificado'
  UNION ALL
  SELECT 'Consistencia', 'socios', 'distrito mal escrito',
         (SELECT COUNT(*) FROM dbo.socios s WHERE NOT EXISTS (
             SELECT 1 FROM #catalogo_distritos c
             WHERE c.distrito = s.distrito_residencia COLLATE Latin1_General_BIN
               AND DATALENGTH(c.distrito) = DATALENGTH(s.distrito_residencia))),
         (SELECT COUNT(*) FROM dbo.socios), 'T3: TRIM + lookup CI_AI contra catálogo'
  UNION ALL
  SELECT 'Validez', 'socios', 'fecha_nacimiento 1900-01-01 o futura',
         (SELECT COUNT(*) FROM dbo.socios WHERE fecha_nacimiento < '1930-01-01'
                                             OR fecha_nacimiento > DATEADD(YEAR, -16, fecha_registro)),
         (SELECT COUNT(*) FROM dbo.socios), 'T4: NULL → rango de edad "Sin dato"'
  UNION ALL
  SELECT 'Completitud', 'socios', 'email NULL',
         (SELECT COUNT(*) FROM dbo.socios WHERE email IS NULL),
         (SELECT COUNT(*) FROM dbo.socios), 'No se lleva al DM (no se analiza)'
  UNION ALL
  SELECT 'Consistencia', 'socios', 'teléfono con formato +51',
         (SELECT COUNT(*) FROM dbo.socios WHERE telefono LIKE '+51%'),
         (SELECT COUNT(*) FROM dbo.socios), 'No se lleva al DM (no se analiza)'
  UNION ALL
  SELECT 'Unicidad', 'pagos', 'pago duplicado',
         (SELECT COUNT(*) FROM (SELECT ROW_NUMBER() OVER (PARTITION BY id_membresia, fecha_pago, concepto,
                 monto, nro_intento, estado ORDER BY id_pago) rn FROM dbo.pagos) x WHERE rn > 1),
         (SELECT COUNT(*) FROM dbo.pagos), 'T5: ROW_NUMBER, conservar el primero'
  UNION ALL
  SELECT 'Exactitud', 'asistencias', 'doble lectura de torniquete (<= 120 s)',
         (SELECT COUNT(*) FROM (SELECT DATEDIFF(SECOND, LAG(fecha_hora_ingreso) OVER (PARTITION BY id_socio, id_sede
                 ORDER BY fecha_hora_ingreso, id_asistencia), fecha_hora_ingreso) seg FROM dbo.asistencias) x
          WHERE seg <= 120),
         (SELECT COUNT(*) FROM dbo.asistencias), 'T6: descartar con LAG'
  UNION ALL
  SELECT 'Completitud', 'asistencias', 'fecha_hora_salida NULL',
         (SELECT COUNT(*) FROM dbo.asistencias WHERE fecha_hora_salida IS NULL),
         (SELECT COUNT(*) FROM dbo.asistencias), 'T7: minutos_permanencia = NULL'
  UNION ALL
  SELECT 'Validez', 'asistencias', 'salida <= ingreso',
         (SELECT COUNT(*) FROM dbo.asistencias WHERE fecha_hora_salida <= fecha_hora_ingreso),
         (SELECT COUNT(*) FROM dbo.asistencias), 'T7: minutos_permanencia = NULL'
  UNION ALL
  SELECT 'Oportunidad', 'asistencias', 'registros fuera de 2024-2025',
         (SELECT COUNT(*) FROM dbo.asistencias WHERE fecha_hora_ingreso < '2024-01-01'
                                                  OR fecha_hora_ingreso >= '2026-01-01'),
         (SELECT COUNT(*) FROM dbo.asistencias), 'Sin acción (0 casos)'
) r
ORDER BY tabla, dimension;