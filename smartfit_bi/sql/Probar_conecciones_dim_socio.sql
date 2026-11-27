USE DM_SmartFit;
SELECT COUNT(*) AS total FROM stg.socio;                                 -- 23,449
SELECT sexo, COUNT(*) FROM stg.socio GROUP BY sexo;                      -- 3 valores
SELECT COUNT(*) AS sin_distrito FROM stg.socio
WHERE distrito_residencia = 'No especificado';                           -- 0
SELECT COUNT(*) AS fecha_nula FROM stg.socio WHERE fecha_nacimiento IS NULL;  -- ~235
SELECT TOP 10 * FROM stg.socio;