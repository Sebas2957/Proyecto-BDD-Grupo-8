import bcrypt from 'bcryptjs';
import { Router } from 'express';
import { requiere } from '../auth.js';

export const rutasUsuarios = Router();

/**
 * @openapi
 * /usuarios:
 *   get:
 *     tags: [Usuarios]
 *     summary: Listar usuarios (administrador)
 *     responses:
 *       200: { description: Lista de usuarios }
 */
rutasUsuarios.get('/usuarios', requiere('administrador'), async (req, res) => {
  const { rows } = await req.db.query(
    'SELECT usuario_id, nombre, correo, telefono, direccion, rol, activo FROM usuario ORDER BY usuario_id'
  );
  res.json(rows);
});

/**
 * @openapi
 * /usuarios:
 *   post:
 *     tags: [Usuarios]
 *     summary: Crear usuario nuevo (administrador)
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required: [nombre, correo, contrasena, rol]
 *             properties:
 *               nombre: { type: string, example: "Ana Pérez" }
 *               correo: { type: string, example: "ana@biblioteca.co" }
 *               telefono: { type: string, example: "3004444444" }
 *               direccion: { type: string, example: "Calle 10" }
 *               contrasena: { type: string, example: "biblioteca2026" }
 *               rol: { type: integer, example: 1 }
 *     responses:
 *       201: { description: Usuario creado }
 */
rutasUsuarios.post('/usuarios', requiere('administrador'), async (req, res) => {
  const { nombre, correo, telefono, direccion, contrasena, rol } = req.body ?? {};
  const hash = await bcrypt.hash(contrasena, 10);
  const { rows } = await req.db.query(
    `INSERT INTO usuario (nombre, correo, telefono, direccion, contrasena, rol, activo)
     VALUES ($1, $2, $3, $4, $5, $6, true)
     RETURNING usuario_id, nombre, correo, telefono, direccion, rol, activo`,
    [nombre, correo, telefono ?? null, direccion ?? null, hash, rol]
  );
  res.status(201).json(rows[0]);
});

/**
 * @openapi
 * /usuarios/{id}:
 *   patch:
 *     tags: [Usuarios]
 *     summary: Activar o desactivar usuario (administrador)
 *     parameters:
 *       - in: path
 *         name: id
 *         required: true
 *         schema: { type: integer }
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required: [activo]
 *             properties:
 *               activo: { type: boolean, example: false }
 *     responses:
 *       200: { description: Estado actualizado }
 */
rutasUsuarios.patch('/usuarios/:id', requiere('administrador'), async (req, res) => {
  const { activo } = req.body ?? {};
  const { rows } = await req.db.query(
    'UPDATE usuario SET activo = $2 WHERE usuario_id = $1 RETURNING usuario_id, nombre, correo, rol, activo',
    [req.params.id, activo]
  );
  if (rows.length === 0) return res.status(404).json({ error: 'No existe ese usuario' });
  res.json(rows[0]);
});