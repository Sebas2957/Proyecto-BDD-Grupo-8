-- Hito 5: roles y permisos del Grupo 8 (implementa docs/matriz-permisos.md).
-- Requiere 01 a 04 (esquema, programación, datos, reportes): al recrear el esquema se
-- pierden los permisos, así que si se vuelve a correr alguno de ellos, se vuelve a correr este.
-- Se puede correr cuantas veces se quiera.
\set ON_ERROR_STOP on
SET search_path TO biblioteca;

-- 0. Borrar los roles si existen. Va primero: los roles son del servidor.
--    Si existe la base "copia" restaurada de un respaldo, hay que borrarla antes
--    (DROP DATABASE copia), o DROP ROLE falla por los permisos que tiene ahí.
DO $$
DECLARE
    r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['g8_lector', 'g8_bibliotecario', 'g8_administrador',
                             'g8_auditor', 'g8_autenticador']
    LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('DROP OWNED BY %I', r);
            EXECUTE format('DROP ROLE %I', r);
        END IF;
    END LOOP;
END;
$$;

-- 1. Vistas por tipo de cuenta (necesitan usuario.activo, de 02_programacion.sql).
--    CHECK OPTION impide crear o mover filas a otro perfil.
CREATE OR REPLACE VIEW lectores AS
SELECT usuario_id, nombre, correo, telefono, direccion, contrasena, rol, activo
FROM usuario WHERE rol = 1 WITH CHECK OPTION;

CREATE OR REPLACE VIEW bibliotecarios AS
SELECT usuario_id, nombre, correo, telefono, direccion, contrasena, rol, activo
FROM usuario WHERE rol = 2 WITH CHECK OPTION;

-- El perfil lo fija la vista, no quien inserta
ALTER VIEW lectores       ALTER COLUMN rol SET DEFAULT 1;
ALTER VIEW bibliotecarios ALTER COLUMN rol SET DEFAULT 2;

-- 2. Roles (contraseñas SOLO de desarrollo, documentadas en el README)
CREATE ROLE g8_lector        LOGIN PASSWORD 'lector2026';
CREATE ROLE g8_bibliotecario LOGIN PASSWORD 'bibliotecario2026';
CREATE ROLE g8_administrador LOGIN PASSWORD 'admin2026';
CREATE ROLE g8_auditor       LOGIN PASSWORD 'auditor2026';
CREATE ROLE g8_autenticador  LOGIN PASSWORD 'login2026';

-- 3. Matriz: primera puerta de todos los roles. Rutinas: nada para PUBLIC.
GRANT USAGE ON SCHEMA biblioteca
    TO g8_lector, g8_bibliotecario, g8_administrador, g8_auditor, g8_autenticador;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA biblioteca FROM PUBLIC;

-- 4. Matriz: columnas de rutinas. Corren con permisos de su dueño (únicas puertas).
ALTER PROCEDURE registrar_prestamo(integer, integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER PROCEDURE registrar_devolucion(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION prestamos_de(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION cuenta_para_login(varchar)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;

-- 5. Matriz: fila g8_lector. Catálogo y su propio historial.
GRANT SELECT ON catalogo TO g8_lector;
GRANT EXECUTE ON FUNCTION prestamos_de(integer) TO g8_lector;

-- 6. Matriz: fila g8_bibliotecario. Libros, ejemplares y lectores; préstamos solo por procedimiento.
GRANT SELECT, INSERT, UPDATE ON libro, ejemplar TO g8_bibliotecario;
GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo),
      INSERT (nombre, correo, telefono, direccion, contrasena),
      UPDATE (nombre, correo, telefono, direccion, activo)
      ON lectores TO g8_bibliotecario;
GRANT SELECT ON prestamos, catalogo TO g8_bibliotecario;
GRANT EXECUTE ON PROCEDURE registrar_prestamo(integer, integer),
                           registrar_devolucion(integer) TO g8_bibliotecario;
GRANT EXECUTE ON FUNCTION prestamos_de(integer),
                          usuario_en_mora(integer),
                          prestamos_activos_usuario(integer) TO g8_bibliotecario;

-- 7. Matriz: fila g8_administrador. Ve cuentas (sin hash) y gestiona SOLO bibliotecarios.
GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo)
      ON usuario TO g8_administrador;
GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo),
      INSERT (nombre, correo, telefono, direccion, contrasena),
      UPDATE (nombre, correo, telefono, direccion, contrasena, activo)
      ON bibliotecarios TO g8_administrador;

-- 8. Matriz: fila g8_auditor. Solo reportes (vistas de 04_reportes.sql).
GRANT SELECT ON top_libros, lectores_que_mas_leen, morosos, avisos_mora TO g8_auditor;

-- 9. Matriz: fila g8_autenticador. Solo verifica el login.
GRANT EXECUTE ON FUNCTION cuenta_para_login(varchar) TO g8_autenticador;

-- Resumen de privilegios por rol y objeto
SELECT grantee AS rol, table_name AS objeto,
       string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privilegios
FROM   information_schema.role_table_grants
WHERE  table_schema = 'biblioteca' AND grantee LIKE 'g8_%'
GROUP BY grantee, table_name
ORDER BY grantee, table_name;
