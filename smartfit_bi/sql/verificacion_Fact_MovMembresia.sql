-- Total de movimientos
SELECT COUNT(*) AS movimientos FROM dbo.Fact_MovMembresia;          -- esperado 32,210

-- Por categoría (Captación / Cambio / Pérdida)
SELECT tm.categoria_mov, SUM(f.cantidad_mov) AS cantidad
FROM dbo.Fact_MovMembresia f
JOIN dbo.Dim_TipoMovimiento tm ON tm.sk_tipo_mov = f.sk_tipo_mov
GROUP BY tm.categoria_mov;                                          -- Pérdida = 13,437

-- Por tipo de movimiento (más detalle)
SELECT tm.nombre_mov, SUM(f.cantidad_mov) AS cantidad
FROM dbo.Fact_MovMembresia f
JOIN dbo.Dim_TipoMovimiento tm ON tm.sk_tipo_mov = f.sk_tipo_mov
GROUP BY tm.nombre_mov
ORDER BY cantidad DESC;                                             -- Altas = 14,330