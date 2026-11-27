USE SmartFit_OLTP;
GO

SELECT
    SUM(CASE WHEN email IS NULL THEN 1 ELSE 0 END)        AS email_nulos,
    SUM(CASE WHEN telefono IS NULL THEN 1 ELSE 0 END)     AS telefono_nulos,
    SUM(CASE WHEN telefono LIKE '+51%' THEN 1 ELSE 0 END) AS telefono_formato_distinto
FROM dbo.socios;