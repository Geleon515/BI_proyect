USE DM_SmartFit;
SELECT COUNT(*) AS movimientos FROM dbo.Fact_MovMembresia;                    -- 32,210
SELECT tm.categoria_mov, SUM(f.cantidad_mov) AS cantidad
FROM dbo.Fact_MovMembresia f JOIN dbo.Dim_TipoMovimiento tm ON tm.sk_tipo_mov = f.sk_tipo_mov
GROUP BY tm.categoria_mov;                                                    -- Pérdida = 13,437
SELECT COUNT(*) AS filas_snapshot FROM dbo.Fact_SnapshotSocios;               -- 26,494
SELECT SUM(socios_activos) AS activos_31dic2025
FROM dbo.Fact_SnapshotSocios WHERE sk_tiempo = 20251231;                      -- 11,348