USE DM_SmartFit;
GO

SELECT
    s.zona,
    s.nombre_sede,
    m.nombre_metodo,
    intentos        = SUM(CAST(p.cantidad_pagos AS INT)),
    rechazos        = SUM(CASE WHEN p.es_rechazado = 1 THEN 1 ELSE 0 END),
    monto_intentado = SUM(p.monto_intentado),
    monto_cobrado   = SUM(p.monto_cobrado),
    monto_perdido   = SUM(p.monto_intentado - p.monto_cobrado),
    reintentos      = SUM(CASE WHEN p.nro_intento > 1 THEN 1 ELSE 0 END)
FROM dbo.Fact_Pagos     AS p
JOIN dbo.Dim_Tiempo     AS t ON t.sk_tiempo = p.sk_tiempo
JOIN dbo.Dim_Sede       AS s ON s.sk_sede   = p.sk_sede
JOIN dbo.Dim_MetodoPago AS m ON m.sk_metodo = p.sk_metodo
WHERE t.anio_mes = @AnioMes
  AND (s.sk_sede IN (@Sede) OR -1 IN (@Sede))
GROUP BY s.zona, s.nombre_sede, m.nombre_metodo;

SELECT
    intentos         = SUM(CAST(p.cantidad_pagos AS INT)),
    rechazos         = SUM(CASE WHEN p.es_rechazado = 1 THEN 1 ELSE 0 END),
    monto_perdido    = SUM(p.monto_intentado - p.monto_cobrado),
    socios_afectados = COUNT(DISTINCT CASE WHEN p.es_rechazado = 1 THEN p.sk_socio END)
FROM dbo.Fact_Pagos AS p
JOIN dbo.Dim_Tiempo AS t ON t.sk_tiempo = p.sk_tiempo
JOIN dbo.Dim_Sede   AS s ON s.sk_sede   = p.sk_sede
WHERE t.anio_mes = @AnioMes
  AND (s.sk_sede IN (@Sede) OR -1 IN (@Sede));

SELECT DISTINCT
    t.anio_mes,
    etiqueta = t.nombre_mes + ' ' + CAST(t.anio AS VARCHAR(4))
FROM dbo.Dim_Tiempo AS t
WHERE EXISTS (SELECT 1 FROM dbo.Fact_Pagos AS p WHERE p.sk_tiempo = t.sk_tiempo)
ORDER BY t.anio_mes DESC;

SELECT anio_mes = MAX(t.anio_mes)
FROM dbo.Dim_Tiempo AS t
JOIN dbo.Fact_Pagos AS p ON p.sk_tiempo = t.sk_tiempo;

SELECT orden = 0, sk_sede = -1, nombre = '(Todas las sedes)'
UNION ALL
SELECT 1, s.sk_sede, s.zona + ' - ' + s.nombre_sede FROM dbo.Dim_Sede AS s
ORDER BY orden, nombre;
