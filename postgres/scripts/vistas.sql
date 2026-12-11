SET search_path TO biblioteca;

-- Columna para baja lógica (inactivar en vez de borrar)
ALTER TABLE libro   ADD COLUMN activo boolean NOT NULL DEFAULT true;
ALTER TABLE usuario ADD COLUMN activo boolean NOT NULL DEFAULT true;

-- Usuarios de ejemplo para los perfiles que faltaban (clave: biblioteca2026)
INSERT INTO usuario (nombre, correo, telefono, direccion, contrasena, rol) VALUES
    ('Marta Bibliotecaria', 'marta@biblioteca.co', '3001111111', 'Sede Central', '$2b$10$oln5Mx5EapCZh5zPj663gelRihdpu/JZho74RG0ulGnk7kP.cYtEO', 2),
    ('Jorge Administrador', 'jorge@biblioteca.co', '3002222222', 'Sede Central', '$2b$10$oln5Mx5EapCZh5zPj663gelRihdpu/JZho74RG0ulGnk7kP.cYtEO', 3),
    ('Lucia Auditora',      'lucia@biblioteca.co', '3003333333', 'Sede Central', '$2b$10$oln5Mx5EapCZh5zPj663gelRihdpu/JZho74RG0ulGnk7kP.cYtEO', 4);

-- Vista del catálogo público (solo libros activos y conteo de disponibles)
CREATE VIEW catalogo AS
SELECT l.libro_id,
       l.isbn,
       l.nombre_libro AS titulo,
       l.autor,
       l.genero,
       count(e.ejemplar_id) AS ejemplares_totales,
       count(e.ejemplar_id) FILTER (WHERE e.estado = 'disponible') AS disponibles
FROM   libro l
LEFT JOIN ejemplar e ON e.libro_id = l.libro_id
WHERE  l.activo = true
GROUP BY l.libro_id, l.isbn, l.nombre_libro, l.autor, l.genero;

-- Los cuatro reportes del Hito 2 como vistas para el Auditor
CREATE VIEW top_libros AS
SELECT l.nombre_libro AS titulo,
       count(p.prestamo_id) AS total_prestamos
FROM   libro l
LEFT JOIN ejemplar  e ON e.libro_id    = l.libro_id
LEFT JOIN prestamos p ON p.ejemplar_id = e.ejemplar_id
GROUP BY l.libro_id, l.nombre_libro
ORDER BY total_prestamos DESC
FETCH FIRST 3 ROWS WITH TIES;

CREATE VIEW lectores_que_mas_leen AS
WITH leidos AS (
    SELECT usuario_id, count(*) AS devueltos
    FROM   prestamos
    WHERE  fecha_fin IS NOT NULL
    GROUP BY usuario_id
)
SELECT u.nombre, u.correo, x.devueltos
FROM   leidos x
JOIN   usuario u ON u.usuario_id = x.usuario_id
WHERE  x.devueltos = (SELECT max(devueltos) FROM leidos)
ORDER BY u.nombre;

CREATE VIEW morosos AS
SELECT u.usuario_id, u.nombre, u.correo
FROM   usuario u
WHERE  EXISTS (
    SELECT 1
    FROM   prestamos p
    WHERE  p.usuario_id = u.usuario_id
      AND  p.fecha_fin IS NULL
      AND  p.fecha_inicio + 14 < CURRENT_DATE
)
ORDER BY u.nombre;

CREATE VIEW avisos_mora AS
WITH abiertos AS (
    SELECT prestamo_id, usuario_id, ejemplar_id,
           fecha_inicio + 14 AS fecha_esperada
    FROM   prestamos p
    WHERE  fecha_fin IS NULL
)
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

-- Funciones para consultar historial propio y datos de login
CREATE FUNCTION prestamos_de(p_usuario_id integer)
RETURNS TABLE (
    prestamo_id  integer,
    titulo       varchar,
    fecha_inicio date,
    fecha_fin    date,
    estado       varchar,
    en_mora      boolean
)
LANGUAGE sql STABLE
AS $$
    SELECT p.prestamo_id,
           l.nombre_libro,
           p.fecha_inicio,
           p.fecha_fin,
           p.estado,
           (p.fecha_fin IS NULL AND CURRENT_DATE - p.fecha_inicio > 14)
    FROM   prestamos p
    JOIN   ejemplar  e ON e.ejemplar_id = p.ejemplar_id
    JOIN   libro     l ON l.libro_id    = e.libro_id
    WHERE  p.usuario_id = p_usuario_id
    ORDER BY p.fecha_inicio DESC;
$$;

CREATE FUNCTION cuenta_para_login(p_correo varchar)
RETURNS TABLE (
    usuario_id integer,
    nombre     varchar,
    hash       varchar,
    perfil     varchar
)
LANGUAGE sql STABLE
AS $$
    SELECT u.usuario_id,
           u.nombre,
           u.contrasena,
           r.nombre_rol
    FROM   usuario u
    JOIN   rol     r ON r.rol_id = u.rol
    WHERE  u.correo = p_correo
      AND  u.activo = true;
$$;