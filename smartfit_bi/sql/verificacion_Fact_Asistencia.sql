USE DM_SmartFit;
SELECT COUNT(*) AS visitas FROM dbo.Fact_Asistencia;                                       -- 2,683,319
SELECT COUNT(*) AS sin_minutos FROM dbo.Fact_Asistencia WHERE minutos_permanencia IS NULL;  -- ~85,871
SELECT AVG(CAST(minutos_permanencia AS FLOAT)) AS prom_min FROM dbo.Fact_Asistencia;        -- ~71.4