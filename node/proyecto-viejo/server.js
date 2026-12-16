const express = require('express');
const { Pool } = require('pg');
const path = require('path');

const app = express();
app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

// new Pool() toma PGHOST, PGUSER, etc. de las variables del contenedor.
// search_path apunta al esquema biblioteca (ahí también vive pgcrypto).
const pool = new Pool({ options: '-c search_path=biblioteca' });

const wrap = (fn) => (req, res) =>
  fn(req, res).catch((e) => {
    console.error(e);
    res.status(e.status || 500).json({ error: e.message });
  });

const fail = (status, message) => Object.assign(new Error(message), { status });

// ---------- Portadas ----------
// La columna portada_url se crea sola al arrancar (no hace falta tocar el esquema).
// NULL = pendiente de buscar, '' = se buscó y no se encontró, otro valor = URL de la portada.
async function migrar() {
  await pool.query('ALTER TABLE libro ADD COLUMN IF NOT EXISTS portada_url text');
}

const https = (u) => (u ? u.replace(/^http:\/\//, 'https://') : null);

function portadaDeGoogle(json) {
  const links = json?.items?.[0]?.volumeInfo?.imageLinks;
  const u = links?.thumbnail || links?.smallThumbnail;
  return u ? https(u).replace('&edge=curl', '') : null;
}
function portadaDeOpenLibrary(json) {
  const id = json?.docs?.find((d) => d.cover_i)?.cover_i;
  return id ? `https://covers.openlibrary.org/b/id/${id}-M.jpg` : null;
}

async function pedirJson(url) {
  const r = await fetch(url, { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(8000) });
  if (r.status === 429) throw Object.assign(new Error('límite de consultas'), { limite: true });
  if (!r.ok) throw new Error('HTTP ' + r.status);
  return r.json();
}

// Si Google nos frena (429) lo saltamos 10 minutos y seguimos solo con Open Library.
let googleHasta = 0;

// Devuelve la URL, null si ninguna fuente la tiene, o undefined si no se pudo saber
// (Google estaba bloqueado y Open Library no la tiene): en ese caso queda pendiente.
async function buscarPortada(titulo, autor) {
  const t = encodeURIComponent(titulo);
  const a = autor ? encodeURIComponent(autor) : '';
  let googleOmitido = Date.now() < googleHasta;
  if (!googleOmitido) {
    try {
      const g = await pedirJson(
        `https://www.googleapis.com/books/v1/volumes?maxResults=3&q=intitle:${t}${a ? '+inauthor:' + a : ''}`);
      const u = portadaDeGoogle(g);
      if (u) return u;
    } catch (e) {
      if (e.limite) { googleHasta = Date.now() + 10 * 60 * 1000; googleOmitido = true; }
    }
  }
  try {
    const o = await pedirJson(
      `https://openlibrary.org/search.json?limit=5&title=${t}${a ? '&author=' + a : ''}&fields=cover_i`);
    const u = portadaDeOpenLibrary(o);
    if (u) return u;
  } catch (e) { if (e.limite) throw e; }
  return googleOmitido ? undefined : null;
}

let sincronizando = false;
async function sincronizarPortadas(reintentar = false) {
  if (sincronizando) return { yaEnCurso: true };
  sincronizando = true;
  const res = { revisados: 0, encontradas: 0, sinPortada: 0, pendientes: 0, limite: false };
  try {
    const { rows } = await pool.query(
      `SELECT libro_id, nombre_libro, autor FROM libro
       WHERE portada_url IS NULL ${reintentar ? "OR portada_url = ''" : ''} ORDER BY libro_id`);
    for (const l of rows) {
      let url;
      try { url = await buscarPortada(l.nombre_libro, l.autor); }
      catch (e) { if (e.limite) { res.limite = true; break; } url = null; }
      res.revisados++;
      if (url === undefined) { res.pendientes++; await new Promise((r) => setTimeout(r, 350)); continue; }
      await pool.query('UPDATE libro SET portada_url = $1 WHERE libro_id = $2', [url || '', l.libro_id]);
      url ? res.encontradas++ : res.sinPortada++;
      await new Promise((r) => setTimeout(r, 350));
    }
  } finally { sincronizando = false; }
  return res;
}

// ---------- Resumen (panel de inicio) ----------
app.get('/api/resumen', wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT
       (SELECT count(*) FROM libro)::int AS libros,
       (SELECT count(*) FROM ejemplar e WHERE NOT EXISTS (
          SELECT 1 FROM prestamos p WHERE p.ejemplar_id = e.ejemplar_id AND p.fecha_fin IS NULL))::int AS ejemplares_libres,
       (SELECT count(*) FROM prestamos WHERE fecha_fin IS NULL)::int AS prestamos_activos,
       (SELECT count(*) FROM usuario)::int AS usuarios,
       (SELECT count(DISTINCT usuario_id) FROM prestamos
          WHERE fecha_fin IS NULL AND fecha_inicio + 14 < CURRENT_DATE)::int AS lectores_mora`);
  res.json(rows[0]);
}));

// ---------- Libros ----------
// "Disponible" = ejemplar sin préstamo abierto (fecha_fin IS NULL).
app.get('/api/libros', wrap(async (req, res) => {
  const q = `%${(req.query.q || '').trim()}%`;
  const { rows } = await pool.query(
    `SELECT l.libro_id, l.isbn, l.nombre_libro, l.autor, l.genero, l.portada_url,
            count(e.ejemplar_id)::int AS ejemplares,
            count(e.ejemplar_id) FILTER (WHERE NOT EXISTS (
              SELECT 1 FROM prestamos p
              WHERE p.ejemplar_id = e.ejemplar_id AND p.fecha_fin IS NULL))::int AS disponibles,
            (array_agg(e.ejemplar_id ORDER BY e.ejemplar_id) FILTER (WHERE NOT EXISTS (
              SELECT 1 FROM prestamos p
              WHERE p.ejemplar_id = e.ejemplar_id AND p.fecha_fin IS NULL)))[1] AS ejemplar_libre
     FROM libro l
     LEFT JOIN ejemplar e ON e.libro_id = l.libro_id
     WHERE l.nombre_libro ILIKE $1 OR l.autor ILIKE $1 OR l.genero ILIKE $1 OR l.isbn ILIKE $1
     GROUP BY l.libro_id
     ORDER BY l.nombre_libro`, [q]);
  res.json(rows);
}));

app.post('/api/libros', wrap(async (req, res) => {
  const { isbn, nombre_libro, autor, genero, estanteria } = req.body;
  if (!/^\d{13}$/.test(isbn || '')) throw fail(400, 'El ISBN debe tener 13 dígitos');
  if (!nombre_libro?.trim()) throw fail(400, 'El título es obligatorio');
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const { rows } = await client.query(
      `INSERT INTO libro (isbn, nombre_libro, autor, genero)
       VALUES ($1,$2,$3,$4) RETURNING libro_id`,
      [isbn, nombre_libro.trim(), autor || null, genero || null]);
    await client.query(
      `INSERT INTO ejemplar (libro_id, estado, estanteria) VALUES ($1,'disponible',$2)`,
      [rows[0].libro_id, estanteria || null]);
    await client.query('COMMIT');
    sincronizarPortadas().catch(console.error);
    res.status(201).json(rows[0]);
  } catch (e) {
    await client.query('ROLLBACK');
    if (e.code === '23505') throw fail(409, 'Ya existe un libro con ese ISBN');
    throw e;
  } finally {
    client.release();
  }
}));

// Buscar portadas pendientes (?reintentar=1 vuelve a intentar las que no se encontraron)
app.post('/api/portadas/sincronizar', wrap(async (req, res) => {
  res.json(await sincronizarPortadas(req.query.reintentar === '1'));
}));

// Poner la portada a mano (URL http/https). URL vacía = quitarla y volver a buscar.
app.put('/api/libros/:id/portada', wrap(async (req, res) => {
  const url = (req.body.url || '').trim();
  if (url && !/^https?:\/\/\S+$/i.test(url)) throw fail(400, 'La URL debe empezar por http:// o https://');
  const { rowCount } = await pool.query(
    'UPDATE libro SET portada_url = $1 WHERE libro_id = $2', [url || null, req.params.id]);
  if (!rowCount) throw fail(404, 'Libro no encontrado');
  if (!url) sincronizarPortadas().catch(console.error);
  res.json({ ok: true });
}));

// Ejemplares libres de un libro (para el formulario de préstamo)
app.get('/api/ejemplares-disponibles', wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT e.ejemplar_id, l.nombre_libro, e.estanteria
     FROM ejemplar e JOIN libro l ON l.libro_id = e.libro_id
     WHERE NOT EXISTS (SELECT 1 FROM prestamos p
                       WHERE p.ejemplar_id = e.ejemplar_id AND p.fecha_fin IS NULL)
     ORDER BY l.nombre_libro, e.ejemplar_id`);
  res.json(rows);
}));

// ---------- Usuarios ----------
app.get('/api/usuarios', wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT u.usuario_id, u.nombre, u.correo, u.telefono, u.direccion, r.nombre_rol AS rol
     FROM usuario u JOIN rol r ON r.rol_id = u.rol
     ORDER BY u.nombre`);
  res.json(rows);
}));

app.get('/api/roles', wrap(async (req, res) => {
  const { rows } = await pool.query('SELECT rol_id, nombre_rol FROM rol ORDER BY rol_id');
  res.json(rows);
}));

app.post('/api/usuarios', wrap(async (req, res) => {
  const { nombre, correo, telefono, direccion, contrasena, rol } = req.body;
  if (!nombre?.trim() || !correo?.trim() || !contrasena) {
    throw fail(400, 'Nombre, correo y contraseña son obligatorios');
  }
  try {
    const { rows } = await pool.query(
      `INSERT INTO usuario (nombre, correo, telefono, direccion, contrasena, rol)
       VALUES ($1, lower(trim($2)), $3, $4, crypt($5, gen_salt('bf')), $6)
       RETURNING usuario_id`,
      [nombre.trim(), correo, telefono || null, direccion || null, contrasena, rol || 1]);
    res.status(201).json(rows[0]);
  } catch (e) {
    if (e.code === '23505') throw fail(409, 'Ya existe un usuario con ese correo');
    throw e;
  }
}));

// ---------- Préstamos ----------
app.get('/api/prestamos', wrap(async (req, res) => {
  const soloAbiertos = req.query.abiertos === '1';
  const { rows } = await pool.query(
    `SELECT p.prestamo_id, u.nombre AS usuario, l.nombre_libro AS libro, p.ejemplar_id,
            p.fecha_inicio, p.fecha_fin, p.estado,
            (p.fecha_fin IS NULL AND p.fecha_inicio + 14 < CURRENT_DATE) AS en_mora
     FROM prestamos p
     JOIN usuario u  ON u.usuario_id  = p.usuario_id
     JOIN ejemplar e ON e.ejemplar_id = p.ejemplar_id
     JOIN libro l    ON l.libro_id    = e.libro_id
     ${soloAbiertos ? 'WHERE p.fecha_fin IS NULL' : ''}
     ORDER BY p.prestamo_id DESC`);
  res.json(rows);
}));

// prestamo_id no es IDENTITY en el esquema, así que se calcula dentro de una
// transacción con lock para evitar ids repetidos.
app.post('/api/prestamos', wrap(async (req, res) => {
  const { usuario_id, ejemplar_id } = req.body;
  if (!usuario_id || !ejemplar_id) throw fail(400, 'Faltan usuario o ejemplar');
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('LOCK TABLE prestamos IN SHARE ROW EXCLUSIVE MODE');
    const libre = await client.query(
      'SELECT 1 FROM prestamos WHERE ejemplar_id = $1 AND fecha_fin IS NULL', [ejemplar_id]);
    if (libre.rowCount) throw fail(409, 'Ese ejemplar ya está prestado');
    const { rows } = await client.query(
      `INSERT INTO prestamos (prestamo_id, usuario_id, ejemplar_id, fecha_inicio, estado)
       VALUES ((SELECT COALESCE(MAX(prestamo_id),0)+1 FROM prestamos), $1, $2, CURRENT_DATE, 'activo')
       RETURNING prestamo_id`, [usuario_id, ejemplar_id]);
    await client.query('COMMIT');
    res.status(201).json(rows[0]);
  } catch (e) {
    await client.query('ROLLBACK');
    if (e.code === '23503') throw fail(400, 'Usuario o ejemplar inexistente');
    throw e;
  } finally {
    client.release();
  }
}));

app.put('/api/prestamos/:id/devolver', wrap(async (req, res) => {
  const { rowCount } = await pool.query(
    `UPDATE prestamos SET fecha_fin = CURRENT_DATE, estado = 'devuelto'
     WHERE prestamo_id = $1 AND fecha_fin IS NULL`, [req.params.id]);
  if (!rowCount) throw fail(404, 'Préstamo no encontrado o ya devuelto');
  res.json({ ok: true });
}));

// ---------- Reportes (basados en postgres/scripts/reportes.sql) ----------
const reportes = {
  'mas-prestados': `
    SELECT l.nombre_libro AS titulo, count(p.prestamo_id)::int AS total_prestamos
    FROM libro l
    LEFT JOIN ejemplar e ON e.libro_id = l.libro_id
    LEFT JOIN prestamos p ON p.ejemplar_id = e.ejemplar_id
    GROUP BY l.libro_id, l.nombre_libro
    ORDER BY total_prestamos DESC
    FETCH FIRST 3 ROWS WITH TIES`,
  'lector-top': `
    WITH leidos AS (
      SELECT usuario_id, count(*) AS devueltos FROM prestamos
      WHERE fecha_fin IS NOT NULL GROUP BY usuario_id)
    SELECT u.nombre, u.correo, x.devueltos::int AS devueltos
    FROM leidos x JOIN usuario u ON u.usuario_id = x.usuario_id
    WHERE x.devueltos = (SELECT max(devueltos) FROM leidos)
    ORDER BY u.nombre`,
  'lectores-mora': `
    SELECT u.usuario_id, u.nombre, u.correo
    FROM usuario u
    WHERE EXISTS (SELECT 1 FROM prestamos p
                  WHERE p.usuario_id = u.usuario_id AND p.fecha_fin IS NULL
                    AND p.fecha_inicio + 14 < CURRENT_DATE)
    ORDER BY u.nombre`,
  'prestamos-mora': `
    SELECT p.prestamo_id, u.nombre AS usuario, l.nombre_libro AS libro, p.fecha_inicio,
           (CURRENT_DATE - (p.fecha_inicio + 14))::int AS dias_de_mora
    FROM prestamos p
    JOIN usuario u ON u.usuario_id = p.usuario_id
    JOIN ejemplar e ON e.ejemplar_id = p.ejemplar_id
    JOIN libro l ON l.libro_id = e.libro_id
    WHERE p.fecha_fin IS NULL AND p.fecha_inicio + 14 < CURRENT_DATE
    ORDER BY dias_de_mora DESC`,
};

app.get('/api/reportes/:tipo', wrap(async (req, res) => {
  const sql = reportes[req.params.tipo];
  if (!sql) throw fail(404, 'Reporte no existe');
  const { rows } = await pool.query(sql);
  res.json(rows);
}));

const port = process.env.PORT || 3000;
migrar()
  .then(() => {
    app.listen(port, () => console.log(`Biblioteca GUI en http://localhost:${port}`));
    sincronizarPortadas().then((r) => console.log('Portadas:', JSON.stringify(r))).catch(console.error);
  })
  .catch((e) => { console.error('No se pudo preparar la base:', e.message); process.exit(1); });
