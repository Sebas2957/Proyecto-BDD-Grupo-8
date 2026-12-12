// Recurso /prestamos: el mostrador (bibliotecario).
//
// El préstamo NO se registra con un INSERT desde aquí: se llama al
// procedimiento registrar_prestamo, que valida las reglas de negocio dentro
// de la base (S21) y es la única puerta a la tabla (S24, sección 3.6). Si una
// regla falla, el procedimiento lanza RAISE EXCEPTION y errores.js lo
// convierte en un 422 con el mensaje del procedimiento.
import { Router } from 'express';
import { requiere } from '../auth.js';

export const rutasPrestamos = Router();

/**
 * @openapi
 * /prestamos:
 *   get:
 *     tags: [Préstamos]
 *     summary: Listar préstamos
 *     description: Solo bibliotecario.
 *     parameters:
 *       - in: query
 *         name: abiertos
 *         schema: { type: boolean }
 *         description: Si es true, solo los préstamos sin devolver
 *     responses:
 *       200:
 *         description: Lista de préstamos
 *         content:
 *           application/json:
 *             schema:
 *               type: array
 *               items: { $ref: '#/components/schemas/Prestamo' }
 */
rutasPrestamos.get('/prestamos', requiere('bibliotecario'), async (req, res) => {
  const soloAbiertos = req.query.abiertos === 'true';
  const { rows } = await req.db.query(
    `SELECT prestamo_id, ejemplar_id, usuario_id, fecha_inicio, fecha_fin, estado
     FROM   prestamos
     WHERE  NOT $1 OR fecha_fin IS NULL
     ORDER BY prestamo_id`,
    [soloAbiertos]);
  res.json(rows);
});

/**
 * @openapi
 * /prestamos:
 *   post:
 *     tags: [Préstamos]
 *     summary: Registrar un préstamo
 *     description: >
 *       Llama al procedimiento registrar_prestamo. Solo bibliotecario.
 *       Responde 422 si se viola una regla de negocio (lector en mora o
 *       inactivo, máximo de préstamos, ejemplar inexistente o ya prestado).
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required: [documento, id_ejemplar]
 *             properties:
 *               documento: { type: string, example: '1000000003' }
 *               id_ejemplar: { type: integer, example: 10 }
 *     responses:
 *       201:
 *         description: Préstamo registrado
 *         content:
 *           application/json:
 *             schema: { $ref: '#/components/schemas/Prestamo' }
 *       400: { $ref: '#/components/responses/Invalido' }
 *       422: { $ref: '#/components/responses/ReglaNegocio' }
 */
rutasPrestamos.post('/prestamos', requiere('bibliotecario'), async (req, res) => {
  const { usuario_id, ejemplar_id } = req.body ?? {};
  await req.db.query(
    'CALL registrar_prestamo($1, $2)', [usuario_id, ejemplar_id]);
  const { rows } = await req.db.query(
    `SELECT prestamo_id, ejemplar_id, usuario_id, fecha_inicio, fecha_fin, estado
     FROM   prestamos
     WHERE  usuario_id = $1 AND ejemplar_id = $2 AND fecha_fin IS NULL
     ORDER BY prestamo_id DESC LIMIT 1`,
    [usuario_id, ejemplar_id]);
  res.status(201).location(`/prestamos/${rows[0].prestamo_id}`).json(rows[0]);
});

rutasPrestamos.get('/mis-prestamos', requiere('lector'), async (req, res) => {
  const { rows } = await req.db.query(
    'SELECT * FROM prestamos_de($1)',
    [req.sesion.usuario_id]
  );
  res.json(rows);
});
