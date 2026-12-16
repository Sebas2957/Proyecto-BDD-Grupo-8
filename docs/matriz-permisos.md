# Matriz de permisos del Grupo 8 (Hito 5)

Esquema `biblioteca`. Celda vacía = sin acceso (decisión, no olvido). Todos los roles tienen `USAGE` en el esquema y `PUBLIC` no tiene `EXECUTE` sobre ninguna rutina.

| Objeto | `g8_lector` | `g8_bibliotecario` | `g8_administrador` | `g8_auditor` | `g8_autenticador` |
|---|---|---|---|---|---|
| tabla `libro` | | SELECT, INSERT, UPDATE | | | |
| tabla `ejemplar` | | SELECT, INSERT, UPDATE | | | |
| tabla `prestamos` | | SELECT (escribe solo por procedimiento) | | | |
| tabla `usuario` | | | SELECT (todas las columnas **menos** `contrasena`) | | |
| tabla `rol`, `rechazo_carga` | | | | | |
| vista `catalogo` | SELECT | SELECT | | | |
| vista `lectores` | | SELECT, UPDATE (nombre, correo, telefono, direccion, activo), INSERT (nombre, correo, telefono, direccion, contrasena); sin leer `contrasena` | | | |
| vista `bibliotecarios` | | | SELECT, UPDATE (nombre, correo, telefono, direccion, contrasena, activo), INSERT (nombre, correo, telefono, direccion, contrasena); sin leer `contrasena` | | |
| vistas `top_libros`, `lectores_que_mas_leen`, `morosos`, `avisos_mora` | | | | SELECT | |
| `registrar_prestamo`, `registrar_devolucion` (procedimientos, SECURITY DEFINER) | | EXECUTE | | | |
| `prestamos_de` (función, SECURITY DEFINER) | EXECUTE | EXECUTE | | | |
| `usuario_en_mora`, `prestamos_activos_usuario` | | EXECUTE | | | |
| `cuenta_para_login` (función, SECURITY DEFINER) | | | | | EXECUTE |

Decisiones:

- **Procedimientos como puerta.** `prestamos` solo se escribe con `CALL`; el bibliotecario no tiene `INSERT` ni `UPDATE` sobre ella, así las reglas del Hito 4 (mora, ejemplar libre, lector activo) no se pueden saltar.
- **Reportes como vistas.** El auditor lee las vistas con los permisos de su dueño y no tiene acceso a ninguna tabla.
- **Historial del lector.** `prestamos_de(id)` con el id de la sesión; la API nunca lo toma de la URL.
- **Hashes.** Ningún perfil tiene `SELECT` sobre `usuario.contrasena`. Solo `cuenta_para_login` (SECURITY DEFINER) lo lee, y solo la ejecuta `g8_autenticador`.
- **Administrador.** Solo crea y modifica cuentas de **bibliotecario**: la vista `bibliotecarios` tiene `WHERE rol = 2 WITH CHECK OPTION` y no tiene `INSERT (rol)`.
- **Baja = inactivar.** Nadie tiene `DELETE`. El trigger `usuario_baja_validar` (SECURITY DEFINER, porque también lo dispara el administrador) impide inactivar a quien tiene préstamos sin devolver.
