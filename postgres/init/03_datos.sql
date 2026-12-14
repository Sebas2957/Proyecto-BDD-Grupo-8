-- Datos de prueba (datos-pruebas.sql corregido) + cuentas de prueba de los cuatro perfiles.
-- Corre después de 02_programacion.sql (usa las columnas nuevas) y antes de 05_roles.sql.
\set ON_ERROR_STOP on
SET search_path TO biblioteca;

INSERT INTO libro (isbn, nombre_libro, autor, genero) VALUES
    ('9780000000001', 'Cien años de soledad',            'Gabriel García Márquez', 'Novela'),
    ('9780000000003', 'Crónica de una muerte anunciada', 'Gabriel García Márquez', 'Novela'),
    ('9780000000004', 'Rayuela',                         'Julio Cortázar',         'Novela'),
    ('9780000000005', 'Pedro Páramo',                    'Juan Rulfo',             'Novela'),
    ('9780000000007', 'Ficciones',                       'Jorge Luis Borges',      'Cuento'),
    ('9780000000008', 'El Aleph',                        'Jorge Luis Borges',      'Cuento')  -- nadie lo ha prestado
ON CONFLICT (isbn) DO NOTHING;

-- Dos ejemplares por libro (la columna "cantidad" ya no existe: un ejemplar = una copia)
INSERT INTO ejemplar (libro_id, estado, estanteria)
SELECT l.libro_id, 'disponible', 'A1'
FROM libro l CROSS JOIN generate_series(1, 2)
ORDER BY l.libro_id;

INSERT INTO usuario (nombre, correo, telefono, direccion, contrasena, rol) VALUES
    ('Mariana Gómez',      'mariana.gomez@correo.co',      '3151400001', 'Calle 1', 'contraseña', 1),
    ('Santiago Rodríguez', 'santiago.rodriguez@correo.co', '3151000002', 'Calle 2', 'contraseña', 1),
    ('Valentina López',    'valentina.lopez@correo.co',    '3152000003', 'Calle 3', 'contraseña', 1),
    ('Juan David',         'juan.martinez@correo.co',      '3151000088', 'Calle 4', 'contraseña', 1),
    ('Camila Hernández',   'camila.hernandez@correo.co',   '3157002005', 'Calle 5', 'contraseña', 1)
ON CONFLICT (correo) DO NOTHING;

-- Préstamos con ids explícitos (el identity es BY DEFAULT); más abajo se ajusta la secuencia
INSERT INTO prestamos (prestamo_id, usuario_id, ejemplar_id, fecha_inicio, fecha_fin, estado) VALUES
    (1,  1, 1, CURRENT_DATE - 120, CURRENT_DATE - 110, 'devuelto'),
    (2,  1, 2, CURRENT_DATE - 100, CURRENT_DATE - 90,  'devuelto'),
    (3,  2, 1, CURRENT_DATE - 95,  CURRENT_DATE - 85,  'devuelto'),
    (4,  2, 3, CURRENT_DATE - 75,  CURRENT_DATE - 50,  'devuelto'),
    (5,  3, 1, CURRENT_DATE - 70,  CURRENT_DATE - 60,  'devuelto'),
    (6,  3, 4, CURRENT_DATE - 30,  NULL,               'activo'),    -- usuario 3 en mora
    (7,  4, 1, CURRENT_DATE - 20,  NULL,               'activo'),    -- usuario 4 en mora
    (8,  4, 3, CURRENT_DATE - 40,  NULL,               'vencido'),
    (9,  5, 3, CURRENT_DATE - 50,  CURRENT_DATE - 45,  'devuelto'),
    (10, 5, 5, CURRENT_DATE - 16,  NULL,               'activo')     -- usuario 5 en mora
ON CONFLICT (prestamo_id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('prestamos', 'prestamo_id'),
              (SELECT max(prestamo_id) FROM prestamos));

-- Contraseñas en texto plano → bcrypt (se puede repetir sin riesgo)
UPDATE usuario SET contrasena = crypt(contrasena, gen_salt('bf', 10))
WHERE contrasena NOT LIKE '$2%';

-- Cuentas de prueba, una por perfil. Contraseña de desarrollo: biblioteca2026
INSERT INTO usuario (nombre, correo, contrasena, rol) VALUES
    ('Lector de Prueba',        'lector@correo-ejemplo.edu.co',        crypt('biblioteca2026', gen_salt('bf', 10)), 1),
    ('Bibliotecario de Prueba', 'bibliotecario@correo-ejemplo.edu.co', crypt('biblioteca2026', gen_salt('bf', 10)), 2),
    ('Administrador de Prueba', 'admin@correo-ejemplo.edu.co',         crypt('biblioteca2026', gen_salt('bf', 10)), 3),
    ('Auditor de Prueba',       'auditor@correo-ejemplo.edu.co',       crypt('biblioteca2026', gen_salt('bf', 10)), 4)
ON CONFLICT (correo) DO NOTHING;
