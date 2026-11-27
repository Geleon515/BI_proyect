USE SmartFit_OLTP;
GO

-- 3.1 UNICIDAD: ¿cuántos DNI aparecen más de una vez?
SELECT COUNT(*) AS dni_duplicados
FROM (
    SELECT dni
    FROM dbo.socios
    GROUP BY dni
    HAVING COUNT(*) > 1
) x;