-- Los cuatro reportes del Hito 2 como vistas. Así el auditor los lee sin tener acceso a las tablas.
\set ON_ERROR_STOP on
SET search_path TO biblioteca;

-- Los 20 libros más prestados
CREATE OR REPLACE VIEW top_libros AS
SELECT l.nombre_libro AS titulo, count(p.prestamo_id) AS total_prestamos
FROM libro l
LEFT JOIN ejemplar  e ON e.libro_id    = l.libro_id
LEFT JOIN prestamos p ON p.ejemplar_id = e.ejemplar_id
GROUP BY l.libro_id, l.nombre_libro
ORDER BY total_prestamos DESC
FETCH FIRST 20 ROWS WITH TIES;

-- El usuario que más lee (los empates salen todos)
CREATE OR REPLACE VIEW lectores_que_mas_leen AS
WITH leidos AS (
    SELECT usuario_id, count(*) AS devueltos
    FROM   prestamos
    WHERE  fecha_fin IS NOT NULL
    GROUP BY usuario_id)
SELECT u.nombre, u.correo, x.devueltos
FROM   leidos x
JOIN   usuario u ON u.usuario_id = x.usuario_id
WHERE  x.devueltos = (SELECT max(devueltos) FROM leidos)
ORDER BY u.nombre;

-- Lectores en mora
CREATE OR REPLACE VIEW morosos AS
SELECT u.usuario_id, u.nombre, u.correo
FROM   usuario u
WHERE  EXISTS (SELECT 1 FROM prestamos p
               WHERE p.usuario_id = u.usuario_id
                 AND p.fecha_fin IS NULL
                 AND p.fecha_inicio + 14 < CURRENT_DATE)
ORDER BY u.nombre;

-- Avisos de mora: un renglón por préstamo vencido, con los datos de contacto
CREATE OR REPLACE VIEW avisos_mora AS
WITH abiertos AS (
    SELECT prestamo_id, usuario_id, ejemplar_id, fecha_inicio + 14 AS fecha_esperada
    FROM   prestamos
    WHERE  fecha_fin IS NULL)
SELECT u.nombre, u.correo, u.telefono,
       l.nombre_libro AS titulo,
       a.fecha_esperada,
       CURRENT_DATE - a.fecha_esperada AS dias_mora
FROM   abiertos a
JOIN   usuario  u ON u.usuario_id  = a.usuario_id
JOIN   ejemplar e ON e.ejemplar_id = a.ejemplar_id
JOIN   libro    l ON l.libro_id    = e.libro_id
WHERE  a.fecha_esperada < CURRENT_DATE
ORDER BY dias_mora DESC;
