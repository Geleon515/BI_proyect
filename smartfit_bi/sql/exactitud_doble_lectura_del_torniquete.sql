-- 5.3 EXACTITUD: doble lectura del torniquete (mismo socio y sede a <= 120 segundos)
SELECT COUNT(*) AS dobles_lecturas
FROM (
    SELECT DATEDIFF(SECOND,
                    LAG(fecha_hora_ingreso) OVER (PARTITION BY id_socio, id_sede
                                                  ORDER BY fecha_hora_ingreso, id_asistencia),
                    fecha_hora_ingreso) AS seg
    FROM dbo.asistencias
) x
WHERE seg <= 120;