--
-- PostgreSQL database dump
--

\restrict 0NtaV2387UJ1XKLGhpkw7RdmhKxC5QcDnZGzThUjehNuVQeZ73RqrTcx2AgLcvT

-- Dumped from database version 16.15 (Debian 16.15-1.pgdg13+2)
-- Dumped by pg_dump version 16.15 (Debian 16.15-1.pgdg13+2)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: biblioteca; Type: SCHEMA; Schema: -; Owner: curso
--

CREATE SCHEMA biblioteca;


ALTER SCHEMA biblioteca OWNER TO curso;

--
-- Name: cuenta_para_login(character varying); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.cuenta_para_login(p_correo character varying) RETURNS TABLE(usuario_id integer, nombre character varying, hash character varying, perfil character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'biblioteca', 'pg_temp'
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


ALTER FUNCTION biblioteca.cuenta_para_login(p_correo character varying) OWNER TO curso;

--
-- Name: prestamos_activos_usuario(integer); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.prestamos_activos_usuario(p_usuario_id integer) RETURNS bigint
    LANGUAGE sql STABLE
    AS $$
    SELECT count(*)
    FROM   prestamos
    WHERE  usuario_id = p_usuario_id
      AND  estado IN ('activo', 'vencido');
$$;


ALTER FUNCTION biblioteca.prestamos_activos_usuario(p_usuario_id integer) OWNER TO curso;

--
-- Name: prestamos_de(integer); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.prestamos_de(p_usuario_id integer) RETURNS TABLE(prestamo_id integer, titulo character varying, fecha_inicio date, fecha_fin date, estado character varying, en_mora boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'biblioteca', 'pg_temp'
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


ALTER FUNCTION biblioteca.prestamos_de(p_usuario_id integer) OWNER TO curso;

--
-- Name: registrar_devolucion(integer); Type: PROCEDURE; Schema: biblioteca; Owner: curso
--

CREATE PROCEDURE biblioteca.registrar_devolucion(IN p_prestamo_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'biblioteca', 'pg_temp'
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


ALTER PROCEDURE biblioteca.registrar_devolucion(IN p_prestamo_id integer) OWNER TO curso;

--
-- Name: registrar_prestamo(integer, integer); Type: PROCEDURE; Schema: biblioteca; Owner: curso
--

CREATE PROCEDURE biblioteca.registrar_prestamo(IN p_usuario_id integer, IN p_ejemplar_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'biblioteca', 'pg_temp'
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


ALTER PROCEDURE biblioteca.registrar_prestamo(IN p_usuario_id integer, IN p_ejemplar_id integer) OWNER TO curso;

--
-- Name: sincronizar_estado_ejemplar_fn(); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.sincronizar_estado_ejemplar_fn() RETURNS trigger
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


ALTER FUNCTION biblioteca.sincronizar_estado_ejemplar_fn() OWNER TO curso;

--
-- Name: usuario_en_mora(integer); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.usuario_en_mora(p_usuario_id integer) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
    SELECT count(*) > 0
    FROM   prestamos
    WHERE  usuario_id = p_usuario_id
      AND  (estado = 'vencido' OR (estado = 'activo' AND CURRENT_DATE - fecha_inicio > 14));
$$;


ALTER FUNCTION biblioteca.usuario_en_mora(p_usuario_id integer) OWNER TO curso;

--
-- Name: validar_prestamo_fn(); Type: FUNCTION; Schema: biblioteca; Owner: curso
--

CREATE FUNCTION biblioteca.validar_prestamo_fn() RETURNS trigger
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


ALTER FUNCTION biblioteca.validar_prestamo_fn() OWNER TO curso;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ejemplar; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.ejemplar (
    ejemplar_id integer NOT NULL,
    libro_id integer NOT NULL,
    estado character varying NOT NULL,
    estanteria character varying(20)
);


ALTER TABLE biblioteca.ejemplar OWNER TO curso;

--
-- Name: libro; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.libro (
    libro_id integer NOT NULL,
    isbn character varying(13) NOT NULL,
    nombre_libro character varying NOT NULL,
    autor character varying,
    genero character varying,
    activo boolean DEFAULT true NOT NULL
);


ALTER TABLE biblioteca.libro OWNER TO curso;

--
-- Name: prestamos; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.prestamos (
    prestamo_id integer NOT NULL,
    usuario_id integer NOT NULL,
    ejemplar_id integer NOT NULL,
    fecha_inicio date NOT NULL,
    fecha_fin date,
    estado character varying NOT NULL,
    CONSTRAINT prestamos_check CHECK ((fecha_fin >= fecha_inicio)),
    CONSTRAINT prestamos_estado_check CHECK (((estado)::text = ANY ((ARRAY['activo'::character varying, 'devuelto'::character varying, 'vencido'::character varying])::text[])))
);


ALTER TABLE biblioteca.prestamos OWNER TO curso;

--
-- Name: usuario; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.usuario (
    usuario_id integer NOT NULL,
    nombre character varying NOT NULL,
    correo character varying NOT NULL,
    telefono character varying(15),
    direccion character varying,
    contrasena character varying NOT NULL,
    rol integer NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


ALTER TABLE biblioteca.usuario OWNER TO curso;

--
-- Name: avisos_mora; Type: VIEW; Schema: biblioteca; Owner: curso
--

CREATE VIEW biblioteca.avisos_mora AS
 WITH abiertos AS (
         SELECT p.prestamo_id,
            p.usuario_id,
            p.ejemplar_id,
            (p.fecha_inicio + 14) AS fecha_esperada
           FROM biblioteca.prestamos p
          WHERE (p.fecha_fin IS NULL)
        )
 SELECT u.nombre,
    u.correo,
    u.telefono,
    l.nombre_libro AS titulo,
    a.fecha_esperada,
    (CURRENT_DATE - a.fecha_esperada) AS dias_mora
   FROM (((abiertos a
     JOIN biblioteca.usuario u ON ((u.usuario_id = a.usuario_id)))
     JOIN biblioteca.ejemplar e ON ((e.ejemplar_id = a.ejemplar_id)))
     JOIN biblioteca.libro l ON ((l.libro_id = e.libro_id)))
  WHERE (a.fecha_esperada < CURRENT_DATE)
  ORDER BY (CURRENT_DATE - a.fecha_esperada) DESC;


ALTER VIEW biblioteca.avisos_mora OWNER TO curso;

--
-- Name: catalogo; Type: VIEW; Schema: biblioteca; Owner: curso
--

CREATE VIEW biblioteca.catalogo AS
 SELECT l.libro_id,
    l.isbn,
    l.nombre_libro AS titulo,
    l.autor,
    l.genero,
    count(e.ejemplar_id) AS ejemplares_totales,
    count(e.ejemplar_id) FILTER (WHERE ((e.estado)::text = 'disponible'::text)) AS disponibles
   FROM (biblioteca.libro l
     LEFT JOIN biblioteca.ejemplar e ON ((e.libro_id = l.libro_id)))
  WHERE (l.activo = true)
  GROUP BY l.libro_id, l.isbn, l.nombre_libro, l.autor, l.genero;


ALTER VIEW biblioteca.catalogo OWNER TO curso;

--
-- Name: ejemplar_ejemplar_id_seq; Type: SEQUENCE; Schema: biblioteca; Owner: curso
--

ALTER TABLE biblioteca.ejemplar ALTER COLUMN ejemplar_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME biblioteca.ejemplar_ejemplar_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: lectores_que_mas_leen; Type: VIEW; Schema: biblioteca; Owner: curso
--

CREATE VIEW biblioteca.lectores_que_mas_leen AS
 WITH leidos AS (
         SELECT prestamos.usuario_id,
            count(*) AS devueltos
           FROM biblioteca.prestamos
          WHERE (prestamos.fecha_fin IS NOT NULL)
          GROUP BY prestamos.usuario_id
        )
 SELECT u.nombre,
    u.correo,
    x.devueltos
   FROM (leidos x
     JOIN biblioteca.usuario u ON ((u.usuario_id = x.usuario_id)))
  WHERE (x.devueltos = ( SELECT max(leidos.devueltos) AS max
           FROM leidos))
  ORDER BY u.nombre;


ALTER VIEW biblioteca.lectores_que_mas_leen OWNER TO curso;

--
-- Name: libro_libro_id_seq; Type: SEQUENCE; Schema: biblioteca; Owner: curso
--

ALTER TABLE biblioteca.libro ALTER COLUMN libro_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME biblioteca.libro_libro_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: morosos; Type: VIEW; Schema: biblioteca; Owner: curso
--

CREATE VIEW biblioteca.morosos AS
 SELECT usuario_id,
    nombre,
    correo
   FROM biblioteca.usuario u
  WHERE (EXISTS ( SELECT 1
           FROM biblioteca.prestamos p
          WHERE ((p.usuario_id = u.usuario_id) AND (p.fecha_fin IS NULL) AND ((p.fecha_inicio + 14) < CURRENT_DATE))))
  ORDER BY nombre;


ALTER VIEW biblioteca.morosos OWNER TO curso;

--
-- Name: rechazo_carga; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.rechazo_carga (
    id_rechazo integer NOT NULL,
    fecha_carga timestamp without time zone DEFAULT now() NOT NULL,
    archivo text NOT NULL,
    linea integer NOT NULL,
    contenido text,
    motivo text NOT NULL
);


ALTER TABLE biblioteca.rechazo_carga OWNER TO curso;

--
-- Name: rechazo_carga_id_rechazo_seq; Type: SEQUENCE; Schema: biblioteca; Owner: curso
--

ALTER TABLE biblioteca.rechazo_carga ALTER COLUMN id_rechazo ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME biblioteca.rechazo_carga_id_rechazo_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: rol; Type: TABLE; Schema: biblioteca; Owner: curso
--

CREATE TABLE biblioteca.rol (
    rol_id integer NOT NULL,
    nombre_rol character varying,
    privilegio character varying
);


ALTER TABLE biblioteca.rol OWNER TO curso;

--
-- Name: top_libros; Type: VIEW; Schema: biblioteca; Owner: curso
--

CREATE VIEW biblioteca.top_libros AS
 SELECT l.nombre_libro AS titulo,
    count(p.prestamo_id) AS total_prestamos
   FROM ((biblioteca.libro l
     LEFT JOIN biblioteca.ejemplar e ON ((e.libro_id = l.libro_id)))
     LEFT JOIN biblioteca.prestamos p ON ((p.ejemplar_id = e.ejemplar_id)))
  GROUP BY l.libro_id, l.nombre_libro
  ORDER BY (count(p.prestamo_id)) DESC
 FETCH FIRST (3) ROWS WITH TIES;


ALTER VIEW biblioteca.top_libros OWNER TO curso;

--
-- Name: usuario_usuario_id_seq; Type: SEQUENCE; Schema: biblioteca; Owner: curso
--

ALTER TABLE biblioteca.usuario ALTER COLUMN usuario_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME biblioteca.usuario_usuario_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: ejemplar ejemplar_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.ejemplar
    ADD CONSTRAINT ejemplar_pkey PRIMARY KEY (ejemplar_id);


--
-- Name: libro libro_isbn_key; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.libro
    ADD CONSTRAINT libro_isbn_key UNIQUE (isbn);


--
-- Name: libro libro_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.libro
    ADD CONSTRAINT libro_pkey PRIMARY KEY (libro_id);


--
-- Name: prestamos prestamos_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.prestamos
    ADD CONSTRAINT prestamos_pkey PRIMARY KEY (prestamo_id);


--
-- Name: rechazo_carga rechazo_carga_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.rechazo_carga
    ADD CONSTRAINT rechazo_carga_pkey PRIMARY KEY (id_rechazo);


--
-- Name: rol rol_nombre_rol_key; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.rol
    ADD CONSTRAINT rol_nombre_rol_key UNIQUE (nombre_rol);


--
-- Name: rol rol_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.rol
    ADD CONSTRAINT rol_pkey PRIMARY KEY (rol_id);


--
-- Name: usuario usuario_correo_key; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.usuario
    ADD CONSTRAINT usuario_correo_key UNIQUE (correo);


--
-- Name: usuario usuario_pkey; Type: CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.usuario
    ADD CONSTRAINT usuario_pkey PRIMARY KEY (usuario_id);


--
-- Name: idx_ejemplar_libro; Type: INDEX; Schema: biblioteca; Owner: curso
--

CREATE INDEX idx_ejemplar_libro ON biblioteca.ejemplar USING btree (libro_id);


--
-- Name: idx_prestamos_activos; Type: INDEX; Schema: biblioteca; Owner: curso
--

CREATE INDEX idx_prestamos_activos ON biblioteca.prestamos USING btree (ejemplar_id) WHERE (fecha_fin IS NULL);


--
-- Name: prestamos trg_prestamo_estado_ejemplar; Type: TRIGGER; Schema: biblioteca; Owner: curso
--

CREATE TRIGGER trg_prestamo_estado_ejemplar AFTER INSERT OR UPDATE OF estado ON biblioteca.prestamos FOR EACH ROW EXECUTE FUNCTION biblioteca.sincronizar_estado_ejemplar_fn();


--
-- Name: prestamos trg_prestamo_validar; Type: TRIGGER; Schema: biblioteca; Owner: curso
--

CREATE TRIGGER trg_prestamo_validar BEFORE INSERT ON biblioteca.prestamos FOR EACH ROW EXECUTE FUNCTION biblioteca.validar_prestamo_fn();


--
-- Name: ejemplar ejemplar_libro_id_fkey; Type: FK CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.ejemplar
    ADD CONSTRAINT ejemplar_libro_id_fkey FOREIGN KEY (libro_id) REFERENCES biblioteca.libro(libro_id) DEFERRABLE;


--
-- Name: prestamos prestamos_ejemplar_id_fkey; Type: FK CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.prestamos
    ADD CONSTRAINT prestamos_ejemplar_id_fkey FOREIGN KEY (ejemplar_id) REFERENCES biblioteca.ejemplar(ejemplar_id) DEFERRABLE;


--
-- Name: prestamos prestamos_usuario_id_fkey; Type: FK CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.prestamos
    ADD CONSTRAINT prestamos_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES biblioteca.usuario(usuario_id) DEFERRABLE;


--
-- Name: usuario usuario_rol_fkey; Type: FK CONSTRAINT; Schema: biblioteca; Owner: curso
--

ALTER TABLE ONLY biblioteca.usuario
    ADD CONSTRAINT usuario_rol_fkey FOREIGN KEY (rol) REFERENCES biblioteca.rol(rol_id) DEFERRABLE;


--
-- Name: SCHEMA biblioteca; Type: ACL; Schema: -; Owner: curso
--

GRANT USAGE ON SCHEMA biblioteca TO lector;
GRANT USAGE ON SCHEMA biblioteca TO bibliotecario;
GRANT USAGE ON SCHEMA biblioteca TO administrador;
GRANT USAGE ON SCHEMA biblioteca TO auditor;
GRANT USAGE ON SCHEMA biblioteca TO autenticador;


--
-- Name: FUNCTION cuenta_para_login(p_correo character varying); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.cuenta_para_login(p_correo character varying) FROM PUBLIC;
GRANT ALL ON FUNCTION biblioteca.cuenta_para_login(p_correo character varying) TO autenticador;


--
-- Name: FUNCTION prestamos_activos_usuario(p_usuario_id integer); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.prestamos_activos_usuario(p_usuario_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION biblioteca.prestamos_activos_usuario(p_usuario_id integer) TO bibliotecario;


--
-- Name: FUNCTION prestamos_de(p_usuario_id integer); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.prestamos_de(p_usuario_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION biblioteca.prestamos_de(p_usuario_id integer) TO lector;
GRANT ALL ON FUNCTION biblioteca.prestamos_de(p_usuario_id integer) TO bibliotecario;


--
-- Name: PROCEDURE registrar_devolucion(IN p_prestamo_id integer); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON PROCEDURE biblioteca.registrar_devolucion(IN p_prestamo_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE biblioteca.registrar_devolucion(IN p_prestamo_id integer) TO bibliotecario;


--
-- Name: PROCEDURE registrar_prestamo(IN p_usuario_id integer, IN p_ejemplar_id integer); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON PROCEDURE biblioteca.registrar_prestamo(IN p_usuario_id integer, IN p_ejemplar_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE biblioteca.registrar_prestamo(IN p_usuario_id integer, IN p_ejemplar_id integer) TO bibliotecario;


--
-- Name: FUNCTION sincronizar_estado_ejemplar_fn(); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.sincronizar_estado_ejemplar_fn() FROM PUBLIC;


--
-- Name: FUNCTION usuario_en_mora(p_usuario_id integer); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.usuario_en_mora(p_usuario_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION biblioteca.usuario_en_mora(p_usuario_id integer) TO bibliotecario;


--
-- Name: FUNCTION validar_prestamo_fn(); Type: ACL; Schema: biblioteca; Owner: curso
--

REVOKE ALL ON FUNCTION biblioteca.validar_prestamo_fn() FROM PUBLIC;


--
-- Name: TABLE ejemplar; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT,INSERT,UPDATE ON TABLE biblioteca.ejemplar TO bibliotecario;


--
-- Name: TABLE libro; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT,INSERT,UPDATE ON TABLE biblioteca.libro TO bibliotecario;


--
-- Name: TABLE prestamos; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.prestamos TO bibliotecario;


--
-- Name: TABLE usuario; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT,INSERT,UPDATE ON TABLE biblioteca.usuario TO bibliotecario;


--
-- Name: COLUMN usuario.usuario_id; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(usuario_id) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.nombre; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(nombre),INSERT(nombre) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.correo; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(correo),INSERT(correo) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.telefono; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(telefono),INSERT(telefono) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.direccion; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(direccion),INSERT(direccion) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.contrasena; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT INSERT(contrasena),UPDATE(contrasena) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.rol; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(rol),INSERT(rol),UPDATE(rol) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: COLUMN usuario.activo; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT(activo),INSERT(activo),UPDATE(activo) ON TABLE biblioteca.usuario TO administrador;


--
-- Name: TABLE avisos_mora; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.avisos_mora TO auditor;


--
-- Name: TABLE catalogo; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.catalogo TO lector;
GRANT SELECT ON TABLE biblioteca.catalogo TO bibliotecario;


--
-- Name: TABLE lectores_que_mas_leen; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.lectores_que_mas_leen TO auditor;


--
-- Name: TABLE morosos; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.morosos TO auditor;


--
-- Name: TABLE rol; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.rol TO administrador;


--
-- Name: TABLE top_libros; Type: ACL; Schema: biblioteca; Owner: curso
--

GRANT SELECT ON TABLE biblioteca.top_libros TO auditor;


--
-- PostgreSQL database dump complete
--

\unrestrict 0NtaV2387UJ1XKLGhpkw7RdmhKxC5QcDnZGzThUjehNuVQeZ73RqrTcx2AgLcvT

