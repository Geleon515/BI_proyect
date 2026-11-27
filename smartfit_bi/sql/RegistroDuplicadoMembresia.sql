SELECT TOP 20
       s.dni,
       s.id_socio,
       s.fecha_registro,
       (SELECT COUNT(*) FROM dbo.membresias m WHERE m.id_socio = s.id_socio) AS nro_membresias
FROM dbo.socios s
WHERE s.dni IN (SELECT dni FROM dbo.socios GROUP BY dni HAVING COUNT(*) > 1)
ORDER BY s.dni, s.id_socio;