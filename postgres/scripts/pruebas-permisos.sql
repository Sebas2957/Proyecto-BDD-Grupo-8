
SET search_path TO biblioteca;

CREATE TEMP TABLE resultados (n serial, rol text, descripcion text,
                              esperado text, obtenido text, ok boolean);

CREATE FUNCTION pg_temp.probar(p_rol text, p_desc text, p_sql text, p_esperado text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_obtenido text;
BEGIN
    BEGIN
        EXECUTE format('SET LOCAL ROLE %I', p_rol);
        EXECUTE p_sql;
        RAISE EXCEPTION 'fin' USING ERRCODE = 'XX999';   -- fuerza el rollback
    EXCEPTION WHEN OTHERS THEN
        v_obtenido := CASE WHEN SQLSTATE = 'XX999' THEN 'ok' ELSE SQLSTATE END;
    END;
    INSERT INTO resultados (rol, descripcion, esperado, obtenido, ok)
    VALUES (p_rol, p_desc, p_esperado, v_obtenido, v_obtenido = p_esperado);
END $$;

SELECT pg_temp.probar('g8_lector','ver catálogo',      $q$SELECT count(*) FROM catalogo$q$, 'ok');
SELECT pg_temp.probar('g8_lector','ver su historial',  $q$SELECT * FROM prestamos_de(1)$q$, 'ok');
SELECT pg_temp.probar('g8_lector','leer usuarios',     $q$SELECT * FROM usuario$q$, '42501');
SELECT pg_temp.probar('g8_lector','leer préstamos',    $q$SELECT * FROM prestamos$q$, '42501');
SELECT pg_temp.probar('g8_lector','prestar',           $q$CALL registrar_prestamo(1, 1)$q$, '42501');
SELECT pg_temp.probar('g8_lector','leer un reporte',   $q$SELECT * FROM top_libros$q$, '42501');

SELECT pg_temp.probar('g8_bibliotecario','ver préstamos', $q$SELECT count(*) FROM prestamos$q$, 'ok');
SELECT pg_temp.probar('g8_bibliotecario','crear lector (vista)',
  $q$INSERT INTO lectores (nombre, correo, contrasena)
     VALUES ('Prueba', 'prueba.g8@correo-ejemplo.edu.co', '$2b$10$x')$q$, 'ok');   -- AJUSTAR NOT NULLs
SELECT pg_temp.probar('g8_bibliotecario','prestar con procedimiento', $q$CALL registrar_prestamo(1, 1)$q$, 'ok');
SELECT pg_temp.probar('g8_bibliotecario','prestar a lector en mora (regla)', $q$CALL registrar_prestamo(2, 1)$q$, 'P0001');
SELECT pg_temp.probar('g8_bibliotecario','trigger del Hito 4',
  $q$UPDATE lectores SET activo = false WHERE usuario_id = 1$q$, 'P0001');         -- AJUSTAR
SELECT pg_temp.probar('g8_bibliotecario','borrar préstamos', $q$DELETE FROM prestamos$q$, '42501');
SELECT pg_temp.probar('g8_bibliotecario','borrar libros',    $q$DELETE FROM libro$q$, '42501');
SELECT pg_temp.probar('g8_bibliotecario','leer hashes',      $q$SELECT contrasena FROM lectores$q$, '42501');
SELECT pg_temp.probar('g8_bibliotecario','leer usuarios',    $q$SELECT * FROM usuario$q$, '42501');
SELECT pg_temp.probar('g8_bibliotecario','leer reportes',    $q$SELECT * FROM top_libros$q$, '42501');

SELECT pg_temp.probar('g8_administrador','listar cuentas sin hash', $q$SELECT usuario_id, nombre, rol FROM usuario$q$, 'ok');
SELECT pg_temp.probar('g8_administrador','crear bibliotecario',
  $q$INSERT INTO bibliotecarios (nombre, correo, contrasena)
     VALUES ('Prueba', 'bib.g8@correo-ejemplo.edu.co', '$2b$10$x')$q$, 'ok');       -- AJUSTAR NOT NULLs
SELECT pg_temp.probar('g8_administrador','desactivar bibliotecario',
  $q$UPDATE bibliotecarios SET activo = false
     WHERE usuario_id = (SELECT min(usuario_id) FROM bibliotecarios)$q$, 'ok');
SELECT pg_temp.probar('g8_administrador','leer hashes',     $q$SELECT contrasena FROM usuario$q$, '42501');
SELECT pg_temp.probar('g8_administrador','tocar lectores',  $q$UPDATE lectores SET activo = false$q$, '42501');
SELECT pg_temp.probar('g8_administrador','crear otro perfil',
  $q$INSERT INTO bibliotecarios (nombre, correo, contrasena, rol)
     VALUES ('X', 'x.g8@correo-ejemplo.edu.co', 'h', 3)$q$, '42501');
SELECT pg_temp.probar('g8_administrador','leer libros',     $q$SELECT * FROM libro$q$, '42501');

SELECT pg_temp.probar('g8_auditor','reporte top_libros', $q$SELECT * FROM top_libros$q$, 'ok');
SELECT pg_temp.probar('g8_auditor','contar top_libros',  $q$SELECT count(*) FROM top_libros$q$, 'ok');
SELECT pg_temp.probar('g8_auditor','leer usuarios',      $q$SELECT * FROM usuario$q$, '42501');
SELECT pg_temp.probar('g8_auditor','leer préstamos',     $q$SELECT * FROM prestamos$q$, '42501');
SELECT pg_temp.probar('g8_auditor','borrar libros',      $q$DELETE FROM libro$q$, '42501');

SELECT pg_temp.probar('g8_autenticador','verificar login',      $q$SELECT * FROM cuenta_para_login('nadie@correo-ejemplo.edu.co')$q$, 'ok');
SELECT pg_temp.probar('g8_autenticador','ejecutar otra rutina', $q$SELECT * FROM prestamos_de(1)$q$, '42501');
SELECT pg_temp.probar('g8_autenticador','leer usuarios',        $q$SELECT * FROM usuario$q$, '42501');
SELECT pg_temp.probar('g8_autenticador','prestar',              $q$CALL registrar_prestamo(1, 1)$q$, '42501');

SELECT n, rol, descripcion, esperado, obtenido,
       CASE WHEN ok THEN '✔' ELSE '✘ REVISAR' END AS resultado
FROM resultados ORDER BY n;
SELECT count(*) FILTER (WHERE NOT ok) AS fallidas, count(*) AS total FROM resultados;
