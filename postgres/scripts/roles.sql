\set ON_ERROR_STOP on
SET search_path TO biblioteca;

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

CREATE OR REPLACE VIEW lectores AS
SELECT usuario_id, nombre, correo, telefono, direccion, contrasena, rol, activo
FROM usuario WHERE rol = 1 WITH CHECK OPTION;

CREATE OR REPLACE VIEW bibliotecarios AS
SELECT usuario_id, nombre, correo, telefono, direccion, contrasena, rol, activo
FROM usuario WHERE rol = 2 WITH CHECK OPTION;

ALTER VIEW lectores       ALTER COLUMN rol SET DEFAULT 1;
ALTER VIEW bibliotecarios ALTER COLUMN rol SET DEFAULT 2;

CREATE OR REPLACE VIEW top_libros AS
SELECT l.nombre_libro AS titulo, count(p.prestamo_id) AS total_prestamos
FROM libro l
LEFT JOIN ejemplar e  ON e.libro_id = l.libro_id
LEFT JOIN prestamos p ON p.ejemplar_id = e.ejemplar_id
GROUP BY l.libro_id, l.nombre_libro
ORDER BY total_prestamos DESC
FETCH FIRST 20 ROWS WITH TIES;

CREATE ROLE g8_lector        LOGIN PASSWORD 'lector2026';
CREATE ROLE g8_bibliotecario LOGIN PASSWORD 'bibliotecario2026';
CREATE ROLE g8_administrador LOGIN PASSWORD 'admin2026';
CREATE ROLE g8_auditor       LOGIN PASSWORD 'auditor2026';
CREATE ROLE g8_autenticador  LOGIN PASSWORD 'login2026';

GRANT USAGE ON SCHEMA biblioteca
    TO g8_lector, g8_bibliotecario, g8_administrador, g8_auditor, g8_autenticador;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA biblioteca FROM PUBLIC;

ALTER PROCEDURE registrar_prestamo(integer, integer)      -- AJUSTAR si tiene INOUT p_id
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER PROCEDURE registrar_devolucion(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION prestamos_de(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION cuenta_para_login(varchar)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;

GRANT SELECT ON catalogo TO g8_lector;
GRANT EXECUTE ON FUNCTION prestamos_de(integer) TO g8_lector;

GRANT SELECT, INSERT, UPDATE ON libro, ejemplar TO g8_bibliotecario;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA biblioteca TO g8_bibliotecario;  -- solo si usan serial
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

GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo)
      ON usuario TO g8_administrador;
GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo),
      INSERT (nombre, correo, telefono, direccion, contrasena),
      UPDATE (nombre, correo, telefono, direccion, contrasena, activo)
      ON bibliotecarios TO g8_administrador;

GRANT SELECT ON top_libros, lectores_que_mas_leen, morosos, avisos_mora TO g8_auditor;

GRANT EXECUTE ON FUNCTION cuenta_para_login(varchar) TO g8_autenticador;

SELECT grantee AS rol, table_name AS objeto,
       string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privilegios
FROM   information_schema.role_table_grants
WHERE  table_schema = 'biblioteca' AND grantee LIKE 'g8_%'
GROUP BY grantee, table_name
ORDER BY grantee, table_name;
