USE DM_SmartFit;
SELECT COUNT(*) AS versiones FROM dbo.Dim_Socio;                        -- 27,502
SELECT COUNT(*) AS socios_actuales FROM dbo.Dim_Socio WHERE es_actual = 1;  -- 23,449
SELECT rango_edad, COUNT(*) FROM dbo.Dim_Socio WHERE es_actual = 1 GROUP BY rango_edad;

-- Evidencia del SCD2 (pantallazo para el informe)
SELECT TOP 8 sk_socio, id_socio, nombre_completo, nro_membresia, plan_vigente,
       fecha_inicio_vig, fecha_fin_vig, es_actual
FROM dbo.Dim_Socio
WHERE id_socio IN (SELECT id_socio FROM dbo.Dim_Socio GROUP BY id_socio HAVING COUNT(*) > 1)
ORDER BY id_socio, nro_membresia;