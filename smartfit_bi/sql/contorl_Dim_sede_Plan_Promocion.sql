USE DM_SmartFit;
SELECT 'Dim_Sede' AS tabla, COUNT(*) AS filas FROM dbo.Dim_Sede UNION ALL
SELECT 'Dim_Plan', COUNT(*) FROM dbo.Dim_Plan UNION ALL
SELECT 'Dim_Promocion', COUNT(*) FROM dbo.Dim_Promocion;
SELECT * FROM dbo.Dim_Plan;