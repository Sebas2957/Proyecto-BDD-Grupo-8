SET search_path TO biblioteca;

-- Borra los roles si ya existen
DO $$
DECLARE
    r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['lector', 'bibliotecario', 'administrador',
                             'auditor', 'autenticador']
    LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('DROP OWNED BY %I', r);
            EXECUTE format('DROP ROLE %I', r);
        END IF;
    END LOOP;
END;
$$;

-- Crea los 5 roles con LOGIN (contraseña)
CREATE ROLE lector        LOGIN PASSWORD 'lector2026';
CREATE ROLE bibliotecario LOGIN PASSWORD 'bibliotecario2026';
CREATE ROLE administrador LOGIN PASSWORD 'admin2026';
CREATE ROLE auditor       LOGIN PASSWORD 'auditor2026';
CREATE ROLE autenticador  LOGIN PASSWORD 'login2026';

-- Da acceso al esquema y quita ejecución a funciones y procedimientos
GRANT USAGE ON SCHEMA biblioteca
    TO lector, bibliotecario, administrador, auditor, autenticador;

REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA biblioteca FROM PUBLIC;

-- SECURITY DEFINER: procedimientos y funciones corren con permisos de dueño (curso)
ALTER PROCEDURE registrar_prestamo(integer, integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER PROCEDURE registrar_devolucion(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION  prestamos_de(integer)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;
ALTER FUNCTION  cuenta_para_login(varchar)
    SECURITY DEFINER SET search_path = biblioteca, pg_temp;

--  Permisos por perfil
-- Lector: ve el catálogo y su propio historial
GRANT SELECT ON catalogo TO lector;
GRANT EXECUTE ON FUNCTION prestamos_de(integer) TO lector;

-- Bibliotecario: gestiona libros, ejemplares y lectores (sin DELETE) y ejecuta préstamos/devoluciones
GRANT SELECT, INSERT, UPDATE ON libro, ejemplar, usuario TO bibliotecario;
GRANT SELECT ON prestamos, catalogo TO bibliotecario;
GRANT EXECUTE ON PROCEDURE registrar_prestamo(integer, integer),
                           registrar_devolucion(integer) TO bibliotecario;
GRANT EXECUTE ON FUNCTION prestamos_de(integer),
                          usuario_en_mora(integer),
                          prestamos_activos_usuario(integer) TO bibliotecario;

-- Administrador: gestiona cuentas sin poder leer la columna "contrasena"
GRANT SELECT (usuario_id, nombre, correo, telefono, direccion, rol, activo) ON usuario TO administrador;
GRANT INSERT (nombre, correo, telefono, direccion, contrasena, rol, activo) ON usuario TO administrador;
GRANT UPDATE (contrasena, activo, rol) ON usuario TO administrador;
GRANT SELECT ON rol TO administrador;

-- Auditor: solo consulta las 4 vistas de reportes
GRANT SELECT ON top_libros, lectores_que_mas_leen, morosos, avisos_mora TO auditor;

-- Autenticador: solo ejecuta la función de login
GRANT EXECUTE ON FUNCTION cuenta_para_login(varchar) TO autenticador;