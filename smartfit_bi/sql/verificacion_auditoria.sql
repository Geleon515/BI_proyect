SELECT paso, filas_leidas, filas_cargadas, filas_descartadas, observacion, fecha_ejecucion
FROM DM_SmartFit.etl.log_carga
ORDER BY id_log;