import { Router } from 'express';
import { requiere } from '../auth.js';

export const rutasReportes = Router();

/**
 * @openapi
 * /reportes/top-libros:
 *   get:
 *     tags: [Reportes]
 *     summary: Top 3 libros más prestados (auditor)
 *     responses:
 *       200: { description: Lista de libros }
 */
rutasReportes.get('/reportes/top-libros', requiere('auditor'), async (req, res) => {
  const { rows } = await req.db.query('SELECT * FROM top_libros');
  res.json(rows);
});

/**
 * @openapi
 * /reportes/lectores-mas-leen:
 *   get:
 *     tags: [Reportes]
 *     summary: Lectores con más devoluciones (auditor)
 *     responses:
 *       200: { description: Lista de lectores }
 */
rutasReportes.get('/reportes/lectores-mas-leen', requiere('auditor'), async (req, res) => {
  const { rows } = await req.db.query('SELECT * FROM lectores_que_mas_leen');
  res.json(rows);
});

/**
 * @openapi
 * /reportes/morosos:
 *   get:
 *     tags: [Reportes]
 *     summary: Usuarios con préstamos vencidos (auditor)
 *     responses:
 *       200: { description: Lista de morosos }
 */
rutasReportes.get('/reportes/morosos', requiere('auditor'), async (req, res) => {
  const { rows } = await req.db.query('SELECT * FROM morosos');
  res.json(rows);
});

/**
 * @openapi
 * /reportes/avisos-mora:
 *   get:
 *     tags: [Reportes]
 *     summary: Detalle de días de mora por libro (auditor)
 *     responses:
 *       200: { description: Lista de avisos }
 */
rutasReportes.get('/reportes/avisos-mora', requiere('auditor'), async (req, res) => {
  const { rows } = await req.db.query('SELECT * FROM avisos_mora');
  res.json(rows);
});