USE SmartFit_OLTP;
GO

DROP TABLE IF EXISTS #catalogo_distritos;
CREATE TABLE #catalogo_distritos (distrito VARCHAR(50) COLLATE Latin1_General_BIN);
INSERT INTO #catalogo_distritos VALUES
 ('Miraflores'),('San Isidro'),('Santiago de Surco'),('San Borja'),('Jesús María'),('Lince'),
 ('San Miguel'),('Pueblo Libre'),('Los Olivos'),('Independencia'),('San Martín de Porres'),
 ('Ate'),('San Juan de Lurigancho'),('La Molina'),('Chorrillos'),('San Juan de Miraflores'),
 ('Callao'),('Barranco'),('Magdalena del Mar'),('Breña'),('Lima Cercado'),('Rímac'),('Comas'),
 ('Carabayllo'),('Puente Piedra'),('Santa Anita'),('El Agustino'),('Villa El Salvador'),
 ('Villa María del Triunfo'),('Surquillo'),('La Victoria'),('Bellavista'),('Ventanilla');

-- Deteccion para ver si siguen sin coincidir después de normalizar
SELECT COUNT(*) AS sin_coincidir_tras_normalizar
FROM dbo.socios s
WHERE NOT EXISTS (
    SELECT 1 FROM #catalogo_distritos c
    WHERE LTRIM(RTRIM(s.distrito_residencia)) COLLATE Latin1_General_CI_AI
        = c.distrito COLLATE Latin1_General_CI_AI
);

-- Comparacion antes y después 
SELECT TOP 15
       '[' + s.distrito_residencia + ']' AS antes,
       c.distrito AS despues
FROM dbo.socios s
JOIN #catalogo_distritos c
  ON LTRIM(RTRIM(s.distrito_residencia)) COLLATE Latin1_General_CI_AI
   = c.distrito COLLATE Latin1_General_CI_AI
WHERE s.distrito_residencia COLLATE Latin1_General_BIN <> c.distrito
   OR DATALENGTH(s.distrito_residencia) <> DATALENGTH(c.distrito);