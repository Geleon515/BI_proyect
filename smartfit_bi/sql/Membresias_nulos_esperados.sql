--6. MEMBRESÍAS — nulos esperados
SELECT
    SUM(CASE WHEN fecha_fin IS NULL THEN 1 ELSE 0 END) AS vigentes_sin_fecha_fin,
    COUNT(*) AS total
FROM dbo.membresias;