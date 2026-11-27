--4.1 Unicidad: pagos duplicados
SELECT COUNT(*) AS pagos_duplicados
FROM (
    SELECT ROW_NUMBER() OVER (PARTITION BY id_membresia, fecha_pago, concepto, monto, nro_intento, estado
                              ORDER BY id_pago) AS rn
    FROM dbo.pagos
) x
WHERE rn > 1;
--Duplicados
SELECT TOP 10 p.*
FROM dbo.pagos p
JOIN (SELECT id_membresia, fecha_pago, concepto, nro_intento
      FROM dbo.pagos
      GROUP BY id_membresia, fecha_pago, concepto, monto, nro_intento, estado
      HAVING COUNT(*) > 1) d
  ON d.id_membresia = p.id_membresia AND d.fecha_pago = p.fecha_pago
 AND d.concepto = p.concepto AND d.nro_intento = p.nro_intento
ORDER BY p.id_membresia, p.fecha_pago;