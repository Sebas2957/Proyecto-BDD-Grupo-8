SET search_path TO biblioteca;

-- Préstamo 'activo' cuya fecha_inicio superó los 14 días.
CREATE OR REPLACE FUNCTION usuario_en_mora(p_usuario_id integer)
RETURNS boolean
LANGUAGE sql STABLE
AS $$
    SELECT count(*) > 0
    FROM   prestamos
    WHERE  usuario_id = p_usuario_id
      AND  (estado = 'vencido' OR (estado = 'activo' AND CURRENT_DATE - fecha_inicio > 14));
$$;

-- Préstamos abiertos ('activo' o 'vencido') tiene un usuario.
CREATE OR REPLACE FUNCTION prestamos_activos_usuario(p_usuario_id integer)
RETURNS bigint
LANGUAGE sql STABLE
AS $$
    SELECT count(*)
    FROM   prestamos
    WHERE  usuario_id = p_usuario_id
      AND  estado IN ('activo', 'vencido');
$$;


-- Impide prestar ejemplares no disponibles o prestar a usuarios que están en mora.

CREATE OR REPLACE FUNCTION validar_prestamo_fn()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado_ejemplar varchar;
BEGIN
    IF NEW.estado = 'activo' THEN
        SELECT estado INTO v_estado_ejemplar
        FROM   ejemplar
        WHERE  ejemplar_id = NEW.ejemplar_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'El ejemplar % no existe.', NEW.ejemplar_id;
        END IF;

        IF v_estado_ejemplar <> 'disponible' THEN
            RAISE EXCEPTION 'El ejemplar % no está disponible (estado actual: %).',
                NEW.ejemplar_id, v_estado_ejemplar;
        END IF;

        IF usuario_en_mora(NEW.usuario_id) THEN
            RAISE EXCEPTION 'El usuario % está en mora y no puede pedir préstamos.',
                NEW.usuario_id;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prestamo_validar ON prestamos;
CREATE TRIGGER trg_prestamo_validar
BEFORE INSERT ON prestamos
FOR EACH ROW
EXECUTE FUNCTION validar_prestamo_fn();

-- Actualiza automáticamente el estado del ejemplar ('prestado' al abrir préstamo y 'disponible' al devolverlo).

CREATE OR REPLACE FUNCTION sincronizar_estado_ejemplar_fn()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.estado IN ('activo', 'vencido') THEN
        UPDATE ejemplar
        SET    estado = 'prestado'
        WHERE  ejemplar_id = NEW.ejemplar_id;

    ELSIF TG_OP = 'UPDATE' AND NEW.estado = 'devuelto' AND OLD.estado <> 'devuelto' THEN
        UPDATE ejemplar
        SET    estado = 'disponible'
        WHERE  ejemplar_id = NEW.ejemplar_id;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prestamo_estado_ejemplar ON prestamos;
CREATE TRIGGER trg_prestamo_estado_ejemplar
AFTER INSERT OR UPDATE OF estado ON prestamos
FOR EACH ROW
EXECUTE FUNCTION sincronizar_estado_ejemplar_fn();

-- Verifica existencia del usuario y el límite de 3 libros, e inserta el préstamo (el trigger BEFORE valida mora y disponibilidad).

CREATE OR REPLACE PROCEDURE registrar_prestamo(
    p_usuario_id  integer,
    p_ejemplar_id integer
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_nuevo_id integer;

BEGIN
    -- Validación que el usuario exista
    IF NOT EXISTS (SELECT 1 FROM usuario WHERE usuario_id = p_usuario_id) THEN
        RAISE EXCEPTION 'El usuario % no existe.', p_usuario_id;
    END IF;

    -- Validación máximo 3 préstamos abiertos (reutiliza función del Paso 1)
    IF prestamos_activos_usuario(p_usuario_id) >= 3 THEN
        RAISE EXCEPTION 'El usuario % ya alcanzó el máximo de 3 préstamos activos.', p_usuario_id;
    END IF;

    -- Generar siguiente ID e insertar (aquí se disparan los triggers BEFORE y AFTER)

    SELECT COALESCE(MAX(prestamo_id), 0) + 1 INTO v_nuevo_id FROM prestamos;

    INSERT INTO prestamos (prestamo_id, usuario_id, ejemplar_id, fecha_inicio, fecha_fin, estado)
    VALUES (v_nuevo_id, p_usuario_id, p_ejemplar_id, CURRENT_DATE, NULL, 'activo');

    RAISE NOTICE 'Préstamo % registrado para el usuario %.', v_nuevo_id, p_usuario_id;
END;
$$;

-- Registrar devolución: cierra el préstamo 

CREATE OR REPLACE PROCEDURE registrar_devolucion(
    p_prestamo_id integer
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado varchar;

BEGIN
    SELECT estado INTO v_estado
    FROM   prestamos
    WHERE  prestamo_id = p_prestamo_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El préstamo % no existe.', p_prestamo_id;
    END IF;

    IF v_estado = 'devuelto' THEN
        RAISE EXCEPTION 'El préstamo % ya había sido devuelto.', p_prestamo_id;
    END IF;

    UPDATE prestamos
    SET    estado = 'devuelto',
           fecha_fin = CURRENT_DATE
    WHERE  prestamo_id = p_prestamo_id;

    RAISE NOTICE 'Devolución registrada para el préstamo %.', p_prestamo_id;
END;
$$;
